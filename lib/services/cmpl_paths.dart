import 'dart:io';

import 'package:path/path.dart' as p;

/// Resolves the paths to the external helper programs Coliop shells out to
/// (the `cmpl` binary itself, the bundled manual and `cmplShell`).
///
/// On macOS the CMPL runtime is copied into the app bundle
/// (`Contents/Resources/cmpl`, see `bundleCmplIntoApp.sh` in pyCmplBin).
/// If it is not there - e.g. when running from the build products directory
/// during development - the previous layout next to the .app is used.
class CmplPaths {
  CmplPaths() : appDir = p.dirname(Platform.resolvedExecutable);

  final String appDir;

  bool get isMac => Platform.isMacOS;
  bool get isWindows => Platform.isWindows;

  /// CMPL runtime inside the app bundle, or '' when it is not bundled.
  String get bundledCmplDir {
    if (!isMac) return '';
    final dir = p.normalize(p.join(appDir, '..', 'Resources', 'cmpl'));
    return File(p.join(dir, 'cmpl')).existsSync() ? dir : '';
  }

  /// Directory the `cmpl` binary is expected in (CmplRunner used 4 levels up
  /// on macOS, to climb out of an .app bundle down to Contents/MacOS/).
  String get _cmplBinDir {
    final bundled = bundledCmplDir;
    if (bundled.isNotEmpty) return bundled;
    if (isMac) {
      return p.normalize(p.join(appDir, '..', '..', '..', '..',));
    }
    return p.normalize(p.join(appDir, '..'));
  }

  /// Directory bundled helper tools (manual, cmplShell) are expected in
  /// (ColiopUi used 3 levels up on macOS).
  String get _toolsDir {
    final bundled = bundledCmplDir;
    if (bundled.isNotEmpty) return p.join(bundled, 'bin');
    if (isMac) {
      return p.normalize(p.join(appDir, '..', '..', '..'));
    }
    return p.normalize(p.join(appDir, '..'));
  }

  String get cmplBinary => p.join(_cmplBinDir, isWindows ? 'cmpl.bat' : 'cmpl');

  String get manualBinary =>
      p.join(_toolsDir, isWindows ? 'manual.bat' : 'manual');

  String get cmplShellPath =>
      p.join(_toolsDir, isWindows ? 'cmplShell.bat' : 'cmplShell');
}
