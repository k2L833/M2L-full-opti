/* M2L Opti — onglets Booster, Nettoyage, Applis, Matériel (made by vxng) */
{
const M = window.M2L, api = M.api, log = M.log, ask = M.ask;
const $ = id => document.getElementById(id);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const h = (tag, a = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(a)) {
    if (k === 'class') e.className = v;
    else if (k === 'text') e.textContent = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (v === true) e.setAttribute(k, '');
    else if (v !== false && v != null) e.setAttribute(k, v);
  }
  kids.flat(Infinity).forEach(c => { if (c != null && c !== false) e.append(c.nodeType ? c : document.createTextNode(String(c))); });
  return e;
};
const fmtMB = mb => mb == null ? '–' : mb >= 1024 ? (mb / 1024).toFixed(1).replace('.', ',') + ' Go' : Math.round(mb) + ' Mo';
const ld = (k, d) => { try { const v = localStorage.getItem(k); return v ? JSON.parse(v) : d } catch (e) { return d } };
const sv = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)) } catch (e) { } };
const put = (v, ...kids) => v.replaceChildren(...kids.flat(Infinity).filter(k => k != null && k !== false));
const loading = t => h('div', { class: 'loading', text: t });
const sw = (checked, onchange, label) => h('label', { class: 'sw', title: label },
  h('input', { type: 'checkbox', checked: !!checked, 'aria-label': label, onchange }), h('i'));

/* Tâche longue : lance, suit la sortie dans la console, attend la fin */
async function runJob(start, label) {
  if (M.isBusy()) { log('INFO', 'Une action est déjà en cours, patiente.', 'out'); return null; }
  M.setBusy(true);
  const line = log('TÂCHE', label + '…', 'busy');
  let res = null, last = '';
  try {
    const { job } = await start();
    for (;;) {
      await sleep(1500);
      const s = await api('/api/job?id=' + encodeURIComponent(job));
      if (!s.found) throw new Error('tâche perdue');
      const t = (s.tail || []).slice(-1)[0] || '';
      if (t && t !== last) { line.querySelector('.m').textContent = `${label} — ${t}`; last = t; }
      if (s.done) { res = s; break; }
    }
    (res.tail || []).slice(-6).forEach(l => log('SORTIE', l, 'out'));
    line.className = 'ln ' + (res.ok ? 'ok' : 'err'); line.querySelector('.pb i').style.width = '100%';
    log(res.ok ? 'OK' : 'FIN', `${label} : terminé en ${res.secs} s${res.ok ? '' : ' (code ' + res.exit + ')'}`, res.ok ? 'ok' : 'err');
  } catch (e) { line.className = 'ln err'; log('ERREUR', `${label} : ${e.message}`, 'err'); }
  M.setBusy(false);
  return res;
}
/* Action courte avec retour de lignes */
async function quick(label, fn) {
  if (M.isBusy()) { log('INFO', 'Une action est déjà en cours, patiente.', 'out'); return null; }
  M.setBusy(true);
  const line = log('ACTION', label + '…', 'busy');
  let r = null;
  try {
    r = await fn();
    (r.log || []).forEach(l => log('SORTIE', l, 'out'));
    line.className = 'ln ok'; line.querySelector('.pb i').style.width = '100%';
  } catch (e) { line.className = 'ln err'; log('ERREUR', `${label} : ${e.message}`, 'err'); }
  M.setBusy(false);
  return r;
}

/* =====================================================================
   GAME BOOSTER
   ===================================================================== */
