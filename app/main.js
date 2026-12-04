// M2L Opti — application Windows (Electron) qui pilote le moteur PowerShell local.
// Reste en arrière-plan dans la zone de notification. made by vxng
const { app, BrowserWindow, Menu, Tray, shell, dialog, ipcMain, nativeImage, net: enet } = require('electron');
const { spawn, execFileSync, spawnSync } = require('child_process');
const path = require('path');
const fs = require('fs');
const net = require('net');
const http = require('http');
const crypto = require('crypto');

const ENGINE = app.isPackaged ? path.join(process.resourcesPath, 'engine') : path.join(__dirname, 'engine');
const DEMO = process.argv.includes('--demo');
const HIDDEN = process.argv.includes('--hidden');
const TASK = 'M2L Opti';
let server = null, win = null, tray = null, quitting = false, PORT = 0, TOKEN = '', ready = false;
let ramTimer = null, statsTimer = null, updTimer = null, drvTimer = null;
let UPD = {}; try { UPD = require('./update-config.json'); } catch { }

// Mode graphique sans échec : activé par --safe-gpu, ou tout seul après un plantage du moteur graphique
let SAFE_GPU = process.argv.includes('--safe-gpu');
try { SAFE_GPU = SAFE_GPU || !!JSON.parse(fs.readFileSync(path.join(app.getPath('userData'), 'app_settings.json'), 'utf8')).safeGpu; } catch { }
if (SAFE_GPU) { app.disableHardwareAcceleration(); app.commandLine.appendSwitch('in-process-gpu'); app.commandLine.appendSwitch('disable-gpu-compositing'); }

if (!app.requestSingleInstanceLock()) { app.quit(); }
app.on('second-instance', () => showWin());

/* ---------- réglages persistants ---------- */
const SETTINGS = () => path.join(app.getPath('userData'), 'app_settings.json');
function loadSettings() { try { return JSON.parse(fs.readFileSync(SETTINGS(), 'utf8')); } catch { return { autoRam: false, hintShown: false }; } }
let settings = { autoRam: false, hintShown: false, drvCheck: false, drvInstall: false, drvLast: 0 };
function saveSettings() { try { fs.mkdirSync(path.dirname(SETTINGS()), { recursive: true }); fs.writeFileSync(SETTINGS(), JSON.stringify(settings, null, 2)); } catch { } }

/* ---------- outils ---------- */
function isAdmin() { try { execFileSync('net', ['session'], { stdio: 'ignore', windowsHide: true }); return true; } catch { return false; } }
function freePort() {
  return new Promise((res, rej) => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); s.on('error', rej); });
}
function waitPort(port, ms) {
  const end = Date.now() + ms;
  return new Promise((res) => {
    const tryOnce = () => {
      const c = net.connect(port, '127.0.0.1');
      c.on('connect', () => { c.destroy(); res(true); });
      c.on('error', () => { c.destroy(); if (Date.now() > end || (server && server.exitCode !== null)) res(false); else setTimeout(tryOnce, 200); });
    };
    tryOnce();
  });
}
function call(method, p, body) {
  return new Promise((res, rej) => {
    const data = body ? JSON.stringify(body) : null;
    const r = http.request({ host: '127.0.0.1', port: PORT, path: p, method,
      headers: { 'X-Token': TOKEN, 'Content-Type': 'application/json', ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}) } }, rs => {
      let b = ''; rs.setEncoding('utf8'); rs.on('data', c => b += c);
      rs.on('end', () => { try { const j = JSON.parse(b); rs.statusCode >= 400 ? rej(new Error(j.error || rs.statusCode)) : res(j); } catch (e) { rej(e); } });
    });
    r.on('error', rej); r.setTimeout(120000, () => r.destroy(new Error('délai dépassé')));
    if (data) r.write(data); r.end();
  });
}
function stopServer() {
  if (server && server.exitCode === null) { try { execFileSync('taskkill', ['/pid', String(server.pid), '/t', '/f'], { stdio: 'ignore', windowsHide: true }); } catch { } }
  server = null;
}
function notify(title, body) { try { tray && tray.displayBalloon({ title, content: body, iconType: 'none', icon: nativeImage.createFromPath(path.join(__dirname, 'icon.png')) }); } catch { } }

