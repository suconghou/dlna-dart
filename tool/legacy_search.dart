import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Pre-fix behavior: send M-SEARCH only from a 0.0.0.0 socket.
Future<void> main(List<String> args) async {
  final timeout = Duration(seconds: args.isEmpty ? 6 : int.parse(args.first));
  final group = InternetAddress('239.255.255.250');
  final client = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final found = <String>{};
  final sub = client.listen((event) {
    if (event != RawSocketEvent.read) return;
    while (true) {
      final d = client.receive();
      if (d == null) break;
      final text = String.fromCharCodes(d.data);
      for (final line in text.split('\n')) {
        if (line.toUpperCase().startsWith('LOCATION:')) {
          found.add(line.split(':').skip(1).join(':').trim());
        }
      }
    }
  });

  void send() {
    for (final st in [
      'ssdp:all',
      'urn:schemas-upnp-org:device:MediaRenderer:1',
    ]) {
      client.send(
        utf8.encode(
          'M-SEARCH * HTTP/1.1\r\n'
          'HOST: 239.255.255.250:1900\r\n'
          'ST: $st\r\n'
          'MX: 1\r\n'
          'MAN: "ssdp:discover"\r\n\r\n',
        ),
        group,
        1900,
      );
    }
  }

  send();
  final timer = Timer.periodic(const Duration(seconds: 2), (_) => send());
  await Future<void>.delayed(timeout);
  timer.cancel();
  await sub.cancel();
  client.close();
  if (found.isEmpty) {
    stdout.writeln('LEGACY FOUND none');
    exitCode = 1;
    return;
  }
  for (final loc in found) {
    stdout.writeln('LEGACY FOUND $loc');
  }
}
