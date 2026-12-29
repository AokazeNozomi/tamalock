import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../app/i18n/strings.g.dart';
import '../../../app/theme.dart';
import 'video_player_model.dart';

/// Interactive video viewport supporting tap-to-toggle HUD, double-tap seek
/// or aspect toggle, press-and-hold 2x speed, and zoomable media playback.
class EncryptedVideoStage extends StatefulWidget {
  const EncryptedVideoStage({
    super.key,
    required this.state,
    required this.positionSecondsListenable,
    required this.videoController,
    required this.seekFeedbackDeltaSeconds,
    required this.onToggleHud,
    required this.onDoubleTapSeek,
    required this.onToggleAspectFit,
    required this.onHoldFastForwardChanged,
  });

  final VideoPlayerState state;
  final ValueListenable<double> positionSecondsListenable;
  final VideoController? videoController;
  final int seekFeedbackDeltaSeconds;
  final VoidCallback onToggleHud;
  final ValueChanged<int> onDoubleTapSeek;
  final VoidCallback onToggleAspectFit;
  final ValueChanged<bool> onHoldFastForwardChanged;

  @override
  State<EncryptedVideoStage> createState() => _EncryptedVideoStageState();
}

class _EncryptedVideoStageState extends State<EncryptedVideoStage> {
  Offset? _lastDoubleTapLocal;

  @override
  Widget build(BuildContext context) {
    final fit = widget.state.fitCover ? BoxFit.cover : BoxFit.contain;

    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleHud,
          onDoubleTapDown: (details) =>
              _lastDoubleTapLocal = details.localPosition,
          onDoubleTap: () {
            final width = constraints.maxWidth;
            final x = _lastDoubleTapLocal?.dx ?? (width / 2);
            if (x < width / 3) {
              widget.onDoubleTapSeek(-10);
            } else if (x > width * 2 / 3) {
              widget.onDoubleTapSeek(10);
            } else {
              widget.onToggleAspectFit();
            }
          },
          onLongPressStart: (_) => widget.onHoldFastForwardChanged(true),
          onLongPressEnd: (_) => widget.onHoldFastForwardChanged(false),
          onLongPressCancel: () => widget.onHoldFastForwardChanged(false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ZoomableMediaViewport(
                minScale: 1.0,
                maxScale: 4.0,
                shouldHandleDoubleTap: (_, _) => false,
                child: Center(
                  child: widget.videoController != null
                      ? Video(
                          controller: widget.videoController!,
                          controls: NoVideoControls,
                          fit: fit,
                          fill: Colors.black,
                        )
                      : _PreviewVideoCanvas(
                          state: widget.state,
                          fit: fit,
                          positionSecondsListenable:
                              widget.positionSecondsListenable,
                        ),
                ),
              ),
              if (widget.state.isHoldingFastForward)
                Positioned(
                  top: 72,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Text(
                        context.t.mediaPlayback.video.fastForward2x,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.seekFeedbackDeltaSeconds != 0)
                IgnorePointer(
                  child: Align(
                    alignment: widget.seekFeedbackDeltaSeconds < 0
                        ? const Alignment(-0.55, 0)
                        : const Alignment(0.55, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x99000000),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        widget.seekFeedbackDeltaSeconds > 0
                            ? context.t.mediaPlayback.video.seekForward(
                                seconds: widget.seekFeedbackDeltaSeconds,
                              )
                            : context.t.mediaPlayback.video.seekBackward(
                                seconds: widget.seekFeedbackDeltaSeconds,
                              ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.state.isInitializing)
                const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.labelSecondary,
                  ),
                ),
              if (widget.state.errorMessage != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      widget.state.errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.destructive,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PreviewVideoCanvas extends StatelessWidget {
  const _PreviewVideoCanvas({
    required this.state,
    required this.fit,
    required this.positionSecondsListenable,
  });

  final VideoPlayerState state;
  final BoxFit fit;
  final ValueListenable<double> positionSecondsListenable;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF141824), Color(0xFF0A0C12), Color(0xFF050608)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (state.thumbnailBytes != null && state.thumbnailBytes!.isNotEmpty)
            Image.memory(state.thumbnailBytes!, fit: fit, gaplessPlayback: true)
          else if (!state.showHud)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.videocam_outlined,
                    size: 40,
                    color: Colors.white.withValues(alpha: 0.42),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    state.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          if (state.transcriptCues.isNotEmpty)
            ValueListenableBuilder<double>(
              valueListenable: positionSecondsListenable,
              builder: (_, pos, _) {
                final activeCue = state.transcriptCues
                    .where((c) => c.containsTime(pos))
                    .firstOrNull;
                if (activeCue == null) return const SizedBox.shrink();
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (activeCue.secondaryText != null)
                      Positioned(
                        top: 56,
                        left: 24,
                        right: 24,
                        child: Text(
                          activeCue.secondaryText!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Colors.black, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: 24,
                      left: 24,
                      right: 24,
                      child: Text(
                        activeCue.primaryText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
