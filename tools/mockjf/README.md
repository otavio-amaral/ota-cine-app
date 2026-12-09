# mockjf: um Jellyfin de mentira para o OTA Cine

Servidor em Python puro (só a biblioteca padrão) que imita a API do Jellyfin que o OTA Cine usa.
Serve para ver o **app web** (no Windows) e o **app nativo** (no simulador do iPhone, no runner macOS do GitHub)
mostrando **os mesmos dados**, e comparar as telas lado a lado.

## Rodar

```
python tools/mockjf/server.py --port 8099 --host 0.0.0.0
```

- `--host 127.0.0.1` (padrão) atende só esta máquina. `0.0.0.0` atende a rede local. `::` atende IPv4 e IPv6.
  No Windows, use `http://127.0.0.1:8099` e não `localhost`, ou suba com `--host ::`: o Windows tenta o IPv6 primeiro
  e cada pedido leva 2 s a mais.
- `--all-fields`: as listas devolvem todos os campos, sem olhar o `Fields=`.
- `--quiet-static`: não registra no log os arquivos do app web.
- Teste rápido (com o servidor rodando): `python tools/mockjf/smoke_test.py http://127.0.0.1:8099`
- Roteiro do app web, sem navegador (refaz as chamadas do `app.js` em cada tela e confere campos e status; no fim chama `/mock/reset`):
  `python tools/mockjf/web_replay.py --base http://127.0.0.1:8099`

## Endereços

| O quê | URL |
|---|---|
| App web (referencia-web/) falando com o mock | `http://<host>:8099/` |
| **Base da API para o app nativo** | `http://<host>:8099/jf` |
| Config do Cine Cápsula | `GET /api/config` devolve `{"lanBase": "http://<host>:8099/jf"}` |
| Diário do player | `POST /api/log` devolve 204 |
| Estado atual (favoritos, posições, ids, token) | `GET /mock/state` |
| Voltar ao estado inicial | `POST /mock/reset` |

No simulador do iPhone, `127.0.0.1` é o próprio Mac, então `http://127.0.0.1:8099/jf` funciona no runner.
Como é HTTP, o app nativo precisa de `NSAllowsLocalNetworking` (ou de uma exceção de ATS) no Info.plist.

## Login

- **Qualquer usuário e senha.** A senha `errada` devolve **401**, para ver a mensagem de erro do login. Usuário vazio também devolve 401.
- **Cada nome é um usuário** (sem diferença de acento ou maiúsculas). O `User.Id` sai do nome, então dois nomes = dois usuários.
  - `demo`, `teste` e `convidado` são o **usuário principal**: `User.Id` fixo `0a7ac1e0000040008000000000000001`, admin, e o
    nome digitado vira o `User.Name` (como antes).
  - O login `demo` (o do CI) sempre recebe o `AccessToken` fixo `m0ckt0ken0a7ac1e00000000000000001`. Os outros logins recebem
    **um token novo a cada vez** (dois aparelhos = duas sessões, como no Jellyfin). O token fixo vale sempre, para o usuário principal:
    no web dá para gravar `localStorage['cine.auth'] =
    {"token":"m0ckt0ken0a7ac1e00000000000000001","userId":"0a7ac1e0000040008000000000000001","userName":"Teste","isAdmin":true}`.
  - `ota` também é admin. Os outros nomes não são (`Policy.IsAdministrator: false`).
  - Já existem desde o início (aparecem em `/Users/Public` e em `pessoas`): o principal, `ota`, `Vi` e `Zeca`.
  - `convidada` (ou os nomes da variável de ambiente `PESSOAS_OCULTAS`, separados por vírgula) fica fora da Comunidade,
    como no `server.js`: 403 `{"error":"oculta"}` nas rotas do §11, `pessoas: []` e `avisos: 0` no `/api/estado`.
  - Nomes que começam com `semsync` ou `nosync` têm `Policy.SyncPlayAccess: "None"` (para ver a mensagem de Sessão a dois desligada).
    Os outros têm `CreateAndJoinGroups`.