const B = { data: null, sel: ld('m2l.boost', null) };
async function loadBoost() {
  const v = $('v-boost');
  if (!B.data) v.replaceChildren(loading('Analyse des programmes en cours…'));
  try { B.data = await api('/api/booster'); } catch (e) { v.replaceChildren(loading('Erreur : ' + e.message)); return; }
  if (!B.sel) B.sel = {
    apps: B.data.apps.filter(a => a.def).map(a => a.id), services: B.data.services.filter(s => s.def).map(s => s.id),
    power: true, purge: true, relaunch: true
  };
  drawBoost();
}
function drawBoost() {
  const d = B.data, s = B.sel, v = $('v-boost'), act = d.active;
  const save = () => { sv('m2l.boost', { ...s, game: undefined }); drawBoost(); };
  const toggle = (arr, id) => { const i = arr.indexOf(id); i < 0 ? arr.push(id) : arr.splice(i, 1); save(); };
  const apps = [...d.apps].sort((a, b) => (b.running - a.running) || (b.mem - a.mem));
  const selRun = apps.filter(a => a.running && s.apps.includes(a.id));
  const freed = selRun.reduce((t, a) => t + a.mem, 0);
  if (s.game && !d.games.some(g => g.pid === s.game)) s.game = null;

  const running = apps.filter(a => a.running), idle = apps.filter(a => !a.running);
  const maxMem = Math.max(1, ...running.map(a => a.mem));
  const hue = n => [190, 160, 280, 330, 210, 40, 120, 250][[...n].reduce((x, c) => x + c.charCodeAt(0), 0) % 8];
  const appCard = a => { const on = s.apps.includes(a.id);
    return h('button', { class: 'bapp' + (on ? ' on' : ''), type: 'button', disabled: act, 'aria-pressed': on ? 'true' : 'false',
        title: on ? 'Sera fermée au lancement du boost' : 'Restera ouverte', onclick: () => toggle(s.apps, a.id) },
      h('span', { class: 'av', style: `--h:${hue(a.name)}`, text: a.name[0] }),
      h('span', { class: 't' }, h('b', { text: a.name }), h('small', { text: a.desc })),
      h('span', { class: 'mem' }, h('b', { text: fmtMB(a.mem) }), h('span', { class: 'mb' }, h('i', { style: `width:${Math.max(4, a.mem / maxMem * 100)}%` }))),
      h('span', { class: 'st2', text: on ? 'À FERMER' : 'GARDÉE' })); };
  const appsCard = h('div', { class: 'card' },
    h('h3', { text: `Applis ouvertes · ${running.length}` }),
    running.length ? h('div', { class: 'bapps' }, running.map(appCard)) : h('div', { class: 'empty', text: 'Aucune appli de la liste n\'est ouverte : rien à fermer.' }),
    idle.length ? h('div', { class: 'idle' }, h('span', { class: 'il', text: 'Pas lancées · fermées si elles tournent au moment du boost :' }),
      h('div', { class: 'ichips' }, idle.map(a => { const on = s.apps.includes(a.id);
        return h('button', { class: 'ichip' + (on ? ' on' : ''), type: 'button', disabled: act, 'aria-pressed': on ? 'true' : 'false', onclick: () => toggle(s.apps, a.id) }, (on ? '✓ ' : '') + a.name); }))) : null,
    h('div', { class: 'foot' }, h('span', {}, 'RAM récupérée : ', h('b', { text: fmtMB(freed) })),
      h('span', { text: 'Clique une carte pour fermer ou garder l\'appli' })));
  const opt = (key, name, desc) => h('div', { class: 'st' },
    h('div', { class: 't' }, h('b', { text: name }), h('small', { text: desc })),
    sw(s[key], e => { s[key] = e.target.checked; save(); }, name));

  put(v,
    h('div', { class: 'hd' },
      h('h1', { text: 'GAME BOOSTER' }),
      h('span', { class: 'pill' + (act ? ' on' : ''), text: act ? `ACTIF depuis ${d.session.started}${d.session.game ? ' · ' + d.session.game : ''}` : 'INACTIF' }),
      act ? h('button', { class: 'btn stop big', text: 'Arrêter le boost', onclick: stopBoost })
          : h('button', { class: 'btn ap big', text: 'Lancer le boost', onclick: startBoost })),
    h('p', { style: 'margin:0;color:var(--mut)', text: act
      ? 'Joue tranquille. Quand tu as fini, clique « Arrêter le boost » : tout est remis comme avant.'
      : `Avant de jouer : ferme les applis inutiles, met les services de fond en pause, passe en Performances optimales et donne la priorité à ton jeu. ${selRun.length} appli(s) sélectionnée(s) ouvertes · environ ${fmtMB(freed)} de RAM récupérée.` }),
    h('div', { class: 'grid2' },
      appsCard,
      h('div', { style: 'display:grid;gap:12px' },
        h('div', { class: 'card' }, h('h3', { text: 'Ton jeu (priorité haute)' }),
          d.games.length ? h('div', { class: 'lst' }, [{ pid: null, name: 'Aucun', title: 'Ne pas changer la priorité', mem: null }, ...d.games].map(g =>
            h('label', { class: 'row' },
              h('input', { type: 'radio', name: 'bgame', checked: (s.game || null) === g.pid, disabled: act, onchange: () => { s.game = g.pid; drawBoost(); } }),
              h('span', { class: 't' }, h('b', { text: g.name }), h('small', { text: g.title || '' })),
              h('span', { class: 'r mut', text: g.mem ? fmtMB(g.mem) : '' }))))
            : h('div', { class: 'empty', text: 'Lance ton jeu puis clique « Actualiser » pour le voir ici.' }),
          h('div', { class: 'foot' }, h('span', { text: 'Le jeu doit déjà être ouvert.' }), h('button', { class: 'btn rv', text: 'Actualiser', onclick: loadBoost }))),
        h('div', { class: 'card' }, h('h3', { text: 'Options' }),
          ...d.services.map(x => h('div', { class: 'st' },
            h('div', { class: 't' }, h('b', { text: x.name }), h('small', { text: x.desc })),
            sw(s.services.includes(x.id), () => toggle(s.services, x.id), x.name))),
          opt('power', 'Performances optimales', 'Plan d\'alimentation max pendant la session, ton plan est restauré après'),
          opt('purge', 'Vider la mémoire en attente', 'Libère la RAM gardée en cache par Windows (comme ISLC)'),
          opt('relaunch', 'Relancer les applis après', 'À l\'arrêt du boost, rouvre les applis fermées')),
        h('div', { class: 'card' }, h('h3', { text: 'Mémoire en attente' }),
          h('div', { class: 'foot', style: 'border:0;margin:0;padding:0' },
            h('span', {}, 'En cache : ', h('b', { text: fmtMB(d.standby) })),
            h('button', { class: 'btn ap', text: 'Libérer maintenant', disabled: !d.purge, onclick: purgeNow })))))
  );
}
async function startBoost() {
  const s = B.sel;
  const r = await quick('Lancement du Game Booster', () => api('/api/booster', { action: 'start', apps: s.apps, services: s.services, power: s.power, purge: s.purge, game: s.game || null }));
  if (r) { B.data = r.state; drawBoost(); log('OK', 'Game Booster actif', 'ok'); }
}
async function stopBoost() {
  const r = await quick('Arrêt du Game Booster', () => api('/api/booster', { action: 'stop', relaunch: B.sel.relaunch }));
  if (r) { B.data = r.state; drawBoost(); log('OK', 'Tout est restauré', 'ok'); }
}
async function purgeNow() {
  const r = await quick('Libération de la mémoire', () => api('/api/booster', { action: 'purge' }));
  if (r) { B.data = r.state; drawBoost(); }
}
M.hooks.boost = loadBoost;

