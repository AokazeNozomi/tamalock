import CryptoKit
import Foundation

/// Portable **NIST FIPS 203 ML-KEM-1024** implementation for iOS 17–25 /
/// macOS 14–25, with automatic dispatch to native Apple `CryptoKit.MLKEM1024`
/// on iOS 26+ / macOS 26+ when non-deterministic encapsulation/decapsulation is used.
public struct MLKEM1024KeyPair: Sendable {
    public let encapsulationKey: Data // 1568 bytes
    public var decapsulationKey: Data // 3168 bytes
    public var seed64: Data           // 64 bytes (d || z)
}

public struct MLKEM1024Encapsulation: Sendable {
    public let ciphertext: Data   // 1568 bytes
    public var sharedSecret: Data // 32 bytes
}

public enum MLKEM1024Portable {
    public static let n = 256
    public static let q = 3329
    public static let k = 4
    public static let du = 11
    public static let dv = 5
    public static let encapsulationKeyLength = 384 * k + 32 // 1568
    public static let decapsulationKeyLength = 768 * k + 96 // 3168
    public static let ciphertextLength = 32 * (du * k + dv) // 1568
    public static let sharedSecretLength = 32
    public static let seedLength = 64

    private static let zetas: [Int] = (0..<128).map { modPow(17, bitRev7($0), q) }
    private static let baseMulGammas: [Int] = (0..<128).map { modPow(17, 2 * bitRev7($0) + 1, q) }

    private static func bitRev7(_ x: Int) -> Int {
        var r = 0
        for i in 0..<7 {
            r = (r << 1) | ((x >> i) & 1)
        }
        return r
    }

    private static func modPow(_ base: Int, _ exp: Int, _ mod: Int) -> Int {
        var res = 1
        var b = base % mod
        var e = exp
        while e > 0 {
            if (e & 1) == 1 { res = (res * b) % mod }
            b = (b * b) % mod
            e >>= 1
        }
        return res
    }

    // Constant-time Barrett reduction modulo q = 3329 (zero division, zero branches).
    @inline(__always)
    private static func modQ(_ x: Int) -> Int {
        let t = (x &* 1_290_167) >> 32
        var r = x &- t &* q
        r &+= (r >> 63) & q
        r &-= q
        r &+= (r >> 63) & q
        r &-= q
        r &+= (r >> 63) & q
        return r
    }

    // Constant-time KyberSlash-resistant compression using exact 32-bit Barrett
    // multiplier (bit-exact for all 0 <= x < 3329 and d in {1, 5, 11}).
    @inline(__always)
    private static func compress(_ x: Int, _ d: Int) -> Int {
        let mask = (1 << d) - 1
        return ((((x << d) &+ 1664) &* 1_290_168) >> 32) & mask
    }

    @inline(__always)
    private static func decompress(_ y: Int, _ d: Int) -> Int {
        ((y * q) + (1 << (d - 1))) >> d
    }

    /// Generates an ML-KEM-1024 keypair deterministically from `seed64` (`d || z`).
    public static func generateKeyPair(seed64: Data? = nil) throws -> MLKEM1024KeyPair {
        let seed: Data
        if let provided = seed64 {
            guard provided.count == seedLength else {
                throw TamalockError.invalidArgument("ML-KEM-1024 seed must be 64 bytes.")
            }
            seed = provided
        } else {
            seed = try CryptoPrimitives.randomBytes(count: seedLength)
        }

        let d = [UInt8](seed.prefix(32))
        let z = [UInt8](seed.suffix(32))
        let (ekPke, dkPke) = kpkeKeyGen(d: d)
        let ekHash = Keccak.sha3_256(ekPke)

        var dk = [UInt8]()
        dk.reserveCapacity(decapsulationKeyLength)
        dk.append(contentsOf: dkPke)
        dk.append(contentsOf: ekPke)
        dk.append(contentsOf: ekHash)
        dk.append(contentsOf: z)

        return MLKEM1024KeyPair(
            encapsulationKey: Data(ekPke),
            decapsulationKey: Data(dk),
            seed64: seed
        )
    }

