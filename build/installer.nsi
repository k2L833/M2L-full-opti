; M2L Opti — installateur Windows (made by vxng)
Unicode true
SetCompressor /SOLID lzma
RequestExecutionLevel admin
ManifestDPIAware true

!define APP      "M2L Opti"
!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!define EXE      "M2L Opti.exe"
!ifndef SRC
  !error "SRC manquant"
!endif
!ifndef ICON
  !error "ICON manquant"
!endif
!ifndef ASSETS
  !error "ASSETS manquant"
!endif
!ifndef OUTDIR
  !define OUTDIR "."
!endif
!define UNKEY    "Software\Microsoft\Windows\CurrentVersion\Uninstall\M2LOpti"

Name "${APP}"
Caption "${APP} — Installation"
OutFile "${OUTDIR}/M2L Opti Setup ${VERSION}.exe"
InstallDir "$PROGRAMFILES64\${APP}"
InstallDirRegKey HKLM "${UNKEY}" "InstallLocation"
BrandingText "made by vxng"

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "Installation de ${APP}"
VIAddVersionKey "CompanyName" "vxng"
VIAddVersionKey "LegalCopyright" "made by vxng"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"

!include "MUI2.nsh"
!include "x64.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
Var OldVer
Var OldUninst
Var OldDir
Var HadTask
Var IsUpdate

!define MUI_ICON "${ICON}"
!define MUI_UNICON "${ICON}"
!define MUI_ABORTWARNING
!define MUI_WELCOMEFINISHPAGE_BITMAP "${ASSETS}/welcome.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "${ASSETS}/welcome.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "${ASSETS}/header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "${ASSETS}/header.bmp"

!define MUI_WELCOMEPAGE_TITLE "Bienvenue dans l'installation de ${APP}"
!define MUI_WELCOMEPAGE_TEXT "${APP} optimise ton PC Windows : réglages de performance, Game Booster, nettoyage, applis, matériel et diagnostic.$\r$\n$\r$\nToutes les optimisations réglables peuvent être annulées depuis l'application.$\r$\n$\r$\nClique sur Suivant pour continuer."
!define MUI_FINISHPAGE_TITLE "${APP} est installé"
!define MUI_FINISHPAGE_TEXT "Un raccourci a été créé sur ton Bureau et dans le menu Démarrer.$\r$\n$\r$\nConseil : dans M2L Opti, commence par le module « Point de restauration »."
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Lancer ${APP}"
!define MUI_FINISHPAGE_RUN_FUNCTION LaunchApp

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_UNPAGE_FINISH

