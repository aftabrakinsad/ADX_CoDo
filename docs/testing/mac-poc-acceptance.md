# Touch ID / Keychain acceptance (MAC-P01…MAC-P12)

Target: MacBook Air 13-inch M4 (2025), macOS Golden Gate 27.2, team-signed build.
Run in the app: **Settings ▸ Developer tools…** (asks for Touch ID every time). Press **Start over**,
then run the tests in order. The harness uses its own Keychain service
(`com.rakinsadaftab.secretvault.poc`) and a synthetic random key; it never reads or writes the vault
key. Results are written to `poc-evidence.json` in the vault folder and to the unified log
(`com.rakinsadaftab.secretvault`, category `auth`, lines starting `poc:`).

Latest results: [2026-12-15-v0.3.4](evidence/2026-12-15-v0.3.4/README.md).

| Test | Steps | Pass condition |
|---|---|---|
| MAC-P01 Preflight | Run preflight | Touch ID available, app team-signed, Data Protection Keychain write succeeds |
| MAC-P02 Create | Create test key | Created once; second create returns `errSecDuplicateItem`; nothing overwritten |
| MAC-P03 Authorised read | Read with Touch ID, touch the sensor | Returned bytes match the created key's fingerprint |
| MAC-P04 Cancel | Read, press **Cancel** | `errSecUserCanceled`; no bytes |
| MAC-P05 Failure | Read, use a non-enrolled finger until Touch ID gives up | Denied; no bytes |
| MAC-P06 Password fallback | Press **Show prompt**, look for a password option; if there is one, try it; tick only what happened | The Mac password never releases the key |
| MAC-P07 Enrollment change | **Destructive — see below.** Export a verified backup, add or remove a fingerprint in System Settings, then "check now" | Item inaccessible. On macOS 27.2.1 this is reported as `LAError -1` during the check rather than `errSecItemNotFound`. **Passed 2026-12-15 with the app's re-link flow**, see `evidence/2026-12-15-fingerprint-change/` |
| MAC-P08 No reuse | Read twice in a row | Both reads prompt |
| MAC-P09 Restart/logout | Restart or log out, reopen, read | Still prompts; key intact |
| MAC-P10 Policy | Inspect | `accessible = aku` (WhenUnlockedThisDeviceOnly), not synchronizable, access control present, visible only via the Data Protection Keychain |
| MAC-P11 Signing | Record identity | Team ID present. Manual: a build signed by another team cannot read the item |
| MAC-P12 Cleanup | Delete PoC items | Only PoC items removed; vault key presence unchanged |

**MAC-P07 precaution.** Changing Touch ID enrollment also invalidates biometry-bound Keychain items
of *other* apps and this vault's own key. Do it only after exporting and verifying a backup (recovery
drill). Since ADR-021 the vault itself is re-linked with the recovery phrase afterwards, without a
restore. The harness requires an explicit consent toggle, and reports *not run* if Touch ID hasn't
changed since the test key was made.

Any authentication bypass, unapproved fallback, key migration or plaintext leak is a blocking failure.
An API returning success is not enough: the pass condition must be observed.
