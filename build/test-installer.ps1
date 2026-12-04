# Teste l'installateur M2L Opti sur un vrai Windows (robot GitHub). made by vxng
# Usage : powershell -File build/test-installer.ps1 -Setup "dist\M2L Opti Setup 1.4.0.exe" -Version 1.4.0
param([Parameter(Mandatory)][string]$Setup, [Parameter(Mandatory)][string]$Version)

$ErrorActionPreference = 'Continue'
$script:fail = 0
function Ok($m) { Write-Host "  OK     $m" -ForegroundColor Green }
function Ko($m) { Write-Host "  ECHEC  $m" -ForegroundColor Red; Write-Host "::error::$m"; $script:fail++ }
function Title($m) { Write-Host "`n== $m ==" -ForegroundColor Cyan }
$dir = "$env:ProgramFiles\M2L Opti"
$key = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\M2LOpti'
$exe = Join-Path $dir 'M2L Opti.exe'

Title 'Installation silencieuse'
$p = Start-Process -FilePath (Resolve-Path $Setup).Path -ArgumentList '/S' -Wait -PassThru
if (Test-Path $exe) { Ok "installé dans $dir (code $($p.ExitCode))" } else { Ko 'M2L Opti.exe absent après installation'; exit 1 }
$v = (Get-ItemProperty $key -ErrorAction SilentlyContinue).DisplayVersion
if ($v -eq $Version) { Ok "Programmes et fonctionnalités : version $v" } else { Ko "version enregistrée : '$v'" }
if (Test-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'M2L Opti.lnk')) { Ok 'raccourci Bureau' } else { Ko 'raccourci Bureau absent' }
if (Test-Path (Join-Path $dir 'resources\engine\server.ps1')) { Ok 'moteur présent' } else { Ko 'moteur absent' }
$fv = (Get-Item $exe).VersionInfo
if ($fv.ProductName -eq 'M2L Opti') { Ok "infos du .exe : $($fv.ProductName) $($fv.FileVersion) · $($fv.CompanyName)" } else { Ko "infos du .exe : '$($fv.ProductName)'" }

Title 'Lancement de l''application (mode démo)'
# Les robots GitHub n'ont ni écran ni carte graphique : on lance sans accélération graphique, avec le journal.
$log = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }) 'm2l-app.log'
$app = Start-Process -FilePath $exe -ArgumentList '--demo', '--disable-gpu', '--disable-gpu-compositing', '--enable-logging=file', "--log-file=`"$log`"" -PassThru
Start-Sleep 25
if (-not $app.HasExited) { Ok 'application ouverte depuis 25 s' } else {
  Ko ("application fermée (code 0x{0:X8})" -f $app.ExitCode)
  if (Test-Path $log) { $tail = (Get-Content $log -Tail 25) -join ' ⏎ '; Write-Host $tail; Write-Host "::error::Journal de l'appli : $tail" } else { Write-Host '::error::Aucun journal écrit' }
}
$eng = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'server\.ps1' })
if ($eng.Count) { Ok 'moteur lancé par l''application' } else { Ko 'moteur non lancé' }
& taskkill /f /t /im 'M2L Opti.exe' 2>&1 | Out-Null
Start-Sleep 3

Title 'Mise à jour par-dessus (remplacement automatique)'
$p = Start-Process -FilePath (Resolve-Path $Setup).Path -ArgumentList '/S' -Wait -PassThru
if ((Test-Path $exe) -and ((Get-ItemProperty $key -ErrorAction SilentlyContinue).DisplayVersion -eq $Version)) { Ok 'réinstallation propre' } else { Ko 'réinstallation' }

Title 'Désinstallation silencieuse'
$un = Get-ChildItem $dir -Filter 'D*sinstaller*.exe' | Select-Object -First 1
if (-not $un) { Ko 'désinstalleur absent' } else {
  Start-Process -FilePath $un.FullName -ArgumentList '/S' -Wait
  for ($i = 0; $i -lt 60 -and (Test-Path $exe); $i++) { Start-Sleep 1 }
  if (-not (Test-Path $exe)) { Ok 'fichiers supprimés' } else { Ko 'fichiers toujours présents' }
  if (-not (Test-Path $key)) { Ok 'entrée Programmes et fonctionnalités supprimée' } else { Ko 'entrée toujours présente' }
  if (-not (Test-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'M2L Opti.lnk'))) { Ok 'raccourci Bureau supprimé' } else { Ko 'raccourci toujours présent' }
}

Write-Host ''
if ($script:fail) { Write-Host "$($script:fail) ÉCHEC(S)" -ForegroundColor Red } else { Write-Host 'TOUT EST OK' -ForegroundColor Green; Write-Host "::notice::$(Split-Path $PSCommandPath -Leaf) : TOUT EST OK" }
exit $script:fail
