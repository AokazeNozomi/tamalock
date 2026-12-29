import 'package:material_ui/material_ui.dart';

/// Allows photo/gallery viewers inside a translucent [CustomRoute] to fade the
/// route backdrop behind them during vertical drag-to-dismiss without wrapping
/// Liquid Glass chrome in `Opacity` or `FadeTransition`.
class MediaViewerBackdropScope extends InheritedWidget {
  const MediaViewerBackdropScope({
    super.key,
    required this.dismissAlpha,
    required super.child,
  });

  final ValueNotifier<double> dismissAlpha;

  static MediaViewerBackdropScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<MediaViewerBackdropScope>();
  }

  @override
  bool updateShouldNotify(covariant MediaViewerBackdropScope oldWidget) =>
      oldWidget.dismissAlpha != dismissAlpha;
}

/// Route transition backdrop fading only a solid black scrim behind [child],
/// keeping Hero flights and Liquid Glass chrome strictly un-faded.
class MediaViewerRouteBackdrop extends StatefulWidget {
  const MediaViewerRouteBackdrop({
    super.key,
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  State<MediaViewerRouteBackdrop> createState() =>
      _MediaViewerRouteBackdropState();
}

class _MediaViewerRouteBackdropState extends State<MediaViewerRouteBackdrop> {
  final ValueNotifier<double> _dismissAlpha = ValueNotifier<double>(1.0);

  @override
  void dispose() {
    _dismissAlpha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MediaViewerBackdropScope(
      dismissAlpha: _dismissAlpha,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([widget.animation, _dismissAlpha]),
            builder: (_, _) {
              final routeT = Curves.easeOutCubic.transform(
                widget.animation.value.clamp(0.0, 1.0),
              );
              return ColoredBox(
                color: Colors.black.withValues(
                  alpha: (routeT * _dismissAlpha.value).clamp(0.0, 1.0),
                ),
              );
            },
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// Shared `CustomRoute.transitionsBuilder` for Hero photo/gallery viewers.
Widget buildMediaViewerRouteTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  return MediaViewerRouteBackdrop(animation: animation, child: child);
}
