# Recursos da casa (contrato comum: servidor, site e app do iPhone)

Este é o contrato dos recursos novos. O site (Cine Cápsula, `cine-capsula/`) e o app do iPhone (`OTACine/`)
implementam **os mesmos recursos, com os mesmos textos e o mesmo comportamento**. O servidor é o `server.js` do site,
que já entrega o site e repassa o Jellyfin em `/jf/*`. Tudo continua sem dependências (Node puro).

Ordem de prioridade: §2 Sessão a dois primeiro, depois o resto.

## 0. Regras gerais

### 0.1 Chave do filme
Tudo o que o servidor guarda sobre um filme usa a **chave do filme**, não o `Id` do Jellyfin, porque o dono troca arquivos
por cópias melhores e o `Id` pode mudar:

- `tmdb:<ProviderIds.Tmdb>` quando o filme tem `ProviderIds.Tmdb`;
- senão `item:<Id>`.

Os dois clientes passam a pedir `ProviderIds` nos campos da lista (`movieFields` no iOS, o equivalente no `app.js`).
Ao guardar algo, o cliente manda também `itemId` e `titulo`, para leitura humana e para casar depois.

### 0.2 Onde fica a API
- Site: mesma origem, `/api/...`.
- iPhone: a base do Jellyfin é `https://<host>:7443/jf` (ou outra). A base da API é a mesma **sem o `/jf` final**.
  Se o endereço do servidor não termina em `/jf` (o app fala direto com a porta 8096), **não há API**: os recursos que
  dependem dela somem sem erro (Sessão a dois continua possível, porque só precisa do Jellyfin; ver §2.7).
- Uma checagem barata: `GET /api/eu`. 404 ou erro de rede = sem API.

### 0.3 Autenticação da API
O cliente manda o mesmo cabeçalho que já manda ao Jellyfin:
`Authorization: MediaBrowser Client="…", Device="…", DeviceId="…", Version="…", Token="<token>"`.
O servidor também aceita `X-Emby-Token: <token>` e `?api_key=<token>`.

**Atenção (Jellyfin 12.4 da casa, autorização antiga desligada):** o próprio Jellyfin só aceita o cabeçalho
`Authorization: MediaBrowser … Token="…"` ou `?ApiKey=<token>`. Por isso a WebSocket usa `?ApiKey=` (§2.1), e o
servidor do site consulta o `/Users/Me` só com `Authorization: MediaBrowser Token="…"` (sem Client/DeviceId, para não
reescrever o registro do aparelho). Detalhes em `spec/syncplay-notas.md`.

### 0.3.1 Formatos que valem para todas as respostas
- Pessoa é sempre `{id, nome}` (inclui `notas.autor`, `nossa-lista … por`, `convites … de/para`, `pedidos … de`).
- `DELETE` bem-sucedido responde `{"ok":true}`.
- `PUT /api/notas/:chave` responde a nota, ou `null` quando ela ficou vazia e foi apagada.
- `POST /api/sala/:grupoId` responde o evento criado. `n` e `agora` são milissegundos do servidor, sempre crescentes.
- Os clientes toleram campos a mais e campos ausentes (tratam como vazio).

### 0.3.2 Nomes nos textos
O app não sabe o gênero das pessoas, então os textos **não usam artigo antes do nome**: "esperando Vi entrar…",
"Esperando Vi carregar…", "Assistir sem Vi?", "Chamar Vi", "Juntos com Vi". Onde este documento ainda mostrar
"a Vi", vale a forma sem artigo.

O servidor descobre quem é com `GET http://127.0.0.1:8096/Users/Me` (cabeçalho `X-Emby-Token`), guarda
`token → {id, nome, admin}` por 10 minutos e responde 401 `{"error":"login"}` se o Jellyfin recusar.
`admin` = `Policy.IsAdministrator`. Nenhuma chave de admin é guardada no servidor.

### 0.4 Formato
JSON em UTF-8. Erros: `{"error":"<código>"}` com 400/401/403/404/409. Datas em ISO 8601 UTC. Tempos de filme em
**segundos** (número com até 1 casa), exceto onde o Jellyfin exige ticks.

### 0.5 Armazenamento
`data/*.json` ao lado do `server.js`, um arquivo por recurso, mantido em memória e gravado de forma atômica
(arquivo temporário + rename) a cada mudança. `data/historico.jsonl` só cresce (gira em 20 MB).

### 0.6 Pacote inicial
`GET /api/estado` → tudo o que a tela inicial precisa numa chamada:
```json
{ "eu": {"id":"…","nome":"ota","admin":true},
  "pessoas": [{"id":"…","nome":"Vi"}],
  "notas": { "<chave>": { … §3 } },
  "nossaLista": [ … §8 ],
  "pedidos": [ … §9 ],
  "convites": [ … §2.3, só os recebidos e ainda válidos ],
  "tmdb": true }
```
`pessoas` = união de `GET /Users/Public` do Jellyfin com quem já passou pelo `/Users/Me`, **sem** o próprio usuário.
`tmdb` diz se o servidor tem `TMDB_KEY` (§9.2).

## 1. Histórico de quem assistiu o quê (só servidor)

O proxy `/jf` copia, sem atrasar o repasse, o corpo destes pedidos e grava uma linha em `data/historico.jsonl`:

| Pedido ao Jellyfin | `ev` |
|---|---|
| `POST /Sessions/Playing` | `inicio` |
| `POST /Sessions/Playing/Stopped` | `fim` |
| `POST /UserPlayedItems/{id}` ou `/Users/{u}/PlayedItems/{id}` | `visto` |
| `DELETE` nos mesmos | `naoVisto` |

Linha: `{"t":"…","uid":"…","nome":"ota","ev":"fim","item":"<ItemId>","pos":4123.5,"dev":"iPhone Safari"}`.
`pos` sai de `PositionTicks / 1e7` quando existe. O `uid` sai do token (§0.3), resolvido depois do repasse.
Progresso a cada 10 s **não** entra.

`GET /api/historico` → as linhas do próprio usuário, mais novas primeiro (no máximo 2000).

## 2. Sessão a dois (assistir junto à distância)

Usa o **SyncPlay do Jellyfin** (grupos, fila, comandos com hora marcada). O servidor do site só faz três coisas:
repassa a WebSocket, guarda convites e guarda os avisos da sala.

