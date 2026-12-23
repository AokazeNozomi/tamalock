import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_media/liquid_glass_media.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child, {bool dark = true}) => LiquidGlassWidgets.wrap(
  brightnessResolver: Theme.maybeBrightnessOf,
  theme: const GlassThemeData.ios27(),
  child: MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: Scaffold(body: child),
  ),
);

void main() {
  test('MediaTimeFormat and LiquidGlassVideoScrubber format m:ss and h:mm:ss', () {
    expect(MediaTimeFormat.format(-5), '0:00');
    expect(MediaTimeFormat.format(double.nan), '0:00');
    expect(MediaTimeFormat.format(0), '0:00');
    expect(MediaTimeFormat.format(65), '1:05');
    expect(MediaTimeFormat.format(612), '10:12');
    expect(MediaTimeFormat.format(3600), '1:00:00');
    expect(MediaTimeFormat.format(3912), '1:05:12');
    expect(
      MediaTimeFormat.formatDuration(
        const Duration(hours: 2, minutes: 3, seconds: 4),
      ),
      '2:03:04',
    );
    expect(MediaTimeFormat.formatRange(42, 68), '0:42 – 1:08');
    expect(MediaTimeFormat.formatRange(3665, null), '1:01:05');
    expect(LiquidGlassVideoScrubber.formatTime(0), '0:00');
    expect(LiquidGlassVideoScrubber.formatTime(65), '1:05');
    expect(LiquidGlassVideoScrubber.formatTime(3912), '1:05:12');
    const longClip = MediaClipBookmark(
      id: 'long',
      title: 'Finale',
      startSeconds: 3605,
      endSeconds: 3720,
    );
    expect(longClip.formattedRange(), '1:00:05 – 1:02:00');
  });

  testWidgets('AudioStudioCrystalDock keeps play button horizontally centered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Center(
          child: SizedBox(
            width: 480,
            child: AudioStudioCrystalDock(
              progress: 0.35,
              durationSeconds: 180,
              isPlaying: false,
              onSeek: (_) {},
              onTogglePlay: () {},
              leadingWing: const SizedBox(width: 96, height: 32),
              trailingWing: const SizedBox(width: 24, height: 32),
            ),
          ),
        ),
      ),
    );

    final dockBox = tester.getRect(find.byType(AudioStudioCrystalDock));
    final playIconCenter = tester.getCenter(
      find.byIcon(Icons.play_arrow_rounded),
    );
    expect((playIconCenter.dx - dockBox.center.dx).abs(), lessThan(1.5));
  });

  testWidgets('DualCaptionsMenu selects primary and secondary tracks', (
    tester,
  ) async {
    String? primary = 'en';
    String? secondary;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (_, setState) => DualCaptionsMenu(
            tracks: const [
              CaptionTrackOption(
                id: 'en',
                label: 'English',
                formatBadge: 'ASS',
              ),
              CaptionTrackOption(
                id: 'ja',
                label: 'Japanese',
                formatBadge: 'SRT',
              ),
            ],
            primaryTrackId: primary,
            secondaryTrackId: secondary,
            onSelectPrimary: (id) => setState(() => primary = id),
            onToggleSecondary: (id) => setState(() => secondary = id),
            onMoreLanguages: () {},
          ),
        ),
        dark: false,
      ),
    );
    expect(find.text('More Languages…'), findsOneWidget);
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(secondary, 'ja');
  });

  testWidgets('MediaSplitDeck switches cleanly between Clips and Transcript', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const MediaSplitDeck(
          clips: [
            MediaClipBookmark(
              id: 'c1',
              title: 'Chorus Hook',
              startSeconds: 42,
              endSeconds: 68,
            ),
          ],
          cues: [
            MediaTranscriptCue(
              id: 'q1',
              startSeconds: 0,
              endSeconds: 10,
              primaryText: 'First lyric line',
            ),
          ],
          currentSeconds: 4,
        ),
      ),
    );
    expect(find.text('Chorus Hook'), findsOneWidget);
    await tester.tap(find.text('Transcript'));
    await tester.pumpAndSettle();
    expect(find.text('First lyric line'), findsOneWidget);
  });

  testWidgets('MediaSplitDeck supports externally controlled tabIndex', (
    tester,
  ) async {
    var tab = 0;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (_, setState) => MediaSplitDeck(
            tabIndex: tab,
            onTabChanged: (t) => setState(() => tab = t),
            clips: const [
              MediaClipBookmark(id: 'c1', title: 'Bridge', startSeconds: 10),
            ],
            cues: const [
              MediaTranscriptCue(
                id: 'q1',
                startSeconds: 0,
                endSeconds: 5,
                primaryText: 'Controlled cue',
              ),
            ],
            currentSeconds: 1,
          ),
        ),
        dark: false,
      ),
    );
    expect(find.text('Bridge'), findsOneWidget);
    await tester.tap(find.text('Transcript'));
    await tester.pumpAndSettle();
    expect(tab, 1);
    expect(find.text('Controlled cue'), findsOneWidget);
  });

  testWidgets(
    'CompactVideoTransportDock centers play button with asymmetric wings',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          Center(
            child: SizedBox(
              width: 440,
              child: CompactVideoTransportDock(
                progress: 0.25,
                positionSeconds: 45,
                durationSeconds: 180,
                isPlaying: false,
                activeLoopLabel: 'A–B Loop',
                onSeek: (_) {},
                onTogglePlay: () {},
                leadingWing: GlassButton.custom(
                  height: 30,
                  surfaceStyle: GlassSurfaceStyle.solid,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 15),
                  onTap: () {},
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('Clip', style: TextStyle(fontSize: 12)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final dockBox = tester.getRect(find.byType(CompactVideoTransportDock));
      final playCenter = tester.getCenter(
        find.byIcon(Icons.play_arrow_rounded),
      );
      expect((playCenter.dx - dockBox.center.dx).abs(), lessThan(1.5));
      expect(find.text('A–B Loop'), findsOneWidget);
    },
  );

  testWidgets(
    'MediaActionPlatter opens ClipBookmarksPopoverContent and DualCaptionsMenu',
    (tester) async {
      var marked = false;
      var muted = false;
      await tester.pumpWidget(
        _wrap(
          Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: AdaptiveLiquidGlassLayer(
                quality: GlassQuality.premium,
                child: MediaActionPlatter(
                  currentSeconds: 12,
                  pendingMarkStartSeconds: null,
                  clips: const [
                    MediaClipBookmark(
                      id: 'c1',
                      title: 'Intro',
                      startSeconds: 5,
                      endSeconds: 15,
                    ),
                  ],
                  selectedClipId: null,
                  tracks: const [
                    CaptionTrackOption(id: 'en', label: 'English'),
                  ],
                  primaryTrackId: 'en',
                  secondaryTrackId: null,
                  muted: muted,
                  onMarkPoint: () => marked = true,
                  onMarkRangeToggle: () {},
                  onSelectClip: (_) {},
                  onToggleLoopClip: (_) {},
                  onDeleteClip: (_) {},
                  onSelectPrimaryTrack: (_) {},
                  onToggleSecondaryTrack: (_) {},
                  onMoreLanguages: () {},
                  onImportSubtitles: () {},
                  onToggleMute: () => muted = !muted,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Bookmarks'));
      await tester.pumpAndSettle();
      expect(find.text('Mark 0:12'), findsOneWidget);
      await tester.tap(find.text('Mark 0:12'));
      await tester.pumpAndSettle();
      expect(marked, isTrue);

      await tester.tap(find.bySemanticsLabel('Mute'));
      expect(muted, isTrue);
    },
  );
}
