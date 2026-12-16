# F11: Offline TOTP generation

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Generates 2FA codes from stored seeds without any network access.

## Behaviour and workflow

- Enter a Base32 setup key or paste an otpauth://totp link.
- SHA-1/256/512, 6–8 digits, 10–300 s period.
- Live code with countdown after Touch ID; editor previews the current code.
- Setup key itself is a separate concealed field.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Base32 strict (case-insensitive, spaces/hyphens allowed, canonical padding); secret 10–256 bytes.

## Interfaces and trust boundary

`TOTP`, `Base32`, `TOTPParameters`.

## Security: threats and controls

T8; residual risk 9 (password and seed together). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Invalid secret/parameters → inline error; clock before 1970 rejected.

## Acceptance tests

- `TOTPTests.testRFC6238Vectors` (18 vectors)
- `testPeriodBoundaryAndLeadingZeros`
- `testBase32`
- `testOTPAuthURI`
- fixture TOTP seed → RFC vector

## Accessibility and performance

Code text 30 pt monospaced; countdown also as text.

## Known limitations

Depends on the Mac clock. No HOTP.

## Code

`TOTP/TOTP.swift`, `MainViews.swift` (`TOTPView`)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
