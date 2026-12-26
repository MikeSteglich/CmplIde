/// Look of the app: the same colours and sizes as LogisticsLab Studio, denser for the desktop.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

abstract final class Ui {
  static const background = Color(0xFFF4F5F7);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF7F8FA);
  static const border = Color(0xFFE2E5EA);
  static const inputBorder = Color(0xFFCDD2D9);
  static const text = Color(0xFF1A1D21);
  static const textSecondary = Color(0xFF5B6470);
  static const textMuted = Color(0xFF3B424B);
  static const accent = Color(0xFF1D5FD1);
  static const accentLight = Color(0xFFEAF1FD);
  static const ok = Color(0xFF1F8A4C);
  static const warning = Color(0xFFB4690E);
  static const error = Color(0xFFC0362C);
  static const errorLight = Color(0xFFFCECEA);

  static const radius = 6.0;
  static const small = TextStyle(fontSize: 12, color: textSecondary);
  static const sectionLabel = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    color: textSecondary,
  );
  static const tabular = [FontFeature.tabularFigures()];

  static String get monospace => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => 'Menlo',
    TargetPlatform.windows => 'Consolas',
    _ => 'monospace',
  };
}

ThemeData buildTheme() {
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Ui.radius),
    borderSide: const BorderSide(color: Ui.inputBorder),
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Ui.radius),
  );
  const size = Size(0, 34);
  const padding = EdgeInsets.symmetric(horizontal: 14);
  final base = Typography.blackMountainView.apply(
    bodyColor: Ui.text,
    displayColor: Ui.text,
  );
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Ui.accent,
      surface: Ui.surface,
    ).copyWith(primary: Ui.accent),
    scaffoldBackgroundColor: Ui.background,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    dividerTheme: const DividerThemeData(
      color: Ui.border,
      space: 1,
      thickness: 1,
    ),
    textTheme: base.copyWith(
      bodyMedium: base.bodyMedium?.copyWith(fontSize: 13),
      bodyLarge: base.bodyLarge?.copyWith(fontSize: 13),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Ui.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: const BorderSide(color: Ui.accent, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: size,
        padding: padding,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: size,
        padding: padding,
        foregroundColor: Ui.text,
        side: const BorderSide(color: Ui.inputBorder),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: size,
        padding: padding,
        foregroundColor: Ui.text,
        shape: shape,
      ),
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Ui.surface),
        elevation: WidgetStatePropertyAll(4),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      textStyle: const TextStyle(fontSize: 12, color: Ui.text),
      decoration: BoxDecoration(
        color: Ui.surface,
        borderRadius: BorderRadius.circular(Ui.radius),
        border: Border.all(color: Ui.border),
      ),
    ),
  );
}
