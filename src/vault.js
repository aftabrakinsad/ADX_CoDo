// Adapter over the storage backend. In Electron, window.vault is exposed by
// electron/preload.cjs and persists to a JSON file on disk. When the app is
// opened in a plain browser tab (e.g. `npm run dev` without Electron), this
// falls back to localStorage so the UI can still be iterated on.

function createLocalStorageVault() {
  const KEY = 'backup-codes-vault:entries'

  const read = () => JSON.parse(localStorage.getItem(KEY) || '[]')
  const write = (entries) => localStorage.setItem(KEY, JSON.stringify(entries))

  return {
    async getEntries() {
      return read()
    },
    async addEntry({ service, account, notes, codes, category }) {
      const entries = read()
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
      write(entries)
      return entry
    },
    async updateEntry(id, updates) {
      const entries = read()
      const index = entries.findIndex((e) => e.id === id)
      if (index === -1) return null
      entries[index] = { ...entries[index], ...updates, updatedAt: new Date().toISOString() }
      write(entries)
      return entries[index]
    },
    async deleteEntry(id) {
      write(read().filter((e) => e.id !== id))
      return true
    },
    async addCode(entryId, code) {
      const entries = read()
      const entry = entries.find((e) => e.id === entryId)
      if (!entry) return null
      entry.codes.push({ id: crypto.randomUUID(), code, used: false })
      entry.updatedAt = new Date().toISOString()
      write(entries)
      return entry
    },
    async setCodeUsed(entryId, codeId, used) {
      const entries = read()
      const entry = entries.find((e) => e.id === entryId)
      if (!entry) return null
      const codeEntry = entry.codes.find((c) => c.id === codeId)
      if (!codeEntry) return null
      codeEntry.used = used
      entry.updatedAt = new Date().toISOString()
      write(entries)
      return entry
    },
    async deleteCode(entryId, codeId) {
      const entries = read()
      const entry = entries.find((e) => e.id === entryId)
      if (!entry) return null
      entry.codes = entry.codes.filter((c) => c.id !== codeId)
      entry.updatedAt = new Date().toISOString()
      write(entries)
      return entry
    },
  }
}

export const vault = window.vault ?? createLocalStorageVault()
