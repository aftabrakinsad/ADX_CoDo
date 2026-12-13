# F16: Automatic locking, idle timeout and privacy shielding

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Keeps secrets off screen when the user isn't actively using the vault.

## Behaviour and workflow

- Locks when the app is deactivated, hidden, minimised; on screen lock, display/system sleep and user switch; after idle timeout (default 60 s).
- Ignores deactivation caused by its own Touch ID prompt or Open/Save panel.
- Window excluded from screen capture.
- Lock clears revealed values, selection and our clipboard item.

## Platforms

macOS.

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