    /// Encapsulates under `encapsulationKey`. Uses native `CryptoKit.MLKEM1024`
    /// on iOS 26+ / macOS 26+ when `randomM32 == nil`.
    public static func encapsulate(
        encapsulationKey: Data,
        randomM32: Data? = nil,
        forcePortable: Bool = false
    ) throws -> MLKEM1024Encapsulation {
        if !forcePortable, randomM32 == nil {
            if #available(iOS 26.0, macOS 26.0, *) {
                let pub = try CryptoKit.MLKEM1024.PublicKey(rawRepresentation: encapsulationKey)
                let res = try pub.encapsulate()
                return MLKEM1024Encapsulation(
                    ciphertext: res.encapsulated,
                    sharedSecret: res.sharedSecret.withUnsafeBytes { Data($0) }
                )
            }
        }

        let ekBytes = [UInt8](encapsulationKey)
        try validateEncapsulationKey(ekBytes)
        var m: [UInt8]
        if let provided = randomM32 {
            guard provided.count == 32 else {
                throw TamalockError.invalidArgument("ML-KEM-1024 randomness m must be 32 bytes.")
            }
            m = [UInt8](provided)
        } else {
            m = [UInt8](try CryptoPrimitives.randomBytes(count: 32))
        }
        defer { CryptoPrimitives.secureZero(&m) }

        let ekHash = Keccak.sha3_256(ekBytes)
        var gIn = [UInt8]()
        gIn.reserveCapacity(64)
        gIn.append(contentsOf: m)
        gIn.append(contentsOf: ekHash)
        defer { CryptoPrimitives.secureZero(&gIn) }
        var gOut = Keccak.sha3_512(gIn)
        defer { CryptoPrimitives.secureZero(&gOut) }