### 2.1 WebSocket pelo proxy
`/jf/socket?ApiKey=<token>&deviceId=<deviceId>` é repassado para `ws://127.0.0.1:8096/socket?…` (evento `upgrade`
do servidor HTTP, túnel TCP nos dois sentidos, caminho sem o `/jf`, `host` reescrito). Pelo Tailscale (porta 7443)
o endereço é `wss://…:7443/jf/socket?…`.

Na WebSocket do Jellyfin:
- O servidor manda `{"MessageType":"ForceKeepAlive","Data":<segundos>}`; o cliente responde
  `{"MessageType":"KeepAlive"}` a cada metade desse tempo.
- `SyncPlayCommand` (`Data`: `GroupId`, `PlaylistItemId`, `When`, `PositionTicks`, `Command` = `Unpause` | `Pause` |
  `Seek` | `Stop`, `EmittedAt`).
- `SyncPlayGroupUpdate` (`Data`: `GroupId`, `Type`, `Data`), com `Type` = `GroupJoined`, `UserJoined`, `UserLeft`,
  `GroupLeft`, `PlayQueue`, `StateUpdate`, `NotInGroup`, `GroupDoesNotExist`, `LibraryAccessDenied`.
  `PlayQueue.Data`: `Reason`, `Playlist[{ItemId, PlaylistItemId}]`, `PlayingItemIndex`, `StartPositionTicks`, `IsPlaying`.
  `StateUpdate.Data`: `State` (`Idle` | `Waiting` | `Paused` | `Playing`), `Reason`.

A WebSocket precisa usar o **mesmo DeviceId** do token. O protocolo de referência é o do jellyfin-web
(`src/plugins/syncPlay/core/`) e o do servidor (`Emby.Server.Implementations/SyncPlay`, `MediaBrowser.Controller/SyncPlay`):
quem implementa confere lá os nomes e a ordem dos pedidos.

### 2.2 Pedidos SyncPlay usados (pelo `/jf`, com o token do usuário)
`GET /SyncPlay/List`, `POST /SyncPlay/New {GroupName}`, `POST /SyncPlay/Join {GroupId}`, `POST /SyncPlay/Leave`,
`POST /SyncPlay/SetNewQueue {PlayingQueue:[itemId], PlayingItemPosition:0, StartPositionTicks}`,
`POST /SyncPlay/Ready|Buffering {When, PositionTicks, IsPlaying, PlaylistItemId}`, `POST /SyncPlay/Pause`,
`POST /SyncPlay/Unpause`, `POST /SyncPlay/Seek {PositionTicks}`, `POST /SyncPlay/Ping {Ping}`, `GET /GetUtcTime`.

Relógio: o cliente mede o desvio para o servidor com `GET /GetUtcTime` (`RequestReceptionTime`,
`ResponseTransmissionTime`), 5 amostras no começo e 1 a cada 30 s, e usa a de menor ida-e-volta. Com isso converte o
`When` dos comandos para o relógio local e manda `Ping` com a ida-e-volta medida.

### 2.3 Convites (servidor)
- `POST /api/convites {para, itemId, chave, titulo, grupoId}` → `{id}`. Um convite vale 3 horas.
- `GET /api/convites` → `{recebidos:[{id, de:{id,nome}, itemId, chave, titulo, grupoId, criado}], enviados:[…]}`.
- `DELETE /api/convites/:id` → recusar (quem recebeu) ou cancelar (quem mandou).

### 2.4 Avisos da sala (servidor)
Coisas que o SyncPlay não carrega: "pronto", contagem, motivo da pausa, quem está carregando.
- `POST /api/sala/:grupoId {tipo, motivo?, quando?}` com `tipo` = `pronto` | `contagem` | `pausa` | `carregando` | `saiu`.
- `GET /api/sala/:grupoId?desde=<ms>` → `{agora:<ms do servidor>, eventos:[{n, de:{id,nome}, tipo, motivo, quando, t}]}`,
  só os eventos com `n > desde`. Os clientes perguntam a cada 1,5 s enquanto estão numa sessão.
- Eventos de uma sala somem 6 horas depois do último.

### 2.5 Fluxo
1. **Chamar.** No Detalhe, ao lado de Assistir, o botão redondo **"Assistir com…"** (ícone de duas pessoas) abre uma
   folha com as pessoas (`pessoas` do §0.6). Ao escolher a Vi: o cliente liga a WebSocket, `POST /SyncPlay/New`
   `{GroupName:"<eu> e <ela> · <título>"}`, espera `GroupJoined`, manda o convite (§2.3) e abre a **sala de espera**.
2. **Ser chamado.** Cada cliente pergunta `GET /api/convites` ao abrir, ao voltar para a frente e a cada 15 s com o
   app aberto. Um convite recebido aparece como uma faixa no alto da Início: pôster pequeno,
   **"Ota te chamou para ver Duna"**, botões **Entrar** e **Agora não** (este apaga o convite).
   Entrar = liga a WebSocket, `POST /SyncPlay/Join {GroupId}` e abre a sala de espera.
3. **Sala de espera** (tela cheia escura, backdrop desfocado): título do filme, os dois avatares de iniciais, o de quem
   ainda não entrou apagado com "esperando a Vi entrar…". Quando os dois estão, aparece o botão **"Pronto?"**
   (vira "Pronto ✓"). Quando os dois deram pronto (`pronto` em §2.4), quem criou a sala manda `contagem` com
   `quando` = agora do servidor + 3,5 s; os dois mostram **3, 2, 1** grandes no mesmo instante e, ao chegar em zero,
   quem criou chama `SetNewQueue` com `StartPositionTicks` (0, ou o progresso conjunto da Nossa lista, §8).
   Botão **Sair** no canto.
