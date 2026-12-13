import CryptoKit
import XCTest
@testable import SecretVaultCore

/// CRYPTO-01, CRYPTO-02, CRYPTO-03, CRYPTO-04
final class CryptoTests: XCTestCase {
    // CRYPTO-01: AES-256-GCM known answer (McGrew & Viega test case 16, as in NIST SP 800-38D).
    func testAESGCMKnownAnswer() throws {
        let key = SymmetricKey(data: Bytes.fromHex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308")!)
        let iv = Bytes.fromHex("cafebabefacedbaddecaf888")!
        let pt = Bytes.fromHex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39")!
        let aad = Bytes.fromHex("feedfacedeadbeeffeedfacedeadbeefabaddad2")!
        let sealed = try AEAD.seal(pt, key: key, aad: aad, nonce: iv)
        XCTAssertEqual(Bytes.hex(sealed.ciphertext), "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662")
        XCTAssertEqual(Bytes.hex(sealed.tag), "76fc6ece0f4e1768cddf8853bb2d551b")
        XCTAssertEqual(try AEAD.open(sealed, key: key, aad: aad), pt)

        // Cross-check against the value computed by Python `cryptography` in expected.json.
        let fixture = Fixture.expected["aesGcmTestCase16"] as! [String: String]
        XCTAssertEqual(Bytes.hex(sealed.tag), fixture["tagHex"])
    }

    // CRYPTO-02: HKDF-SHA-256, RFC 5869 test case 1.
    func testHKDFKnownAnswer() {
        let okm = KDF.hkdfSHA256(ikm: SymmetricKey(data: Data(repeating: 0x0b, count: 22)),
                                 salt: Data(0...12), info: Data(0xF0...0xF9), length: 42)
        XCTAssertEqual(Bytes.hex(okm.rawData()),
                       "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
    }

    // CRYPTO-02: Argon2id, RFC 9106 §5.3.
    func testArgon2idRFC9106Vector() throws {
        let out = try Argon2id.derive(
            password: Data(repeating: 1, count: 32), salt: Data(repeating: 2, count: 16),
            parameters: Argon2Parameters(memoryKiB: 32, iterations: 3, lanes: 4, outputLength: 32),
            secret: Data(repeating: 3, count: 8), associatedData: Data(repeating: 4, count: 12))
        XCTAssertEqual(Bytes.hex(out), "0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659")
    }

    // CRYPTO-02: the production profile (64 MiB / 3 / 4) against argon2-cffi.
    func testArgon2idProductionProfileMatchesReference() throws {
        let kat = Fixture.expected["argon2idProfile1"] as! [String: String]
        let out = try Argon2id.derive(password: Fixture.phrase.canonicalData, salt: Bytes.fromHex(kat["saltHex"]!)!,
                                      parameters: KDFProfile.standardV1.argon2)
        XCTAssertEqual(Bytes.hex(out), kat["outputHex"])
    }

    /// ADR-008 benchmark: prints the median time of the production profile (64 MiB, t=3, p=4).
    func testArgon2idProductionProfileBenchmark() throws {
        var times: [Double] = []
        for i in 0..<7 {
            let start = DispatchTime.now().uptimeNanoseconds
            _ = try Argon2id.derive(password: Data("benchmark phrase \(i)".utf8), salt: Data(repeating: UInt8(i), count: 16),
                                    parameters: KDFProfile.standardV1.argon2)
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        times.sort()
        print(String(format: "SV-BENCH argon2id-profile1 runs=7 min_ms=%.1f median_ms=%.1f max_ms=%.1f",
                     times.first!, times[3], times.last!))
        XCTAssertLessThan(times[3], 5_000, "restore would be unreasonably slow")
    }

    func testArgon2RejectsUnsafeParameters() {
        assertThrows(try Argon2id.derive(password: Data("x".utf8), salt: Data(count: 4),
                                         parameters: KDFProfile.standardV1.argon2))
    }

    // CRYPTO-03: a single-bit change anywhere is rejected.
    func testAEADRejectsEverySingleBitFlip() throws {
        let key = randomKey()
        let aad = Data("header".utf8)
        let sealed = try AEAD.seal(Data("synthetic secret".utf8), key: key, aad: aad)
        for (name, mutate) in [
            ("ciphertext", { (p: SealedParts, i: Int) -> SealedParts? in
                guard i < p.ciphertext.count * 8 else { return nil }
                var c = p.ciphertext; c[i / 8] ^= 1 << UInt8(i % 8)
                return SealedParts(nonce: p.nonce, ciphertext: c, tag: p.tag) }),
            ("tag", { p, i in
                guard i < 128 else { return nil }
                var t = p.tag; t[i / 8] ^= 1 << UInt8(i % 8)
                return SealedParts(nonce: p.nonce, ciphertext: p.ciphertext, tag: t) }),
            ("nonce", { p, i in
                guard i < 96 else { return nil }
                var n = p.nonce; n[i / 8] ^= 1 << UInt8(i % 8)
                return SealedParts(nonce: n, ciphertext: p.ciphertext, tag: p.tag) }),
        ] as [(String, (SealedParts, Int) -> SealedParts?)] {
            var i = 0
            while let bad = mutate(sealed, i) {
                assertThrows(try AEAD.open(bad, key: key, aad: aad), "\(name) bit \(i)") { $0 == .authenticationFailed }
                i += 1
            }
        }
        var badAAD = aad; badAAD[0] ^= 1
        assertThrows(try AEAD.open(sealed, key: key, aad: badAAD)) { $0 == .authenticationFailed }
        assertThrows(try AEAD.open(sealed, key: randomKey(), aad: aad)) { $0 == .authenticationFailed }
    }

    // CRYPTO-04: same plaintext twice → distinct nonces, both valid.
    func testFreshNoncePerEncryption() throws {
        let key = randomKey()
        var nonces = Set<Data>()
        for _ in 0..<1_000 {
            let s = try AEAD.seal(Data("same".utf8), key: key, aad: Data())
            XCTAssertTrue(nonces.insert(s.nonce).inserted)
            XCTAssertEqual(try AEAD.open(s, key: key, aad: Data()), Data("same".utf8))
        }
    }

    func testUniformSamplingStaysInRange() throws {
        var counts = [Int](repeating: 0, count: 6)
        for _ in 0..<6_000 { counts[Int(try SecureRandom.uniform(below: 6))] += 1 }
        XCTAssertTrue(counts.allSatisfy { $0 > 800 && $0 < 1_200 }, "\(counts)")
    }

    func testConstantTimeEqual() {
        XCTAssertTrue(Bytes.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        XCTAssertFalse(Bytes.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        XCTAssertFalse(Bytes.constantTimeEqual(Data([1, 2]), Data([1, 2, 3])))
    }
}

final class CBORTests: XCTestCase {
    func testRoundTripAndDeterminism() throws {
        let v: CBOR = .map(["zeta": .unsigned(1), "a": .array([.int(-500), .bytes(Data([0, 1])), .bool(true), .null]),
                            "mid": .text("h\u{e9}llo"), "big": .unsigned(UInt64.max), "neg": .int(Int64.min)])
        let a = CBOREncoder.encode(v)
        XCTAssertEqual(try CBORDecoder.decode(a), v)
        XCTAssertEqual(CBOREncoder.encode(try CBORDecoder.decode(a)), a)
        // Canonical key order: shorter encoded keys first, then bytewise.
        XCTAssertEqual(Array(a.prefix(3)), [0xA5, 0x61, 0x61])   // map(5), "a"
    }

    func testPreservesUnusualText() throws {
        for s in ["\u{FEFF}bom", "e\u{301}", "\u{e9}", "  pad  ", "tab\tnew\nline", "\u{0}nul", "🧪"] {
            let enc = CBOREncoder.encode(.text(s))
            guard case .text(let back) = try CBORDecoder.decode(enc) else { return XCTFail() }
            XCTAssertEqual(Data(back.utf8), Data(s.utf8), "bytes changed for \(s.debugDescription)")
        }
    }

    func testRejectsNonCanonicalAndUnsupportedEncodings() {
        let bad: [(String, [UInt8])] = [
            ("non-shortest int", [0x18, 0x05]),
            ("non-shortest 16-bit", [0x19, 0x00, 0x10]),
            ("indefinite array", [0x9F, 0x01, 0xFF]),
            ("indefinite text", [0x7F, 0x61, 0x61, 0xFF]),
            ("float", [0xF9, 0x3C, 0x00]),
            ("tag", [0xC1, 0x01]),
            ("undefined", [0xF7]),
            ("unsorted keys", [0xA2, 0x62, 0x62, 0x62, 0x01, 0x61, 0x61, 0x01]),
            ("duplicate keys", [0xA2, 0x61, 0x61, 0x01, 0x61, 0x61, 0x02]),
            ("non-text key", [0xA1, 0x01, 0x01]),
            ("invalid utf8", [0x62, 0xC3, 0x28]),
            ("overlong utf8", [0x62, 0xC0, 0xAF]),
            ("trailing byte", [0x01, 0x01]),
            ("truncated", [0x63, 0x61, 0x62]),
            ("huge length claim", [0x5B, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]),
            ("huge array claim", [0x9A, 0x7F, 0xFF, 0xFF, 0xFF]),
            ("empty", []),
        ]
        for (name, bytes) in bad {
            assertThrows(try CBORDecoder.decode(Data(bytes)), name)
        }
    }

    func testDepthLimit() {
        var bomb = [UInt8](repeating: 0x81, count: 100); bomb.append(0x00)
        assertThrows(try CBORDecoder.decode(Data(bomb))) {
            if case .resourceLimitExceeded = $0 { return true } else { return false }
        }
    }

    /// Mutation fuzzing: decoder must never crash, and anything it accepts must be canonical.
    func testMutationFuzzNeverCrashes() throws {
        let record = try makeRecord(.recoveryCodes, title: "Fuzz", vault: .random())
        let seed = RecordCodec.encodeBytes(record)
        var rng = SeededRNG(state: 0xC0FFEE)
        let iterations = Int(ProcessInfo.processInfo.environment["SV_CBOR_FUZZ_ITERATIONS"] ?? "") ?? 20_000
        var accepted = 0
        for _ in 0..<iterations {
            var m = seed
            for _ in 0..<Int.random(in: 1...4, using: &rng) {
                switch Int.random(in: 0..<3, using: &rng) {
                case 0: m[Int.random(in: 0..<m.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng)
                case 1: if m.count > 1 { m.remove(at: Int.random(in: 0..<m.count, using: &rng)) }
                default: m.insert(UInt8.random(in: 0...255, using: &rng), at: Int.random(in: 0...m.count, using: &rng))
                }
            }
            if let v = try? CBORDecoder.decode(m) {
                accepted += 1
                XCTAssertEqual(CBOREncoder.encode(v), m, "accepted a non-canonical encoding")
                _ = try? RecordCodec.decode(v)
            }
        }
        print("SV-FUZZ cbor iterations=\(iterations) acceptedAsCanonical=\(accepted)")
    }
}

/// RFC 6238 Appendix B.
final class TOTPTests: XCTestCase {
    let times: [Int64] = [59, 1_111_111_109, 1_111_111_111, 1_234_567_890, 2_000_000_000, 20_000_000_000]

    func testRFC6238Vectors() throws {
        let cases: [(TOTPAlgorithm, String, [String])] = [
            (.sha1, "12345678901234567890",
             ["94287082", "07081804", "14050471", "89005924", "69279037", "65353130"]),
            (.sha256, "12345678901234567890123456789012",
             ["46119246", "68084774", "67062674", "91819424", "90698825", "77737706"]),
            (.sha512, "1234567890123456789012345678901234567890123456789012345678901234",
             ["90693936", "25091201", "99943326", "93441116", "38618901", "47863826"]),
        ]
        for (alg, seed, expected) in cases {
            let p = TOTPParameters(secret: Data(seed.utf8), algorithm: alg, digits: 8, period: 30)
            XCTAssertEqual(try times.map { try TOTP.code(p, unixTime: $0) }, expected, alg.rawValue)
        }
    }

    func testPeriodBoundaryAndLeadingZeros() throws {
        let p = TOTPParameters(secret: Data("12345678901234567890".utf8), algorithm: .sha1, digits: 8)
        XCTAssertEqual(try TOTP.code(p, unixTime: 1_111_111_109), "07081804")   // leading zero kept
        XCTAssertNotEqual(try TOTP.code(p, unixTime: 59), try TOTP.code(p, unixTime: 60))
        XCTAssertEqual(try TOTP.code(p, unixTime: 30), try TOTP.code(p, unixTime: 59))
        XCTAssertEqual(TOTP.secondsRemaining(period: 30, unixTime: 59), 1)
        assertThrows(try TOTP.code(p, unixTime: -1))
    }

    func testRejectsBadParameters() {
        let s = Data(repeating: 1, count: 20)
        for p in [TOTPParameters(secret: s, digits: 5), TOTPParameters(secret: s, digits: 9),
                  TOTPParameters(secret: s, period: 0), TOTPParameters(secret: s, period: 1_000),
                  TOTPParameters(secret: Data(repeating: 1, count: 5))] {
            assertThrows(try p.validate())
        }
    }

    func testBase32() throws {
        XCTAssertEqual(try Base32.decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"), Data("12345678901234567890".utf8))
        XCTAssertEqual(try Base32.decode("gezd gnbv gy3t qojq gezd gnbv gy3t qojq"), Data("12345678901234567890".utf8))
        XCTAssertEqual(try Base32.decode("MZXW6==="), Data("foo".utf8))
        XCTAssertEqual(try Base32.decode("MZXW6"), Data("foo".utf8))
        XCTAssertEqual(Base32.encode(Data("foobar".utf8)), "MZXW6YTBOI")
        for bad in ["", "MZXW1", "MZ=XW6", "MZXW6=", "M", "MZXW7"] {
            assertThrows(try Base32.decode(bad), bad)
        }
    }

    func testOTPAuthURI() throws {
        let r = try TOTP.parseURI("otpauth://totp/Example:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example&digits=6&period=30&algorithm=SHA1")
        XCTAssertEqual(r.issuer, "Example")
        XCTAssertEqual(r.account, "alice@example.com")
        XCTAssertEqual(r.params.digits, 6)
        assertThrows(try TOTP.parseURI("otpauth://hotp/x?secret=JBSWY3DPEHPK3PXP"))
        assertThrows(try TOTP.parseURI("otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&secret=AAAA"))
        assertThrows(try TOTP.parseURI("otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&algorithm=MD5"))
    }
}
