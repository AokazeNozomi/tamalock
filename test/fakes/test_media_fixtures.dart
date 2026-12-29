import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tamalock/core/crypto/pq_crypto.dart';
import 'package:tamalock/core/storage/tamalock_bundle_store.dart';
import 'package:tamalock/data/repositories/local_vault_repository.dart';
import 'package:tamalock/data/services/tamalock_platform_bridge.dart';
import 'package:tamalock/core/models/vault_models.dart';

/// Shared valid 1x1 RGB PNG fixture bytes (67 bytes).
final Uint8List kTestPng1x1 = Uint8List.fromList(const <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x02,
  0x00,
  0x00,
  0x00,
  0x90,
  0x77,
  0x53,
  0xDE,
  0x00,
  0x00,
  0x00,
  0x0C,
  0x49,
  0x44,
  0x41,
  0x54,
  0x08,
  0xD7,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0x00,
  0x00,
  0x03,
  0x01,
  0x01,
  0x00,
  0x18,
  0xDD,
  0x8D,
  0xB0,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

/// Base64-encoded 1x1 transparent PNG fixture.
const String kTestPng1x1TransparentBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

/// Builds a minimal valid Stored or Deflate ZIP archive in memory for unit tests
/// without external package dependencies.
Uint8List buildMinimalTestZip(
  Map<String, Uint8List> files, {
  bool deflate = false,
}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var entryCount = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final raw = entry.value;
    final payload = deflate
        ? Uint8List.fromList(ZLibEncoder(raw: true).convert(raw))
        : raw;
    final method = deflate ? 8 : 0;
    final localOffset = out.length;

    final lh = ByteData(30);
    lh.setUint32(0, 0x04034b50, Endian.little);
    lh.setUint16(4, 20, Endian.little);
    lh.setUint16(8, method, Endian.little);
    lh.setUint32(18, payload.length, Endian.little);
    lh.setUint32(22, raw.length, Endian.little);
    lh.setUint16(26, nameBytes.length, Endian.little);
    out.add(lh.buffer.asUint8List());
    out.add(nameBytes);
    out.add(payload);

    final ch = ByteData(46);
    ch.setUint32(0, 0x02014b50, Endian.little);
    ch.setUint16(4, 20, Endian.little);
    ch.setUint16(6, 20, Endian.little);
    ch.setUint16(10, method, Endian.little);
    ch.setUint32(20, payload.length, Endian.little);
    ch.setUint32(24, raw.length, Endian.little);
    ch.setUint16(28, nameBytes.length, Endian.little);
    ch.setUint32(42, localOffset, Endian.little);
    central.add(ch.buffer.asUint8List());
    central.add(nameBytes);
    entryCount++;
  }

  final cdOffset = out.length;
  final cdBytes = central.toBytes();
  out.add(cdBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, entryCount, Endian.little);
  eocd.setUint16(10, entryCount, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, cdOffset, Endian.little);
  out.add(eocd.buffer.asUint8List());

  return out.toBytes();
}

/// Builds a spec-valid minimal PNG containing explicit IHDR pixel dimensions
/// and an IEND chunk so header+footer validators (`image_size_getter`) accept it.
Uint8List buildFakePngWithDimensions(int width, int height) {
  final ihdr = BytesBuilder()
    ..add(const [0x00, 0x00, 0x00, 0x0D])
    ..add(ascii.encode('IHDR'))
    ..add(u32be(width))
    ..add(u32be(height))
    ..add(const [8, 2, 0, 0, 0])
    ..add(const [0, 0, 0, 0]);
  return (BytesBuilder()
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(ihdr.toBytes())
        ..add(const [
          0x00,
          0x00,
          0x00,
          0x00,
          0x49,
          0x45,
          0x4E,
          0x44,
          0xAE,
          0x42,
          0x60,
          0x82,
        ]))
      .toBytes();
}

/// Minimal valid 1-page PDF 1.4 document strictly in memory for PDFium tests.
Uint8List buildMinimalValidPdfBytes() {
  const body =
      '%PDF-1.4\n'
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] >> endobj\n'
      'xref\n0 4\n'
      '0000000000 65535 f \n'
      '0000000009 00000 n \n'
      '0000000058 00000 n \n'
      '0000000115 00000 n \n'
      'trailer << /Size 4 /Root 1 0 R >>\n'
      'startxref\n187\n%%EOF\n';
  return Uint8List.fromList(utf8.encode(body));
}

