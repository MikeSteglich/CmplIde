/// Cmpl Studio - models of CMPL and their data: editing, computing, results.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'backend/browser.dart';
import 'backend/system.dart';
import 'ui/main_screen.dart';
import 'ui/studio_app.dart';

/// args: model file to open, --new: without the last project
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) await _showWindow();
  final state = await AppState.create();
  if (kIsWeb) guardPage(() => state.unsaved.isNotEmpty);
  final file = args.where((a) => !a.startsWith('-')).firstOrNull;
  final last = args.contains('--new') ? null : await state.lastOpened();
  runApp(
    CmplStudio(
      state: state,
      system: kIsWeb ? null : createSystemActions(),
      open: file ?? last,
    ),
  );
}

Future<void> _showWindow() async {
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
    if (!kIsWeb) windowManager.addListener(this);
    widget.state.addListener(_setTitle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _opening = _openFirst();
    });
  }

  /// the file or folder that is just being opened
  Future<void> _opening = Future.value();

  Future<void> _openFirst() async {
    var path = widget.open;
    if (widget.system case final system?) {
      final files = await system.openedFiles(_openLater);
      if (files.isNotEmpty) path = files.first;
      for (final f in files.skip(1)) {
        await system.newWindow(f);
      }
    }
    if (path != null) await _screen.currentState?.openPath(path);
    if (widget.system case final system?) {
      final s = widget.state.strings;
      final others = await system.registerFiles(
        bundle: s('type.bundle'),
        model: s('type.model'),
      );
      // not part of opening, which goes on behind the note
      unawaited(_screen.currentState?.tellOthers(others));
    }
  }

  /// A file opened in the Finder while the app is running. It does not take the place of what is in the window.
  Future<void> _openLater(String path) => _opening = _opening.then((_) async {
    await windowManager.show();
    await windowManager.focus();
    if (widget.state.shows(path)) return;
    if (widget.state.directory == null) {
      await _screen.currentState?.openPath(path);
    } else {
      await widget.system!.newWindow(path);
    }
  });

  @override
  void dispose() {
    if (!kIsWeb) windowManager.removeListener(this);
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
    if (kIsWeb) {
      SystemChrome.setApplicationSwitcherDescription(
        ApplicationSwitcherDescription(label: title),
      );
    } else {
      windowManager.setTitle(title);
    }
  }

  bool _closing = false;

  @override
  Future<void> onWindowClose() async {
    if (_closing) return;
    _closing = true;
    final ok = await _screen.currentState?.leaveApp() ?? true;
    _closing = false;
    if (ok) await windowManager.destroy();
  }

  @override
  Widget build(BuildContext context) => StudioApp(
    state: widget.state,
    onLook: _setLook,
    home: MainScreen(key: _screen, state: widget.state, system: widget.system),
  );

  /// title bar of the window, in the browser the colour of the page
  void _setLook(Brightness b) {
    if (kIsWeb) {
      setPageLook(dark: b == Brightness.dark);
    } else {
      windowManager.setBrightness(b);
    }
  }
}