/* =====================================================================
   NETTOYAGE + DÉMARRAGE
   ===================================================================== */
const C = { cats: null, sel: null, start: null, scanning: false };
async function loadClean() {
  const v = $('v-clean');
  if (!C.cats) { v.replaceChildren(loading('Calcul de l\'espace récupérable…')); }
  C.scanning = true;
  try {
    const [c, s] = await Promise.all([api('/api/clean'), api('/api/startup')]);
    C.cats = c.cats; C.start = s.items;
    if (!C.sel) C.sel = ld('m2l.clean', null) || C.cats.filter(x => x.def).map(x => x.id);
  } catch (e) { v.replaceChildren(loading('Erreur : ' + e.message)); C.scanning = false; return; }
  C.scanning = false; drawClean();
}
function drawClean() {
  const v = $('v-clean'), sel = C.sel;
  const total = C.cats.filter(c => sel.includes(c.id)).reduce((t, c) => t + (c.mb || 0), 0);
  const toggle = id => { const i = sel.indexOf(id); i < 0 ? sel.push(id) : sel.splice(i, 1); sv('m2l.clean', sel); drawClean(); };
  const on = C.start.filter(x => x.on).length;
  put(v,
    h('div', { class: 'hd' }, h('h1', { text: 'NETTOYAGE' }), h('button', { class: 'btn rv', text: 'Réanalyser', onclick: loadClean })),
    h('div', { class: 'grid2' },
      h('div', { class: 'card' }, h('h3', { text: 'Fichiers à supprimer' }),
        h('div', { class: 'lst' }, C.cats.map(c => h('label', { class: 'row' },
          h('input', { type: 'checkbox', checked: sel.includes(c.id), onchange: () => toggle(c.id) }),
          h('span', { class: 't' }, h('b', { text: c.name }),
            c.open ? h('small', { class: 'w', text: 'Programme ouvert : ferme-le pour tout nettoyer' }) : c.note ? h('small', { text: c.note }) : null),
          h('span', { class: 'r' + (c.mb ? '' : ' mut'), text: fmtMB(c.mb) })))),
        h('div', { class: 'foot' }, h('span', {}, 'Sélection : ', h('b', { text: fmtMB(total) })),
          h('button', { class: 'btn ap', text: 'Nettoyer', disabled: !sel.length, onclick: doClean }))),
      h('div', { class: 'card' }, h('h3', { text: `Programmes au démarrage · ${on} actif(s)` }),
        C.start.length ? C.start.map(x => h('div', { class: 'st' },
          h('div', { class: 't' }, h('b', {}, x.name, h('span', { class: 'tg', text: x.scope === 'HKCU' ? 'toi' : 'tous' })),
            h('small', { text: (x.pub ? x.pub + ' · ' : '') + x.cmd, title: x.cmd })),
          sw(x.on, e => setStartup(x, e.target.checked), x.name))) : h('div', { class: 'empty', text: 'Aucun programme au démarrage.' }),
        h('p', { style: 'margin:10px 0 0;font-size:12px;color:var(--mut)', text: 'Même réglage que dans le Gestionnaire des tâches : rien n\'est supprimé, tu peux réactiver à tout moment.' })))
  );
}
async function doClean() {
  const names = C.cats.filter(c => C.sel.includes(c.id)).map(c => c.name);
  if (C.sel.includes('recycle') && !await ask('Vider la corbeille ?', 'Les fichiers de la corbeille seront supprimés définitivement.')) return;
  const r = await quick('Nettoyage : ' + names.length + ' catégorie(s)', () => api('/api/clean', { ids: C.sel }));
  if (r) { C.cats = r.cats; drawClean(); log('OK', `Nettoyage terminé : ${fmtMB(r.total)} libérés`, 'ok'); }
}
async function setStartup(x, on) {
  try {
    const r = await api('/api/startup', { scope: x.scope, kind: x.kind, name: x.name, on });
    C.start = r.items; drawClean();
    log(r.ok ? 'OK' : 'ERREUR', `Démarrage : ${x.name} ${on ? 'activé' : 'désactivé'}`, r.ok ? 'ok' : 'err');
  } catch (e) { log('ERREUR', 'Démarrage : ' + e.message, 'err'); drawClean(); }
}
M.hooks.clean = () => { if (!C.cats && !C.scanning) loadClean(); };

/* =====================================================================
   APPLIS + DEBLOAT
   ===================================================================== */
