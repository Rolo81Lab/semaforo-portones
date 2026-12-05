import 'dart:async';

import 'package:flutter/material.dart';

import 'config.dart';
import 'controller.dart';
import 'settings_page.dart';

final controller = AppController();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await controller.init();
  runApp(const SemaforoApp());
}

class SemaforoApp extends StatelessWidget {
  const SemaforoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Semáforo Galpón',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blueGrey, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _blink;
  bool _blinkOn = true;

  @override
  void initState() {
    super.initState();
    _blink = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (controller.cameraStates.values.any((s) => s.personAlert)) {
        setState(() => _blinkOn = !_blinkOn);
      } else if (controller.greenUntil != null) {
        setState(() {}); // refresca la cuenta regresiva
      }
    });
  }

  @override
  void dispose() {
    _blink?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Semáforo Galpón'),
            actions: [
              IconButton(
                tooltip: 'Actualizar semáforo',
                icon: const Icon(Icons.refresh),
                onPressed: controller.refreshLight,
              ),
              IconButton(
                tooltip: 'Ajustes',
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => SettingsPage(controller: controller))),
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(builder: (context, c) {
              final wide = c.maxWidth > 700;
              final light = _TrafficLightPanel(controller: controller);
              final cams = Column(
                children: [
                  for (final cam in controller.config.cameras)
                    Expanded(
                        child: _CameraCard(
                            cam: cam,
                            state: controller.cameraStates[cam.id] ??
                                CameraState(),
                            blinkOn: _blinkOn)),
                ],
              );
              final logView = _LogView(entries: controller.log);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 320, child: light),
                    Expanded(
                      child: Column(children: [
                        Expanded(flex: 3, child: cams),
                        Expanded(flex: 2, child: logView),
                      ]),
                    ),
                  ],
                );
              }
              // Vertical: cámaras arriba, semáforo compacto y registro abajo.
              final compactLight =
                  _TrafficLightPanel(controller: controller, compact: true);
              if (c.maxHeight >= 650) {
                return Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Column(children: [
                    Expanded(flex: 5, child: cams),
                    SizedBox(height: 300, child: compactLight),
                    Expanded(flex: 3, child: logView),
                  ]),
                );
              }
              // Pantallas chicas (celular): todo con desplazamiento.
              return ListView(
                padding: const EdgeInsets.only(left: 12),
                children: [
                  SizedBox(height: 300, child: compactLight),
                  SizedBox(height: 420, child: cams),
                  SizedBox(height: 300, child: logView),
                ],
              );
            }),
          ),
        );
      },
    );
  }
}

class _TrafficLightPanel extends StatelessWidget {
  final AppController controller;
  final bool compact;
  const _TrafficLightPanel({required this.controller, this.compact = false});

  double get _lampSize => compact ? 72 : 90;

  Widget _lamp(Color color, bool on) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: _lampSize,
        height: _lampSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? color : color.withValues(alpha: 0.15),
          boxShadow: on
              ? [BoxShadow(color: color, blurRadius: 30, spreadRadius: 4)]
              : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final power = controller.lightPower ?? false;
    final busy = controller.lightBusy;
    final buttons = <Widget>[
      if (controller.greenUntil != null)
        Text(
          'Pasa a ROJO en ${controller.greenUntil!.difference(DateTime.now()).inSeconds.clamp(0, 9999) + 1} s',
          style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.greenAccent),
        ),
      if (controller.lightError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(controller.lightError!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.orangeAccent)),
        ),
      if (busy) const LinearProgressIndicator(),
      const SizedBox(height: 8),
      _BigButton(
        label: power ? 'APAGAR' : 'ENCENDER',
        icon: Icons.power_settings_new,
        color: power ? Colors.grey.shade700 : Colors.blue,
        onPressed: busy ? null : controller.togglePower,
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: _BigButton(
            label: 'VERDE',
            icon: Icons.circle,
            color: Colors.green.shade700,
            onPressed: busy ? null : controller.setGreen,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _BigButton(
            label: 'ROJO',
            icon: Icons.circle,
            color: Colors.red.shade700,
            onPressed: busy ? null : controller.setRed,
          ),
        ),
      ]),
    ];
    if (compact) {
      return Card(
        margin: const EdgeInsets.fromLTRB(0, 12, 12, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _lamp(Colors.red, power && (controller.lightRed ?? false)),
                const SizedBox(height: 14),
                _lamp(Colors.green, power && (controller.lightGreen ?? false)),
              ]),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('SEMÁFORO',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  ...buttons,
                ],
              ),
            ),
          ]),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('SEMÁFORO', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(children: [
                _lamp(Colors.red, power && (controller.lightRed ?? false)),
                const SizedBox(height: 16),
                _lamp(Colors.green, power && (controller.lightGreen ?? false)),
              ]),
            ),
            const Spacer(),
            ...buttons,
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  const _BigButton(
      {required this.label,
      required this.icon,
      required this.color,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          iconColor: Colors.white,
          textStyle: const TextStyle(
              fontFamily: 'Roboto', fontSize: 20, fontWeight: FontWeight.bold),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  final CameraConfig cam;
  final CameraState state;
  final bool blinkOn;
  const _CameraCard(
      {required this.cam, required this.state, required this.blinkOn});

  String _fmt(DateTime? t) => t == null
      ? '—'
      : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final alert = state.personAlert;
    final bg = alert
        ? (blinkOn ? Colors.red.shade800 : Colors.red.shade400)
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    return Card(
      color: bg,
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(alert ? Icons.directions_walk : Icons.videocam,
                size: 56, color: Colors.white),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      alert ? 'PERSONA EN ${cam.name.toUpperCase()}' : cam.name,
                      style: TextStyle(
                          fontSize: alert ? 26 : 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Cámara: ${state.status}',
                    style: TextStyle(
                        color:
                            state.error ? Colors.orangeAccent : Colors.white70),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text('Última detección: ${_fmt(state.lastPerson)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            if (alert)
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.red.shade900),
                onPressed: () => controller.acknowledge(cam.id),
                child: const Text('VISTO'),
              ),
          ],
        ),
      ),
    );
  }
}

class _LogView extends StatelessWidget {
  final List<LogEntry> entries;
  const _LogView({required this.entries});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      child: entries.isEmpty
          ? const Center(child: Text('Sin eventos todavía'))
          : ListView.builder(
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                final t = e.time;
                final hh =
                    '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
                return ListTile(
                  dense: true,
                  leading: Icon(
                      e.important ? Icons.warning_amber : Icons.info_outline,
                      color: e.important ? Colors.redAccent : null),
                  title: Text(e.text),
                  trailing: Text(hh),
                );
              },
            ),
    );
  }
}
