import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/generated/apple_media_api.g.dart',
    swiftOut: [
      'ios/Runner/AppleMediaApi.g.swift',
      'macos/Runner/AppleMediaApi.g.swift',
    ],
    swiftOptions: SwiftOptions(
      errorClassName: 'TamalockPigeonError',
      includeErrorClass: false,
      fileSpecificClassNameComponent: 'AppleMedia',
    ),
  ),
)
class HostComicPageEntry {
  const HostComicPageEntry({
    required this.index,
    required this.name,
    this.width,
    this.height,
  });

  final int index;
  final String name;
  final double? width;
  final double? height;
}

class HostComicChapterEntry {
  const HostComicChapterEntry({
    required this.title,
    required this.startPageIndex,
  });

  final String title;
  final int startPageIndex;
}

class HostComicSessionManifest {
  const HostComicSessionManifest({
    required this.sessionId,
    required this.title,
    required this.format,
    required this.pageCount,
    required this.pages,
    required this.chapters,
  });

  final String sessionId;
  final String title;
  final String format;
  final int pageCount;
  final List<HostComicPageEntry> pages;
  final List<HostComicChapterEntry> chapters;
}

class HostPdfPageInfo {
  const HostPdfPageInfo({required this.width, required this.height});

  final double width;
  final double height;
}

class HostPdfDocumentInfo {
  const HostPdfDocumentInfo({
    required this.sessionId,
    required this.pageCount,
    required this.pages,
  });

  final String sessionId;
  final int pageCount;
  final List<HostPdfPageInfo> pages;
}

class HostPageContextMenuAction {
  const HostPageContextMenuAction({
    required this.title,
    required this.sfSymbol,
    required this.destructive,
  });

  final String title;
  final String sfSymbol;
  final bool destructive;
}

class HostPageContextMenuRegion {
  const HostPageContextMenuRegion({
    required this.pageIndex,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.actions,
  });

  final int pageIndex;
  final double x;
  final double y;
  final double width;
  final double height;
  final List<HostPageContextMenuAction> actions;
}

class HostVisionCapabilities {
  const HostVisionCapabilities({
    required this.hasSubject,
    required this.hasText,
  });

  final bool hasSubject;
  final bool hasText;
}

@HostApi()
abstract class AppleMediaApi {
  @async
  HostComicSessionManifest openComicSession(String boxId, String itemId);

  @async
  Uint8List readComicPage(String sessionId, int pageIndex);

  @async
  void closeComicSession(String sessionId);

  @async
  HostPdfDocumentInfo? pdfOpenFromBytes(Uint8List bytes);

  @async
  Uint8List? pdfRenderPage(
    String sessionId,
    int pageIndex,
    int maxPixelDimension,
  );

  @async
  void pdfClose(String sessionId);

  void setPageContextMenus(List<HostPageContextMenuRegion> regions);

  @async
  String visionPresentOverlay(
    Uint8List bytes,
    double x,
    double y,
    double width,
    double height,
    String mode,
  );

  @async
  HostVisionCapabilities visionDetectCapabilities(Uint8List bytes);

  void visionDismissOverlay();
}
