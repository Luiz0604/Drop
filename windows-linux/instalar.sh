#!/bin/sh
# Instala o Drop só para o seu usuário e cria o atalho no menu. Não precisa de senha.
set -e
cd "$(dirname "$0")"
D="${XDG_DATA_HOME:-$HOME/.local/share}"
mkdir -p "$HOME/.local/opt" "$D/applications"
rm -rf "$HOME/.local/opt/drop.novo"
cp -R . "$HOME/.local/opt/drop.novo"
rm -rf "$HOME/.local/opt/drop"
mv "$HOME/.local/opt/drop.novo" "$HOME/.local/opt/drop"
cat > "$D/applications/drop.desktop" <<F
[Desktop Entry]
Type=Application
Name=Drop
Comment=Baixar vídeos e áudios
Exec="$HOME/.local/opt/drop/Drop" %u
Icon=$HOME/.local/opt/drop/drop.png
Categories=AudioVideo;Network;
F
echo "Pronto: procure por Drop no menu de aplicativos."
