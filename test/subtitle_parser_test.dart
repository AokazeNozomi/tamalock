import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/data/repositories/mock_vault_repository.dart';
import 'package:tamalock/domain/models/vault_models.dart';
import 'package:tamalock/reader/subtitle_parser.dart';
import 'package:tamalock/services/encrypted_media_server.dart';

void main() {
  group('SubtitleParser', () {
    test('parses multi-layer ASS fansub styles, override tags, pos, and frz', () {
      const ass = r'''
[Script Info]
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Arial,68,&H00FFFFFF,&H000000FF,&H00101218,&H80000000,0,0,0,0,100,100,0,0,1,3,1.5,2,60,60,42,1
Style: TopNote,Arial,44,&H00E0F0FF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,2,1,8,40,40,30,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:10.00,0:00:15.50,Default,,0,0,0,,{\i1}Hello{\i0}\N{\c&H00D8FF&}world{\r}!
Dialogue: 1,0:00:10.00,0:00:15.50,TopNote,,0,0,0,,{\an8}TL Note: Sample
Dialogue: 2,0:00:11.00,0:00:14.00,Default,,0,0,0,,{\an5\pos(960,240)\frz-4\fad(200,200)}NEON SIGN
''';

      final cues = SubtitleParser.parse(ass, filename: 'ep01.en.ass');
      expect(cues, hasLength(3));

      final dialogue = cues[0];
      expect(dialogue.playResX, 1920);
      expect(dialogue.playResY, 1080);
      expect(dialogue.alignment, 2);
      expect(dialogue.spans.length, greaterThanOrEqualTo(3));
      expect(dialogue.spans[0].text, 'Hello');
      expect(dialogue.spans[0].style.italic, isTrue);
      // &H00D8FF& is BGR -> R=0xFF, G=0xD8, B=0x00
      final coloredSpan = dialogue.spans.firstWhere((s) => s.text == 'world');
      expect(coloredSpan.style.primaryColor, const Color(0xFFFFD800));

      final note = cues[1];
      expect(note.alignment, 8);
      expect(note.plainText, 'TL Note: Sample');

      final sign = cues[2];
      expect(sign.isPositioned, isTrue);
      expect(sign.posX, 960);
      expect(sign.posY, 240);
      expect(sign.baseStyle.rotationZ, -4.0);
      expect(sign.opacityAt(const Duration(milliseconds: 11100)), closeTo(0.5, 0.05));
      expect(sign.opacityAt(const Duration(milliseconds: 12000)), 1.0);
    });

    test('parses styled SRT with HTML tags and alignment overrides', () {
      const srt = '''
1
00:00:01,000 --> 00:00:04,500
{\\an8}<i>Whispered</i> <font color="#66E8FF">line</font>
''';
      final cues = SubtitleParser.parse(srt, filename: 'movie.srt');
      expect(cues, hasLength(1));
      expect(cues.first.alignment, 8);
      expect(cues.first.spans.any((s) => s.text == 'Whispered' && s.style.italic), isTrue);
      expect(
        cues.first.spans.any(
          (s) => s.text == 'line' && s.style.primaryColor == const Color(0xFF66E8FF),
        ),
        isTrue,
      );
    });

    test('parses WebVTT and skips NOTE/STYLE blocks', () {
      const vtt = '''
WEBVTT

NOTE comment block

STYLE
::cue { color: white; }

00:02.000 --> 00:05.000 line:10% align:center
<v Speaker>Top caption
''';
      final cues = SubtitleParser.parse(vtt, filename: 'clip.vtt');
      expect(cues, hasLength(1));
      expect(cues.first.alignment, 8);
      expect(cues.first.plainText, 'Top caption');
    });

    test('parses LRC lyrics with metadata skipping, multi-timestamps, and inferred end times', () {
      const lrc = '''
[ti:Night Train]
[ar:Midnight Trio]
[00:12.50][00:45.125]Repeated chorus line
[00:05.00]Opening verse
[00:20.00]
''';
      final cues = SubtitleParser.parse(lrc, filename: 'night_train.ja.lrc');
      expect(SubtitleParser.isSupportedFilename('night_train.ja.lrc'), isTrue);
      expect(cues, hasLength(3));

      expect(cues[0].start, const Duration(seconds: 5));
      expect(cues[0].end, const Duration(seconds: 12, milliseconds: 500));
      expect(cues[0].plainText, 'Opening verse');

      expect(cues[1].start, const Duration(seconds: 12, milliseconds: 500));
      expect(cues[1].end, const Duration(seconds: 45, milliseconds: 125));
      expect(cues[1].plainText, 'Repeated chorus line');

      expect(cues[2].start, const Duration(seconds: 45, milliseconds: 125));
      expect(cues[2].end, const Duration(seconds: 51, milliseconds: 125));
      expect(cues[2].plainText, 'Repeated chorus line');
    });

    test('guards zero PlayRes and parses lowercase &h alpha tags in ASS', () {
      const ass = r'''
[Script Info]
PlayResX: 0
PlayResY: -10

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\1a&h80&}Faded
''';
      final cues = SubtitleParser.parse(ass, filename: 'zero_res.ass');
      expect(cues, hasLength(1));
      expect(cues.first.playResX, greaterThan(0));
      expect(cues.first.playResY, greaterThan(0));
      expect(cues.first.spans.first.style.primaryColor.a, closeTo(0.5, 0.02));
    });

    test('infers track labels cleanly from sidecar filenames', () {
      expect(
        SubtitleParser.inferTrackLabel('ep01.en.ass', videoName: 'ep01.mkv'),
        'English',
      );
      expect(
        SubtitleParser.inferTrackLabel('ep01.signs.ass', videoName: 'ep01.mkv'),
        'Signs & Songs',
      );
      expect(
        SubtitleParser.inferTrackLabel('ep01.ass', videoName: 'ep01.mkv'),
        'Sidecar',
      );
    });
  });

  group('EncryptedMediaLoopbackServer', () {
    test('serves byte-range chunks and subtitles strictly in memory with token auth', () async {
      final payload = Uint8List.fromList(List.generate(4096, (i) => i & 0xFF));
      final subBytes = Uint8List.fromList(utf8.encode('[Script Info]\nPlayResY: 720\n'));
      final api = _InMemoryStreamVaultApi(videoBytes: payload, subtitleBytes: subBytes);

      final fixedTimestamp = DateTime.utc(2026, 1, 1);
      final videoItem = VaultItem(
        id: 'vid-1',
        parentFolderId: null,
        kind: VaultItemKind.video,
        name: 'episode01.mkv',
        mimeType: 'video/x-matroska',
        sizeBytes: payload.length,
        createdAt: fixedTimestamp,
        hasThumbnail: false,
      );
      final subItem = VaultItem(
        id: 'sub-1',
        parentFolderId: null,
        kind: VaultItemKind.file,
        name: 'episode01.en.ass',
        mimeType: 'text/x-ssa',
        sizeBytes: subBytes.length,
        createdAt: fixedTimestamp,
        hasThumbnail: false,
        attachedToItemId: 'vid-1',
      );

      final server = await EncryptedMediaLoopbackServer.start(
        vaultRepository: api,
        boxId: 'box-1',
        videoItem: videoItem,
      );
      final client = HttpClient();
      try {
        // 1. Valid byte-range request returns 206 Partial Content
        final req = await client.getUrl(server.videoUri);
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
        final res = await req.close();
        expect(res.statusCode, HttpStatus.partialContent);
        expect(res.headers.value(HttpHeaders.contentRangeHeader), 'bytes 100-199/4096');
        final body = await res.fold<List<int>>([], (acc, c) => acc..addAll(c));
        expect(body, payload.sublist(100, 200));

        // 2. Subtitle endpoint serves decrypted ASS bytes directly from RAM
        final subReq = await client.getUrl(server.subtitleUri(subItem));
        final subRes = await subReq.close();
        expect(subRes.statusCode, HttpStatus.ok);
        final subBody = await subRes.fold<List<int>>([], (acc, c) => acc..addAll(c));
        expect(subBody, subBytes);

        // 3. Invalid session token is rejected with 403 Forbidden
        final badUri = server.videoUri.replace(path: '/video/wrong-token/vid-1.mkv');
        final badReq = await client.getUrl(badUri);
        final badRes = await badReq.close();
        expect(badRes.statusCode, HttpStatus.forbidden);
        await badRes.drain<void>();
      } finally {
        client.close(force: true);
        await server.close();
      }
    });
  });
}

