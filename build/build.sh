#!/usr/bin/env bash
# Construit « M2L Opti Setup <version>.exe » dans dist/.  Usage : bash build/build.sh 1.1.4
# made by vxng
set -euo pipefail
V="${1:?numéro de version manquant (ex. 1.1.4)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAKENSIS="${MAKENSIS:-makensis}"
ELECTRON_VERSION="45.3.2"

rm -rf "$ROOT/work" "$ROOT/dist"
mkdir -p "$ROOT/work/stage/engine" "$ROOT/dist"
cp "$ROOT"/app/{main.js,preload.js,splash.html,icon.png,icon.ico,package.json,update-config.json} "$ROOT/work/stage/"
node -e "const f='$ROOT/work/stage/package.json',p=require(f);p.version='$V';require('fs').writeFileSync(f,JSON.stringify(p,null,2))"
cp "$ROOT/engine/server.ps1" "$ROOT/work/stage/engine/"
cp -r "$ROOT/engine/ui" "$ROOT/work/stage/engine/ui"

cd "$ROOT/work"
npm init -y >/dev/null
npm i --no-audit --no-fund --silent @electron/packager@20.3.1 resedit@2.0.3 pe-library@1
npx electron-packager stage "M2L Opti" --platform=win32 --arch=x64 --electron-version="$ELECTRON_VERSION" \
  --out=out --overwrite --asar --extra-resource=stage/engine --app-version="$V"
cp "$ROOT/build/patch.mjs" "$ROOT/work/patch.mjs"
node patch.mjs "out/M2L Opti-win32-x64/M2L Opti.exe" "$ROOT/app/icon.ico" "$V"
( cd "out/M2L Opti-win32-x64/locales" && ls | grep -v -E '^(fr|en-US)\.pak$' | xargs -r rm -f )
mv "out/M2L Opti-win32-x64" "out/M2L Opti"

"$MAKENSIS" -V2 -DVERSION="$V" -DSRC="$ROOT/work/out/M2L Opti" -DICON="$ROOT/app/icon.ico" \
  -DASSETS="$ROOT/build" -DOUTDIR="$ROOT/dist" "$ROOT/build/installer.nsi"
ls -la "$ROOT/dist"
