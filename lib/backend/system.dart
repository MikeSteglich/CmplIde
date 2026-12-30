/// The app and other programs: manual, second window, files opened in the Finder or Explorer.
library;

import 'system_stub.dart' if (dart.library.io) 'system_io.dart' as impl;

/// manual of CMPL, made from doc/manual of Cmpl2
const cmplManual = 'cmpl-manual.html';

abstract class SystemActions {
  /// opens the manual [name] of the CMPL runtime (in doc/) in the browser, false if there is none
  Future<bool> openManual(String name);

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
