import Foundation

/// Self-contained **FIPS 202 Keccak-f[1600]** sponge providing `SHA3-256`,
/// `SHA3-512`, `SHAKE128`, and `SHAKE256` for portable FIPS 203 ML-KEM-1024.
enum Keccak {
    static let rc: [UInt64] = [
        0x0000000000000001, 0x0000000000008082, 0x800000000000808A, 0x8000000080008000,
        0x000000000000808B, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
        0x000000000000008A, 0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
        0x000000008000808B, 0x800000000000008B, 0x8000000000008089, 0x8000000000008003,
        0x8000000000008002, 0x8000000000000080, 0x000000000000800A, 0x800000008000000A,
        0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
    ]

    static let rot: [UInt64] = [
        0, 1, 62, 28, 27,
        36, 44, 6, 55, 20,
        3, 10, 43, 25, 39,
        41, 45, 15, 21, 8,
        18, 2, 61, 56, 14
    ]

    @inline(__always)
    static func rotl64(_ x: UInt64, _ s: UInt64) -> UInt64 {
        s == 0 ? x : ((x << s) | (x >> (64 - s)))
    }

    static func permute(_ a: inout [UInt64]) {
        var c = [UInt64](repeating: 0, count: 5)
        var d = [UInt64](repeating: 0, count: 5)
        var b = [UInt64](repeating: 0, count: 25)

        for round in 0..<24 {
            for x in 0..<5 {
                c[x] = a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20]
            }
            for x in 0..<5 {
                d[x] = c[(x + 4) % 5] ^ rotl64(c[(x + 1) % 5], 1)
            }
            for i in 0..<25 {
                a[i] ^= d[i % 5]
            }
            for x in 0..<5 {
                for y in 0..<5 {
                    let idx = x + 5 * y
                    let nx = y
                    let ny = (2 * x + 3 * y) % 5
                    b[nx + 5 * ny] = rotl64(a[idx], rot[idx])
                }
            }
            for y in 0..<5 {
                let row = 5 * y
                for x in 0..<5 {
                    a[row + x] = b[row + x] ^ ((~b[row + ((x + 1) % 5)]) & b[row + ((x + 2) % 5)])
                }
            }
            a[0] ^= rc[round]
        }
    }

    static func sha3_256(_ input: [UInt8]) -> [UInt8] {
        var xof = KeccakXof(input: input, rate: 136, domainSep: 0x06)
        var out = [UInt8](repeating: 0, count: 32)
        xof.squeeze(into: &out)
        return out
    }

    static func sha3_512(_ input: [UInt8]) -> [UInt8] {
        var xof = KeccakXof(input: input, rate: 72, domainSep: 0x06)
        var out = [UInt8](repeating: 0, count: 64)
        xof.squeeze(into: &out)
        return out
    }

    static func shake256(_ input: [UInt8], outLen: Int) -> [UInt8] {
        var xof = KeccakXof(input: input, rate: 136, domainSep: 0x1F)
        var out = [UInt8](repeating: 0, count: outLen)
        xof.squeeze(into: &out)
        return out
    }
}

struct KeccakXof {
    let rate: Int
    var state = [UInt64](repeating: 0, count: 25)
    var blockBytes: [UInt8]
    var cursor = 0

    init(input: [UInt8], rate: Int, domainSep: UInt8) {
        self.rate = rate
        self.blockBytes = [UInt8](repeating: 0, count: rate)

        var pos = 0
        while pos + rate <= input.count {
            xorBlock(input, offset: pos)
            Keccak.permute(&state)
            pos += rate
        }
        let rem = input.count - pos
        var pad = [UInt8](repeating: 0, count: rate)
        if rem > 0 {
            for i in 0..<rem { pad[i] = input[pos + i] }
        }
        pad[rem] ^= domainSep
        pad[rate - 1] ^= 0x80
        xorBlock(pad, offset: 0)
        Keccak.permute(&state)
        extractBlock()
    }

    private mutating func xorBlock(_ src: [UInt8], offset: Int) {
        let words = rate >> 3
        for i in 0..<words {
            let base = offset + (i << 3)
            var lane: UInt64 = 0
            for b in 0..<8 {
                lane |= UInt64(src[base + b]) << UInt64(b * 8)
            }
            state[i] ^= lane
        }
    }

    private mutating func extractBlock() {
        let words = rate >> 3
        for i in 0..<words {
            let lane = state[i]
            let base = i << 3
            for b in 0..<8 {
                blockBytes[base + b] = UInt8((lane >> UInt64(b * 8)) & 0xFF)
            }
        }
        cursor = 0
    }

    mutating func squeeze(into out: inout [UInt8]) {
        var pos = 0
        while pos < out.count {
            if cursor == rate {
                Keccak.permute(&state)
                extractBlock()
            }
            let take = min(rate - cursor, out.count - pos)
            for i in 0..<take {
                out[pos + i] = blockBytes[cursor + i]
            }
            cursor += take
            pos += take
        }
    }
}
