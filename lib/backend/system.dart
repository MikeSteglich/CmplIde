/// Other programs started by the app: manual, second window.
library;

import 'system_stub.dart' if (dart.library.io) 'system_io.dart' as impl;

abstract class SystemActions {
  /// manual of CMPL in the browser, false if there is none
  Future<bool> openManual();

  /// shell with the CMPL runtime in the path, null if there is none
  Future<void> Function()? get openShell;
  Future<void> newWindow();
}

SystemActions createSystemActions() => impl.createSystemActions();
