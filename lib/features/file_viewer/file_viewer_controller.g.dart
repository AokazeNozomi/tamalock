// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'file_viewer_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
/// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
/// Zero plaintext files are ever written to disk, and sensitive buffers are
/// zeroized on box lock or controller disposal.

@ProviderFor(FileViewerController)
final fileViewerControllerProvider = FileViewerControllerFamily._();

/// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
/// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
/// Zero plaintext files are ever written to disk, and sensitive buffers are
/// zeroized on box lock or controller disposal.
final class FileViewerControllerProvider
    extends $NotifierProvider<FileViewerController, FileViewerState> {
  /// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
  /// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
  /// Zero plaintext files are ever written to disk, and sensitive buffers are
  /// zeroized on box lock or controller disposal.
  FileViewerControllerProvider._({
    required FileViewerControllerFamily super.from,
    required FileViewerArgs super.argument,
  }) : super(
         retry: null,
         name: r'fileViewerControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$fileViewerControllerHash();

  @override
  String toString() {
    return r'fileViewerControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  FileViewerController create() => FileViewerController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FileViewerState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FileViewerState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is FileViewerControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$fileViewerControllerHash() =>
    r'32da739031966acf359d707358fb2d570ee51b36';

/// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
/// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
/// Zero plaintext files are ever written to disk, and sensitive buffers are
/// zeroized on box lock or controller disposal.

final class FileViewerControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          FileViewerController,
          FileViewerState,
          FileViewerState,
          FileViewerState,
          FileViewerArgs
        > {
  FileViewerControllerFamily._()
    : super(
        retry: null,
        name: r'fileViewerControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
  /// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
  /// Zero plaintext files are ever written to disk, and sensitive buffers are
  /// zeroized on box lock or controller disposal.

  FileViewerControllerProvider call(FileViewerArgs args) =>
      FileViewerControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'fileViewerControllerProvider';
}

/// RAM-only Riverpod controller for viewing Markdown, HTML, SVG, JSON,
/// CSV/TSV, and plain-text/code files strictly offline (capped at 16 MiB).
/// Zero plaintext files are ever written to disk, and sensitive buffers are
/// zeroized on box lock or controller disposal.

abstract class _$FileViewerController extends $Notifier<FileViewerState> {
  late final _$args = ref.$arg as FileViewerArgs;
  FileViewerArgs get args => _$args;

  FileViewerState build(FileViewerArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<FileViewerState, FileViewerState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<FileViewerState, FileViewerState>,
              FileViewerState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
