import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final packageName = input.packageName;
    final cBuilder = CBuilder.library(
      name: packageName,
      assetName: 'src/argon2id_bindings.dart',
      sources: ['native/tamalock_argon2id.c'],
      includes: ['native'],
      flags: input.config.code.targetOS == OS.windows
          ? const ['/O2']
          : const ['-O3', '-std=c11'],
    );
    await cBuilder.run(input: input, output: output);
  });
}
