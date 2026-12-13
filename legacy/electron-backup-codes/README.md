# Backup Codes Vault (legacy prototype)

> **Superseded.** This Electron prototype predates the Secret Vault design and
> is kept for reference only. It stores codes **unencrypted**. The maintained
> app is the SwiftUI Secret Vault at the repository root. To move codes across,
> add them in Secret Vault, then delete this app's data file.
>
> December 2026 fix: saves are now atomic (temp file + rename), and an
> unreadable data file is preserved instead of being treated as empty and
> overwritten.

A simple desktop app (Electron + React) for storing 2FA/MFA backup codes for
services like Discord, Uber, GitHub, etc.

## What it does today

- Add a service with an optional account name and a list of backup codes.
- Copy a code to the clipboard, mark it used (strikethrough), or delete it.
- Add more codes to an existing service later — paste or type several at
  once (one per line), with a live count of how many you've entered.
- Search/filter services by name or account.
- Categorize each service (Backup Codes, Passkeys, Security Keys, Recovery
  Codes, Other) and filter the sidebar list by category via a dropdown.
  The list is also sorted by category, then by name.
- Light/dark mode, icon-only toggle in the sidebar header. Follows your OS
  preference by default, remembers your choice after that. The window also
  resizes down to a stacked, single-column layout on narrow widths.
- Data is stored as plain JSON on disk, at Electron's per-OS app data
  directory (on macOS: `~/Library/Application Support/Backup Codes Vault/vault-data.json`).

This is intentionally minimal. **The codes are stored unencrypted** — treat
this like a local notes file for now, not a hardened secrets manager.

## Project layout

- `electron/main.cjs` — creates the window, wires up IPC handlers.
- `electron/preload.cjs` — exposes a safe `window.vault` API to the renderer.
- `electron/store.cjs` — reads/writes `vault-data.json`. Swap this out later
  for encrypted storage without touching the UI.
- `src/vault.js` — adapter the React UI calls. Falls back to `localStorage`
  when running in a plain browser tab (no Electron), so `npm run dev` alone
  still works for UI iteration.
- `src/App.jsx` — the UI (sidebar list + detail/add panel).

## Running it

```bash
npm install
npm run electron:dev   # starts Vite + Electron together, with hot reload
```

`npm run dev` alone starts just the Vite dev server in a regular browser tab
(using the localStorage fallback) — handy for quick UI tweaks.

## Building a distributable

```bash
npm run dist
```

Uses `electron-builder` to produce a `.dmg`/`.zip` under `release/` for
macOS, or an `.AppImage` for Linux. Must be run on macOS to produce a signed
`.dmg`; an unsigned build will show a Gatekeeper warning on first launch.

## Ideas for later (not built yet)

- Master password + encrypting `vault-data.json` at rest (e.g. via
  `keytar`/OS keychain for the key).
- Edit an existing service's name/account/notes.
- Import/export (e.g. encrypted backup file, or plain JSON export).
- Custom/user-defined categories, recently-used codes.
- Auto-lock after inactivity.
- Menu bar / tray quick-access.
