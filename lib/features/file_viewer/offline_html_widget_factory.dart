import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/i18n/strings.g.dart';
import '../../core/crypto/pq_crypto.dart';
import '../../core/media/offline_document_sanitizer.dart';

/// Strictly offline HTML `WidgetFactory` blocking all remote (`http`/`https`),
/// `file:`, and `asset:` image/CSS/media fetches synchronously with zero
/// network requests while allowing inline `data:image/...` and `data:image/svg+xml`.
class OfflineVaultHtmlWidgetFactory extends WidgetFactory {
  OfflineVaultHtmlWidgetFactory({
    this.onBlockedExternalMedia,
    this.cacheInlineSvgBytes,
  });

  final ValueChanged<String>? onBlockedExternalMedia;
  final Uint8List Function(String sanitizedSvg)? cacheInlineSvgBytes;

  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  ImageProvider? imageProviderFromFileUri(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  ImageProvider? imageProviderFromAsset(String url) {
    onBlockedExternalMedia?.call(url);
    return null;
  }

  @override
  Widget? buildImageWidget(BuildTree tree, ImageSource src) {
    final lower = src.url.trim().toLowerCase();
    if (lower.startsWith('data:image/svg+xml')) {
      final rawBytes = bytesFromDataUri(src.url);
      if (rawBytes != null && rawBytes.isNotEmpty) {
        final String sanitized;
        try {
          sanitized = sanitizeOfflineSvg(
            utf8.decode(rawBytes, allowMalformed: true),
          );
        } finally {
          PqCrypto.zeroize(rawBytes);
        }
        if (sanitized.trim().isEmpty) {
          return const _BlockedMediaBadge(
            kind: _BlockedMediaKind.invalidInlineSvg,
          );
        }
        final trackedBytes =
            cacheInlineSvgBytes?.call(sanitized) ??
            Uint8List.fromList(utf8.encode(sanitized));
        return SvgPicture.memory(trackedBytes, fit: BoxFit.contain);
      }
      if (rawBytes != null) {
        PqCrypto.zeroize(rawBytes);
      }
      return const _BlockedMediaBadge(kind: _BlockedMediaKind.invalidInlineSvg);
    }
    if (lower.startsWith('data:image/')) {
      return super.buildImageWidget(tree, src);
    }

    onBlockedExternalMedia?.call(src.url);
    return const _BlockedMediaBadge(
      kind: _BlockedMediaKind.externalMediaBlocked,
    );
  }
}

enum _BlockedMediaKind { invalidInlineSvg, externalMediaBlocked }

class _BlockedMediaBadge extends StatelessWidget {
  const _BlockedMediaBadge({required this.kind});

  final _BlockedMediaKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
    final label = switch (kind) {
      _BlockedMediaKind.invalidInlineSvg =>
        context.t.fileViewer.invalidInlineSvg,
      _BlockedMediaKind.externalMediaBlocked =>
        context.t.fileViewer.externalMediaBlocked,
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.trackFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 13, color: colors.labelSecondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.labelSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
