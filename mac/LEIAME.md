# Drop

Baixador de vídeo e áudio para macOS 26 ou mais novo (Apple Silicon). Interface em SwiftUI; a extração dos sites é feita pelo yt-dlp, embutido no app.

- Compilar: `./build.sh` (gera `build/Drop.app`)
- Para usar: nada além do app (ffmpeg, QuickJS e yt-dlp vão dentro dele). Para compilar: Xcode; rode antes `./ferramentas.sh`, que prepara o yt-dlp, o ffmpeg e o QuickJS em `vendor/`.
- Em outro Mac: copie o `Drop.app`. Como ele não tem assinatura paga da Apple, na primeira vez o macOS bloqueia; libere em Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim.
- Licenças do que vai embutido: yt-dlp (código em Unlicense; o executável pronto inclui partes GPLv3+), ffmpeg e LAME (LGPL), QuickJS (MIT). As versões e os endereços do código-fonte estão em `ferramentas.sh`.
- Enviar a página atual do navegador: crie um favorito com este endereço
  `javascript:location.href='drop://add?url='+encodeURIComponent(location.href)`
  O link aparece no campo; o download só começa quando você clica.
- Legendas: no mesmo botão se escolhe o idioma; o padrão fica em Ajustes. Códigos aceitos em `Sources/Idioma.swift`.
- Pasta de destino: botão com o ícone de pasta. Vídeos avulsos e playlists lembram cada um a sua; sem escolha, vale a pasta padrão dos Ajustes.
- Playlist inteira: os nomes podem ser "01 - Vídeo", "Playlist - Vídeo", "Playlist - 01 - Vídeo" ou só o nome, com ou sem subpasta. Vídeos de nome repetido ganham a posição, como "Vídeo [3]".
- Só um trecho: ligue o botão e preencha início e fim (`10:00`, `1:02:03` ou segundos); um dos dois pode ficar vazio. Vale só para o próximo link e não para playlists. O começo pode vir alguns segundos antes em arquivos MKV. Com legenda, o ajuste do tempo depende de o site oferecer VTT.
- Capítulos: manter as marcas (padrão), tirar, ou salvar um arquivo por capítulo numa subpasta, além do vídeo inteiro.
- Só os novos (com Playlist inteira ligada): baixa apenas o que ainda não baixou daquela playlist ou canal, naquele formato, mesmo que o arquivo tenha sido apagado. No Histórico, o botão de setas procura vídeos novos. Em canais, que listam do mais novo para o mais antigo, a numeração recomeça a cada busca; use nomes sem número.
- Limite de velocidade: em Ajustes; vale para cada download. Trechos não seguem o limite.
- Português ou inglês: Ajustes → Idioma do app. Os menus do sistema mudam na abertura seguinte.
- Navegador do Drop (botão do globo): abra a página e dê play. "Baixar esta página" serve para sites conhecidos; "N na página" lista os vídeos e áudios com capa, duração e tamanho aproximado, e baixa vários de uma vez (em canais e playlists, até 200; o tamanho aparece ao clicar em "Ver tamanho"). O login feito nele fica só no Drop e é usado nos downloads iniciados por ele e, quando o site exige conta ou o outro navegador escolhido não pode ser lido, também nos links colados.
- Pelo terminal: `Drop.app/Contents/MacOS/Drop --add <link>`
- Motor (yt-dlp): a cada abertura o Drop procura uma versão mais nova no GitHub, confere a soma oficial e instala em `~/Library/Application Support/local.drop.app/motor`. Ficam guardadas a original e as 4 baixadas mais novas. Se um site parar de funcionar depois de uma atualização: Ajustes → Motor de download → escolha uma versão anterior (com uma fixada, o Drop só avisa das novas). Para mudar o que vem no app, troque `vendor/yt-dlp_macos` pela versão nova de https://github.com/yt-dlp/yt-dlp/releases e rode `./build.sh`.
- Vídeos com DRM (Netflix etc.) não são suportados.
