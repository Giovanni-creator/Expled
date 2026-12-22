const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('expledAPI', {
  getSystemRoots: () => ipcRenderer.invoke('fs:getSystemRoots'),
  listDirectory: (payload) => ipcRenderer.invoke('fs:listDirectory', payload),
  listSubdirectories: (payload) => ipcRenderer.invoke('fs:listSubdirectories', payload),
  searchRecursively: (payload) => ipcRenderer.invoke('fs:searchRecursively', payload),
  createFolder: (payload) => ipcRenderer.invoke('fs:createFolder', payload),
  createFile: (payload) => ipcRenderer.invoke('fs:createFile', payload),
  rename: (payload) => ipcRenderer.invoke('fs:rename', payload),
  copy: (payload) => ipcRenderer.invoke('fs:copy', payload),
  move: (payload) => ipcRenderer.invoke('fs:move', payload),
  trash: (payload) => ipcRenderer.invoke('fs:trash', payload),
  openDefault: (payload) => ipcRenderer.invoke('fs:openDefault', payload),
  revealInExplorer: (payload) => ipcRenderer.invoke('fs:revealInExplorer', payload),
  readText: (payload) => ipcRenderer.invoke('fs:readText', payload),
  writeText: (payload) => ipcRenderer.invoke('fs:writeText', payload),
  readFileDataUrl: (payload) => ipcRenderer.invoke('fs:readFileDataUrl', payload),
  copyText: (payload) => ipcRenderer.invoke('fs:copyText', payload),
  discoverDirectoryTree: (payload) => ipcRenderer.invoke('fs:discoverDirectoryTree', payload),
  computeFolderMetrics: (payload) => ipcRenderer.invoke('fs:computeFolderMetrics', payload),
  computeFolderMetricsBatch: (payload) => ipcRenderer.invoke('fs:computeFolderMetricsBatch', payload),
  scanDuplicates: (payload) => ipcRenderer.invoke('fs:scanDuplicates', payload)
});
