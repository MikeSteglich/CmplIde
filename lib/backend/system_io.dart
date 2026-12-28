import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'backend_local_io.dart' show findCmplHome;
import 'file_types.dart';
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
  Future<void> newWindow([String? path]) => Process.start(
    Platform.resolvedExecutable,
    [path ?? '--new'],
    mode: ProcessStartMode.detached,
  );

  @override
  Future<List<String>> openedFiles(void Function(String path) later) async {
    if (!Platform.isMacOS) return const [];
    const channel = MethodChannel('cmplStudio/files');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'open') later(call.arguments as String);
    });
    return await channel.invokeListMethod<String>('ready') ?? const [];
  }

  @override
  Future<List<String>> registerFiles({
    required String bundle,
    required String model,
  }) async {
    if (!kReleaseMode) return const [];
    try {
      await registerFileTypes(
        program: Platform.resolvedExecutable,
        bundle: bundle,
        model: model,
      );
      return openedByOthers();
    } catch (_) {
      return const []; // not allowed on this computer: files are opened in the app
    }
  }
}