4. **Tocando.** Ao receber `PlayQueue` (`NewPlaylist`) os dois abrem o player normal no filme e na posição, pausado,
   mandam `Buffering` enquanto carregam e `Ready` quando podem tocar. O Jellyfin manda `Unpause` com `When` e os dois
   começam juntos.
   - Play, pausa, ±10 s, toque duplo e a barra **não mexem direto no player**: viram `Pause`/`Unpause`/`Seek` do
     SyncPlay, e o player só obedece aos comandos que chegam (o próprio também).
   - Correção fina a cada 1 s enquanto toca: posição esperada = `PositionTicks` do último comando + tempo desde o `When`.
     (Revista em 06/12: no iPhone o vídeo leva 1 s ou mais para voltar a andar depois de pular, e a regra antiga, que
     pulava acima de 1 s, entrava num laço que travava a cada ~2 s.)
     - Até 0,15 s: nada (se já está corrigindo, continua até 0,05 s, para não ficar liga-desliga). **No app do iPhone
       os limites são 0,08 s e 0,03 s** (o relógio do AVPlayer é preciso; dois iPhones lado a lado já soam como eco com
       ~0,1 s). O site fica com 0,15 / 0,05 porque o `currentTime` do navegador é grosso.
     - Até 1 s: velocidade 1,05 ou 0,95. De 1 s a 4 s: 1,10 ou 0,90. **Não pula.**
     - Acima de 4 s: pula para a posição esperada **+ lead**. O lead começa em 0,5 s; na primeira medida depois de um
       pulo (quando voltou a tocar), o atraso que sobrou soma no lead (limitado a 0–3 s).
     - No máximo um pulo a cada 20 s; se dois pulos seguidos terminam ainda com mais de 1 s de diferença, para de
       pular e corrige só na velocidade por 3 min (um `Seek` ou um filme novo liberam antes). Um comando no meio só
       invalida a medida do pulo.
     - Travada: `Buffering` depois de 3 s ainda travado e tocando (pausado nunca manda). Depois de qualquer pulo nosso
       (correção, `Unpause`, `Pause`), a checagem espera a janela de 8 s passar antes de decidir: um pulo que só demora
       não pausa a outra pessoa, e uma travada de verdade que continua depois da janela é avisada.
     - Depois do nosso `Buffering`, ao mandar `Ready {IsPlaying: true}` a referência da correção passa a ser a
       posição atual (`PositionTicks` = onde estamos, `When` = agora do servidor). O Jellyfin alinha a outra pessoa
       com a nossa posição e não manda comando novo para nós; sem isso a correção puxava para uma referência velha,
       adiantada pelo tempo em que a outra pessoa ficou pausada. Um `Unpause` para todos substitui essa referência.
     - `Unpause` com `When` no futuro e o vídeo tocando: pausa e espera o `When` (senão começa adiantado).
     - `Unpause` que chega atrasado: se a diferença é de até 4 s, toca de onde está e a velocidade alcança; acima,
       pula (com lead). Com o `When` ainda no futuro, pode acertar a posição parado (diferença acima de 0,25 s).
   - Se o player local trava carregando, manda `Buffering` e o aviso `carregando`; o outro lado vê
     **"Esperando a Vi carregar…"** sobre o vídeo pausado.
   - **Pausa com motivo.** Quem pausa vê por 5 s, acima da barra, três pílulas: **Pipoca**, **Banheiro**, **Volto já**.
     Um toque manda `pausa` com o motivo. O outro lado vê um chip discreto no alto: **"Ota pausou · pipoca"**
     (ou só "Ota pausou"), que some quando o filme volta.
   - No alto do player, um chip fixo **"Juntos com Vi"** com um ponto verde (cinza se a outra pessoa caiu).
5. **Sair.** Fechar o player = `POST /SyncPlay/Leave` + aviso `saiu`. O outro lado vê o toast **"Vi saiu da sessão"**
   e continua sozinho, pausado, com o player voltando ao controle local.
6. A posição de cada um continua sendo informada ao Jellyfin como sempre (Playing/Progress/Stopped).

### 2.5.1 Textos extras (iguais no site e no iPhone)
- Erros: "Essa sessão já terminou.", "Não consegui abrir a Sessão a dois.", "Não consegui entrar na sessão.",
  "Não consegui começar o filme.", "Não consegui mandar o convite.", "Você não tem acesso a este filme.",
  "Você já está numa Sessão a dois.", "Ainda não tem outra pessoa na Cápsula."
- Andamento: "Preparando a sala…", "Entrando…", "Começando…", "Abrindo o filme…".
- Sala: "Começa quando Vi der pronto.", "Vi já deu pronto.", "esperando a outra pessoa entrar…" (sem nome conhecido).
- Convite sem nome de quem mandou: "Alguém te chamou para ver …". Botão de fechar mensagens: "Entendi".
- Motivos vão no fio em minúsculas: `pipoca`, `banheiro`, `volto já`.

### 2.6 Casos
- `Policy.SyncPlayAccess` = `None` no `/Users/Me`: o botão aparece, mas abre a mensagem
  **"Sessão a dois está desligada para você. Peça ao ota para liberar o SyncPlay no seu usuário do Jellyfin."**
- Com Chromecast conectado, **Assistir com…** avisa **"Desconecte a TV para assistir junto."** (v1).
- WebSocket cai: tenta de novo a cada 2 s por 30 s com o aviso "Reconectando…"; depois sai da sessão com o toast
  "A conexão caiu. A sessão terminou." No iPhone, ir para o fundo (sem PiP) também encerra.
- Áudio, legenda e "Próximo" continuam locais e independentes.

### 2.7 Sem a API
Sem `/api` (§0.2) o fluxo funciona sem convites e sem avisos: "Assistir com…" cria o grupo e mostra
**"Sessão criada. Peça para a outra pessoa tocar em Sessões abertas."**, e a Início lista os grupos de
`GET /SyncPlay/List` numa faixa "Sessões abertas". Pronto/contagem são pulados (quem criou chama `SetNewQueue` assim
que a outra pessoa entra).

### 2.8 Até 4 pessoas (revisto em 06/12)
A sessão aceita **até 4 pessoas** (quem chamou + 3). O SyncPlay já sincroniza qualquer número: cada aparelho se acerta
sozinho contra o relógio do servidor. O que muda é a interface e as regras de entrar, ficar pronto e sair. O nome
"Sessão a dois" continua nos textos de erro e no código.

**Nomes em lista** (igual ao `juntarNomes` do `casa.js`): 1 → "Vi"; 2 → "Vi e Mãe"; 3 → "Vi, Mãe e Zeca". Sempre
com `nome()` do §0.3.2 e na ordem de entrada (na folha: na ordem em que foram escolhidas).

