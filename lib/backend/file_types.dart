/// Makes Windows and Linux open bundles and models with this program after a double click. The packages have no
/// installer, so the app does it itself, for the current user only. On macOS the Info.plist of the app says it.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// Bundles and models are opened by the app from then on, unless the user has chosen another program. Nothing changes
/// as long as the program registered before exists, so a second copy of the app does not take its place.
Future<bool> registerFileTypes({
  required String program,
  required String bundle,
  required String model,

  /// for tests: key below HKEY_CURRENT_USER, or folder for the data of the user
  String? place,
}) async => Platform.isWindows
    ? _windows(program, bundle, model, place ?? r'Software\Classes')
    : Platform.isLinux
    ? _linux(program, bundle, model, place)
    : false;

//*********** Windows ************

typedef _SetC =
    Int32 Function(
      IntPtr,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Uint32,
      Pointer<Void>,
      Uint32,
    );
typedef _Set =
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Void>, int);
typedef _GetC =
    Int32 Function(
      IntPtr,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Uint32,
      Pointer<Uint32>,
      Pointer<Void>,
      Pointer<Uint32>,
    );
typedef _Get =
    int Function(
      int,
      Pointer<Utf16>,
      Pointer<Utf16>,
      int,
      Pointer<Uint32>,
      Pointer<Void>,
      Pointer<Uint32>,
    );

const _currentUser = 0x80000001 - 0x100000000; // HKEY_CURRENT_USER
const _string = 1; // REG_SZ

/// text in the registry of the user, null if there is none; [name] empty: the standard value of the key
String? registryText(String key, [String name = '']) => using((a) {
  final get = DynamicLibrary.open(
    'advapi32.dll',
  ).lookupFunction<_GetC, _Get>('RegGetValueW');
  final size = a<Uint32>()..value = 8192;
  final data = a<Uint8>(size.value);
  final error = get(
    _currentUser,
    key.toNativeUtf16(allocator: a),
    name.toNativeUtf16(allocator: a),
    2, // RRF_RT_REG_SZ
    nullptr,
    data.cast(),
    size,
  );
  return error == 0 ? data.cast<Utf16>().toDartString() : null;
});

void _setText(String key, String text, [String name = '']) => using((a) {
  final set = DynamicLibrary.open(
    'advapi32.dll',
  ).lookupFunction<_SetC, _Set>('RegSetKeyValueW');
  final error = set(
    _currentUser,
    key.toNativeUtf16(allocator: a),
    name.toNativeUtf16(allocator: a),
    _string,
    text.toNativeUtf16(allocator: a).cast(),
    (text.length + 1) * 2,
  );
  if (error != 0) throw OSError(key, error);
});

bool _windows(String program, String bundle, String model, String root) {
  const types = {'.cmplz': 'CmplStudio.Bundle', '.cmpl': 'CmplStudio.Model'};
  final old = registryText(
    '$root\\${types['.cmplz']}\\shell\\open\\command',
  )?.split('"').elementAtOrNull(1);
  if (old != null && File(old).existsSync()) return false;
  for (final MapEntry(key: ending, value: id) in types.entries) {
    _setText('$root\\$id', ending == '.cmplz' ? bundle : model);
    _setText('$root\\$id\\DefaultIcon', '"$program",0');
    _setText('$root\\$id\\shell\\open\\command', '"$program" "%1"');
    _setText('$root\\$ending\\OpenWithProgids', '', id);
    _setText('$root\\$ending', id);
  }
  // the Explorer reads the entries again: SHCNE_ASSOCCHANGED
  DynamicLibrary.open('shell32.dll').lookupFunction<
    Void Function(Int32, Uint32, Pointer<Void>, Pointer<Void>),
    void Function(int, int, Pointer<Void>, Pointer<Void>)
  >('SHChangeNotify')(0x08000000, 0, nullptr, nullptr);
  return true;
}

/// Endings for which the user has chosen another program in Windows. This choice comes first and belongs to the user, so
/// it is only read. [place]: for tests
List<String> openedByOthers({
  String place = r'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts',
}) => [
  if (Platform.isWindows)
    for (final ending in ['.cmplz', '.cmpl'])
      if (registryText('$place\\$ending\\UserChoice', 'ProgId') case final id?
          when !id.startsWith('CmplStudio.') && !id.contains('Cmpl Studio.exe'))
        ending,
];

//*********** Linux ************

const _desktop = 'org.coliop.cmpl_ide.desktop';
const _programKey = 'X-CmplStudio-Program=';

Future<bool> _linux(
  String program,
  String bundle,
  String model,
  String? place,
) async {
  final env = Platform.environment;
  final home = env['HOME'];
  final data =
      place ??
      env['XDG_DATA_HOME'] ??
      (home == null ? null : p.join(home, '.local', 'share'));
  if (data == null || data.isEmpty) return false;
  final desktop = File(p.join(data, 'applications', _desktop));
  if (await desktop.exists()) {
    final old = (await desktop.readAsLines())
        .where((l) => l.startsWith(_programKey))
        .firstOrNull
        ?.substring(_programKey.length);
    if (old != null && File(old).existsSync()) return false;
  }
  // quoted as the Desktop Entry Specification asks for: first the argument, then the text of the entry
  final quoted = program
      .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
      .replaceAll(r'\', r'\\')
      .replaceAll('%', '%%');
  final icon = p.join(
    p.dirname(program),
    'data/flutter_assets/assets/icon/cmpl_studio.png',
  );
  await desktop.parent.create(recursive: true);
  await desktop.writeAsString('''
[Desktop Entry]
Type=Application
Name=Cmpl Studio
Exec="$quoted" %f
Icon=$icon
Categories=Development;Math;
MimeType=application/x-cmpl-bundle;text/x-cmpl;
StartupWMClass=org.coliop.cmpl_ide
$_programKey$program
''');
  String xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
  final types = File(p.join(data, 'mime', 'packages', 'cmpl-studio.xml'));
  await types.parent.create(recursive: true);
  await types.writeAsString('''
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="application/x-cmpl-bundle">
    <comment>${xml(bundle)}</comment>
    <glob pattern="*.cmplz"/>
  </mime-type>
  <mime-type type="text/x-cmpl">
    <comment>${xml(model)}</comment>
    <sub-class-of type="text/plain"/>
    <glob pattern="*.cmpl"/>
  </mime-type>
</mime-info>
''');
  if (place != null) return true;
  for (final (program, args) in [
    ('update-mime-database', [p.join(data, 'mime')]),
    ('update-desktop-database', [p.join(data, 'applications')]),
    (
      'xdg-mime',
      ['default', _desktop, 'application/x-cmpl-bundle', 'text/x-cmpl'],
    ),
  ]) {
    try {
      await Process.run(program, args);
    } on ProcessException {
      // not every system has all of them
    }
  }
  return true;
}
