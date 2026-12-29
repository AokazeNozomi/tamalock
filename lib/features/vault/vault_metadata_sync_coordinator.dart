import 'dart:async';
import 'dart:io';

import 'package:meta/meta.dart' show visibleForTesting;

import '../../core/storage/tamalock_bundle_store.dart';
import '../../core/models/vault_models.dart';
import '../../platform/tamalock_platform_bridge.dart';

/// Coordinates per-box encrypted metadata log watchers, debouncing, snapshots,
/// revision counters, and coalesced foreground/background sync.
final class VaultMetadataSyncCoordinator {
  VaultMetadataSyncCoordinator({
    required this._getStore,
    required this._bridge,
    required this._getBoxes,
    required this._onExternalLock,
    required this._onBoxesChanged,
    this._onMetadataRevisionBumped,
  });

  final TamalockBundleStore? Function() _getStore;
  final TamalockPlatformBridge _bridge;
  final List<BoxSummary> Function() _getBoxes;
  final Future<void> Function(String boxId) _onExternalLock;
  final Future<void> Function() _onBoxesChanged;
  final void Function(String boxId)? _onMetadataRevisionBumped;

  final Map<String, StreamSubscription<FileSystemEvent>> _metaWatchers = {};
  final Map<String, Timer> _metaSyncDebouncers = {};
  final Map<String, int> _metaWatcherGenerations = {};
  final Map<String, int> _metadataRevisions = {};
  final Map<String, Map<String, ({int modifiedMs, int size})>>
  _metaFileSnapshots = {};
  Future<void>? _syncInFlight;
  bool _syncDirty = false;
  final Set<String> _boxSyncInFlight = {};
  final Set<String> _boxSyncDirty = {};

  int metadataRevision(String boxId) =>
      _metadataRevisions[boxId.toLowerCase()] ?? 0;

  @visibleForTesting
  int get activeWatcherCountForTesting => _metaWatchers.length;

  void bumpMetadataRevision(String boxId) {
    final key = boxId.toLowerCase();
    _metadataRevisions[key] = (_metadataRevisions[key] ?? 0) + 1;
    _onMetadataRevisionBumped?.call(boxId);
  }

  Future<void> syncAll() {
    if (_syncInFlight != null) {
      _syncDirty = true;
      return _syncInFlight!;
    }
    final future = _runCoalescedSync();
    _syncInFlight = future;
    return future;
  }

  Future<void> _runCoalescedSync() async {
    try {
      do {
        _syncDirty = false;
        await _syncUnlockedBoxesOnce();
      } while (_syncDirty);
    } finally {
      _syncInFlight = null;
    }
  }

  Future<void> _syncUnlockedBoxesOnce() async {
    final store = _getStore();
    if (store == null) return;
    final activeSharedIds = await _bridge.listUnlockedSessionBoxIds();
    var changed = false;
    for (final box in List<BoxSummary>.from(_getBoxes())) {
      if (!store.isUnlocked(box.id)) continue;
      if (activeSharedIds != null &&
          !activeSharedIds.contains(box.id.toLowerCase())) {
        // Box was locked externally (e.g. from iOS Files or macOS Finder):
        // revoke the in-process RAM session immediately.
        await _onExternalLock(box.id);
        changed = true;
        continue;
      }
      if (await _syncBoxMetaIfChanged(store, box.id)) {
        changed = true;
      }
    }
    if (changed) {
      await _onBoxesChanged();
    }
  }

  Future<Map<String, ({int modifiedMs, int size})>> _readMetaSnapshot(
    UnlockedBoxSession session,
  ) async {
    final store = _getStore();
    if (store == null) return const {};
    final metaDir = store.paths.metaDir(session.bundleDir);
    if (!await metaDir.exists()) return const {};
    final snapshot = <String, ({int modifiedMs, int size})>{};
    await for (final entity in metaDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (!normalized.endsWith('.tmm')) continue;
      try {
        final st = await entity.stat();
        snapshot[normalized] = (
          modifiedMs: st.modified.millisecondsSinceEpoch,
          size: st.size,
        );
      } catch (_) {}
    }
    return snapshot;
  }

  static bool _snapshotsEqual(
    Map<String, ({int modifiedMs, int size})>? a,
    Map<String, ({int modifiedMs, int size})> b,
  ) {
    if (a == null || a.length != b.length) return false;
    for (final entry in b.entries) {
      final prev = a[entry.key];
      if (prev == null ||
          prev.modifiedMs != entry.value.modifiedMs ||
          prev.size != entry.value.size) {
        return false;
      }
    }
    return true;
  }

