@ffi.DefaultAsset('package:tamalock_native_ffi/src/argon2id_bindings.dart')
library;

import 'dart:ffi' as ffi;

/// Native RFC 9106 Argon2id (v0x13) raw key derivation symbol compiled by
/// `hook/build.dart` for iOS, macOS, Android, Windows, and Linux.
@ffi.Native<
  ffi.Int32 Function(
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
  )
>(symbol: 'tamalock_argon2id_hash_raw', isLeaf: true)
external int tamalockArgon2idHashRaw(
  int tCost,
  int mCost,
  int parallelism,
  ffi.Pointer<ffi.Uint8> pwd,
  int pwdLen,
  ffi.Pointer<ffi.Uint8> salt,
  int saltLen,
  ffi.Pointer<ffi.Uint8> hash,
  int hashLen,
);
