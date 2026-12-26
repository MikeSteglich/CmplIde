/// Cmpl Studio - models of CMPL and their data: editing, computing, results.
library;

import 'dart:io' show Directory;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'backend/system.dart';
import 'ui/main_screen.dart';
import 'ui/theme.dart';
import 'ui/zoom.dart';

/// args: model file to open, --new: without the last project
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(1280, 860),
      minimumSize: Size(820, 560),
      center: true,
      title: appName,
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );
  await windowManager.setPreventClose(true);
  final state = await AppState.create();
  final file = args.where((a) => !a.startsWith('-')).firstOrNull;
  final last = state.recent.firstOrNull;
  runApp(
    CmplStudio(
      state: state,
      system: createSystemActions(),
      open:
          file ??
          (args.contains('--new') ||
                  last == null ||
                  !Directory(last).existsSync()
              ? null
              : last),
    ),
  );
}

class CmplStudio extends StatefulWidget {
  final AppState state;
  final SystemActions? system;
  final String? open; // file or folder
  const CmplStudio({super.key, required this.state, this.system, this.open});

  @override
  State<CmplStudio> createState() => _CmplStudioState();
}

class _CmplStudioState extends State<CmplStudio> with WindowListener {
  final _screen = GlobalKey<MainScreenState>();
  String _title = appName;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    widget.state.addListener(_setTitle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.open != null) _screen.currentState?.openPath(widget.open!);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    widget.state.removeListener(_setTitle);
    super.dispose();
  }

  void _setTitle() {
    final s = widget.state;
    final title = s.directory == null
        ? appName
        : '${s.projectName}${s.unsaved.isEmpty ? '' : ' •'} – $appName';
    if (title == _title) return;
    _title = title;
    windowManager.setTitle(title);
  }

  bool _closing = false;

  @override
  Future<void> onWindowClose() async {
    if (_closing) return;
    _closing = true;
    final ok = await _screen.currentState?.leave() ?? true;
    _closing = false;
    if (ok) await windowManager.destroy();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    builder: (context, child) => ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => Zoom(zoom: widget.state.zoom, child: child!),
    ),
    home: MainScreen(key: _screen, state: widget.state, system: widget.system),
  );
}