Uint8List hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List u32be(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value, Endian.big);
  return out;
}

Uint8List u32le(int value) {
  final out = Uint8List(4);
  ByteData.sublistView(out).setUint32(0, value, Endian.little);
  return out;
}

Uint8List syncSafeBytes(int value) => Uint8List.fromList([
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
]);

Uint8List buildMp4Box(String type, Uint8List body) {
  final out = BytesBuilder()
    ..add(u32be(8 + body.length))
    ..add(latin1.encode(type))
    ..add(body);
  return out.toBytes();
}

Uint8List buildMp4TextAtom(String type, String value) {
  final text = utf8.encode(value);
  final dataBody = BytesBuilder()
    ..add(const [0, 0, 0, 1])
    ..add(const [0, 0, 0, 0])
    ..add(text);
  final dataBox = buildMp4Box('data', dataBody.toBytes());
  return (BytesBuilder()
        ..add(u32be(8 + dataBox.length))
        ..add(latin1.encode(type))
        ..add(dataBox))
      .toBytes();
}

Uint8List buildFlacWithVorbisComments(List<String> comments) {
  final payload = BytesBuilder();
  final vendor = utf8.encode('test');
  payload
    ..add(u32le(vendor.length))
    ..add(vendor)
    ..add(u32le(comments.length));
  for (final c in comments) {
    final bytes = utf8.encode(c);
    payload
      ..add(u32le(bytes.length))
      ..add(bytes);
  }
  final block = payload.toBytes();
  return (BytesBuilder()
        ..add(ascii.encode('fLaC'))
        ..add([
          0x84,
          (block.length >> 16) & 0xFF,
          (block.length >> 8) & 0xFF,
          block.length & 0xFF,
        ])
        ..add(block))
      .toBytes();
}

Uint8List buildM4aWithTags({
  required String title,
  required String artist,
  required String album,
}) {
  final ftyp = buildMp4Box(
    'ftyp',
    Uint8List.fromList(ascii.encode('M4A \x00\x00\x00\x00')),
  );
  final ilstBody = BytesBuilder()
    ..add(buildMp4TextAtom('\u00A9nam', title))
    ..add(buildMp4TextAtom('\u00A9ART', artist))
    ..add(buildMp4TextAtom('\u00A9alb', album));
  final ilst = buildMp4Box('ilst', ilstBody.toBytes());
  final metaBody = BytesBuilder()
    ..add(const [0, 0, 0, 0])
    ..add(ilst);
  final meta = buildMp4Box('meta', metaBody.toBytes());
  final udta = buildMp4Box('udta', meta);
  final moov = buildMp4Box('moov', udta);
  return (BytesBuilder()
        ..add(ftyp)
        ..add(moov))
      .toBytes();
}

Uint8List buildId3v24WithExtendedHeader({required String title}) {
  final extHeader = BytesBuilder()
    ..add(syncSafeBytes(10))
    ..add(const [1, 0, 0, 0, 0, 0]);
  final frameBody = BytesBuilder()
    ..addByte(3)
    ..add(utf8.encode(title));
  final frameBodyBytes = frameBody.toBytes();
  final frame = BytesBuilder()
    ..add(ascii.encode('TIT2'))
    ..add(syncSafeBytes(frameBodyBytes.length))
    ..add(const [0x00, 0x00])
    ..add(frameBodyBytes);
  final payload = BytesBuilder()
    ..add(extHeader.toBytes())
    ..add(frame.toBytes());
  final payloadBytes = payload.toBytes();
  return (BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..addByte(4)
        ..addByte(0)
        ..addByte(0x40)
        ..add(syncSafeBytes(payloadBytes.length))
        ..add(payloadBytes))
      .toBytes();
}

Uint8List buildOggPage({
  required int headerType,
  required int serial,
  required int pageSeq,
  required Uint8List body,
  required List<int> lacingTable,
  int granulePosition = 0,
}) {
  final granule = Uint8List(8);
  ByteData.sublistView(granule).setUint64(0, granulePosition, Endian.little);
  return (BytesBuilder()
        ..add(ascii.encode('OggS'))
        ..addByte(0)
        ..addByte(headerType)
        ..add(granule)
        ..add(u32le(serial))
        ..add(u32le(pageSeq))
        ..add(Uint8List(4))
        ..addByte(lacingTable.length)
        ..add(lacingTable)
        ..add(body))
      .toBytes();
}

