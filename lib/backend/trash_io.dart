/// The trash of the system.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// Moves the file [path] (absolute) to the trash; false: there is none for it, and the file stays.
Future<bool> moveToTrash(String path) async {
  try {
    if (Platform.isMacOS) {
      return await const MethodChannel(
            'cmplStudio/files',
          ).invokeMethod<bool>('trash', path) ??
          false;
    }
    if (Platform.isWindows) return _recycle(path);
    final r = await Process.run('gio', ['trash', '--', path]);
    return r.exitCode == 0;
  } on ProcessException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// SHFILEOPSTRUCTW of a 64-bit system
final class _Operation extends Struct {
  external Pointer<Void> window;
  @Uint32()
  external int function;
  external Pointer<Utf16> from;
  external Pointer<Utf16> to;
  @Uint16()
  external int flags;
  @Int32()
  external int aborted;
  external Pointer<Void> names;
  external Pointer<Utf16> title;
}

bool _recycle(String path) => using((a) {
  final run = DynamicLibrary.open('shell32.dll')
      .lookupFunction<
        Int32 Function(Pointer<_Operation>),
        int Function(Pointer<_Operation>)
      >('SHFileOperationW');
  final o = a<_Operation>();
  o.ref
    ..window = nullptr
    ..function =
        3 // delete
    ..from =
        '$path\x00' // a list that ends with an empty name
            .toNativeUtf16(allocator: a)
    ..to = nullptr
    // to the recycle bin, no question, no progress, but a warning if the file would be lost
    ..flags = 0x40 | 0x10 | 0x4 | 0x4000
    ..aborted = 0
    ..names = nullptr
    ..title = nullptr;
  return run(o) == 0 && o.ref.aborted == 0;
});
