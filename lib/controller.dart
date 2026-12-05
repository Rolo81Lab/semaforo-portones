import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'config.dart';
import 'onvif_events.dart';
import 'tuya_client.dart';

class CameraState {
  String status = 'Sin configurar';
  bool error = false;
  bool personAlert = false; // alerta visible hasta que el usuario la confirma
  DateTime? lastPerson;
  DateTime? lastMotion;
}

class LogEntry {
  final DateTime time;
  final String text;
  final bool important;
  LogEntry(this.text, {this.important = false}) : time = DateTime.now();
}

class AppController extends ChangeNotifier {
  AppConfig config = AppConfig.defaults();
  final Map<String, CameraState> cameraStates = {};
  final Map<String, OnvifEventListener> _listeners = {};
  final Map<String, DateTime> _lastAlert = {};
  final List<LogEntry> log = [];

  // Estado del semáforo
  bool? lightPower;
  bool? lightGreen;
  bool? lightRed;
  bool lightBusy = false;
  String? lightError;
  TuyaClient? _tuya;
  Timer? _statusTimer;

  // Verde -> rojo automático
  Timer? _greenTimer;
  DateTime? greenUntil; // hora en que pasará a rojo (para la cuenta regresiva)

  final _notifications = FlutterLocalNotificationsPlugin();
  static const _monitorChannel = MethodChannel('semaforo/monitor');
  int _notifId = 100;

  Future<void> init() async {
    config = await AppConfig.load();
    await _initNotifications();
    await applyConfig();
  }

