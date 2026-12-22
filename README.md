<div align="center">
<img src="windows-linux/Assets/drop.png" width="110" alt="Drop">

# Drop

**Video and audio downloader for macOS, Windows, and Linux**<br>
**Baixador de vídeo e áudio para macOS, Windows e Linux**

[English](#english) · [Português](#português) · [Download / Baixar](../../releases/latest)
</div>

---

## English

Paste a link, choose the format and quality, and Drop saves the file on your computer. It works with the many sites supported by [yt-dlp](https://github.com/yt-dlp/yt-dlp), and everything it needs is included.

<p align="center"><img src="docs/images/fila-en.png" width="640" alt="Drop's queue with four downloads"></p>

### Features

- MP4 video up to the quality you choose, or audio only as MP3 or M4A
- Subtitles in the language you choose, as a separate file or inside the MP4
- Whole playlists and channels, with an option to download only what's new
- Just a clip of a video, and chapters kept, removed, or split into files
- A built-in browser for finding the videos on a page and signing in to sites
- Queue with pause and resume, searchable history, and a speed limit
- The download engine updates itself, and you can go back to an earlier version
- Interface in Portuguese and English

### Install

Get the file for your system from the [latest release](../../releases/latest):

| System | File | Works on |
|---|---|---|
| macOS | `Drop-macOS.zip` | macOS 26 or later, Apple chip (M1 or later) |
| Windows | `Drop-Windows-x64.zip` | Windows 10 (version 1809 or later) or 11, 64-bit Intel or AMD |
| Linux | `Drop-Linux-x64.tar.gz` | Ubuntu 22.04, Fedora 38, or later, 64-bit Intel or AMD |

Drop has no paid Apple or Microsoft signature, so the system shows a warning the first time you open it. Only allow a copy downloaded from this page.

**macOS**

1. Double-click the `.zip` file and drag `Drop.app` to **Applications**.
2. Open Drop. When macOS blocks it, close the warning without moving the app to the Trash.
3. Go to **System Settings → Privacy & Security → Security**, click **Open Anyway**, and confirm.

**Windows**

1. Right-click the `.zip` file, choose **Extract All**, and pick a folder of your own, such as Documents.
2. Open `Drop.exe` in the extracted folder. Keep the `tools` folder next to it.
3. If you see "Windows protected your PC", click **More info → Run anyway**.

**Linux**

```bash
tar xzf Drop-Linux-x64.tar.gz
./Drop-Linux-x64/instalar.sh
```

Then install the component used by the built-in browser. On Ubuntu, Mint, or Debian:

```bash
sudo apt install libwebkit2gtk-4.1-0
```

On Fedora:

```bash
sudo dnf install webkit2gtk4.1
```

The Windows and Linux versions have not been tested on physical computers yet. If something goes wrong, please [open an issue](../../issues).

More help: [Installation guide (PDF)](docs/Installation-guide.pdf)

### Use

1. **Switch to English:** Drop opens in Portuguese. Click the gear (on Windows and Linux, the sliders button) and, under **Idioma do app**, choose **English**.
2. Copy the link to a video and click **Paste**.
3. Check the format, quality, subtitles, and folder.
4. Click the arrow. The video joins the **Queue** and moves to **History** when it finishes.

| To | Do this |
|---|---|
| Download a playlist or channel | Turn on **Whole playlist** before you click the arrow |
| Get only what was added later | Turn on **Only new ones** too |
| Save part of a video | Turn on **Just a clip** and enter the start and end, such as `10:00` and `15:30` |
| Find the videos on a page, or sign in to a site | Click the globe to open Drop's browser |
| Fix a site that stopped working | Close Drop and open it again while online, or choose an earlier engine version in **Settings** |

More help: [User guide (PDF)](docs/User-guide.pdf)

### Privacy

Drop has no account, ads, or usage tracking. Downloads go straight from the site to your computer, and your history, settings, and logins stay there. Each time it opens, Drop asks GitHub whether there is a newer yt-dlp version.

---

## Português

Cole um link, escolha o formato e a qualidade, e o Drop salva o arquivo no seu computador. Ele funciona com os muitos sites aceitos pelo [yt-dlp](https://github.com/yt-dlp/yt-dlp), e tudo de que precisa já vem junto.

<p align="center"><img src="docs/images/fila-pt.png" width="640" alt="Fila do Drop com quatro downloads"></p>

### O que ele faz

- Vídeo em MP4 até a qualidade escolhida, ou só o áudio em MP3 ou M4A
- Legendas no idioma escolhido, em arquivo separado ou dentro do MP4
- Playlists e canais inteiros, com a opção de baixar só o que for novo
- Só um trecho do vídeo, e capítulos mantidos, retirados ou separados em arquivos
- Navegador próprio para achar os vídeos de uma página e entrar em sites
- Fila com pausa, histórico com busca e limite de velocidade
- O motor de download se atualiza sozinho, e dá para voltar a uma versão anterior
- Interface em português e inglês

### Como instalar

Baixe o arquivo do seu sistema na [versão mais recente](../../releases/latest):

| Sistema | Arquivo | Funciona em |
|---|---|---|
| macOS | `Drop-macOS.zip` | macOS 26 ou mais novo, com chip da Apple (M1 ou mais novo) |
| Windows | `Drop-Windows-x64.zip` | Windows 10 (versão 1809 ou mais nova) ou 11, 64 bits, Intel ou AMD |
| Linux | `Drop-Linux-x64.tar.gz` | Ubuntu 22.04, Fedora 38 ou mais novos, 64 bits, Intel ou AMD |

O Drop não tem a assinatura paga da Apple nem da Microsoft, por isso o sistema mostra um aviso na primeira vez. Só libere uma cópia baixada desta página.

**macOS**

1. Dê dois cliques no `.zip` e arraste o `Drop.app` para **Aplicativos**.
2. Abra o Drop. Quando o macOS bloquear, feche o aviso sem mover o app para o Lixo.
3. Vá em **Ajustes do Sistema → Privacidade e Segurança → Segurança**, clique em **Abrir Mesmo Assim** e confirme.

**Windows**

1. Clique no `.zip` com o botão direito, escolha **Extrair Tudo** e use uma pasta sua, como Documentos.
2. Abra o `Drop.exe` na pasta extraída. Deixe a pasta `tools` ao lado dele.
3. Se aparecer "O Windows protegeu o computador", clique em **Mais informações → Executar assim mesmo**.

**Linux**

```bash
tar xzf Drop-Linux-x64.tar.gz
./Drop-Linux-x64/instalar.sh
```

Depois instale o componente usado pelo navegador do Drop. No Ubuntu, Mint ou Debian:

```bash
sudo apt install libwebkit2gtk-4.1-0
```

No Fedora:

```bash
sudo dnf install webkit2gtk4.1
```

As versões de Windows e Linux ainda não foram testadas em computadores físicos. Se algo der errado, [abra um aviso](../../issues).

Mais ajuda: [Guia de instalação (PDF)](docs/Guia-de-instalacao.pdf)

### Como usar

1. Copie o link de um vídeo e clique em **Colar**.
2. Confira o formato, a qualidade, as legendas e a pasta.
3. Clique na seta. O vídeo entra na **Fila** e, quando termina, passa para o **Histórico**.

| Para | Faça isto |
|---|---|
| Baixar uma playlist ou um canal | Ligue **Playlist inteira** antes de clicar na seta |
| Baixar só o que apareceu depois | Ligue também **Só os novos** |
| Salvar uma parte do vídeo | Ligue **Só um trecho** e preencha início e fim, como `10:00` e `15:30` |
| Achar os vídeos de uma página ou entrar em um site | Clique no globo para abrir o navegador do Drop |
| Resolver um site que parou de funcionar | Feche o Drop e abra de novo com internet, ou escolha uma versão anterior do motor em **Ajustes** |

Mais ajuda: [Guia de uso (PDF)](docs/Guia-de-uso.pdf)

### Privacidade

O Drop não tem conta, anúncios nem rastreamento de uso. Os downloads vão direto do site para o seu computador, e o histórico, os ajustes e os logins ficam nele. A cada abertura, o Drop pergunta ao GitHub se há uma versão mais nova do yt-dlp.

---

## Build / Compilar

On a Mac with Xcode / Em um Mac com o Xcode:

```bash
cd mac && ./ferramentas.sh && ./build.sh
```

Windows and Linux packages, also on a Mac, with .NET 10 / Pacotes de Windows e Linux, também no Mac, com o .NET 10:

```bash
cd windows-linux && ./ferramentas.sh && ./pacotes.sh
```

## Notes / Observações

Download only what you have the right to keep, and respect each site's rules. DRM-protected videos are not supported.
Baixe só o que você tem direito de guardar e respeite as regras de cada site. Vídeos com DRM não são aceitos.

Drop is an independent project, not affiliated with yt-dlp, FFmpeg, or the sites it works with. Third-party licenses are in [`licenses`](licenses).
O Drop é um projeto independente, sem ligação com o yt-dlp, o FFmpeg ou os sites aceitos. As licenças de terceiros estão em [`licenses`](licenses).

## Contributors / Contribuidores

- [Luiz0604](https://github.com/Luiz0604): creator, ideas, and direction / criador, ideias e direção
- [Claude](https://github.com/claude), Anthropic's AI, through [Claude Code](https://claude.com/claude-code): code, tests, and guides / IA da Anthropic, pelo Claude Code: código, testes e guias
