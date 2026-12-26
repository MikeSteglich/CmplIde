// Builds the shared C++ library with CMake and bundles it with the app.
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final source = input.packageRoot.resolve('native/').toFilePath();
    final dir = Directory.fromUri(
      input.outputDirectoryShared.resolve(
        'cmake-${code.targetOS}-${code.targetArchitecture}/',
      ),
    );
    final arch = {
      Architecture.arm64: 'arm64',
      Architecture.x64: 'x86_64',
    }[code.targetArchitecture];
    await _run('cmake', [
      '-S',
      source,
      '-B',
      dir.path,
      '-DCMAKE_BUILD_TYPE=Release',
      if (code.targetOS == OS.macOS) ...[
        '-DCMAKE_OSX_ARCHITECTURES=$arch',
        '-DCMAKE_OSX_DEPLOYMENT_TARGET=${code.macOS.deploymentVersion.major}',
      ],
    ]);
    await _run('cmake', [
      '--build',
      dir.path,
      '--config',
      'Release',
      '--target',
      'xlsdata',
      '--parallel',
    ]);

    final name = code.targetOS.dylibFileName('xlsdata');
    final found = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last == name)
        .toList();
    if (found.isEmpty) throw StateError('CMake did not create $name');
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'xls/xlsdata_ffi.dart',
        linkMode: DynamicLoadingBundled(),
        file: found.first.uri,
      ),
    );
    for (final f in [
      'CMakeLists.txt',
      'xlsdata.h',
      'xlsdata.cpp',
      'xlswrite.cpp',
    ]) {
      output.dependencies.add(input.packageRoot.resolve('native/$f'));
    }
  });
}

Future<void> _run(String cmd, List<String> args) async {
  // Xcode runs the hook with a short PATH
  final env = {
    'PATH':
        '${Platform.environment['PATH']}${Platform.isWindows ? '' : ':/opt/homebrew/bin:/usr/local/bin'}',
  };
  final exe = Platform.isWindows
      ? cmd
      : [
          '/opt/homebrew/bin/$cmd',
          '/usr/local/bin/$cmd',
          '/usr/bin/$cmd',
        ].firstWhere((f) => File(f).existsSync(), orElse: () => cmd);
  final r = await Process.run(exe, args, environment: env);
  if (r.exitCode != 0)
    throw ProcessException(cmd, args, '${r.stdout}\n${r.stderr}', r.exitCode);
}
