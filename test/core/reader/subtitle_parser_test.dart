import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/media/subtitle_parser.dart';

void main() {
  group('SubtitleParser', () {
    test(
      'parses multi-layer ASS fansub styles, override tags, pos, and frz',
      () {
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
        final coloredSpan = dialogue.spans.firstWhere((s) => s.text == 'world');
        expect(coloredSpan.style.primaryColorArgb, 0xFFFFD800);

        final note = cues[1];
        expect(note.alignment, 8);
        expect(note.plainText, 'TL Note: Sample');

        final sign = cues[2];
        expect(sign.isPositioned, isTrue);
        expect(sign.posX, 960);
        expect(sign.posY, 240);
        expect(sign.baseStyle.rotationZ, -4.0);
        expect(
          sign.opacityAt(const Duration(milliseconds: 11100)),
          closeTo(0.5, 0.05),
        );
        expect(sign.opacityAt(const Duration(milliseconds: 12000)), 1.0);
      },
    );

    test('parses styled SRT with HTML tags and alignment overrides', () {
      const srt = '''
1
00:00:01,000 --> 00:00:04,500
{\\an8}<i>Whispered</i> <font color="#66E8FF">line</font>
''';
      final cues = SubtitleParser.parse(srt, filename: 'movie.srt');
      expect(cues, hasLength(1));
      expect(cues.first.alignment, 8);
      expect(
        cues.first.spans.any((s) => s.text == 'Whispered' && s.style.italic),
        isTrue,
      );
      expect(
        cues.first.spans.any(
          (s) => s.text == 'line' && s.style.primaryColorArgb == 0xFF66E8FF,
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
      expect(
        ((cues.first.spans.first.style.primaryColorArgb >> 24) & 0xFF) / 255.0,
        closeTo(0.5, 0.02),
      );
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

    test('ASS ignores pre-backslash translator comments and {p1} without drawing mode', () {
      const ass = r'''
[Script Info]
ScriptType: v4.00+
PlayResX: 1280
PlayResY: 720

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{redraw note}\NHello
Dialogue: 0,0:00:05.00,0:00:08.00,Default,,0,0,0,,{p1}Visible
Dialogue: 0,0:00:09.00,0:00:12.00,Default,,0,0,0,,{tl note\i1}Styled
''';

      final cues = SubtitleParser.parse(ass, filename: 'sample.ass');
      expect(cues, hasLength(3));
      expect(cues[0].plainText, '\nHello');
      expect(cues[1].plainText, 'Visible');
      expect(cues[2].plainText, 'Styled');
      expect(
        cues[2].spans.any((s) => s.text == 'Styled' && s.style.italic),
        isTrue,
      );
    });

    test('HTML entity decoding avoids double unescape, keeps comparisons literal, strips <v Speaker>', () {
      const srt = '''
1
00:00:01,000 --> 00:00:03,000
&amp;lt;b&amp;gt;

2
00:00:04,000 --> 00:00:06,000
If x < 5 and y > 3

3
00:00:07,000 --> 00:00:09,000
<v Speaker>Hi</v>
''';

      final cues = SubtitleParser.parseSrt(srt);
      expect(cues, hasLength(3));
      expect(cues[0].plainText, '&lt;b&gt;');
      expect(cues[1].plainText, 'If x < 5 and y > 3');
      expect(cues[2].plainText, 'Hi');
    });

    test('WebVTT and SRT split cues separated by whitespace-only blank lines', () {
      const vtt =
          'WEBVTT\n\n00:00.000 --> 00:02.000\nFirst\n   \n00:03.000 --> 00:05.000\nSecond\n';
      final vttCues = SubtitleParser.parseWebVtt(vtt);
      expect(vttCues, hasLength(2));
      expect(vttCues[0].plainText, 'First');
      expect(vttCues[1].plainText, 'Second');

      const srt =
          '1\n00:00:00,000 --> 00:00:02,000\nOne\n   \n2\n00:00:03,000 --> 00:00:05,000\nTwo\n';
      final srtCues = SubtitleParser.parseSrt(srt);
      expect(srtCues, hasLength(2));
      expect(srtCues[0].plainText, 'One');
      expect(srtCues[1].plainText, 'Two');
    });

    test(
      'resists crafted short-Format ASS and excessive LRC timestamp DoS inputs',
      () {
        final hostileAss =
            '''
[Script Info]
Title: Test
[Events]
Format: Start, End
Dialogue: 0:00:01.00,0:00:02.00,${'{' * 20000}Hello
''';
        final assCues = SubtitleParser.parse(
          hostileAss,
          filename: 'hostile.ass',
        );
        expect(assCues, isA<List<SubtitleCue>>());

        final lrcBomb = '${List.filled(500, '[00:01.00]').join()}Lyrics';
        final lrcCues = SubtitleParser.parse(lrcBomb, filename: 'bomb.lrc');
        expect(lrcCues.length, lessThanOrEqualTo(64));
      },
    );

    test('resists quadratic unclosed-tag and wide-Format ASS DoS', () {
      final sw = Stopwatch()..start();
      final htmlFlood =
          '1\n00:00:01,000 --> 00:00:05,000\n${r'{\ ' * 15000}${'<b ' * 15000}Hi\n';
      final srtCues = SubtitleParser.parse(htmlFlood, filename: 'flood.srt');
      expect(srtCues.length, 1);

      final wideCols = List.generate(2000, (i) => 'Col$i').join(',');
      final wideAss =
          '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text, $wideCols
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\shadInfinity}Hello
''';
      final assCues = SubtitleParser.parse(wideAss, filename: 'wide.ass');
      expect(assCues.length, 1);
      expect(assCues.first.spans.first.style.shadow.isFinite, isTrue);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('normalizes 1-2 digit fractional timestamps in SRT and WebVTT', () {
      const srt = '''
1
00:00:01,20 --> 00:00:01,5
Short SRT cue
''';
      final srtCues = SubtitleParser.parseSrt(srt);
      expect(srtCues, hasLength(1));
      expect(srtCues.first.start, const Duration(milliseconds: 1200));
      expect(srtCues.first.end, const Duration(milliseconds: 1500));
      expect(srtCues.first.plainText, 'Short SRT cue');

      const vtt = '''
WEBVTT

00:00:01.20 --> 00:00:01.5
Short VTT cue
''';
      final vttCues = SubtitleParser.parseWebVtt(vtt);
      expect(vttCues, hasLength(1));
      expect(vttCues.first.start, const Duration(milliseconds: 1200));
      expect(vttCues.first.end, const Duration(milliseconds: 1500));
      expect(vttCues.first.plainText, 'Short VTT cue');
    });

    test('keeps WebVTT alignments locked after malformed or empty blocks', () {
      const vtt = '''
WEBVTT

not-a-time --> still-bad
Ignored malformed cue

00:00.000 --> 00:01.000
   

00:02.000 --> 00:05.000 line:10% align:start
Top left cue
''';
      final cues = SubtitleParser.parseWebVtt(vtt);
      expect(cues, hasLength(1));
      expect(cues.first.plainText, 'Top left cue');
      expect(cues.first.alignment, 7);
    });

    test('keeps WebVTT alignments aligned when NOTE contains --> and handles consecutive blank lines', () {
      const vtt =
          'WEBVTT\n\nNOTE 00:00.000 --> 00:01.000 fake arrow\n  \n  \n00:02.000 --> 00:04.000 line:10% align:end\nRight top\n  \n  \n00:05.000 --> 00:07.000 align:start\nLeft bottom\n';
      final cues = SubtitleParser.parseWebVtt(vtt);
      expect(cues, hasLength(2));
      expect(cues[0].plainText, 'Right top');
      expect(cues[0].alignment, 9);
      expect(cues[1].plainText, 'Left bottom');
      expect(cues[1].alignment, 1);
    });

    test('parses WebVTT cue IDs starting with keyword prefixes while skipping keyword blocks', () {
      const vtt = '''
WEBVTT - Title Header

NOTE comment with arrow 00:00.000 --> 00:01.000
ignored note line

STYLE
::cue { color: white; }

REGION
id:top
width:50%

NOTE_1
00:01.000 --> 00:02.000
Cue with NOTE_1 id

STYLE_2
00:03.000 --> 00:04.000
Cue with STYLE_2 id

REGION_3
00:05.000 --> 00:06.000
Cue with REGION_3 id

WEBVTT_4
00:07.000 --> 00:08.000
Cue with WEBVTT_4 id
''';
      final cues = SubtitleParser.parseWebVtt(vtt);
      expect(cues.map((c) => c.plainText).toList(), [
        'Cue with NOTE_1 id',
        'Cue with STYLE_2 id',
        'Cue with REGION_3 id',
        'Cue with WEBVTT_4 id',
      ]);
    });
  });
}
