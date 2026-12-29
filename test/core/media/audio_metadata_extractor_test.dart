import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/media/audio_metadata_extractor.dart';

import '../../fakes/test_media_fixtures.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('tamalock_audio_meta_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  File writeTempAudio(String filename, Uint8List bytes) {
    final file = File('${tempDir.path}/$filename');
    file.writeAsBytesSync(bytes, flush: true);
    return file;
  }

  group('AudioMetadataExtractor', () {
    test('extracts ID3v2 APIC artwork & 96-bar waveform', () async {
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

      final bytes =
          (BytesBuilder()
                ..add(ascii.encode('ID3'))
                ..add([3, 0, 0])
                ..add([0, 0, 0, frameBytes.length])
                ..add(frameBytes)
                ..add(
                  Uint8List.fromList(
                    List.generate(2048, (i) => (i * 37) & 0xFF),
                  ),
                ))
              .toBytes();

      final file = writeTempAudio('track.mp3', bytes);
      final meta = await AudioMetadataExtractor.extractFromFile(
        file,
        headerPrefixBytes: bytes,
        barCount: 96,
      );
      expect(meta.artworkBytes, fakeJpeg);
      expect(meta.waveformBars.length, 96);
      expect(meta.waveformBars.every((b) => b >= 0.14 && b <= 1.0), isTrue);
    });

    test('decodes UTF-16LE ID3v2 TIT2 frames', () async {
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
      final bytes =
          (BytesBuilder()
                ..add(ascii.encode('ID3'))
                ..add([3, 0, 0])
                ..add([0, 0, 0, frameBytes.length])
                ..add(frameBytes))
              .toBytes();

      final file = writeTempAudio('utf16.mp3', bytes);
      final meta = await AudioMetadataExtractor.extractFromFile(file);
      expect(meta.title, '夜A');
    });

    test('extracts FLAC, M4A, and Ogg/Opus title/artist/album tags', () async {
      final flacFile = writeTempAudio(
        'sample.flac',
        buildFlacWithVorbisComments([
          'TITLE=Dawn Track',
          'ARTIST=Composer One',
          'ALBUM=Night Sessions',
        ]),
      );
      final flac = await AudioMetadataExtractor.extractFromFile(flacFile);
      expect(flac.title, 'Dawn Track');
      expect(flac.artist, 'Composer One');
      expect(flac.album, 'Night Sessions');

      final m4aFile = writeTempAudio(
        'sample.m4a',
        buildM4aWithTags(
          title: 'Glass Harbor',
          artist: 'Studio Two',
          album: 'Coastal',
        ),
      );
      final m4a = await AudioMetadataExtractor.extractFromFile(m4aFile);
      expect(m4a.title, 'Glass Harbor');
      expect(m4a.artist, 'Studio Two');
      expect(m4a.album, 'Coastal');

      final oggFile = writeTempAudio(
        'sample.opus',
        buildOggOpusWithComments([
          'title=Echo Field',
          'artist=Signal Three',
          'album=Tape IV',
        ]),
      );
      final ogg = await AudioMetadataExtractor.extractFromFile(oggFile);
      expect(ogg.title, 'Echo Field');
      expect(ogg.artist, 'Signal Three');
      expect(ogg.album, 'Tape IV');
    });

    test(
      'MP3 ID3v2.4 skips extended header (0x40) and extracts TIT2 title',
      () async {
        final file = writeTempAudio(
          'ext.mp3',
          buildId3v24WithExtendedHeader(title: 'Extended Title'),
        );
        final meta = await AudioMetadataExtractor.extractFromFile(file);
        expect(meta.title, 'Extended Title');
      },
    );

    test(
      'Ogg Vorbis reassembles METADATA_BLOCK_PICTURE across two OggS pages',
      () async {
        final fakePng = Uint8List.fromList(
          List<int>.generate(220, (i) => i & 0xFF),
        );
        final file = writeTempAudio(
          'twopage.ogg',
          buildTwoPageOggVorbisWithPicture(
            title: 'Two Page Song',
            artworkBytes: fakePng,
          ),
        );
        final meta = await AudioMetadataExtractor.extractFromFile(file);
        expect(meta.title, 'Two Page Song');
        expect(meta.artworkBytes, isNotNull);
        expect(meta.artworkBytes, equals(fakePng));
      },
    );

    test('ignores oversized frames and strips control chars across ID3v2, FLAC, and MP4', () async {
      final bigPayload = Uint8List.fromList([3, ...List.filled(600, 0x41)]);
      final artistPayload = Uint8List.fromList([
        3,
        ...utf8.encode('A\x01B\x07C'),
      ]);
      final framesBytes =
          (BytesBuilder()
                ..add(ascii.encode('TIT2'))
                ..add(u32be(bigPayload.length))
                ..add(const [0, 0])
                ..add(bigPayload)
                ..add(ascii.encode('TPE1'))
                ..add(u32be(artistPayload.length))
                ..add(const [0, 0])
                ..add(artistPayload))
              .toBytes();
      final id3 =
          (BytesBuilder()
                ..add(ascii.encode('ID3'))
                ..add(const [3, 0, 0])
                ..add(syncSafeBytes(framesBytes.length))
                ..add(framesBytes))
              .toBytes();
      final id3Meta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('ctrl.mp3', id3),
      );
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
      final flac =
          (BytesBuilder()
                ..add(ascii.encode('fLaC'))
                ..add([
                  0x84,
                  (vBytes.length >> 16) & 0xFF,
                  (vBytes.length >> 8) & 0xFF,
                  vBytes.length & 0xFF,
                ])
                ..add(vBytes))
              .toBytes();
      final flacMeta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('ctrl.flac', flac),
      );
      expect(flacMeta.title, isNull);
      expect(flacMeta.artist, 'DJTest');

      final bigNamData = buildMp4Box(
        'data',
        Uint8List.fromList([
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          ...List.filled(9000, 0x41),
        ]),
      );
      final okArtData = buildMp4Box(
        'data',
        Uint8List.fromList([
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          ...utf8.encode('S\x01o\x1Fn\x7Fg'),
        ]),
      );
      final ilst = buildMp4Box(
        'ilst',
        Uint8List.fromList([
          ...buildMp4Box('\u00A9nam', bigNamData),
          ...buildMp4Box('\u00A9ART', okArtData),
        ]),
      );
      final mp4 = Uint8List.fromList([
        ...buildMp4Box(
          'ftyp',
          Uint8List.fromList(ascii.encode('M4A \x00\x00\x00\x00')),
        ),
        ...buildMp4Box(
          'moov',
          buildMp4Box(
            'udta',
            buildMp4Box('meta', Uint8List.fromList([0, 0, 0, 0, ...ilst])),
          ),
        ),
      ]);
      final mp4Meta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('ctrl.m4a', mp4),
      );
      expect(mp4Meta.title, isNull);
      expect(mp4Meta.artist, 'Song');
    });

    test('stops cleanly on malformed MP4 atom largesize < 16', () async {
      final mp4 = ByteData(64);
      mp4.setUint32(0, 16);
      mp4.setUint32(4, 0x66747970);
      mp4.setUint32(16, 1);
      mp4.setUint32(20, 0x6D6F6F76);
      mp4.setUint64(24, 1);
      final meta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('bad.m4a', mp4.buffer.asUint8List()),
      );
      expect(meta.artworkBytes, isNull);
    });

    test(
      'rejects crafted ID3v2 and FLAC oversized frame/mime lengths without OOM',
      () async {
        // Crafted small MP3 declaring a ~2 GiB TIT2 frame size.
        final hugeId3Frame =
            (BytesBuilder()
                  ..add(ascii.encode('TIT2'))
                  ..add(const [0x7F, 0x00, 0x00, 0x00])
                  ..add(const [0, 0])
                  ..add(const [3, 0x41]))
                .toBytes();
        final badId3 =
            (BytesBuilder()
                  ..add(ascii.encode('ID3'))
                  ..add(const [3, 0, 0])
                  ..add(syncSafeBytes(hugeId3Frame.length))
                  ..add(hugeId3Frame))
                .toBytes();
        final badId3Meta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('huge_frame.mp3', badId3),
        );
        expect(badId3Meta.title, isNull);
        expect(badId3Meta.artworkBytes, isNull);

        // Crafted small FLAC PICTURE block declaring a ~2 GiB mime length.
        final picPayload =
            (BytesBuilder()
                  ..add(const [0, 0, 0, 3])
                  ..add(const [0x7F, 0x00, 0x00, 0x00]))
                .toBytes();
        final badFlac =
            (BytesBuilder()
                  ..add(ascii.encode('fLaC'))
                  ..add([
                    0x86,
                    (picPayload.length >> 16) & 0xFF,
                    (picPayload.length >> 8) & 0xFF,
                    picPayload.length & 0xFF,
                  ])
                  ..add(picPayload))
                .toBytes();
        final badFlacMeta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('huge_mime.flac', badFlac),
        );
        expect(badFlacMeta.title, isNull);
        expect(badFlacMeta.artworkBytes, isNull);
      },
    );

    test(
      'caps extracted APIC artwork at 8 MiB while preserving title',
      () async {
        final titleBody = Uint8List.fromList([3, ...utf8.encode('Cap Song')]);
        final titleFrame =
            (BytesBuilder()
                  ..add(ascii.encode('TIT2'))
                  ..add(u32be(titleBody.length))
                  ..add(const [0, 0])
                  ..add(titleBody))
                .toBytes();
        final hugeArt = Uint8List(8 * 1024 * 1024 + 64);
        hugeArt[0] = 0xFF;
        hugeArt[1] = 0xD8;
        final apicBody =
            (BytesBuilder()
                  ..addByte(0)
                  ..add(ascii.encode('image/jpeg'))
                  ..addByte(0)
                  ..addByte(3)
                  ..addByte(0)
                  ..add(hugeArt))
                .toBytes();
        final apicFrame =
            (BytesBuilder()
                  ..add(ascii.encode('APIC'))
                  ..add(u32be(apicBody.length))
                  ..add(const [0, 0])
                  ..add(apicBody))
                .toBytes();
        final totalLen = titleFrame.length + apicFrame.length;
        final mp3 =
            (BytesBuilder()
                  ..add(ascii.encode('ID3'))
                  ..add(const [3, 0, 0])
                  ..add(syncSafeBytes(totalLen))
                  ..add(titleFrame)
                  ..add(apicFrame))
                .toBytes();
        final meta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('big_art.mp3', mp3),
        );
        expect(meta.title, 'Cap Song');
        expect(meta.artworkBytes, isNull);
      },
    );

    test('rejects unsupported ID3v2.2 headers before audio_metadata_reader misparses 6-byte frames as 10-byte frames', () async {
      // Layout passes a 6-byte v2.2 validator (TT2 size 0, frame size 0, then
      // all-zero padding at bytes 22..27), yet ID3v2Parser reads bytes 10..19
      // as a 10-byte v2.3 frame (size 8 at bytes 14..17) and advances to byte
      // 28 where TIT2='Leaked' sits.
      final leakedTitleBody = Uint8List.fromList([3, ...utf8.encode('Leaked')]);
      final leakedTitleFrame =
          (BytesBuilder()
                ..add(ascii.encode('TIT2'))
                ..add(u32be(leakedTitleBody.length))
                ..add(const [0, 0])
                ..add(leakedTitleBody))
              .toBytes();
      final id3v22TagBody =
          (BytesBuilder()
                ..add(const [0x54, 0x54, 0x32, 0x00, 0x00, 0x00])
                ..add(const [0x00, 0x08, 0x00, 0x00, 0x00, 0x00])
                ..add(const [0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
                ..add(leakedTitleFrame))
              .toBytes();
      final id3v22Misparse =
          (BytesBuilder()
                ..add(ascii.encode('ID3'))
                ..add(const [2, 0, 0])
                ..add(syncSafeBytes(id3v22TagBody.length))
                ..add(id3v22TagBody))
              .toBytes();

      final meta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('id3v22_misparse.mp3', id3v22Misparse),
      );
      expect(meta.title, isNull);
      expect(meta.artworkBytes, isNull);

      // Exact 32,784-byte crafted ID3v2.2 reproducer whose v2.2 frame payload
      // would read as 0x7F000000 (~2 GiB) under 10-byte v2.3 parsing.
      final craftedV22 = Uint8List(32784);
      craftedV22.setRange(0, 10, const [
        0x49,
        0x44,
        0x33,
        0x02,
        0x00,
        0x00,
        0x00,
        0x02,
        0x00,
        0x06,
      ]);
      craftedV22.setRange(10, 16, const [0x54, 0x54, 0x32, 0x00, 0x7F, 0x00]);
      final craftedMeta = await AudioMetadataExtractor.extractFromFile(
        writeTempAudio('id3v22_oom_repro.mp3', craftedV22),
      );
      expect(craftedMeta.title, isNull);
      expect(craftedMeta.artworkBytes, isNull);
    });

    test(
      'rejects ID3v2.4 frames with high bit set in frame size bytes',
      () async {
        final badV24Frame =
            (BytesBuilder()
                  ..add(ascii.encode('TIT2'))
                  ..add(const [0x80, 0x00, 0x00, 0x04])
                  ..add(const [0, 0])
                  ..add(const [3, 0x41, 0x42, 0x43]))
                .toBytes();
        final badV24 =
            (BytesBuilder()
                  ..add(ascii.encode('ID3'))
                  ..add(const [4, 0, 0])
                  ..add(syncSafeBytes(badV24Frame.length))
                  ..add(badV24Frame))
                .toBytes();
        final meta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('id3v24_hibit.mp3', badV24),
        );
        expect(meta.title, isNull);
        expect(meta.artworkBytes, isNull);
      },
    );

    test(
      'rejects RIFF/WAV and AIFF files with out-of-bounds chunk sizes',
      () async {
        final badWav =
            (BytesBuilder()
                  ..add(ascii.encode('RIFF'))
                  ..add(u32le(64))
                  ..add(ascii.encode('WAVE'))
                  ..add(ascii.encode('LIST'))
                  ..add(u32le(0x7FFFFFF0))
                  ..add(const [0, 0, 0, 0]))
                .toBytes();
        final wavMeta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('bad_chunk.wav', badWav),
        );
        expect(wavMeta.title, isNull);
        expect(wavMeta.artworkBytes, isNull);

        final badAiff =
            (BytesBuilder()
                  ..add(ascii.encode('FORM'))
                  ..add(u32be(64))
                  ..add(ascii.encode('AIFF'))
                  ..add(ascii.encode('ID3 '))
                  ..add(u32be(0x7FFFFFF0))
                  ..add(const [0, 0, 0, 0]))
                .toBytes();
        final aiffMeta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('bad_chunk.aiff', badAiff),
        );
        expect(aiffMeta.title, isNull);
        expect(aiffMeta.artworkBytes, isNull);
      },
    );

    test(
      'validates trailing ID3v2 frames within tagSize and ID3v2.3 extended headers',
      () async {
        final validFrame =
            (BytesBuilder()
                  ..add(ascii.encode('TIT2'))
                  ..add(u32be(4))
                  ..add(const [0, 0])
                  ..add(const [3, 0x4F, 0x4B, 0x21]))
                .toBytes();
        final extHeader =
            (BytesBuilder()
                  ..add(u32be(6)) // ID3v2.3 ext header excludes its own 4 bytes
                  ..add(const [0, 0, 0, 0, 0, 0]))
                .toBytes();
        final body = Uint8List.fromList([...extHeader, ...validFrame]);
        final v23 =
            (BytesBuilder()
                  ..add(ascii.encode('ID3'))
                  ..add(const [3, 0, 0x40])
                  ..add(syncSafeBytes(body.length))
                  ..add(body))
                .toBytes();
        // audio_metadata_reader 1.8.1 skips (extSize - 4) on ID3v2.3 extended
        // headers (which exclude their 4-byte length field), so the validator
        // rejects them rather than misparsing extended header bytes as frames.
        final meta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('id3v23_ext.mp3', v23),
        );
        expect(meta.title, isNull);

        // Single 10-byte empty/corrupt trailing frame inside tagSize=10 must be validated.
        final trailingBadV24 =
            (BytesBuilder()
                  ..add(ascii.encode('ID3'))
                  ..add(const [4, 0, 0])
                  ..add(syncSafeBytes(10))
                  ..add(ascii.encode('TIT2'))
                  ..add(const [0x80, 0x00, 0x00, 0x01])
                  ..add(const [0, 0]))
                .toBytes();
        final badTrailingMeta = await AudioMetadataExtractor.extractFromFile(
          writeTempAudio('id3v24_last10.mp3', trailingBadV24),
        );
        expect(badTrailingMeta.title, isNull);
      },
    );
  });
}