1. **Chamar.** A folha "Assistir com…" vira escolha múltipla: tocar numa pessoa marca/desmarca (✓ no avatar,
   `aria-pressed` / traço `.isSelected`). Embaixo, o botão **"Chamar Vi"** / **"Chamar Vi e Mãe"** / **"Chamar Vi, Mãe e Zeca"**
   (desligado sem ninguém marcado; sem nome: "Chamar"). Com 3 marcadas, as outras ficam apagadas e sem toque, com a
   linha **"Até 4 pessoas por sessão."** Ao chamar: um grupo só (`GroupName` = nomes de todos, eu primeiro, + " · " +
   título, ex. "Ota, Vi e Mãe · Duna"), **um convite por pessoa** com o mesmo `grupoId` (o servidor já guarda um por
   par). Se alguns convites falham e pelo menos um deu certo, segue para a sala com o toast **"Não consegui chamar Mãe."**
   (nomes em lista); se todos falham, o erro de sempre ("Não consegui mandar o convite.").
   - Começo: com uma pessoa, o progresso conjunto do par (§8), como antes. Com mais de uma, o **menor** progresso
     conjunto entre eu e cada pessoa escolhida (se algum par não tem progresso, começa do 0).
2. **Sala de espera.** Um avatar para mim e um para cada pessoa chamada ou presente (até 4, na ordem); quem ainda não
   entrou fica apagado. Linha de espera: **"esperando Vi entrar…"** / **"esperando Vi e Mãe entrarem…"** (só os que
   faltam). O botão **"Pronto?"** aparece quando há pelo menos uma outra pessoa presente.
   - Quem criou manda `contagem` quando **todas as pessoas presentes** (eu incluído) deram pronto e há pelo menos uma
     outra presente. Quem foi chamado e ainda não entrou **não segura** a contagem: entra depois, com o filme rolando.
   - Textos: **"Começa quando Vi der pronto."** / **"Começa quando Vi e Mãe derem pronto."** (as presentes que ainda não
     deram pronto, mostrado depois que eu dei pronto); **"Vi já deu pronto."** / **"Vi e Mãe já deram pronto."** (as que
     já deram, mostrado enquanto eu ainda não dei).
   - Alguém sai da sala: o pronto dela some, toast "Mãe saiu da sessão" e a sala continua.
3. **Entrar depois / lotação.** Quem entra com o filme já rolando recebe a `PlayQueue`, abre o player na posição e manda
   `Buffering`/`Ready`; o Jellyfin pausa os outros enquanto carrega (eles veem "Esperando Zeca carregar…"). A faixa
   "Sessões abertas" (§2.7) mostra **"Cheia"** no lugar de "Entrar" num grupo com 4 pessoas. Se mesmo assim alguém
   entra e o `GroupJoined` traz mais de 4 participantes, o cliente sai na hora (`Leave`) com a mensagem
   **"Essa sessão já está cheia (até 4 pessoas)."** O limite é só dos clientes (o Jellyfin não limita).
4. **Player.** Chip **"Juntos com Vi"** / **"Juntos com Vi e Mãe"** / **"Juntos com Vi, Mãe e Zeca"**: as outras pessoas
   do grupo (quem caiu continua na lista durante a espera de volta). Ponto verde com todas online; cinza se alguma caiu
   (aí o chip não some com os controles). Carregando: **"Esperando Vi carregar…"** / **"Esperando Vi e Mãe carregarem…"**.
   Pausa com motivo: igual (quem pausou).
5. **Sair.** Alguém sai (ou cai e não volta): toast **"Mãe saiu da sessão"** e a sessão **continua** enquanto houver
   pelo menos uma outra pessoa. Só quando não sobra ninguém o player volta ao controle local, pausado (como antes).
   Ao sair, o progresso conjunto (§8) é salvo para cada par eu + pessoa que estava no grupo.
6. **Mesma conta em dois aparelhos.** O SyncPlay identifica as pessoas pelo nome de usuário: duas telas da mesma conta
   contam como uma pessoa só (a outra tela não aparece no chip). Não é suportado.
7. Sem a API (§2.7): sem convites; quem criou chama `SetNewQueue` quando a primeira outra pessoa entra; as outras
   entram depois, com o filme rolando.

Textos novos: "Chamar", "Chamar {nomes}", "Até 4 pessoas por sessão.", "Não consegui chamar {nomes}.",
"esperando {nomes} entrar…" / "entrarem…", "Começa quando {nomes} der/derem pronto.", "{nomes} já deu/deram pronto.",
"Esperando {nomes} carregar…" / "carregarem…", "Cheia", "Essa sessão já está cheia (até 4 pessoas)."

## 3. Nota do curador

- `GET /api/notas` → `{ "<chave>": {texto, posCreditos, chegada, autor, atualizado} }` (vem também em `/api/estado`).
- `PUT /api/notas/:chave {texto?, posCreditos?, chegada?, itemId, titulo}` → só admin (403 para os outros).
  Campo vazio ou `null` apaga o campo; registro sem nada é apagado.

**Detalhe:** entre os botões e a sinopse, um bloco curto: inicial redonda do autor, o texto em itálico e, embaixo,
**"— ota · na Cápsula desde março de 2026"** (mês e ano do `DateCreated`). Sem nota, nada aparece (nem para admin,
que vê só um botão discreto **"Escrever nota"**). Admin vê um lápis que abre o editor (texto até 280 caracteres e a
linha de chegada, §4).

**Cena pós-créditos:** com `posCreditos`, o bloco ganha a linha **"Fica! Tem cena depois dos créditos."**
No player, quando faltam menos de 10 minutos e a posição está antes de `posCreditos`, aparece a pílula
**"Pular para a cena"** (canto inferior direito, como o "Próximo"), que pula para `posCreditos`.
Admin tem no menu do player **"Marcar cena pós-créditos aqui"**, que grava a posição atual (toast "Cena marcada em 2:51:10").

## 4. Chegou na Cápsula

Só no cliente, por pessoa (`<uid>` no nome da chave local):
- `cine.conhecidos.<uid>`: chaves já vistas na lista. Na primeira vez guarda todas, sem marcar nada.
- Chave nova na lista = **chegou**: guarda `{quando}` em `cine.chegou.<uid>`.
- O filme chegado ganha a faixa **"NOVO"** no cartaz (canto superior esquerdo, vermelho da marca, Anton pequeno) até a
  pessoa abrir o Detalhe dele ou passarem 14 dias.
- Início: prateleira **"Chegou desde a sua última visita"** logo depois de Continue assistindo, com os chegados ainda
  marcados. No cartão, a linha de chegada da nota (§3, ex. "chegou a pedido da Vi"), se houver.
