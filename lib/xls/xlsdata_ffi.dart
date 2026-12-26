import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'xlsdata.dart';

@Native<Pointer<Utf8> Function(Pointer<Utf8>)>(symbol: 'xd_plan')
external Pointer<Utf8> _plan(Pointer<Utf8> xdat);
@Native<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>)>(
  symbol: 'xd_cmpldata',
)
external Pointer<Utf8> _cmpldata(Pointer<Utf8> xdat, Pointer<Utf8> cells);
@Native<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>)>(
  symbol: 'xd_solution',
)
external Pointer<Utf8> _solution(
  Pointer<Utf8> xdat,
  Pointer<Utf8> cells,
  Pointer<Utf8> csol,
);
@Native<
  Pointer<Utf8> Function(
    Pointer<Uint8>,
    Int32,
    Pointer<Utf8>,
    Pointer<Pointer<Uint8>>,
    Pointer<Int32>,
  )
>(symbol: 'xd_write')
external Pointer<Utf8> _write(
  Pointer<Uint8> file,
  int size,
  Pointer<Utf8> cells,
  Pointer<Pointer<Uint8>> result,
  Pointer<Int32> resultSize,
);
@Native<Void Function(Pointer<Void>)>(symbol: 'xd_free')
external void _free(Pointer<Void> p);

Future<XlsDataLib> loadXlsDataLib() async => _FfiLib();

class _FfiLib implements XlsDataLib {
  @override
  String call(String function, List<String> args) => using((a) {
    final p = [for (final s in args) s.toNativeUtf8(allocator: a)];
    return _take(switch (function) {
      'xd_plan' => _plan(p[0]),
      'xd_cmpldata' => _cmpldata(p[0], p[1]),
      'xd_solution' => _solution(p[0], p[1], p[2]),
      _ => throw ArgumentError(function),
    });
  });

  @override
  (String, Uint8List) write(Uint8List file, String cells) => using((a) {
    final data = a<Uint8>(file.length)
      ..asTypedList(file.length).setAll(0, file);
    final out = a<Pointer<Uint8>>();
    final size = a<Int32>();
    final status = _take(
      _write(data, file.length, cells.toNativeUtf8(allocator: a), out, size),
    );
    final bytes = out.value == nullptr
        ? Uint8List(0)
        : Uint8List.fromList(out.value.asTypedList(size.value));
    if (out.value != nullptr) _free(out.value.cast());
    return (status, bytes);
  });

  String _take(Pointer<Utf8> p) {
    final s = p.toDartString();
    _free(p.cast());
    return s;
  }
}
