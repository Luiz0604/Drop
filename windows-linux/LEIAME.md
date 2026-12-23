# Drop para Windows e Linux (64 bits, Intel/AMD)

Baixador de vídeo e áudio. yt-dlp, ffmpeg e QuickJS vão junto; não é preciso instalar o .NET.

## Windows 10 (1809) ou mais novo
1. Extraia o .zip inteiro para uma pasta sua (por exemplo, Documentos) e abra `Drop.exe`. Não abra de dentro do .zip.
2. Como o app não tem assinatura paga, o SmartScreen pode avisar: Mais informações → Executar assim mesmo.
3. O navegador do Drop usa o WebView2 da Microsoft, que já vem no Windows 11 e na maioria dos Windows 10.

## Linux (Ubuntu 22.04, Fedora 38 ou mais novos, com janela X11 ou XWayland)
1. Extraia o .tar.gz e abra `Drop`, ou rode `./instalar.sh` para criar o atalho no menu.
2. O navegador do Drop precisa do WebKitGTK 4.1. Ubuntu/Debian: `sudo apt install libwebkit2gtk-4.1-0`. Fedora: `sudo dnf install webkit2gtk4.1`.

## Uso
- Cole um link e clique na seta. O botão de lista mostra o que há em um canal, playlist ou página, para escolher vários.
- Legendas: escolha o idioma ao lado; o padrão fica em Ajustes.
- Pasta: a de cada download fica no botão "Pasta"; playlists lembram a própria pasta.
- Playlist inteira: escolha como nomear ("01 - Vídeo", "Playlist - Vídeo", "Playlist - 01 - Vídeo" ou só o nome) e se cria subpasta.
- Só um trecho: ligue o botão e preencha início e fim (`10:00`, `1:02:03` ou segundos); um dos dois pode ficar vazio. Vale só para o próximo link e não para playlists. O começo pode vir alguns segundos antes em arquivos MKV. Com legenda, o ajuste do tempo depende de o site oferecer VTT.
- Capítulos: manter as marcas (padrão), tirar, ou salvar um arquivo por capítulo numa subpasta, além do vídeo inteiro.
- Só os novos (com Playlist inteira ligada): baixa apenas o que ainda não baixou daquela playlist ou canal, naquele formato, mesmo que o arquivo tenha sido apagado. No Histórico, o botão de setas procura vídeos novos. Em canais, que listam do mais novo para o mais antigo, a numeração recomeça a cada busca; use nomes sem número.
- Limite de velocidade: em Ajustes; vale para cada download. Trechos não seguem o limite.
- Português ou inglês: Ajustes → Idioma do app (Settings → App language).
- Globo: navegador próprio, com login separado dos outros navegadores. Quando um site exige conta, o login feito nele também vale para os links colados.
- Motor (yt-dlp): a cada abertura o Drop procura uma versão mais nova, confere o arquivo oficial e instala. Ficam guardadas a original e as 4 baixadas mais novas. Se um site parar de funcionar depois disso: Ajustes → Motor → escolha uma versão anterior.
- No Windows, o Chrome e o Edge não deixam outros programas ler o login; use o navegador do Drop ou o Firefox.
- Vídeos com DRM (Netflix etc.) não são suportados.

## Compilar (no Mac)
`./ferramentas.sh` prepara `vendor/`; `./pacotes.sh` gera os pacotes em `dist/`.

Licenças: yt-dlp (código em Unlicense; o executável pronto inclui partes GPLv3+), ffmpeg e LAME (LGPL), QuickJS-ng, .NET e Avalonia (MIT). Versões e endereços do código-fonte em `ferramentas.sh`.
