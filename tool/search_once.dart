import 'dart:async';
import 'dart:io';

import 'package:dlna_dart/dlna.dart';

/// Discover for a short window and print found devices.
Future<void> main(List<String> args) async {
  final timeout = Duration(seconds: args.isEmpty ? 6 : int.parse(args.first));
  final searcher = DLNAManager();
  final found = <String, String>{};
  final dm = await searcher.start(reusePort: true);
  final sub = dm.devices.stream.listen((devices) {
    for (final device in devices.values) {
      found[device.info.URLBase] = device.info.friendlyName;
    }
  });
  await Future<void>.delayed(timeout);
  await sub.cancel();
  searcher.stop();
  if (found.isEmpty) {
    stdout.writeln('FOUND none');
    exitCode = 1;
    return;
  }
  found.forEach((urlBase, name) {
    stdout.writeln('FOUND $name $urlBase');
  });
}