  Future<void> _initNotifications() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _notifications
        .initialize(const InitializationSettings(android: android, iOS: ios));
    if (Platform.isAndroid) {
      final a = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await a?.requestNotificationsPermission();
      await a?.createNotificationChannel(const AndroidNotificationChannel(
        'alertas_persona',
        'Personas detectadas',
        description: 'Aviso cuando una cámara detecta una persona',
        importance: Importance.max,
      ));
    } else if (Platform.isIOS) {
      await _notifications
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true, badge: true);
    }
  }

  /// (Re)inicia escuchas de cámaras y cliente del semáforo según la configuración.
  Future<void> applyConfig() async {
    for (final l in _listeners.values) {
      await l.stop();
    }
    _listeners.clear();

    var anyCamera = false;
    for (final cam in config.cameras) {
      final st = cameraStates.putIfAbsent(cam.id, () => CameraState());
      if (!cam.enabled) {
        st.status = 'Desactivada';
        st.error = false;
        continue;
      }
      if (!cam.isConfigured) {
        st.status = 'Sin configurar (cargá IP y usuario)';
        st.error = true;
        continue;
      }
      anyCamera = true;
      final listener = OnvifEventListener(
        host: cam.host,
        port: cam.port,
        user: cam.user,
        password: cam.password,
        onEvent: (ev) => _onCameraEvent(cam, ev),
        onStatus: (s, {error = false}) {
          st.status = s;
          st.error = error;
          notifyListeners();
        },
      );
      _listeners[cam.id] = listener;
      listener.start();
    }

    if (Platform.isAndroid) {
      try {
        await _monitorChannel.invokeMethod(anyCamera ? 'start' : 'stop');
      } catch (_) {}
    }
    if (config.keepScreenOn) {
      await WakelockPlus.enable();
    } else {
      await WakelockPlus.disable();
    }

    _statusTimer?.cancel();
    final lc = config.light;
    if (lc.isConfigured) {
      _tuya = TuyaClient(
          endpoint: lc.endpoint,
          accessId: lc.accessId,
          accessSecret: lc.accessSecret);
      refreshLight();
      _statusTimer =
          Timer.periodic(const Duration(seconds: 30), (_) => refreshLight());
    } else {
      _tuya = null;
      lightError = 'Semáforo sin configurar';
    }
    notifyListeners();
  }

  void _addLog(String text, {bool important = false}) {
    log.insert(0, LogEntry(text, important: important));
    if (log.length > 200) log.removeLast();
  }

  void _onCameraEvent(CameraConfig cam, OnvifEvent ev) {
    final st = cameraStates[cam.id]!;
    if (kDebugMode) debugPrint('[${cam.name}] $ev');

    final isPerson = ev.kind == OnvifEventKind.person && ev.active;
    final isMotion = ev.kind == OnvifEventKind.motion && ev.active;
    if (isMotion) st.lastMotion = DateTime.now();

    if (ev.kind == OnvifEventKind.other) {
      _addLog('${cam.name}: evento ${ev.toString()}');
    }
    if (isPerson || (isMotion && cam.alertOnMotion)) {
      final now = DateTime.now();
      final last = _lastAlert[cam.id];
      if (last == null ||
          now.difference(last).inSeconds >= config.cooldownSeconds) {
        _lastAlert[cam.id] = now;
        st.personAlert = true;
        st.lastPerson = now;
        final what = isPerson ? 'Persona' : 'Movimiento';
        final msg = '$what en ${cam.name}';
        _addLog(msg, important: true);
        _notify(msg);
        if (config.light.redOnPerson && _tuya != null) {
          setRed();
        }
      }
    } else if (isMotion) {
      _addLog('${cam.name}: movimiento');
    }
    notifyListeners();
  }

  Future<void> _notify(String msg) async {
    await _notifications.show(
      _notifId++,
      msg,
      'Detectado a las ${_hhmm(DateTime.now())}',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'alertas_persona',
          'Personas detectadas',
          importance: Importance.max,
          priority: Priority.high,
          fullScreenIntent: false,
          category: AndroidNotificationCategory.alarm,
        ),
        iOS: DarwinNotificationDetails(
            presentAlert: true, presentSound: true, presentBanner: true),
      ),
    );
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  void acknowledge(String cameraId) {
    cameraStates[cameraId]?.personAlert = false;
    notifyListeners();
  }

  /// Simula una detección para probar avisos y pantalla.
  void testAlert(CameraConfig cam) {
    _onCameraEvent(
        cam,
        OnvifEvent(
            OnvifEventKind.person, true, 'prueba', const {'IsPeople': 'true'}));
  }

  // ---------------- Semáforo ----------------

  Future<void> refreshLight() async {
    final t = _tuya;
    if (t == null) return;
    try {
      final s = await t.getStatus(config.light.deviceId);
      bool? b(String code) => s[code] is bool ? s[code] as bool : null;
      lightPower = b(config.light.powerStatusCode);
      lightGreen = b(config.light.greenStatusCode);
      lightRed = b(config.light.redStatusCode);
      lightError = null;
    } catch (e) {
      lightError = 'No se pudo leer el semáforo: $e';
    }
    notifyListeners();
  }

  void _cancelGreenTimer() {
    _greenTimer?.cancel();
    _greenTimer = null;
    greenUntil = null;
  }

  Future<bool> _send(String spec, String label) async {
    final t = _tuya;
    if (t == null) {
      lightError = 'Configurá el semáforo en Ajustes';
      notifyListeners();
      return false;
    }
    lightBusy = true;
    notifyListeners();
    try {
      await t.sendCommands(
          config.light.deviceId, TuyaClient.parseCommands(spec));
      _addLog('Semáforo: $label');
      lightError = null;
      await Future.delayed(const Duration(milliseconds: 600));
      await refreshLight();
      return true;
    } catch (e) {
      lightError = 'Error al enviar "$label": $e';
      _addLog(lightError!, important: true);
      return false;
    } finally {
      lightBusy = false;
      notifyListeners();
    }
  }

  Future<void> togglePower() async {
    if (lightPower ?? false) {
      _cancelGreenTimer();
      await _send(config.light.powerOff, 'apagar');
    } else {
      await _send(config.light.powerOn, 'encender');
    }
  }

  /// Pone verde y, si está configurado, programa el paso automático a rojo.
  Future<void> setGreen() async {
    _cancelGreenTimer();
    final ok = await _send(config.light.green, 'verde');
    final secs = config.light.greenToRedSeconds;
    if (ok && secs > 0) {
      greenUntil = DateTime.now().add(Duration(seconds: secs));
      _greenTimer = Timer(Duration(seconds: secs), () async {
        _greenTimer = null;
        greenUntil = null;
        _addLog('Semáforo: pasó a rojo automáticamente ($secs s)');
        await _sendRedWithRetry();
      });
      notifyListeners();
    }
  }

  Future<void> _sendRedWithRetry() async {
    for (var i = 0; i < 3; i++) {
      if (await _send(config.light.red, 'rojo')) return;
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  Future<void> setRed() async {
    _cancelGreenTimer();
    await _send(config.light.red, 'rojo');
  }

  Future<List<Map<String, dynamic>>> discoverFunctions(
      TrafficLightConfig lc) async {
    final t = TuyaClient(
        endpoint: lc.endpoint,
        accessId: lc.accessId,
        accessSecret: lc.accessSecret);
    final f = await t.getFunctions(lc.deviceId);
    final s = await t.getStatus(lc.deviceId);
    return [
      for (final fn in f) {...fn, 'current': s[fn['code']]},
    ];
  }
}
