import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';

import '../../fakes/test_media_fixtures.dart';

void main() {
  group('AudioMetadataExtractor', () {
    test('extracts ID3v2 APIC artwork & 96-bar waveform', () {
      final fakeJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final apicBody = BytesBuilder()
        ..addByte(0)
        ..add(ascii.encode('image/jpeg'))
        ..addByte(0)
        ..addByte(3)
        ..addByte(0)
        ..add(fakeJpeg);
      final apicBytes = apicBody.toBytes();

      final frame = BytesBuilder()
        ..add(ascii.encode('APIC'))
        ..add([0, 0, 0, apicBytes.length])
        ..add(const [0, 0])
        ..add(apicBytes);
      final frameBytes = frame.toBytes();

      final tag = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add([3, 0, 0])
        ..add([0, 0, 0, frameBytes.length])
        ..add(frameBytes)
        ..add(Uint8List.fromList(List.generate(2048, (i) => (i * 37) & 0xFF)));

      final meta = AudioMetadataExtractor.extract(tag.toBytes(), barCount: 96);
      expect(meta.artworkBytes, fakeJpeg);
      expect(meta.waveformBars.length, 96);
      expect(meta.waveformBars.every((b) => b >= 0.14 && b <= 1.0), isTrue);
    });

    test('decodes UTF-16LE ID3v2 TIT2 frames', () {
      final tit2Body = BytesBuilder()
        ..addByte(1)
        ..add(const [0xFF, 0xFE, 0x1C, 0x59, 0x41, 0x00, 0x00, 0x00]);
      final tit2Bytes = tit2Body.toBytes();
      final frame = BytesBuilder()
        ..add(ascii.encode('TIT2'))
        ..add([0, 0, 0, tit2Bytes.length])
        ..add(const [0, 0])
        ..add(tit2Bytes);
      final frameBytes = frame.toBytes();
      final tag = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add([3, 0, 0])
        ..add([0, 0, 0, frameBytes.length])
        ..add(frameBytes);

      final meta = AudioMetadataExtractor.extract(tag.toBytes());
      expect(meta.title, '夜A');
    });

    test('extracts FLAC, M4A, and Ogg/Opus title/artist/album tags', () {
      final flac = AudioMetadataExtractor.extract(
        buildFlacWithVorbisComments([
          'TITLE=Dawn Track',
          'ARTIST=Composer One',
          'ALBUM=Night Sessions',
        ]),
      );
      expect(flac.title, 'Dawn Track');
      expect(flac.artist, 'Composer One');
      expect(flac.album, 'Night Sessions');

      final m4a = AudioMetadataExtractor.extract(
        buildM4aWithTags(
          title: 'Glass Harbor',
          artist: 'Studio Two',
          album: 'Coastal',
        ),
      );
      expect(m4a.title, 'Glass Harbor');
      expect(m4a.artist, 'Studio Two');
      expect(m4a.album, 'Coastal');

      final ogg = AudioMetadataExtractor.extract(
        buildOggOpusWithComments([
          'title=Echo Field',
          'artist=Signal Three',
          'album=Tape IV',
        ]),
      );
      expect(ogg.title, 'Echo Field');
      expect(ogg.artist, 'Signal Three');
      expect(ogg.album, 'Tape IV');
    });

    test('MP3 ID3v2.3 skips extended header (0x40) and extracts TIT2 title', () {
      final bytes = buildId3v23WithExtendedHeader(title: 'Extended Title');
      final meta = AudioMetadataExtractor.extract(bytes);
      expect(meta.title, 'Extended Title');
    });

    test('Ogg Vorbis reassembles METADATA_BLOCK_PICTURE across two OggS pages', () {
      final fakePng = Uint8List.fromList(List<int>.generate(220, (i) => i & 0xFF));
      final bytes = buildTwoPageOggVorbisWithPicture(
        title: 'Two Page Song',
        artworkBytes: fakePng,
      );
      final meta = AudioMetadataExtractor.extract(bytes);
      expect(meta.title, 'Two Page Song');
      expect(meta.artworkBytes, isNotNull);
      expect(meta.artworkBytes, equals(fakePng));
    });

    test('ignores oversized frames and strips control chars across ID3v2, FLAC, and MP4', () {
      final bigPayload = Uint8List.fromList([3, ...List.filled(10 * 1024, 0x01)]);
      final artistPayload = Uint8List.fromList([
        3,
        ...utf8.encode('A\x01B\x07C'),
      ]);
      final id3 = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add(const [3, 0, 0])
        ..add(const [0, 0, 0x54, 0x00])
        ..add(ascii.encode('TIT2'))
        ..add(u32be(bigPayload.length))
        ..add(const [0, 0])
        ..add(bigPayload)
        ..add(ascii.encode('TPE1'))
        ..add(u32be(artistPayload.length))
        ..add(const [0, 0])
        ..add(artistPayload);
      final id3Meta = AudioMetadataExtractor.extract(id3.toBytes());
      expect(id3Meta.title, isNull);
      expect(id3Meta.artist, 'ABC');

      final bigTitle = utf8.encode('TITLE=${List.filled(9000, 'x').join()}');
      final okArtist = utf8.encode('ARTIST=DJ\x01\x02Test');
      final vendor = utf8.encode('v');
      final vorbis = BytesBuilder()
        ..add(u32le(vendor.length))
        ..add(vendor)
        ..add(u32le(2))
        ..add(u32le(bigTitle.length))
        ..add(bigTitle)
        ..add(u32le(okArtist.length))
        ..add(okArtist);
      final vBytes = vorbis.toBytes();
      final flac = BytesBuilder()
        ..add(ascii.encode('fLaC'))
        ..add([
          0x84,
          (vBytes.length >> 16) & 0xFF,
          (vBytes.length >> 8) & 0xFF,
          vBytes.length & 0xFF,
        ])
        ..add(vBytes);
      final flacMeta = AudioMetadataExtractor.extract(flac.toBytes());
      expect(flacMeta.title, isNull);
      expect(flacMeta.artist, 'DJTest');

      final bigNamData = buildMp4Box(
        'data',
        Uint8List.fromList([0, 0, 0, 1, 0, 0, 0, 0, ...List.filled(9000, 0x41)]),
      );
      final okArtData = buildMp4Box(
        'data',
        Uint8List.fromList([0, 0, 0, 1, 0, 0, 0, 0, ...utf8.encode('S\x01o\x1Fn\x7Fg')]),
      );
      final ilst = buildMp4Box(
        'ilst',
        Uint8List.fromList([
          ...buildMp4Box('\u00A9nam', bigNamData),
          ...buildMp4Box('\u00A9ART', okArtData),
        ]),
      );
      final mp4 = Uint8List.fromList([
        ...buildMp4Box('ftyp', Uint8List.fromList(ascii.encode('M4A \x00\x00\x00\x00'))),
        ...buildMp4Box(
          'moov',
          buildMp4Box(
            'udta',
            buildMp4Box('meta', Uint8List.fromList([0, 0, 0, 0, ...ilst])),
          ),
        ),
      ]);
      final mp4Meta = AudioMetadataExtractor.extract(mp4);
      expect(mp4Meta.title, isNull);
      expect(mp4Meta.artist, 'Song');
    });

    test('stops cleanly on malformed MP4 atom largesize < 16', () {
      final mp4 = ByteData(64);
      mp4.setUint32(0, 16);
      mp4.setUint32(4, 0x66747970);
      mp4.setUint32(16, 1);
      mp4.setUint32(20, 0x6D6F6F76);
      mp4.setUint64(24, 1);
      final meta = AudioMetadataExtractor.extract(mp4.buffer.asUint8List());
      expect(meta.artworkBytes, isNull);
    });
  });
}
