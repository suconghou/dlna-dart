import 'dart:io';

import 'package:dlna_dart/dlna.dart';
import 'package:test/test.dart';

void main() {
  test(
    'localIpv4Addresses skips loopback and lists unique IPv4 addresses',
    () async {
      final addrs = await localIpv4Addresses();
      final seen = <String>{};
      for (final addr in addrs) {
        expect(addr.type, InternetAddressType.IPv4);
        expect(addr.isLoopback, isFalse);
        expect(addr.address.startsWith('169.254.'), isFalse);
        expect(
          seen.add(addr.address),
          isTrue,
          reason: 'duplicate ${addr.address}',
        );
      }
    },
  );

  test(
    'bindSearchSockets binds each usable IPv4 and skips a failed bind',
    () async {
      final addrs = await localIpv4Addresses();
      expect(addrs, isNotEmpty, reason: 'need at least one non-loopback IPv4');

      final unreachable = InternetAddress('203.0.113.50'); // TEST-NET-3
      final sockets = await bindSearchSockets([...addrs, unreachable]);
      addTearDown(() {
        for (final socket in sockets) {
          socket.close();
        }
      });

      expect(sockets.length, addrs.length);
      final bound = sockets.map((s) => s.address.address).toSet();
      expect(bound, equals(addrs.map((a) => a.address).toSet()));
      expect(bound.contains(unreachable.address), isFalse);
    },
  );

  test('bindSearchSockets returns empty when every bind fails', () async {
    final sockets = await bindSearchSockets([
      InternetAddress('203.0.113.50'),
      InternetAddress('198.51.100.50'),
    ]);
    expect(sockets, isEmpty);
  });
}
