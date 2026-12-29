import 'dart:async';
import 'dart:math' as math;

import 'package:adaptive_fold_kit/adaptive_fold_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/preferences_repository.dart';
import '../../domain/repositories/vault_repository.dart';
import '../../platform/tamalock_platform_bridge.dart';
import '../../domain/use_cases/lock_vault_use_case.dart';

/// Observes application lifecycle, OS session lock events, and foldable window
/// metric transitions across all 6 platforms:
/// - **Background auto-lock**: Locks all boxes when entering background/hidden
///   if `preferences.autoLockOnBackground` is enabled.
/// - **OS Session Lock**: Locks all boxes immediately on Windows `Win+L`
///   (`WM_WTSSESSION_CHANGE`) or Linux D-Bus `login1`/`ScreenSaver` lock.
/// - **Live CRDT resume sync**: Calls `vaultRepository.syncUnlockedBoxes()` on
///   resume to merge any `.tmm` ops written by Share/Files extensions or sync.
/// - **Lock on Fold**: Detects unfolded -> folded-cover transitions (including
///   tall Android foldables like Galaxy Z Fold where cover height > 720dp) and
///   native hinge-closed events, immediately locking all boxes when
///   `preferences.lockOnFold` is enabled.
class FoldContinuityObserver extends StatefulWidget {
  const FoldContinuityObserver({
    super.key,
    required this.vaultRepository,
    required this.preferencesRepository,
    required this.lockVaultUseCase,
    this.platformBridge,
    required this.child,
  });

  final VaultRepository vaultRepository;
  final PreferencesRepository preferencesRepository;
  final LockVaultUseCase lockVaultUseCase;
  final TamalockPlatformBridge? platformBridge;
  final Widget child;

  @override
  State<FoldContinuityObserver> createState() => _FoldContinuityObserverState();
}

class _FoldContinuityObserverState extends State<FoldContinuityObserver>
    with WidgetsBindingObserver {
  double? _prevMinDim;
  double? _prevMaxDim;
  bool _prevWasHalfOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bindNativeEvents(widget.platformBridge);
  }

  @override
  void didUpdateWidget(covariant FoldContinuityObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.platformBridge != widget.platformBridge) {
      _unbindNativeEvents(oldWidget.platformBridge);
      _bindNativeEvents(widget.platformBridge);
    }
  }

  void _bindNativeEvents(TamalockPlatformBridge? bridge) {
    bridge?.setHingeFoldedHandler(() {
      if (widget.preferencesRepository.preferences.lockOnFold &&
          widget.vaultRepository.hasAnyUnlockedBox) {
        widget.lockVaultUseCase.lockAll();
      }
    });
    bridge?.setOsSessionLockedHandler(() {
      if (widget.vaultRepository.hasAnyUnlockedBox) {
        widget.lockVaultUseCase.lockAll();
      }
    });
  }

  void _unbindNativeEvents(TamalockPlatformBridge? bridge) {
    bridge?.setHingeFoldedHandler(null);
    bridge?.setOsSessionLockedHandler(null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _evaluateFoldTransition(MediaQuery.maybeOf(context));
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluateFoldTransition(MediaQuery.maybeOf(context));
    });
  }

  void _evaluateFoldTransition(MediaQueryData? mq) {
    if (mq == null) return;
    // Never trigger metric-based lockAll() on macOS, Windows, Linux, or
    // non-foldable devices (e.g. desktop window resizes or iPad Slide Over).
    if (!widget.vaultRepository.capabilities.supportsFoldPostures) {
      _prevMinDim = null;
      _prevMaxDim = null;
      _prevWasHalfOpened = false;
      return;
    }

    final fold = FoldPostureGeometry.fromMediaQuery(mq);
    final currMinDim = math.min(mq.size.width, mq.size.height);
    final currMaxDim = math.max(mq.size.width, mq.size.height);

    final prevMin = _prevMinDim;
    final prevMax = _prevMaxDim;
    final prevHalfOpened = _prevWasHalfOpened;

    _prevMinDim = currMinDim;
    _prevMaxDim = currMaxDim;
    _prevWasHalfOpened = fold.isHalfOpened;

    if (prevMin == null || prevMax == null) return;

    // Reject 90° orientation swaps (e.g. phone landscape 852x393 -> portrait
    // 393x852) where (minDim, maxDim) remain unchanged.
    final isOrientationSwap =
        (currMinDim - prevMin).abs() < 1.0 &&
        (currMaxDim - prevMax).abs() < 1.0 &&
        fold.isHalfOpened == prevHalfOpened;
    if (isOrientationSwap) return;

    // Genuine fold-shut collapse: physical inner screen contracted down to a
    // narrow cover screen (< 500dp short side), or exited half-opened posture
    // into a narrow cover screen.
    final unfoldedCollapsed =
        prevMin >= 560.0 && !fold.isHalfOpened && currMinDim < 500.0;
    final halfOpenedCollapsed =
        prevHalfOpened && !fold.isHalfOpened && currMinDim < 500.0;

    if ((unfoldedCollapsed || halfOpenedCollapsed) &&
        widget.preferencesRepository.preferences.lockOnFold &&
        widget.vaultRepository.hasAnyUnlockedBox) {
      widget.lockVaultUseCase.lockAll();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final prefs = widget.preferencesRepository.preferences;
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        prefs.autoLockOnBackground &&
        widget.vaultRepository.hasAnyUnlockedBox) {
      widget.lockVaultUseCase.lockAll();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(
        widget.vaultRepository.syncUnlockedBoxes().catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _unbindNativeEvents(widget.platformBridge);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