- A API pede um token (cabeçalho `Authorization: MediaBrowser ... Token="..."`, `X-Emby-Token` ou `?ApiKey=`/`?api_key=`),
  mas aceita **qualquer** valor que não esteja vazio (token desconhecido = usuário principal). Sem token, a resposta é 401, como no Jellyfin.
  Imagens e legendas não pedem token.
- `--strict-auth`: como o Jellyfin 12.4 desta casa (`EnableLegacyAuthorization=false`): no `/jf` só valem o cabeçalho
  `Authorization` com `Token="..."` e `?ApiKey=` (`api_key`, `X-Emby-Token` e `X-Emby-Authorization` dão 401), e só tokens
  emitidos pelo login (ou o fixo). A `/api` continua com as regras do contrato (§0.3).

## O que o mock implementa (tudo sob `/jf`)

| Rota | Observação |
|---|---|
| `POST /Users/AuthenticateByName` | `{Username, Pw}` → `AccessToken`, `User{Id, Name, Policy{IsAdministrator:true}}`, `SessionInfo`, `ServerId` |
| `GET /System/Info/Public`, `/System/Ping`, `/Users/Public`, `/Branding/Configuration` | públicos |
| `GET /Items`, `GET /Users/{uid}/Items` | `IncludeItemTypes`, `Ids`, `searchTerm`, `NameStartsWith`, `Genres` (separados por \|), `Years`, `PersonIds`, `Filters` (IsFavorite, IsPlayed, IsUnplayed, IsResumable), `IsFavorite`, `IsPlayed`, `SortBy`/`SortOrder` (DateCreated, SortName, ProductionYear, PremiereDate, CommunityRating, Runtime, DatePlayed, Random...), `StartIndex`, `Limit`, `Fields`, `EnableUserData` |
| `GET /Items/{id}`, `GET /Users/{uid}/Items/{id}` | item completo, com `UserData` (ids de pessoas devolvem um item `Person`) |
| `GET /Items/{id}/Similar`, `/Movies/{id}/Similar` | por gêneros em comum + mesma coleção; `limit` (padrão 12) |
| `GET /UserItems/Resume`, `/Users/{uid}/Items/Resume`, `/Items/Latest`, `/UserViews`, `/Genres` | extras para o nativo |
| `GET /Shows/{id}/Seasons`, `GET /Shows/{id}/Episodes` | série de teste "Sinal Fraco": temporadas em ordem; episódios temporada a temporada (`seasonId`, `season`, `startItemId`, `Limit`) |
| `GET /Shows/NextUp` | como o Jellyfin: por série, o primeiro episódio não visto depois do último visto; pela metade só com `enableResumable` (padrão true); série sem episódio visto só sem `disableFirstEpisode`. `Resume` aceita `IncludeItemTypes=Episode` |
| `POST\|DELETE /UserFavoriteItems/{id}`, `/Users/{uid}/FavoriteItems/{id}` | liga ou desliga `IsFavorite` na memória; devolve o `UserData` |
| `POST\|DELETE /UserPlayedItems/{id}`, `/Users/{uid}/PlayedItems/{id}` | assistido / não assistido (numa série ou temporada, marca todos os episódios dela, como o Jellyfin) |
| `GET\|POST /UserItems/{id}/UserData` | ler / gravar UserData |
| `POST /Sessions/Playing`, `/Playing/Progress`, `/Playing/Stopped` | grava `PositionTicks` na memória (o log mostra filme, posição, áudio, legenda e modo). Ao parar com 90% ou mais do `RunTimeTicks`, marca como assistido |
| `POST /Sessions/Logout`, `/Library/Refresh`, `/Sessions/Capabilities[/Full]`, `/Sessions/Playing/Ping`; `DELETE /Videos/ActiveEncodings` | 204 |
| `GET\|POST /Items/{id}/PlaybackInfo` | `MediaSources` + `PlaySessionId` (em contêiner que não é mp4, vem com `TranscodingUrl`) |
| `GET /Items/{id}/Images/{Primary\|Backdrop\|Thumb\|Logo}[/0]` | arquivos gerados. `maxWidth`/`width`/`fillWidth` (e alturas) escolhem a menor variante que serve. Primary 300/600, Backdrop 640/1280, Thumb 640, Logo 800 (PNG transparente) |
| `GET /Items/{personId}/Images/Primary` | foto de elenco (só para quem tem `PrimaryImageTag`) |
| `GET\|HEAD /Videos/{id}/stream.mp4` (e `/stream`, `/stream.mkv`...) | **sempre o mesmo vídeo de teste**, com `Range` (206, `Content-Range`, sufixo, 416) |
| `GET /Videos/{id}/master.m3u8` | HLS real (TS de 6 s): `AudioStreamIndex` de faixa em inglês dá a versão em inglês; as outras dão a versão em português |
| `GET /Videos/{id}/{msid}/Subtitles/{index}[/0]/Stream.vtt` | WebVTT. Faixas forçadas recebem `forced.vtt` |
| `GET /Users/Me`, `GET /Users/{id}`, `GET /Users/Public` | por token; `Policy.IsAdministrator` e `Policy.SyncPlayAccess` como acima |
| `GET /GetUtcTime` | `RequestReceptionTime`/`ResponseTransmissionTime` com 7 casas e `Z` (sem token, como no Jellyfin) |
| `/SyncPlay/*` e a WebSocket (`/jf/socket?ApiKey=<token>`) | ver "SyncPlay" abaixo |