const A = { apps: null, winget: true, pick: new Set(), bloat: null, bsel: null, upg: null, upBusy: null, autoScanned: false };
async function loadApps() {
  const v = $('v-apps');
  if (!A.apps) v.replaceChildren(loading('Recherche des applis installées (winget)…'));
  try {
    const [a, b, u] = await Promise.all([api('/api/apps'), api('/api/debloat'), api('/api/upgrades')]);
    A.apps = a.apps; A.winget = a.winget; A.bloat = b.items; A.upg = u.scan;
    A.bsel = new Set(A.bloat.filter(x => x.def).map(x => x.idx));
  } catch (e) { v.replaceChildren(loading('Erreur : ' + e.message)); return; }
  drawApps();
  if (!A.upg && !A.autoScanned && A.winget && !M.isBusy()) { A.autoScanned = true; scanUpg(); }
}
function drawApps() {
  const v = $('v-apps');
  const cats = [...new Set(A.apps.map(a => a.cat))];
  put(v,
    h('div', { class: 'hd' }, h('h1', { text: 'APPLIS' }), h('button', { class: 'btn rv', text: 'Actualiser', onclick: loadApps })),
    upgCard(),
    h('div', { class: 'grid2' },
      h('div', { class: 'card' }, h('h3', { text: 'Installer en un clic' }),
        !A.winget ? h('div', { class: 'warnbox', text: 'winget est introuvable : installe « Programme d\'installation d\'application » depuis le Microsoft Store.' }) : null,
        cats.map(c => h('div', { class: 'grp' }, h('h4', { text: c }), h('div', { class: 'chips' },
          A.apps.filter(a => a.cat === c).map(a => a.installed
            ? h('span', { class: 'chip inst', text: a.name + ' ✓', title: 'Déjà installé' })
            : h('button', { class: 'chip', 'aria-pressed': A.pick.has(a.id) ? 'true' : 'false', disabled: !A.winget,
                onclick: () => { A.pick.has(a.id) ? A.pick.delete(a.id) : A.pick.add(a.id); drawApps(); } }, a.name))))),
        h('div', { class: 'foot' }, h('span', { text: 'Versions officielles via winget, installées en silence.' }),
          h('button', { class: 'btn ap', text: `Installer (${A.pick.size})`, disabled: !A.pick.size, onclick: installApps }))),
      h('div', { class: 'card' }, h('h3', { text: 'Retirer les applis inutiles de Windows' }),
        A.bloat.length ? h('div', { class: 'lst' }, A.bloat.map(b => h('label', { class: 'row' },
          h('input', { type: 'checkbox', checked: A.bsel.has(b.idx), onchange: () => { A.bsel.has(b.idx) ? A.bsel.delete(b.idx) : A.bsel.add(b.idx); drawApps(); } }),
          h('span', { class: 't' }, h('b', { text: b.name }), h('small', { text: b.pkg.replace(/\*/g, '') })),
          h('span')))) : h('div', { class: 'empty', text: 'Rien à retirer : ton Windows est déjà propre.' }),
        h('div', { class: 'foot' }, h('span', { text: 'Réinstallables depuis le Microsoft Store.' }),
          h('button', { class: 'btn stop', text: `Retirer (${A.bsel.size})`, disabled: !A.bsel.size, onclick: doDebloat })))));
}
function upgCard() {
  const items = (A.upg && A.upg.items) || [], hue = n => [190, 160, 280, 330, 210, 40, 120, 250][[...n].reduce((x, c) => x + c.charCodeAt(0), 0) % 8];
  return h('div', { class: 'card upg' },
    h('div', { class: 'upgh' },
      h('div', {}, h('b', { class: 'upt', text: 'Mises à jour' }), h('p', { text: 'Tes logiciels à jour en un clic : versions officielles des éditeurs, installées en silence.' })),
      h('div', { class: 'upa' },
        items.length > 1 ? h('button', { class: 'btn ap', text: `Tout mettre à jour (${items.length})`, disabled: !!A.upBusy, onclick: () => upgOne('*') }) : null,
        h('button', { class: 'btn rv', text: A.upBusy === 'scan' ? 'Recherche…' : 'Rechercher', disabled: !!A.upBusy || !A.winget, onclick: scanUpg }))),
    !A.winget ? h('div', { class: 'warnbox', text: 'winget est introuvable : installe « Programme d\'installation d\'application » depuis le Microsoft Store.' })
    : A.upBusy === 'scan' && !A.upg ? h('div', { class: 'empty', text: 'Recherche des mises à jour…' })
    : !A.upg ? h('div', { class: 'empty', text: 'Clique sur Rechercher pour voir les logiciels à mettre à jour.' })
    : !items.length ? h('div', { class: 'empty', text: `Tous tes logiciels sont à jour (vérifié le ${A.upg.at}).` })
    : h('div', { class: 'upl' }, h('small', { class: 'upc', text: `${items.length} mise${items.length > 1 ? 's' : ''} à jour disponible${items.length > 1 ? 's' : ''}` }),
        items.map(u => h('div', { class: 'uprow' },
          h('span', { class: 'av', style: `--h:${hue(u.name)}`, text: (u.name || '?')[0].toUpperCase() }),
          h('span', { class: 't' }, h('b', { text: u.name }), h('small', {}, u.ver || '?', h('i', { text: ' → ' }), h('em', { text: u.new }))),
          u.trunc ? h('span', { class: 'r mut', text: 'via « Tout mettre à jour »' })
            : h('button', { class: 'btn up', text: A.upBusy === u.id ? 'Mise à jour…' : 'Mettre à jour', disabled: !!A.upBusy, onclick: () => upgOne(u.id) })))));
}
async function scanUpg() {
  A.upBusy = 'scan'; drawApps();
  const r = await runJob(() => api('/api/upgrades', { action: 'scan' }), 'Recherche des mises à jour (winget)');
  A.upBusy = null;
  try { A.upg = (await api('/api/upgrades')).scan; } catch { }
  drawApps();
  if (r) log('MAJ', `RECHERCHE │ ${((A.upg && A.upg.items) || []).length} mise(s) à jour disponible(s)`, 'ok');
}
async function upgOne(id) {
  const items = (A.upg && A.upg.items) || [], it = items.find(u => u.id === id);
  const label = id === '*' ? `Mise à jour de ${items.length} logiciel(s)` : `Mise à jour de ${it ? it.name : id}`;
  A.upBusy = id; drawApps();
  const r = await runJob(() => api('/api/upgrades', id === '*' ? { action: 'all' } : { action: 'one', id }), label);
  A.upBusy = null;
  if (r && r.ok) {
    try { await api('/api/upgrades', { action: 'done', id }); } catch { }
    if (A.upg) A.upg.items = id === '*' ? [] : items.filter(u => u.id !== id);
    log('MAJ', `${id === '*' ? 'TOUT' : (it ? it.name : id)} │ À JOUR`, 'ok');
  }
  drawApps();
}
async function installApps() {
  const ids = [...A.pick];
  for (const id of ids) {
    const app = A.apps.find(a => a.id === id);
    const r = await runJob(() => api('/api/apps', { id }), 'Installation de ' + app.name);
    if (r && r.ok) { app.installed = true; A.pick.delete(id); drawApps(); }
    if (!r) break;
  }
  loadApps();
}
async function doDebloat() {
  const names = A.bloat.filter(b => A.bsel.has(b.idx)).map(b => b.name);
  if (!await ask('Retirer ces applis ?', names.join(', ') + '. Elles seront désinstallées pour tous les comptes du PC (réinstallables depuis le Microsoft Store).')) return;
  await runJob(() => api('/api/debloat', { idx: [...A.bsel] }), `Suppression de ${names.length} appli(s)`);
  loadApps();
}
M.hooks.apps = () => { if (!A.apps) loadApps(); };

