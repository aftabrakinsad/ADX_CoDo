# F20: Authenticated import and transactional merge

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Merges a backup into an existing vault without surprises.

## Behaviour and workflow

- Preview: new, identical, conflicts (with hints), and items only on this Mac (kept).
- Every conflict needs a choice: keep this Mac's, use the backup's, or keep both ('(imported)' copy).
- One atomic save, then re-open from disk to verify; audit event recorded.

## Platforms

macOS.

## Data and validation

Full backup validation (SV-BACKUP-1 §5).

## Interfaces and trust boundary

`ImportPlanner`, `VaultEngine.planImport/applyImport`.

## Security: threats and controls

T4; SEC-08, SEC-09. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Undecided conflicts block import.

## Acceptance tests

- `ImportPlannerTests`
- `testImportMergeIsAtomicAndVerified`
- `testUnicodeNormalisationDifferenceIsAConflictNotIdentical`

## Accessibility and performance

'Decide all' menu for many conflicts.

## Known limitations

Deletions in the backup aren't propagated as deletions; trashed-state differences are shown as conflicts.

## Code

`Import/ImportPlanner.swift`, `BackupSheets.swift` (`ImportSheet`)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
