import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

void download(String name, Uint8List bytes) {
  final url = web.URL.createObjectURL(
    web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/octet-stream'),
    ),
  );
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  Future<void>.delayed(
    const Duration(minutes: 1),
    () => web.URL.revokeObjectURL(url),
  );
}

void guardPage(bool Function() unsaved) => web.window.addEventListener(
  'beforeunload',
  ((web.Event e) {
    if (unsaved()) e.preventDefault();
  }).toJS,
);