- **Cópia nova:** guarda por chave a assinatura `{bytes, altura, canais}` do primeiro `MediaSource`
  (`Size`, `Height` do vídeo, `Channels` do primeiro áudio) em `cine.copia.<uid>`. Se mudar e a chave já era conhecida,
  o Detalhe mostra por 7 dias a linha **"Cópia nova: agora em 1080p · 5.1"** (resolução: 2160 = 4K, 1080, 720;
  canais: 6 = 5.1, 8 = 7.1, 2 = estéreo) e o cartaz ganha a faixa **"CÓPIA NOVA"**.
- **Selos** em Informações (Detalhe): `4K`/`1080p`/`720p`, `5.1`/`7.1`, `Dublado` (tem áudio `por`), `Legenda pt-BR`
  (tem legenda `por`), em pílulas pequenas de contorno.

## 5. Diário de canhotos

### 5.1 Servidor
- `POST /api/diario {chave, itemId, titulo, estrelas, frase, com}` → grava a avaliação da pessoa para o filme
  (uma por pessoa e filme; mandar de novo substitui). `estrelas` 1–5 ou `null`; `frase` até 140; `com` = lista de ids.
- `GET /api/diario/:chave` → `{minha, outras, contagem}`. `outras` (`[{de:{id,nome}, estrelas, frase}]`) só vem se
  `minha.estrelas` não é nulo; senão vem `[]` e `contagem` diz quantas outras existem (**revelação às cegas**).
- `GET /api/diario` → todas as avaliações da própria pessoa.

### 5.2 Canhotos
Cada sessão terminada vira um canhoto. Fontes: os filmes vistos do Jellyfin (`Filters=IsPlayed`, `SortBy=DatePlayed`,
`UserData.LastPlayedDate`) mais os `fim` com `pos` ≥ 90% da duração e os `visto` de `GET /api/historico` (revistas viram
canhotos separados; duplicatas no mesmo dia se juntam). Número: **"Sessão nº 42"** pela ordem cronológica.
Fileira e poltrona saem de um hash estável da chave: fileira A–L, poltrona 1–20.

**Tela "Meu diário"** (menu do avatar; no iPhone também um atalho no fim da Início): canhotos agrupados por mês
("Dezembro de 2026 · 7 sessões"), mais novos primeiro. Canhoto: pôster recortado à esquerda, borda serrilhada,
título, data e hora ("sáb, 5 dez · 21:40"), **"Sessão nº 42 · Fila F · Poltrona 12"**, estrelas e frase se houver,
"com Vi" se houver. Tocar abre o Detalhe. Marcos entre os meses, discretos, de uma linha:
"Seu 50º filme", "Saga Harry Potter completa em 23 dias".

### 5.3 "E aí?"
Ao fechar o player (ou parar o cast) depois de 90% de um filme, uma vez por filme e pessoa
(`cine.eai.<uid>`), sobe uma folha baixa: **"E aí?"**, 5 estrelas, **"Com quem?"** (pílulas com as pessoas),
um campo **"Uma frase (opcional)"**, **Salvar** e **Agora não**. Ao salvar, a folha mostra as avaliações das outras
pessoas que já avaliaram ("Vi deu ★★★★★: 'chorei no final'") ou "Você é a primeira pessoa a avaliar."

**Detalhe:** linha **"Na casa"** abaixo da sinopse: se você já avaliou, as avaliações das outras pessoas (iniciais,
estrelas, frase); se não, **"2 pessoas avaliaram · avalie para ver"**, que abre a folha.

## 6. Modo inglês (legenda sob demanda)

- No menu de legendas, nos filmes cujo áudio selecionado é inglês (`eng`), a opção **"Só quando eu pedir"**.
  Guardada por pessoa como as outras escolhas de faixa.
- Nesse modo a legenda pt-BR fica escondida. Botão **"O que ele disse?"** nos controles (ícone de balão com
  seta de voltar, ao lado do −10 s): volta para 0,3 s antes do começo da última fala e mostra a legenda **só** até o fim
  dessa fala (se a fala seguinte começa em menos de 0,6 s, mostra as duas). Depois esconde de novo.
- Segurar o dedo no vídeo (≥ 0,4 s, sem arrastar) mostra a legenda enquanto segura. Não pode atrapalhar o toque duplo
  nem a barra. No site: segurar a tecla **L**.
- Tocar numa legenda visível guarda a fala no **Caderno de falas** (toast "Fala guardada"). Guardado só no aparelho:
  `cine.falas.<uid>` = `[{chave, itemId, titulo, t, texto, quando}]`.
- **Tela "Caderno de falas"** (menu do avatar): falas por filme, a mais nova primeiro, com o minuto; tocar abre o
  player 3 s antes da fala; deslizar (iPhone) ou "×" (site) apaga.

## 7. Dentro do player

### 7.1 Onde já vi esse ator?
Com o filme pausado, um botão **"Elenco"** nos controles abre um painel lateral (site) ou uma folha (iPhone) com os
até 8 primeiros `People` do tipo `Actor`: foto, nome, personagem ("Alan Rickman · Snape") e, embaixo, a ligação com o
acervo, montada de um índice `PersonId → filmes` feito na carga da lista:
**"Você viu em Duro de Matar"** (vistos primeiro) ou **"Também em Love Actually · você ainda não viu"**.
Sem outros filmes: só nome e personagem. Tocar num filme fecha o player (a posição fica salva) e abre o Detalhe dele.

### 7.2 Guardar a cena
Com o filme pausado, **"Guardar a cena"** nos controles gera um cartão 1080×1350: o quadro atual ocupando o cartão,
um degradê escuro embaixo, a fala pt-BR desse instante (mesmo se a legenda estiver escondida) em Anton branco,
e no rodapé "OTA Cine · <título> (<ano>) · 1:12:03". Depois abre o compartilhar do sistema (iPhone: folha de
compartilhar; site: `navigator.share` com o arquivo, ou download do PNG). Sem fala no instante, o cartão vai sem texto.

