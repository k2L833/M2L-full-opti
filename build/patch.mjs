import * as ResEdit from 'resedit';
import * as PELibrary from 'pe-library';
import fs from 'fs';
const exePath = process.argv[2], icoPath = process.argv[3];
const [V1, V2, V3] = (process.argv[4] || '1.0.0').split('.').map(n => parseInt(n, 10) || 0);
const exe = PELibrary.NtExecutable.from(fs.readFileSync(exePath), { ignoreCert: true });
const res = PELibrary.NtExecutableResource.from(exe);
// Icône
const ico = ResEdit.Data.IconFile.from(fs.readFileSync(icoPath));
const groups = ResEdit.Resource.IconGroupEntry.fromEntries(res.entries);
const gid = groups.length ? groups[0].id : 1, glang = groups.length ? groups[0].lang : 1033;
ResEdit.Resource.IconGroupEntry.replaceIconsForResource(res.entries, gid, glang, ico.icons.map(i => i.data));
// Infos de version
const vi = ResEdit.Resource.VersionInfo.fromEntries(res.entries)[0];
const lang = vi.getAllLanguagesForStringValues()[0] || { lang: 1033, codepage: 1200 };
vi.setStringValues(lang, { FileDescription: 'M2L Opti', ProductName: 'M2L Opti', CompanyName: 'vxng', LegalCopyright: 'made by vxng', OriginalFilename: 'M2L Opti.exe', InternalName: 'M2L Opti' });
vi.removeStringValue(lang, 'Comments');
vi.setFileVersion(V1, V2, V3, 0, lang.lang); vi.setProductVersion(V1, V2, V3, 0, lang.lang);
vi.outputToResourceEntries(res.entries);
// Manifeste : demande les droits admin au lancement (bouclier UAC)
const man = res.entries.find(e => e.type === 24);
if (man) {
  let xml = Buffer.from(man.bin).toString('utf8');
  if (/requestedExecutionLevel/.test(xml)) xml = xml.replace(/level="[^"]*"/, 'level="requireAdministrator"');
  else xml = xml.replace('</assembly>', '<trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="requireAdministrator" uiAccess="false"/></requestedPrivileges></security></trustInfo></assembly>');
  man.bin = new Uint8Array(Buffer.from(xml, 'utf8')).buffer;
  console.log('manifeste:', (xml.match(/requestedExecutionLevel[^>]*/) || [''])[0]);
} else console.log('pas de manifeste trouvé');
res.outputResource(exe);
fs.writeFileSync(exePath, Buffer.from(exe.generate()));
console.log('ok', exePath);
