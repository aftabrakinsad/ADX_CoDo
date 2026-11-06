const fs = require('node:fs')
const path = require('node:path')
const crypto = require('node:crypto')
const { app } = require('electron')

const DATA_FILE = path.join(app.getPath('userData'), 'vault-data.json')

function readAll() {
  if (!fs.existsSync(DATA_FILE)) return []
  try {
    const raw = fs.readFileSync(DATA_FILE, 'utf-8')
    return JSON.parse(raw)
  } catch {
    return []
  }
}

function writeAll(entries) {
  fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true })
  fs.writeFileSync(DATA_FILE, JSON.stringify(entries, null, 2), 'utf-8')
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