Uint8List buildOggOpusWithComments(List<String> comments) {
  final opusHead =
      (BytesBuilder()
            ..add(ascii.encode('OpusHead'))
            ..addByte(1) // version
            ..addByte(2) // channels
            ..add(const [0x38, 0x01]) // pre-skip 312
            ..add(u32le(48000)) // input sample rate
            ..add(const [0, 0]) // output gain
            ..addByte(0)) // channel mapping family
          .toBytes();

  final packet = BytesBuilder()..add(ascii.encode('OpusTags'));
  final vendor = utf8.encode('test');
  packet
    ..add(u32le(vendor.length))
    ..add(vendor)
    ..add(u32le(comments.length));
  for (final c in comments) {
    final bytes = utf8.encode(c);
    packet
      ..add(u32le(bytes.length))
      ..add(bytes);
  }
  final body = packet.toBytes();
  final eosFrame = Uint8List.fromList(const [0xF8]);
  return (BytesBuilder()
        ..add(
          buildOggPage(
            headerType: 0x02,
            serial: 1,
            pageSeq: 0,
            body: opusHead,
            lacingTable: [opusHead.length],
          ),
        )
        ..add(
          buildOggPage(
            headerType: 0x00,
            serial: 1,
            pageSeq: 1,
            body: body,
            lacingTable: [body.length],
          ),
        )
        ..add(
          buildOggPage(
            headerType: 0x04,
            serial: 1,
            pageSeq: 2,
            body: eosFrame,
            lacingTable: [eosFrame.length],
            granulePosition: 960,
          ),
        ))
      .toBytes();
}

List<int> buildFlacPictureBlock(Uint8List imageBytes) {
  final mime = ascii.encode('image/png');
  return (BytesBuilder()
        ..add(u32be(3))
        ..add(u32be(mime.length))
        ..add(mime)
        ..add(u32be(0))
        ..add(u32be(1))
        ..add(u32be(1))
        ..add(u32be(24))
        ..add(u32be(0))
        ..add(u32be(imageBytes.length))
        ..add(imageBytes))
      .toBytes();
}

Uint8List buildTwoPageOggVorbisWithPicture({
  required String title,
  required Uint8List artworkBytes,
}) {
  final vorbisIdent =
      (BytesBuilder()
            ..add(const [0x01, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73])
            ..add(u32le(0)) // vorbis version
            ..addByte(2) // channels
            ..add(u32le(44100)) // sample rate
            ..add(u32le(0)) // bitrate max
            ..add(u32le(128000)) // bitrate nominal
            ..add(u32le(0)) // bitrate min
            ..addByte(0xB8) // blocksize
            ..addByte(0x01)) // framing
          .toBytes();

  final picBlock = Uint8List.fromList(buildFlacPictureBlock(artworkBytes));
  final picComment = ascii.encode(
    'METADATA_BLOCK_PICTURE=${base64Encode(picBlock)}',
  );
  final titleComment = utf8.encode('TITLE=$title');

  final packet =
      (BytesBuilder()
            ..add(const [0x03, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73])
            ..add(u32le(0))
            ..add(u32le(2))
            ..add(u32le(titleComment.length))
            ..add(titleComment)
            ..add(u32le(picComment.length))
            ..add(picComment))
          .toBytes();

  final page1Body = Uint8List.sublistView(packet, 0, 255);
  final page2Body = Uint8List.sublistView(packet, 255);
  final page2Lacing = <int>[];
  var remaining = page2Body.length;
  while (remaining >= 255) {
    page2Lacing.add(255);
    remaining -= 255;
  }
  page2Lacing.add(remaining);

  return (BytesBuilder()
        ..add(
          buildOggPage(
            headerType: 0x02,
            serial: 0x12345678,
            pageSeq: 0,
            body: vorbisIdent,
            lacingTable: [vorbisIdent.length],
          ),
        )
        ..add(
          buildOggPage(
            headerType: 0x00,
            serial: 0x12345678,
            pageSeq: 1,
            body: page1Body,
            lacingTable: const [255],
          ),
        )
        ..add(
          buildOggPage(
            headerType: 0x01,
            serial: 0x12345678,
            pageSeq: 2,
            body: page2Body,
            lacingTable: page2Lacing,
          ),
        )
        ..add(
          buildOggPage(
            headerType: 0x04,
            serial: 0x12345678,
            pageSeq: 3,
            body: Uint8List(0),
            lacingTable: const [0],
            granulePosition: 44100,
          ),
        ))
      .toBytes();
}

