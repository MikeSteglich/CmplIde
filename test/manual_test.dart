/// The manuals and the terminal of the CMPL runtime and the programs that open them.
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

  test('terminal of Linux: the choice of the system first', () {
    final dir = Directory.systemTemp.createTempSync('terminal');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '/nowhere::${dir.path}';
    (String, List<String>)? find() =>
        LocalSystem.linuxTerminal('/a b/cmplShell', path);
    expect(find(), isNull);
    File('${dir.path}/xterm').createSync();
    expect(find()!.$1, '${dir.path}/xterm');
    expect(find()!.$2, ['-e', '/bin/bash', '/a b/cmplShell']);
    File('${dir.path}/xdg-terminal-exec').createSync();
    expect(find()!.$1, '${dir.path}/xdg-terminal-exec');
    expect(find()!.$2, ['/bin/bash', '/a b/cmplShell']);
  }, testOn: '!windows');

  test('terminal only with the script of the runtime', () {
    expect(LocalSystem(null).openShell, isNull);
    final dir = Directory.systemTemp.createTempSync('shell');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(LocalSystem(dir.path).openShell, isNull);
  });

  // a CMPL distribution must have both manuals, a CMPL built for development has none
  final home = Platform.environment['CMPLHOME'];
  test('manuals and terminal of the distribution', () {
    for (final name in [cmplManual, pyCmplManual]) {
      final text = File('$home/doc/$name').readAsStringSync();
      expect(text, contains('CMPL'));
      expect(text.length, greaterThan(50000), reason: name);
    }
    expect(LocalSystem(home).openShell, isNotNull);
  }, skip: home == null || !Directory('$home/pyCmpl').existsSync());
}