/* =====================================================================
   MATÉRIEL + RÉPARATION
   ===================================================================== */
const Hw = { d: null, rep: null, timer: null };
async function loadHw() {
  const v = $('v-hw');
  if (!Hw.d) v.replaceChildren(loading('Lecture du matériel…'));
  try { [Hw.d, Hw.rep] = await Promise.all([api('/api/hw'), api('/api/repairs')]); }
  catch (e) { v.replaceChildren(loading('Erreur : ' + e.message)); return; }
  drawHw(); liveLoop();
}
function liveBoxes(l) {
  const n = l.nv, box = (val, lab, hot) => h('div', {}, h('b', { class: hot ? 'hot' : '', text: val }), h('span', { text: lab }));
  const items = [box(l.cpuMHz ? (l.cpuMHz / 1000).toFixed(2).replace('.', ',') + ' GHz' : '–', 'CPU · fréquence')];
  if (n) items.push(box(n.temp != null ? n.temp + ' °C' : '–', 'GPU · température', n.temp >= 83), box(n.load != null ? n.load + ' %' : '–', 'GPU · charge'),
    box(n.memUsed != null ? fmtMB(n.memUsed) : '–', `VRAM · sur ${fmtMB(n.memTotal)}`), box(n.clock ? n.clock + ' MHz' : '–', 'GPU · fréquence'),
    box(n.power != null ? n.power + ' W' : '–', 'GPU · conso'), box(n.fan != null ? n.fan + ' %' : '–', 'GPU · ventilo'));
  return items;
}
function drawHw() {
  const d = Hw.d, v = $('v-hw');
  const kv = pairs => h('div', { class: 'kv2' }, pairs.filter(p => p[1] != null && p[1] !== '').map(([k, val]) => [h('span', { text: k }), h('b', { text: String(val) })]));
  const m0 = d.ram.modules[0] || {};
  put(v,
    h('div', { class: 'hd' }, h('h1', { text: 'MATÉRIEL' }), h('button', { class: 'btn rv', text: 'Actualiser', onclick: loadHw })),
    h('div', { class: 'live', id: 'hwLive' }, liveBoxes(d.live)),
    !d.live.nv ? h('p', { style: 'margin:0;font-size:12px;color:var(--mut)', text: 'Les capteurs GPU en direct sont disponibles pour les cartes NVIDIA. La température CPU demande un pilote spécial (comme HWiNFO) : M2L ne l\'affiche pas pour rester sans installation.' }) : null,
    h('div', { class: 'grid2' },
      h('div', { style: 'display:grid;gap:12px' },
        h('div', { class: 'card' }, h('h3', { text: 'Système' }),
          kv([['Windows', d.os], ['Processeur', d.cpu.name], ['Cœurs', `${d.cpu.cores} cœurs / ${d.cpu.threads} threads · ${(d.cpu.maxMHz / 1000).toFixed(1).replace('.', ',')} GHz`], ['Carte mère', d.board], ['BIOS', d.bios]])),
        h('div', { class: 'card' }, h('h3', { text: 'Mémoire' }),
          kv([['Total', `${d.ram.totalGB} Go ${d.ram.type}`], ['Barrettes', d.ram.modules.map(m => m.gb + ' Go').join(' + ')], ['Vitesse actuelle', m0.conf ? m0.conf + ' MT/s' : null], ['Référence', m0.part || null]]),
          d.ram.xmpHint ? h('div', { class: 'hint', text: `Ta RAM tourne à ${m0.conf} MT/s : c'est la vitesse de base. Si tes barrettes sont prévues plus rapides, active le profil XMP (Intel) ou EXPO (AMD) dans le BIOS.` }) : null),
        h('div', { class: 'card' }, h('h3', { text: 'Carte graphique' }),
          d.gpus.map(g => kv([['Modèle', g.name], ['Pilote', g.driver + (g.date ? ' du ' + g.date : '')], ['VRAM', g.vramGB ? g.vramGB + ' Go' : null]])),
          kv([['Planification GPU', d.hags ? 'activée' : 'désactivée (module « Planification GPU matérielle » dans Buffer)']]))),
      h('div', { style: 'display:grid;gap:12px' },
        h('div', { class: 'card' }, h('h3', { text: 'Disques' }),
          d.disks.map(k => h('div', { class: 'disk' },
            h('div', { class: 'top' }, h('b', { text: k.name }), h('span', { class: 'hb2 ' + (k.health === 'Healthy' ? 'ok' : 'bad'), text: k.health === 'Healthy' ? 'EN BONNE SANTÉ' : 'À SURVEILLER' })),
            h('small', { text: [k.type !== 'Unspecified' ? k.type : null, k.bus, k.sizeGB + ' Go', k.temp ? k.temp + ' °C' : null, k.wear != null ? 'usure ' + k.wear + ' %' : null, k.hours ? Math.round(k.hours / 24) + ' jours allumé' : null].filter(Boolean).join(' · ') }))),
          h('div', { style: 'margin-top:10px' }, d.volumes.map(o => {
            const used = o.sizeGB ? (o.sizeGB - o.freeGB) / o.sizeGB * 100 : 0;
            return h('div', { class: 'vol' }, h('span', { text: o.letter + ':' }),
              h('span', { class: 't' }, h('i', { class: used > 90 ? 'full' : '', style: `width:${used.toFixed(0)}%` })),
              h('span', { text: `${o.freeGB} Go libres` }));
          }))),
        h('div', { class: 'card' }, h('h3', { text: 'Réparation de Windows' }),
          Hw.rep.items.map(r => h('div', { class: 'rep' },
            h('div', {}, h('b', { text: r.name }), h('small', { text: r.desc })),
            h('button', { class: 'btn rv', text: 'Lancer', onclick: () => doRepair(r) }))),
          h('p', { style: 'margin:10px 0 0;font-size:12px;color:var(--mut)', text: 'Une réparation à la fois. Tu peux continuer à utiliser M2L pendant qu\'elle tourne : la progression s\'affiche dans la console.' }))))
  );
}
async function doRepair(r) {
  if (!await ask(r.name, r.desc + ' Lancer maintenant ?')) return;
  await runJob(() => api('/api/repair', { id: r.id }), r.name);
}
async function liveLoop() {
  clearTimeout(Hw.timer);
  if ($('v-hw').hidden || document.hidden) { Hw.timer = setTimeout(liveLoop, 5000); return; }
  try { const l = await api('/api/hwlive'); const box = $('hwLive'); if (box) box.replaceChildren(...liveBoxes(l)); } catch (e) { }
  Hw.timer = setTimeout(liveLoop, 2000);
}
M.hooks.hw = () => { if (!Hw.d) loadHw(); else liveLoop(); };