/* ---------- lancement au démarrage de Windows (tâche planifiée, droits admin, sans UAC) ---------- */
function startupEnabled() { try { execFileSync('schtasks', ['/Query', '/TN', TASK], { stdio: 'ignore', windowsHide: true }); return true; } catch { return false; } }
function setStartup(on) {
  const ps = on
    ? `$a=New-ScheduledTaskAction -Execute $env:M2L_EXE -Argument '--hidden';` +
      `$t=New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\\$env:USERNAME"; $t.Delay='PT10S';` +
      `$p=New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\\$env:USERNAME" -LogonType Interactive -RunLevel Highest;` +
      `$s=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew;` +
      `Register-ScheduledTask -TaskName '${TASK}' -Action $a -Trigger $t -Principal $p -Settings $s -Force | Out-Null`
    : `Unregister-ScheduledTask -TaskName '${TASK}' -Confirm:$false`;
  const r = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps], { windowsHide: true, env: { ...process.env, M2L_EXE: process.execPath } });
  if (r.status !== 0) dialog.showErrorBox('M2L Opti', 'Impossible de modifier le lancement au démarrage de Windows.');
  buildTrayMenu();
}

/* ---------- nettoyage RAM automatique (toutes les 10 min si plus de 2 Go en cache) ---------- */
async function autoRamTick() {
  if (!ready || !settings.autoRam) return;
  try {
    const b = await call('GET', '/api/booster');
    if (b.standby != null && b.standby > 2048) {
      const r = await call('POST', '/api/booster', { action: 'purge' });
      if (r.ok) setTrayTip(`RAM en cache libérée (${Math.round(b.standby / 1024 * 10) / 10} Go)`);
    }
  } catch { }
}
function setAutoRam(on) {
  settings.autoRam = on; saveSettings();
  clearInterval(ramTimer); ramTimer = on ? setInterval(autoRamTick, 10 * 60 * 1000) : null;
  if (on) autoRamTick();
  buildTrayMenu();
}

/* ---------- pilotes automatiques (Windows Update, hors carte graphique) ---------- */
async function waitJob(id, maxMin = 45) {
  const end = Date.now() + maxMin * 60000;
  while (Date.now() < end) { await new Promise(r => setTimeout(r, 3000)); const s = await call('GET', '/api/job?id=' + id); if (!s.found) throw new Error('tâche perdue'); if (s.done) return s; }
  throw new Error('délai dépassé');
}
let drvRunning = false;
async function driverTick(force) {
  if (!ready || !settings.drvCheck || drvRunning) return;
  if (!force && Date.now() - (settings.drvLast || 0) < 20 * 3600 * 1000) return;
  drvRunning = true;
  try {
    const sj = await call('POST', '/api/drivers', { action: 'scan' }); await waitJob(sj.job);
    settings.drvLast = Date.now(); saveSettings();
    const d = await call('GET', '/api/drivers');
    const list = ((d.scan && d.scan.items) || []).filter(u => !/display/i.test(u.cls || ''));
    if (!list.length) return;
    if (settings.drvInstall) {
      setTrayTip(`Installation de ${list.length} pilote(s)…`);
      const ij = await call('POST', '/api/drivers', { action: 'install', ids: list.map(u => u.id) });
      const r = await waitJob(ij.job);
      const reboot = (r.tail || []).some(l => /REDÉMARRAGE/i.test(l));
      notify('M2L Opti — pilotes', `${list.length} pilote(s) mis à jour automatiquement.` + (reboot ? ' Redémarre le PC pour terminer.' : ''));
      setTrayTip(`Pilotes mis à jour (${list.length})`);
    } else {
      notify('M2L Opti — pilotes', `${list.length} mise(s) à jour de pilotes disponible(s). Ouvre M2L > onglet Pilotes.`);
    }
  } catch { /* nouvel essai au prochain passage */ } finally { drvRunning = false; }
}
function applyDriverSettings(p) {
  if (typeof p.drvCheck === 'boolean') settings.drvCheck = p.drvCheck;
  if (typeof p.drvInstall === 'boolean') settings.drvInstall = p.drvInstall;
  if (settings.drvInstall) settings.drvCheck = true;
  saveSettings(); buildTrayMenu();
  if (settings.drvCheck) setTimeout(() => driverTick(false), 5000);
}

