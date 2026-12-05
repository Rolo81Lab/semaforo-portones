import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

enum OnvifEventKind { person, motion, other }

class OnvifEvent {
  final OnvifEventKind kind;
  final bool active;
  final String topic;
  final Map<String, String> data;
  OnvifEvent(this.kind, this.active, this.topic, this.data);

  @override
  String toString() =>
      '$topic ${data.entries.map((e) => '${e.key}=${e.value}').join(' ')}';
}

/// Escucha eventos ONVIF de una cámara (PullPoint). Las Tapo usan el puerto 2020.
class OnvifEventListener {
  final String host;
  final int port;
  final String user;
  final String password;
  final void Function(OnvifEvent) onEvent;
  final void Function(String status, {bool error}) onStatus;

  bool _running = false;
  Duration _clockOffset = Duration.zero;
  String? _subscriptionAddress;
  DateTime _subscriptionRenewAt = DateTime.fromMillisecondsSinceEpoch(0);
  final http.Client _client = http.Client();

  OnvifEventListener({
    required this.host,
    required this.port,
    required this.user,
    required this.password,
    required this.onEvent,
    required this.onStatus,
  });

  String get _deviceUrl => 'http://$host:$port/onvif/device_service';
  String get _eventsUrl => 'http://$host:$port/onvif/service';

  static final _rnd = Random.secure();

  void start() {
    if (_running) return;
    _running = true;
    _loop();
  }

  Future<void> stop() async {
    _running = false;
    final addr = _subscriptionAddress;
    _subscriptionAddress = null;
    if (addr != null) {
      try {
        await _soap(
          addr,
          'http://docs.oasis-open.org/wsn/bw-2/SubscriptionManager/UnsubscribeRequest',
          '<wsnt:Unsubscribe/>',
          to: addr,
        ).timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    _client.close();
  }

  Future<void> _loop() async {
    var backoff = 2;
    while (_running) {
      try {
        if (_subscriptionAddress == null ||
            DateTime.now().isAfter(_subscriptionRenewAt)) {
          onStatus('Conectando…');
          await _syncClock();
          await _subscribe();
          onStatus('Conectada');
          backoff = 2;
        }
        await _pull();
      } catch (e) {
        _subscriptionAddress = null;
        if (!_running) break;
        onStatus('Sin conexión: ${_short(e)}', error: true);
        await Future.delayed(Duration(seconds: backoff));
        backoff = min(backoff * 2, 60);
      }
    }
  }

  String _short(Object e) {
    final s = e.toString();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  /// Ajusta la diferencia de hora con la cámara (la firma ONVIF depende de la hora).
  Future<void> _syncClock() async {
    try {
      final res = await _client
          .post(Uri.parse(_deviceUrl),
              headers: {'Content-Type': 'application/soap+xml; charset=utf-8'},
              body: _envelope('',
                  '<tds:GetSystemDateAndTime xmlns:tds="http://www.onvif.org/ver10/device/wsdl"/>'))
          .timeout(const Duration(seconds: 5));
      final doc = XmlDocument.parse(res.body);
      final utc = doc.descendants
          .whereType<XmlElement>()
          .firstWhere((e) => e.localName == 'UTCDateTime');
      int v(String name) => int.parse(utc.descendants
          .whereType<XmlElement>()
          .firstWhere((e) => e.localName == name)
          .innerText);
      final cam = DateTime.utc(
          v('Year'), v('Month'), v('Day'), v('Hour'), v('Minute'), v('Second'));
      _clockOffset = cam.difference(DateTime.now().toUtc());
    } catch (_) {
      _clockOffset = Duration.zero;
    }
  }

  String _securityHeader() {
    final nonce = List<int>.generate(16, (_) => _rnd.nextInt(256));
    final created = DateTime.now()
        .toUtc()
        .add(_clockOffset)
        .toIso8601String()
        .replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
    final digest = base64.encode(sha1.convert(
        [...nonce, ...utf8.encode(created), ...utf8.encode(password)]).bytes);
    return '''
<wsse:Security s:mustUnderstand="1" xmlns:wsse="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd" xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
  <wsse:UsernameToken>
    <wsse:Username>${_esc(user)}</wsse:Username>
    <wsse:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">$digest</wsse:Password>
    <wsse:Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">${base64.encode(nonce)}</wsse:Nonce>
    <wsu:Created>$created</wsu:Created>
  </wsse:UsernameToken>
</wsse:Security>''';
  }

  String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  String _envelope(String header, String body) =>
      '''<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:a="http://www.w3.org/2005/08/addressing" xmlns:tev="http://www.onvif.org/ver10/events/wsdl" xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2">
<s:Header>$header</s:Header>
<s:Body>$body</s:Body>
</s:Envelope>''';

  Future<XmlDocument> _soap(String url, String action, String body,
      {String? to, Duration timeout = const Duration(seconds: 10)}) async {
    final header = '${_securityHeader()}'
        '<a:Action s:mustUnderstand="1">$action</a:Action>'
        '<a:To s:mustUnderstand="1">${to ?? url}</a:To>';
    final res = await _client
        .post(Uri.parse(url),
            headers: {
              'Content-Type':
                  'application/soap+xml; charset=utf-8; action="$action"'
            },
            body: _envelope(header, body))
        .timeout(timeout);
    final doc = XmlDocument.parse(res.body);
    final fault = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.localName == 'Fault');
    if (res.statusCode >= 400 || fault.isNotEmpty) {
      final reason = doc.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 'Text' || e.localName == 'faultstring')
          .map((e) => e.innerText)
          .join(' ');
      if (res.statusCode == 401 ||
          reason.toLowerCase().contains('auth') ||
          reason.toLowerCase().contains('sender not authorized')) {
        throw Exception('usuario o contraseña incorrectos');
      }
      throw Exception('HTTP ${res.statusCode} $reason');
    }
    return doc;
  }

  Future<void> _subscribe() async {
    final doc = await _soap(
      _eventsUrl,
      'http://www.onvif.org/ver10/events/wsdl/EventPortType/CreatePullPointSubscriptionRequest',
      '<tev:CreatePullPointSubscription><tev:InitialTerminationTime>PT600S</tev:InitialTerminationTime></tev:CreatePullPointSubscription>',
    );
    final addr = doc.descendants
        .whereType<XmlElement>()
        .firstWhere((e) => e.localName == 'Address')
        .innerText
        .trim();
    // Algunas cámaras devuelven una IP distinta (o interna); forzamos host/puerto.
    final u = Uri.parse(addr);
    _subscriptionAddress =
        u.replace(host: host, port: port, scheme: 'http').toString();
    _subscriptionRenewAt = DateTime.now().add(const Duration(minutes: 8));
  }

  Future<void> _pull() async {
    final addr = _subscriptionAddress!;
    final doc = await _soap(
      addr,
      'http://www.onvif.org/ver10/events/wsdl/PullPointSubscription/PullMessagesRequest',
      '<tev:PullMessages><tev:Timeout>PT20S</tev:Timeout><tev:MessageLimit>20</tev:MessageLimit></tev:PullMessages>',
      timeout: const Duration(seconds: 30),
    );
    for (final n in doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.localName == 'NotificationMessage')) {
      final ev = parseNotification(n);
      if (ev != null) onEvent(ev);
    }
  }

