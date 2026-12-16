// swift-tools-version:5.10
//
// Secret Vault — Swift package containing the security core.
//
// Targets
//   CArgon2            Vendored Argon2 reference implementation (CC0 / Apache-2.0),
//                      tag 20190702, commit 62358ba2123abd17fccf2a108a301d4b52c01a7c.
//   SecretVaultCore    Platform-independent vault logic: cryptography, formats,
//                      storage, backup/restore, import/merge, TOTP, search, policy.
//   SecretVaultApple   Apple-only integrations: biometric Keychain key store,
//                      clipboard, file protection, proof-of-concept diagnostics.
//
// The SwiftUI macOS app lives in App/ and links these libraries via App/project.yml.

import PackageDescription

let package = Package(
    name: "SecretVault",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "SecretVaultCore", targets: ["SecretVaultCore"]),
        .library(name: "SecretVaultApple", targets: ["SecretVaultApple"]),
    ],
    targets: [
        .target(
            name: "CArgon2",
            path: "Sources/CArgon2",
            exclude: ["LICENSE"],
            sources: [
                "argon2.c", "core.c", "encoding.c", "ref.c", "thread.c",
                "blake2/blake2b.c",
            ],
            publicHeadersPath: "include",
            cSettings: [
                // Single-threaded fill. Lanes (parallelism parameter) are still 4,
                // so outputs are identical to a multi-threaded computation.
                .define("ARGON2_NO_THREADS"),
                // Argon2 at 64 MiB is far too slow unoptimised; keep it fast in Debug too.
                .unsafeFlags(["-O2"]),
            ]
        ),
        .target(
            name: "SecretVaultCore",
            dependencies: ["CArgon2"],
            path: "Sources/SecretVaultCore"
        ),
        .target(
            name: "SecretVaultApple",
            dependencies: ["SecretVaultCore"],
            path: "Sources/SecretVaultApple"
        ),
        .testTarget(
            name: "SecretVaultCoreTests",
            dependencies: ["SecretVaultCore"],
            path: "Tests/SecretVaultCoreTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "SecretVaultAppleTests",
            dependencies: ["SecretVaultApple", "SecretVaultCore"],
            path: "Tests/SecretVaultAppleTests"
        ),
    ]
)
