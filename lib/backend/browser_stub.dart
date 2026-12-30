import 'dart:typed_data';

import 'disk.dart';

void download(String name, Uint8List bytes) =>
    throw UnsupportedError('only in the browser');
Future<Picked?> pickFolder() => throw UnsupportedError('only in the browser');
bool get picksFolders => false;
void guardPage(bool Function() unsaved) {}
void setPageLook(bool dark) {}
