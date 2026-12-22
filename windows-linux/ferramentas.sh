#!/bin/bash
# Prepara vendor/win-x64 e vendor/linux-x64: yt-dlp, QuickJS, ffmpeg e ffprobe.
# Roda no Mac; o ffmpeg é compilado para os dois sistemas com o zig.
set -euo pipefail
cd "$(dirname "$0")"; ROOT=$PWD
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
CACHE=${DROP_CACHE:-$WORK}   # opcional: pasta para não baixar de novo
get() { [ -f "$CACHE/$2" ] || curl -fsSL --retry 2 -o "$CACHE/$2" "$1"; [ "$CACHE" = "$WORK" ] || cp "$CACHE/$2" "$WORK/$2"; echo "$3  $WORK/$2" | shasum -a 256 -c -; }
mkdir -p vendor/win-x64 vendor/linux-x64

Y=https://github.com/yt-dlp/yt-dlp/releases/download/2026.12.12
get $Y/yt-dlp.exe yt.exe 4ecf269cf8d492df9a1e5c8b52658a2b531bb18cb7739045229707fa3d8c76b6
get $Y/yt-dlp_linux yt 57fb976d662123be366065e364f0f4a8924007c2988c7b1ca3b309201333cc7a
Q=https://github.com/quickjs-ng/quickjs/releases/download/v0.18.0
get $Q/qjs-windows-x86_64.exe qjs.exe ff03398d74ea6e6bd3a8e58058f7003225abcac229d7d57775b7aaae812a49c7
get $Q/qjs-linux-x86_64 qjs 85ded23b9fabe8c1644fc40a8d2bbdd71157affcbd807359c618cc717ee24d7d
get https://ziglang.org/download/0.17.1/zig-aarch64-macos-0.17.1.tar.xz zig.txz 75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d
get https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz lame.tgz 9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
get https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz ffmpeg.txz 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
get https://zlib.net/zlib-1.4.tar.gz zlib.tgz 02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584
mkdir "$WORK/zig"; tar xf "$WORK/zig.txz" -C "$WORK/zig" --strip-components 1

build() { # pasta alvo-zig host-autoconf so-ffmpeg opções
    local OUT=$ROOT/vendor/$1 B=$WORK/$1; mkdir -p "$B/bin"
    printf '#!/bin/sh\nexec "%s" cc -target %s -fno-sanitize=undefined "$@"\n' "$WORK/zig/zig" "$2" > "$B/bin/cc"
    for t in ar ranlib; do printf '#!/bin/sh\nexec "%s" %s "$@"\n' "$WORK/zig/zig" $t > "$B/bin/$t"; done
    chmod +x "$B"/bin/*
    for s in lame zlib ffmpeg; do mkdir "$B/$s"; tar xf "$WORK"/$s.t* -C "$B/$s" --strip-components 1; done
    ( cd "$B/zlib"; for c in adler32 crc32 deflate infback inffast inflate inftrees trees zutil compress uncompr; do "$B/bin/cc" -O2 -c $c.c -o $c.o; done
      mkdir -p "$B/out/include" "$B/out/lib"; "$B/bin/ar" rcs "$B/out/lib/libz.a" *.o; cp zlib.h zconf.h "$B/out/include" )
    ( cd "$B/lame"; ./configure --host=$3 --prefix="$B/out" CC="$B/bin/cc" AR="$B/bin/ar" RANLIB="$B/bin/ranlib" CFLAGS=-O2 \
        --disable-shared --enable-static --disable-frontend --disable-decoder
      # Compilação direta: o libtool confunde o zig com o compilador da Microsoft.
      cd libmp3lame; make vcsrevision.h
      flags() { sed -n "s/^VECTOR_$1_FLAGS = //p" vector/Makefile; }
      for c in *.c vector/xmm*.c vector/avx*.c; do
        case $c in vector/avx512*) f=$(flags AVX512);; vector/avx2*) f=$(flags AVX2);; vector/*) f=$(flags SSE2);; *) f=;; esac
        "$B/bin/cc" -O3 -ffast-math -DHAVE_CONFIG_H -I. -I.. -I../include -I../mpglib -Ivector $f -c $c -o $(basename $c .c).o || exit 1
      done
      "$B/bin/ar" rcs "$B/out/lib/libmp3lame.a" *.o; mkdir -p "$B/out/include/lame"; cp ../include/lame.h "$B/out/include/lame/" ) >"$B/lame.log" 2>&1 || { tail -20 "$B/lame.log"; exit 1; }
    ( cd "$B/ffmpeg"; ./configure --prefix="$B/out" --enable-cross-compile --arch=x86_64 --target-os=$4 --cc="$B/bin/cc" --ar="$B/bin/ar" \
        --ranlib="$B/bin/ranlib" --disable-x86asm --disable-autodetect --enable-zlib --enable-libmp3lame --disable-ffplay --disable-doc \
        --disable-stripping --extra-cflags="-I$B/out/include" --extra-ldflags="-L$B/out/lib -s" $5; make -j5 ) >"$B/ff.log" 2>&1 \
        || { tail -25 "$B/ff.log"; tail -15 "$B/ffmpeg/ffbuild/config.log"; exit 1; }
    cp "$B"/ffmpeg/ffmpeg$6 "$B"/ffmpeg/ffprobe$6 "$OUT/"
}
build win-x64 x86_64-windows-gnu x86_64-w64-mingw32 mingw32 "--enable-schannel" .exe & W=$!
build linux-x64 x86_64-linux-musl x86_64-linux-musl linux "--extra-ldexeflags=-static" "" & L=$!
wait $W; wait $L
cp "$WORK/yt.exe" vendor/win-x64/yt-dlp.exe; cp "$WORK/qjs.exe" vendor/win-x64/qjs.exe
for d in win-x64 linux-x64; do echo 2026.12.12 > vendor/$d/versao.txt; done
cp "$WORK/yt" vendor/linux-x64/yt-dlp; cp "$WORK/qjs" vendor/linux-x64/qjs; chmod +x vendor/linux-x64/*
ls -lh vendor/*
