import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/models/vault_models.dart';

/// Describes a dropped batch of external files paired with optional pointer
/// coordinates inside the Flutter viewport so drops can target specific folders.
class DesktopFileDropEvent {
  const DesktopFileDropEvent({required this.files, this.position});

  final List<StagedImportFile> files;
  final Offset? position;
}

/// Callback signature invoked when a native macOS/iOS external drag session
/// lazily requests decryption of a dragged vault item or folder.
typedef ExternalDragFulfillHandler = Future<bool> Function({
  required String dragId,
  required String itemId,
  required String destinationPath,
});

typedef ExternalDragCommitHandler = void Function({
  required String dragId,
  required String itemId,
  required String destinationPath,
});

typedef ExternalDragBeginHandler = String? Function({
  required String boxId,
  required List<String> itemIds,
});

/// Stateless bridge handling bidirectional native desktop/iPadOS drag-and-drop
/// over `com.aokazenozomi.tamalock/desktop_drop` without third-party plugins.
class DesktopDropService {
  DesktopDropService({MethodChannel? channel, bool bindChannel = true})
    : _channel =
          channel ??
          const MethodChannel('com.aokazenozomi.tamalock/desktop_drop'),
      _bindChannel = bindChannel {
    if (bindChannel) {
      _channel.setMethodCallHandler(_handleMethodCall);
    }
  }

  final MethodChannel _channel;
  final bool _bindChannel;
  final ValueNotifier<bool> _isDragging = ValueNotifier<bool>(false);
  final ValueNotifier<Offset?> _dragPosition = ValueNotifier<Offset?>(null);
  final StreamController<DesktopFileDropEvent> _droppedEvents =
      StreamController<DesktopFileDropEvent>.broadcast();

  ExternalDragBeginHandler? _beginHandler;
  ExternalDragFulfillHandler? _fulfillHandler;
  ExternalDragCommitHandler? _commitHandler;
  FutureOr<void> Function(
    String dragId, {
    bool rollback,
    String? itemId,
    String? destinationPath,
  })?
  _cancelHandler;

  ValueListenable<bool> get isDragging => _isDragging;
  ValueListenable<Offset?> get dragPosition => _dragPosition;
  Stream<DesktopFileDropEvent> get droppedEvents => _droppedEvents.stream;

  int _activeBrowserDropTargets = 0;
  bool get hasActiveBrowserDropTarget => _activeBrowserDropTargets > 0;
  void registerBrowserDropTarget() => _activeBrowserDropTargets++;
  void unregisterBrowserDropTarget() {
    if (_activeBrowserDropTargets > 0) _activeBrowserDropTargets--;
  }

  void setExternalDragHandlers({
    ExternalDragBeginHandler? onBegin,
    ExternalDragFulfillHandler? onFulfill,
    ExternalDragCommitHandler? onCommit,
    FutureOr<void> Function(
      String dragId, {
      bool rollback,
      String? itemId,
      String? destinationPath,
    })?
    onCancel,
  }) {
    _beginHandler = onBegin;
    _fulfillHandler = onFulfill;
    _commitHandler = onCommit;
    _cancelHandler = onCancel;
  }

  static Offset? _parseOffset(Map<dynamic, dynamic> args) {
    final x = (args['x'] as num?)?.toDouble();
    final y = (args['y'] as num?)?.toDouble();
    if (x == null || y == null) return null;
    return Offset(x, y);
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
    switch (call.method) {
      case 'dragEntered':
        _isDragging.value = true;
        _dragPosition.value = _parseOffset(args);
      case 'dragUpdated':
        _isDragging.value = true;
        _dragPosition.value = _parseOffset(args);
      case 'dragExited':
        _isDragging.value = false;
        _dragPosition.value = null;
      case 'filesDropped':
        final pos = _parseOffset(args);
        _isDragging.value = false;
        _dragPosition.value = null;
        final rawFiles = args['files'] as List<dynamic>? ?? const [];
        final staged = rawFiles
            .whereType<Map<dynamic, dynamic>>()
            .map(StagedImportFile.fromMap)
            .toList();
        if (staged.isNotEmpty) {
          _droppedEvents.add(
            DesktopFileDropEvent(files: staged, position: pos),
          );
        }
      case 'beginExternalDragSession':
        final boxId = args['boxId'] as String?;
        final rawIds = args['itemIds'] as List<dynamic>? ?? const [];
        final itemIds = rawIds.whereType<String>().toList(growable: false);
        if (boxId == null || itemIds.isEmpty || _beginHandler == null) {
          return null;
        }
        return _beginHandler!(boxId: boxId, itemIds: itemIds);
      case 'fulfillExternalDragItem':
        final dragId = args['dragId'] as String?;
        final itemId = args['itemId'] as String?;
        final destinationPath = args['destinationPath'] as String?;
        if (dragId == null ||
            itemId == null ||
            destinationPath == null ||
            _fulfillHandler == null) {
          return false;
        }
        return _fulfillHandler!(
          dragId: dragId,
          itemId: itemId,
          destinationPath: destinationPath,
        );
      case 'commitExternalDragItem':
        final dragId = args['dragId'] as String?;
        final itemId = args['itemId'] as String?;
        final destinationPath = args['destinationPath'] as String?;
        if (dragId != null && itemId != null && destinationPath != null) {
          _commitHandler?.call(
            dragId: dragId,
            itemId: itemId,
            destinationPath: destinationPath,
          );
        }
      case 'cancelExternalDragSession':
        final dragId = args['dragId'] as String?;
        final rollback = args['rollback'] as bool? ?? false;
        final itemId = args['itemId'] as String?;
        final destinationPath = args['destinationPath'] as String?;
        if (dragId != null) {
          await _cancelHandler?.call(
            dragId,
            rollback: rollback,
            itemId: itemId,
            destinationPath: destinationPath,
          );
        }
    }
    return null;
  }

  /// Requests native OS drag initiation carrying both internal vault payload
  /// metadata and lazy external file promises.
  Future<bool> startExternalDrag({
    required String dragId,
    required String boxId,
    required List<Map<String, dynamic>> items,
    required Offset origin,
    Uint8List? previewPng,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('startExternalDrag', {
        'dragId': dragId,
        'boxId': boxId,
        'items': items,
        'x': origin.dx,
        'y': origin.dy,
        'previewPng': ?previewPng,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Enables native iOS/iPadOS `UIDropInteraction` without hijacking
  /// single-finger drag gestures inside the Flutter viewport.
  Future<void> enableIosDropTarget() async {
    try {
      await _channel.invokeMethod<void>('enableIosDropTarget');
    } on MissingPluginException {
      // No-op outside iOS/iPadOS.
    } on PlatformException {
      // Non-fatal.
    }
  }

  /// Programmatic injection helper for unit/widget tests.
  void emitDragState(bool dragging, {Offset? position}) {
    _isDragging.value = dragging;
    _dragPosition.value = dragging ? position : null;
  }

  /// Programmatic injection helper for unit/widget tests.
  void emitDroppedFiles(List<StagedImportFile> files, {Offset? position}) {
    _isDragging.value = false;
    _dragPosition.value = null;
    if (files.isNotEmpty) {
      _droppedEvents.add(
        DesktopFileDropEvent(files: files, position: position),
      );
    }
  }

  void dispose() {
    _beginHandler = null;
    _fulfillHandler = null;
    _commitHandler = null;
    _cancelHandler = null;
    if (_bindChannel) {
      _channel.setMethodCallHandler(null);
    }
    _isDragging.dispose();
    _dragPosition.dispose();
    _droppedEvents.close();
  }
}