!insertmacro MUI_LANGUAGE "French"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "${APP} nécessite Windows 64 bits."
    Abort
  ${EndIf}
  SetRegView 64
  ; Mode mise à jour (lancé par l'appli) : /UPDATE
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/UPDATE" $1
  ${IfNot} ${Errors}
    StrCpy $IsUpdate "1"
  ${EndIf}
  ; Ancienne version installée ?
  ReadRegStr $OldVer HKLM "${UNKEY}" "DisplayVersion"
  ReadRegStr $OldUninst HKLM "${UNKEY}" "UninstallString"
  ReadRegStr $OldDir HKLM "${UNKEY}" "InstallLocation"
  ${If} $OldVer != ""
  ${AndIfNot} ${Silent}
    MessageBox MB_OKCANCEL|MB_ICONINFORMATION "${APP} $OldVer est déjà installé.$\r$\n$\r$\nIl va être désinstallé automatiquement puis remplacé par la version ${VERSION}. Tes réglages sont conservés." IDOK m2l_ok
    Abort
    m2l_ok:
  ${EndIf}
FunctionEnd

Function .onVerifyInstDir
  ; Le dossier doit se terminer par « M2L Opti » (protège la désinstallation)
  StrCpy $0 "$INSTDIR" 8 -8
  ${If} $0 != "M2L Opti"
    Abort
  ${EndIf}
FunctionEnd

Function un.onInit
  SetRegView 64
FunctionEnd

Function LaunchApp
  ; L'installateur tourne déjà en admin : l'appli hérite des droits
  Exec '"$INSTDIR\${EXE}"'
FunctionEnd

Section "Installation" SecMain
  SectionIn RO
  DetailPrint "Fermeture de ${APP} s'il est ouvert…"
  nsExec::Exec 'taskkill /f /t /im "${EXE}"'
  Pop $0
  Sleep 500

  ; Garde le lancement au démarrage de Windows s'il était activé
  StrCpy $HadTask "0"
  nsExec::Exec 'schtasks /Query /TN "M2L Opti"'
  Pop $0
  ${If} $0 == "0"
    StrCpy $HadTask "1"
    nsExec::Exec 'cmd /c schtasks /Query /TN "M2L Opti" /XML > "$TEMP\m2l_task.xml"'
    Pop $0
  ${EndIf}

  ; Désinstalle automatiquement l'ancienne version
  ${If} $OldUninst != ""
    DetailPrint "Désinstallation de ${APP} $OldVer…"
    StrCpy $1 $OldUninst
    ; retire les guillemets autour du chemin
    StrCpy $2 $1 1
    ${If} $2 == '"'
      StrCpy $1 $1 "" 1
      StrCpy $1 $1 -1
    ${EndIf}
    ${If} ${FileExists} "$1"
      ${If} $OldDir == ""
        StrCpy $OldDir $INSTDIR
      ${EndIf}
      ExecWait '"$1" /S _?=$OldDir'
      Delete "$1"
      ; sécurité : on ne supprime que un dossier « M2L Opti »
      StrCpy $3 "$OldDir" 8 -8
      ${If} $3 == "M2L Opti"
        RMDir /r "$OldDir"
      ${EndIf}
    ${EndIf}
    DetailPrint "Ancienne version retirée."
  ${EndIf}
  RMDir /r "$INSTDIR\resources"
  RMDir /r "$INSTDIR\locales"

  SetOutPath "$INSTDIR"
  File /r "${SRC}/*"
  File "/oname=$INSTDIR\m2l.ico" "${ICON}"

  WriteUninstaller "$INSTDIR\Désinstaller ${APP}.exe"

  ; Raccourcis
  CreateShortCut "$DESKTOP\${APP}.lnk" "$INSTDIR\${EXE}" "" "$INSTDIR\m2l.ico" 0
  CreateDirectory "$SMPROGRAMS\${APP}"
  CreateShortCut "$SMPROGRAMS\${APP}\${APP}.lnk" "$INSTDIR\${EXE}" "" "$INSTDIR\m2l.ico" 0
  CreateShortCut "$SMPROGRAMS\${APP}\${APP} (démo, ne modifie rien).lnk" "$INSTDIR\${EXE}" "--demo" "$INSTDIR\m2l.ico" 0
  CreateShortCut "$SMPROGRAMS\${APP}\Désinstaller ${APP}.lnk" "$INSTDIR\Désinstaller ${APP}.exe"

  ; Programmes et fonctionnalités
  WriteRegStr HKLM "${UNKEY}" "DisplayName" "${APP}"
  WriteRegStr HKLM "${UNKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNKEY}" "Publisher" "vxng"
  WriteRegStr HKLM "${UNKEY}" "DisplayIcon" "$INSTDIR\m2l.ico"
  WriteRegStr HKLM "${UNKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNKEY}" "UninstallString" '"$INSTDIR\Désinstaller ${APP}.exe"'
  WriteRegStr HKLM "${UNKEY}" "QuietUninstallString" '"$INSTDIR\Désinstaller ${APP}.exe" /S'
  WriteRegDWORD HKLM "${UNKEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNKEY}" "NoRepair" 1
  WriteRegDWORD HKLM "${UNKEY}" "EstimatedSize" 310000

  ; Remet le lancement au démarrage
  ${If} $HadTask == "1"
    nsExec::Exec 'schtasks /Create /TN "M2L Opti" /XML "$TEMP\m2l_task.xml" /F'
    Pop $0
    Delete "$TEMP\m2l_task.xml"
  ${EndIf}

  ; Mise à jour silencieuse : relance l'appli
  ${If} $IsUpdate == "1"
    Exec '"$INSTDIR\${EXE}"'
  ${EndIf}
SectionEnd

Section "Uninstall"
  nsExec::Exec 'taskkill /f /t /im "${EXE}"'
  Pop $0
  nsExec::Exec 'schtasks /Delete /TN "M2L Opti" /F'
  Pop $0
  Sleep 500
  Delete "$DESKTOP\${APP}.lnk"
  RMDir /r "$SMPROGRAMS\${APP}"
  RMDir /r "$INSTDIR"
  DeleteRegKey HKLM "${UNKEY}"
  ; Les réglages Windows appliqués restent en place : annule-les dans l'appli avant de désinstaller si tu veux revenir en arrière.
SectionEnd
