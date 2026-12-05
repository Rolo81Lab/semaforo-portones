import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class TuyaException implements Exception {
  final String message;
  TuyaException(this.message);
  @override
  String toString() => message;
}

/// Cliente mínimo de la API Cloud de Tuya (OpenAPI v1.0, firma HMAC-SHA256).
/// Sirve para dispositivos de marcas que usan Tuya por dentro (Smart Life,
/// Tuya Smart y muchas apps "marca blanca").
class TuyaClient {
  final String endpoint;
  final String accessId;
  final String accessSecret;

  String? _token;
  DateTime _tokenExpiry = DateTime.fromMillisecondsSinceEpoch(0);

  TuyaClient({
    required this.endpoint,
    required this.accessId,
    required this.accessSecret,
  });

  static final _rnd = Random.secure();

  String _nonce() =>
      List.generate(16, (_) => _rnd.nextInt(16).toRadixString(16)).join();

  String _sha256Hex(String s) => sha256.convert(utf8.encode(s)).toString();

  String _sign(String payload) => Hmac(sha256, utf8.encode(accessSecret))
      .convert(utf8.encode(payload))
      .toString()
      .toUpperCase();

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
    bool withToken = true,
  }) async {
    final bodyStr = body == null ? '' : jsonEncode(body);
    final t = DateTime.now().millisecondsSinceEpoch.toString();
    final nonce = _nonce();
    final stringToSign = '$method\n${_sha256Hex(bodyStr)}\n\n$path';
    final token = withToken ? (_token ?? '') : '';
    final sign = _sign('$accessId$token$t$nonce$stringToSign');

    final headers = <String, String>{
      'client_id': accessId,
      'sign': sign,
      't': t,
      'nonce': nonce,
      'sign_method': 'HMAC-SHA256',
      'Content-Type': 'application/json',
      if (withToken) 'access_token': token,
    };
    final uri = Uri.parse('$endpoint$path');
    final http.Response res;
    switch (method) {
      case 'GET':
        res = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 10));
        break;
      case 'POST':
        res = await http
            .post(uri, headers: headers, body: bodyStr)
            .timeout(const Duration(seconds: 10));
        break;
      default:
        throw ArgumentError(method);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    if (j['success'] != true) {
      throw TuyaException('Tuya ${j['code']}: ${j['msg']}');
    }
    return j;
  }

  Future<void> _ensureToken() async {
    if (_token != null && DateTime.now().isBefore(_tokenExpiry)) return;
    _token = null;
    final j =
        await _request('GET', '/v1.0/token?grant_type=1', withToken: false);
    final r = j['result'] as Map<String, dynamic>;
    _token = r['access_token'] as String;
    final expire = (r['expire_time'] as num?)?.toInt() ?? 3600;
    _tokenExpiry = DateTime.now().add(Duration(seconds: expire - 60));
  }

  Future<Map<String, dynamic>> _authed(String method, String path,
      {Object? body}) async {
    await _ensureToken();
    try {
      return await _request(method, path, body: body);
    } on TuyaException catch (e) {
      // Token vencido o inválido: renovar una vez.
      if (e.message.contains('1010') || e.message.contains('1011')) {
        _token = null;
        await _ensureToken();
        return _request(method, path, body: body);
      }
      rethrow;
    }
  }

  /// Envía comandos al dispositivo. [commands] = {codigo: valor}.
  Future<void> sendCommands(
      String deviceId, Map<String, Object> commands) async {
    await _authed('POST', '/v1.0/iot-03/devices/$deviceId/commands', body: {
      'commands': commands.entries
          .map((e) => {'code': e.key, 'value': e.value})
          .toList(),
    });
  }

  /// Estado actual: {codigo: valor}.
  Future<Map<String, dynamic>> getStatus(String deviceId) async {
    final j = await _authed('GET', '/v1.0/iot-03/devices/$deviceId/status');
    final list = (j['result'] as List).cast<Map<String, dynamic>>();
    return {for (final e in list) e['code'] as String: e['value']};
  }

  /// Funciones (comandos) que acepta el dispositivo, para descubrir los códigos.
  Future<List<Map<String, dynamic>>> getFunctions(String deviceId) async {
    final j = await _authed('GET', '/v1.0/iot-03/devices/$deviceId/functions');
    final r = j['result'] as Map<String, dynamic>;
    return (r['functions'] as List).cast<Map<String, dynamic>>();
  }

  /// Convierte "switch_1:true, switch_2:false" en un mapa de comandos.
  static Map<String, Object> parseCommands(String spec) {
    final out = <String, Object>{};
    for (final part in spec.split(',')) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final i = p.indexOf(':');
      if (i <= 0) throw FormatException('Comando inválido: "$p"');
      final code = p.substring(0, i).trim();
      final raw = p.substring(i + 1).trim();
      Object value;
      if (raw == 'true') {
        value = true;
      } else if (raw == 'false') {
        value = false;
      } else if (num.tryParse(raw) != null) {
        value = num.parse(raw);
      } else {
        value = raw.replaceAll('"', '');
      }
      out[code] = value;
    }
    return out;
  }
}
