const { app, BrowserWindow, ipcMain } = require('electron')
const path = require('node:path')
const store = require('./store.cjs')

const isDev = !app.isPackaged

function registerIpcHandlers() {
  ipcMain.handle('vault:getEntries', () => store.getEntries())
  ipcMain.handle('vault:addEntry', (_event, entry) => store.addEntry(entry))
  ipcMain.handle('vault:updateEntry', (_event, id, updates) => store.updateEntry(id, updates))
  ipcMain.handle('vault:deleteEntry', (_event, id) => store.deleteEntry(id))
  ipcMain.handle('vault:addCode', (_event, entryId, code) => store.addCode(entryId, code))
  ipcMain.handle('vault:setCodeUsed', (_event, entryId, codeId, used) =>
    store.setCodeUsed(entryId, codeId, used),
  )
  ipcMain.handle('vault:deleteCode', (_event, entryId, codeId) => store.deleteCode(entryId, codeId))
}

function createWindow() {
  const win = new BrowserWindow({
    width: 980,
    height: 640,
    minWidth: 360,
    minHeight: 360,
    titleBarStyle: 'hiddenInset',
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  })

  if (isDev) {
    win.loadURL('http://localhost:5173')
    win.webContents.openDevTools({ mode: 'detach' })
  } else {
    win.loadFile(path.join(__dirname, '..', 'dist', 'index.html'))
  }
}

app.whenReady().then(() => {
  registerIpcHandlers()
  createWindow()

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow()
  })
})

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit()
})