/* ---------- mises à jour automatiques (GitHub Releases) ---------- */
let updating = false, lastFound = null;
function cmpVer(a, b) { const x = a.split('.').map(n => parseInt(n, 10) || 0), y = b.split('.').map(n => parseInt(n, 10) || 0); for (let i = 0; i < 3; i++) { if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0); } return 0; }
function getJson(url) {
  return new Promise((res, rej) => {
    const rq = enet.request({ url, redirect: 'follow' });
    rq.setHeader('User-Agent', 'M2L-Opti-Updater'); rq.setHeader('Accept', 'application/vnd.github+json');
    let b = '';
    rq.on('response', r => { r.on('data', c => b += c); r.on('end', () => { if (r.statusCode !== 200) return rej(new Error('HTTP ' + r.statusCode)); try { res(JSON.parse(b)); } catch (e) { rej(e); } }); r.on('error', rej); });
    rq.on('error', rej); rq.end();
  });
}
function download(url, dest, onProg) {
  return new Promise((res, rej) => {
    const rq = enet.request({ url, redirect: 'follow' });
    rq.setHeader('User-Agent', 'M2L-Opti-Updater');
    rq.on('response', r => {
      if (r.statusCode !== 200) return rej(new Error('HTTP ' + r.statusCode));
      const total = parseInt(r.headers['content-length'], 10) || 0; let got = 0;
      const f = fs.createWriteStream(dest);
      r.on('data', c => { got += c.length; f.write(c); onProg && onProg(got, total); });
      r.on('end', () => f.end(res)); r.on('error', rej);
    });
    rq.on('error', rej); rq.end();
  });
}
async function checkUpdates(manual) {
  if (!UPD.github) {
    if (manual) dialog.showMessageBox({ type: 'info', title: 'M2L Opti', message: 'Les mises à jour ne sont pas encore configurées.', detail: 'Renseigne le dépôt GitHub dans update-config.json.' });
    return;
  }
  if (updating) return;
  try {
    const rel = await getJson(`https://api.github.com/repos/${UPD.github}/releases/latest`);
    const ver = String(rel.tag_name || '').replace(/^v/i, '');
    const asset = (rel.assets || []).find(a => /setup.*\.exe$/i.test(a.name));
    if (!ver || !asset || cmpVer(ver, app.getVersion()) <= 0) {
      if (manual) dialog.showMessageBox({ type: 'info', title: 'M2L Opti', message: `Tu as la dernière version (${app.getVersion()}).` });
      return;
    }
    lastFound = { ver, asset }; buildTrayMenu();
    if (!manual && (!win || !win.isVisible())) { notify('Mise à jour disponible', `M2L Opti ${ver} est prête. Clic droit sur l'icône > Installer la mise à jour.`); return; }
    const r = await dialog.showMessageBox(win && win.isVisible() ? win : undefined, {
      type: 'info', title: 'M2L Opti', noLink: true, message: `M2L Opti ${ver} est disponible`,
      detail: `Tu as la version ${app.getVersion()}. La mise à jour retire automatiquement l'ancienne version et installe la nouvelle. Tes réglages sont conservés.` + (rel.body ? `\n\nNouveautés :\n${String(rel.body).slice(0, 600)}` : ''),
      buttons: ['Mettre à jour maintenant', 'Plus tard'], defaultId: 0, cancelId: 1 });
    if (r.response === 0) installUpdate();
  } catch (e) { if (manual) dialog.showErrorBox('M2L Opti', 'Impossible de vérifier les mises à jour : ' + e.message); }
}
async function installUpdate() {
  if (!lastFound || updating) return;
  updating = true; buildTrayMenu();
  const { ver, asset } = lastFound;
  const dest = path.join(app.getPath('temp'), `M2L-Opti-Setup-${ver}.exe`);
  try {
    await download(asset.browser_download_url, dest, (g, t) => {
      if (win && t) win.setProgressBar(g / t);
      if (tray) tray.setToolTip(`M2L Opti — téléchargement de la mise à jour ${t ? Math.round(g / t * 100) : 0} %`);
    });
    if (asset.size && fs.statSync(dest).size !== asset.size) throw new Error('fichier incomplet, réessaie');
    if (win) win.setProgressBar(-1);
    notify('M2L Opti', `Installation de la version ${ver}… M2L se relance tout seul.`);
    spawn(dest, ['/S', '/UPDATE'], { detached: true, stdio: 'ignore' }).unref();
    setTimeout(() => { quitting = true; app.quit(); }, 800);
  } catch (e) {
    updating = false; if (win) win.setProgressBar(-1); buildTrayMenu();
    dialog.showErrorBox('M2L Opti', 'Échec de la mise à jour : ' + e.message);
  }
}

