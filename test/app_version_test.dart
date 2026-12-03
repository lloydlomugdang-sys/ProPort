import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/constants/app_version.dart';

void main() {
  test('version shown in Settings matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9.]+)\+',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(appVersion, match!.group(1));
  });
}
