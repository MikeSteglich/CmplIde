import 'dart:js_interop';
import 'dart:typed_data';

import 'xlsdata.dart';

@JS('createXlsData')
external JSPromise<_Module> _create();

extension type _Module._(JSObject _) implements JSObject {
  @JS('_xd_plan')
  external int plan(int xdat);
  @JS('_xd_cmpldata')
  external int cmpldata(int xdat, int cells);
  @JS('_xd_solution')
  external int solution(int xdat, int cells, int csol);
  @JS('_xd_write')
  external int write(int file, int size, int cells, int result, int resultSize);
  @JS('_xd_free')
  external void xdFree(int p);
  @JS('_malloc')
  external int malloc(int n);
  @JS('_free')
  external void free(int p);
  @JS('UTF8ToString')
  external String toText(int p);
  @JS('stringToNewUTF8')
  external int fromText(String s);
  // re-read after every call: growing memory replaces the views
  @JS('HEAPU8')
  external JSUint8Array get heapU8;
  @JS('HEAP32')
  external JSInt32Array get heap32;
}

Future<XlsDataLib> loadXlsDataLib() async => _WebLib(await _create().toDart);

class _WebLib implements XlsDataLib {
  _WebLib(this._m);
  final _Module _m;

  @override
  String call(String function, List<String> args) {
    final p = [for (final s in args) _m.fromText(s)];
    try {
      return _take(switch (function) {
        'xd_plan' => _m.plan(p[0]),
        'xd_cmpldata' => _m.cmpldata(p[0], p[1]),
        'xd_solution' => _m.solution(p[0], p[1], p[2]),
        _ => throw ArgumentError(function),
      });
    } finally {
      for (final x in p) {
        _m.free(x);
      }
    }
  }

  @override
  (String, Uint8List) write(Uint8List file, String cells) {
    final data = _m.malloc(file.length),
        text = _m.fromText(cells),
        out = _m.malloc(8);
    try {
      _m.heapU8.toDart.setAll(data, file);
      final status = _take(_m.write(data, file.length, text, out, out + 4));
      final heap = _m.heap32.toDart;
      final p = heap[out >> 2].toUnsigned(32), n = heap[(out + 4) >> 2];
      final bytes = p == 0
          ? Uint8List(0)
          : Uint8List.fromList(
              Uint8List.sublistView(_m.heapU8.toDart, p, p + n),
            );
      if (p != 0) _m.xdFree(p);
      return (status, bytes);
    } finally {
      _m.free(data);
      _m.free(text);
      _m.free(out);
    }
  }

  String _take(int p) {
    final s = _m.toText(p);
    _m.xdFree(p);
    return s;
  }
}
