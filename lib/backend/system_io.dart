import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'backend.dart';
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
  Future<bool> openManual(String name) async {
    if (home == null) return false;
    final file = p.normalize(p.absolute(p.join(home!, 'doc', name)));
    if (!File(file).existsSync()) return false;
    final (program, args) = openCommand(Platform.operatingSystem, file);
    try {
      await Process.start(program, args, mode: ProcessStartMode.detached);
      return true;
    } on ProcessException {
      return false;
    }
  }

  /// starts the program of the system for a file
  static (String, List<String>) openCommand(String system, String file) =>
      switch (system) {
        'macos' => ('open', [file]),
        'windows' => ('rundll32', ['url.dll,FileProtocolHandler', file]),
        _ => ('xdg-open', [file]),
      };

  @override
  Future<void> Function()? get openShell {
    final shell = _program('cmplShell');
    if (shell == null) return null;
    return () async {
      final (program, args) = Platform.isLinux
          ? linuxTerminal(shell, Platform.environment['PATH'] ?? '') ??
                (throw const BackendException('terminal.missing'))
          : openCommand(Platform.operatingSystem, shell);
      await Process.start(program, args, mode: ProcessStartMode.detached);
    };
  }

  /// Linux has no command for "the terminal": the first one found in [path] that runs the script [shell], the choice of
  /// the system before the terminals of the desktops.
  static (String, List<String>)? linuxTerminal(String shell, String path) {
    for (final (name, option) in const [
      ('xdg-terminal-exec', null),
      ('x-terminal-emulator', '-e'),
      ('gnome-terminal', '--'),
      ('ptyxis', '--'),
      ('kgx', '--'),
      ('konsole', '-e'),
      ('xfce4-terminal', '-x'),
      ('mate-terminal', '-x'),
      ('kitty', null),
      ('alacritty', '-e'),
      ('foot', null),
      ('xterm', '-e'),
    ]) {
      for (final dir in path.split(':')) {
        final program = p.join(dir, name);
        if (dir.isEmpty || !File(program).existsSync()) continue;
        // bash as a word of its own: some terminals take a single word as a command line and split it at blanks
        return (program, [?option, '/bin/bash', shell]);
      }
    }
    return null;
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