Os filmes ganharam `ProviderIds.Tmdb` (ids reais do TMDB) e o Azkaban (12) e o No Aranhaverso (10) ganharam `Chapters`
(`StartPositionTicks`, `Name` "Capítulo 01"...), no carregamento do `library.json` (o arquivo não muda).

Rotas que o mock não conhece devolvem 404, e o log marca a linha com `<-- NAO IMPLEMENTADO`.

## SyncPlay (Sessão a dois)

Imita o Jellyfin 12.4 conforme `spec/syncplay-notas.md` (seção 4 = máquina de estados): `GET /SyncPlay/List`, `GET /SyncPlay/{id}`,
`POST /SyncPlay/New` (200 + `GroupInfoDto`), `Join`, `Leave`, `SetNewQueue`, `Ready`, `Buffering`, `Pause`, `Unpause`, `Stop`, `Seek`,
`Ping`, `SetIgnoreWait` (204; erros de grupo só pela WebSocket: `NotInGroup`, `GroupDoesNotExist`).
Políticas: `New` precisa de `CreateAndJoinGroups`; `List`/`Join`/`GET {id}` de `CreateAndJoinGroups` ou `JoinGroups`; o resto
precisa que o usuário tenha alguma sessão num grupo (senão 403).

- **Sessão = token.** As mensagens vão para as WebSockets abertas com o mesmo token; sem WebSocket, se perdem (como no Jellyfin).
  O `deviceId` da URL não é lido.
- **WebSocket** em qualquer caminho do `/jf` com `Upgrade: websocket` (`/jf/socket` por convenção), token por `?ApiKey=`, `?api_key=`
  ou cabeçalho. Ao conectar: `{"MessageType":"ForceKeepAlive","MessageId":"…","Data":60}`. Cada `{"MessageType":"KeepAlive"}` recebe
  `KeepAlive` de volta. 45 s sem mensagem: `ForceKeepAlive` de novo; 60 s: fecha. Responde ping com pong.
- **Fechar a última WebSocket da sessão tira a sessão do grupo** (os outros recebem `UserLeft`). Grupo vazio é apagado.
- Estados `Idle`/`Waiting`/`Paused`/`Playing`, atraso `D = max(2 × maior ping, 500 ms)`, tolerância de 500 ms (60 s em `Ready` com
  `IsPlaying: true`), checagem do `PlaylistItemId` (`PlayQueue SetCurrentItem`), quem entra tocando pausa os outros até ficar pronto,
  espera de grupo de 30 s, e `New` com um filme sendo reportado (`/Sessions/Playing` sem `Stopped`) herda o filme.
- Teste: `python tools/mockjf/syncplay_test.py http://127.0.0.1:8099` (dois clientes por HTTP + WebSocket).
- `GET /mock/state` mostra os grupos (`SyncPlay`) e os usuários (`Users`). `/mock/reset` não mexe nos grupos.

## API da casa (`/api`, spec/recursos.md)

