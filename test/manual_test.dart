/// The manuals beside the CMPL runtime and the program that opens them.
library;

import 'dart:io';

import 'package:cmpl_ide/backend/system.dart';
import 'package:cmpl_ide/backend/system_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('program of each system for a file', () {
    const file = r'C:\Users\Jörg Meier\Cmpl2\doc\cmpl-manual.html';
    final (program, args) = LocalSystem.openCommand('windows', file);
    expect(program, 'rundll32');
    expect(args, ['url.dll,FileProtocolHandler', file]);
    expect(LocalSystem.openCommand('macos', '/a b/c.html').$1, 'open');
    expect(LocalSystem.openCommand('linux', '/a b/c.html').$1, 'xdg-open');
  });

  test('no runtime or no manual: false', () async {
    expect(await LocalSystem(null).openManual(cmplManual), isFalse);
    final dir = Directory.systemTemp.createTempSync('manual');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(await LocalSystem(dir.path).openManual(cmplManual), isFalse);
  });

  // a CMPL distribution must have both manuals, a CMPL built for development has none
  final home = Platform.environment['CMPLHOME'];
  test('manuals of the distribution', () {
    for (final name in [cmplManual, pyCmplManual]) {
      final text = File('$home/doc/$name').readAsStringSync();
      expect(text, contains('CMPL'));
      expect(text.length, greaterThan(50000), reason: name);
    }
  }, skip: home == null || !Directory('$home/pyCmpl').existsSync());
}
