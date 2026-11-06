import { useEffect, useMemo, useState } from 'react'
import { vault } from './vault'
import './App.css'

const THEME_KEY = 'backup-codes-vault:theme'
const CATEGORIES = ['Backup Codes', 'Passkeys', 'Security Keys', 'Recovery Codes', 'Other']
const MAX_SERVICE_LENGTH = 100
const MAX_ACCOUNT_LENGTH = 200
const MAX_NOTES_LENGTH = 1000
const MAX_CODE_LENGTH = 200

function SunIcon() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41" />
    </svg>
  )
}

function MoonIcon() {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor">
      <path d="M21 12.79A9 9 0 1 1 11.21 3a7 7 0 0 0 9.79 9.79z" />
    </svg>
  )
}

function ThemeToggle({ theme, onToggle }) {
  return (
    <button
      type="button"
      className="theme-toggle"
      onClick={onToggle}
      title={theme === 'dark' ? 'Switch to light mode' : 'Switch to dark mode'}
      aria-label={theme === 'dark' ? 'Switch to light mode' : 'Switch to dark mode'}
    >
      {theme === 'dark' ? <SunIcon /> : <MoonIcon />}
    </button>
  )
}

function AddEntryForm({ onCancel, onCreate, entries }) {
  const [service, setService] = useState('')
  const [account, setAccount] = useState('')
  const [category, setCategory] = useState(CATEGORIES[0])
  const [notes, setNotes] = useState('')
  const [codesText, setCodesText] = useState('')
  const [error, setError] = useState('')

  const handleSubmit = (event) => {
    event.preventDefault()

    const trimmedService = service.trim()
    const trimmedAccount = account.trim()
    const trimmedNotes = notes.trim()

    if (!trimmedService) {
      setError('Service name is required.')
      return
    }
    if (trimmedService.length > MAX_SERVICE_LENGTH) {
      setError(`Service name must be ${MAX_SERVICE_LENGTH} characters or fewer.`)
      return
    }
    if (trimmedAccount.length > MAX_ACCOUNT_LENGTH) {
      setError(`Account must be ${MAX_ACCOUNT_LENGTH} characters or fewer.`)
      return
    }
    if (trimmedNotes.length > MAX_NOTES_LENGTH) {
      setError(`Notes must be ${MAX_NOTES_LENGTH} characters or fewer.`)
      return
    }
    const isDuplicate = entries.some(
      (entry) =>
        entry.service.trim().toLowerCase() === trimmedService.toLowerCase() &&
        (entry.account || '').trim().toLowerCase() === trimmedAccount.toLowerCase(),
    )
    if (isDuplicate) {
      setError(
        trimmedAccount
          ? `You already have "${trimmedService}" saved for this account.`
          : `You already have "${trimmedService}" saved. Add an account name to tell them apart.`,
      )
      return
    }

    const lines = codesText
      .split('\n')
      .map((line) => line.trim())
      .filter(Boolean)
    const tooLongCode = lines.find((line) => line.length > MAX_CODE_LENGTH)
    if (tooLongCode) {
      setError(`Each code must be ${MAX_CODE_LENGTH} characters or fewer.`)
      return
    }
    const codes = [...new Set(lines)]

    setError('')
    onCreate({
      service: trimmedService,
      account: trimmedAccount,
      category,
      notes: trimmedNotes,
      codes,
    })
  }

  return (
    <form className="entry-form" onSubmit={handleSubmit}>
      <h2>Add service</h2>
      {error && <p className="form-error">{error}</p>}
      <label>
        Service name
        <input
          autoFocus
          value={service}
          onChange={(e) => {
            setService(e.target.value)
            setError('')
          }}
          placeholder="Discord, Uber, GitHub..."
          className={error && !service.trim() ? 'input-error' : ''}
        />
      </label>
      <label>
        Account (optional)
        <input
          value={account}
          onChange={(e) => setAccount(e.target.value)}
          placeholder="email or username"
        />
      </label>
      <label>
        Category
        <select value={category} onChange={(e) => setCategory(e.target.value)}>
          {CATEGORIES.map((option) => (
            <option key={option} value={option}>
              {option}
            </option>
          ))}
        </select>
      </label>
      <label>
        Backup codes (one per line)
        <textarea
          rows={6}
          value={codesText}
          onChange={(e) => setCodesText(e.target.value)}
          placeholder={'ABCD-1234\nEFGH-5678'}
        />
      </label>
      <label>
        Notes (optional)
        <textarea rows={2} value={notes} onChange={(e) => setNotes(e.target.value)} />
      </label>
      <div className="form-actions">
        <button type="button" className="btn-secondary" onClick={onCancel}>
          Cancel
        </button>
        <button type="submit" className="btn-primary">
          Save
        </button>
      </div>
    </form>
  )
}

