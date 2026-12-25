# Chromecast no app nativo

Referência: `app.js` do Cine Cápsula (castItem, castReport, castTick, castbar), já testado na TV
da sala a partir do Chrome do PC. Código: `OTACine/Cast/CastController.swift` (estado, SDK,
relatórios) e `OTACine/Cast/CastViews.swift` (botões e barra).

## SDK
- Google Cast iOS SDK oficial, Swift Package Manager `https://github.com/googlecast/google-cast-ios-sdk`,
  produto `GoogleCastDynamic`, versão fixa **4.8.6** (`project.yml`). Baixado só no runner.
- Receptor: Default Media Receiver (`kGCKDefaultMediaReceiverApplicationID`, CC1AD845).
- `GCKCastOptions`: `startDiscoveryAfterFirstTapOnCastButton = false` (o botão é nosso),
  botões de volume controlam a TV, análise do Google desligada.
- Info.plist: `NSBonjourServices` = `_googlecast._tcp` e `_CC1AD845._googlecast._tcp`;
  `NSLocalNetworkUsageDescription` em português. Sem chave de Bluetooth (o modo convidado saiu
  na 4.8.1). Nada de entitlement pago (multicast): assina com Apple ID grátis no Sideloadly.
- Build: `xcodebuild -scheme OTACine` (pacotes do SwiftPM não funcionam com `-target`).
- Modo demo (capturas, `#if DEBUG`): o Cast não liga; nenhum botão aparece. `-OTADemoCast
  mini|expanded|audio|subtitle` mostra a mini barra / o controle da TV com uma transmissão de
  mentira (tools/screenshots/CONTRACT.md).

## Botões
- **Barra do topo** (`#castBtn`): círculo de vidro de 40 com o ícone do cast, à esquerda do
  avatar. Gelo parado, laranja #FF6A13 conectado, laranja piscando enquanto conecta. Toque: lista
  de aparelhos do SDK (`presentCastDialog`); conectado e com filme na TV, o mesmo toque abre o
  controle da TV deste app (abaixo); conectado sem filme, o diálogo do SDK.
- **Player** (`#pCast`): na pílula da direita, logo depois do AirPlay:
  `[faixas] [AirPlay] [Chromecast] [PiP] [tela cheia]`. Rótulo "Transmitir na TV".
- Os dois só aparecem com Chromecast na rede, como no web. Depois que este iPhone já viu um
  Chromecast, ficam à vista e o toque explica o que falta (toasts abaixo).
- Assistir/Continuar com a TV conectada transmite em vez de abrir o player.

## Carregar na TV
- A TV não alcança o endereço do Tailscale. Os links usam o `lanBase` de `GET {origem}/api/config`
  do Cine Cápsula (a origem é o servidor digitado sem o `/jf`). Se o servidor digitado já é da
  rede de casa (10.x, 192.168.x, 172.16–31.x, .local), ele mesmo serve.
- Vídeo: `{lanBase}/Videos/{id}/stream.mp4?static=true&mediaSourceId=…&ApiKey=…` quando a regra
  `canDirect` deixa (mp4/m4v/mov, h264, primeiro áudio aac/mp3 escolhido); senão HLS
  `master.m3u8` (h264/aac estéreo, segmentos TS).
- Metadados: filme, título, "ano · duração", fundo `{lanBase}/Items/{id}/Images/Backdrop/0?maxWidth=1280&quality=85`.
- Legendas de texto em WebVTT (`…/Subtitles/{index}/0/Stream.vtt?ApiKey=…`), id = índice do
  Jellyfin, estilo branco sobre preto 60%, escala 1,05; a escolhida vai em `activeTrackIds`.
- Começa em `start ?? ponto salvo`, com as faixas escolhidas (memória por pessoa).

## Do player para a TV
Toque no `#pCast`: confere Wi-Fi, aparelho e `lanBase`; escolhe a TV (se preciso); fecha o player
como sempre (Stopped esperado, DELETE ActiveEncodings se transcodificava) e carrega na TV na
posição atual (`currentTime > 1 ? currentTime : startAt`), levando `resumeAt` e `watched`.

## Mini barra (transmitindo)
- Uma linha de 64 acima da barra de abas (`max(14, safe-bottom) + 70`), mesma largura e mesmo
  vidro da barra de abas (min(380, tela − 40)), raio 22.
- Miniatura 16:9 de 64×36 (raio 8; o fundo do filme pelo servidor normal, não pelo `lanBase`;
  sem imagem, o desenho do cast num quadro escuro), título (600 15, gelo, uma linha) e
  "Na TV · {TV}" (12, cinza) com o desenho do cast em laranja. À direita, play/pausa só o
  ícone (24, área de 44). Embaixo, linha de 2 pt: vermelho até a posição, branco 15% depois.
- Tocar (fora do play/pausa) ou puxar para cima abre o controle da TV.
- Com a mini barra à vista o fim das páginas sobe acima dela (+ 16).

