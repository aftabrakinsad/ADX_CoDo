const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('vault', {
  getEntries: () => ipcRenderer.invoke('vault:getEntries'),
  addEntry: (entry) => ipcRenderer.invoke('vault:addEntry', entry),
  updateEntry: (id, updates) => ipcRenderer.invoke('vault:updateEntry', id, updates),
  deleteEntry: (id) => ipcRenderer.invoke('vault:deleteEntry', id),
  addCode: (entryId, code) => ipcRenderer.invoke('vault:addCode', entryId, code),
  setCodeUsed: (entryId, codeId, used) => ipcRenderer.invoke('vault:setCodeUsed', entryId, codeId, used),
  deleteCode: (entryId, codeId) => ipcRenderer.invoke('vault:deleteCode', entryId, codeId),
})
