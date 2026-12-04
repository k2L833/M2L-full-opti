# M2L Opti — BUFFER
# Serveur local 100 % PowerShell (aucune installation) + modules d'optimisation Windows réels.
# Lancement : M2L_Buffer.bat (admin)   |   Démo sans modification : M2L_Buffer.bat -Demo
# made by vxng
param([switch]$Demo, [switch]$NoBrowser, [int]$Port = 0, [string]$Token = '', [string]$DataDir = '')

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$Root      = Split-Path -Parent $MyInvocation.MyCommand.Path
$UiFile    = Join-Path $Root 'ui\index.html'
$Data      = if ($DataDir) { $DataDir } else { $Root }
if (-not (Test-Path $Data)) { New-Item -ItemType Directory -Force -Path $Data | Out-Null }
$StateFile = Join-Path $Data 'buffer_state.json'
$LogFile   = Join-Path $Data 'buffer.log'
$Version   = '1.0 bêta'
if (-not $Token) { $Token = ([guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')).Substring(0, 40) }
$IsAdmin   = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# ---------------------------------------------------------------------------
# Prélude commun aux modules : helpers registre
# ---------------------------------------------------------------------------
$Prelude = @'
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
function SetReg($p, $n, $v, $t = 'DWord') {
  if (!(Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
  New-ItemProperty -Path $p -Name $n -Value $v -PropertyType $t -Force | Out-Null
  "REG  $n = $v"
}
function DelReg($p, $n) {
  Remove-ItemProperty -Path $p -Name $n -ErrorAction SilentlyContinue
  "DEL  $n"
}
$MMCSS = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
'@

# ---------------------------------------------------------------------------
# Modules — kind : toggle (appliquer/annuler) ou oneshot (ponctuel)
# ---------------------------------------------------------------------------
$Modules = @(
  [ordered]@{ id='restore'; name='Point de restauration'; cat='Sécurité'; kind='oneshot'
    desc="Crée un point de restauration Windows avant de toucher au système."
    note="Windows n'en autorise qu'un toutes les 24 h."
    apply=@'
Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
Checkpoint-Computer -Description "M2L Opti BUFFER" -RestorePointType MODIFY_SETTINGS
"Point de restauration demandé"
'@ }

  [ordered]@{ id='power'; name='Performances optimales'; cat='Performance'; kind='toggle'
    desc="Active le plan d'alimentation « Performances optimales » (CPU toujours prêt, pas de mise en veille des cœurs)."
    note="Sur PC portable : consomme plus de batterie."
    apply=@'
$g = '4d324c00-b0ff-4e00-9000-0000000000a1'
if (-not (powercfg /list | Select-String $g)) {
  powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $g | Out-Null
  powercfg -changename $g "M2L Opti - Performances optimales" | Out-Null
}
powercfg -setactive $g
powercfg /getactivescheme
'@
    revert=@'
powercfg -setactive 381b4222-f694-41f0-9685-ff5bb260df2e
powercfg /getactivescheme
'@ }

  [ordered]@{ id='prio'; name='Priorité premier plan'; cat='Performance'; kind='toggle'
    desc="Donne plus de temps CPU à la fenêtre active (Win32PrioritySeparation = 0x26)."
    note=""
    apply=@'
SetReg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
'@
    revert=@'
SetReg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 2
'@ }

  [ordered]@{ id='visual'; name='Effets visuels allégés'; cat='Performance'; kind='toggle'
    desc="Passe les effets visuels Windows en mode performance et supprime le délai d'ouverture des menus."
    note="Effet complet après déconnexion."
    apply=@'
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2
SetReg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
'@
    revert=@'
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
SetReg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '400' 'String'
'@ }

  [ordered]@{ id='bgapps'; name='Apps en arrière-plan'; cat='Performance'; kind='toggle'
    desc="Empêche les applis du Store de tourner en arrière-plan."
    note="Les notifications de certaines applis peuvent arriver en retard."
    apply=@'
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
'@
    revert=@'
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
'@ }

  [ordered]@{ id='gamedvr'; name='Game DVR coupé'; cat='Jeux'; kind='toggle'
    desc="Désactive l'enregistrement en arrière-plan de la Xbox Game Bar."
    note=""
    apply=@'
SetReg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
SetReg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
'@
    revert=@'
SetReg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 1
SetReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 1
DelReg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR'
'@ }

  [ordered]@{ id='gamesprio'; name='Priorité jeux (MMCSS)'; cat='Jeux'; kind='toggle'
    desc="Augmente la priorité CPU/GPU que le planificateur multimédia donne aux jeux."
    note=""
    apply=@'
SetReg "$MMCSS\Tasks\Games" 'GPU Priority' 8
SetReg "$MMCSS\Tasks\Games" 'Priority' 6
SetReg "$MMCSS\Tasks\Games" 'Scheduling Category' 'High' 'String'
SetReg "$MMCSS\Tasks\Games" 'SFIO Priority' 'High' 'String'
'@
    revert=@'
SetReg "$MMCSS\Tasks\Games" 'GPU Priority' 8
SetReg "$MMCSS\Tasks\Games" 'Priority' 2
SetReg "$MMCSS\Tasks\Games" 'Scheduling Category' 'Medium' 'String'
SetReg "$MMCSS\Tasks\Games" 'SFIO Priority' 'Normal' 'String'
'@ }

  [ordered]@{ id='mouse'; name='Accélération souris off'; cat='Jeux'; kind='toggle'
    desc="Désactive « Améliorer la précision du pointeur » pour une visée 1:1."
    note="Effet après déconnexion."
    apply=@'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'
'@
    revert=@'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '1' 'String'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '6' 'String'
SetReg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '10' 'String'
'@ }

  [ordered]@{ id='hags'; name='Planification GPU matérielle'; cat='Jeux'; kind='toggle'
    desc="Active la planification GPU accélérée par le matériel (HAGS) : le GPU gère lui-même sa mémoire vidéo, ce qui peut réduire la latence."
    note="Redémarrage requis. GPU récent requis (GTX 1000 / RX 5000 ou plus)."
    apply=@'
SetReg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
'@
    revert=@'
SetReg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 1
'@ }

  [ordered]@{ id='winopt'; name='Optimisations fenêtrées'; cat='Jeux'; kind='toggle'
    desc="Active les optimisations des jeux en mode fenêtré (Windows 11) : latence proche du plein écran et fonctions Auto HDR / VRR."
    note="Windows 11 uniquement. Relance tes jeux après."
    apply=@'
SetReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings' 'SwapEffectUpgradeEnable=1;' 'String'
'@
    revert=@'
DelReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings'
'@ }

  [ordered]@{ id='netthrottle'; name='Limitation réseau off'; cat='Réseau'; kind='toggle'
    desc="Supprime la limitation réseau multimédia et réserve moins de CPU aux tâches de fond."
    note="Redémarrage conseillé."
    apply=@'
SetReg $MMCSS 'NetworkThrottlingIndex' -1
SetReg $MMCSS 'SystemResponsiveness' 10
'@
    revert=@'
SetReg $MMCSS 'NetworkThrottlingIndex' 10
SetReg $MMCSS 'SystemResponsiveness' 20
'@ }

  [ordered]@{ id='dns'; name='Cache DNS & ARP'; cat='Réseau'; kind='oneshot'
    desc="Vide le cache DNS et la table ARP (utile après un changement de box ou de DNS)."
    note=""
    apply=@'
ipconfig /flushdns
netsh interface ip delete arpcache
'@ }

  [ordered]@{ id='telemetry'; name='Télémétrie réduite'; cat='Confidentialité'; kind='toggle'
    desc="Arrête et désactive le service DiagTrack et limite la collecte de données."
    note=""
    apply=@'
Stop-Service DiagTrack -Force -ErrorAction SilentlyContinue
Set-Service DiagTrack -StartupType Disabled
SetReg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
"DiagTrack : désactivé"
'@
    revert=@'
Set-Service DiagTrack -StartupType Automatic
Start-Service DiagTrack -ErrorAction SilentlyContinue
DelReg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry'
"DiagTrack : réactivé"
'@ }

  [ordered]@{ id='temp'; name='Fichiers temporaires'; cat='Nettoyage'; kind='oneshot'
    desc="Supprime le contenu des dossiers temporaires utilisateur et Windows."
    note="Les fichiers en cours d'utilisation sont ignorés."
    apply=@'
$tot = 0
foreach ($p in @($env:TEMP, "$env:SystemRoot\Temp")) {
  if (Test-Path $p) {
    $a = [double](Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    Get-ChildItem $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    $b = [double](Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    $tot += ($a - $b)
    "Nettoyé : $p"
  }
}
"Espace libéré : {0:N1} Mo" -f ($tot / 1MB)
'@ }

  [ordered]@{ id='hibernate'; name='Hibernation off'; cat='Nettoyage'; kind='toggle'
    desc="Désactive l'hibernation et supprime hiberfil.sys (libère plusieurs Go)."
    note="Désactive aussi le démarrage rapide."
    apply=@'
powercfg -h off
"Hibernation désactivée"
'@
    revert=@'
powercfg -h on
"Hibernation réactivée"
'@ }
)
$ModById = @{}; foreach ($m in $Modules) { $ModById[$m.id] = $m }

# ---------------------------------------------------------------------------
# État persistant + journal
# ---------------------------------------------------------------------------
$State = @{ applied = @{}; last = @{} }
if (Test-Path $StateFile) {
  try {
    $j = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($j.applied) { foreach ($p in $j.applied.PSObject.Properties) { $State.applied[$p.Name] = [bool]$p.Value } }
    if ($j.last)    { foreach ($p in $j.last.PSObject.Properties)    { $State.last[$p.Name]    = [string]$p.Value } }
  } catch { Write-Host "[!] État illisible, remis à zéro." }
}
function Save-State {
  try { ConvertTo-Json -InputObject $State -Depth 4 | Set-Content -Path $StateFile -Encoding UTF8 } catch {}
}
function Write-BufLog([string]$line) {
  try { Add-Content -Path $LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $line) -Encoding UTF8 } catch {}
}

# ---------------------------------------------------------------------------
# Exécution d'un module
# ---------------------------------------------------------------------------
function Invoke-Module([string]$id, [string]$action) {
  $m = $ModById[$id]
  if ($action -eq 'revert' -and $m.kind -ne 'toggle') { return @{ ok = $false; lines = @('Ce module est ponctuel : rien à annuler.') } }
  if ($Demo) {
    Start-Sleep -Milliseconds (Get-Random -Minimum 600 -Maximum 1400)
    $verb = if ($action -eq 'apply') { 'appliqué' } else { 'annulé' }
    return @{ ok = $true; lines = @("[démo] $($m.name) — $verb (aucune modification réelle)") }
  }
  $code = if ($action -eq 'apply') { $m.apply } else { $m.revert }
  $sb = [scriptblock]::Create($Prelude + "`n" + $code)
  $hadErr = $false
  $lines = New-Object System.Collections.Generic.List[string]
  try {
    $raw = & $sb *>&1
    foreach ($o in @($raw)) {
      if ($null -eq $o) { continue }
      if ($o -is [System.Management.Automation.ErrorRecord]) { $hadErr = $true; $txt = 'ERREUR : ' + $o.Exception.Message }
      elseif ($o -is [System.Management.Automation.WarningRecord]) { $txt = 'Avertissement : ' + $o.Message }
      else { $txt = ($o | Out-String) }
      foreach ($l in ($txt -split "`r?`n")) { if ($l.Trim()) { $lines.Add($l.TrimEnd()) } }
    }
  } catch {
    $hadErr = $true; $lines.Add('ERREUR : ' + $_.Exception.Message)
  }
  return @{ ok = (-not $hadErr); lines = $lines.ToArray() }
}

# ---------------------------------------------------------------------------
# Infos système + stats live
# ---------------------------------------------------------------------------
$SysInfo = [ordered]@{ cpu = 'Processeur de démonstration'; gpu = 'Carte graphique de démonstration'; os = 'Mode démo (aucune modification)' }
if (-not $Demo) {
  try {
    $SysInfo.cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
    $SysInfo.gpu = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ' / '
    $SysInfo.os  = (Get-CimInstance Win32_OperatingSystem).Caption
  } catch {}
}

function Get-Stats {
  if ($Demo) {
    $t = [double](Get-Date).TimeOfDay.TotalSeconds
    return [ordered]@{ cpu = [math]::Round(22 + 14 * [math]::Abs([math]::Sin($t / 7)) + (Get-Random -Maximum 6), 1)
      ram = 48 + (Get-Random -Maximum 4); ramUsed = 7.9; ramTotal = 16.0; uptime = [int]$t }
  }
  $cpu = 0
  try { $cpu = [double](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'").PercentProcessorTime } catch {}
  $os = Get-CimInstance Win32_OperatingSystem
  $tot = [double]$os.TotalVisibleMemorySize; $free = [double]$os.FreePhysicalMemory   # en Ko
  return [ordered]@{
    cpu = [math]::Round($cpu, 1)
    ram = [math]::Round((($tot - $free) / $tot) * 100, 0)
    ramUsed = [math]::Round(($tot - $free) / 1MB, 1)
    ramTotal = [math]::Round($tot / 1MB, 1)
    uptime = [int]((Get-Date) - $os.LastBootUpTime).TotalSeconds
  }
}

# ---------------------------------------------------------------------------
# Diagnostic des plantages (journaux Windows, 30 derniers jours)
# ---------------------------------------------------------------------------
$BugNames = @{
  '0x0000000a' = @('IRQL_NOT_LESS_OR_EQUAL', 'Souvent un pilote défaillant : mets à jour les pilotes réseau, audio et GPU.')
  '0x000000d1' = @('DRIVER_IRQL_NOT_LESS_OR_EQUAL', 'Pilote fautif, très souvent réseau ou Wi-Fi : mets-le à jour.')
  '0x00000050' = @('PAGE_FAULT_IN_NONPAGED_AREA', 'RAM ou pilote : lance un test mémoire (mdsched.exe).')
  '0x0000001a' = @('MEMORY_MANAGEMENT', "RAM probable : désactive l'XMP/EXPO et lance un test mémoire.")
  '0x0000003b' = @('SYSTEM_SERVICE_EXCEPTION', 'Pilote ou logiciel bas niveau (antivirus, anti-cheat, logiciel RGB).')
  '0x0000007e' = @('SYSTEM_THREAD_EXCEPTION_NOT_HANDLED', 'Pilote en cause, souvent le GPU : réinstalle le pilote graphique proprement.')
  '0x0000007f' = @('UNEXPECTED_KERNEL_MODE_TRAP', 'Matériel instable (overclock, RAM) ou pilote.')
  '0x00000124' = @('WHEA_UNCORRECTABLE_ERROR', 'Erreur matérielle : overclock, undervolt, températures ou alimentation.')
  '0x00000101' = @('CLOCK_WATCHDOG_TIMEOUT', "CPU instable : retire l'overclock ou l'undervolt, mets le BIOS à jour.")
  '0x00000133' = @('DPC_WATCHDOG_VIOLATION', 'Pilote de stockage ou firmware SSD : mets à jour le chipset et le SSD.')
  '0x00000116' = @('VIDEO_TDR_FAILURE', 'Carte graphique : pilote, overclock GPU ou températures.')
  '0x00000117' = @('VIDEO_TDR_TIMEOUT_DETECTED', 'Carte graphique qui ne répond plus : pilote ou overclock GPU.')
  '0x000000ef' = @('CRITICAL_PROCESS_DIED', 'Fichiers système abîmés : lance sfc /scannow puis DISM /RestoreHealth.')
  '0x00000139' = @('KERNEL_SECURITY_CHECK_FAILURE', 'Pilote incompatible ou RAM : mets à jour les pilotes, teste la RAM.')
  '0x0000009f' = @('DRIVER_POWER_STATE_FAILURE', 'Pilote qui gère mal la veille : mets à jour les pilotes, coupe le démarrage rapide.')
  '0x000000c2' = @('BAD_POOL_CALLER', 'Pilote fautif : regarde les pilotes installés récemment.')
  '0x00000019' = @('BAD_POOL_HEADER', 'Pilote ou RAM.')
}

# ===========================================================================
# ANALYSE DES FICHIERS D'ÉCRAN BLEU (minidump) : quel pilote a planté ?
# ===========================================================================
$KnownDrivers = @{
  'nvlddmkm.sys' = 'Pilote graphique NVIDIA'; 'amdkmdag.sys' = 'Pilote graphique AMD'; 'atikmdag.sys' = 'Pilote graphique AMD'; 'atikmpag.sys' = 'Pilote graphique AMD'
  'igdkmd64.sys' = 'Pilote graphique Intel'; 'igdkmdn64.sys' = 'Pilote graphique Intel'; 'dxgkrnl.sys' = 'Noyau graphique de Windows (souvent déclenché par le pilote graphique)'; 'dxgmms2.sys' = 'Gestion mémoire graphique de Windows (souvent le pilote graphique)'
  'rt640x64.sys' = 'Carte réseau Realtek'; 'rtwlane.sys' = 'Wi-Fi Realtek'; 'netwtw10.sys' = 'Wi-Fi Intel'; 'netwtw14.sys' = 'Wi-Fi Intel'; 'e1d68x64.sys' = 'Carte réseau Intel'
  'ndis.sys' = 'Pile réseau de Windows (souvent un pilote réseau ou un VPN)'; 'tcpip.sys' = 'Pile réseau de Windows (souvent un pilote réseau, VPN ou antivirus)'
  'stornvme.sys' = 'Pilote SSD NVMe de Windows'; 'storahci.sys' = 'Pilote disques SATA de Windows'; 'iastora.sys' = 'Pilote stockage Intel RST'; 'amdsata.sys' = 'Pilote SATA AMD'
  'volsnap.sys' = 'Copies de volume (points de restauration)'; 'fltmgr.sys' = 'Filtres de fichiers de Windows (souvent un antivirus ou un logiciel de sauvegarde)'
  'amdppm.sys' = 'Gestion d''énergie du processeur AMD'; 'amdpsp.sys' = 'Processeur de sécurité AMD (PSP)'; 'amdfendr.sys' = 'Pilote AMD'; 'amdi2c.sys' = 'Pilote I2C AMD'
  'ntoskrnl.exe' = 'Noyau de Windows (le vrai coupable est souvent un pilote ou la RAM)'; 'hal.dll' = 'Couche matérielle de Windows (souvent matériel ou BIOS)'
  'win32kfull.sys' = 'Affichage de Windows'; 'win32kbase.sys' = 'Affichage de Windows'; 'usbxhci.sys' = 'Contrôleur USB'; 'hidclass.sys' = 'Périphériques USB (souris, clavier, casque)'
  'vgk.sys' = 'Anti-cheat Riot Vanguard'; 'easyanticheat.sys' = 'Anti-cheat EasyAntiCheat'; 'easyanticheat_eos.sys' = 'Anti-cheat EasyAntiCheat'; 'beservice.sys' = 'Anti-cheat BattlEye'
}

function Get-DumpDriver([string]$path) {
  try { $b = [IO.File]::ReadAllBytes($path) } catch { return $null }
  if ($b.Length -lt 0x3000 -or [Text.Encoding]::ASCII.GetString($b, 0, 8) -ne 'PAGEDU64') { return $null }
  $u32 = { param($o) [BitConverter]::ToUInt32($b, $o) }
  $u64 = { param($o) [BitConverter]::ToUInt64($b, $o) }
  $code = & $u32 0x38
  $p = @((& $u64 0x40), (& $u64 0x48), (& $u64 0x50), (& $u64 0x58))
  $kmin = [uint64]::Parse('FFFF800000000000', 'HexNumber')
  # Adresses candidates : l'adresse fautive selon le code, puis tous les paramètres qui ressemblent à une adresse noyau
  $cand = New-Object System.Collections.Generic.List[uint64]
  switch ($code) { 0x7E { $cand.Add($p[1]) } 0x1E { $cand.Add($p[1]) } 0x8E { $cand.Add($p[1]) } 0x50 { $cand.Add($p[2]) } 0xD1 { $cand.Add($p[3]) } 0x0A { $cand.Add($p[3]) } 0x3B { $cand.Add($p[1]) } }
  try { $cand.Add((& $u64 0xF10)) } catch {}
  foreach ($x in $p) { if ($x -ge $kmin) { $cand.Add($x) } }
  # Liste des pilotes (vidage « triage ») : on retrouve la taille des entrées en validant la structure
  $t = 0x2000
  $drvOff = & $u32 ($t + 0x30); $drvCnt = & $u32 ($t + 0x34); $spOff = & $u32 ($t + 0x38); $spSize = & $u32 ($t + 0x3C)
  $drivers = $null
  if ($drvCnt -gt 0 -and $drvCnt -lt 1000 -and $drvOff -lt $b.Length -and $spOff -lt $b.Length) {
    foreach ($stride in 0x98, 0xA0, 0xA8, 0xB0, 0xB8, 0xC0, 0x90, 0xC8, 0xD0, 0x88, 0x80) {
      $ok = $true; $list = New-Object System.Collections.Generic.List[object]
      for ($i = 0; $i -lt $drvCnt; $i++) {
        $e = $drvOff + $i * $stride
        if ($e + 8 + 0x48 -gt $b.Length) { $ok = $false; break }
        $no = & $u32 $e; $base = & $u64 ($e + 8 + 0x30); $size = & $u32 ($e + 8 + 0x40)
        if ($no -lt $spOff -or $no -ge $spOff + $spSize -or $base -lt $kmin -or $size -eq 0 -or $size -gt 0x20000000) { $ok = $false; break }
        $len = & $u32 $no
        if ($len -eq 0 -or $len -gt 260 -or $no + 4 + $len * 2 -gt $b.Length) { $ok = $false; break }
        $list.Add([pscustomobject]@{ name = [Text.Encoding]::Unicode.GetString($b, $no + 4, $len * 2); base = $base; size = [uint64]$size })
      }
      if ($ok) { $drivers = $list; break }
    }
  }
  $hit = $null; $addr = $null
  if ($drivers) {
    foreach ($a in $cand) { $d = $drivers | Where-Object { $a -ge $_.base -and $a -lt ($_.base + $_.size) } | Select-Object -First 1; if ($d) { $hit = $d.name; $addr = $a; break } }
  }
  $info = ''; $company = ''
  if ($hit) {
    $k = $hit.ToLower(); if ($KnownDrivers.ContainsKey($k)) { $info = $KnownDrivers[$k] }
    foreach ($dir in "$env:SystemRoot\System32\drivers", "$env:SystemRoot\System32") {
      $f = Join-Path $dir $hit
      if (Test-Path $f) { $vi = (Get-Item $f).VersionInfo; $company = "$($vi.CompanyName)".Trim(); if (-not $info) { $info = "$($vi.FileDescription)".Trim() }; break }
    }
  }
  return [ordered]@{ code = ('0x{0:X8}' -f $code); driver = $hit; info = $info; company = $company; parsed = [bool]$drivers; drivers = $(if ($drivers) { $drivers.Count } else { 0 }) }
}

function Export-Support {
  $dest = Join-Path ([Environment]::GetFolderPath('Desktop')) 'M2L support'
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $n = 0
  foreach ($f in @(Get-ChildItem "$env:SystemRoot\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 5)) {
    Copy-Item $f.FullName -Destination $dest -Force; $n++
  }
  $rep = New-Object System.Collections.Generic.List[string]
  $rep.Add("M2L Opti — rapport de support — $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
  $rep.Add("Windows : $((Get-CimInstance Win32_OperatingSystem).Caption) $((Get-CimInstance Win32_OperatingSystem).BuildNumber)")
  $rep.Add("CPU : $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)")
  $rep.Add("GPU : $((Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) ($($_.DriverVersion))" }) -join ' / ')")
  $rep.Add(''); $rep.Add('== Écrans bleus (30 jours) ==')
  foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1001; StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' })) {
    $line = "$($e.TimeCreated.ToString('dd/MM HH:mm'))  $(($e.Message -replace '\s+', ' '))"
    if ($e.Message -match '([A-Z]:\\[^ ]+\.dmp)') { $dd = Get-DumpDriver $Matches[1]; if ($dd -and $dd.driver) { $line += "  => PILOTE : $($dd.driver) ($($dd.info); $($dd.company))" } }
    $rep.Add($line)
  }
  $rep.Add(''); $rep.Add('== Pilotes et mises à jour installés (30 jours) ==')
  foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WindowsUpdateClient'; Id = 19; StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue)) { $rep.Add("$($e.TimeCreated.ToString('dd/MM HH:mm'))  $($e.Properties[0].Value)") }
  $rep.Add(''); $rep.Add('== Journal M2L ==')
  if (Test-Path $LogFile) { foreach ($l in @(Get-Content $LogFile -Tail 60 -Encoding UTF8)) { $rep.Add($l) } }
  Set-Content -Path (Join-Path $dest 'rapport.txt') -Value $rep -Encoding UTF8
  return @{ ok = $true; lines = @("Exporté dans $dest : $n fichier(s) d'écran bleu + rapport.txt"); path = $dest }
}

function Get-Diag {
  if ($Demo) {
    $n = Get-Date
    $items = @(
      [ordered]@{ t = $n.AddHours(-5).ToString('o');  type = 'app';  title = 'Crash : game.exe'; detail = 'Module : nvwgf2umx.dll'; hint = "L'appli a planté. Si ça se répète, mets à jour l'appli et le pilote concerné." }
      [ordered]@{ t = $n.AddDays(-2).ToString('o');   type = 'gpu';  title = 'Pilote graphique relancé (TDR)'; detail = 'nvlddmkm a cessé de répondre'; hint = 'Pilote GPU ou overclock instable. Réinstalle le pilote proprement si ça se répète.' }
      [ordered]@{ t = $n.AddDays(-4).ToString('o');   type = 'bsod'; title = 'Écran bleu — DPC_WATCHDOG_VIOLATION'; detail = '0x00000133'; hint = $BugNames['0x00000133'][1] }
      [ordered]@{ t = $n.AddDays(-4).ToString('o');   type = 'shutdown'; title = 'Arrêt brutal'; detail = "Le PC ne s'est pas éteint proprement"; hint = 'Coupure de courant, bouton maintenu, ou plantage matériel (alim, températures).' }
      [ordered]@{ t = $n.AddDays(-9).ToString('o');   type = 'app';  title = 'Gel : Discord.exe'; detail = "L'appli a cessé de répondre"; hint = "Ferme-la et mets-la à jour." }
    )
    return [ordered]@{ days = 30; score = 62; dumps = 1; counts = [ordered]@{ bsod = 1; shutdown = 1; hw = 0; gpu = 1; app = 2 }
      topApps = @([ordered]@{ name = 'game.exe'; n = 1 }, [ordered]@{ name = 'Discord.exe'; n = 1 }); items = $items; demo = $true }
  }
  $since = (Get-Date).AddDays(-30)
  $items = New-Object System.Collections.Generic.List[object]
  $q = { param($h, $max) try { @(Get-WinEvent -FilterHashtable $h -MaxEvents $max -ErrorAction Stop) } catch { @() } }

  foreach ($e in (& $q @{ LogName = 'System'; Id = 1001; StartTime = $since } 60)) {
    if ($e.ProviderName -notmatch 'WER-SystemErrorReporting|BugCheck') { continue }
    $code = ''; if ($e.Message -match '0x[0-9a-fA-F]{8}') { $code = $Matches[0].ToLower() }
    $bn = $BugNames[$code]
    $drv = $null; if ($e.Message -match '([A-Z]:\\[^ ]+\.dmp)') { $drv = Get-DumpDriver $Matches[1] }
    $det = $code; $hint = $(if ($bn) { $bn[1] } else { 'Note le code et garde le fichier de C:\Windows\Minidump pour une analyse.' })
    if ($drv -and $drv.driver) {
      $det = "$code · pilote en cause : $($drv.driver)" + $(if ($drv.info) { " ($($drv.info))" } else { '' }) + $(if ($drv.company) { " — $($drv.company)" } else { '' })
      $hint = "Le plantage vient de $($drv.driver). Mets à jour ou réinstalle ce pilote depuis le site de son fabricant" + $(if ($drv.company) { " ($($drv.company))" } else { '' }) + ", ou reviens à un point de restauration d'avant son installation."
    }
    $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'bsod'
      title = $(if ($bn) { "Écran bleu — $($bn[0])" } else { "Écran bleu $code" }); detail = $det; driver = $(if ($drv) { $drv.driver } else { $null })
      hint = $hint })
  }
  foreach ($e in (& $q @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since } 60)) {
    $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'shutdown'; title = 'Arrêt brutal'; detail = "Le PC ne s'est pas éteint proprement"
      hint = 'Coupure de courant, bouton maintenu, ou plantage matériel (alim, températures).' })
  }
  foreach ($e in (& $q @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $since } 40)) {
    $first = (($e.Message -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
    $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'hw'; title = 'Erreur matérielle (WHEA)'; detail = [string]$first
      hint = 'Vérifie les températures, et retire overclock, undervolt ou XMP pour tester.' })
  }
  foreach ($e in (& $q @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101; StartTime = $since } 40)) {
    $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'gpu'; title = 'Pilote graphique relancé (TDR)'; detail = 'Le pilote GPU a cessé de répondre puis a redémarré'
      hint = 'Pilote GPU ou overclock instable. Réinstalle le pilote proprement si ça se répète.' })
  }
  foreach ($e in (& $q @{ LogName = 'Application'; Id = 1000, 1002; StartTime = $since } 120)) {
    if ($e.ProviderName -notin @('Application Error', 'Application Hang')) { continue }
    $app = [string]$e.Properties[0].Value
    if ($e.Id -eq 1000) {
      $mod = ''; try { $mod = [string]$e.Properties[3].Value } catch {}
      $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'app'; title = "Crash : $app"; detail = "Module : $mod"; app = $app
        hint = "L'appli a planté. Si ça se répète, mets à jour l'appli et le pilote concerné." })
    } else {
      $items.Add([ordered]@{ t = $e.TimeCreated.ToString('o'); type = 'app'; title = "Gel : $app"; detail = "L'appli a cessé de répondre"; app = $app
        hint = 'Ferme-la et mets-la à jour.' })
    }
  }

  $sorted = @($items | Sort-Object { $_.t } -Descending)
  $count = { param($ty) @($sorted | Where-Object { $_.type -eq $ty }).Count }
  $c = [ordered]@{ bsod = (& $count 'bsod'); shutdown = (& $count 'shutdown'); hw = (& $count 'hw'); gpu = (& $count 'gpu'); app = (& $count 'app') }
  $top = @($sorted | Where-Object { $_.app } | Group-Object { $_.app } | Sort-Object Count -Descending | Select-Object -First 5 |
          ForEach-Object { [ordered]@{ name = $_.Name; n = $_.Count } })
  $dumps = @(Get-ChildItem "$env:SystemRoot\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue).Count
  $score = 100 - 15 * $c.bsod - 10 * $c.hw - 5 * $c.shutdown - 5 * $c.gpu - [math]::Min(20, $c.app)
  return [ordered]@{ days = 30; score = [math]::Max(0, $score); dumps = $dumps; counts = $c; topApps = $top
    items = @($sorted | Select-Object -First 80); demo = $false }
}

# ---------------------------------------------------------------------------
# Windhawk (personnalisation)
# ---------------------------------------------------------------------------
$script:DemoWindhawk = $false
function Get-Windhawk {
  if ($Demo) { return [ordered]@{ installed = $script:DemoWindhawk; path = $null; winget = $true } }
  $exe = @("$env:ProgramFiles\Windhawk\windhawk.exe", "${env:ProgramFiles(x86)}\Windhawk\windhawk.exe") |
         Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
  return [ordered]@{ installed = [bool]$exe; path = $exe; winget = [bool](Get-Command winget -ErrorAction SilentlyContinue) }
}
function Invoke-Windhawk([string]$action) {
  $w = Get-Windhawk
  if ($action -eq 'open') {
    if ($Demo) { return @{ ok = $true; lines = @('[démo] Windhawk ouvert') } }
    if (-not $w.installed) { return @{ ok = $false; lines = @("Windhawk n'est pas installé.") } }
    Start-Process -FilePath $w.path
    return @{ ok = $true; lines = @('Windhawk ouvert') }
  }
  if ($Demo) { Start-Sleep -Seconds 2; $script:DemoWindhawk = $true; return @{ ok = $true; lines = @('[démo] Windhawk installé (aucune installation réelle)') } }
  if ($w.installed) { return @{ ok = $true; lines = @('Windhawk est déjà installé.') } }
  if (-not $w.winget) { return @{ ok = $false; lines = @("winget est introuvable : installe « Programme d'installation d'application » depuis le Microsoft Store, ou télécharge Windhawk sur windhawk.net.") } }
  $out = & winget install --id RamenSoftware.Windhawk --exact --silent --accept-source-agreements --accept-package-agreements 2>&1
  $lines = @($out | ForEach-Object { "$_".Trim() } | Where-Object { $_ -and $_ -match '[A-Za-zÀ-ÿ]' } | Select-Object -Last 12)
  $ok = (Get-Windhawk).installed
  return @{ ok = $ok; lines = $lines }
}

# ===========================================================================
# Tâches longues en arrière-plan (SFC, DISM, winget, debloat…)
# ===========================================================================
$script:Job = $null
$OemEnc = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
function Test-JobBusy { return ($script:Job -and -not $script:Job.demo -and -not $script:Job.proc.HasExited) -or
  ($script:Job -and $script:Job.demo -and ((Get-Date) - $script:Job.started).TotalSeconds -lt 3) }

function Start-M2LJob([string]$name, [string]$exeLine, [string]$psCode) {
  if (Test-JobBusy) { return $null }
  $id = [guid]::NewGuid().ToString('N').Substring(0, 10)
  if ($Demo) { $script:Job = @{ id = $id; name = $name; demo = $true; started = (Get-Date) }; return $id }
  $log = Join-Path $env:TEMP "m2l_job_$id.log"
  if ($psCode) {
    $ps1 = Join-Path $env:TEMP "m2l_job_$id.ps1"
    Set-Content -Path $ps1 -Value ("`$ProgressPreference='SilentlyContinue'`r`n" + $psCode) -Encoding UTF8
    $exeLine = "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -File `"$ps1`""
  }
  $p = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList "/c `"$exeLine > `"$log`" 2>&1`"" -WindowStyle Hidden -PassThru
  $null = $p.Handle   # nécessaire pour lire ExitCode ensuite
  $script:Job = @{ id = $id; name = $name; proc = $p; log = $log; started = (Get-Date) }
  return $id
}

function Get-M2LJob([string]$id) {
  $j = $script:Job
  if (-not $j -or $j.id -ne $id) { return [ordered]@{ found = $false } }
  $secs = [int]((Get-Date) - $j.started).TotalSeconds
  if ($j.demo) {
    $done = $secs -ge 3
    return [ordered]@{ found = $true; name = $j.name; done = $done; ok = $true; exit = 0; secs = $secs
      tail = @("[démo] $($j.name) — " + $(if ($done) { 'terminé (aucune modification réelle)' } else { 'en cours…' })) }
  }
  $tail = @()
  if (Test-Path $j.log) {
    try {
      $fs = [IO.File]::Open($j.log, 'Open', 'Read', 'ReadWrite')
      $len = [int][Math]::Min($fs.Length, 65536); $len -= $len % 2
      if ($len -gt 0) {
        $null = $fs.Seek(-$len, 'End')
        $buf = New-Object byte[] $len; $null = $fs.Read($buf, 0, $len)
        $z = 0; $n = [Math]::Min($len, 400); for ($i = 0; $i -lt $n; $i++) { if ($buf[$i] -eq 0) { $z++ } }
        $txt = if ($z -gt $n / 4) { [Text.Encoding]::Unicode.GetString($buf) } else { $OemEnc.GetString($buf) }
        $tail = @((($txt -replace "`0", '') -split "[`r`n]+") | ForEach-Object { $_.Trim() } |
                  Where-Object { $_ -and $_ -match '[A-Za-zÀ-ÿ0-9]' } | Select-Object -Last 14)
      }
      $fs.Close()
    } catch {}
  }
  $done = $j.proc.HasExited
  $exit = $null; if ($done) { $exit = $j.proc.ExitCode }
  return [ordered]@{ found = $true; name = $j.name; done = $done; ok = ($done -and $exit -eq 0); exit = $exit; secs = $secs; tail = $tail }
}

# ===========================================================================
# GAME BOOSTER (façon Razer Cortex)
# ===========================================================================
$MemHelper = $false
try {
  Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class M2LMem {
  [StructLayout(LayoutKind.Sequential, Pack = 1)] struct TP { public int Count; public long Luid; public int Attr; }
  [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int cls, ref int info, int len);
  [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr h, uint acc, out IntPtr tok);
  [DllImport("advapi32.dll", SetLastError = true)] static extern bool LookupPrivilegeValue(string sys, string name, out long luid);
  [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr tok, bool dis, ref TP np, int len, IntPtr prev, IntPtr rl);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  static void Enable(string n) { IntPtr t; OpenProcessToken(GetCurrentProcess(), 0x28, out t); TP tp = new TP(); tp.Count = 1; LookupPrivilegeValue(null, n, out tp.Luid); tp.Attr = 2; AdjustTokenPrivileges(t, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero); }
  public static int PurgeStandby() { Enable("SeProfileSingleProcessPrivilege"); int cmd = 4; return NtSetSystemInformation(80, ref cmd, 4); }
}
'@
  $MemHelper = $true
} catch {}

function Get-StandbyMB {
  try {
    $m = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
    return [math]::Round(([double]$m.StandbyCacheCoreBytes + [double]$m.StandbyCacheNormalPriorityBytes + [double]$m.StandbyCacheReserveBytes) / 1MB)
  } catch { return $null }
}

$BoostApps = @(
  @{ id = 'onedrive'; n = 'OneDrive'; d = 'Synchro cloud'; p = @('OneDrive'); def = $true; args = '/background' }
  @{ id = 'teams'; n = 'Microsoft Teams'; d = 'Messagerie pro'; p = @('ms-teams', 'Teams'); def = $true }
  @{ id = 'widgets'; n = 'Widgets'; d = 'Panneau météo / actus'; p = @('Widgets', 'WidgetService'); def = $true }
  @{ id = 'phone'; n = 'Lien avec le téléphone'; d = 'Notifications du téléphone'; p = @('PhoneExperienceHost', 'YourPhone'); def = $true }
  @{ id = 'adobe'; n = 'Adobe Creative Cloud'; d = 'Mises à jour Adobe'; p = @('Creative Cloud', 'CCXProcess', 'CCLibrary', 'AdobeIPCBroker', 'Adobe Desktop Service'); def = $true }
  @{ id = 'gdrive'; n = 'Google Drive'; d = 'Synchro cloud'; p = @('GoogleDriveFS'); def = $true }
  @{ id = 'dropbox'; n = 'Dropbox'; d = 'Synchro cloud'; p = @('Dropbox'); def = $true }
  @{ id = 'skype'; n = 'Skype'; d = 'Messagerie'; p = @('Skype'); def = $true }
  @{ id = 'edge'; n = 'Microsoft Edge'; d = 'Ferme tes onglets Edge'; p = @('msedge'); def = $false }
  @{ id = 'chrome'; n = 'Google Chrome'; d = 'Ferme tes onglets Chrome'; p = @('chrome'); def = $false }
  @{ id = 'firefox'; n = 'Firefox'; d = 'Ferme tes onglets Firefox'; p = @('firefox'); def = $false }
  @{ id = 'spotify'; n = 'Spotify'; d = 'Coupe la musique'; p = @('Spotify'); def = $false }
  @{ id = 'discord'; n = 'Discord'; d = 'Coupe le vocal'; p = @('Discord'); def = $false }
  @{ id = 'epic'; n = 'Epic Games Launcher'; d = "À garder si ton jeu vient d'Epic"; p = @('EpicGamesLauncher'); def = $false }
  @{ id = 'icue'; n = 'Corsair iCUE'; d = 'Coupe les effets RGB'; p = @('iCUE'); def = $false }
)
$BoostSvcs = @(
  @{ id = 'WSearch'; n = 'Indexation de la recherche'; d = 'Arrêtée pendant la session, relancée après'; def = $true }
  @{ id = 'SysMain'; n = 'SysMain (préchargement)'; d = 'Arrêté pendant la session, relancé après'; def = $true }
)
$BoostFile = Join-Path $Data 'boost_state.json'
$script:Boost = $null
if (Test-Path $BoostFile) { try { $script:Boost = Get-Content $BoostFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch {} }
$NoGame = @('explorer', 'msedgewebview2', 'powershell', 'pwsh', 'cmd', 'conhost', 'ApplicationFrameHost', 'SystemSettings', 'TextInputHost', 'ShellExperienceHost', 'StartMenuExperienceHost', 'SearchHost', 'dwm', 'Taskmgr')

function Get-Booster {
  $procs = @(Get-Process -ErrorAction SilentlyContinue)
  $apps = foreach ($a in $BoostApps) {
    $run = @($procs | Where-Object { $a.p -contains $_.ProcessName })
    [ordered]@{ id = $a.id; name = $a.n; desc = $a.d; def = $a.def; running = ($run.Count -gt 0)
      mem = [math]::Round((($run | Measure-Object WorkingSet64 -Sum).Sum) / 1MB) }
  }
  $games = @($procs | Where-Object { $_.MainWindowHandle -ne 0 -and $_.WorkingSet64 -gt 250MB -and $NoGame -notcontains $_.ProcessName -and
                                     ($BoostApps | ForEach-Object { $_.p }) -notcontains $_.ProcessName } |
             Sort-Object WorkingSet64 -Descending | Select-Object -First 8 |
             ForEach-Object { [ordered]@{ pid = $_.Id; name = $_.ProcessName; title = $_.MainWindowTitle; mem = [math]::Round($_.WorkingSet64 / 1MB)
                                          prio = "$($_.PriorityClass)" } })
  if ($Demo -and -not $games.Count) { $games = @([ordered]@{ pid = 4242; name = 'RobloxPlayerBeta'; title = 'Roblox'; mem = 1450; prio = 'Normal' }) }
  if ($Demo) { foreach ($a in $apps) { if (@('onedrive', 'teams', 'widgets', 'discord', 'spotify', 'chrome') -contains $a.id) { $a.running = $true; $a.mem = Get-Random -Minimum 80 -Maximum 600 } } }
  return [ordered]@{ active = [bool]($script:Boost -and $script:Boost.active); session = $script:Boost; apps = @($apps); games = $games
    services = @($BoostSvcs | ForEach-Object { [ordered]@{ id = $_.id; name = $_.n; desc = $_.d; def = $_.def } })
    standby = $(if ($Demo) { 3120 } else { Get-StandbyMB }); purge = ($MemHelper -or $Demo) }
}

function Invoke-Purge {
  if ($Demo) { return @('[démo] Mémoire en attente libérée : 3120 Mo -> 210 Mo') }
  if (-not $MemHelper) { return @('Libération de la RAM indisponible sur ce PC.') }
  $before = Get-StandbyMB
  $r = [M2LMem]::PurgeStandby()
  $after = Get-StandbyMB
  if ($r -eq 0) { return @("Mémoire en attente libérée : $before Mo -> $after Mo") }
  return @("Échec de la libération (code $r).")
}

function Start-Boost($body) {
  if ($script:Boost -and $script:Boost.active) { return @{ ok = $false; lines = @('Le boost est déjà actif.') } }
  $lines = New-Object System.Collections.Generic.List[string]
  $sess = [ordered]@{ active = $true; started = (Get-Date).ToString('HH:mm'); killed = @(); services = @(); prevScheme = $null; game = $null }
  $want = @($body.apps)
  foreach ($a in $BoostApps) {
    if ($want -notcontains $a.id) { continue }
    $run = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $a.p -contains $_.ProcessName })
    if (-not $run.Count) { continue }
    $path = ($run | Where-Object { $_.Path } | Select-Object -First 1).Path
    if (-not $Demo) { $run | Stop-Process -Force -ErrorAction SilentlyContinue }
    $sess.killed += [ordered]@{ id = $a.id; name = $a.n; path = $path; args = $a.args }
    $lines.Add("Fermé : $($a.n)")
  }
  foreach ($s in $BoostSvcs) {
    if (@($body.services) -notcontains $s.id) { continue }
    $svc = Get-Service $s.id -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') {
      if (-not $Demo) { Stop-Service $s.id -Force -ErrorAction SilentlyContinue }
      $sess.services += $s.id; $lines.Add("Service en pause : $($s.n)")
    }
  }
  if ($body.power) {
    if (-not $Demo) {
      $cur = (powercfg /getactivescheme) -join ' '
      if ($cur -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { $sess.prevScheme = $Matches[1] }
      $g = '4d324c00-b0ff-4e00-9000-0000000000a1'
      if (-not (powercfg /list | Select-String $g)) { powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $g | Out-Null }
      powercfg -setactive $g
    }
    $lines.Add('Plan d''alimentation : Performances optimales')
  }
  if ($body.game) {
    $gp = Get-Process -Id ([int]$body.game) -ErrorAction SilentlyContinue
    if ($gp -or $Demo) {
      if (-not $Demo) { try { $gp.PriorityClass = 'High' } catch {} }
      $gname = $(if ($gp) { $gp.ProcessName } else { 'RobloxPlayerBeta' })
      $sess.game = $gname; $lines.Add("Priorité haute : $gname")
    }
  }
  if ($body.purge) { foreach ($l in (Invoke-Purge)) { $lines.Add($l) } }
  $script:Boost = $sess
  try { ConvertTo-Json -InputObject $sess -Depth 5 | Set-Content $BoostFile -Encoding UTF8 } catch {}
  return @{ ok = $true; lines = $lines.ToArray() }
}

function Stop-Boost($relaunch) {
  $s = $script:Boost
  if (-not $s -or -not $s.active) { return @{ ok = $true; lines = @("Aucun boost actif.") } }
  $lines = New-Object System.Collections.Generic.List[string]
  if ($s.prevScheme -and -not $Demo) { powercfg -setactive $s.prevScheme; $lines.Add('Plan d''alimentation restauré') }
  elseif ($s.prevScheme -eq $null -and $Demo) { $lines.Add('Plan d''alimentation restauré') }
  foreach ($id in @($s.services)) { if (-not $Demo) { Start-Service $id -ErrorAction SilentlyContinue }; $lines.Add("Service relancé : $id") }
  if ($relaunch) {
    foreach ($k in @($s.killed)) {
      if ($k.path -and -not $Demo) {
        try { if ($k.args) { Start-Process -FilePath $k.path -ArgumentList $k.args } else { Start-Process -FilePath $k.path } } catch {}
      }
      $lines.Add("Relancé : $($k.name)")
    }
  }
  $script:Boost = $null
  Remove-Item $BoostFile -ErrorAction SilentlyContinue
  return @{ ok = $true; lines = $lines.ToArray() }
}

# ===========================================================================
# NETTOYAGE + DÉMARRAGE (façon CCleaner / Ashampoo)
# ===========================================================================
function Get-ChromiumCache([string]$base) {
  if (-not (Test-Path $base)) { return @() }
  return @(Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    "$($_.FullName)\Cache", "$($_.FullName)\Code Cache", "$($_.FullName)\GPUCache" })
}
$CleanCats = @(
  @{ id = 'usertemp'; n = 'Fichiers temporaires (toi)'; def = $true; paths = { @($env:TEMP) } }
  @{ id = 'wintemp'; n = 'Fichiers temporaires (Windows)'; def = $true; paths = { @("$env:SystemRoot\Temp") } }
  @{ id = 'wu'; n = 'Cache Windows Update'; def = $true; svc = $true; note = 'Mises à jour déjà installées'; paths = { @("$env:SystemRoot\SoftwareDistribution\Download") } }
  @{ id = 'wer'; n = "Rapports d'erreurs Windows"; def = $true; paths = { @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue") } }
  @{ id = 'thumbs'; n = 'Miniatures'; def = $false; note = "L'Explorateur les recrée au fur et à mesure"; files = $true
     paths = { @(Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter 'thumbcache_*.db' -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) } }
  @{ id = 'chrome'; n = 'Cache Chrome'; def = $true; proc = 'chrome'; paths = { Get-ChromiumCache "$env:LOCALAPPDATA\Google\Chrome\User Data" } }
  @{ id = 'edge'; n = 'Cache Edge'; def = $true; proc = 'msedge'; paths = { Get-ChromiumCache "$env:LOCALAPPDATA\Microsoft\Edge\User Data" } }
  @{ id = 'brave'; n = 'Cache Brave'; def = $true; proc = 'brave'; paths = { Get-ChromiumCache "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data" } }
  @{ id = 'firefox'; n = 'Cache Firefox'; def = $true; proc = 'firefox'
     paths = { @(Get-ChildItem "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue | ForEach-Object { "$($_.FullName)\cache2" }) } }
  @{ id = 'discord'; n = 'Cache Discord'; def = $true; proc = 'Discord'; paths = { @("$env:APPDATA\discord\Cache", "$env:APPDATA\discord\Code Cache", "$env:APPDATA\discord\GPUCache") } }
  @{ id = 'dx'; n = 'Cache shaders DirectX'; def = $false; note = 'Saccades au prochain lancement des jeux, le temps de recompiler'; paths = { @("$env:LOCALAPPDATA\D3DSCache") } }
  @{ id = 'nv'; n = 'Cache shaders NVIDIA'; def = $false; note = 'Saccades au prochain lancement des jeux, le temps de recompiler'
     paths = { @("$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache") } }
  @{ id = 'recycle'; n = 'Corbeille'; def = $false; note = 'Suppression définitive'; paths = { @() } }
)
function Get-SizeMB([string[]]$paths) {
  $t = 0.0
  foreach ($p in $paths) {
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { continue }
    $it = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    if ($it -and -not $it.PSIsContainer) { $t += $it.Length; continue }
    $t += [double](Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
  }
  return [math]::Round($t / 1MB, 1)
}
function Get-RecycleMB { try { $s = 0.0; (New-Object -ComObject Shell.Application).Namespace(10).Items() | ForEach-Object { $s += [double]$_.ExtendedProperty('Size') }; return [math]::Round($s / 1MB, 1) } catch { return 0 } }

function Get-CleanScan {
  $out = foreach ($c in $CleanCats) {
    $mb = if ($Demo) { [math]::Round((Get-Random -Minimum 5 -Maximum 1800) + (Get-Random) / [int]::MaxValue, 1) }
          elseif ($c.id -eq 'recycle') { Get-RecycleMB } else { Get-SizeMB (& $c.paths) }
    $open = $false; if ($c.proc) { $open = [bool](Get-Process -Name $c.proc -ErrorAction SilentlyContinue) }
    [ordered]@{ id = $c.id; name = $c.n; def = $c.def; mb = $mb; note = $c.note; open = $open }
  }
  return @($out)
}

function Invoke-Clean($ids) {
  $lines = New-Object System.Collections.Generic.List[string]; $total = 0.0
  foreach ($c in $CleanCats) {
    if (@($ids) -notcontains $c.id) { continue }
    if ($Demo) { $f = Get-Random -Minimum 20 -Maximum 900; $total += $f; $lines.Add("[démo] $($c.n) : $f Mo"); continue }
    if ($c.id -eq 'recycle') { $b = Get-RecycleMB; Clear-RecycleBin -Force -ErrorAction SilentlyContinue; $total += $b; $lines.Add("$($c.n) : $b Mo"); continue }
    $paths = & $c.paths
    if ($c.svc) { Stop-Service wuauserv, bits -Force -ErrorAction SilentlyContinue }
    $before = Get-SizeMB $paths
    foreach ($p in $paths) {
      if (-not (Test-Path -LiteralPath $p)) { continue }
      if ($c.files) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
      else { Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($c.svc) { Start-Service wuauserv, bits -ErrorAction SilentlyContinue }
    $freed = [math]::Max(0, $before - (Get-SizeMB $paths)); $total += $freed
    $lines.Add(("{0} : {1:N1} Mo libérés" -f $c.n, $freed))
  }
  $lines.Add(("Total : {0:N1} Mo libérés" -f $total))
  return @{ ok = $true; lines = $lines.ToArray(); total = [math]::Round($total, 1) }
}

# --- Programmes au démarrage (même mécanisme que le Gestionnaire des tâches) ---
$StartupSrc = @(
  @{ scope = 'HKCU'; kind = 'run'; key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
  @{ scope = 'HKLM'; kind = 'run'; key = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
  @{ scope = 'HKLM32'; kind = 'run'; key = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
  @{ scope = 'HKCU'; kind = 'folder'; key = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"; ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
  @{ scope = 'HKLM'; kind = 'folder'; key = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp"; ap = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
)
function Test-Approved([string]$ap, [string]$name) {
  try { $v = (Get-ItemProperty -Path $ap -Name $name -ErrorAction Stop).$name; if ($v -is [byte[]] -and $v.Length) { return ($v[0] % 2) -eq 0 } } catch {}
  return $true
}
function Get-ExeFromCmd([string]$cmd) {
  if ($cmd -match '^\s*"([^"]+)"') { return $Matches[1] }
  if ($cmd -match '^\s*(.+?\.exe)') { return $Matches[1] }
  return $null
}
function Get-Startup {
  if ($Demo) {
    return @(
      [ordered]@{ scope = 'HKCU'; kind = 'run'; name = 'Discord'; cmd = 'Update.exe --processStart Discord.exe'; pub = 'Discord Inc.'; on = $true }
      [ordered]@{ scope = 'HKCU'; kind = 'run'; name = 'Spotify'; cmd = 'Spotify.exe /minimized'; pub = 'Spotify AB'; on = $true }
      [ordered]@{ scope = 'HKCU'; kind = 'run'; name = 'OneDrive'; cmd = 'OneDrive.exe /background'; pub = 'Microsoft Corporation'; on = $true }
      [ordered]@{ scope = 'HKLM'; kind = 'run'; name = 'SecurityHealth'; cmd = 'SecurityHealthSystray.exe'; pub = 'Microsoft Corporation'; on = $true }
      [ordered]@{ scope = 'HKCU'; kind = 'run'; name = 'EpicGamesLauncher'; cmd = 'EpicGamesLauncher.exe -silent'; pub = 'Epic Games, Inc.'; on = $false }
      [ordered]@{ scope = 'HKLM32'; kind = 'run'; name = 'Steam'; cmd = 'steam.exe -silent'; pub = 'Valve'; on = $true })
  }
  $list = New-Object System.Collections.Generic.List[object]
  foreach ($s in $StartupSrc) {
    if ($s.kind -eq 'run') {
      $props = Get-ItemProperty -Path $s.key -ErrorAction SilentlyContinue
      if (-not $props) { continue }
      foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -like 'PS*') { continue }
        $cmd = [string]$p.Value; $pub = ''
        try { $exe = Get-ExeFromCmd ([Environment]::ExpandEnvironmentVariables($cmd)); if ($exe -and (Test-Path $exe)) { $pub = (Get-Item $exe).VersionInfo.CompanyName } } catch {}
        $list.Add([ordered]@{ scope = $s.scope; kind = 'run'; name = $p.Name; cmd = $cmd; pub = [string]$pub; on = (Test-Approved $s.ap $p.Name) })
      }
    } else {
      foreach ($f in @(Get-ChildItem -Path $s.key -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
        $list.Add([ordered]@{ scope = $s.scope; kind = 'folder'; name = $f.Name; cmd = $f.FullName; pub = ''; on = (Test-Approved $s.ap $f.Name) })
      }
    }
  }
  return @($list.ToArray())
}
function Set-Startup($scope, $kind, $name, [bool]$on) {
  $s = $StartupSrc | Where-Object { $_.scope -eq $scope -and $_.kind -eq $kind } | Select-Object -First 1
  if (-not $s) { return $false }
  if ($Demo) { return $true }
  if (-not (Test-Path $s.ap)) { New-Item -Path $s.ap -Force | Out-Null }
  $val = [byte[]](0,0,0,0,0,0,0,0,0,0,0,0)
  if ($on) { $val[0] = 2 } else { $val[0] = 3; $ft = [BitConverter]::GetBytes((Get-Date).ToFileTime()); [Array]::Copy($ft, 0, $val, 4, 8) }
  New-ItemProperty -Path $s.ap -Name $name -Value $val -PropertyType Binary -Force | Out-Null
  return $true
}

# ===========================================================================
# APPLIS (winget) + DEBLOAT (façon WinUtil)
# ===========================================================================
$AppCatalog = @(
  @{ id = 'Mozilla.Firefox'; n = 'Firefox'; c = 'Navigateurs' }, @{ id = 'Brave.Brave'; n = 'Brave'; c = 'Navigateurs' }, @{ id = 'Google.Chrome'; n = 'Chrome'; c = 'Navigateurs' }
  @{ id = 'Valve.Steam'; n = 'Steam'; c = 'Jeux' }, @{ id = 'EpicGames.EpicGamesLauncher'; n = 'Epic Games'; c = 'Jeux' }, @{ id = 'Discord.Discord'; n = 'Discord'; c = 'Jeux' }
  @{ id = 'Guru3D.Afterburner'; n = 'MSI Afterburner'; c = 'Matériel' }, @{ id = 'REALiX.HWiNFO'; n = 'HWiNFO'; c = 'Matériel' }
  @{ id = 'CPUID.CPU-Z'; n = 'CPU-Z'; c = 'Matériel' }, @{ id = 'CrystalDewWorld.CrystalDiskInfo'; n = 'CrystalDiskInfo'; c = 'Matériel' }
  @{ id = '7zip.7zip'; n = '7-Zip'; c = 'Utilitaires' }, @{ id = 'VideoLAN.VLC'; n = 'VLC'; c = 'Utilitaires' }, @{ id = 'Notepad++.Notepad++'; n = 'Notepad++'; c = 'Utilitaires' }
  @{ id = 'voidtools.Everything'; n = 'Everything'; c = 'Utilitaires' }, @{ id = 'Microsoft.PowerToys'; n = 'PowerToys'; c = 'Utilitaires' }, @{ id = 'ShareX.ShareX'; n = 'ShareX'; c = 'Utilitaires' }
  @{ id = 'Microsoft.VisualStudioCode'; n = 'VS Code'; c = 'Dev' }, @{ id = 'Git.Git'; n = 'Git'; c = 'Dev' }, @{ id = 'Python.Python.3.12'; n = 'Python 3.12'; c = 'Dev' }
)
function Get-Apps {
  $installed = @()
  if ($Demo) { $installed = @('Valve.Steam', 'Discord.Discord', 'Google.Chrome') }
  elseif (Get-Command winget -ErrorAction SilentlyContinue) {
    $tmp = Join-Path $env:TEMP ("m2l_winget_" + [guid]::NewGuid().ToString('N') + '.json')
    try {
      & winget export -o $tmp --accept-source-agreements 2>&1 | Out-Null
      if (Test-Path $tmp) {
        $j = Get-Content $tmp -Raw | ConvertFrom-Json
        $installed = @($j.Sources | ForEach-Object { $_.Packages } | ForEach-Object { $_.PackageIdentifier })
      }
    } catch {}
    Remove-Item $tmp -ErrorAction SilentlyContinue
  }
  $cat = foreach ($a in $AppCatalog) { [ordered]@{ id = $a.id; name = $a.n; cat = $a.c; installed = ($installed -contains $a.id) } }
  return [ordered]@{ winget = ($Demo -or [bool](Get-Command winget -ErrorAction SilentlyContinue)); apps = @($cat) }
}

$Bloat = @(
  @{ p = 'Microsoft.BingNews'; n = 'Actualités'; def = $true }, @{ p = 'Microsoft.BingWeather'; n = 'Météo'; def = $false }
  @{ p = 'Microsoft.GetHelp'; n = "Obtenir de l'aide"; def = $true }, @{ p = 'Microsoft.Getstarted'; n = 'Astuces'; def = $true }
  @{ p = 'Microsoft.MicrosoftSolitaireCollection'; n = 'Solitaire Collection'; def = $true }, @{ p = 'Microsoft.People'; n = 'Contacts'; def = $true }
  @{ p = 'Microsoft.WindowsFeedbackHub'; n = 'Hub de commentaires'; def = $true }, @{ p = 'Microsoft.ZuneVideo'; n = 'Films et TV'; def = $true }
  @{ p = 'Microsoft.MicrosoftOfficeHub'; n = 'Microsoft 365 (pub Office)'; def = $true }, @{ p = 'Clipchamp.Clipchamp'; n = 'Clipchamp'; def = $true }
  @{ p = 'Microsoft.PowerAutomateDesktop'; n = 'Power Automate'; def = $true }, @{ p = 'MicrosoftTeams'; n = 'Teams (perso)'; def = $true }
  @{ p = 'Microsoft.549981C3F5F10'; n = 'Cortana'; def = $true }, @{ p = 'Microsoft.WindowsMaps'; n = 'Cartes'; def = $true }
  @{ p = 'Microsoft.MixedReality.Portal'; n = 'Réalité mixte'; def = $true }, @{ p = 'Microsoft.SkypeApp'; n = 'Skype'; def = $true }
  @{ p = 'Microsoft.Todos'; n = 'Microsoft To Do'; def = $false }, @{ p = 'Microsoft.YourPhone'; n = 'Lien avec le téléphone'; def = $false }
  @{ p = 'Microsoft.OutlookForWindows'; n = 'Nouvel Outlook'; def = $false }, @{ p = '*Disney*'; n = 'Disney+'; def = $true }
  @{ p = '*TikTok*'; n = 'TikTok'; def = $true }, @{ p = '*Instagram*'; n = 'Instagram'; def = $true }, @{ p = '*Facebook*'; n = 'Facebook'; def = $true }
  @{ p = '*CandyCrush*'; n = 'Candy Crush'; def = $true }, @{ p = 'SpotifyAB.SpotifyMusic'; n = 'Spotify (Store)'; def = $false }
  @{ p = 'Microsoft.GamingApp'; n = 'Xbox (garde-la pour le Game Pass)'; def = $false }
)
function Get-Debloat {
  $all = @()
  if (-not $Demo) { $all = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) }
  else { $all = @('Microsoft.BingNews', 'Microsoft.GetHelp', 'Microsoft.Getstarted', 'Clipchamp.Clipchamp', 'Microsoft.GamingApp', 'Microsoft.YourPhone', 'Microsoft.BingWeather', 'Disney.37853FC22B2CE') }
  $out = for ($i = 0; $i -lt $Bloat.Count; $i++) {
    $b = $Bloat[$i]; $present = [bool]($all | Where-Object { $_ -like $b.p } | Select-Object -First 1)
    if ($present) { [ordered]@{ idx = $i; name = $b.n; pkg = $b.p; def = $b.def } }
  }
  return @($out)
}
function Start-Debloat($idxs) {
  $pats = @(@($idxs) | ForEach-Object { [int]$_ } | Where-Object { $_ -ge 0 -and $_ -lt $Bloat.Count } | ForEach-Object { $Bloat[$_].p })
  if (-not $pats.Count) { return $null }
  $list = ($pats | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ','
  $code = @"
`$prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
foreach (`$p in @($list)) {
  `$pk = @(Get-AppxPackage -AllUsers -Name `$p -ErrorAction SilentlyContinue)
  foreach (`$x in `$pk) { try { Remove-AppxPackage -Package `$x.PackageFullName -AllUsers -ErrorAction Stop; "Supprimé : `$(`$x.Name)" } catch { "Échec : `$(`$x.Name) - `$(`$_.Exception.Message)" } }
  foreach (`$x in (`$prov | Where-Object { `$_.DisplayName -like `$p })) { try { Remove-AppxProvisionedPackage -Online -PackageName `$x.PackageName -ErrorAction Stop | Out-Null; "Retiré des nouveaux comptes : `$(`$x.DisplayName)" } catch {} }
}
"Terminé."
"@
  return Start-M2LJob 'Suppression des applis inutiles' $null $code
}

# ===========================================================================
# MATÉRIEL (façon HWiNFO / GPU Tweak) + RÉPARATION (façon Wintoys)
# ===========================================================================
function Get-NvSmi {
  $exe = @("$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $exe) { return $null }
  try {
    $l = & $exe --query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total,clocks.gr,power.draw,fan.speed --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    $v = $l -split ',\s*'
    $num = { param($x) $d = 0.0; if ([double]::TryParse($x, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { [math]::Round($d) } else { $null } }
    return [ordered]@{ name = $v[0]; temp = (& $num $v[1]); load = (& $num $v[2]); memUsed = (& $num $v[3]); memTotal = (& $num $v[4]); clock = (& $num $v[5]); power = (& $num $v[6]); fan = (& $num $v[7]) }
  } catch { return $null }
}
function Get-HwLive {
  if ($Demo) { return [ordered]@{ nv = [ordered]@{ name = 'GPU de démonstration'; temp = 52 + (Get-Random -Maximum 8); load = 30 + (Get-Random -Maximum 40); memUsed = 3100; memTotal = 8192; clock = 1860; power = 120 + (Get-Random -Maximum 40); fan = 41 }
    cpuMHz = 4200 + (Get-Random -Maximum 300) } }
  $c = Get-CimInstance Win32_Processor | Select-Object -First 1
  return [ordered]@{ nv = (Get-NvSmi); cpuMHz = $c.CurrentClockSpeed }
}
function Get-Hw {
  if ($Demo) {
    return [ordered]@{
      cpu = [ordered]@{ name = 'Processeur de démonstration'; cores = 8; threads = 16; maxMHz = 4600 }
      board = 'Carte mère de démo'; bios = 'F12 (15/03/2025)'; os = 'Windows 11 Famille 24H2 (26100)'
      ram = [ordered]@{ totalGB = 32; type = 'DDR5'; modules = @([ordered]@{ gb = 16; speed = 6000; conf = 4800; maker = 'Démo'; part = 'DEMO-6000' }, [ordered]@{ gb = 16; speed = 6000; conf = 4800; maker = 'Démo'; part = 'DEMO-6000' }); xmpHint = $true }
      gpus = @([ordered]@{ name = 'GPU de démonstration'; driver = '32.0.15.6614'; date = '10/11/2025'; vramGB = 8 })
      disks = @([ordered]@{ name = 'SSD NVMe de démo'; type = 'SSD'; bus = 'NVMe'; sizeGB = 1000; health = 'Healthy'; temp = 41; wear = 3; hours = 2100 }, [ordered]@{ name = 'HDD de démo'; type = 'HDD'; bus = 'SATA'; sizeGB = 2000; health = 'Warning'; temp = 38; wear = $null; hours = 31000 })
      volumes = @([ordered]@{ letter = 'C'; label = 'Windows'; sizeGB = 930; freeGB = 212 }, [ordered]@{ letter = 'D'; label = 'Jeux'; sizeGB = 1863; freeGB = 140 })
      hags = $true; live = (Get-HwLive) }
  }
  $c = Get-CimInstance Win32_Processor | Select-Object -First 1
  $bb = Get-CimInstance Win32_BaseBoard; $bi = Get-CimInstance Win32_BIOS; $os = Get-CimInstance Win32_OperatingSystem
  $dv = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).DisplayVersion
  $mods = @(Get-CimInstance Win32_PhysicalMemory)
  $mtype = switch ([int]($mods | Select-Object -First 1).SMBIOSMemoryType) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { 'RAM' } }
  $conf = [int]($mods | Select-Object -First 1).ConfiguredClockSpeed
  $xmp = ($mtype -eq 'DDR4' -and $conf -le 2666) -or ($mtype -eq 'DDR5' -and $conf -le 4800)
  $vramKeys = @(Get-ChildItem 'HKLM:\SYSTEM\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue |
               ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue })
  $gpus = foreach ($g in @(Get-CimInstance Win32_VideoController)) {
    $k = $vramKeys | Where-Object { $_.DriverDesc -eq $g.Name } | Select-Object -First 1
    $vb = $null; if ($k -and $k.'HardwareInformation.qwMemorySize') { $vb = [double]$k.'HardwareInformation.qwMemorySize' } elseif ($g.AdapterRAM) { $vb = [double][uint32]$g.AdapterRAM }
    [ordered]@{ name = $g.Name; driver = $g.DriverVersion; date = $(if ($g.DriverDate) { $g.DriverDate.ToString('dd/MM/yyyy') } else { '' }); vramGB = $(if ($vb) { [math]::Round($vb / 1GB) } else { $null }) }
  }
  $disks = foreach ($d in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
    $rc = $null; try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
    [ordered]@{ name = $d.FriendlyName; type = "$($d.MediaType)"; bus = "$($d.BusType)"; sizeGB = [math]::Round($d.Size / 1GB); health = "$($d.HealthStatus)"
      temp = $(if ($rc -and $rc.Temperature) { [int]$rc.Temperature } else { $null }); wear = $(if ($rc -and $rc.Wear -ne $null) { [int]$rc.Wear } else { $null })
      hours = $(if ($rc -and $rc.PowerOnHours) { [int]$rc.PowerOnHours } else { $null }) }
  }
  $vols = foreach ($v in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.Size -gt 0 } | Sort-Object DriveLetter)) {
    [ordered]@{ letter = "$($v.DriveLetter)"; label = $v.FileSystemLabel; sizeGB = [math]::Round($v.Size / 1GB); freeGB = [math]::Round($v.SizeRemaining / 1GB) }
  }
  $hags = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).HwSchMode -eq 2)
  return [ordered]@{
    cpu = [ordered]@{ name = $c.Name.Trim(); cores = $c.NumberOfCores; threads = $c.NumberOfLogicalProcessors; maxMHz = $c.MaxClockSpeed }
    board = "$($bb.Manufacturer) $($bb.Product)".Trim(); bios = "$($bi.SMBIOSBIOSVersion) ($(if ($bi.ReleaseDate) { $bi.ReleaseDate.ToString('dd/MM/yyyy') }))"
    os = "$($os.Caption) $dv ($($os.BuildNumber))"
    ram = [ordered]@{ totalGB = [math]::Round(($mods | Measure-Object Capacity -Sum).Sum / 1GB); type = $mtype; xmpHint = $xmp
      modules = @($mods | ForEach-Object { [ordered]@{ gb = [math]::Round($_.Capacity / 1GB); speed = $_.Speed; conf = $_.ConfiguredClockSpeed; maker = "$($_.Manufacturer)".Trim(); part = "$($_.PartNumber)".Trim() } }) }
    gpus = @($gpus); disks = @($disks); volumes = @($vols); hags = $hags; live = (Get-HwLive) }
}

$Repairs = [ordered]@{
  sfc    = @{ n = 'Vérifier les fichiers système (SFC)'; d = 'Répare les fichiers Windows abîmés. 10 à 20 min.'; exe = 'sfc /scannow' }
  dism   = @{ n = "Réparer l'image Windows (DISM)"; d = 'À lancer si SFC trouve des erreurs qu''il ne corrige pas. 10 à 30 min.'; exe = 'DISM /Online /Cleanup-Image /RestoreHealth' }
  chkdsk = @{ n = 'Analyser le disque C:'; d = 'Cherche les erreurs du système de fichiers, sans redémarrer.'; exe = 'chkdsk C: /scan' }
  winsxs = @{ n = 'Alléger les composants Windows'; d = 'Supprime les anciennes versions de mises à jour (WinSxS). Peut libérer plusieurs Go.'; exe = 'DISM /Online /Cleanup-Image /StartComponentCleanup' }
  net    = @{ n = 'Réinitialiser le réseau'; d = 'Remet à zéro Winsock et TCP/IP. Redémarrage requis.'; ps = @'
netsh winsock reset
netsh int ip reset
ipconfig /flushdns
"Terminé : redémarre le PC pour appliquer."
'@ }
  wu     = @{ n = 'Réparer Windows Update'; d = 'Arrête les services, vide leurs caches puis les relance.'; ps = @'
$svcs = 'wuauserv','bits','cryptsvc','msiserver'
Stop-Service $svcs -Force -ErrorAction SilentlyContinue
foreach ($d in @("$env:SystemRoot\SoftwareDistribution", "$env:SystemRoot\System32\catroot2")) {
  if (Test-Path "$d.old") { Remove-Item "$d.old" -Recurse -Force -ErrorAction SilentlyContinue }
  if (Test-Path $d) { Rename-Item $d "$d.old" -ErrorAction SilentlyContinue; "Renommé : $d" }
}
Start-Service $svcs -ErrorAction SilentlyContinue
"Terminé : relance Windows Update."
'@ }
}

# ===========================================================================
# SCAN SANTÉ : ce qui bride vraiment les performances
# ===========================================================================
$DispHelper = $false
try {
  Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Collections.Generic;
public static class M2LDisp {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DISPLAY_DEVICE { public int cb; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString; public int StateFlags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE { [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName; public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields; public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput; public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName; public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency, dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string dev, uint i, ref DISPLAY_DEVICE dd, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr lParam);
  public class Info { public string Name, Gpu; public int W, H, Hz, MaxHz; public bool Primary; }
  static int MaxHz(string dev, DEVMODE cur) {
    int max = cur.dmDisplayFrequency; var m = new DEVMODE(); m.dmSize = (short)Marshal.SizeOf(m);
    for (int k = 0; EnumDisplaySettings(dev, k, ref m); k++)
      if (m.dmPelsWidth == cur.dmPelsWidth && m.dmPelsHeight == cur.dmPelsHeight && m.dmBitsPerPel == cur.dmBitsPerPel && m.dmDisplayFrequency > max && m.dmDisplayFrequency < 1000) max = m.dmDisplayFrequency;
    return max;
  }
  public static List<Info> List() {
    var r = new List<Info>(); var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(dd);
    for (uint i = 0; EnumDisplayDevices(null, i, ref dd, 0); i++) {
      if ((dd.StateFlags & 1) != 0) {
        var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
        if (EnumDisplaySettings(dd.DeviceName, -1, ref cur))
          r.Add(new Info { Name = dd.DeviceName, Gpu = dd.DeviceString, W = cur.dmPelsWidth, H = cur.dmPelsHeight, Hz = cur.dmDisplayFrequency, MaxHz = MaxHz(dd.DeviceName, cur), Primary = (dd.StateFlags & 4) != 0 });
      }
      dd.cb = Marshal.SizeOf(dd);
    }
    return r;
  }
  public static int SetMax(string dev) {
    var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
    if (!EnumDisplaySettings(dev, -1, ref cur)) return -99;
    int max = MaxHz(dev, cur); if (max == cur.dmDisplayFrequency) return 0;
    cur.dmDisplayFrequency = max; cur.dmFields = 0x400000;
    return ChangeDisplaySettingsEx(dev, ref cur, IntPtr.Zero, 0x01, IntPtr.Zero);
  }
}
'@
  $DispHelper = $true
} catch {}

function Get-DriveMedia([string]$letter) {
  try {
    $p = Get-Partition -DriveLetter $letter -ErrorAction Stop | Select-Object -First 1
    $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$($p.DiskNumber)" } | Select-Object -First 1
    return "$($pd.MediaType)"
  } catch { return '' }
}
function Get-GameDrives {
  $dirs = New-Object System.Collections.Generic.List[string]
  try {
    $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
    $vdf = Join-Path ($sp -replace '/', '\') 'steamapps\libraryfolders.vdf'
    if (Test-Path $vdf) { foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) { $dirs.Add(($m.Groups[1].Value -replace '\\\\', '\')) } }
  } catch {}
  foreach ($f in @(Get-ChildItem "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests" -Filter *.item -ErrorAction SilentlyContinue)) {
    try { $j = Get-Content $f.FullName -Raw | ConvertFrom-Json; if ($j.InstallLocation) { $dirs.Add($j.InstallLocation) } } catch {}
  }
  return @($dirs | Where-Object { $_ -match '^[A-Za-z]:' } | ForEach-Object { $_.Substring(0, 1).ToUpper() } | Sort-Object -Unique)
}

function New-Check($id, $cat, $status, $title, $detail, $impact, $fix) {
  return [ordered]@{ id = $id; cat = $cat; status = $status; title = $title; detail = $detail; impact = $impact; fix = $fix }
}

function Get-Health {
  if ($Demo) {
    $c = @(
      (New-Check 'hz' 'Écran' 'bad' "Ton écran est en 60 Hz alors qu'il peut faire 144 Hz" 'Écran principal : 2560×1440 à 60 Hz. Il accepte jusqu''à 144 Hz.' 'Gros gain' ([ordered]@{ type = 'auto'; label = 'Passer en 144 Hz' }))
      (New-Check 'xmp' 'Mémoire' 'bad' 'Ta RAM tourne à sa vitesse de base (XMP/EXPO désactivé)' 'DDR5 réglée à 4800 MT/s. Tes barrettes sont prévues pour 6000 MT/s.' 'Gros gain' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Redémarre, entre dans le BIOS (touche Suppr ou F2 au démarrage), active le profil XMP (Intel) ou EXPO (AMD), puis enregistre (F10)." }))
      (New-Check 'drv' 'Carte graphique' 'warn' 'Pilote graphique de plus de 6 mois' 'Pilote du 12/04/2026. Les nouveaux pilotes corrigent souvent des bugs et améliorent les jeux récents.' 'Gain moyen' ([ordered]@{ type = 'link'; label = 'Télécharger le pilote'; url = 'https://www.nvidia.com/fr-fr/drivers/' }))
      (New-Check 'gamesdisk' 'Stockage' 'warn' 'Des jeux sont installés sur un disque dur classique' 'Bibliothèque Steam sur D: (disque dur). Les chargements et les micro-saccades sont bien pires que sur un SSD.' 'Gain moyen' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Dans Steam : clic droit sur le jeu > Propriétés > Fichiers installés > Déplacer le dossier d'installation vers ton SSD." }))
      (New-Check 'startup' 'Arrière-plan' 'warn' '11 programmes se lancent au démarrage' 'Chacun consomme de la RAM et du CPU en fond, même pendant tes parties.' 'Petit gain' ([ordered]@{ type = 'tab'; label = 'Ouvrir Nettoyage'; tab = 'clean' }))
      (New-Check 'overlay' 'Arrière-plan' 'info' 'Overlays actifs : Xbox Game Bar, NVIDIA Overlay' 'Les overlays s''affichent par-dessus les jeux et coûtent un peu de performances. Garde ceux que tu utilises.' 'Petit gain' $null)
      (New-Check 'channel' 'Mémoire' 'ok' 'RAM en double canal' '2 barrettes de 16 Go.' '' $null)
      (New-Check 'pcie' 'Carte graphique' 'ok' 'Carte graphique branchée en PCIe x16' 'Elle utilise toutes ses lignes.' '' $null)
      (New-Check 'rebar' 'Carte graphique' 'ok' 'Resizable BAR activé' 'Le processeur accède à toute la mémoire vidéo.' '' $null)
      (New-Check 'diskfree' 'Stockage' 'ok' 'Espace libre correct sur C:' '212 Go libres sur 930 Go.' '' $null)
      (New-Check 'power' 'Windows' 'ok' 'Plan d''alimentation performant' 'Plan actif : Performances optimales.' '' $null)
      (New-Check 'gamemode' 'Windows' 'ok' 'Mode Jeu de Windows activé' '' '' $null)
      (New-Check 'reboot' 'Windows' 'ok' 'Aucun redémarrage en attente' '' '' $null)
      (New-Check 'temp' 'Carte graphique' 'ok' 'Température GPU normale' '52 °C en ce moment.' '' $null)
    )
    return [ordered]@{ checks = $c; laptop = $false; demo = $true }
  }

  $checks = New-Object System.Collections.Generic.List[object]
  $laptop = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
  $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
  $dgpu = $gpus | Where-Object { $_.Name -match 'NVIDIA|GeForce|RTX|GTX|Radeon RX|Radeon Pro|Arc A|Arc B' } | Select-Object -First 1

  # --- Écran : fréquence et branchement ---
  if ($DispHelper) {
    foreach ($d in @([M2LDisp]::List())) {
      $tag = if ($d.Primary) { 'Écran principal' } else { "Écran $($d.Name -replace '\\\\\.\\', '')" }
      if ($d.MaxHz -gt $d.Hz + 4) {
        $checks.Add((New-Check "hz|$($d.Name)" 'Écran' 'bad' "Ton écran est en $($d.Hz) Hz alors qu'il peut faire $($d.MaxHz) Hz" "$tag : $($d.W)×$($d.H) à $($d.Hz) Hz. Il accepte jusqu'à $($d.MaxHz) Hz : tes jeux sont plafonnés et paraissent moins fluides." 'Gros gain' ([ordered]@{ type = 'auto'; label = "Passer en $($d.MaxHz) Hz"; target = $d.Name })))
      } else {
        $checks.Add((New-Check "hz|$($d.Name)" 'Écran' 'ok' "Écran à sa fréquence maximale ($($d.Hz) Hz)" "$tag : $($d.W)×$($d.H)." '' $null))
      }
      if ($d.Primary -and $dgpu -and -not $laptop -and $d.Gpu -match 'Intel|UHD|Iris|Radeon\(TM\) Graphics|Radeon Graphics' -and $d.Gpu -notmatch 'Arc') {
        $checks.Add((New-Check 'cable' 'Écran' 'bad' "Ton écran est branché sur la carte mère, pas sur la carte graphique" "L'image passe par le processeur graphique intégré ($($d.Gpu)) au lieu de ta $($dgpu.Name)." 'Gros gain' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Éteins le PC et branche le câble de l'écran sur les prises de la carte graphique (les prises horizontales plus bas, à l'arrière de la tour), pas sur celles de la carte mère." })))
      }
    }
  }

  # --- Mémoire ---
  $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
  if ($mods.Count) {
    $mt = [int]$mods[0].SMBIOSMemoryType; $conf = [int]$mods[0].ConfiguredClockSpeed; $rated = [int]$mods[0].Speed
    $type = switch ($mt) { 26 { 'DDR4' } 34 { 'DDR5' } default { 'RAM' } }
    $base = ($type -eq 'DDR4' -and $conf -le 2666) -or ($type -eq 'DDR5' -and $conf -le 4800)
    if ($conf -le 0) {
      $checks.Add((New-Check 'xmp' 'Mémoire' 'info' 'Vitesse de la RAM non communiquée' "$type : Windows ne donne pas la vitesse réglée (fréquent sur les PC virtuels ou certains BIOS). Vérifie l'XMP/EXPO dans le BIOS." 'Gros gain' $null))
    } elseif ($base -and -not $laptop) {
      $more = if ($rated -gt $conf) { " Tes barrettes sont prévues pour $rated MT/s." } else { '' }
      $checks.Add((New-Check 'xmp' 'Mémoire' 'bad' 'Ta RAM tourne à sa vitesse de base (XMP/EXPO désactivé ?)' "$type réglée à $conf MT/s.$more Dans les jeux qui dépendent du processeur, activer le profil peut donner 10 à 20 % de FPS." 'Gros gain' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Redémarre et entre dans le BIOS (touche Suppr ou F2 au démarrage). Active le profil XMP (Intel) ou EXPO / DOCP (AMD), puis enregistre avec F10. Si le PC ne démarre plus, il revient tout seul aux réglages de base après quelques essais." })))
    } else {
      $checks.Add((New-Check 'xmp' 'Mémoire' 'ok' "RAM à $conf MT/s" "$type." '' $null))
    }
    if ($mods.Count -eq 1 -and -not $laptop) {
      $checks.Add((New-Check 'channel' 'Mémoire' 'bad' 'RAM en simple canal (une seule barrette)' "Une seule barrette de $([math]::Round($mods[0].Capacity / 1GB)) Go : la bande passante mémoire est divisée par deux." 'Gros gain' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Ajoute une deuxième barrette identique (même taille, même vitesse) dans le bon emplacement : en général les emplacements 2 et 4 (A2 et B2) — regarde le manuel de ta carte mère." })))
    } else {
      $checks.Add((New-Check 'channel' 'Mémoire' 'ok' "RAM en $($mods.Count) barrettes" "$($mods.Count) × $([math]::Round($mods[0].Capacity / 1GB)) Go." '' $null))
    }
  }

  # --- Stockage ---
  $sys = Get-Volume -DriveLetter ($env:SystemDrive.Substring(0, 1)) -ErrorAction SilentlyContinue
  if ($sys -and $sys.Size) {
    $pct = $sys.SizeRemaining / $sys.Size * 100; $free = [math]::Round($sys.SizeRemaining / 1GB)
    $st = if ($pct -lt 8) { 'bad' } elseif ($pct -lt 15) { 'warn' } else { 'ok' }
    $checks.Add((New-Check 'diskfree' 'Stockage' $st $(if ($st -eq 'ok') { "Espace libre correct sur $($env:SystemDrive)" } else { "Disque système presque plein ($free Go libres)" }) "$free Go libres sur $([math]::Round($sys.Size / 1GB)) Go. Sous 15 % libres, Windows et les jeux ralentissent." $(if ($st -eq 'ok') { '' } else { 'Gain moyen' }) $(if ($st -eq 'ok') { $null } else { [ordered]@{ type = 'tab'; label = 'Ouvrir Nettoyage'; tab = 'clean' } })))
  }
  $hdd = @(Get-GameDrives | Where-Object { (Get-DriveMedia $_) -eq 'HDD' })
  if ($hdd.Count) {
    $checks.Add((New-Check 'gamesdisk' 'Stockage' 'warn' 'Des jeux sont installés sur un disque dur classique' "Bibliothèque de jeux sur $(($hdd | ForEach-Object { "$($_):" }) -join ', ') (disque dur). Les chargements et les micro-saccades sont bien pires que sur un SSD." 'Gain moyen' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Dans Steam : clic droit sur le jeu > Propriétés > Fichiers installés > Déplacer le dossier d'installation vers ton SSD. Dans Epic : désinstalle puis réinstalle le jeu sur le SSD." })))
  }

  # --- Carte graphique ---
  foreach ($g in @($dgpu)) {
    if (-not $g) { continue }
    if ($g.DriverDate) {
      $days = ((Get-Date) - $g.DriverDate).Days
      if ($days -gt 180) {
        $url = if ($g.Name -match 'NVIDIA|GeForce|RTX|GTX') { 'https://www.nvidia.com/fr-fr/drivers/' } elseif ($g.Name -match 'Radeon') { 'https://www.amd.com/fr/support/download/drivers.html' } else { 'https://www.intel.fr/content/www/fr/fr/download-center/home.html' }
        $checks.Add((New-Check 'drv' 'Carte graphique' $(if ($days -gt 365) { 'bad' } else { 'warn' }) "Pilote graphique de plus de $([math]::Floor($days / 30)) mois" "Pilote du $($g.DriverDate.ToString('dd/MM/yyyy')) pour ta $($g.Name). Les nouveaux pilotes corrigent des bugs et optimisent les jeux récents." 'Gain moyen' ([ordered]@{ type = 'link'; label = 'Télécharger le pilote'; url = $url })))
      } else {
        $checks.Add((New-Check 'drv' 'Carte graphique' 'ok' 'Pilote graphique récent' "Pilote du $($g.DriverDate.ToString('dd/MM/yyyy'))." '' $null))
      }
    }
  }
  $smi = @("$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($smi) {
    try {
      $v = ((& $smi --query-gpu=temperature.gpu,pcie.link.width.current,pcie.link.width.max,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1) -split ',\s*')
      $temp = [int]$v[0]; $wc = [int]$v[1]; $wm = [int]$v[2]; $vram = [int]$v[3]
      if ($temp -ge 83) { $checks.Add((New-Check 'temp' 'Carte graphique' 'warn' "Carte graphique chaude ($temp °C)" 'Au-delà de 83 °C, elle baisse sa fréquence pour se protéger.' 'Gain moyen' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Dépoussière la tour et les ventilateurs, vérifie que l'air circule (ventilos d'entrée et de sortie), et règle une courbe de ventilation plus forte dans MSI Afterburner." }))) }
      else { $checks.Add((New-Check 'temp' 'Carte graphique' 'ok' 'Température GPU normale' "$temp °C en ce moment." '' $null)) }
      if ($wm -ge 8 -and $wc -gt 0 -and $wc -lt $wm) {
        $checks.Add((New-Check 'pcie' 'Carte graphique' 'warn' "Carte graphique en PCIe x$wc au lieu de x$wm" 'Elle n''utilise pas toutes ses lignes : mauvais emplacement, riser ou carte mal enfoncée.' 'Gain moyen' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "PC éteint et débranché : vérifie que la carte graphique est bien enfoncée dans le premier emplacement PCIe x16 (le plus proche du processeur). Si tu utilises un câble riser, vérifie qu'il est en PCIe 4.0 x16." })))
      } elseif ($wm -ge 8) { $checks.Add((New-Check 'pcie' 'Carte graphique' 'ok' "Carte graphique branchée en PCIe x$wc" 'Elle utilise toutes ses lignes.' '' $null)) }
      $q = (& $smi -q -d MEMORY 2>$null) -join "`n"
      if ($q -match 'BAR1 Memory Usage\s*\n\s*Total\s*:\s*(\d+)\s*MiB') {
        $bar = [int]$Matches[1]
        if ($bar -le 256 -and $vram -gt 2048) { $checks.Add((New-Check 'rebar' 'Carte graphique' 'warn' 'Resizable BAR désactivé' 'Le processeur ne voit qu''une petite fenêtre de la mémoire vidéo. Selon les jeux, l''activer donne jusqu''à 5 à 10 % de FPS.' 'Gain moyen' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = "Dans le BIOS : active « Above 4G Decoding » puis « Re-Size BAR Support » (ou « Smart Access Memory » chez AMD). Le BIOS doit être en mode UEFI (CSM désactivé)." }))) }
        else { $checks.Add((New-Check 'rebar' 'Carte graphique' 'ok' 'Resizable BAR activé' 'Le processeur accède à toute la mémoire vidéo.' '' $null)) }
      }
    } catch {}
  }

  # --- Windows ---
  $pw = (powercfg /getactivescheme) -join ' '
  if ($pw -match 'a1841308-3541-4fab-bc81-f71556f20b4a') {
    $checks.Add((New-Check 'power' 'Windows' 'bad' "Plan d'alimentation « Économie d'énergie »" 'Le processeur est bridé pour consommer moins.' 'Gros gain' ([ordered]@{ type = 'auto'; label = 'Passer en performances' })))
  } else {
    $name = if ($pw -match '\((.+)\)') { $Matches[1] } else { '' }
    $checks.Add((New-Check 'power' 'Windows' 'ok' "Plan d'alimentation correct" "Plan actif : $name." '' $null))
  }
  $gm = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -ErrorAction SilentlyContinue).AutoGameModeEnabled
  if ($gm -eq 0) { $checks.Add((New-Check 'gamemode' 'Windows' 'warn' 'Mode Jeu de Windows désactivé' 'Il donne la priorité au jeu et bloque Windows Update pendant tes parties.' 'Petit gain' ([ordered]@{ type = 'auto'; label = 'Activer le mode Jeu' }))) }
  else { $checks.Add((New-Check 'gamemode' 'Windows' 'ok' 'Mode Jeu de Windows activé' '' '' $null)) }
  if ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')) {
    $checks.Add((New-Check 'reboot' 'Windows' 'warn' 'Un redémarrage est en attente' 'Des mises à jour attendent un redémarrage pour finir de s''installer, et tournent parfois en fond en attendant.' 'Petit gain' ([ordered]@{ type = 'guide'; label = 'Voir comment'; text = 'Redémarre le PC (Démarrer > Marche/Arrêt > Mettre à jour et redémarrer) avant ta prochaine session de jeu.' })))
  } else { $checks.Add((New-Check 'reboot' 'Windows' 'ok' 'Aucun redémarrage en attente' '' '' $null)) }
  $os = Get-CimInstance Win32_OperatingSystem
  $up = ((Get-Date) - $os.LastBootUpTime).Days
  if ($up -ge 7) { $checks.Add((New-Check 'uptime' 'Windows' 'info' "PC allumé depuis $up jours sans redémarrer" 'Le démarrage rapide de Windows ne remet pas tout à zéro quand tu « éteins ». Un vrai redémarrage de temps en temps vide la mémoire et relance les pilotes.' 'Petit gain' $null)) }
  $pf = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
  $auto = (Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile
  if (-not $pf.Count -and -not $auto) {
    $checks.Add((New-Check 'pagefile' 'Windows' 'bad' "Fichier d'échange désactivé" 'Sans lui, certains jeux plantent quand la RAM est pleine (erreurs « mémoire insuffisante »).' 'Stabilité' ([ordered]@{ type = 'auto'; label = 'Remettre en automatique' })))
  }
  try {
    $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
    if ($dg.VirtualizationBasedSecurityStatus -eq 2 -and @($dg.SecurityServicesRunning) -contains 2) {
      $checks.Add((New-Check 'vbs' 'Windows' 'info' 'Intégrité de la mémoire (VBS) activée' 'C''est une protection de sécurité de Windows. Elle coûte en général quelques % de FPS. M2L ne la désactive pas : à toi de choisir entre sécurité et ces quelques %.' 'Petit gain' ([ordered]@{ type = 'guide'; label = 'Où la trouver'; text = 'Sécurité Windows > Sécurité de l''appareil > Isolation du noyau > Intégrité de la mémoire. Laisse-la activée si tu n''es pas sûr.' })))
    }
  } catch {}

  # --- Arrière-plan ---
  $runs = @(Get-Startup | Where-Object { $_.on }).Count
  if ($runs -gt 8) { $checks.Add((New-Check 'startup' 'Arrière-plan' 'warn' "$runs programmes se lancent au démarrage" 'Chacun consomme de la RAM et du CPU en fond, même pendant tes parties.' 'Petit gain' ([ordered]@{ type = 'tab'; label = 'Ouvrir Nettoyage'; tab = 'clean' }))) }
  else { $checks.Add((New-Check 'startup' 'Arrière-plan' 'ok' "$runs programmes au démarrage" 'C''est raisonnable.' '' $null)) }
  $ov = @{ 'GameBar' = 'Xbox Game Bar'; 'NVIDIA Overlay' = 'NVIDIA Overlay'; 'RadeonSoftware' = 'AMD Adrenalin'; 'MSIAfterburner' = 'MSI Afterburner'; 'RTSS' = 'RivaTuner'; 'overwolf' = 'Overwolf'; 'Medal' = 'Medal' }
  $act = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $ov.ContainsKey($_.ProcessName) } | ForEach-Object { $ov[$_.ProcessName] } | Sort-Object -Unique)
  if ($act.Count) { $checks.Add((New-Check 'overlay' 'Arrière-plan' 'info' "Overlays actifs : $($act -join ', ')" 'Les overlays s''affichent par-dessus les jeux et coûtent un peu de performances. Garde seulement ceux que tu utilises.' 'Petit gain' $null)) }

  return [ordered]@{ checks = @($checks.ToArray()); laptop = $laptop; demo = $false }
}

function Invoke-HealthFix([string]$id) {
  if ($Demo) { Start-Sleep -Milliseconds 700; return @{ ok = $true; lines = @("[démo] Correction « $id » appliquée") } }
  $kind, $target = $id -split '\|', 2
  switch ($kind) {
    'hz' {
      if (-not $DispHelper) { return @{ ok = $false; lines = @('Réglage de l''écran indisponible.') } }
      $r = [M2LDisp]::SetMax($target)
      if ($r -eq 0) { $d = @([M2LDisp]::List()) | Where-Object { $_.Name -eq $target } | Select-Object -First 1; return @{ ok = $true; lines = @("Écran réglé sur $($d.Hz) Hz") } }
      return @{ ok = $false; lines = @("L'écran a refusé ce réglage (code $r). Règle-le dans Paramètres > Affichage > Affichage avancé.") }
    }
    'power' { $r = Invoke-Module 'power' 'apply'; if ($r.ok) { $State.applied['power'] = $true; Save-State }; return $r }
    'gamemode' { New-ItemProperty -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value 1 -PropertyType DWord -Force | Out-Null; return @{ ok = $true; lines = @('Mode Jeu activé') } }
    'pagefile' {
      $cs = Get-CimInstance Win32_ComputerSystem
      Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction SilentlyContinue
      return @{ ok = $true; lines = @("Fichier d'échange remis en automatique : redémarre le PC pour l'appliquer.") }
    }
    default { return @{ ok = $false; lines = @('Correction inconnue.') } }
  }
}

# ===========================================================================
# PILOTES : Windows Update (officiel, signé Microsoft) + outil du fabricant GPU
# ===========================================================================
$DrvFile = Join-Path $Data 'drivers_scan.json'

function Get-GpuDriverInfo {
  if ($Demo) {
    return [ordered]@{ name = 'NVIDIA GeForce RTX (démo)'; vendor = 'nvidia'; version = '32.0.15.6614'; date = '12/04/2026'; days = 236
      app = [ordered]@{ installed = $true; label = 'Ouvrir NVIDIA App' } }
  }
  $g = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue) | Sort-Object { if ($_.Name -match 'NVIDIA|GeForce|RTX|GTX|Radeon RX|Arc') { 0 } else { 1 } } | Select-Object -First 1
  if (-not $g) { return $null }
  $vendor = if ($g.Name -match 'NVIDIA|GeForce|RTX|GTX|Quadro') { 'nvidia' } elseif ($g.Name -match 'Radeon|AMD') { 'amd' } elseif ($g.Name -match 'Intel|Arc|UHD|Iris') { 'intel' } else { 'other' }
  $app = switch ($vendor) {
    'nvidia' { $p = "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"; [ordered]@{ installed = (Test-Path $p); label = $(if (Test-Path $p) { 'Ouvrir NVIDIA App' } else { 'Télécharger NVIDIA App' }) } }
    'amd'    { $p = "$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe"; [ordered]@{ installed = (Test-Path $p); label = $(if (Test-Path $p) { 'Ouvrir AMD Adrenalin' } else { 'Télécharger AMD Adrenalin' }) } }
    'intel'  { $p = "${env:ProgramFiles(x86)}\Intel\Driver and Support Assistant\DSATray.exe"; [ordered]@{ installed = (Test-Path $p); label = $(if (Test-Path $p) { 'Ouvrir Intel DSA' } else { 'Installer Intel DSA' }) } }
    default  { [ordered]@{ installed = $false; label = '' } }
  }
  $days = $null; $date = ''
  if ($g.DriverDate) { $days = ((Get-Date) - $g.DriverDate).Days; $date = $g.DriverDate.ToString('dd/MM/yyyy') }
  return [ordered]@{ name = $g.Name; vendor = $vendor; version = $g.DriverVersion; date = $date; days = $days; app = $app }
}

function Get-DriverScan {
  if ($Demo) {
    if (-not $script:DemoDrvScanned) { return $null }
    return [ordered]@{ at = (Get-Date).ToString('dd/MM HH:mm'); items = @(
      [ordered]@{ id = 'd1'; title = 'Realtek - Network - 10.68.815.2023'; cls = 'Net'; maker = 'Realtek'; date = '15/08/2026'; mb = 2.1 }
      [ordered]@{ id = 'd2'; title = 'Intel - System - 10.1.19.9'; cls = 'System'; maker = 'INTEL'; date = '02/06/2026'; mb = 0.4 }
      [ordered]@{ id = 'd3'; title = 'Realtek Semiconductor Corp. - MEDIA - 6.0.9688.1'; cls = 'MEDIA'; maker = 'Realtek'; date = '11/09/2026'; mb = 38.6 }
      [ordered]@{ id = 'd4'; title = 'NVIDIA - Display - 32.0.15.6094'; cls = 'Display'; maker = 'NVIDIA'; date = '20/01/2026'; mb = 712.0 }) }
  }
  if (-not (Test-Path $DrvFile)) { return $null }
  try { return (Get-Content $DrvFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Start-DriverScan {
  if ($Demo) { $script:DemoDrvScanned = $true; return Start-M2LJob 'Recherche des pilotes (Windows Update)' 'demo' $null }
  $out = $DrvFile -replace "'", "''"
  $code = @"
"Connexion à Windows Update…"
`$s = New-Object -ComObject Microsoft.Update.Session
`$se = `$s.CreateUpdateSearcher(); `$se.ServerSelection = 2
"Recherche des pilotes disponibles (peut prendre une minute)…"
`$r = `$se.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
`$items = @()
foreach (`$u in `$r.Updates) {
  `$d = ''; try { `$d = ([datetime]`$u.DriverVerDate).ToString('dd/MM/yyyy') } catch {}
  `$items += [ordered]@{ id = `$u.Identity.UpdateID; title = `$u.Title; cls = "`$(`$u.DriverClass)"; maker = "`$(`$u.DriverManufacturer)"; date = `$d; mb = [math]::Round([double]`$u.MaxDownloadSize / 1MB, 1) }
  "Trouvé : `$(`$u.Title)"
}
ConvertTo-Json -InputObject ([ordered]@{ at = (Get-Date).ToString('dd/MM HH:mm'); items = @(`$items) }) -Depth 4 | Set-Content -Path '$out' -Encoding UTF8
"`$(`$items.Count) pilote(s) à mettre à jour."
"@
  return Start-M2LJob 'Recherche des pilotes (Windows Update)' $null $code
}

function Start-DriverInstall($ids) {
  $clean = @(@($ids) | ForEach-Object { "$_" } | Where-Object { $_ -match '^[0-9a-fA-F-]{36}$|^d\d$' })
  if (-not $clean.Count) { return $null }
  if ($Demo) { return Start-M2LJob "Installation de $($clean.Count) pilote(s)" 'demo' $null }
  $list = ($clean | ForEach-Object { "'$_'" }) -join ','
  $code = @"
`$ids = @($list)
"Point de restauration avant l'installation…"
try { Checkpoint-Computer -Description 'M2L Opti - pilotes' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop } catch { "(point de restauration ignoré : `$(`$_.Exception.Message))" }
`$s = New-Object -ComObject Microsoft.Update.Session
`$se = `$s.CreateUpdateSearcher(); `$se.ServerSelection = 2
`$r = `$se.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
`$col = New-Object -ComObject Microsoft.Update.UpdateColl
foreach (`$u in `$r.Updates) { if (`$ids -contains `$u.Identity.UpdateID) {
  if ("`$(`$u.DriverClass)" -match 'Display' -or `$u.Title -match ' - Display - ') { "Ignoré (carte graphique, à mettre à jour avec l'outil du fabricant) : `$(`$u.Title)"; continue }
  if (-not `$u.EulaAccepted) { `$u.AcceptEula() }; [void]`$col.Add(`$u); "À installer : `$(`$u.Title)" } }
if (`$col.Count -eq 0) { "Rien à installer (déjà à jour)."; exit 0 }
"Téléchargement…"
`$dl = `$s.CreateUpdateDownloader(); `$dl.Updates = `$col; [void]`$dl.Download()
"Installation…"
`$in = `$s.CreateUpdateInstaller(); `$in.Updates = `$col; `$ir = `$in.Install()
for (`$k = 0; `$k -lt `$col.Count; `$k++) { `$rc = `$ir.GetUpdateResult(`$k).ResultCode; "`$(if (`$rc -eq 2) { 'OK' } else { 'Échec (' + `$rc + ')' }) : `$(`$col.Item(`$k).Title)" }
if (`$ir.RebootRequired) { "REDÉMARRAGE REQUIS pour terminer." }
if (Test-Path '$($DrvFile -replace "'", "''")') { Remove-Item '$($DrvFile -replace "'", "''")' -Force }
if (`$ir.ResultCode -eq 2 -or `$ir.ResultCode -eq 3) { exit 0 } else { exit 1 }
"@
  return Start-M2LJob "Installation de $($clean.Count) pilote(s)" $null $code
}

function Invoke-GpuTool {
  if ($Demo) { return @{ ok = $true; lines = @('[démo] Outil de la carte graphique ouvert') } }
  $g = Get-GpuDriverInfo
  switch ($g.vendor) {
    'nvidia' { $p = "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"; if (Test-Path $p) { Start-Process $p; return @{ ok = $true; lines = @('NVIDIA App ouverte : onglet Pilotes > Télécharger.') } } }
    'amd'    { $p = "$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe"; if (Test-Path $p) { Start-Process $p; return @{ ok = $true; lines = @('AMD Adrenalin ouvert : Accueil > Rechercher des mises à jour.') } } }
    'intel'  { $p = "${env:ProgramFiles(x86)}\Intel\Driver and Support Assistant\DSATray.exe"; if (Test-Path $p) { Start-Process 'https://www.intel.com/content/www/us/en/support/intel-driver-support-assistant.html'; return @{ ok = $true; lines = @('Intel DSA ouvert dans ton navigateur.') } } }
  }
  return @{ ok = $false; lines = @('Outil non installé.') }
}

# ===========================================================================
# MISES À JOUR DES LOGICIELS (winget)
# ===========================================================================
$UpgFile = Join-Path $Data 'upgrades.json'
$script:DemoUpgDone = @()

function Get-Upgrades {
  if ($Demo) {
    if (-not $script:DemoUpgScanned) { return $null }
    return [ordered]@{ at = (Get-Date).ToString('dd/MM HH:mm'); items = @(@(
      [ordered]@{ name = 'WindowsAppRuntime.1.5'; id = 'Microsoft.WindowsAppRuntime.1.5'; ver = '1.5.8'; new = '1.5.9'; trunc = $false }
      [ordered]@{ name = 'Discord'; id = 'Discord.Discord'; ver = '1.0.9172'; new = '1.0.9175'; trunc = $false }
      [ordered]@{ name = 'Steam'; id = 'Valve.Steam'; ver = '2.10.91.91'; new = '3.0.0.0'; trunc = $false }
      [ordered]@{ name = '7-Zip 24.08 (x64)'; id = '7zip.7zip'; ver = '24.08'; new = '25.01'; trunc = $false }) | Where-Object { $script:DemoUpgDone -notcontains $_.id }) }
  }
  if (-not (Test-Path $UpgFile)) { return $null }
  try { return (Get-Content $UpgFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Start-UpgradeScan {
  if ($Demo) { $script:DemoUpgScanned = $true; return Start-M2LJob 'Recherche des mises à jour (winget)' 'demo' $null }
  $out = $UpgFile -replace "'", "''"
  $code = @'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
"Recherche des mises à jour de tes logiciels…"
$raw = & winget upgrade --accept-source-agreements 2>&1 | ForEach-Object { "$_" }
$lines = @($raw | ForEach-Object { ($_ -split "`r")[-1] })
$di = -1
for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{10,}\s*$') { $di = $i; break } }
$items = @()
if ($di -gt 0) {
  $hdr = $lines[$di - 1]
  $starts = @(0); for ($k = 1; $k -lt $hdr.Length; $k++) { if ($hdr[$k] -ne ' ' -and $hdr[$k - 1] -eq ' ') { $starts += $k } }
  if ($starts.Count -ge 4) {
    for ($i = $di + 1; $i -lt $lines.Count; $i++) {
      $l = $lines[$i]; if (-not $l.Trim()) { break }
      $cell = { param($a) $s = $starts[$a]; $e = if ($a + 1 -lt $starts.Count) { $starts[$a + 1] } else { $l.Length }; if ($s -ge $l.Length) { '' } else { $l.Substring($s, [Math]::Min($e, $l.Length) - $s).Trim() } }
      $name = & $cell 0; $id = & $cell 1; $ver = & $cell 2; $new = & $cell 3
      if (-not $id -or $id -match '\s' -or -not $new) { continue }
      $items += [ordered]@{ name = $name; id = $id; ver = $ver; new = $new; trunc = ($id.EndsWith([string][char]0x2026)) }
      "Trouvé : $name ($ver -> $new)"
    }
  }
}
'@ + "`r`nConvertTo-Json -InputObject ([ordered]@{ at = (Get-Date).ToString('dd/MM HH:mm'); items = @(`$items) }) -Depth 4 | Set-Content -Path '$out' -Encoding UTF8`r`n`"`$(`$items.Count) mise(s) à jour disponible(s).`""
  return Start-M2LJob 'Recherche des mises à jour (winget)' $null $code
}

function Start-UpgradeInstall([string]$id) {
  $flags = '--silent --accept-source-agreements --accept-package-agreements'
  if ($id -eq '*') {
    if ($Demo) { $script:DemoUpgDone = @('Microsoft.WindowsAppRuntime.1.5', 'Discord.Discord', 'Valve.Steam', '7zip.7zip'); return Start-M2LJob 'Mise à jour de tous les logiciels' 'demo' $null }
    return Start-M2LJob 'Mise à jour de tous les logiciels' "winget upgrade --all $flags" $null
  }
  $scan = Get-Upgrades
  $it = @($scan.items) | Where-Object { $_.id -eq $id -and -not $_.trunc } | Select-Object -First 1
  if (-not $it) { return $null }
  if ($Demo) { $script:DemoUpgDone += $id; return Start-M2LJob "Mise à jour de $($it.name)" 'demo' $null }
  return Start-M2LJob "Mise à jour de $($it.name)" "winget upgrade --id `"$id`" --exact $flags" $null
}

function Remove-UpgradeItem([string]$id) {
  if ($Demo -or -not (Test-Path $UpgFile)) { return }
  try {
    $s = Get-Content $UpgFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $left = @($s.items | Where-Object { $id -ne '*' -and $_.id -ne $id })
    ConvertTo-Json -InputObject ([ordered]@{ at = $s.at; items = $left }) -Depth 4 | Set-Content -Path $UpgFile -Encoding UTF8
  } catch {}
}

function Get-ModulesPayload {
  $out = New-Object System.Collections.Generic.List[object]
  foreach ($m in $Modules) {
    $last = $null; if ($State.last.ContainsKey($m.id)) { $last = $State.last[$m.id] }
    $steps = @($m.apply -split "`n" | Where-Object { $_ -match '^\s*(SetReg|DelReg|powercfg|ipconfig|netsh|Stop-Service|Set-Service|Start-Service|Checkpoint-Computer|Enable-ComputerRestore|Get-ChildItem)' }).Count
    $out.Add([ordered]@{ id = $m.id; name = $m.name; cat = $m.cat; kind = $m.kind; desc = $m.desc; note = $m.note; steps = [math]::Max(1, $steps)
      on = [bool]$State.applied[$m.id]; last = $last })
  }
  return ,($out.ToArray())
}

# ---------------------------------------------------------------------------
# HTTP
# ---------------------------------------------------------------------------
function Send-Text($ctx, [int]$code, [string]$body, [string]$type = 'application/json; charset=utf-8') {
  $bytes = [Text.Encoding]::UTF8.GetBytes($body)
  $r = $ctx.Response
  $r.StatusCode = $code
  $r.ContentType = $type
  $r.Headers['Cache-Control'] = 'no-store'
  $r.ContentLength64 = $bytes.Length
  $r.OutputStream.Write($bytes, 0, $bytes.Length)
  $r.OutputStream.Close()
}
function Read-Body($req) {
  try { return ((New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json) } catch { return $null }
}
function Send-Json($ctx, [int]$code, $obj) { Send-Text $ctx $code (ConvertTo-Json -InputObject $obj -Depth 6 -Compress) }

# Port libre
if ($Port -le 0) {
  $tcp = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
  $tcp.Start(); $Port = $tcp.LocalEndpoint.Port; $tcp.Stop()
}
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
try { $listener.Start() } catch {
  Write-Host "[!] Impossible de démarrer le serveur : $($_.Exception.Message)"; Read-Host 'Entrée pour quitter'; exit 1
}
$Url = "http://127.0.0.1:$Port/?t=$Token"
$GoodHosts = @("127.0.0.1:$Port", "localhost:$Port")

Write-Host ('=' * 56)
Write-Host '  M2L OPTI — BUFFER  |  made by vxng' -ForegroundColor Magenta
Write-Host ('=' * 56)
Write-Host ("  Mode   : " + $(if ($Demo) { 'DÉMO (aucune modification)' } else { 'RÉEL' }))
Write-Host ("  Admin  : " + $(if ($IsAdmin) { 'oui' } else { 'non' }))
Write-Host  "  Adresse: $Url"
Write-Host  '  Ferme cette fenêtre (ou le bouton Quitter) pour arrêter.'

if (-not $NoBrowser) {
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($edge) {
    $prof = Join-Path $Root '.edge_profile'
    Start-Process -FilePath $edge -ArgumentList @("--app=$Url", '--window-size=1440,900', "--user-data-dir=`"$prof`"", '--no-first-run')
  } else { Start-Process $Url }
}

$running = $true
while ($running -and $listener.IsListening) {
  try { $ctx = $listener.GetContext() } catch { break }
  try {
    $req = $ctx.Request
    $path = $req.Url.AbsolutePath
    if ($GoodHosts -notcontains $req.Headers['Host']) { Send-Json $ctx 403 @{ error = 'hôte refusé' }; continue }

    if ($req.HttpMethod -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
      Send-Text $ctx 200 ([IO.File]::ReadAllText($UiFile, [Text.Encoding]::UTF8)) 'text/html; charset=utf-8'; continue
    }
    if ($req.HttpMethod -eq 'GET' -and $path -match '^/([a-z0-9_-]+)\.(js|css)$') {
      $stem = $Matches[1]; $ext = $Matches[2]
      $f = Join-Path $Root "ui\$stem.$ext"
      if (Test-Path -LiteralPath $f) {
        $type = if ($ext -eq 'js') { 'text/javascript; charset=utf-8' } else { 'text/css; charset=utf-8' }
        Send-Text $ctx 200 ([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8)) $type; continue
      }
    }
    if ($req.Headers['X-Token'] -ne $Token) { Send-Json $ctx 403 @{ error = 'accès refusé' }; continue }

    switch ("$($req.HttpMethod) $path") {
      'GET /api/state' {
        Send-Json $ctx 200 ([ordered]@{ modules = (Get-ModulesPayload); info = $SysInfo; admin = $IsAdmin; demo = [bool]$Demo; version = $Version })
      }
      'GET /api/stats' { Send-Json $ctx 200 (Get-Stats) }
      'POST /api/run' {
        $body = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
        $id = [string]$body.id; $action = [string]$body.action
        if (-not $ModById.ContainsKey($id) -or @('apply', 'revert') -notcontains $action) { Send-Json $ctx 400 @{ error = 'module ou action inconnu' }; break }
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        Write-Host ("  > {0} {1}" -f $id, $action)
        $res = Invoke-Module $id $action
        if ($res.ok) {
          $State.last[$id] = (Get-Date).ToString('dd/MM HH:mm')
          if ($ModById[$id].kind -eq 'toggle') { $State.applied[$id] = ($action -eq 'apply') }
          Save-State
        }
        $okTxt = if ($res.ok) { 'OK' } else { 'ERREUR' }
        Write-BufLog ("$id $action $okTxt | " + (($res.lines | Select-Object -Last 6) -join ' | '))
        $last = $null; if ($State.last.ContainsKey($id)) { $last = $State.last[$id] }
        Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines | Select-Object -Last 30); on = [bool]$State.applied[$id]; last = $last })
      }
      'POST /api/diag' {
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L Opti en administrateur.' }; break }
        $res = if ($Demo) { @{ ok = $true; lines = @('[démo] Exporté dans le dossier « M2L support » du Bureau') } } else { Export-Support }
        Write-BufLog ("support export | " + ($res.lines -join ' | '))
        Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines) })
      }
      'GET /api/diag' {
        Write-Host '  > diagnostic'
        Send-Json $ctx 200 (Get-Diag)
      }
      'GET /api/windhawk' { Send-Json $ctx 200 (Get-Windhawk) }

      # --- Game Booster ---
      'GET /api/booster' { Send-Json $ctx 200 (Get-Booster) }
      'POST /api/booster' {
        $b = Read-Body $req
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        $res = switch ([string]$b.action) {
          'start' { Start-Boost $b }
          'stop'  { Stop-Boost ([bool]$b.relaunch) }
          'purge' { @{ ok = $true; lines = @(Invoke-Purge) } }
          default { @{ ok = $false; lines = @('action inconnue') } }
        }
        Write-BufLog ("booster $($b.action) | " + ($res.lines -join ' | '))
        Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines); state = (Get-Booster) })
      }

      # --- Nettoyage + démarrage ---
      'GET /api/clean' { Send-Json $ctx 200 ([ordered]@{ cats = @(Get-CleanScan) }) }
      'POST /api/clean' {
        $b = Read-Body $req
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        $res = Invoke-Clean @($b.ids)
        Write-BufLog ("clean | " + ($res.lines -join ' | '))
        Send-Json $ctx 200 ([ordered]@{ ok = $true; log = @($res.lines); total = $res.total; cats = @(Get-CleanScan) })
      }
      'GET /api/startup' { Send-Json $ctx 200 ([ordered]@{ items = @(Get-Startup) }) }
      'POST /api/startup' {
        $b = Read-Body $req
        $ok = Set-Startup ([string]$b.scope) ([string]$b.kind) ([string]$b.name) ([bool]$b.on)
        Write-BufLog ("startup $($b.name) -> $($b.on) $ok")
        Send-Json $ctx 200 ([ordered]@{ ok = $ok; items = @(Get-Startup) })
      }

      # --- Applis + debloat ---
      'GET /api/apps' { Send-Json $ctx 200 (Get-Apps) }
      'POST /api/apps' {
        $b = Read-Body $req; $id = [string]$b.id
        if (-not ($AppCatalog | Where-Object { $_.id -eq $id })) { Send-Json $ctx 400 @{ error = 'appli inconnue' }; break }
        $jid = Start-M2LJob "Installation de $id" "winget install --id $id --exact --silent --accept-source-agreements --accept-package-agreements" $null
        if (-not $jid) { Send-Json $ctx 409 @{ error = 'Une tâche est déjà en cours.' }; break }
        Send-Json $ctx 200 ([ordered]@{ job = $jid })
      }
      'GET /api/debloat' { Send-Json $ctx 200 ([ordered]@{ items = @(Get-Debloat) }) }
      'POST /api/debloat' {
        $b = Read-Body $req
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        $jid = Start-Debloat @($b.idx)
        if (-not $jid) { Send-Json $ctx 409 @{ error = 'Rien à supprimer, ou une tâche est déjà en cours.' }; break }
        Send-Json $ctx 200 ([ordered]@{ job = $jid })
      }

      # --- Matériel + réparation ---
      'GET /api/hw' { Send-Json $ctx 200 (Get-Hw) }
      'GET /api/hwlive' { Send-Json $ctx 200 (Get-HwLive) }
      'GET /api/repairs' {
        Send-Json $ctx 200 ([ordered]@{ items = @($Repairs.Keys | ForEach-Object { [ordered]@{ id = $_; name = $Repairs[$_].n; desc = $Repairs[$_].d } }) })
      }
      'POST /api/repair' {
        $b = Read-Body $req; $id = [string]$b.id
        if (-not $Repairs.Contains($id)) { Send-Json $ctx 400 @{ error = 'réparation inconnue' }; break }
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        $r = $Repairs[$id]
        $jid = Start-M2LJob $r.n $r.exe $r.ps
        if (-not $jid) { Send-Json $ctx 409 @{ error = 'Une tâche est déjà en cours.' }; break }
        Write-BufLog "repair $id"
        Send-Json $ctx 200 ([ordered]@{ job = $jid })
      }
      'GET /api/health' { Write-Host '  > scan sante'; Send-Json $ctx 200 (Get-Health) }
      'POST /api/health' {
        $b = Read-Body $req; $id = [string]$b.id
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L Opti en administrateur.' }; break }
        $res = Invoke-HealthFix $id
        Write-BufLog ("health-fix $id | " + ($res.lines -join ' | '))
        Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines) })
      }
      'GET /api/drivers' { Send-Json $ctx 200 ([ordered]@{ gpu = (Get-GpuDriverInfo); scan = (Get-DriverScan) }) }
      'POST /api/drivers' {
        $b = Read-Body $req
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L Opti en administrateur.' }; break }
        switch ([string]$b.action) {
          'scan'    { $jid = Start-DriverScan; if ($jid) { Send-Json $ctx 200 ([ordered]@{ job = $jid }) } else { Send-Json $ctx 409 @{ error = 'Une tâche est déjà en cours.' } } }
          'install' { $jid = Start-DriverInstall @($b.ids); if ($jid) { $sc = Get-DriverScan; $names = @(@($sc.items) | Where-Object { @($b.ids) -contains $_.id } | ForEach-Object { $_.title }); Write-BufLog ("drivers install $(@($b.ids).Count) | " + ($names -join ' | ')); Send-Json $ctx 200 ([ordered]@{ job = $jid }) } else { Send-Json $ctx 409 @{ error = 'Rien à installer, ou une tâche est déjà en cours.' } } }
          'gpu'     { $res = Invoke-GpuTool; Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines) }) }
          default   { Send-Json $ctx 400 @{ error = 'action inconnue' } }
        }
      }
      'GET /api/upgrades' { Send-Json $ctx 200 ([ordered]@{ winget = ($Demo -or [bool](Get-Command winget -ErrorAction SilentlyContinue)); scan = (Get-Upgrades) }) }
      'POST /api/upgrades' {
        $b = Read-Body $req
        if (-not $Demo -and -not $IsAdmin) { Send-Json $ctx 403 @{ error = 'Lance M2L Opti en administrateur.' }; break }
        $jid = switch ([string]$b.action) {
          'scan' { Start-UpgradeScan }
          'one'  { Start-UpgradeInstall ([string]$b.id) }
          'all'  { Start-UpgradeInstall '*' }
          'done' { Remove-UpgradeItem ([string]$b.id); 'ok' }
          default { $null }
        }
        if ($jid -eq 'ok') { Send-Json $ctx 200 @{ ok = $true } }
        elseif ($jid) { Write-BufLog "upgrades $($b.action) $($b.id)"; Send-Json $ctx 200 ([ordered]@{ job = $jid }) }
        else { Send-Json $ctx 409 @{ error = 'Une tâche est déjà en cours, ou logiciel introuvable.' } }
      }
      'GET /api/job' { Send-Json $ctx 200 (Get-M2LJob ([string]$req.QueryString['id'])) }
      'POST /api/windhawk' {
        $body = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
        $action = [string]$body.action
        if (@('install', 'open') -notcontains $action) { Send-Json $ctx 400 @{ error = 'action inconnue' }; break }
        if (-not $Demo -and -not $IsAdmin -and $action -eq 'install') { Send-Json $ctx 403 @{ error = 'Lance M2L_Buffer.bat en administrateur.' }; break }
        Write-Host "  > windhawk $action"
        $res = Invoke-Windhawk $action
        Write-BufLog ("windhawk $action " + $(if ($res.ok) { 'OK' } else { 'ERREUR' }) + ' | ' + ($res.lines -join ' | '))
        Send-Json $ctx 200 ([ordered]@{ ok = $res.ok; log = @($res.lines); state = (Get-Windhawk) })
      }
      'POST /api/quit' { Send-Json $ctx 200 @{ ok = $true }; $running = $false }
      default { Send-Json $ctx 404 @{ error = 'introuvable' } }
    }
  } catch {
    Write-Host "[!] $($_.Exception.Message)"
    try { Send-Json $ctx 500 @{ error = $_.Exception.Message } } catch {}
  }
}
$listener.Stop()
