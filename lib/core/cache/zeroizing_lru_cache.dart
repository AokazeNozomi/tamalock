import 'dart:collection';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';

/// Bounded RAM LRU cache for decrypted byte buffers that zeroizes evicted,
/// superseded, failed, and late-arriving buffers via [PqCrypto.zeroize].
final class ZeroizingLruByteCache<K> {
  ZeroizingLruByteCache({required this.maxEntries})
    : assert(maxEntries > 0, 'maxEntries must be positive');

  final int maxEntries;
  final LinkedHashMap<K, Future<Uint8List?>> _pending = LinkedHashMap();
  final Map<K, Uint8List> _resolved = {};
  bool _closed = false;

  /// Number of keys currently tracked in the cache.
  int get length => _pending.length;

  /// Returns the cached buffer synchronously without mutating LRU order
  /// (safe to call from widget `build()` methods).
  Uint8List? peek(K key) => _closed ? null : _resolved[key];

  /// Whether [key] has an in-flight or resolved entry in the cache.
  bool containsKey(K key) => !_closed && _pending.containsKey(key);

  /// Returns the cached/in-flight future for [key] (promoting it to
  /// most-recently-used), or starts [loader] while evicting and zeroizing the
  /// least-recently-used entry if the cache is full.
  Future<Uint8List?> getOrLoad(
    K key,
    Future<Uint8List?> Function() loader, {
    void Function(K key, Uint8List bytes)? onLoaded,
  }) {
    if (_closed) {
      return Future<Uint8List?>.value(null);
    }
    final existing = _pending.remove(key);
    if (existing != null) {
      _pending[key] = existing;
      return existing;
    }

    if (_pending.length >= maxEntries) {
      final evictedKey = _pending.keys.first;
      _pending.remove(evictedKey);
      final evictedBuf = _resolved.remove(evictedKey);
      if (evictedBuf != null) {
        PqCrypto.zeroize(evictedBuf);
      }
    }

    late final Future<Uint8List?> tracked;
    tracked = loader()
        .then<Uint8List?>((bytes) {
          if (bytes == null || bytes.isEmpty) {
            if (bytes != null) {
              PqCrypto.zeroize(bytes);
            }
            if (identical(_pending[key], tracked)) {
              _pending.remove(key);
              final stale = _resolved.remove(key);
              if (stale != null) {
                PqCrypto.zeroize(stale);
              }
            }
            return null;
          }
          if (_closed || !identical(_pending[key], tracked)) {
            PqCrypto.zeroize(bytes);
            return null;
          }
          final previous = _resolved[key];
          if (previous != null && !identical(previous, bytes)) {
            PqCrypto.zeroize(previous);
          }
          _resolved[key] = bytes;
          onLoaded?.call(key, bytes);
          return bytes;
        })
        .catchError((Object error, StackTrace stackTrace) {
          if (identical(_pending[key], tracked)) {
            _pending.remove(key);
            final stale = _resolved.remove(key);
            if (stale != null) {
              PqCrypto.zeroize(stale);
            }
          }
          Error.throwWithStackTrace(error, stackTrace);
        });

    _pending[key] = tracked;
    return tracked;
  }

  /// Removes [key] and zeroizes its resolved buffer (if any).
  void evict(K key) {
    _pending.remove(key);
    final buf = _resolved.remove(key);
    if (buf != null) {
      PqCrypto.zeroize(buf);
    }
  }

  /// Zeroizes all resolved buffers and clears all tracked entries while
  /// keeping the cache usable for future loads.
  void clearAndZeroize() {
    for (final buf in _resolved.values) {
      PqCrypto.zeroize(buf);
    }
    _resolved.clear();
    _pending.clear();
  }

  /// Marks the cache permanently closed, zeroizing all resolved buffers and
  /// ensuring any late-arriving in-flight buffers are immediately zeroized.
  void closeAndZeroize() {
    _closed = true;
    clearAndZeroize();
  }
}
