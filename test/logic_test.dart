import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semaforo_app/onvif_events.dart';
import 'package:semaforo_app/tuya_client.dart';
import 'package:xml/xml.dart';

const personMsg = '''
<wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
 <wsnt:Topic Dialect="http://www.onvif.org/ver10/tev/topicExpression/ConcreteSet">tns1:RuleEngine/PeopleDetector/People</wsnt:Topic>
 <wsnt:Message><tt:Message UtcTime="2026-12-04T12:00:00Z" PropertyOperation="Changed">
  <tt:Source><tt:SimpleItem Name="VideoSourceConfigurationToken" Value="vsconf"/></tt:Source>
  <tt:Data><tt:SimpleItem Name="IsPeople" Value="true"/></tt:Data>
 </tt:Message></wsnt:Message>
</wsnt:NotificationMessage>''';

const motionMsg = '''
<wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
 <wsnt:Topic>tns1:RuleEngine/CellMotionDetector/Motion</wsnt:Topic>
 <wsnt:Message><tt:Message><tt:Data><tt:SimpleItem Name="IsMotion" Value="false"/></tt:Data></tt:Message></wsnt:Message>
</wsnt:NotificationMessage>''';

void main() {
  test('detecta persona', () {
    final ev = OnvifEventListener.parseNotification(
        XmlDocument.parse(personMsg).rootElement)!;
    expect(ev.kind, OnvifEventKind.person);
    expect(ev.active, true);
  });

  test('movimiento inactivo', () {
    final ev = OnvifEventListener.parseNotification(
        XmlDocument.parse(motionMsg).rootElement)!;
    expect(ev.kind, OnvifEventKind.motion);
    expect(ev.active, false);
  });

  test('parsea comandos', () {
    expect(TuyaClient.parseCommands('switch_1:true, switch_2:false, mode:red, n:5'),
        {'switch_1': true, 'switch_2': false, 'mode': 'red', 'n': 5});
  });

  test('flujo ONVIF PullPoint contra cámara simulada', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var pulls = 0;
    server.listen((req) async {
      final body = await req.cast<List<int>>().transform(const SystemEncoding().decoder).join();
      String resp;
      if (body.contains('GetSystemDateAndTime')) {
        resp = '<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body><UTCDateTime><Date><Year>2026</Year><Month>12</Month><Day>4</Day></Date><Time><Hour>12</Hour><Minute>0</Minute><Second>0</Second></Time></UTCDateTime></s:Body></s:Envelope>';
      } else if (body.contains('CreatePullPointSubscription')) {
        expect(body, contains('PasswordDigest'));
        resp = '<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body><SubscriptionReference><Address>http://10.0.0.1:2020/event-0_2020</Address></SubscriptionReference></s:Body></s:Envelope>';
      } else {
        expect(req.uri.path, '/event-0_2020');
        pulls++;
        resp = '<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body><PullMessagesResponse>${pulls == 1 ? personMsg : ''}</PullMessagesResponse></s:Body></s:Envelope>';
      }
      req.response.write(resp);
      await req.response.close();
    });
    final events = <OnvifEvent>[];
    final l = OnvifEventListener(
        host: '127.0.0.1', port: server.port, user: 'u', password: 'p',
        onEvent: events.add, onStatus: (s, {error = false}) {});
    l.start();
    await Future.delayed(const Duration(milliseconds: 500));
    await l.stop();
    await server.close(force: true);
    expect(events.where((e) => e.kind == OnvifEventKind.person && e.active).length, 1);
  });
}