/* =====================================================================
   SCAN SANTÉ
   ===================================================================== */
const S = { d: null, busy: false, open: new Set() };
async function loadScan() {
  const v = $('v-scan');
  S.busy = true; drawScan();
  const line = log('SCAN', 'Analyse du PC : écran, mémoire, stockage, carte graphique, Windows…', 'busy');
  try { S.d = await api('/api/health'); line.className = 'ln ok'; line.querySelector('.pb i').style.width = '100%';
    const c = S.d.checks; log('SCAN', `TERMINÉ │ ${c.filter(x => x.status === 'bad').length} important(s) │ ${c.filter(x => x.status === 'warn').length} à améliorer │ ${c.filter(x => x.status === 'ok').length} OK`, 'ok'); }
  catch (e) { line.className = 'ln err'; log('ERREUR', 'Scan : ' + e.message, 'err'); }
  S.busy = false; drawScan();
}
function drawScan() {
  const v = $('v-scan');
  if (!S.d) { put(v, h('div', { class: 'hd' }, h('h1', { text: 'SCAN SANTÉ' })),
      h('div', { class: 'scanhero' }, h('div', { class: 'radar' + (S.busy ? ' on' : '') }, h('i'), h('i'), h('i')),
        h('div', {}, h('b', { text: S.busy ? 'Analyse en cours…' : 'Trouve ce qui bride vraiment ton PC' }),
          h('p', { text: 'Fréquence de l\'écran, câble mal branché, RAM sans XMP ou en simple canal, pilote ancien, carte graphique en x8, Resizable BAR, disque plein, jeux sur disque dur, surchauffe, programmes en fond… Le scan ne modifie rien.' }),
          h('button', { class: 'btn ap big', text: S.busy ? 'Analyse…' : 'Lancer le scan', disabled: S.busy, onclick: loadScan })))); return; }
  const c = S.d.checks, bad = c.filter(x => x.status === 'bad'), warn = c.filter(x => x.status === 'warn'), info = c.filter(x => x.status === 'info'), ok = c.filter(x => x.status === 'ok');
  const score = Math.max(0, Math.round(100 - bad.length * 18 - warn.length * 7 - info.length * 2));
  const col = score >= 85 ? '#3dffc8' : score >= 60 ? '#ffb020' : '#ff4d6d';
  const verdict = !bad.length && !warn.length ? 'Ton PC est bien réglé' : bad.length ? `${bad.length} problème(s) qui te coûtent des FPS` : 'Quelques réglages à améliorer';
  const card = x => {
    const f = x.fix, open = S.open.has(x.id);
    const btn = !f ? null
      : f.type === 'auto' ? h('button', { class: 'btn ap', text: f.label, onclick: () => fixScan(x) })
      : f.type === 'link' ? h('a', { class: 'btn rv', href: f.url, target: '_blank', rel: 'noopener', text: f.label + ' ↗' })
      : f.type === 'tab' ? h('button', { class: 'btn rv', text: f.label, onclick: () => M.show && M.show(f.tab) })
      : h('button', { class: 'btn rv', text: open ? 'Masquer' : f.label, onclick: () => { open ? S.open.delete(x.id) : S.open.add(x.id); drawScan(); } });
    return h('div', { class: 'hc s-' + x.status },
      h('div', { class: 'hct' }, h('span', { class: 'hdot' }), h('div', { class: 't' }, h('small', { text: x.cat }), h('b', { text: x.title })),
        x.impact && x.status !== 'ok' ? h('span', { class: 'imp', text: x.impact }) : null, btn),
      x.detail ? h('p', { text: x.detail }) : null,
      f && f.type === 'guide' && open ? h('div', { class: 'guide', text: f.text }) : null);
  };
  put(v,
    h('div', { class: 'hd' }, h('h1', { text: 'SCAN SANTÉ' }), h('button', { class: 'btn rv', text: S.busy ? 'Analyse…' : 'Relancer le scan', disabled: S.busy, onclick: loadScan })),
    h('div', { class: 'ptop' },
      h('div', { class: 'score', style: `--p:${score};--sc:${col}` }, h('span', { text: score })),
      h('div', { class: 'verdict' }, h('b', { text: verdict, style: `color:${col}` }),
        h('p', { text: `${bad.length} important(s) · ${warn.length} à améliorer · ${ok.length} OK. Les plus gros gains sont en haut. « Corriger » agit tout de suite ; « Voir comment » explique les réglages à faire toi-même (BIOS, câble…).` }))),
    bad.length ? [h('h4', { class: 'hsec', text: 'Important' }), bad.map(card)] : null,
    warn.length ? [h('h4', { class: 'hsec', text: 'À améliorer' }), warn.map(card)] : null,
    info.length ? [h('h4', { class: 'hsec', text: 'Bon à savoir' }), info.map(card)] : null,
    ok.length ? h('details', { class: 'hok' }, h('summary', { text: `${ok.length} point(s) déjà bien réglés` }), ok.map(card)) : null);
}
async function fixScan(x) {
  const r = await quick('Correction : ' + x.title, () => api('/api/health', { id: x.id }));
  if (r) { log(r.ok ? 'OK' : 'ERREUR', `SCAN │ ${x.title} │ ${r.ok ? 'CORRIGÉ' : 'ÉCHEC'}`, r.ok ? 'ok' : 'err'); if (r.ok) loadScan(); }
}
M.hooks.scan = () => { if (!S.d && !S.busy) drawScan(); };

