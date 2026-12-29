import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';

class _NewBoxIntent extends Intent {
  const _NewBoxIntent();
}

class _OpenExistingIntent extends Intent {
  const _OpenExistingIntent();
}

class _LockActiveBoxIntent extends Intent {
  const _LockActiveBoxIntent();
}

class _LockAllBoxesIntent extends Intent {
  const _LockAllBoxesIntent();
}

class _OpenSettingsIntent extends Intent {
  const _OpenSettingsIntent();
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

/// Native macOS `PlatformMenuBar` + cross-platform desktop keyboard shortcuts
/// (`⌘N`, `⌘O`, `⌘L`, `⇧⌘L`, `⌘,`, `⌘\`, `⌘F` — automatically using `Ctrl` on
/// Windows/Linux) wrapping the root Workspace cleanly.
class TamalockDesktopShell extends StatelessWidget {
  const TamalockDesktopShell({
    super.key,
    required this.child,
    required this.canLockActiveBox,
    required this.hasUnlockedBoxes,
    required this.onNewBox,
    required this.onOpenExisting,
    required this.onLockActiveBox,
    required this.onLockAllBoxes,
    required this.onOpenSettings,
    required this.onToggleSidebar,
    this.onFocusSearch,
  });

  final Widget child;
  final bool canLockActiveBox;
  final bool hasUnlockedBoxes;
  final VoidCallback onNewBox;
  final VoidCallback onOpenExisting;
  final VoidCallback onLockActiveBox;
  final VoidCallback onLockAllBoxes;
  final VoidCallback onOpenSettings;
  final VoidCallback onToggleSidebar;
  final VoidCallback? onFocusSearch;

  @override
  Widget build(BuildContext context) {
    final isApple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;

    SingleActivator mod(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, meta: isApple, control: !isApple, shift: shift);

    final shortcuts = <ShortcutActivator, Intent>{
      mod(LogicalKeyboardKey.keyN): const _NewBoxIntent(),
      mod(LogicalKeyboardKey.keyO): const _OpenExistingIntent(),
      mod(LogicalKeyboardKey.keyL): const _LockActiveBoxIntent(),
      mod(LogicalKeyboardKey.keyL, shift: true): const _LockAllBoxesIntent(),
      mod(LogicalKeyboardKey.comma): const _OpenSettingsIntent(),
      mod(LogicalKeyboardKey.backslash): const _ToggleSidebarIntent(),
      mod(LogicalKeyboardKey.keyF): const _FocusSearchIntent(),
    };

    final actions = <Type, Action<Intent>>{
      _NewBoxIntent: CallbackAction<_NewBoxIntent>(
        onInvoke: (_) {
          onNewBox();
          return null;
        },
      ),
      _OpenExistingIntent: CallbackAction<_OpenExistingIntent>(
        onInvoke: (_) {
          onOpenExisting();
          return null;
        },
      ),
      _LockActiveBoxIntent: CallbackAction<_LockActiveBoxIntent>(
        onInvoke: (_) {
          if (canLockActiveBox) onLockActiveBox();
          return null;
        },
      ),
      _LockAllBoxesIntent: CallbackAction<_LockAllBoxesIntent>(
        onInvoke: (_) {
          if (hasUnlockedBoxes) onLockAllBoxes();
          return null;
        },
      ),
      _OpenSettingsIntent: CallbackAction<_OpenSettingsIntent>(
        onInvoke: (_) {
          onOpenSettings();
          return null;
        },
      ),
      _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
        onInvoke: (_) {
          onToggleSidebar();
          return null;
        },
      ),
      _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
        onInvoke: (_) {
          onFocusSearch?.call();
          return null;
        },
      ),
    };

    Widget body = Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: actions,
        child: Focus(autofocus: true, child: child),
      ),
    );

    if (defaultTargetPlatform == TargetPlatform.macOS) {
      final tr = context.t;
      body = PlatformMenuBar(
        menus: [
          PlatformMenu(
            label: tr.app.appName,
            menus: [
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: tr.workspace.menu.settingsEllipsis,
                    shortcut: const SingleActivator(
                      LogicalKeyboardKey.comma,
                      meta: true,
                    ),
                    onSelected: onOpenSettings,
                  ),
                ],
              ),
              if (PlatformProvidedMenuItem.hasMenu(
                PlatformProvidedMenuItemType.hide,
              ))
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.hide,
                ),
              if (PlatformProvidedMenuItem.hasMenu(
                PlatformProvidedMenuItemType.quit,
              ))
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.quit,
                ),
            ],
          ),
          PlatformMenu(
            label: tr.workspace.menu.file,
            menus: [
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: tr.workspace.menu.newBoxEllipsis,
                    shortcut: const SingleActivator(
                      LogicalKeyboardKey.keyN,
                      meta: true,
                    ),
                    onSelected: onNewBox,
                  ),
                  PlatformMenuItem(
                    label: tr.workspace.openExistingEllipsis,
                    shortcut: const SingleActivator(
                      LogicalKeyboardKey.keyO,
                      meta: true,
                    ),
                    onSelected: onOpenExisting,
                  ),
                ],
              ),
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: tr.app.common.lockBox,
                    shortcut: const SingleActivator(
                      LogicalKeyboardKey.keyL,
                      meta: true,
                    ),
                    onSelected: canLockActiveBox ? onLockActiveBox : null,
                  ),
                  PlatformMenuItem(
                    label: tr.workspace.menu.lockAllBoxes,
                    shortcut: const SingleActivator(
                      LogicalKeyboardKey.keyL,
                      meta: true,
                      shift: true,
                    ),
                    onSelected: hasUnlockedBoxes ? onLockAllBoxes : null,
                  ),
                ],
              ),
            ],
          ),
          PlatformMenu(
            label: tr.workspace.menu.view,
            menus: [
              PlatformMenuItem(
                label: tr.workspace.menu.toggleSidebar,
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.backslash,
                  meta: true,
                ),
                onSelected: onToggleSidebar,
              ),
              PlatformMenuItem(
                label: tr.workspace.menu.searchBox,
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  meta: true,
                ),
                onSelected: onFocusSearch,
              ),
            ],
          ),
        ],
        child: body,
      );
    }

    return body;
  }
}