Em memória, com as regras de autenticação do contrato (§0.3: `Authorization ... Token="…"`, `X-Emby-Token` ou `?api_key=`;
sem token: 401 `{"error":"login"}`). Erros: `{"error":"<código>"}` com 400/403/404. Datas como o `toISOString()` do Node.

| Rota | Observação |
|---|---|
| `GET /api/eu` | `{id, nome, admin}` |
| `GET /api/estado` | §0.6; `tmdb: false` |
| `GET /api/historico` | §1. O mock grava as linhas a partir de `/Sessions/Playing` (`inicio`), `/Sessions/Playing/Stopped` (`fim`), `POST`/`DELETE` em `PlayedItems` (`visto`/`naoVisto`) |
| `GET\|POST /api/convites`, `DELETE /api/convites/:id` | §2.3 (3 h de validade). `DELETE` → `{"ok":true}`. Convites trazem também `para:{id,nome}` |
| `GET\|POST /api/sala/:grupoId` | §2.4. `n` = milissegundos do servidor, sempre crescente. `POST` devolve o evento |
| `GET /api/notas`, `PUT /api/notas/:chave` | §3, só admin. `autor` = `{id,nome}`. `PUT` devolve a nota (ou `null` quando ela fica vazia e é apagada) |
| `GET\|POST /api/diario`, `GET\|DELETE /api/diario/:chave` | §5.1 + §11.2: `texto`, `spoiler`, `curtiu`, `vistoEm`, `revisto`; campo ausente mantém o valor anterior, `null` apaga. `GET :chave` manda `outras` sempre (§11.0, sem revelação às cegas) na forma pública. `DELETE` leva curtidas e comentários |
| `GET\|POST\|DELETE /api/nossa-lista`, `POST /api/nossa-lista/progresso` | §8. `por` = `{id,nome}`. As escritas devolvem a lista do par |
| `GET\|POST /api/pedidos`, `PATCH\|DELETE /api/pedidos/:id` | §9.1. `PATCH` devolve o pedido, `DELETE` → `{"ok":true}` |
| `/api/saga`, `/api/tmdb-img/...` | 404 `{"error":"tmdb"}` (sem `TMDB_KEY`) |
| `GET /api/comunidade/feed`, `/pessoas`, `/perfil/:uid`, `/perfil/:uid/avaliacoes`, `/filme/:chave`; `PUT /api/comunidade/perfil` | §11.3, mesmas formas do `server.js`; paginação `antes`/`limite`/`mais` |
| `GET\|POST /api/listas`, `GET\|PUT\|DELETE /api/listas/:id` | §11.3; `?de=<uid>` filtra por dono. `PUT` só o dono, `DELETE` dono ou admin |
| `POST /api/curtir`, `GET\|POST /api/comentarios`, `DELETE /api/comentarios/:id` | §11.3 (`r:<chave>:<uid>` ou `l:<id>`; a própria coisa = 400 `proprio`) |
| `GET /api/avisos`, `POST /api/avisos/lidos` | §11.3; `/api/estado` traz `avisos` (não lidos) |

Dados de exemplo (voltam com `/mock/reset`): nota do `ota` no Azkaban (com "chegou a pedido da Vi") e no No Aranhaverso (com
`posCreditos` 85 s antes do fim), avaliações da Vi e do `ota` no Azkaban, o pedido "Duna" da Vi (`vou_buscar`) e a Nossa lista
principal + Vi (Devoradores com "paramos em 1:12" e La La Land).

**Comunidade (§11.5):** ota, Vi e Zeca com 30 sessões nos últimos 140 dias (Azkaban, La La Land e Aranhaverso revistos),
mais os assistidos do usuário principal na biblioteca (Câmara Secreta, Cálice de Fogo 2×, Esperança), que fazem o papel da
importação do Jellyfin; 8 avaliações (Vi: Azkaban 5★ com resenha e coração, La La Land 4★ revisto, Incêndios só coração; ota:
Azkaban 4★ revisto, Incêndios 5★ com **spoiler**, Através 4★ com frase; Zeca: Aranhaverso 5★ revisto, Cantiga 3★ sem texto);
listas "Para chorar no sofá" (Vi) e "Maratona Harry Potter" (principal, numerada); curtidas e comentários; bio e favoritos
da Vi e do ota; **2 avisos não lidos** para o principal (o `demo` do CI), a Vi e o ota (o ota tem também um "respondeu" já lido).
As sessões do histórico (`visto`, `fim` com 90%) e o `vistoEm` das avaliações entram como no servidor.
Se o app nativo pedir algo que falta, o log mostra.

