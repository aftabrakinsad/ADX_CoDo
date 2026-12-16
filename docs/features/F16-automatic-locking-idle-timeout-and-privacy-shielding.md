# F16: Automatic locking, idle timeout and privacy shielding

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Keeps secrets off screen when the user isn't actively using the vault.

## Behaviour and workflow

- Locks when the app is deactivated, hidden, minimised; on screen lock, display/system sleep and user switch; after idle timeout (default 60 s).
- Ignores deactivation caused by its own Touch ID prompt or Open/Save panel.
- When the user comes back to a locked vault, the biometric request starts by itself (F03).
- iPhone/iPad: locks when the app goes to the background and covers its content in the app switcher.
- Window excluded from screen capture.
- Lock clears revealed values, selection and our clipboard item.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Idle 15–900 s.

## Interfaces and trust boundary

`AppDelegate`, `AppModel.checkIdle`, `WindowHardening`.

## Security: threats and controls

T8, T11; AUTH-04. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testLockTriggers`
- Manual checks in the release checklist

## Accessibility and performance

—

## Known limitations

Residual risks 2, 5.

## Code

`SecretVaultApp.swift`, `AppModel.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-13 — iPhone/iPad locking and app-switcher cover; automatic prompt on return.
