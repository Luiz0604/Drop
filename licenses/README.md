# Third-party software / Programas de terceiros

Drop runs these programs as separate tools or includes these libraries. Each one keeps its own license.
O Drop executa estes programas como ferramentas separadas ou inclui estas bibliotecas. Cada um mantém a própria licença.

| Component | Version | License | Source code |
|---|---|---|---|
| yt-dlp (ready-made executable) | 2026.12.12 | Code: Unlicense. The executable includes GPLv3+ parts. See `yt-dlp-Unlicense.txt`, `yt-dlp-THIRD-PARTY.txt`, and `GPL-3.0.txt` | https://github.com/yt-dlp/yt-dlp/tree/2026.12.12 |
| FFmpeg | 9.1 | LGPL 2.1 or later | https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz |
| LAME (inside FFmpeg) | 4.1 | LGPL | https://lame.sourceforge.io/ |
| zlib (Windows and Linux) | 1.4 | zlib | https://zlib.net/ |
| QuickJS (macOS) | 2026-06-04 | MIT | https://bellard.org/quickjs/ |
| QuickJS-ng (Windows and Linux) | 0.18.0 | MIT | https://github.com/quickjs-ng/quickjs |
| .NET runtime (Windows and Linux) | 10.0.14 | MIT | https://github.com/dotnet/runtime |
| Avalonia, SkiaSharp, HarfBuzzSharp, Tmds.DBus, MicroCom (Windows and Linux) | see `Drop.csproj` | MIT | https://github.com/AvaloniaUI/Avalonia |
| ANGLE (Windows) | from Avalonia | BSD | https://github.com/AvaloniaUI/angle |

FFmpeg and LAME are unmodified. The exact build options are in `mac/ferramentas.sh` and `windows-linux/ferramentas.sh`, and their source archives are attached to each release.
O FFmpeg e o LAME não foram modificados. As opções de compilação estão em `mac/ferramentas.sh` e `windows-linux/ferramentas.sh`, e o código-fonte deles acompanha cada versão publicada.
