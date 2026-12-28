import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:liquid_glass_suite/liquid_glass_suite.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/documents/offline_document_sanitizer.dart';

/// Strictly offline HTML `WidgetFactory` blocking all remote (`http`/`https`),
/// `file:`, and `asset:` image/CSS/media fetches synchronously with zero
/// network requests while allowing inline `data:image/...` and `data:image/svg+xml`.
class OfflineVaultHtmlWidgetFactory extends WidgetFactory {
  OfflineVaultHtmlWidgetFactory({this.onBlockedExternalMedia});

  final ValueChanged<String>? onBlockedExternalMedia;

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
        final sanitized = sanitizeOfflineSvg(
          utf8.decode(rawBytes, allowMalformed: true),
        );
        return SvgPicture.memory(
          Uint8List.fromList(utf8.encode(sanitized)),
          fit: BoxFit.contain,
        );
      }
      return const _BlockedMediaBadge(label: 'Invalid inline SVG');
    }
    if (lower.startsWith('data:image/')) {
      return super.buildImageWidget(tree, src);
    }

    onBlockedExternalMedia?.call(src.url);
    return const _BlockedMediaBadge(label: 'External media blocked');
  }
}

class _BlockedMediaBadge extends StatelessWidget {
  const _BlockedMediaBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = GlassTheme.colorsOf(context);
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
          Icon(
            Icons.wifi_off_rounded,
            size: 13,
            color: colors.labelSecondary,
          ),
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
