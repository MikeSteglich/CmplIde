import 'dart:io';

import 'package:cmpl_ide/backend/file_types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Double click on bundles and models, in a place of its own instead of the settings of the user.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('types'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<bool> register(File program, String place) => registerFileTypes(
    program: program.path,
    bundle: 'CMPL-Mappe',
    model: 'CMPL-Modell',
    place: place,
  );

  /// a program with blanks and other letters, as in the packages; the first one stays registered as long as it exists
  Future<void> twoPrograms(String place, String? Function() registered) async {
    final first = File(p.join(dir.path, 'Müller 1', 'Cmpl Studio'))
      ..createSync(recursive: true);
    final second = File(p.join(dir.path, 'other', 'Cmpl Studio'))
      ..createSync(recursive: true);
    expect(await register(first, place), isTrue);
    expect(registered(), contains(first.path));
    expect(await register(second, place), isFalse);
    expect(registered(), contains(first.path));
    first.deleteSync();
    expect(await register(second, place), isTrue);
    expect(registered(), contains(second.path));
  }

  test('Linux', () async {
    final file = File(
      p.join(dir.path, 'applications', 'org.coliop.cmpl_ide.desktop'),
    );
    await twoPrograms(dir.path, () => file.readAsStringSync());
    expect(file.readAsStringSync(), contains('Exec="${dir.path}/other/'));
    expect(
      File(
        p.join(dir.path, 'mime', 'packages', 'cmpl-studio.xml'),
      ).readAsStringSync(),
      contains('*.cmplz'),
    );
  }, skip: !Platform.isLinux);

  test('Windows', () async {
    const key = r'Software\CmplStudioTest';
    addTearDown(() => Process.run('reg', ['delete', 'HKCU\\$key', '/f']));
    // the choice of the user
    expect(openedByOthers(place: key), isEmpty);
    for (final (id, others) in [
      (r'Applications\notepad.exe', ['.cmpl']),
      ('CmplStudio.Model', <String>[]),
    ]) {
      await Process.run('reg', [
        ...['add', 'HKCU\\$key\\.cmpl\\UserChoice', '/v', 'ProgId'],
        ...['/d', id, '/f'],
      ]);
      expect(openedByOthers(place: key), others);
    }
    await twoPrograms(
      key,
      () => registryText('$key\\CmplStudio.Bundle\\shell\\open\\command'),
    );
    expect(registryText('$key\\.cmplz'), 'CmplStudio.Bundle');
    expect(registryText('$key\\.cmpl'), 'CmplStudio.Model');
    expect(
      registryText('$key\\.cmpl\\OpenWithProgids', 'CmplStudio.Model'),
      '',
    );
  }, skip: !Platform.isWindows);
}