/* ---------- fenêtre ---------- */
function showWin(cmd) {
  if (!win) return;
  if (win.isMinimized()) win.restore();
  if (!win.isVisible()) { win.show(); win.maximize(); }
  win.focus();
  if (cmd) win.webContents.send('m2l:cmd', cmd);
}

/* ---------- icône de la zone de notification ---------- */
let tipExtra = '';
function setTrayTip(extra) { tipExtra = extra || tipExtra; }
async function refreshTip() {
  if (!tray || !ready) return;
  try { const s = await call('GET', '/api/stats'); tray.setToolTip(`M2L Opti — CPU ${Math.round(s.cpu)} % · RAM ${Math.round(s.ram)} %${tipExtra ? '\n' + tipExtra : ''}`); } catch { }
}
function buildTrayMenu() {
  if (!tray) return;
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: `M2L Opti ${app.getVersion()}` + (DEMO ? ' (démo)' : ''), enabled: false },
    ...(lastFound ? [{ label: updating ? `Mise à jour ${lastFound.ver} en cours…` : `Installer la mise à jour ${lastFound.ver}`, enabled: !updating, click: installUpdate }] : []),
    { type: 'separator' },
    { label: 'Ouvrir M2L Opti', click: () => showWin() },
    { label: 'Opti auto', click: () => showWin('auto') },
    { label: 'Game Booster', click: () => showWin('view:boost') },
    { label: 'Libérer la RAM maintenant', click: async () => {
        try { const r = await call('POST', '/api/booster', { action: 'purge' }); notify('M2L Opti', (r.log || ['Mémoire libérée'])[0]); }
        catch (e) { notify('M2L Opti', 'Échec : ' + e.message); } } },
    { type: 'separator' },
    { label: 'Mettre à jour les pilotes automatiquement', type: 'checkbox', checked: !!(settings.drvCheck && settings.drvInstall), click: i => applyDriverSettings({ drvCheck: i.checked, drvInstall: i.checked }) },
    { label: 'Nettoyer la RAM automatiquement', type: 'checkbox', checked: !!settings.autoRam, click: i => setAutoRam(i.checked) },
    { label: 'Lancer au démarrage de Windows', type: 'checkbox', checked: startupEnabled(), click: i => setStartup(i.checked) },
    { label: 'Rechercher une mise à jour', click: () => checkUpdates(true) },
    { type: 'separator' },
    { label: 'Quitter M2L Opti', click: () => { quitting = true; app.quit(); } }
  ]));
}

