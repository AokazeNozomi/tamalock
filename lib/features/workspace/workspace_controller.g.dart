// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'workspace_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-scoped Riverpod controller for the adaptive root Workspace shell
/// (managing active box selection, sidebar collapse, embedded Settings
/// destination, and lock/import box lifecycle commands).

@ProviderFor(WorkspaceController)
final workspaceControllerProvider = WorkspaceControllerProvider._();

/// App-scoped Riverpod controller for the adaptive root Workspace shell
/// (managing active box selection, sidebar collapse, embedded Settings
/// destination, and lock/import box lifecycle commands).
final class WorkspaceControllerProvider
    extends $NotifierProvider<WorkspaceController, WorkspaceState> {
  /// App-scoped Riverpod controller for the adaptive root Workspace shell
  /// (managing active box selection, sidebar collapse, embedded Settings
  /// destination, and lock/import box lifecycle commands).
  WorkspaceControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workspaceControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workspaceControllerHash();

  @$internal
  @override
  WorkspaceController create() => WorkspaceController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorkspaceState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorkspaceState>(value),
    );
  }
}

String _$workspaceControllerHash() =>
    r'883d930e03230a77094c8ce1f5461b120d483953';

/// App-scoped Riverpod controller for the adaptive root Workspace shell
/// (managing active box selection, sidebar collapse, embedded Settings
/// destination, and lock/import box lifecycle commands).

abstract class _$WorkspaceController extends $Notifier<WorkspaceState> {
  WorkspaceState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<WorkspaceState, WorkspaceState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<WorkspaceState, WorkspaceState>,
              WorkspaceState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
