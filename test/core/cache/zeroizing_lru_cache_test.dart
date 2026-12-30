import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/cache/zeroizing_lru_cache.dart';

void main() {
  group('ZeroizingLruByteCache', () {
    test('evicts LRU entry and zeroizes evicted buffer', () async {
      final cache = ZeroizingLruByteCache<String>(maxEntries: 2);
      final bufA = Uint8List.fromList([1, 2, 3]);
      final bufB = Uint8List.fromList([4, 5, 6]);
      final bufC = Uint8List.fromList([7, 8, 9]);

      await cache.getOrLoad('a', () async => bufA);
      await cache.getOrLoad('b', () async => bufB);
      // Touch 'a' so 'b' becomes LRU.
      await cache.getOrLoad('a', () async => throw StateError('should hit'));
      await cache.getOrLoad('c', () async => bufC);

      expect(cache.peek('b'), isNull);
      expect(bufB.every((b) => b == 0), isTrue);
      expect(cache.peek('a'), same(bufA));
      expect(bufA, equals([1, 2, 3]));
      expect(cache.peek('c'), same(bufC));
    });

    test('peek does not mutate LRU order', () async {
      final cache = ZeroizingLruByteCache<String>(maxEntries: 2);
      final bufA = Uint8List.fromList([1, 2]);
      final bufB = Uint8List.fromList([3, 4]);
      final bufC = Uint8List.fromList([5, 6]);

      await cache.getOrLoad('a', () async => bufA);
      await cache.getOrLoad('b', () async => bufB);
      // peek('a') must NOT promote 'a' ahead of 'b'.
      expect(cache.peek('a'), same(bufA));
      await cache.getOrLoad('c', () async => bufC);

      expect(bufA.every((b) => b == 0), isTrue);
      expect(cache.peek('b'), same(bufB));
      expect(cache.peek('c'), same(bufC));
    });

    test(
      'zeroizes late in-flight buffer after evict or closeAndZeroize',
      () async {
        final cache = ZeroizingLruByteCache<String>(maxEntries: 4);
        final gate1 = Completer<Uint8List?>();
        final gate2 = Completer<Uint8List?>();
        final late1 = Uint8List.fromList([10, 20, 30]);
        final late2 = Uint8List.fromList([40, 50, 60]);

        final f1 = cache.getOrLoad('k1', () => gate1.future);
        final f2 = cache.getOrLoad('k2', () => gate2.future);

        cache.evict('k1');
        gate1.complete(late1);
        expect(await f1, isNull);
        expect(late1.every((b) => b == 0), isTrue);

        cache.closeAndZeroize();
        gate2.complete(late2);
        expect(await f2, isNull);
        expect(late2.every((b) => b == 0), isTrue);

        // Post-close getOrLoad returns null without invoking loader.
        var called = false;
        expect(
          await cache.getOrLoad('k3', () async {
            called = true;
            return Uint8List.fromList([1]);
          }),
          isNull,
        );
        expect(called, isFalse);
      },
    );

    test('cleans failed entry so retry succeeds', () async {
      final cache = ZeroizingLruByteCache<String>(maxEntries: 2);
      var attempts = 0;

      await expectLater(
        cache.getOrLoad('x', () async {
          attempts++;
          throw StateError('transient failure');
        }),
        throwsStateError,
      );
      expect(cache.containsKey('x'), isFalse);

      final loaded = Uint8List.fromList([42, 43]);
      final res = await cache.getOrLoad('x', () async {
        attempts++;
        return loaded;
      });
      expect(attempts, 2);
      expect(res, same(loaded));
      expect(cache.peek('x'), same(loaded));
    });

    test(
      'cleans null or empty load result so retry succeeds and slot is freed',
      () async {
        final cache = ZeroizingLruByteCache<String>(maxEntries: 1);
        var attempts = 0;

        final first = await cache.getOrLoad('m', () async {
          attempts++;
          return null;
        });
        expect(first, isNull);
        expect(cache.containsKey('m'), isFalse);
        expect(cache.length, 0);

        final second = await cache.getOrLoad('m', () async {
          attempts++;
          return Uint8List(0);
        });
        expect(second, isNull);
        expect(cache.containsKey('m'), isFalse);
        expect(cache.length, 0);

        final ok = Uint8List.fromList([7, 8]);
        final third = await cache.getOrLoad('m', () async {
          attempts++;
          return ok;
        });
        expect(attempts, 3);
        expect(third, same(ok));
        expect(cache.peek('m'), same(ok));
      },
    );

    test('invokes onLoaded only when entry is accepted', () async {
      final cache = ZeroizingLruByteCache<int>(maxEntries: 2);
      final loadedKeys = <int>[];
      final gate = Completer<Uint8List?>();
      final buf = Uint8List.fromList([9, 9]);

      final pending = cache.getOrLoad(
        1,
        () => gate.future,
        onLoaded: (k, _) => loadedKeys.add(k),
      );
      cache.evict(1);
      gate.complete(buf);
      await pending;
      expect(loadedKeys, isEmpty);

      await cache.getOrLoad(
        2,
        () async => Uint8List.fromList([1, 2]),
        onLoaded: (k, _) => loadedKeys.add(k),
      );
      expect(loadedKeys, equals([2]));
    });
  });
}