### 7.3 Modo cama
No menu do player, **"Dormir"**: **"No fim desta cena"**, **"Em 15 min"**, **"Em 30 min"**, **"Em 1 hora"**,
**"Desligar"**. Chegada a hora (ou já, no "fim desta cena"), o player espera a próxima pausa de fala de 2,5 s ou mais
na legenda pt-BR (ou o próximo capítulo, se o arquivo tiver capítulos; no máximo 5 min de espera), baixa o volume do
player até zero em 8 s e pausa. Grava `cine.sono.<uid>` = `{chave, t, inicioCena}` (`inicioCena` = começo do capítulo,
ou o fim da última pausa de fala de 2,5 s antes de `t`) e fecha o player. Um ícone de lua fica nos controles com o
tempo restante enquanto o timer está ligado.
Na próxima vez que o filme for aberto: **"Você dormiu em 1:12:03."** com **"Voltar ao começo da cena"** e
**"Continuar de onde parei"**. Capítulos: pedir `Chapters` ao buscar o item único.

## 8. Nossa lista

- `GET /api/nossa-lista` → `[{com:{id,nome}, itens:[{chave,itemId,titulo,por,em}], progresso:{"<chave>":{seg, em}}}]`
  (uma lista por par de pessoas; só as que incluem quem pergunta).
- `POST /api/nossa-lista {com, chave, itemId, titulo}`, `DELETE /api/nossa-lista {com, chave}`.
- `POST /api/nossa-lista/progresso {com, chave, seg}` (quem criou a Sessão a dois manda ao sair, §2.5).

**Detalhe:** botão **"＋ Nossa lista"** (ícone de dois corações) na fileira de ações; com mais de uma pessoa possível,
pergunta "Com quem?". **Início:** prateleira **"Nossa lista · com Vi"** depois de Minha lista; o cartão com progresso
conjunto mostra **"Juntos · paramos em 1:12"**. Tocar no cartão abre a Sessão a dois com a pessoa, começando do
progresso conjunto.

**"Sem trapaça":** dar play sozinho (Detalhe, cartões, destaque) num filme da Nossa lista pergunta antes:
**"Esse é da Nossa lista. Assistir sem a Vi?"** com **"Chamar a Vi"** (abre a Sessão a dois), **"Assistir mesmo assim"**
e **Cancelar**. Fica num único ponto: a função central de tocar de cada cliente.

## 9. Pedidos e lombadas

### 9.1 Pedidos
- `POST /api/pedidos {titulo, ano?, recado?, tmdbId?}` → `{id}` (quem pediu sai do token).
- `GET /api/pedidos` → admin vê todos; as outras pessoas, só os seus.
  Pedido: `{id, de:{id,nome}, titulo, ano, recado, tmdbId, status, resposta, criado, atualizado}`.
- `PATCH /api/pedidos/:id {status, resposta?}` → só admin. `status` = `pedido` | `vou_buscar` | `chegou` | `nao_achei`.
- `DELETE /api/pedidos/:id` → quem pediu (só enquanto `pedido`) ou admin.

**Menu do avatar:** **"Pedir um filme"** abre a tela de pedidos: formulário (título, ano opcional, recado opcional,
**Pedir**) e **"Meus pedidos"** com o status em pílula ("Pedido", "Vou buscar", "Chegou", "Não achei").
Admin vê **"Pedidos (3)"** com todos e os botões **Vou buscar**, **Chegou**, **Não achei**.
Quem pediu, ao abrir o app depois de um `chegou`, vê uma vez a faixa **"Chegou o filme que você pediu: Duna"**
(`cine.pedidosvistos.<uid>`), que leva ao filme quando ele é achado na lista por `tmdbId` ou título normalizado.

### 9.2 Lombadas que faltam
Só se o servidor tiver a variável de ambiente `TMDB_KEY` (`tmdb: true` em `/api/estado`):
- `GET /api/saga?tmdb=<id de um filme da saga>` → `{nome, partes:[{tmdbId, titulo, ano, poster}]}` em pt-BR,
  com cache de 30 dias (TMDB `/movie/{id}` → `belongs_to_collection` → `/collection/{id}`).
- `GET /api/tmdb-img/<tamanho>/<arquivo>` repassa a imagem do TMDB (os aparelhos nunca falam com o TMDB).

Na tela da coleção (grade da saga), os filmes da saga que não estão no acervo aparecem como cartazes apagados
(30% de opacidade, selo "Falta"). Tocar abre **"Pedir este filme?"** com o pedido já preenchido (`tmdbId`, título, ano).
Sem `TMDB_KEY`, nada muda.

## 10. Onde fica cada coisa nos clientes

- Site: código novo em arquivos próprios (`public/sessao.js`, `public/casa.js`), carregados pelo `index.html` depois do
  `app.js`; o `app.js` ganha só os ganchos necessários. Estilos novos no fim do `styles.css`, numa seção marcada.
- iPhone: código novo em `OTACine/Features/<Recurso>/`; os arquivos existentes ganham só os ganchos.
- Os dois respeitam o design atual: vermelho da marca, fonte do sistema (Anton só onde este documento pede), sem ícones
  de play gigantes, vidro escuro, cantos e espaçamentos dos tokens existentes, VoiceOver/teclado, Reduce Motion.
- Mock (`tools/mockjf`): implementa a API deste documento em memória (sem SyncPlay), com dados de exemplo, para as
  capturas do simulador e para testar o site.

## 11. Comunidade (o "Letterboxd da casa")

Pedido do dono (06/12): **todo mundo da casa vê o de todo mundo**, como uma comunidade de fato. Perfis, diário,
avaliações com resenha, curtidas, comentários, listas e um feed de atividade.

### 11.0 Regras
- Quem está em `PESSOAS_OCULTAS` (padrão `convidada`, ver `server.js`) fica **fora**: não aparece em nada e recebe
  403 `{"error":"oculta"}` em todo `/api/comunidade/*`, `/api/listas*`, `/api/curtir`, `/api/comentarios*` e
  `/api/avisos*`. Os clientes escondem a Comunidade quando recebem esse 403 (e quando não há API, §0.2).
- **Fim da revelação às cegas (§5):** `GET /api/diario/:chave` passa a mandar `outras` sempre, e a linha "Na casa" do
  Detalhe vira a seção "Da comunidade" (§11.4). O "E aí?" continua igual.
- Estrelas são inteiras, 1–5 (sem meia). Coração = "Gostei" (do filme, como no Letterboxd), separado das estrelas.
- Todo texto de pessoa é mostrado como texto (escapado), com quebras de linha preservadas.
- Pessoa é sempre `{id, nome}` (§0.3.1). Cor do avatar: estável por `id` (hash do id escolhendo uma de 8 cores
  escuras da paleta do app), inicial do nome em maiúscula.