function CodeRow({ code, onToggleUsed, onDelete }) {
  const [copied, setCopied] = useState(false)

  const handleCopy = async () => {
    await navigator.clipboard.writeText(code.code)
    setCopied(true)
    setTimeout(() => setCopied(false), 1200)
  }

  return (
    <li className={`code-row ${code.used ? 'used' : ''}`}>
      <input
        type="checkbox"
        checked={code.used}
        onChange={(e) => onToggleUsed(code.id, e.target.checked)}
        title="Mark as used"
      />
      <span className="code-value">{code.code}</span>
      <button className="btn-icon" onClick={handleCopy} title="Copy code">
        {copied ? 'Copied' : 'Copy'}
      </button>
      <button className="btn-icon btn-danger" onClick={() => onDelete(code.id)} title="Delete code">
        ✕
      </button>
    </li>
  )
}

function EntryDetail({ entry, onDeleteEntry, onAddCodes, onToggleCodeUsed, onDeleteCode }) {
  const [codesText, setCodesText] = useState('')
  const [error, setError] = useState('')

  const existingCodes = useMemo(() => new Set(entry.codes.map((c) => c.code)), [entry.codes])

  const { uniqueCodes, duplicateCount } = useMemo(() => {
    const seen = new Set()
    const unique = []
    let duplicates = 0
    for (const line of codesText.split('\n')) {
      const trimmed = line.trim()
      if (!trimmed) continue
      if (seen.has(trimmed) || existingCodes.has(trimmed)) {
        duplicates += 1
        continue
      }
      seen.add(trimmed)
      unique.push(trimmed)
    }
    return { uniqueCodes: unique, duplicateCount: duplicates }
  }, [codesText, existingCodes])

  const handleAddCodes = (event) => {
    event.preventDefault()
    if (uniqueCodes.length === 0) {
      setError(
        duplicateCount > 0
          ? 'Those codes are already saved for this service.'
          : 'Enter at least one code.',
      )
      return
    }
    const tooLongCode = uniqueCodes.find((code) => code.length > MAX_CODE_LENGTH)
    if (tooLongCode) {
      setError(`Each code must be ${MAX_CODE_LENGTH} characters or fewer.`)
      return
    }
    setError('')
    onAddCodes(entry.id, uniqueCodes)
    setCodesText('')
  }

  return (
    <div className="entry-detail">
      <div className="entry-detail-header">
        <div>
          <h2>{entry.service}</h2>
          <p className="muted">
            <span className="category-badge">{entry.category || 'Backup Codes'}</span>
            {entry.account && ` · ${entry.account}`}
          </p>
        </div>
        <button className="btn-secondary btn-danger" onClick={() => onDeleteEntry(entry.id)}>
          Delete service
        </button>
      </div>

      {entry.notes && <p className="entry-notes">{entry.notes}</p>}

      <ul className="code-list">
        {entry.codes.length === 0 && <li className="muted">No codes saved yet.</li>}
        {entry.codes.map((code) => (
          <CodeRow
            key={code.id}
            code={code}
            onToggleUsed={(codeId, used) => onToggleCodeUsed(entry.id, codeId, used)}
            onDelete={(codeId) => onDeleteCode(entry.id, codeId)}
          />
        ))}
      </ul>

      <form className="add-code-form" onSubmit={handleAddCodes}>
        <p className="add-code-label">Add codes (one per line, paste or type)</p>
        {error && <p className="form-error">{error}</p>}
        <textarea
          rows={4}
          value={codesText}
          onChange={(e) => {
            setCodesText(e.target.value)
            setError('')
          }}
          placeholder={'ABCD-1234\nEFGH-5678'}
        />
        <div className="add-code-footer">
          <span className="muted">
            {uniqueCodes.length === 0
              ? 'No codes entered yet'
              : `${uniqueCodes.length} code${uniqueCodes.length === 1 ? '' : 's'} entered`}
            {duplicateCount > 0 &&
              ` (${duplicateCount} duplicate${duplicateCount === 1 ? '' : 's'} skipped)`}
          </span>
          <button type="submit" className="btn-secondary" disabled={uniqueCodes.length === 0}>
            Add codes
          </button>
        </div>
      </form>
    </div>
  )
}

