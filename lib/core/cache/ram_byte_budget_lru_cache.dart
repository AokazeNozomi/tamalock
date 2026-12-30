import 'dart:collection';
import 'dart:typed_data';

import '../crypto/pq_crypto.dart';

/// Bounded LRU RAM cache for decrypted thumbnails & trickplay sprites.
/// Explicitly zeroizes every cached buffer on eviction or [wipe].
final class RamThumbnailLruCache {
  RamThumbnailLruCache({this.maxBytes = 64 * 1024 * 1024});

  final int maxBytes;
  final LinkedHashMap<String, Uint8List> _entries = LinkedHashMap();
  int _currentBytes = 0;

  int get currentBytes => _currentBytes;
  int get length => _entries.length;

  Uint8List? get(String key) {
    final val = _entries.remove(key);
    if (val == null) return null;
    _entries[key] = val;
    return val;
  }

  void put(String key, Uint8List bytes) {
    final copy = Uint8List.fromList(bytes);
    remove(key);
    if (copy.length > maxBytes) {
      PqCrypto.zeroize(copy);
      return;
    }
    _entries[key] = copy;
    _currentBytes += copy.length;
    while (_currentBytes > maxBytes && _entries.isNotEmpty) {
      final oldestVal = _entries.remove(_entries.keys.first)!;
      _currentBytes -= oldestVal.length;
      PqCrypto.zeroize(oldestVal);
    }
  }

  void remove(String key) {
    final existing = _entries.remove(key);
    if (existing != null) {
      _currentBytes -= existing.length;
      PqCrypto.zeroize(existing);
    }
  }

  void wipe() {
    for (final buf in _entries.values) {
      PqCrypto.zeroize(buf);
    }
    _entries.clear();
    _currentBytes = 0;
  }
}