class _InMemoryStreamVaultApi extends MockVaultRepository {
  _InMemoryStreamVaultApi({
    required this.videoBytes,
    required this.subtitleBytes,
  });

  final Uint8List videoBytes;
  final Uint8List subtitleBytes;

  @override
  BoxSummary? findBox(String boxId) => boxId == 'box-1'
      ? BoxSummary(
          id: 'box-1',
          name: 'Test Box',
          unlockPolicy: UnlockPolicy.passwordOnly,
          storageMode: StorageMode.local,
          isUnlocked: true,
          itemCount: 2,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        )
      : null;

  @override
  Future<int> readItemPlaintextSize({
    required String boxId,
    required String itemId,
  }) async => itemId == 'vid-1' ? videoBytes.length : subtitleBytes.length;

  @override
  Future<Uint8List> readItemRange({
    required String boxId,
    required String itemId,
    required int offset,
    required int length,
  }) async {
    final src = itemId == 'vid-1' ? videoBytes : subtitleBytes;
    if (offset >= src.length) return Uint8List(0);
    final end = (offset + length).clamp(offset, src.length);
    return Uint8List.sublistView(src, offset, end);
  }

  @override
  Future<Uint8List> readItemBytes({
    required String boxId,
    required String itemId,
    int? maxPlaintextBytes,
  }) async {
    final bytes = itemId == 'vid-1' ? videoBytes : subtitleBytes;
    if (maxPlaintextBytes != null && bytes.length > maxPlaintextBytes) {
      throw const VaultCryptoException(
        'size_limit_exceeded',
        'Item exceeds size limit.',
      );
    }
    return Uint8List.fromList(bytes);
  }
}
