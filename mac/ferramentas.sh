#!/bin/bash
# Prepara vendor/ com yt-dlp, ffmpeg, ffprobe e qjs (QuickJS, usado no YouTube), para o Drop não depender do Homebrew.
# Uso: ./ferramentas.sh   (só precisa rodar de novo para trocar de versão)
set -euo pipefail
cd "$(dirname "$0")"; ROOT=$PWD
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export MACOSX_DEPLOYMENT_TARGET=26.0
get() { curl -fsSL --retry 2 -o "$WORK/$2" "$1"; echo "$3  $WORK/$2" | shasum -a 256 -c -; }

get https://bellard.org/quickjs/quickjs-2026-06-04.tar.xz quickjs.txz \
    b376e839b322978313d929fd20663b11ba58b75df5a46c126dd19ea2fa70ad2a
get https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz lame.tgz \
    9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
get https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz ffmpeg.txz \
    1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
get https://github.com/yt-dlp/yt-dlp/releases/download/2026.12.12/yt-dlp_macos yt-dlp_macos \
    1f5896e8d8f6a29c97ce1b9831923284cbe852d086a52b9d7286065e5bbed619
mkdir -p vendor; cp "$WORK/yt-dlp_macos" vendor/; chmod +x vendor/yt-dlp_macos

mkdir "$WORK/quickjs" "$WORK/lame" "$WORK/ffmpeg"
tar xf "$WORK/quickjs.txz" -C "$WORK/quickjs" --strip-components 1
tar xf "$WORK/lame.tgz" -C "$WORK/lame" --strip-components 1
tar xf "$WORK/ffmpeg.txz" -C "$WORK/ffmpeg" --strip-components 1

make -C "$WORK/quickjs" -j6 qjs >/dev/null 2>&1

cd "$WORK/lame"
./configure --prefix="$WORK/out" --disable-shared --enable-static --disable-frontend --disable-decoder >/dev/null
make -j6 >/dev/null 2>&1 && make install >/dev/null 2>&1

# Só junta, converte para MP3/M4A e trata legendas e capas; não recodifica vídeo. Licença: LGPL.
cd "$WORK/ffmpeg"
./configure --prefix="$WORK/out" --disable-autodetect --enable-zlib --enable-securetransport --enable-audiotoolbox \
    --enable-libmp3lame --disable-ffplay --disable-doc --disable-debug --disable-shared --enable-static \
    --extra-cflags="-I$WORK/out/include" --extra-ldflags="-L$WORK/out/lib" >/dev/null
make -j6 >/dev/null 2>"$WORK/erro" || { tail -20 "$WORK/erro"; exit 1; }
strip ffmpeg ffprobe "$WORK/quickjs/qjs"
cp ffmpeg ffprobe "$WORK/quickjs/qjs" "$ROOT/vendor/"
ls -lh "$ROOT/vendor"
