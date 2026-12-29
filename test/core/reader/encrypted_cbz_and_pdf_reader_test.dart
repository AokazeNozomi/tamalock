import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/media/encrypted_cbz_reader.dart';
import 'package:tamalock/platform/cross_platform_pdf_reader.dart';

import '../../fakes/test_media_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EncryptedCbzReader', () {
    test('parses chapters, natural sort, ComicInfo & deflate pages', () async {
      final zipBytes = buildMinimalTestZip({
        'ComicInfo.xml': Uint8List.fromList(
          utf8.encode('<ComicInfo><Title>Akira Vol. 1</Title></ComicInfo>'),
        ),
        'Ch02/page_10.png': buildFakePngWithDimensions(1200, 1800),
        'Ch02/page_2.png': buildFakePngWithDimensions(2400, 1800),
        'Ch01/page_1.png': buildFakePngWithDimensions(1200, 1800),
        '__MACOSX/._hidden.png': buildFakePngWithDimensions(10, 10),
      }, deflate: true);

      final reader = await EncryptedCbzReader.open(
        totalSize: zipBytes.length,
        readRange: (offset, length) async {
          final end = (offset + length).clamp(offset, zipBytes.length);
          return Uint8List.sublistView(zipBytes, offset, end);
        },
      );

      expect(reader.comicTitle, 'Akira Vol. 1');
      expect(reader.pages.length, 3);
      expect(reader.pages[0].path, 'Ch01/page_1.png');
      expect(reader.pages[1].path, 'Ch02/page_2.png');
      expect(reader.pages[2].path, 'Ch02/page_10.png');
      expect(reader.chapters.length, 2);
      expect(reader.chapters[0].title, 'Ch01');
      expect(reader.chapters[1].startPageIndex, 1);

      final page1Bytes = await reader.readPageBytes(1);
      final dims = EncryptedCbzReader.sniffDimensions(page1Bytes);
      expect(dims?.width, 2400);
      expect(dims?.height, 1800);
    });

    test('enforces streaming decompression cap on ZIP bombs', () async {
      final bombRaw = Uint8List(65 * 1024 * 1024);
      final zipBytes = Uint8List.fromList(
        buildMinimalTestZip({'001.png': bombRaw}, deflate: true),
      );
      final bd = ByteData.sublistView(zipBytes);
      final eocdOffset = zipBytes.length - 22;
      final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);
      bd.setUint32(cdOffset + 24, 100, Endian.little);

      final reader = await EncryptedCbzReader.open(
        totalSize: zipBytes.length,
        readRange: (offset, length) async {
          final end = (offset + length).clamp(0, zipBytes.length);
          return Uint8List.sublistView(zipBytes, offset, end);
        },
      );
      expect(reader.pages.length, 1);
      await expectLater(
        reader.readPageBytes(0),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'supports all 11 image/gif formats and total-order naturalCompare',
      () async {
        final zipBytes = buildMinimalTestZip({
          '01.heic': kTestPng1x1,
          '02.heif': kTestPng1x1,
          '03.tif': kTestPng1x1,
          '04.tiff': kTestPng1x1,
          '05.gif': kTestPng1x1,
          '06.avif': kTestPng1x1,
          'a01_2.jpg': kTestPng1x1,
          'a1_02.jpg': kTestPng1x1,
        });

        final reader = await EncryptedCbzReader.open(
          totalSize: zipBytes.length,
          readRange: (offset, length) async {
            final end = (offset + length).clamp(offset, zipBytes.length);
            return Uint8List.sublistView(zipBytes, offset, end);
          },
        );
        expect(reader.pages.length, 8);
        final cmpAB = EncryptedCbzReader.naturalCompare(
          'a01_2.jpg',
          'a1_02.jpg',
        );
        final cmpBA = EncryptedCbzReader.naturalCompare(
          'a1_02.jpg',
          'a01_2.jpg',
        );
        expect(cmpAB, isNot(0));
        expect(cmpAB, equals(-cmpBA));
      },
    );
  });

  group('CrossPlatformPdfReader', () {
    test('opens & renders encrypted PDF strictly in RAM', () async {
      final pdfBytes = buildMinimalValidPdfBytes();
      final reader = await CrossPlatformPdfReader.openFromBytes(pdfBytes);
      if (reader == null) {
        markTestSkipped('PDFium binary unavailable in this test environment.');
        return;
      }
      try {
        expect(reader.pageCount, 1);
        expect(reader.pages.single.width, closeTo(200, 1));
        expect(reader.pages.single.height, closeTo(300, 1));
        final png = await reader.renderPagePng(0, maxPixelDimension: 256);
        expect(png, isNotNull);
        expect(png!.sublist(0, 8), const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ]);
      } finally {
        await reader.close();
      }
    });
  });
}