## Controle da TV (tela cheia)
- Sobe de baixo (com Reduzir Movimento, só aparece), acima da barra de abas e abaixo do toast.
  Fecha pela seta para baixo, puxando para baixo no topo ou na capa, ou com o gesto de voltar do
  VoiceOver. O resto do app sai do alcance do VoiceOver enquanto ele está aberto.
- Fundo: o fundo do filme bem desfocado e escurecido, descendo para o --breu.
- Topo: puxador, seta para baixo (esquerda), "Transmitindo para {TV}" com o cast em laranja e,
  à direita, o botão dos aparelhos (diálogo do SDK: trocar de TV, desconectar).
- Capa 16:9 (raio 14, sombra), título (700 24, até 2 linhas) e "ano · duração" (15, cinza).
- Barra de tempo (trilho 4, 6 arrastando; bolinha 14, 20 arrastando, com o balão do tempo);
  passado à esquerda e restante à direita (mono 12). O seek sai uma vez, ao soltar.
- −10 s · play/pausa (círculo gelo de 64, ícone preto) · +10 s.
- Duas linhas sempre à vista: **Áudio** (valor = faixa atual; desligada com uma faixa só) e
  **Legendas** ("Desligada" ou o nome; "Sem legendas disponíveis" desligada quando não há).
  Tocar abre uma folha de baixo com as opções e o visto vermelho na escolhida.
- Volume da TV (`currentDeviceVolume`/`setDeviceVolume`, mudo pelo alto-falante da esquerda),
  atualizado pelo aviso de volume da sessão; some com volume fixo.
- "Parar transmissão" (largura toda, fundo vermelho 16%, texto vermelho claro): para a TV e fecha.

## Relatórios ao Jellyfin (só do filme que este app carregou)
- Playing quando a TV aceita o filme, Progress a cada 10 s (e ao ir para o segundo plano),
  Stopped ao Parar, quando a TV para/termina, quando outro aparelho troca o filme ou a sessão acaba.
- Mesmo corpo do player e a proteção do "continuar": `raw = pos > 1 ? pos : startAt`;
  `at = (watched < 15 && resumeAt > raw) ? resumeAt : raw`. `watched` soma só tempo tocando,
  deltas em (0, 2,5) s.
- Com o filme na TV, Visto/Tirar de Continue dele respondem "Pare a transmissão antes.".
- Mini barra some → a biblioteca recarrega (barras de progresso novas).

## Pegar uma transmissão começada no PC
Escolher a TV pelo botão do topo entra na sessão do Default Media Receiver que o Chrome abriu
(sem relançar). A mini barra aparece com o título dos metadados e o controle da TV controla
play/pausa, ±10 s, posição, volume, legendas (as faixas que o PC mandou) e Parar. Este app **não** manda Playing/Progress/Stopped
desse filme (a aba do PC relata o dele). O id do Jellyfin sai do link do vídeo; com ele a linha
"Áudio" oferece os áudios (e a capa vem do servidor), e trocar o áudio recarrega o filme por este app (a partir daí ele relata).

## Toasts
- "A TV não conseguiu abrir o filme. Confira se o Chromecast está na mesma rede deste PC." (direto, 6 s)
- "A TV não conseguiu abrir esse áudio. Volte para o português estéreo." (HLS, 6 s)
- "Trocando o áudio na TV…" (2,5 s) · "A TV não aceitou essa legenda." · "Pare a transmissão antes."
- Só no app (6 s): "Conecte o iPhone ao Wi-Fi de casa para transmitir na TV." ·
  "Não achei nenhum Chromecast. Confira se a TV está ligada e no mesmo Wi-Fi do iPhone." ·
  "Não achei o endereço do servidor na rede de casa. Confira se o Cine Cápsula está aberto no PC." ·
  "Não consegui conectar ao Chromecast."

## Cartão na tela de bloqueio (Atividade ao Vivo)
- Código: `OTACine/Cartao` (dados, botões, desenho e controle) e a extensão `OTACineCartao`.
- Abre sozinho quando a transmissão começa pelo app; some ao parar. Mostra a cena e o logotipo do
  filme, a TV, a hora em que termina e a barra (quem anda com ela é o sistema).
- Botões: volume, 10 s, pausar/continuar e parar. Com o iPhone bloqueado o SDK solta a TV, então
  cada toque abre uma ligação própria com o Chromecast (CASTV2, TLS na 8009), sem mandar CLOSE.
- Tudo tem de caber em 4 KB: logotipo em uma cor (2 bits por ponto, zlib, até 1000 bytes) e a cena
  em HEIC com o que sobrar. Logotipo que viraria borrão dá lugar ao nome escrito.
- O cartão só se corrige sozinho com o app acordado; pausa feita em outro aparelho aparece no
  próximo toque. Passou da hora do fim: "terminou".
- Teste: `-OTADemoCartao teste` contra `tools/mocktv/tv.py`.