### 11.1 De onde vêm os "vistos" de cada pessoa (servidor)
1. **Importação do Jellyfin.** Quando um admin chama qualquer rota da Comunidade (no máximo a cada 30 min), o servidor
   usa o token dele, só naquela hora, para ler de cada pessoa visível
   `GET /Users/{id}/Items?IncludeItemTypes=Movie&Recursive=true&Filters=IsPlayed&Fields=ProviderIds,RunTimeTicks,ProductionYear&EnableUserData=true`
   e guarda em `data/vistos.json`: `uid → chave → {itemId, titulo, ano, duracao (s), ultimo (UserData.LastPlayedDate), vezes (UserData.PlayCount)}`.
   O token não é guardado. Assim a Comunidade já nasce com o histórico inteiro de todo mundo.
2. **Histórico (§1).** `visto` e `fim` com `pos` ≥ 90% da `duracao` (de `vistos.json` ou, se faltar, buscada com o token
   de quem pergunta em `/Items?Ids=…&Fields=RunTimeTicks,ProviderIds,ProductionYear` e guardada em `data/duracoes.json`) viram
   sessões com data exata; revistas contam de novo. Sessões da mesma pessoa e filme no mesmo dia (fuso -03:00) se juntam.
3. **Diário (§5/§11.2).** Uma avaliação com `vistoEm` também é uma sessão naquela data.

"Sessão" = `{t, uid, chave, itemId, titulo, revisto}`; `revisto` = a pessoa já tinha visto o filme antes dessa data.

### 11.2 Avaliação = resenha
`POST /api/diario` (§5.1) aceita também: `texto` (resenha, até 4000), `spoiler` (bool), `curtiu` (bool), `vistoEm`
(ISO; padrão: agora), `revisto` (bool). `estrelas` pode ser `null` (só coração ou só texto). Continua uma por pessoa e
filme (mandar de novo substitui; `criada` fica, `atualizada` muda). A frase curta do "E aí?" (`frase`, 140) continua;
na tela, a resenha mostra `texto` se houver, senão `frase`.
Forma pública de uma avaliação (em todas as respostas da Comunidade):
`{de:{id,nome}, chave, itemId, titulo, estrelas, curtiu, frase, texto, spoiler, vistoEm, revisto, criada, atualizada, curtidas, comentarios, euCurti}`.

### 11.3 API (servidor)
Paginação por data: `antes=<ISO>` e `limite` (padrão 30, máximo 100); respostas paginadas trazem `mais` (bool).
- `GET /api/comunidade/feed` → `{itens, mais}`, mais novos primeiro, de todo mundo (inclusive eu). Itens:
  - `{tipo:"viu", t, de, chave, itemId, titulo, revisto}`: uma sessão (§11.1) **sem** avaliação no mesmo dia.
  - `{tipo:"avaliou", t, de, avaliacao}`: avaliação criada ou com texto novo (`t` = `atualizada`); absorve a sessão
    do mesmo dia.
  - `{tipo:"lista", t, de, lista}`: lista criada (`lista` = resumo, abaixo). Só a criação entra no feed.
- `GET /api/comunidade/pessoas` → todo mundo visível (eu primeiro, depois por atividade mais recente):
  `[{id, nome, vistos, noAno, avaliacoes, listas, ultimo:{t, chave, itemId, titulo}|null}]`.
- `GET /api/comunidade/perfil/:uid` → `{pessoa, bio, favoritos, stats, diario, mais}`:
  - `favoritos`: até 4 `{chave, itemId, titulo}`.
  - `stats`: `{vistos, noAno, horasNoAno, media, porEstrela:[n1,n2,n3,n4,n5], porMes:[12 números do ano corrente]}`
    (`media` com 1 casa ou `null`; `horasNoAno` inteiro, da soma das `duracao` das sessões do ano).
  - `diario`: sessões da pessoa, mais novas primeiro, paginadas (`antes`, `limite`), cada uma com `avaliacao` (forma
    pública) quando existir para aquele filme.
- `GET /api/comunidade/perfil/:uid/avaliacoes` → `{itens, mais}` (só as com estrelas, texto ou coração; mais novas primeiro).
- `PUT /api/comunidade/perfil {bio, favoritos}` → o próprio perfil (`bio` até 160; até 4 favoritos). Guardado em `data/perfis.json`.
- `GET /api/comunidade/filme/:chave` → `{media, total, porEstrela, avaliacoes, viram, listas}`: `avaliacoes` mais
  curtidas primeiro, depois mais novas; `viram` = `[{de, vezes, ultimo}]`; `listas` = resumos das listas com o filme.
- Listas (`data/listas.json`):
  - `GET /api/listas` → resumos de todas, mais novas primeiro: `{id, de, titulo, descricao, numerada, qtd, capas:[itemId×até 4], curtidas, comentarios, euCurti, criada, atualizada}`.
  - `GET /api/listas/:id` → o resumo mais `filmes:[{chave, itemId, titulo, nota}]` na ordem.
  - `POST /api/listas {titulo, descricao, numerada, filmes}` → a lista (dono = eu). `titulo` 1–80, `descricao` até 500,
    até 300 filmes, `nota` até 140.
  - `PUT /api/listas/:id {…}` → só o dono. `DELETE /api/listas/:id` → dono ou admin; leva junto curtidas e comentários.
  - Para colocar um filme numa lista existente o cliente lê a lista e manda `PUT` com `filmes` inteiro.
- Curtidas (`data/curtidas.json`): `POST /api/curtir {alvo}` liga/desliga → `{curtido, total}`. `alvo`:
  `r:<chave>:<uid>` (avaliação) ou `l:<id>` (lista). Curtir a própria coisa → 400 `{"error":"proprio"}`; alvo que não
  existe → 404.
- Comentários (`data/comentarios.json`): `GET /api/comentarios?alvo=…` → `[{id, alvo, de, texto, t}]` em ordem de
  data; `POST /api/comentarios {alvo, texto}` (1–1000) → o comentário; `DELETE /api/comentarios/:id` → autor, dono do
  alvo ou admin.
