/// The app and other programs: manual, second window, files opened in the Finder or Explorer.
library;

import 'system_stub.dart' if (dart.library.io) 'system_io.dart' as impl;

abstract class SystemActions {
  /// manual of CMPL in the browser, false if there is none
  Future<bool> openManual();

  /// shell with the CMPL runtime in the path, null if there is none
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
