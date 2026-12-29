import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/media/trickplay_pack.dart';

void main() {
  group('Trickplay Crypto & Pack Format', () {
    test('deriveTrickplayKey separates domains per item UUID', () async {
      final master = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final keyA = await PqCrypto.deriveTrickplayKey(master, 'item-aaa');
      final keyB = await PqCrypto.deriveTrickplayKey(master, 'item-bbb');
      final keyAUpper = await PqCrypto.deriveTrickplayKey(master, 'ITEM-AAA');
      final thumbA = await PqCrypto.deriveThumbKey(master, 'item-aaa');

      expect(keyA, equals(keyAUpper));
      expect(keyA, isNot(equals(keyB)));
      expect(keyA, isNot(equals(thumbA)));
    });

    test('TrickplayPack round-trips frames and rejects corrupt bounds', () {
      final f1 = Uint8List.fromList([1, 2, 3, 4]);
      final f2 = Uint8List.fromList([5, 6, 7, 8, 9]);
      final f3 = Uint8List.fromList([10, 11]);
      final encoded = TrickplayPack.encode([f1, f2, f3]);
      final decoded = TrickplayPack.decode(encoded);

      expect(decoded.frameCount, 3);
      expect(decoded.frameBytesAt(0.0), equals(f1));
      expect(decoded.frameBytesAt(0.5), equals(f2));
      expect(decoded.frameBytesAt(1.0), equals(f3));

      expect(() => TrickplayPack.encode(const []), throwsFormatException);
      expect(
        () =>
            TrickplayPack.decode(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 0])),
        throwsFormatException,
      );
      final tooMany = List<Uint8List>.filled(
        TrickplayPack.maxFrames + 1,
        Uint8List.fromList([1]),
      );
      expect(() => TrickplayPack.encode(tooMany), throwsFormatException);

      final corrupt = Uint8List.fromList(encoded);
      ByteData.sublistView(corrupt).setUint32(8, 999999, Endian.big);
      expect(() => TrickplayPack.decode(corrupt), throwsFormatException);
    });

    test('TrickplayPack.zeroize clears backing buffer and all frames', () {
      final f1 = Uint8List.fromList([1, 2, 3, 4]);
      final f2 = Uint8List.fromList([5, 6, 7]);
      final encoded = TrickplayPack.encode([f1, f2]);
      final decoded = TrickplayPack.decode(encoded);
      decoded.zeroize();

      expect(encoded.every((b) => b == 0), isTrue);
      for (final frame in decoded.frames) {
        expect(frame.every((b) => b == 0), isTrue);
      }
    });
  });
}
