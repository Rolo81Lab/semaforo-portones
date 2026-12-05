import 'package:flutter/material.dart';

import 'config.dart';
import 'controller.dart';

const tuyaRegions = {
  'https://openapi.tuyaus.com': 'Américas (Argentina)',
  'https://openapi-ueaz.tuyaus.com': 'Américas Este',
  'https://openapi.tuyaeu.com': 'Europa',
  'https://openapi.tuyacn.com': 'China',
  'https://openapi.tuyain.com': 'India',
};

class SettingsPage extends StatefulWidget {
  final AppController controller;
  const SettingsPage({super.key, required this.controller});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late AppConfig cfg;

  @override
  void initState() {
    super.initState();
    // Copia editable de la configuración.
    final c = widget.controller.config;
    cfg = AppConfig(
      cameras: c.cameras.map((e) => CameraConfig.fromJson(e.toJson())).toList(),
      light: TrafficLightConfig.fromJson(c.light.toJson()),
      cooldownSeconds: c.cooldownSeconds,
      keepScreenOn: c.keepScreenOn,
    );
  }

  Future<void> _save() async {
    await cfg.save();
    widget.controller.config = cfg;
    await widget.controller.applyConfig();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ajustes guardados')));
      Navigator.of(context).pop();
    }
  }

  Widget _field(String label, String value, ValueChanged<String> onChanged,
      {bool obscure = false, String? hint, TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextFormField(
        initialValue: value,
        obscureText: obscure,
        keyboardType: keyboard,
        decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder()),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _discover() async {
    showDialog(
      context: context,
      builder: (ctx) => FutureBuilder<List<Map<String, dynamic>>>(
        future: widget.controller.discoverFunctions(cfg.light),
        builder: (ctx, snap) {
          Widget body;
          if (snap.connectionState != ConnectionState.done) {
            body = const SizedBox(
                height: 80, child: Center(child: CircularProgressIndicator()));
          } else if (snap.hasError) {
            body = Text('Error: ${snap.error}');
          } else {
            final list = snap.data!;
            body = SizedBox(
              width: 500,
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text(
                      'Conexión OK. Estas son las funciones del dispositivo. '
                      'Usá los códigos en los comandos (ej: switch_1:true).'),
                  const SizedBox(height: 8),
                  for (final f in list)
                    ListTile(
                      dense: true,
                      title: Text('${f['code']}  (${f['type']})'),
                      subtitle: Text(
                          '${f['name'] ?? ''}  · valor actual: ${f['current']}\n${f['values'] ?? ''}'),
                    ),
                ],
              ),
            );
          }
          return AlertDialog(
            title: const Text('Probar semáforo'),
            content: body,
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cerrar'))
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = cfg.light;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
        actions: [
          TextButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Guardar')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Cámaras Tapo', style: Theme.of(context).textTheme.titleLarge),
          const Text(
              'En la app Tapo: cámara → Configuración → Configuración avanzada → '
              'Cuenta de cámara. Usá ese usuario y contraseña. La IP está en '
              'Configuración → Información del dispositivo. Conviene fijar la IP '
              'en el router.'),
          for (final cam in cfg.cameras)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  _field('Nombre', cam.name, (v) => cam.name = v),
                  _field(
                      'IP de la cámara', cam.host, (v) => cam.host = v.trim(),
                      hint: '192.168.0.50', keyboard: TextInputType.url),
                  _field('Puerto ONVIF', cam.port.toString(),
                      (v) => cam.port = int.tryParse(v) ?? 2020,
                      keyboard: TextInputType.number),
                  _field('Usuario (cuenta de cámara)', cam.user,
                      (v) => cam.user = v.trim()),
                  _field('Contraseña', cam.password, (v) => cam.password = v,
                      obscure: true),
                  SwitchListTile(
                    title: const Text('Cámara activa'),
                    value: cam.enabled,
                    onChanged: (v) => setState(() => cam.enabled = v),
                  ),
                  SwitchListTile(
                    title: const Text('Avisar también por movimiento'),
                    subtitle: const Text(
                        'Activalo si la cámara no envía el aviso de "persona" '
                        '(se ve en el registro de eventos).'),
                    value: cam.alertOnMotion,
                    onChanged: (v) => setState(() => cam.alertOnMotion = v),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.notifications_active),
                      label: const Text('Probar aviso'),
                      onPressed: () => widget.controller.testAlert(cam),
                    ),
                  ),
                ]),
              ),
            ),
          const Divider(height: 32),
          Text('Semáforo (Macro LED Smart / Tuya)',
              style: Theme.of(context).textTheme.titleLarge),
          const Text(
              'Datos del proyecto Cloud en iot.tuya.com (Access ID y Access '
              'Secret) y el Device ID del semáforo. Ver instrucciones en el README.'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: tuyaRegions.containsKey(l.endpoint) ? l.endpoint : null,
            decoration: const InputDecoration(
                labelText: 'Región del servidor Tuya',
                border: OutlineInputBorder()),
            items: [
              for (final e in tuyaRegions.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => l.endpoint = v ?? l.endpoint),
          ),
          _field('Access ID / Client ID', l.accessId,
              (v) => l.accessId = v.trim()),
          _field(
              'Access Secret', l.accessSecret, (v) => l.accessSecret = v.trim(),
              obscure: true),
          _field('Device ID del semáforo', l.deviceId,
              (v) => l.deviceId = v.trim()),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.search),
              label: const Text('Probar conexión y ver funciones'),
              onPressed: _discover,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
              'Comandos de cada botón (codigo:valor, separados por coma)'),
          _field('Encender', l.powerOn, (v) => l.powerOn = v),
          _field('Apagar', l.powerOff, (v) => l.powerOff = v),
          _field('Verde', l.green, (v) => l.green = v),
          _field('Rojo', l.red, (v) => l.red = v),
          const Text('Códigos para mostrar el estado'),
          Row(children: [
            Expanded(
                child: _field('Encendido', l.powerStatusCode,
                    (v) => l.powerStatusCode = v.trim())),
            const SizedBox(width: 8),
            Expanded(
                child: _field('Verde', l.greenStatusCode,
                    (v) => l.greenStatusCode = v.trim())),
            const SizedBox(width: 8),
            Expanded(
                child: _field('Rojo', l.redStatusCode,
                    (v) => l.redStatusCode = v.trim())),
          ]),
          _field(
              'Segundos en verde antes de pasar solo a rojo (0 = nunca)',
              l.greenToRedSeconds.toString(),
              (v) => l.greenToRedSeconds = int.tryParse(v) ?? 30,
              keyboard: TextInputType.number),
          SwitchListTile(
            title: const Text('Poner en ROJO al detectar una persona'),
            value: l.redOnPerson,
            onChanged: (v) => setState(() => l.redOnPerson = v),
          ),
          const Divider(height: 32),
          Text('General', style: Theme.of(context).textTheme.titleLarge),
          _field(
              'Segundos mínimos entre avisos de la misma cámara',
              cfg.cooldownSeconds.toString(),
              (v) => cfg.cooldownSeconds = int.tryParse(v) ?? 30,
              keyboard: TextInputType.number),
          SwitchListTile(
            title: const Text('Mantener pantalla encendida'),
            value: cfg.keepScreenOn,
            onChanged: (v) => setState(() => cfg.keepScreenOn = v),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Guardar')),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