- Avisos (`data/avisos.json` guarda só `uid → lidoAte`): `GET /api/avisos` → `{naoLidos, itens}` (últimos 50,
  mais novos primeiro) com `{tipo:"curtiu"|"comentou"|"respondeu", t, de, alvo, titulo, trecho}`, gerados das curtidas e
  comentários de outras pessoas nas **minhas** avaliações e listas, e de comentários novos em coisas onde eu já comentei
  (`respondeu`). `POST /api/avisos/lidos` → `{ok:true}`. `/api/estado` ganha `avisos` (número de não lidos).
- Apagar uma avaliação: `DELETE /api/diario/:chave` (a própria) → `{ok:true}`; leva junto curtidas e comentários dela.

### 11.4 Telas (iguais no site e no iPhone)
**Entrada.** Site: item **"Comunidade"** na barra de cima (depois dos itens atuais), com um ponto vermelho quando há
avisos. iPhone: botão com o ícone de pessoas na barra da Início (ao lado do avatar), com o mesmo ponto, e item
**"Comunidade"** no menu do avatar. Rotas do site: `#/comunidade`, `#/comunidade/listas`, `#/pessoa/<uid>`,
`#/resenha/<chave>/<uid>`, `#/lista/<id>`, `#/avisos`.

**Comunidade (feed).** Título **"Comunidade"**, sino de avisos à direita (com número). Uma fileira de avatares
(todo mundo, eu primeiro com "Você") → perfil. Abas **"Atividade"** e **"Listas"**.
Cartões do feed:
- viu: "**Vi** viu *Duna*" (ou "reviu"), tempo relativo à direita, pôster pequeno à esquerda. Tocar → Detalhe.
- avaliou: pôster, "**Vi** avaliou *Duna*", estrelas, coração se curtiu, "reviu" se revisto, o texto até 4 linhas
  com **"ler mais"**. Spoiler: se eu ainda não vi o filme, o texto aparece desfocado com
  **"Tem spoiler · Mostrar"**; se já vi, aparece direto. Ações: coração de curtir com número (não aparece nas minhas),
  balão com número de comentários. Tocar → Resenha.
- lista: "**Ota** criou a lista *Terror de domingo* · 12 filmes" com 4 pôsteres sobrepostos. Tocar → Lista.
Vazio: **"Ainda não tem atividade por aqui."** / "Quando alguém terminar um filme, ele aparece aqui."
Fim do feed: carrega mais ao chegar perto do fim.

**Perfil.** Avatar grande, nome, bio. Faixa: **"312 filmes · 48 em 2026 · média 3,8"**. **Favoritos**: 4 pôsteres
(no meu: **"Escolher favoritos"** quando vazio, e **"Editar perfil"** com bio e favoritos escolhidos entre os filmes
que vi). Abas **"Diário"**, **"Resenhas"**, **"Listas"**, **"Números"**:
- Diário: por mês ("Dezembro de 2026"), cada linha com o dia grande, pôster, título, estrelas, coração, ícone de
  revisto. Tocar → a resenha se houver, senão o Detalhe.
- Resenhas: cartões como no feed.
- Listas: as listas da pessoa.
- Números: barras por mês do ano corrente ("Filmes por mês em 2026"), distribuição de estrelas (5 barras),
  "Horas em 2026: 96".

**Resenha.** Pôster, título e ano, autor e data ("Vi em 5 dez"), estrelas, coração, "reviu", texto completo (com o
mesmo cuidado de spoiler), curtidas ("12 curtidas"), comentários (autor, tempo, texto; apagar os meus ou, se for na
minha resenha, qualquer um), campo **"Escreva um comentário…"** com **Enviar**. Na minha: **Editar** e **Apagar**
(confirmação "Apagar sua resenha de Duna?").

**Escrever resenha** (folha): título do filme, 5 estrelas (tocar de novo na mesma tira), **"Gostei"** (coração),
**"Vi em"** (data, padrão hoje), **"Já tinha visto antes"** (revisto), campo **"O que você achou?"**, **"Tem spoiler"**,
**Salvar** / **Cancelar**. Abre do Detalhe (**"Avaliar"** / **"Editar minha resenha"** na seção "Da comunidade") e do
"E aí?" (link **"Escrever mais"** depois de salvar).

**Detalhe: "Da comunidade"** (no lugar de "Na casa"): **"3,8 ★ · 5 avaliações"** e as 5 barras; avatares de quem viu
("Vi viu 2×"); até 3 resenhas (mais curtidas primeiro) com curtir; **"Ver todas"**; **"Está em 2 listas"** → as
listas; botões **"Avaliar"** (ou "Editar minha resenha") e **"Adicionar a uma lista"**. Sem nada:
"Ninguém avaliou ainda." com **Avaliar**.

**Listas.** Grade de cartões (4 pôsteres em leque, título, dono, "12 filmes", curtidas). **"Nova lista"** → editor:
**Título**, **Descrição**, **"Numerada"**, **"Adicionar filmes"** (busca na biblioteca), reordenar (arrastar no site;
modo Editar no iPhone), remover, nota curta por filme; **Salvar**. Lista: cabeçalho, dono, descrição, filmes
(numerados se `numerada`), curtir, comentários; na minha: **Editar** e **Apagar** ("Apagar a lista Terror de domingo?").
**"Adicionar a uma lista"** (do Detalhe): folha com as minhas listas (marca as que já têm o filme) e **"Nova lista"**.

**Avisos.** "**Vi** curtiu sua resenha de *Duna*", "**Ota** comentou na sua lista *Terror de domingo*: “boa!”",
"**Vi** respondeu na resenha de *Duna*". Abrir a tela marca como lidos. Vazio: **"Nenhum aviso por enquanto."**

**Tempo relativo:** "agora", "há 5 min", "há 2 h", "ontem", "seg, 30 nov" (mesmo ano), "30 nov 2025".
**Toasts:** "Resenha salva.", "Resenha apagada.", "Lista salva.", "Lista apagada.", "Adicionado a Terror de domingo.",
"Comentário apagado.", "Não consegui salvar. Tente de novo.".

### 11.5 Mock e capturas
O mock (`tools/mockjf`) implementa §11 em memória com dados de exemplo (3 pessoas, ~30 sessões, 8 avaliações com e
sem texto, 1 com spoiler, 2 listas, curtidas, comentários e 2 avisos não lidos). Capturas novas no iPhone: feed,
perfil (Diário e Números), resenha com comentários, escrever resenha, Da comunidade no Detalhe, listas, editor de
lista, adicionar a uma lista, avisos.