async function start() {
  Menu.setApplicationMenu(null);
  settings = { ...settings, ...loadSettings() };

  if (!DEMO && !isAdmin()) {
    const r = await dialog.showMessageBox({
      type: 'warning', title: 'M2L Opti', noLink: true,
      message: 'M2L Opti a besoin des droits administrateur',
      detail: 'Les optimisations modifient des réglages système. Relance l\'application en administrateur pour qu\'elles fonctionnent.',
      buttons: ['Relancer en administrateur', 'Quitter'], defaultId: 0, cancelId: 1
    });
    if (r.response === 0) {
      const exe = process.execPath.replace(/'/g, "''");
      spawn('powershell.exe', ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', `Start-Process -FilePath '${exe}' -Verb RunAs`], { detached: true, windowsHide: true, stdio: 'ignore' }).unref();
    }
    app.quit(); return;
  }

  // Icône près de l'horloge
  tray = new Tray(nativeImage.createFromPath(path.join(__dirname, 'icon.ico')));
  tray.setToolTip('M2L Opti — démarrage…');
  tray.on('click', () => showWin());
  tray.on('double-click', () => showWin());
  buildTrayMenu();

  PORT = await freePort();
  TOKEN = crypto.randomBytes(20).toString('hex');
  const args = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', path.join(ENGINE, 'server.ps1'),
    '-NoBrowser', '-Port', String(PORT), '-Token', TOKEN, '-DataDir', app.getPath('userData')];
  if (DEMO) args.push('-Demo');
  server = spawn('powershell.exe', args, { windowsHide: true, stdio: 'ignore' });

  win = new BrowserWindow({
    width: 1440, height: 900, minWidth: 1000, minHeight: 680, show: false,
    title: 'M2L Opti', backgroundColor: '#03051a', icon: path.join(__dirname, 'icon.ico'),
    titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#03051a', symbolColor: '#ff9ec4', height: 56 },
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true, devTools: !app.isPackaged }
  });
  win.loadFile(path.join(__dirname, 'splash.html'));
  win.once('ready-to-show', () => { if (!HIDDEN) { win.maximize(); win.show(); } });

  // La croix cache la fenêtre : M2L reste en arrière-plan
  win.on('close', (e) => {
    if (quitting) return;
    e.preventDefault(); win.hide();
    if (!settings.hintShown) {
      notify('M2L Opti tourne en arrière-plan', 'Clique sur l\'icône près de l\'horloge pour rouvrir M2L, ou clic droit pour le menu.');
      settings.hintShown = true; saveSettings();
    }
  });

  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https?:\/\//.test(url)) shell.openExternal(url); return { action: 'deny' }; });
  win.webContents.on('will-navigate', (e, url) => { if (!url.startsWith(`http://127.0.0.1:${PORT}/`) && !url.startsWith('file:')) e.preventDefault(); });

  const ok = await waitPort(PORT, 20000);
  if (!ok) {
    await dialog.showMessageBox({ type: 'error', title: 'M2L Opti', message: 'Le moteur ne démarre pas.',
      detail: 'PowerShell n\'a pas pu lancer le moteur M2L. Vérifie que ton antivirus ne bloque pas M2L Opti, puis relance.' });
    quitting = true; app.quit(); return;
  }
  ready = true;
  win.loadURL(`http://127.0.0.1:${PORT}/?t=${TOKEN}`);
  refreshTip(); statsTimer = setInterval(refreshTip, 15000);
  if (settings.autoRam) setAutoRam(true);
  setTimeout(() => checkUpdates(false), 20000);
  setTimeout(() => driverTick(false), 3 * 60 * 1000);
  drvTimer = setInterval(() => driverTick(false), 60 * 60 * 1000);
  updTimer = setInterval(() => checkUpdates(false), 6 * 3600 * 1000);
}

// Si le moteur graphique plante (pilote cassé, PC sans carte graphique…), on passe en rendu logiciel au prochain lancement
let gpuCrashes = 0;
app.on('child-process-gone', (_e, d) => {
  if (d.type !== 'GPU' || d.reason === 'clean-exit' || SAFE_GPU) return;
  if (++gpuCrashes >= 2 && !settings.safeGpu) { settings.safeGpu = true; saveSettings(); }
});

ipcMain.on('m2l:quit', () => { quitting = true; app.quit(); });
ipcMain.on('m2l:settings:get', (e) => { e.returnValue = { drvCheck: !!settings.drvCheck, drvInstall: !!settings.drvInstall }; });
ipcMain.on('m2l:settings:set', (_e, p) => applyDriverSettings(p || {}));
ipcMain.on('m2l:version', (e) => { e.returnValue = app.getVersion(); });
ipcMain.on('m2l:update', () => checkUpdates(true));
ipcMain.on('m2l:hide', () => { if (win) win.hide(); });
app.whenReady().then(start);
app.on('window-all-closed', (e) => { /* reste actif dans la zone de notification */ });
app.on('before-quit', () => { quitting = true; clearInterval(ramTimer); clearInterval(statsTimer); clearInterval(updTimer); clearInterval(drvTimer); stopServer(); });
process.on('exit', stopServer);
