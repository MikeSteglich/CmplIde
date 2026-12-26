import 'dart:io';

import 'package:path/path.dart' as p;

import 'backend_local_io.dart' show findCmplHome;
import 'system.dart';

SystemActions createSystemActions() => LocalSystem(findCmplHome());

class LocalSystem implements SystemActions {
  final String? home;
  LocalSystem(this.home);

  String? _program(String name) {
    if (home == null) return null;
    final file = Platform.isWindows ? '$name.bat' : name;
    for (final dir in [p.join(home!, 'bin'), home!]) {
      if (File(p.join(dir, file)).existsSync()) return p.join(dir, file);
    }
    return null;
  }

  @override
  Future<bool> openManual() async {
    final m = _program('manual');
    if (m == null) return false;
    try {
      await Process.start(m, const [], mode: ProcessStartMode.detached);
      return true;
    } on ProcessException {
      return false;
    }
  }

  @override
  Future<void> Function()? get openShell {
    final shell = _program('cmplShell');
    if (shell == null) return null;
    return () async {
      final (program, args) = Platform.isMacOS
          ? ('open', [shell])
          : Platform.isWindows
          ? ('rundll32', ['url.dll,FileProtocolHandler', shell])
          : (shell, const <String>[]);
      await Process.start(program, args, mode: ProcessStartMode.detached);
    };
  }

  @override
  Future<void> newWindow() => Process.start(Platform.resolvedExecutable, const [
    '--new',
  ], mode: ProcessStartMode.detached);
}
