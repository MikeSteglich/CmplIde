/// The manual of the CMPL runtime and the program that opens it.
library;

import 'dart:io';

import 'package:cmpl_ide/backend/system.dart';
import 'package:cmpl_ide/backend/system_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('program of each system for a file', () {
    const file = r'C:\Users\Jörg Meier\CmplStudio\doc\cmpl-manual.html';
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

  // Cmpl Studio comes with the manual, a CMPL built for development has none
  final home = Platform.environment['CMPLHOME'];
  test('manual of the package', () {
    final text = File('$home/doc/$cmplManual').readAsStringSync();
    expect(text, contains('CMPL'));
    expect(text.length, greaterThan(50000));
  }, skip: home == null || !Directory('$home/doc').existsSync());
}
