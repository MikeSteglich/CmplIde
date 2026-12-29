/// The app and other programs: manual, second window, files opened in the Finder or Explorer.
library;

import 'system_stub.dart' if (dart.library.io) 'system_io.dart' as impl;

/// manuals, made from doc/manual of Cmpl2 and pyCmpl
const cmplManual = 'cmpl-manual.html', pyCmplManual = 'pycmpl-manual.html';

abstract class SystemActions {
  /// opens a manual of the CMPL runtime (doc/[name]) in the browser, false if there is none
  Future<bool> openManual(String name);

  /// opens a terminal in which cmpl and pyCmpl of the CMPL runtime can be used, null if there is no runtime
  Future<void> Function()? get openShell;

  /// second window, with the file [path]
  Future<void> newWindow([String? path]);

  /// Files the user has opened with the app in the Finder, for example by a double click; [later]: is called for those
  /// that follow. Windows and Linux start the app with the file instead.
  Future<List<String>> openedFiles(void Function(String path) later);

  /// A double click on bundles and models starts this program, if no other copy of the app does it. Returns the endings
  /// for which the user has chosen another program.
  Future<List<String>> registerFiles({
    required String bundle,
    required String model,
  });
}

SystemActions createSystemActions() => impl.createSystemActions();
