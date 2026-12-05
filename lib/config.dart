import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Configuración de una cámara Tapo (ONVIF).
class CameraConfig {
  String id;
  String name;
  String host; // IP local de la cámara, ej: 192.168.0.50
  int port; // Puerto ONVIF de Tapo: 2020
  String user; // "Cuenta de cámara" creada en la app Tapo
  String password;
  bool enabled;
  bool
      alertOnMotion; // avisar también ante movimiento (si la cámara no envía "persona")

  CameraConfig({
    required this.id,
    required this.name,
    this.host = '',
    this.port = 2020,
    this.user = '',
    this.password = '',
    this.enabled = true,
    this.alertOnMotion = false,
  });

  bool get isConfigured => host.isNotEmpty && user.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'user': user,
        'password': password,
        'enabled': enabled,
        'alertOnMotion': alertOnMotion,
      };

  factory CameraConfig.fromJson(Map<String, dynamic> j) => CameraConfig(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        host: j['host'] as String? ?? '',
        port: j['port'] as int? ?? 2020,
        user: j['user'] as String? ?? '',
        password: j['password'] as String? ?? '',
        enabled: j['enabled'] as bool? ?? true,
        alertOnMotion: j['alertOnMotion'] as bool? ?? false,
      );
}

/// Configuración del semáforo (Macro LED Smart vía Tuya Cloud).
class TrafficLightConfig {
  String endpoint; // ej: https://openapi.tuyaus.com (Américas)
  String accessId;
  String accessSecret;
  String deviceId;

  /// Cada acción es una lista de comandos "codigo:valor" separados por coma.
  /// Ej: "switch_2:true, switch_3:false"
  String powerOn;
  String powerOff;
  String green;
  String red;

  /// Código DP que indica si el semáforo está encendido (para mostrar estado).
  String powerStatusCode;
  String greenStatusCode;
  String redStatusCode;

  /// Automatización: al detectar persona, poner el semáforo en rojo.
  bool redOnPerson;

  /// Segundos que dura el verde antes de pasar solo a rojo (0 = desactivado).
  int greenToRedSeconds;

  TrafficLightConfig({
    this.endpoint = 'https://openapi.tuyaus.com',
    this.accessId = '',
    this.accessSecret = '',
    this.deviceId = '',
    this.powerOn = 'switch_1:true',
    this.powerOff = 'switch_1:false',
    this.green = 'switch_2:true, switch_3:false',
    this.red = 'switch_2:false, switch_3:true',
    this.powerStatusCode = 'switch_1',
    this.greenStatusCode = 'switch_2',
    this.redStatusCode = 'switch_3',
    this.redOnPerson = false,
    this.greenToRedSeconds = 30,
  });

  bool get isConfigured =>
      accessId.isNotEmpty && accessSecret.isNotEmpty && deviceId.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'endpoint': endpoint,
        'accessId': accessId,
        'accessSecret': accessSecret,
        'deviceId': deviceId,
        'powerOn': powerOn,
        'powerOff': powerOff,
        'green': green,
        'red': red,
        'powerStatusCode': powerStatusCode,
        'greenStatusCode': greenStatusCode,
        'redStatusCode': redStatusCode,
        'redOnPerson': redOnPerson,
        'greenToRedSeconds': greenToRedSeconds,
      };

  factory TrafficLightConfig.fromJson(Map<String, dynamic> j) {
    final d = TrafficLightConfig();
    return TrafficLightConfig(
      endpoint: j['endpoint'] as String? ?? d.endpoint,
      accessId: j['accessId'] as String? ?? '',
      accessSecret: j['accessSecret'] as String? ?? '',
      deviceId: j['deviceId'] as String? ?? '',
      powerOn: j['powerOn'] as String? ?? d.powerOn,
      powerOff: j['powerOff'] as String? ?? d.powerOff,
      green: j['green'] as String? ?? d.green,
      red: j['red'] as String? ?? d.red,
      powerStatusCode: j['powerStatusCode'] as String? ?? d.powerStatusCode,
      greenStatusCode: j['greenStatusCode'] as String? ?? d.greenStatusCode,
      redStatusCode: j['redStatusCode'] as String? ?? d.redStatusCode,
      redOnPerson: j['redOnPerson'] as bool? ?? false,
      greenToRedSeconds: j['greenToRedSeconds'] as int? ?? 30,
    );
  }
}

class AppConfig {
  List<CameraConfig> cameras;
  TrafficLightConfig light;
  int cooldownSeconds; // tiempo mínimo entre avisos de la misma cámara
  bool keepScreenOn;

  AppConfig({
    required this.cameras,
    required this.light,
    this.cooldownSeconds = 30,
    this.keepScreenOn = true,
  });

  static AppConfig defaults() => AppConfig(
        cameras: [
          CameraConfig(id: 'sur', name: 'Portón Sur'),
          CameraConfig(id: 'norte', name: 'Portón Norte'),
        ],
        light: TrafficLightConfig(),
      );

  static const _key = 'app_config_v1';

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return defaults();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return AppConfig(
        cameras: (j['cameras'] as List)
            .map((e) => CameraConfig.fromJson(e as Map<String, dynamic>))
            .toList(),
        light: TrafficLightConfig.fromJson(j['light'] as Map<String, dynamic>),
        cooldownSeconds: j['cooldownSeconds'] as int? ?? 30,
        keepScreenOn: j['keepScreenOn'] as bool? ?? true,
      );
    } catch (_) {
      return defaults();
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key,
        jsonEncode({
          'cameras': cameras.map((c) => c.toJson()).toList(),
          'light': light.toJson(),
          'cooldownSeconds': cooldownSeconds,
          'keepScreenOn': keepScreenOn,
        }));
  }
}
