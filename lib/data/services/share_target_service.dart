import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/vault_models.dart';

/// Receives incoming OS share / "Save to Tamalock" batches across:
/// - Android `ShareReceiverActivity` (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`)
/// - Windows Explorer right-click `Save to Tamalock` (`--save-files` IPC)
/// - Linux `.desktop` `Save to Tamalock` (`--save-files` GApplication IPC)
class ShareTargetService {
  ShareTargetService({
    MethodChannel? channel,
    bool bindChannel = true,
  }) : _channel =
           channel ??
           const MethodChannel('com.aokazenozomi.tamalock/share_target'),
       _bindChannel = bindChannel {
    if (bindChannel) {
      _channel.setMethodCallHandler(_handleMethodCall);
    }
  }

  final MethodChannel _channel;
  final bool _bindChannel;
  final List<List<StagedImportFile>> _bufferedBatches = [];
  late final StreamController<List<StagedImportFile>> _incomingFiles =
      StreamController<List<StagedImportFile>>.broadcast(
        onListen: _flushBufferedBatches,
      );

  Stream<List<StagedImportFile>> get incomingFiles => _incomingFiles.stream;

  void _flushBufferedBatches() {
    if (_bufferedBatches.isEmpty || _incomingFiles.isClosed) return;
    final pending = List<List<StagedImportFile>>.from(_bufferedBatches);
    _bufferedBatches.clear();
    scheduleMicrotask(() {
      if (_incomingFiles.isClosed) return;
      for (final batch in pending) {
        if (_incomingFiles.hasListener) {
          _incomingFiles.add(batch);
        } else {
          _bufferedBatches.add(batch);
        }
      }
    });
  }

  Future<void> drainPendingOnStartup() async {
    if (!_bindChannel) return;
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'takePendingSharedFiles',
      );
      _emitRaw(raw);
    } on MissingPluginException {
      // No-op on platforms using out-of-process Share Extensions (iOS/macOS).
    }
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'sharedFiles') {
      final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
      _emitRaw(args['files'] as List<dynamic>?);
    }
    return null;
  }

  void _emitRaw(List<dynamic>? raw) {
    if (raw == null || raw.isEmpty) return;
    final staged = raw
        .whereType<Map<dynamic, dynamic>>()
        .map(StagedImportFile.fromMap)
        .toList(growable: false);
    if (staged.isEmpty || _incomingFiles.isClosed) return;
    if (_incomingFiles.hasListener) {
      _incomingFiles.add(staged);
    } else {
      _bufferedBatches.add(staged);
    }
  }

  /// Programmatic test helper.
  @visibleForTesting
  void emitSharedFiles(List<StagedImportFile> files) {
    if (files.isEmpty || _incomingFiles.isClosed) return;
    if (_incomingFiles.hasListener) {
      _incomingFiles.add(files);
    } else {
      _bufferedBatches.add(files);
    }
  }

  void dispose() {
    _bufferedBatches.clear();
    if (_bindChannel) {
      _channel.setMethodCallHandler(null);
    }
    _incomingFiles.close();
  }
}