/* =====================================================================
   PILOTES
   ===================================================================== */
const D = { d: null, sel: null, auto: null };
async function loadDrv() {
  const v = $('v-drv');
  if (!D.d) put(v, loading('Lecture des pilotes…'));
  try { D.d = await api('/api/drivers'); } catch (e) { put(v, loading('Erreur : ' + e.message)); return; }
  const items = (D.d.scan && D.d.scan.items) || [];
  if (!D.sel) D.sel = new Set(items.filter(u => !/display/i.test(u.cls)).map(u => u.id));
  try { D.auto = window.m2lApp?.getSettings?.() || null; } catch { D.auto = null; }
  drawDrv();
}
function drawDrv() {
  const v = $('v-drv'), g = D.d.gpu, sc = D.d.scan, items = (sc && sc.items) || [];
  const vendorUrl = { nvidia: 'https://www.nvidia.com/fr-fr/software/nvidia-app/', amd: 'https://www.amd.com/fr/support/download/drivers.html', intel: 'https://www.intel.fr/content/www/fr/fr/support/detect.html' };
  const old = g && g.days != null && g.days > 180;
  const gpuBtn = !g || g.vendor === 'other' ? null
    : g.app.installed ? h('button', { class: 'btn ap', text: g.app.label, onclick: gpuTool })
    : h('a', { class: 'btn ap', href: vendorUrl[g.vendor], target: '_blank', rel: 'noopener', text: g.app.label + ' ↗' });
  const sw2 = (key, name, desc) => h('div', { class: 'st' }, h('div', { class: 't' }, h('b', { text: name }), h('small', { text: desc })),
    sw(D.auto && D.auto[key], e => { D.auto[key] = e.target.checked; if (key === 'drvInstall' && e.target.checked) D.auto.drvCheck = true; window.m2lApp.setSettings({ drvCheck: D.auto.drvCheck, drvInstall: D.auto.drvInstall }); drawDrv(); }, name));
  put(v,
    h('div', { class: 'hd' }, h('h1', { text: 'PILOTES' }), h('button', { class: 'btn rv', text: 'Actualiser', onclick: loadDrv })),
    h('div', { class: 'grid2' },
      h('div', { style: 'display:grid;gap:12px' },
        h('div', { class: 'card' }, h('h3', { text: 'Carte graphique' }),
          g ? [h('div', { class: 'kv2' }, h('span', { text: 'Modèle' }), h('b', { text: g.name }), h('span', { text: 'Version' }), h('b', { text: g.version || '–' }),
              h('span', { text: 'Date' }), h('b', {}, g.date || '–', g.days != null ? h('span', { class: 'tg' + (old ? ' tgw' : ''), text: old ? `${Math.floor(g.days / 30)} mois` : 'récent' }) : null)),
            h('p', { class: 'note2', text: 'Pour la carte graphique, le pilote le plus récent vient toujours de l\'outil officiel du fabricant : Windows Update propose souvent une version plus ancienne.' }),
            h('div', { class: 'foot', style: 'border:0;padding-top:0' }, h('span', { text: old ? 'Une mise à jour est conseillée.' : 'Pilote à jour ou récent.' }), gpuBtn)]
          : h('div', { class: 'empty', text: 'Carte graphique non détectée.' })),
        D.auto ? h('div', { class: 'card' }, h('h3', { text: 'Automatique' }),
          sw2('drvCheck', 'Vérifier les pilotes chaque jour', 'M2L cherche en arrière-plan et te prévient par une notification'),
          sw2('drvInstall', 'Installer automatiquement', 'Installe tout seul les pilotes Windows Update (sauf carte graphique), avec un point de restauration avant'))
          : h('div', { class: 'card' }, h('h3', { text: 'Automatique' }), h('p', { class: 'note2', text: 'La vérification automatique fonctionne dans l\'application M2L Opti installée.' }))),
      h('div', { class: 'card' }, h('h3', { text: 'Autres pilotes (Windows Update)' }),
        h('p', { class: 'note2', style: 'margin-top:0', text: 'Puce de la carte mère, réseau, son, Bluetooth, USB… Pilotes officiels signés, distribués par Microsoft.' }),
        !sc ? h('div', { class: 'empty', text: 'Lance une recherche pour voir les pilotes à mettre à jour.' })
          : !items.length ? h('div', { class: 'empty', text: `Tout est à jour (vérifié le ${sc.at}).` })
          : h('div', { class: 'lst' }, items.map(u => { const disp = /display/i.test(u.cls);
              return h('label', { class: 'row' + (disp ? ' dim' : '') },
                h('input', { type: 'checkbox', checked: !disp && D.sel.has(u.id), disabled: disp, onchange: () => { D.sel.has(u.id) ? D.sel.delete(u.id) : D.sel.add(u.id); drawDrv(); } }),
                h('span', { class: 't' }, h('b', { text: u.title }), h('small', { class: disp ? 'w' : '', text: disp ? 'Carte graphique : bloqué ici, Windows Update propose souvent une version plus ancienne. Utilise l\'outil du fabricant à gauche.' : [u.cls, u.date].filter(Boolean).join(' · ') })),
                h('span', { class: 'r mut', text: u.mb ? fmtMB(u.mb) : '' })); })),
        h('div', { class: 'foot' },
          h('button', { class: 'btn rv', text: sc ? 'Rechercher à nouveau' : 'Rechercher les pilotes', onclick: scanDrv }),
          items.length ? h('button', { class: 'btn ap', text: `Installer (${[...D.sel].filter(id => items.some(u => u.id === id)).length})`, disabled: !D.sel.size, onclick: installDrv }) : null),
        sc ? h('p', { class: 'note2', text: `Dernière recherche : ${sc.at}. Un point de restauration est créé avant chaque installation.` }) : null)));
}
async function scanDrv() {
  const r = await runJob(() => api('/api/drivers', { action: 'scan' }), 'Recherche des pilotes (Windows Update)');
  if (r) { D.sel = null; await loadDrv(); const n = ((D.d.scan && D.d.scan.items) || []).length; log('PILOTES', `RECHERCHE │ ${n} mise(s) à jour disponible(s)`, 'ok'); }
}
async function installDrv() {
  const items = (D.d.scan && D.d.scan.items) || [], ids = [...D.sel].filter(id => items.some(u => u.id === id && !/display/i.test(u.cls)));
  if (!await ask('Installer les pilotes ?', `${ids.length} pilote(s) vont être téléchargés et installés depuis Windows Update. Un point de restauration est créé avant. Un redémarrage peut être nécessaire.`)) return;
  const r = await runJob(() => api('/api/drivers', { action: 'install', ids }), `Installation de ${ids.length} pilote(s)`);
  if (r) { if ((r.tail || []).some(l => /REDÉMARRAGE/i.test(l))) log('PILOTES', 'REDÉMARRE LE PC pour terminer l\'installation', 'out'); D.sel = null; loadDrv(); }
}
async function gpuTool() { const r = await quick('Outil de la carte graphique', () => api('/api/drivers', { action: 'gpu' })); }
M.hooks.drv = () => { if (!D.d) loadDrv(); };
}