  /// Interpreta un NotificationMessage ONVIF.
  static OnvifEvent? parseNotification(XmlElement n) {
    final topicEl = n.descendants
        .whereType<XmlElement>()
        .where((e) => e.localName == 'Topic');
    final topic = topicEl.isEmpty ? '' : topicEl.first.innerText.trim();
    final data = <String, String>{};
    for (final dataEl in n.descendants
        .whereType<XmlElement>()
        .where((e) => e.localName == 'Data')) {
      for (final item in dataEl.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == 'SimpleItem')) {
        final name = item.getAttribute('Name');
        final value = item.getAttribute('Value');
        if (name != null && value != null) data[name] = value;
      }
    }
    if (topic.isEmpty && data.isEmpty) return null;

    bool isTrue(String v) => v.toLowerCase() == 'true' || v == '1';
    final t = topic.toLowerCase();
    final personKeys = data.keys.where((k) {
      final l = k.toLowerCase();
      return l.contains('people') ||
          l.contains('person') ||
          l.contains('human');
    });
    final isPersonTopic =
        t.contains('people') || t.contains('person') || t.contains('human');

    if (isPersonTopic || personKeys.isNotEmpty) {
      final active = data.values.any(isTrue);
      return OnvifEvent(OnvifEventKind.person, active, topic, data);
    }
    if (t.contains('motion') ||
        t.contains('cellmotion') ||
        data.keys.any((k) => k.toLowerCase().contains('motion'))) {
      final active = data.values.any(isTrue);
      return OnvifEvent(OnvifEventKind.motion, active, topic, data);
    }
    return OnvifEvent(
        OnvifEventKind.other, data.values.any(isTrue), topic, data);
  }
}
