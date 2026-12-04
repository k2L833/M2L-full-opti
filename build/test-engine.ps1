# Teste le moteur M2L Opti sur un vrai Windows (robot GitHub). made by vxng
# Usage : powershell -File build/test-engine.ps1
param([string]$Root = (Resolve-Path "$PSScriptRoot\..").Path)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$script:fail = 0
function Ok($m) { Write-Host "  OK     $m" -ForegroundColor Green }
function Ko($m) { Write-Host "  ECHEC  $m" -ForegroundColor Red; Write-Host "::error::$m"; $script:fail++ }
function Title($m) { Write-Host "`n== $m ==" -ForegroundColor Cyan }

$tmp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }

# ---------------------------------------------------------------- syntaxe
Title 'Syntaxe PowerShell'
foreach ($f in Get-ChildItem "$Root\engine", "$Root\build" -Filter *.ps1 -Recurse) {
  $errs = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
  if ($errs) { foreach ($e in $errs) { Ko "$($f.Name) ligne $($e.Extent.StartLineNumber) : $($e.Message)" } } else { Ok $f.Name }
}

# ---------------------------------------------------------------- moteur
Title 'Démarrage du moteur'
$port = 8799; $tok = 'm2l-ci-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$data = Join-Path $tmp 'm2l-data'
$out = Join-Path $tmp 'm2l-server.out'; $err = Join-Path $tmp 'm2l-server.err'
$srv = Start-Process powershell.exe -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -ArgumentList @(
  '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Root\engine\server.ps1`"", '-NoBrowser', '-Port', $port, '-Token', $tok, '-DataDir', "`"$data`"")
$up = $false
for ($i = 0; $i -lt 120 -and -not $up; $i++) {
  Start-Sleep -Milliseconds 500
  try { $c = New-Object Net.Sockets.TcpClient; $c.Connect('127.0.0.1', $port); $c.Close(); $up = $true } catch {}
  if ($srv.HasExited) { break }
}
if (-not $up) {
  Ko 'le moteur ne démarre pas'
  Write-Host (Get-Content $out -Raw -ErrorAction SilentlyContinue); Write-Host (Get-Content $err -Raw -ErrorAction SilentlyContinue)
  exit 1
}
Ok "moteur en écoute sur le port $port"

$H = @{ 'X-Token' = $tok }
$base = "http://127.0.0.1:$port"
function Get-Api($p) { Invoke-RestMethod -Uri "$base$p" -Headers $H -TimeoutSec 300 }
function Post-Api($p, $b) { Invoke-RestMethod -Uri "$base$p" -Method Post -Headers $H -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes(($b | ConvertTo-Json -Compress))) -TimeoutSec 300 }
function Wait-Job2($id) {
  for ($i = 0; $i -lt 300; $i++) { Start-Sleep 2; $s = Get-Api "/api/job?id=$id"; if ($s.done) { return $s } }
  return $null
}

# ---------------------------------------------------------------- lecture
Title 'Lecture (aucune modification)'
foreach ($ep in '/api/state', '/api/stats', '/api/hw', '/api/hwlive', '/api/health', '/api/diag', '/api/drivers', '/api/upgrades',
                '/api/booster', '/api/clean', '/api/startup', '/api/debloat', '/api/repairs', '/api/windhawk', '/api/apps') {
  $t0 = Get-Date
  try { $r = Get-Api $ep; if ($null -eq $r) { Ko "$ep : réponse vide" } else { Ok ("{0} ({1:N1} s)" -f $ep, ((Get-Date) - $t0).TotalSeconds) } }
  catch { Ko "$ep : $($_.Exception.Message)" }
}

$st = Get-Api '/api/state'
if (@($st.modules).Count -ge 10) { Ok "$(@($st.modules).Count) modules chargés · admin=$($st.admin)" } else { Ko "modules : $(@($st.modules).Count)" }
$hl = Get-Api '/api/health'
Ok "scan santé : $(@($hl.checks).Count) vérifications"
foreach ($c in @($hl.checks)) { Write-Host "           [$($c.status)] $($c.title)" }
Write-Host ("::notice::Scan santé sur Windows : " + ((@($hl.checks) | ForEach-Object { "[$($_.status)] $($_.title)" }) -join ' · '))
$hw = Get-Api '/api/hw'
Ok "matériel : $($hw.cpu.name) · $($hw.ram.totalGB) Go $($hw.ram.type) · $(@($hw.disks).Count) disque(s)"
$cl = Get-Api '/api/clean'
Ok "nettoyage : $(@($cl.cats).Count) catégories analysées"