export default function App() {
  const [entries, setEntries] = useState([])
  const [selectedId, setSelectedId] = useState(null)
  const [search, setSearch] = useState('')
  const [categoryFilter, setCategoryFilter] = useState('All')
  const [isAdding, setIsAdding] = useState(false)
  const [loading, setLoading] = useState(true)
  const [theme, setTheme] = useState(
    () => document.documentElement.dataset.theme || 'light',
  )

  useEffect(() => {
    vault.getEntries().then((loaded) => {
      setEntries(loaded)
      setLoading(false)
    })
  }, [])

  const toggleTheme = () => {
    const next = theme === 'dark' ? 'light' : 'dark'
    document.documentElement.dataset.theme = next
    localStorage.setItem(THEME_KEY, next)
    setTheme(next)
  }

  const filteredEntries = useMemo(() => {
    const query = search.trim().toLowerCase()
    return entries
      .filter((entry) => categoryFilter === 'All' || (entry.category || 'Backup Codes') === categoryFilter)
      .filter(
        (entry) =>
          !query ||
          entry.service.toLowerCase().includes(query) ||
          entry.account.toLowerCase().includes(query),
      )
      .sort((a, b) => {
        const categoryCompare = (a.category || 'Backup Codes').localeCompare(b.category || 'Backup Codes')
        return categoryCompare !== 0 ? categoryCompare : a.service.localeCompare(b.service)
      })
  }, [entries, search, categoryFilter])

  const selectedEntry = entries.find((entry) => entry.id === selectedId) || null

  const refreshEntries = async () => {
    setEntries(await vault.getEntries())
  }

  const handleCreateEntry = async (data) => {
    const entry = await vault.addEntry(data)
    await refreshEntries()
    setSelectedId(entry.id)
    setIsAdding(false)
  }

  const handleDeleteEntry = async (id) => {
    if (!confirm('Delete this service and all its backup codes?')) return
    await vault.deleteEntry(id)
    if (selectedId === id) setSelectedId(null)
    await refreshEntries()
  }

  const handleAddCodes = async (entryId, codes) => {
    for (const code of codes) {
      await vault.addCode(entryId, code)
    }
    await refreshEntries()
  }

  const handleToggleCodeUsed = async (entryId, codeId, used) => {
    await vault.setCodeUsed(entryId, codeId, used)
    await refreshEntries()
  }

  const handleDeleteCode = async (entryId, codeId) => {
    await vault.deleteCode(entryId, codeId)
    await refreshEntries()
  }

  return (
    <div className="app">
      <aside className="sidebar">
        <div className="sidebar-header">
          <input
            className="search-input"
            placeholder="Search services..."
            value={search}
            onChange={(e) => setSearch(e.target.value)}
          />
          <button className="btn-primary" onClick={() => setIsAdding(true)}>
            +
          </button>
          <ThemeToggle theme={theme} onToggle={toggleTheme} />
        </div>
        <div className="sidebar-filter">
          <select
            className="category-select"
            value={categoryFilter}
            onChange={(e) => setCategoryFilter(e.target.value)}
            aria-label="Filter by category"
          >
            <option value="All">All categories</option>
            {CATEGORIES.map((option) => (
              <option key={option} value={option}>
                {option}
              </option>
            ))}
          </select>
        </div>
        <ul className="entry-list">
          {loading && <li className="muted">Loading...</li>}
          {!loading && filteredEntries.length === 0 && <li className="muted">No services yet.</li>}
          {filteredEntries.map((entry) => (
            <li
              key={entry.id}
              className={`entry-list-item ${entry.id === selectedId ? 'selected' : ''}`}
              onClick={() => {
                setSelectedId(entry.id)
                setIsAdding(false)
              }}
            >
              <span className="entry-name">{entry.service}</span>
              <span className="entry-meta">
                <span className="category-badge">{entry.category || 'Backup Codes'}</span>
                <span className="muted entry-count">{entry.codes.length} codes</span>
              </span>
            </li>
          ))}
        </ul>
      </aside>

      <main className="content">
        {isAdding && (
          <AddEntryForm
            onCancel={() => setIsAdding(false)}
            onCreate={handleCreateEntry}
            entries={entries}
          />
        )}
        {!isAdding && selectedEntry && (
          <EntryDetail
            entry={selectedEntry}
            onDeleteEntry={handleDeleteEntry}
            onAddCodes={handleAddCodes}
            onToggleCodeUsed={handleToggleCodeUsed}
            onDeleteCode={handleDeleteCode}
          />
        )}
        {!isAdding && !selectedEntry && (
          <div className="empty-state">
            <p>Select a service, or add a new one to store its backup codes.</p>
          </div>
        )}
      </main>
    </div>
  )
}
