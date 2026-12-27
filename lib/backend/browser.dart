/// What only a browser has: downloads and the question before the page is left.
library;

import 'dart:typed_data';

import 'browser_stub.dart'
    if (dart.library.js_interop) 'browser_web.dart'
    as impl;

void download(String name, Uint8List bytes) => impl.download(name, bytes);

/// asks before the page is closed as long as [unsaved] is true
void guardPage(bool Function() unsaved) => impl.guardPage(unsaved);

/// address the app was loaded from
String get pageOrigin => Uri.base.origin;
