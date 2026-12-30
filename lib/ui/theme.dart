/// Look of the app: the same colours and sizes as LogisticsLab Studio, denser for the desktop.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

abstract final class Ui {
  /// dark look, set by StudioApp, which then builds the whole window again
  static bool dark = false;
  static Color _c(int light, int dark) => Color(Ui.dark ? dark : light);

  static Color get background => _c(0xFFF4F5F7, 0xFF16181C);
  static Color get surface => _c(0xFFFFFFFF, 0xFF1E2126);
  static Color get menuBar => _c(0xFFF1F3F6, 0xFF25292F);
  static Color get menu => _c(0xFFFFFFFF, 0xFF2B3038);
  static Color get surfaceAlt => _c(0xFFF7F8FA, 0xFF262A31);
  static Color get border => _c(0xFFE2E5EA, 0xFF363C45);
  static Color get inputBorder => _c(0xFFCDD2D9, 0xFF4E5663);
  static Color get text => _c(0xFF1A1D21, 0xFFE6E8EB);
  static Color get textSecondary => _c(0xFF5B6470, 0xFFA3ABB6);
  static Color get textMuted => _c(0xFF3B424B, 0xFFC6CCD4);
  static Color get accent => _c(0xFF1D5FD1, 0xFF7AAAF8);
  static Color get accentLight => _c(0xFFEAF1FD, 0xFF27395A);
  static Color get ok => _c(0xFF1F8A4C, 0xFF5CC489);
  static Color get warning => _c(0xFFB4690E, 0xFFE2A552);
  static Color get error => _c(0xFFC0362C, 0xFFF28B82);
  static Color get errorLight => _c(0xFFFCECEA, 0xFF46282A);
  static Color get warningLight => _c(0xFFFFF6E5, 0xFF3D3220);

  /// text on a button in accent or error colour
  static Color get onAccent => _c(0xFFFFFFFF, 0xFF10192A);
  static Color get faint => _c(0xFF9AA3AE, 0xFF717A87);
  static Color get selection => _c(0x401D5FD1, 0x507AAAF8);
  static Color get cells => _c(0x261D5FD1, 0x337AAAF8);

  /// [font] of a cell on [fill], both as in the Excel file or null: legible in the dark look, too
  static Color cellText(Color? font, Color? fill) {
    if (!dark) return font ?? text;
    final back = (fill ?? surface).computeLuminance();
    final f = font ?? const Color(0xFF1A1D21), l = f.computeLuminance();
    final contrast = l > back
        ? (l + 0.05) / (back + 0.05)
        : (back + 0.05) / (l + 0.05);
    if (contrast >= 4) return f;
    if (font == null) return text;
    final hsl = HSLColor.fromColor(f);
    // the same colour, but light on dark cells and dark on light ones
    return hsl.withLightness(back < 0.2 ? 0.78 : 0.22).toColor();
  }

  static const radius = 6.0;

  /// tablets and phones, also in their browsers: menus are used with the finger
  static bool get touch => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.android => true,
    _ => false,
  };

  /// height of an entry in a menu
  static double get menuItem => touch ? 40 : 30;

  /// text of menus and of the toolbar, without a colour: buttons grey it out themselves
  static const menuText = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );
  static TextStyle get small => TextStyle(fontSize: 12, color: textSecondary);
  static TextStyle get sectionLabel => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    color: textSecondary,
  );
  static const tabular = [FontFeature.tabularFigures()];

  static String get monospace => switch (defaultTargetPlatform) {
    _ when kIsWeb => 'Roboto Mono',
    TargetPlatform.macOS || TargetPlatform.iOS => 'Menlo',
    TargetPlatform.windows => 'Consolas',
    _ => 'monospace',
  };
}

ThemeData buildTheme() {
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Ui.radius),
    borderSide: BorderSide(color: Ui.inputBorder),
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Ui.radius),
  );
  final menuShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Ui.radius),
    side: BorderSide(color: Ui.border),
  );
  const menuShadow = Color(0x66000000);
  const size = Size(0, 34);
  const padding = EdgeInsets.symmetric(horizontal: 14);
  final base =
      (Ui.dark ? Typography.whiteMountainView : Typography.blackMountainView)
          .apply(bodyColor: Ui.text, displayColor: Ui.text);
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF1D5FD1),
      brightness: Ui.dark ? Brightness.dark : Brightness.light,
      surface: Ui.surface,
    ).copyWith(primary: Ui.accent, onPrimary: Ui.onAccent, onSurface: Ui.text),
    scaffoldBackgroundColor: Ui.background,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    dividerTheme: DividerThemeData(color: Ui.border, space: 1, thickness: 1),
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
        borderSide: BorderSide(color: Ui.accent, width: 1.5),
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
        side: BorderSide(color: Ui.inputBorder),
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
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Ui.menu),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: const WidgetStatePropertyAll(menuShadow),
        elevation: const WidgetStatePropertyAll(4),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 4),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: Ui.border)),
        shape: WidgetStatePropertyAll(shape),
      ),
    ),
    // entries of the menus, submenus included
    menuButtonTheme: MenuButtonThemeData(
      style: MenuItemButton.styleFrom(
        minimumSize: Size(64, Ui.menuItem),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: Ui.menuText,
        foregroundColor: Ui.text,
        iconColor: Ui.textSecondary,
        iconSize: 18,
        visualDensity: VisualDensity.standard,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Ui.menu,
      surfaceTintColor: Colors.transparent,
      shadowColor: menuShadow,
      elevation: 4,
      shape: menuShape,
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => Ui.menuText.copyWith(
          color: states.contains(WidgetState.disabled) ? Ui.faint : Ui.text,
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      textStyle: TextStyle(fontSize: 12, color: Ui.text),
      decoration: BoxDecoration(
        color: Ui.surface,
        borderRadius: BorderRadius.circular(Ui.radius),
        border: Border.all(color: Ui.border),
      ),
    ),
  );
}
