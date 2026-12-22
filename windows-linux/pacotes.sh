#!/bin/bash
# Gera dist/Drop-Windows-x64.zip e dist/Drop-Linux-x64.tar.gz (roda no Mac, com o .NET 10).
set -euo pipefail
cd "$(dirname "$0")"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
rm -rf dist
for t in win-x64:Drop-Windows-x64 linux-x64:Drop-Linux-x64; do
    rid=${t%%:*} name=${t##*:}
    dotnet publish Drop.csproj -c Release -r $rid -o "dist/$name" -v quiet
    rm -f "dist/$name"/*.pdb
    mkdir "dist/$name/tools"; cp vendor/$rid/* "dist/$name/tools/"
    cp LEIAME.md "dist/$name/LEIAME.txt"
    [ ! -d ../licenses ] || cp -R ../licenses "dist/$name/licenses"   # existe só no repositório
done
cp Assets/drop.png instalar.sh dist/Drop-Linux-x64/; chmod +x dist/Drop-Linux-x64/{Drop,instalar.sh} dist/Drop-Linux-x64/tools/*
cd dist
zip -qryX Drop-Windows-x64.zip Drop-Windows-x64
COPYFILE_DISABLE=1 tar --no-xattrs --uid 0 --gid 0 --uname root --gname root -czf Drop-Linux-x64.tar.gz Drop-Linux-x64
ls -lh *.zip *.gz; du -sh Drop-Windows-x64 Drop-Linux-x64
