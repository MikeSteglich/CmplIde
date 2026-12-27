/// Cmpl Studio - models of CMPL and their data: editing, computing, results.
library;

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
  final last = args.contains('--new') ? null : state.recent.firstOrNull;
  runApp(
    CmplStudio(
      state: state,
      system: kIsWeb ? null : createSystemActions(),
      open:
          file ??
          (last != null && await state.projectExists(last) ? last : null),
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
      if (widget.open != null) _screen.currentState?.openPath(widget.open!);
    });
  }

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
    final ok = await _screen.currentState?.leave() ?? true;
    _closing = false;
    if (ok) await windowManager.destroy();
  }

  @override
  Widget build(BuildContext context) => StudioApp(
    state: widget.state,
    onLook: _setLook,
    home: MainScreen(key: _screen, state: widget.state, system: widget.system),
  );

  /// title bar of the window
  void _setLook(Brightness b) {
    if (!kIsWeb) windowManager.setBrightness(b);
  }
}
