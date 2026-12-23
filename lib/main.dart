import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'screens/main_window.dart';

/// Dart port of Coliop's Main.cpp/ColiopApp: creates the application,
/// applies the initial window geometry and (if a .cmpl file was passed on
/// the command line, e.g. via "open with") opens it right away.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  const windowOptions = WindowOptions(
    size: Size(1200, 800),
    minimumSize: Size(700, 500),
    center: true,
    title: 'Cmpl Studio',
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();

    final size = await windowManager.getSize();
    if (size.width < 1200 || size.height < 750) {
      await windowManager.maximize();
    }
  });

  final initialFile =
      args.isNotEmpty && args.first.toLowerCase().endsWith('.cmpl')
          ? args.first
          : null;

  runApp(CmplIdeApp(initialFile: initialFile));
}

class CmplIdeApp extends StatelessWidget {
  const CmplIdeApp({super.key, this.initialFile});

  final String? initialFile;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cmpl Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      home: MainWindow(initialFile: initialFile),
    );
  }
}
