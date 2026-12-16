const fs = require('node:fs')
const path = require('node:path')
const crypto = require('node:crypto')
const { app } = require('electron')

const DATA_FILE = path.join(app.getPath('userData'), 'vault-data.json')

// Reads the data file. A missing file means "no entries yet". A file that
// exists but cannot be parsed is NOT treated as empty: doing so used to let
// the next save overwrite (and erase) every stored code. Instead we keep a
// copy of the unreadable file and refuse to continue.
function readAll() {
  if (!fs.existsSync(DATA_FILE)) return []
  const raw = fs.readFileSync(DATA_FILE, 'utf-8')
  try {
    const parsed = JSON.parse(raw)
    if (!Array.isArray(parsed)) throw new Error('vault data is not an array')
    return parsed
  } catch (error) {
    const copy = `${DATA_FILE}.unreadable-${Date.now()}`
    fs.copyFileSync(DATA_FILE, copy)
    throw new Error(
      `Vault data file could not be read (${error.message}). ` +
        `Nothing was changed; a copy was saved to ${copy}.`,
    )
  }
}

// Writes atomically: the new content goes to a temporary file in the same
// directory, is flushed to disk, and then replaces the old file with a single
// rename. A crash mid-write leaves either the old file or the new one, never
// a half-written file.
function writeAll(entries) {
  fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true })
  const tmp = `${DATA_FILE}.tmp-${process.pid}`
  const fd = fs.openSync(tmp, 'w', 0o600)
  try {
    fs.writeFileSync(fd, JSON.stringify(entries, null, 2), 'utf-8')
    fs.fsyncSync(fd)
  } finally {
    fs.closeSync(fd)
  }
  fs.renameSync(tmp, DATA_FILE)
}

function getEntries() {
  return readAll()
}

function addEntry({ service, account, notes, codes, category }) {
  const entries = readAll()
  const now = new Date().toISOString()
  const entry = {
    id: crypto.randomUUID(),
    service,
    account: account || '',
    notes: notes || '',
    category: category || 'Backup Codes',
    codes: (codes || []).map((code) => ({ id: crypto.randomUUID(), code, used: false })),
    createdAt: now,
    updatedAt: now,
  }
  entries.push(entry)
  writeAll(entries)
  return entry
}

function updateEntry(id, updates) {
  const entries = readAll()
  const index = entries.findIndex((entry) => entry.id === id)
  if (index === -1) return null
  entries[index] = { ...entries[index], ...updates, updatedAt: new Date().toISOString() }
  writeAll(entries)
  return entries[index]
}

function deleteEntry(id) {
  const entries = readAll().filter((entry) => entry.id !== id)
  writeAll(entries)
  return true
}

function addCode(entryId, code) {
  const entries = readAll()
  const entry = entries.find((entry) => entry.id === entryId)
  if (!entry) return null
  entry.codes.push({ id: crypto.randomUUID(), code, used: false })
  entry.updatedAt = new Date().toISOString()
  writeAll(entries)
  return entry
}

function setCodeUsed(entryId, codeId, used) {
  const entries = readAll()
  const entry = entries.find((entry) => entry.id === entryId)
  if (!entry) return null
  const codeEntry = entry.codes.find((code) => code.id === codeId)
  if (!codeEntry) return null
  codeEntry.used = used
  entry.updatedAt = new Date().toISOString()
  writeAll(entries)
  return entry
}

function deleteCode(entryId, codeId) {
  const entries = readAll()
  const entry = entries.find((entry) => entry.id === entryId)
  if (!entry) return null
  entry.codes = entry.codes.filter((code) => code.id !== codeId)
  entry.updatedAt = new Date().toISOString()
  writeAll(entries)
  return entry
}

module.exports = {
  DATA_FILE,
  getEntries,
  addEntry,
  updateEntry,
  deleteEntry,
  addCode,
  setCodeUsed,
  deleteCode,
}
