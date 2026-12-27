import 'dart:typed_data';

import 'bundle.dart';

void download(String name, Uint8List bytes) =>
    throw UnsupportedError('only in the browser');
Future<(String, List<FolderFile>)?> pickFolder() =>
    throw UnsupportedError('only in the browser');
void guardPage(bool Function() unsaved) {}