  Future<bool> _syncBoxMetaIfChanged(
    TamalockBundleStore store,
    String boxId,
  ) async {
    if (!store.isUnlocked(boxId)) return false;
    final session = store.requireUnlocked(boxId);
    final key = boxId.toLowerCase();
    final current = await _readMetaSnapshot(session);
    final previous = _metaFileSnapshots[key];
    if (_snapshotsEqual(previous, current)) {
      return false;
    }
    if (!store.isUnlocked(boxId)) return false;
    await store.syncMetadataLogs(boxId);
    if (store.isUnlocked(boxId)) {
      _metaFileSnapshots[key] = await _readMetaSnapshot(
        store.requireUnlocked(boxId),
      );
      bumpMetadataRevision(boxId);
    }
    return true;
  }

  void watch(UnlockedBoxSession session) {
    final key = session.boxId.toLowerCase();
    stop(key);
    final generation = _metaWatcherGenerations[key] ?? 0;
    final store = _getStore();
    final metaDir = store?.paths.metaDir(session.bundleDir);
    if (store == null || metaDir == null) return;
    unawaited(
      _readMetaSnapshot(session)
          .then((snap) {
            if (_getStore()?.isUnlocked(session.boxId) == true &&
                (_metaWatcherGenerations[key] ?? 0) == generation) {
              _metaFileSnapshots[key] = snap;
            }
          })
          .catchError((Object _) {}),
    );
    if (!FileSystemEntity.isWatchSupported) {
      return;
    }
    unawaited(_attachMetaWatcher(store, session, metaDir, generation));
  }

  Future<void> _attachMetaWatcher(
    TamalockBundleStore store,
    UnlockedBoxSession session,
    Directory metaDir,
    int generation,
  ) async {
    final key = session.boxId.toLowerCase();
    final ownLogSuffix = '${store.deviceId}.tmm'.toLowerCase();
    try {
      if (!await metaDir.exists()) return;
      if (session.isDisposed ||
          !identical(_getStore(), store) ||
          !store.isUnlocked(session.boxId) ||
          (_metaWatcherGenerations[key] ?? 0) != generation) {
        return;
      }
      _metaWatchers[key] = metaDir.watch().listen((event) {
        final normalized = event.path.replaceAll('\\', '/').toLowerCase();
        if (!normalized.endsWith('.tmm') ||
            normalized.endsWith('/$ownLogSuffix') ||
            normalized == ownLogSuffix) {
          return;
        }
        _metaSyncDebouncers[key]?.cancel();
        _metaSyncDebouncers[key] = Timer(
          const Duration(milliseconds: 350),
          () => unawaited(_coalescedWatcherSync(session.boxId)),
        );
      }, onError: (_) => stop(key));
    } catch (_) {
      // Directory watching is optional best-effort; resume sync still runs.
    }
  }

  Future<void> _coalescedWatcherSync(String boxId) async {
    final key = boxId.toLowerCase();
    if (_boxSyncInFlight.contains(key)) {
      _boxSyncDirty.add(key);
      return;
    }
    _boxSyncInFlight.add(key);
    try {
      do {
        _boxSyncDirty.remove(key);
        final store = _getStore();
        if (store == null || !store.isUnlocked(boxId)) break;
        try {
          if (await _syncBoxMetaIfChanged(store, boxId)) {
            await _onBoxesChanged();
          }
        } catch (_) {}
      } while (_boxSyncDirty.contains(key));
    } finally {
      _boxSyncInFlight.remove(key);
    }
  }

  void stop(String boxId) {
    final key = boxId.toLowerCase();
    _metaWatcherGenerations[key] = (_metaWatcherGenerations[key] ?? 0) + 1;
    _metaSyncDebouncers.remove(key)?.cancel();
    unawaited(_metaWatchers.remove(key)?.cancel());
    _metaFileSnapshots.remove(key);
    _boxSyncDirty.remove(key);
  }

  void stopAll() {
    for (final key in _metaWatcherGenerations.keys.toList(growable: false)) {
      _metaWatcherGenerations[key] = (_metaWatcherGenerations[key] ?? 0) + 1;
    }
    for (final key in _metaWatchers.keys) {
      _metaWatcherGenerations[key] = (_metaWatcherGenerations[key] ?? 0) + 1;
    }
    for (final t in _metaSyncDebouncers.values) {
      t.cancel();
    }
    _metaSyncDebouncers.clear();
    for (final sub in _metaWatchers.values) {
      unawaited(sub.cancel());
    }
    _metaWatchers.clear();
    _metaFileSnapshots.clear();
    _boxSyncDirty.clear();
  }

  void dispose() => stopAll();
}
