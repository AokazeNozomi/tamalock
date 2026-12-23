import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'apple_platform_bridge.dart';

/// Stateless bridge receiving native Finder / desktop drag-and-drop file events
/// over `com.aokazenozomi.tamalock/desktop_drop` without third-party plugins.
class DesktopDropService {
  DesktopDropService({
    MethodChannel? channel,
    bool bindChannel = true,
  }) : _channel = channel ?? const MethodChannel('com.aokazenozomi.tamalock/desktop_drop') {
    if (bindChannel) {
      _channel.setMethodCallHandler(_handleMethodCall);
    }
  }

  final MethodChannel _channel;
  final ValueNotifier<bool> _isDragging = ValueNotifier<bool>(false);
  final StreamController<List<StagedImportFile>> _droppedFiles =
      StreamController<List<StagedImportFile>>.broadcast();

  ValueListenable<bool> get isDragging => _isDragging;
  Stream<List<StagedImportFile>> get droppedFiles => _droppedFiles.stream;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'dragEntered':
        _isDragging.value = true;
      case 'dragExited':
        _isDragging.value = false;
      case 'filesDropped':
        _isDragging.value = false;
        final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
        final rawFiles = args['files'] as List<dynamic>? ?? const [];
        final staged = rawFiles
            .whereType<Map<dynamic, dynamic>>()
            .map(StagedImportFile.fromMap)
            .toList();
        if (staged.isNotEmpty) {
          _droppedFiles.add(staged);
        }
    }
    return null;
  }

  /// Programmatic injection helper for unit/widget tests.
  void emitDragState(bool dragging) => _isDragging.value = dragging;

  /// Programmatic injection helper for unit/widget tests.
  void emitDroppedFiles(List<StagedImportFile> files) {
    _isDragging.value = false;
    if (files.isNotEmpty) _droppedFiles.add(files);
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    _isDragging.dispose();
    _droppedFiles.close();
  }
}
