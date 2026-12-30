import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'bundle.dart';
import 'disk.dart';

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

bool get picksFolders => web.HTMLInputElement().has('webkitdirectory');

Future<Picked?> pickFolder() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..webkitdirectory = true;
  input.style.display = 'none';
  web.document.body!.append(input); // some browsers need it in the page
  final done = Completer<void>();
  void end(web.Event _) {
    if (!done.isCompleted) done.complete();
  }

  input
    ..addEventListener('change', end.toJS)
    ..addEventListener('cancel', end.toJS)
    ..click();
  await done.future;
  final list = input.files;
  final result = <FolderFile>[];
  var folder = '';
  for (var i = 0; i < (list?.length ?? 0); i++) {
    final f = list!.item(i)!;
    final parts = f.webkitRelativePath.split('/');
    folder = parts.first;
    if (parts.any((x) => x.startsWith('.'))) continue;
    result.add(
      FolderFile(
        parts.skip(1).join('/'),
        () async => (await f.arrayBuffer().toDart).toDart.asUint8List(),
      ),
    );
  }
  input.remove();
  return folder.isEmpty ? null : Picked(folder, result);
}

void guardPage(bool Function() unsaved) => web.window.addEventListener(
  'beforeunload',
  ((web.Event e) {
    if (unsaved()) e.preventDefault();
  }).toJS,
);

void setPageLook(bool dark) => web.document.documentElement!.setAttribute(
  'data-look',
  dark ? 'dark' : 'light',
);