Como no Jellyfin de verdade, as **listas** só trazem os campos básicos mais os que o `Fields=` pede
(`Overview`, `People`, `MediaSources`, `Genres`, `Taglines`, `Studios`...). O **item sozinho** traz tudo.

## Os dados (fixtures/)

Gerados por `make_fixtures.py` (precisa de Pillow e ffmpeg; rode no Windows). A pasta `fixtures/` vai para o repositório
(cerca de 8,5 MB), então o servidor não precisa de nada além do Python.

```
python tools/mockjf/make_fixtures.py              # tudo
python tools/mockjf/make_fixtures.py --no-video   # só JSON + imagens
python tools/mockjf/make_fixtures.py --no-images  # só JSON + vídeo, mantendo as imagens
```

- **Série "Sinal Fraco"** (criada pelo `server.py`, fora do `library.json`): 2 temporadas, 5 episódios; T1:E1 visto e T1:E2 parado
  em 20 min (voltam assim no `/mock/reset`). Ids estáveis (md5 de `tv:<nome>`), com as chaves `tv_*` em `ids.json`.
- **Ids:** vêm de `tools/screenshots/ids.json` (chave curta → id de 32 hex), o mesmo arquivo que o CI usa.
- **15 filmes**, com os títulos da biblioteca real: os 8 Harry Potter, Jogos Vorazes (Cantiga 2023, Esperança - O Final 2015),
  Homem-Aranha (No Aranhaverso 2018, Através do Aranhaverso 2023), Devoradores de Estrelas 2026, La La Land 2016, Incêndios 2010.
  Sinopses e frases curtas são textos próprios. O elenco tem nomes fictícios com os papéis dos personagens.
  Cerca de 2/3 dos atores têm foto (silhueta). Direção e roteiro não têm foto.
- **Classificação:** L, 10, 12, 14, 16 e 18, algumas com prefixo `BR-`.
- **Ordem de "Adicionados recentemente"** (`DateCreated`, do mais novo para o mais antigo): Devoradores, Através do Aranhaverso,
  Cantiga, Incêndios, La La Land, Esperança, No Aranhaverso, e os Harry Potter do 8 ao 1.
- **Continue assistindo:** Azkaban (48 min), La La Land (71 min), Através do Aranhaverso (25 min), nessa ordem de `LastPlayedDate`.
- **Minha lista:** Pedra Filosofal, Devoradores, Incêndios, No Aranhaverso. **Assistidos:** Câmara Secreta, Cálice de Fogo, Esperança.
- **Faixas:** a maioria tem PT AAC estéreo + PT AC3 5.1. Azkaban tem PT AAC + EN AC3 5.1 e duas legendas PT (completa e forçada).
  Incêndios tem áudio em francês + legenda PT.
  Devoradores está em contêiner `mkv`, o que força o modo Transcode/HLS no web. Os outros abrem em DirectPlay.
- **Coleções (sagas):** pela regra atual do web (`sagaInfo`: o texto antes de `: ` com até 4 palavras, senão antes de ` - ` com até 3,
  senão a primeira palavra com hífen, senão as 2 primeiras palavras) saem "Harry Potter" (8), "Jogos Vorazes" (2) e
  **"Homem-Aranha" (2: os dois Aranhaverso, chave `homem-aranha`)**.
- **Vídeo de teste:** 60 s, 1280x720, H.264 High, com contador de segundos e relógio na tela. Tem duas faixas AAC:
  1 = `por` "Português" (tom de 440 Hz), 2 = `eng` "English" (tom de 660 Hz). Usa faststart.
  Todos os filmes tocam esse arquivo. Os metadados continuam dizendo que o filme tem cerca de 2 h, então retomar em
  "48 min" passa do fim do vídeo. Para testar o player, use "Do começo".