# ---------------------------------------------------------------- modules
Title 'Modules (appliquer puis annuler)'
foreach ($m in 'prio', 'visual', 'gamedvr', 'gamesprio', 'mouse', 'netthrottle', 'bgapps', 'winopt') {
  $a = Post-Api '/api/run' @{ id = $m; action = 'apply' }
  if ($a.ok) { Ok "$m appliqué" } else { Ko "$m appliquer : $(@($a.log) -join ' | ')" }
  $r = Post-Api '/api/run' @{ id = $m; action = 'revert' }
  if ($r.ok) { Ok "$m annulé" } else { Ko "$m annuler : $(@($r.log) -join ' | ')" }
}
$x = Post-Api '/api/diag' @{ action = 'export' }
if ($x.ok -and (Test-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'M2L support\rapport.txt'))) { Ok "export support : $(@($x.log) -join ' ')" } else { Ko "export support : $(@($x.log) -join ' | ')" }
$d = Post-Api '/api/run' @{ id = 'dns'; action = 'apply' }
if ($d.ok) { Ok 'dns exécuté' } else { Ko "dns : $(@($d.log) -join ' | ')" }

# ---------------------------------------------------------------- tâches
Title 'Tâches en arrière-plan'
$j = Post-Api '/api/repair' @{ id = 'chkdsk' }
$s = Wait-Job2 $j.job
if ($s -and $s.done) { Ok "analyse disque terminée en $($s.secs) s (code $($s.exit))"; @($s.tail) | Select-Object -Last 3 | ForEach-Object { Write-Host "           $_" } } else { Ko 'analyse disque : tâche bloquée' }
$j = Post-Api '/api/upgrades' @{ action = 'scan' }
$s = Wait-Job2 $j.job
if ($s -and $s.done) { $u = Get-Api '/api/upgrades'; Ok "recherche winget terminée : $(@($u.scan.items).Count) mise(s) à jour" } else { Ko 'recherche winget : tâche bloquée' }

# ---------------------------------------------------------------- sécurité
Title 'Sécurité'
try { Invoke-RestMethod "$base/api/state" -TimeoutSec 10 | Out-Null; Ko 'accès sans jeton accepté' } catch { Ok 'accès sans jeton refusé' }
$rq = [Net.HttpWebRequest][Net.WebRequest]::Create("$base/api/state"); $rq.Host = 'evil.example'; $rq.Headers.Add('X-Token', $tok); $rq.Timeout = 10000
try { $rq.GetResponse().Close(); Ko 'hôte étranger accepté' }
catch [Net.WebException] { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 403) { Ok 'hôte étranger refusé (403)' } else { Ko "hôte étranger : $($_.Exception.Message)" } }
$page = Invoke-WebRequest "$base/?t=$tok" -UseBasicParsing
if ($page.Content -match 'BUFFER') { Ok 'interface servie' } else { Ko 'interface absente' }
foreach ($f in 'tabs.js', 'tabs.css') { try { $null = Invoke-WebRequest "$base/$f" -UseBasicParsing; Ok "$f servi" } catch { Ko "$f absent" } }

try { Post-Api '/api/quit' @{} | Out-Null } catch {}
Start-Sleep 1
if (-not $srv.HasExited) { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue }
$e = Get-Content $err -Raw -ErrorAction SilentlyContinue
if ($e -and $e.Trim()) { Write-Host "`nErreurs du moteur :`n$e" -ForegroundColor Yellow }

Write-Host ''
if ($script:fail) { Write-Host "$($script:fail) ÉCHEC(S)" -ForegroundColor Red } else { Write-Host 'TOUT EST OK' -ForegroundColor Green; Write-Host "::notice::$(Split-Path $PSCommandPath -Leaf) : TOUT EST OK" }
exit $script:fail
