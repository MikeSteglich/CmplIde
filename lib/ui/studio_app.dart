import 'package:flutter/material.dart';

import '../app_state.dart';
import 'theme.dart';
import 'zoom.dart';

/// The app around [home]: light or dark look and size.
class StudioApp extends StatefulWidget {
  final AppState state;
  final Widget home;

  /// called at the start and after every change of the look
  final ValueChanged<Brightness>? onLook;
  const StudioApp({
    super.key,
    required this.state,
    required this.home,
    this.onLook,
  });

  @override
  State<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends State<StudioApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.addListener(_look);
    Ui.dark = _dark;
    widget.onLook?.call(_brightness);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_look);
    super.dispose();
  }

  bool get _dark => switch (widget.state.look) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
  };
  Brightness get _brightness => _dark ? Brightness.dark : Brightness.light;

  @override
  void didChangePlatformBrightness() => _look();

  void _look() {
    if (Ui.dark == _dark) return;
    Ui.dark = _dark;
    widget.onLook?.call(_brightness);
    // the colours are not taken from the context: everything is built again, its state stays
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    rebuild(context as Element);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    themeAnimationDuration: Duration.zero,
    builder: (context, child) => ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => Zoom(zoom: widget.state.zoom, child: child!),
    ),
    home: widget.home,
  );
}