        var ss = Array(gOut[0..<32])
        defer { CryptoPrimitives.secureZero(&ss) }
        var r = Array(gOut[32..<64])
        defer { CryptoPrimitives.secureZero(&r) }
        let ct = kpkeEncrypt(ekPke: ekBytes, m: m, r: r)
        return MLKEM1024Encapsulation(ciphertext: Data(ct), sharedSecret: Data(ss))
    }

    /// Decapsulates `ciphertext` using 64-byte seed (`d || z`). Uses native
    /// `CryptoKit.MLKEM1024` on iOS 26+ / macOS 26+ unless `forcePortable` is true.
    public static func decapsulate(
        seed64: Data,
        ciphertext: Data,
        forcePortable: Bool = false
    ) throws -> Data {
        if !forcePortable {
            if #available(iOS 26.0, macOS 26.0, *) {
                let priv = try CryptoKit.MLKEM1024.PrivateKey(
                    seedRepresentation: seed64,
                    publicKey: nil
                )
                let ss = try priv.decapsulate(ciphertext)
                return ss.withUnsafeBytes { Data($0) }
            }
        }
        let kp = try generateKeyPair(seed64: seed64)
        var dkData = kp.decapsulationKey
        defer { CryptoPrimitives.secureZero(&dkData) }
        return try decapsulate(decapsulationKey: dkData, ciphertext: ciphertext)
    }

    /// Portable FIPS 203 decapsulation with constant-time implicit rejection.
    public static func decapsulate(
        decapsulationKey: Data,
        ciphertext: Data
    ) throws -> Data {
        guard decapsulationKey.count == decapsulationKeyLength else {
            throw TamalockError.invalidArgument("Invalid ML-KEM-1024 decapsulation key size.")
        }
        guard ciphertext.count == ciphertextLength else {
            throw TamalockError.invalidArgument("Invalid ML-KEM-1024 ciphertext size.")
        }
        var dk = [UInt8](decapsulationKey)
        defer { CryptoPrimitives.secureZero(&dk) }
        let c = [UInt8](ciphertext)
        let dkPkeLen = 384 * k
        var dkPke = Array(dk[0..<dkPkeLen])
        defer { CryptoPrimitives.secureZero(&dkPke) }
        let ekPke = Array(dk[dkPkeLen..<(dkPkeLen + encapsulationKeyLength)])
        let h = Array(dk[(dkPkeLen + encapsulationKeyLength)..<(dkPkeLen + encapsulationKeyLength + 32)])
        var z = Array(dk[(dkPkeLen + encapsulationKeyLength + 32)..<decapsulationKeyLength])
        defer { CryptoPrimitives.secureZero(&z) }

        var mPrime = kpkeDecrypt(dkPke: dkPke, c: c)
        defer { CryptoPrimitives.secureZero(&mPrime) }
        var gIn = [UInt8]()
        gIn.reserveCapacity(64)
        gIn.append(contentsOf: mPrime)
        gIn.append(contentsOf: h)
        defer { CryptoPrimitives.secureZero(&gIn) }
        var gOut = Keccak.sha3_512(gIn)
        defer { CryptoPrimitives.secureZero(&gOut) }
        var kPrime = Array(gOut[0..<32])
        defer { CryptoPrimitives.secureZero(&kPrime) }
        var rPrime = Array(gOut[32..<64])
        defer { CryptoPrimitives.secureZero(&rPrime) }

        var jIn = [UInt8]()
        jIn.reserveCapacity(32 + c.count)
        jIn.append(contentsOf: z)
        jIn.append(contentsOf: c)
        defer { CryptoPrimitives.secureZero(&jIn) }
        var kBar = Keccak.shake256(jIn, outLen: 32)
        defer { CryptoPrimitives.secureZero(&kBar) }

        let cPrime = kpkeEncrypt(ekPke: ekPke, m: mPrime, r: rPrime)

        var diff: UInt8 = 0
        for i in 0..<c.count {
            diff |= c[i] ^ cPrime[i]
        }
        // Branchless mask: 0xFF when diff == 0 (valid), 0x00 when diff != 0 (implicit reject).
        let nonZero = UInt8(truncatingIfNeeded: (Int16(diff) &- 1) >> 8)
        let mask = nonZero

        var out = [UInt8](repeating: 0, count: 32)
        defer { CryptoPrimitives.secureZero(&out) }
        for i in 0..<32 {
            out[i] = (kPrime[i] & mask) | (kBar[i] & ~mask)
        }
        return Data(out)
    }

    private static func validateEncapsulationKey(_ ek: [UInt8]) throws {
        guard ek.count == encapsulationKeyLength else {
            throw TamalockError.invalidArgument("Invalid ML-KEM-1024 encapsulation key length.")
        }
        for i in 0..<k {
            let slice = Array(ek[(i * 384)..<((i + 1) * 384)])
            let reencoded = byteEncode(byteDecode(slice, d: 12), d: 12)
            if slice != reencoded {
                throw TamalockError.invalidArgument("Invalid ML-KEM-1024 encapsulation key encoding.")
            }
        }
    }

    // MARK: - K-PKE

    private static func kpkeKeyGen(d: [UInt8]) -> ([UInt8], [UInt8]) {
        var gIn = d
        gIn.append(UInt8(k))
        let gOut = Keccak.sha3_512(gIn)
        let rho = Array(gOut[0..<32])
        let sigma = Array(gOut[32..<64])

        var aHat = [[[Int]]](repeating: [[Int]](repeating: [], count: k), count: k)
        for i in 0..<k {
            for j in 0..<k {
                aHat[i][j] = sampleNtt(rho: rho, byte1: UInt8(j), byte2: UInt8(i))
            }
        }

        var nonce: UInt8 = 0
        var sHat = [[Int]]()
        var eHat = [[Int]]()
        for _ in 0..<k {
            sHat.append(ntt(samplePolyCbd2(prf(sigma, nonce: nonce, outLen: 128))))
            nonce &+= 1
        }
        for _ in 0..<k {
            eHat.append(ntt(samplePolyCbd2(prf(sigma, nonce: nonce, outLen: 128))))
            nonce &+= 1
        }

        var tHat = [[Int]]()
        for i in 0..<k {
            var acc = [Int](repeating: 0, count: n)
            for j in 0..<k {
                acc = polyAdd(acc, multiplyNtts(aHat[i][j], sHat[j]))
            }
            tHat.append(polyAdd(acc, eHat[i]))
        }

        var ekPke = [UInt8]()
        ekPke.reserveCapacity(encapsulationKeyLength)
        for i in 0..<k {
            ekPke.append(contentsOf: byteEncode(tHat[i], d: 12))
        }
        ekPke.append(contentsOf: rho)

        var dkPke = [UInt8]()
        dkPke.reserveCapacity(384 * k)
        for i in 0..<k {
            dkPke.append(contentsOf: byteEncode(sHat[i], d: 12))
        }
        return (ekPke, dkPke)
    }

    private static func kpkeEncrypt(ekPke: [UInt8], m: [UInt8], r: [UInt8]) -> [UInt8] {
        let tHat = (0..<k).map { i in
            byteDecode(Array(ekPke[(i * 384)..<((i + 1) * 384)]), d: 12)
        }
        let rho = Array(ekPke[(384 * k)..<(384 * k + 32)])

        var aHatT = [[[Int]]](repeating: [[Int]](repeating: [], count: k), count: k)
        for i in 0..<k {
            for j in 0..<k {
                aHatT[i][j] = sampleNtt(rho: rho, byte1: UInt8(i), byte2: UInt8(j))
            }
        }

        var nonce: UInt8 = 0
        var yHat = [[Int]]()
        var e1 = [[Int]]()
        for _ in 0..<k {
            yHat.append(ntt(samplePolyCbd2(prf(r, nonce: nonce, outLen: 128))))
            nonce &+= 1
        }
        for _ in 0..<k {
            e1.append(samplePolyCbd2(prf(r, nonce: nonce, outLen: 128)))
            nonce &+= 1
        }
        let e2 = samplePolyCbd2(prf(r, nonce: nonce, outLen: 128))

        var u = [[Int]]()
        for i in 0..<k {
            var acc = [Int](repeating: 0, count: n)
            for j in 0..<k {
                acc = polyAdd(acc, multiplyNtts(aHatT[i][j], yHat[j]))
            }
            u.append(polyAdd(invNtt(acc), e1[i]))
        }

        let mBits = byteDecode(m, d: 1)
        let mu = mBits.map { decompress($0, 1) }

        var vHat = [Int](repeating: 0, count: n)
        for i in 0..<k {
            vHat = polyAdd(vHat, multiplyNtts(tHat[i], yHat[i]))
        }
        let v = polyAdd(polyAdd(invNtt(vHat), e2), mu)

        var c = [UInt8]()
        c.reserveCapacity(ciphertextLength)
        for i in 0..<k {
            c.append(contentsOf: byteEncode(u[i].map { compress($0, du) }, d: du))
        }
        c.append(contentsOf: byteEncode(v.map { compress($0, dv) }, d: dv))
        return c
    }

    private static func kpkeDecrypt(dkPke: [UInt8], c: [UInt8]) -> [UInt8] {
        let uBytes = 32 * du
        let u = (0..<k).map { i in
            byteDecode(Array(c[(i * uBytes)..<((i + 1) * uBytes)]), d: du).map { decompress($0, du) }
        }
        let v = byteDecode(Array(c[(k * uBytes)..<ciphertextLength]), d: dv).map { decompress($0, dv) }
        let sHat = (0..<k).map { i in
            byteDecode(Array(dkPke[(i * 384)..<((i + 1) * 384)]), d: 12)
        }

        var sDotU = [Int](repeating: 0, count: n)
        for i in 0..<k {
            sDotU = polyAdd(sDotU, multiplyNtts(sHat[i], ntt(u[i])))
        }
        let w = polySub(v, invNtt(sDotU))
        return byteEncode(w.map { compress($0, 1) }, d: 1)
    }

    // MARK: - Polynomial & NTT Helpers

    private static func polyAdd(_ a: [Int], _ b: [Int]) -> [Int] {
        var out = [Int](repeating: 0, count: n)
        for i in 0..<n {
            var s = a[i] &+ b[i] &- q
            s &+= (s >> 63) & q
            out[i] = s
        }
        return out
    }

    private static func polySub(_ a: [Int], _ b: [Int]) -> [Int] {
        var out = [Int](repeating: 0, count: n)
        for i in 0..<n {
            var s = a[i] &- b[i]
            s &+= (s >> 63) & q
            out[i] = s
        }
        return out
    }

    private static func ntt(_ input: [Int]) -> [Int] {
        var f = input
        var i = 1
        var len = 128
        while len >= 2 {
            var start = 0
            while start < n {
                let zeta = zetas[i]
                i += 1
                for j in start..<(start + len) {
                    let t = modQ(zeta &* f[j + len])
                    f[j + len] = modQ(f[j] &- t)
                    f[j] = modQ(f[j] &+ t)
                }
                start += 2 * len
            }
            len >>= 1
        }
        return f
    }

    private static func invNtt(_ input: [Int]) -> [Int] {
        var f = input
        var i = 127
        var len = 2
        while len <= 128 {
            var start = 0
            while start < n {
                let zeta = zetas[i]
                i -= 1
                for j in start..<(start + len) {
                    let t = f[j]
                    f[j] = modQ(t + f[j + len])
                    f[j + len] = modQ(modQ(f[j + len] - t) * zeta)
                }
                start += 2 * len
            }
            len <<= 1
        }
        for j in 0..<n {
            f[j] = modQ(f[j] * 3303)
        }
        return f
    }

    private static func multiplyNtts(_ f: [Int], _ g: [Int]) -> [Int] {
        var h = [Int](repeating: 0, count: n)
        for i in 0..<128 {
            let a0 = f[2 * i]
            let a1 = f[2 * i + 1]
            let b0 = g[2 * i]
            let b1 = g[2 * i + 1]
            let gamma = baseMulGammas[i]
            h[2 * i] = modQ(a0 * b0 + modQ(a1 * b1) * gamma)
            h[2 * i + 1] = modQ(a0 * b1 + a1 * b0)
        }
        return h
    }

    private static func prf(_ seed: [UInt8], nonce: UInt8, outLen: Int) -> [UInt8] {
        var input = seed
        input.append(nonce)
        return Keccak.shake256(input, outLen: outLen)
    }

    private static func sampleNtt(rho: [UInt8], byte1: UInt8, byte2: UInt8) -> [Int] {
        var seed = rho
        seed.append(byte1)
        seed.append(byte2)
        var xof = KeccakXof(input: seed, rate: 168, domainSep: 0x1F)
        var aHat = [Int](repeating: 0, count: n)
        var j = 0
        var block = [UInt8](repeating: 0, count: 3)
        while j < n {
            xof.squeeze(into: &block)
            let d1 = Int(block[0]) | ((Int(block[1]) & 0x0F) << 8)
            let d2 = (Int(block[1]) >> 4) | (Int(block[2]) << 4)
            if d1 < q {
                aHat[j] = d1
                j += 1
            }
            if d2 < q && j < n {
                aHat[j] = d2
                j += 1
            }
        }
        return aHat
    }

    private static func samplePolyCbd2(_ bytes: [UInt8]) -> [Int] {
        var f = [Int](repeating: 0, count: n)
        for i in 0..<n {
            let bitOffset = 4 * i
            let byteIdx = bitOffset >> 3
            let shift = bitOffset & 7
            let nibble = Int((bytes[byteIdx] >> shift) & 0x0F)
            let x = (nibble & 1) + ((nibble >> 1) & 1)
            let y = ((nibble >> 2) & 1) + ((nibble >> 3) & 1)
            f[i] = modQ(x - y)
        }
        return f
    }

    private static func byteEncode(_ coeffs: [Int], d: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32 * d)
        var bitPos = 0
        for i in 0..<n {
            var a = coeffs[i]
            for _ in 0..<d {
                out[bitPos >> 3] |= UInt8((a & 1) << (bitPos & 7))
                a >>= 1
                bitPos += 1
            }
        }
        return out
    }

    private static func byteDecode(_ bytes: [UInt8], d: Int) -> [Int] {
        var out = [Int](repeating: 0, count: n)
        let mask = (1 << d) - 1
        var bitPos = 0
        for i in 0..<n {
            var v = 0
            for j in 0..<d {
                let bit = Int((bytes[bitPos >> 3] >> (bitPos & 7)) & 1)
                v |= bit << j
                bitPos += 1
            }
            out[i] = (d == 12) ? modQ(v) : (v & mask)
        }
        return out
    }
}