/// No-op [HttpOverrides] allowing loopback `HttpClient` tests to hit `127.0.0.1`
/// inside `flutter test`'s sandboxed HTTP override environment.
class RealLoopbackHttpOverrides extends HttpOverrides {}

/// Minimal in-memory [TamalockPlatformBridge] for real-store repository tests.
class InMemoryTestPlatformBridge extends TamalockPlatformBridge {
  InMemoryTestPlatformBridge(
    this.rootDir, {
    super.channel,
    this.deviceId = 'test-device-01',
    this.pickedBundlePath,
  });

  final Directory rootDir;
  final String deviceId;
  String? pickedBundlePath;

  @override
  Future<PlatformVaultEnvironment> getEnvironment() async {
    return PlatformVaultEnvironment(
      biometryKind: BiometryKind.none,
      isICloudAvailable: false,
      localBoxesDir: Directory('${rootDir.path}/local'),
      deviceId: deviceId,
    );
  }

  @override
  Future<String?> pickBundle() async => pickedBundlePath;

  @override
  Future<void> syncDomains(List<({String id, String name})> boxes) async {}

  @override
  Future<void> syncSessionUnlock({
    required String boxId,
    required String boxName,
    required Uint8List masterKeyBytes,
  }) async {}

  @override
  Future<void> syncSessionLock({
    required String boxId,
    required String boxName,
  }) async {}

  @override
  Future<void> syncSessionLockAll(
    List<({String id, String name})> boxes,
  ) async {}

  @override
  Future<Set<String>?> listUnlockedSessionBoxIds() async => const {};

  @override
  Future<void> updateNowPlaying({
    required String title,
    String? artist,
    required double durationSeconds,
    required double positionSeconds,
    required bool isPlaying,
    double playbackRate = 1.0,
    Uint8List? artworkBytes,
  }) async {}

  @override
  Future<void> clearNowPlaying() async {}
}

/// Creates a temp directory and a [TamalockBundleStore] configured with fast
/// [Argon2idParams.testing], registering automatic cleanup via [addTearDown].
Future<({Directory root, TamalockBundleStore store})> createFastTestStore({
  String prefix = 'tamalock_test_',
  String deviceId = 'test-device-01',
  bool withICloud = false,
  Directory? syncedRootDir,
}) async {
  final root = await Directory.systemTemp.createTemp(prefix);
  addTearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });
  final store = TamalockBundleStore(
    localRootDir: Directory('${root.path}/local'),
    iCloudRootDir: withICloud ? Directory('${root.path}/icloud') : null,
    syncedRootDir: syncedRootDir,
    deviceId: deviceId,
    defaultArgon2Params: Argon2idParams.testing,
  );
  return (root: root, store: store);
}

/// Creates a temp directory, [TamalockBundleStore], and initialized
/// [LocalVaultRepository] using [Argon2idParams.testing] with [addTearDown].
Future<
  ({
    Directory root,
    TamalockBundleStore store,
    LocalVaultRepository repo,
    InMemoryTestPlatformBridge bridge,
  })
>
createFastTestRepo({
  String prefix = 'tamalock_repo_',
  String deviceId = 'test-device-01',
  bool withICloud = false,
  Directory? syncedRootDir,
}) async {
  final ctx = await createFastTestStore(
    prefix: prefix,
    deviceId: deviceId,
    withICloud: withICloud,
    syncedRootDir: syncedRootDir,
  );
  final bridge = InMemoryTestPlatformBridge(ctx.root, deviceId: deviceId);
  final repo = LocalVaultRepository(
    platformBridge: bridge,
    storeOverride: ctx.store,
  );
  await repo.initialize();
  addTearDown(repo.dispose);
  return (root: ctx.root, store: ctx.store, repo: repo, bridge: bridge);
}
