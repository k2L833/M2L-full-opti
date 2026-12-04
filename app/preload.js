// made by vxng
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('m2lApp', {
  isApp: true,
  version: ipcRenderer.sendSync('m2l:version'),
  checkUpdate: () => ipcRenderer.send('m2l:update'),
  getSettings: () => ipcRenderer.sendSync('m2l:settings:get'),
  setSettings: (p) => ipcRenderer.send('m2l:settings:set', p),
  quit: () => ipcRenderer.send('m2l:quit'),
  hide: () => ipcRenderer.send('m2l:hide'),
  onCommand: (cb) => ipcRenderer.on('m2l:cmd', (_e, c) => cb(String(c)))
});
