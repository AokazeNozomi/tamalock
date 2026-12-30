import 'dart:io';

/// Regenerates all Tamalock Pigeon bindings across Dart, Swift, Kotlin, C++,
/// and Linux GObject, then applies the deterministic Linux GObject memory patch.
Future<void> main() async {
  final dartBin = Platform.resolvedExecutable;
  const steps = <(String, List<String>)>[
    (
      'pigeon platform_apis.dart',
      ['run', 'pigeon', '--input', 'pigeons/platform_apis.dart'],
    ),
    (
      'pigeon apple_media_api.dart',
      ['run', 'pigeon', '--input', 'pigeons/apple_media_api.dart'],
    ),
    (
      'patch_pigeon_linux_gobject.dart',
      ['run', 'tool/patch_pigeon_linux_gobject.dart'],
    ),
  ];

  for (final (label, args) in steps) {
    stdout.writeln('==> Running $label...');
    final process = await Process.start(
      dartBin,
      args,
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await process.exitCode;
    if (code != 0) {
      stderr.writeln('Failed ($code): $label');
      exit(code);
    }
  }
  stdout.writeln('Pigeon generation complete.');
}
