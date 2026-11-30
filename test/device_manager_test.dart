import 'dart:io';

import 'package:dlna_dart/dlna.dart';
import 'package:test/test.dart';

const _deviceXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>Test Speaker</friendlyName>
    <UDN>uuid:test-speaker</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
        <controlURL>/ctl/AVTransport</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

void main() {
  late HttpServer server;
  late String location;
  late String locationAlias;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response
        ..headers.contentType = ContentType('text', 'xml')
        ..write(_deviceXml);
      await request.response.close();
    });
    final origin = 'http://127.0.0.1:${server.port}';
    location = '$origin/device.xml';
    locationAlias = '$origin/desc.xml';
  });

  tearDown(() async {
    await server.close(force: true);
  });

  String alive(String loc) =>
      'HTTP/1.1 200 OK\r\nLOCATION: $loc\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n';

  String notify(String loc, {bool byebye = false}) =>
      'NOTIFY * HTTP/1.1\r\nLOCATION: $loc\r\nNTS: ${byebye ? 'ssdp:byebye' : 'ssdp:alive'}\r\n\r\n';

  test('DeviceManager deduplicates the same LOCATION', () async {
    final dm = DeviceManager();
    addTearDown(dm.dispose);

    final first = dm.devices.stream.first;
    await dm.onMessage(alive(location));
    await dm.onMessage(notify(location));
    await dm.onMessage(alive(location));
    final devices = await first.timeout(const Duration(seconds: 5));

    expect(devices.length, 1);
    expect(dm.deviceList.length, 1);
    expect(dm.deviceList.values.single.info.friendlyName, 'Test Speaker');
  });

  test(
    'DeviceManager keeps one device when two LOCATION paths share a URLBase',
    () async {
      final dm = DeviceManager();
      addTearDown(dm.dispose);

      await dm.onMessage(alive(location));
      await dm.onMessage(alive(locationAlias));

      expect(dm.deviceList.length, 1);
      expect(dm.deviceList.values.single.info.friendlyName, 'Test Speaker');
    },
  );

  test('DeviceManager removes a device on ssdp:byebye', () async {
    final dm = DeviceManager();
    addTearDown(dm.dispose);

    await dm.onMessage(alive(location));
    expect(dm.deviceList, isNotEmpty);
    await dm.onMessage(notify(location, byebye: true));
    expect(dm.deviceList, isEmpty);
  });
}
