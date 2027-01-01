import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final os = code.targetOS;
    if (os != OS.linux && os != OS.macOS && os != OS.iOS) return;

    final arch = switch (code.targetArchitecture) {
      Architecture.arm64 => 'aarch64',
      Architecture.x64 => 'x86_64',
      final other => throw UnsupportedError('HPP architecture: $other'),
    };
    final target = switch (os) {
      OS.linux => '$arch-unknown-linux-gnu',
      OS.macOS => '$arch-apple-darwin',
      _
          when arch == 'aarch64' &&
              code.iOS.targetSdk == IOSSdk.iPhoneSimulator =>
        'aarch64-apple-ios-sim',
      _ => '$arch-apple-ios',
    };
    final root = input.packageRoot;
    for (final path in [
      'rust/',
      '../../rust/hpp/',
      '../../rust/vendor/rquickjs-sys/',
    ]) {
      final dir = Directory.fromUri(root.resolve(path));
      for (final file in dir.listSync()) {
        if (file.uri.pathSegments.contains('target')) continue;
        if (file is Directory) {
          output.dependencies.addAll(
            file.listSync(recursive: true).whereType<File>().map((f) => f.uri),
          );
        } else {
          output.dependencies.add(file.uri);
        }
      }
    }
    final cargo = input.outputDirectoryShared.resolve('cargo/');
    final process = await Process.start('cargo', [
      'build',
      '--locked',
      '--release',
      '--target',
      target,
      '--target-dir',
      cargo.toFilePath(),
    ], workingDirectory: root.resolve('rust/').toFilePath());
    await Future.wait([
      stdout.addStream(process.stdout),
      stderr.addStream(process.stderr),
    ]);
    if (await process.exitCode != 0) {
      throw StateError('HPP build failed for $target');
    }
    final ext = os == OS.linux ? 'so' : 'dylib';
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'hpp_flutter',
        linkMode: DynamicLoadingBundled(),
        file: cargo.resolve('$target/release/libhpp_flutter.$ext'),
      ),
    );
  });
}
