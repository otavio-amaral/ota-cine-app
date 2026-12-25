# Demo launch-argument contract (OTA Cine iOS)

The `Capturas do simulador` workflow (`.github/workflows/screenshots.yml`) boots an
iPhone simulator, starts the mock Jellyfin (`tools/mockjf/server.py --port 8099`),
and launches the app once per screen:

```sh
xcrun simctl launch --terminate-running-process <udid> br.ota.cine \
  -OTADemoServer http://127.0.0.1:8099/jf -OTADemoUser demo -OTADemoPassword demo \
  -OTADemoRoute <route> -OTADemoOrientation portrait|landscape [extra keys]
```

After a fixed delay of 5 to 11 s it takes a screenshot (`xcrun simctl io <udid> screenshot`).
There is no tapping: **the app has to reach each screen by itself from these arguments.**
The screen list is in `screens.json`, the item ids in `ids.json`, and the driver is `shoot.py`.

## 1. How to read the arguments

Each `-Key value` pair lands in the `NSArgumentDomain` of `UserDefaults`. That domain is
volatile: it is never written to disk.

```swift
let d = UserDefaults.standard
let server = d.string(forKey: "OTADemoServer")   // nil means normal mode
let loggedOut = d.bool(forKey: "OTADemoLoggedOut") // "YES" -> true
let scroll = d.double(forKey: "OTADemoScroll")   // "900" -> 900
```

Never call `set(_:forKey:)` with these keys. The demo code may be wrapped in `#if DEBUG`.
The workflow builds the **Debug** configuration.

## 2. Keys

| Key | Value | Default | Meaning |
|---|---|---|---|
| `OTADemoServer` | URL, including `/jf`, no trailing slash | none | **Turns demo mode on.** This is the Jellyfin base URL for every call, used as you would use the server address typed on the login screen. |
| `OTADemoUser` | string | `demo` | Username for automatic login. |
| `OTADemoPassword` | string | `demo` | Password. The mock accepts any password. |
| `OTADemoLoggedOut` | `YES`/`NO` | `NO` | `YES` shows the login screen and skips the automatic login (see §3.2). |
| `OTADemoRoute` | route, see §4 | `home` | The screen to open once logged in. |
| `OTADemoScroll` | points (number) | `0` | Vertical content offset for the route's main scroll view (§3.5). |
| `OTADemoPlayerTime` | seconds (number) | the item's resume point, else 0 | Where `player:` routes start, paused (§3.6). |
| `OTADemoOrientation` | `portrait` / `landscape` | `portrait` | The interface orientation to force at launch (§3.7). |
| `OTADemoScrub` | seconds (number) | none | `player:` routes only: once the paused state shows, the finger is "held" on the scrubber at that film time: thumb at 1.3x, the `.seek__bubble` balloon above it and the elapsed label showing that time, the remaining label unchanged. No seek is made (§3.6). |
| `OTADemoTodosSort` | `az` / `recent` | what `cine.todos` holds (`az`) | Seeds the "Todos os filmes" sort pill, as if `cine.todos.sort` were stored. In memory only. |
| `OTADemoTodosUnseen` | `YES`/`NO` | what `cine.todos` holds (`NO`) | Seeds the "Não vistos" pill (`cine.todos.unseen`). In memory only. |
| `OTADemoRecent` | searches separated by a pipe | none | Seeds the recent searches (`cine.recent.<userId>`) right after login, newest first: `harry` + pipe + `aranhaverso` shows "harry" first. Same dedup and limit (6) as typing them. In memory only. |
| `OTADemoShowPiP` | `1`/`YES` | `NO` | Player routes: shows the Picture in Picture button (`#pPip`, between AirPlay and fullscreen) even where `AVPictureInPictureController` reports no support, as on the simulator, so the three-button pill can be checked. Tapping it there only shows the "PiP failed" toast. |
| `OTADemoCast` | `mini` / `expanded` / `audio` / `subtitle` | none | Shows a fake Chromecast session once the route is ready (the Cast SDK stays off in demo mode): "Harry Potter e a Pedra Filosofal" on the TV "Sala", paused at 0:14 of 2:32:21, audio "Português · Estéreo" / "Português · 5.1" (5.1 selected), one subtitle "Português (forçada)" (off), TV volume 45%, backdrop of the Pedra Filosofal from the mock. `mini` = the mini bar above the tab bar; `expanded` = the full-screen TV controller; `audio` / `subtitle` = the controller with the "Áudio" / "Legendas" list open. The buttons do nothing (no TV). |
| `OTADemoSessao` | `convite` / `pessoas` / `sala` / `contagem` / `player` / `motivos` | none | Shows a fake "Sessão a dois" (spec/recursos.md §2) once the route is ready; no WebSocket, SyncPlay or `/api` call is made. The partner is "vi"; the people list is "Vi" and "Mãe". The film is the route's (`detail:` / `player:`), else Azkaban. `convite` = the invite banner at the top of Início ("Vi te chamou para ver …", Entrar / Agora não); `pessoas` = the "Assistir com…" sheet over the Detail; `sala` = the waiting room with both avatars, Vi ready and the "Pronto?" button; `contagem` = the waiting room with both ready and a big "2"; `player` = the "Juntos com Vi" chip (green dot) and the "Vi pausou · pipoca" chip over the paused player; `motivos` = the chip plus the Pipoca / Banheiro / Volto já pills above the bottom bar. The buttons do nothing. |
| `OTADemoCasa` | `nota` / `admin` / `editor` / `cena` / `chegou` / `copia` / `diario` / `eai` / `nacasa` / `falas` / `sono` / `ingles` / `elenco` / `guardar` / `dormir` / `nossa` / `comquem` / `trapaca` / `pedidos` / `pedidosadmin` / `pedidochegou` / `lombadas` / `pedir` / `comunidade` / `comunidadelistas` / `numeros` / `editarperfil` / `escrever` / `adicionarlista` / `editorlista` | none | Fakes the house features of spec/recursos.md §3–§9 in memory, before the route opens; no `/api` call is made and nothing is stored. The film is the route's (`detail:` / `player:`), else Azkaban. The people are "vi" and "mãe"; the curator is "ota". `nota` = the route film carries a curator's note by ota ("O melhor da saga…", with the post-credits scene 1 min before the end, so "Fica! Tem cena depois dos créditos.") seen by a plain member; `admin` = the same note seen by ota (admin), with the pencil; `editor` = as `admin`, with the "Nota do curador" editor sheet open; `cena` = as `admin`, for `player:` routes: with `-OTADemoPlayerTime` inside the last 10 min and before the scene, the "Pular para a cena" pill shows bottom right (and the tracks menu gets "Curador › Marcar cena pós-créditos aqui"); `chegou` = Cantiga, Incêndios and Devoradores de Estrelas arrived (NOVO badges, the "Chegou desde a sua última visita" shelf after Continue assistindo, with "chegou a pedido da Vi" / "chegou a pedido da mãe" under the first two) and Pedra Filosofal has a new copy (CÓPIA NOVA badge); `copia` = the route film has a new copy ("Cópia nova: agora em …" under the meta line; the Informações seals as usual); `diario` = 13 fake sessions, one every 3 days at 21:40 ending 3 days ago, the last 5 rated (some "com Vi"), for the `diario` route; `eai` = the "E aí?" sheet over the route film's Detail ("2 pessoas avaliaram"); `nacasa` = the route film already rated, with Vi's and Mãe's ratings in "Na casa" under the synopsis; `falas` = five lines saved in the "Caderno de falas" (Azkaban, La La Land, Aranhaverso; one hour apart, newest first), for the `falas` route; `sono` = the route film carries a Modo cama mark (slept at 1:12:03, scene from 1:11:30) and the "Você dormiu em 1:12:03." sheet is open over its Detail; the five player modes below fill the pt-BR subtitle with five invented lines around `-OTADemoPlayerTime` (the third, a two-line dialogue, covers that time) instead of the mock's subtitle: `ingles` = English audio chosen and "Só quando eu pedir" on for the route film (no subtitle shown by default; the "O que ele disse?" button left of −10 s; the line under way already revealed, as after tapping it); `elenco` = the "Elenco" sheet open over the paused player (actors with "Você viu em …" / "Também em … · você ainda não viu"); `guardar` = "Guardar a cena" tapped: the 1080×1350 card is drawn from the film's backdrop (the mock's clip has no real frame) with the dialogue line, and the system share sheet is open; `dormir` = "Dormir em 30 min" on: the moon with "30:00" leads the right-hand pill (the timer does not run in demo mode); `nossa` = the route film, La La Land and Aranhaverso are in the Nossa lista with Vi (spec/recursos.md §8; the route film "paramos em 1:12"): the Detail shows the filled double-heart button in the action row (circles shrink to 42 on phones up to 420 pt wide) and the Início shows the "Nossa lista · com Vi" shelf after Minha lista, with "Juntos · paramos em 1:12" under that card; `comquem` = as `nossa`, with the "Com quem?" sheet open over the Detail (Vi checked, Mãe not); `trapaca` = as `nossa`, with the "Esse é da Nossa lista. Assistir sem Vi?" sheet open over the Detail ("Chamar Vi", "Assistir mesmo assim", Cancelar); nothing plays; `pedidos` = four of my requests (spec/recursos.md §9.1) for the `pedidos` route: Aftersun "Pedido" with a note, Duna: Parte Dois "Vou buscar" with an answer, Pedra Filosofal "Chegou" with "Ver o filme", Retrato de uma Jovem em Chamas "Não achei"; `pedidosadmin` = ota (admin) sees five requests from Vi and Mãe under "Abertos" / "Resolvidos", with the Vou buscar / Chegou / Não achei pills and the answer field, and the avatar menu says "Pedidos (3)"; `pedidochegou` = the "Chegou o filme que você pediu: Harry Potter e a Pedra Filosofal" banner on the Início, with "Ver o filme" and "Entendi"; `lombadas` = `tmdb: true` and a fake Jogos Vorazes saga for `colecao:jogos vorazes` (spec/recursos.md §9.2): Jogos Vorazes (2012), Em Chamas (2013) and A Esperança – Parte 1 (2014) show as dimmed posters (no image in demo mode, the title instead) with the "FALTA" badge before O Final, in year order; `pedir` = as `lombadas`, with the "Pedir este filme?" sheet open for Jogos Vorazes (2012); `comunidade` = a fake Comunidade (spec/recursos.md §11.5) for the `comunidade`, `avisos`, `pessoa:`, `resenha:`, `listacomunidade:` and `detail:` routes: four people (the demo user, Vi, ota, Mãe), 13 feed items (watched, reviewed with stars / heart / text, one with a spoiler blurred as "Tem spoiler · Mostrar", lists created), three lists (Vi's, ota's numbered one and the demo user's own), profiles with bio, favourites, a diary and numbers (the demo user's own profile has no favourites, so "Escolher favoritos" shows), Vi's review of the route film with three comments, the route film's "Da comunidade" section under the synopsis ("4,3 ★ · 3 avaliações", who watched, three reviews, "Está em 1 lista") and four notices, two unread (red dot on the people button next to the avatar, "2" on the bell); `comunidadelistas` = as `comunidade`, with the "Listas" tab of the Comunidade selected ("Nova lista" pill above the grid); `numeros` = as `comunidade`, with profiles opening on the "Números" tab (bars per month, stars, "Horas em …"); `editarperfil` = as `comunidade`, with the "Editar perfil" sheet open over the demo user's own profile (`pessoa:eu`); `escrever` = as `comunidade`, with the "Escrever resenha" sheet open over the route film's Detail (empty: the demo user has not reviewed it); `adicionarlista` = as `comunidade`, with the "Adicionar a uma lista" sheet open over the route film's Detail ("Nova lista" and the demo user's "Domingo à noite"); `editorlista` = as `comunidade`, with the list editor open over the demo user's own list (`listacomunidade:demo-l3`). |
| `OTADemoCartao` | `estados` / `real` / `teste` | none | The lock screen TV card (OTACine/Cartao). `estados` = the card in five states drawn inside the app (over everything), with the size of every film's card in the log; `real` = starts the Live Activity; `teste` = starts it and presses every button against the fake Chromecast (`tools/mocktv/tv.py`), logging `CARTAO ok/FALHOU …` and `CARTAO FIM falhas=N`. In `screens.json`, `tv` starts the fake Chromecast, `lock` locks the simulator before the photo and `expect` is a line the app log must have. |
| `OTADemoSeason` | season number | none | `serie:` routes only: that season is already picked in the series page (the pill pressed and its episodes listed), as if chosen earlier in the session (`SeriesSeasonMemory`). Without it the page opens on the season of the "episódio da vez". An unknown number logs `OTADemo error unknown season`. |
| `OTADemoMenu` | `YES`/`NO` | `NO` | `detail:` / `serie:` routes: the ⋯ ("Mais opções") shows open. The system menu cannot be opened from code, so demo mode shows a popover anchored to the ⋯ with the same items, in the same order and with the same SF Symbols (`DemoMenuReplica` in Demo.swift). |

Unknown keys are ignored. The app also ignores every other `-OTADemo*` key when `OTADemoServer` is absent.

## 3. Behavior in demo mode

### 3.1 Clean, non-persistent session
- Do not read or write the stored session: no Keychain, no saved token, server, user or
  favorites cache in `UserDefaults`. Every launch starts from the same clean state, so the screenshots are deterministic.
  (The CI app is ad hoc signed and has no Keychain entitlement anyway.)
- Use a fixed DeviceId: `ota-demo-device`.
- Show no onboarding, permission prompts, "what's new" pages or review prompts.

### 3.2 Login
- `OTADemoLoggedOut YES`: show the login screen exactly as on first launch. If the native
  login has a server field, prefill it with `OTADemoServer`. Leave username and password
  empty. **Do not focus any field** (no keyboard). Do nothing else.
- Otherwise: log in automatically through the normal API client, using
  `POST {server}/Users/AuthenticateByName` with `{"Username": OTADemoUser, "Pw": OTADemoPassword}` and the usual
  `Authorization: MediaBrowser ...` header. Keep the token and userId in memory only. If login fails, show the login screen with its normal error message.
- After login, load the Home data as usual (`GET /Items?...`, as in spec/home.md §8). Then open the route.

### 3.3 Determinism
- Hero carousel: **no autoplay**. Stay on slide 0. (The web does the same under
  `prefers-reduced-motion: reduce`, which is how the web screenshots are taken.)
- Nothing random: the "Sortear um filme" button is not pressed, so it does not matter, but no shelf or hero order may depend on randomness or on the clock.
- Image fade-ins and transitions may stay. The delays allow for them.
- Do not show toasts unless a real error happens.

### 3.4 Routes are built as real navigation
Open the route without animation, so it looks exactly as if the user had navigated there:

| Route | Resulting UI |
|---|---|
| `home` | Início tab, scrolled to the top (or to `OTADemoScroll`). |
| `detail:<id>` | Início tab with Detail for `<id>` pushed on its stack. The back button is visible. |
| `serie:<id>` | Início tab with the series page (spec/telas.md T9) for `<id>` pushed. `<id>` must be a series of `/Items?IncludeItemTypes=Series`; otherwise it falls back to `home`. |
| `search` | Buscar tab, empty query (shows "Navegar por gênero"). The field is **not** focused. |
| `search:<query>` | Buscar tab with `<query>` typed into the field and the results showing, as the web filters while you type. Clear button visible, field **not** focused, keyboard hidden. |
| `lista` | Minha lista tab. |
| `diario` | Início tab with "Meu diário" (spec/recursos.md §5.2) pushed. Without `-OTADemoCasa diario` it shows the empty state (no `/api` in demo mode). |
| `falas` | Início tab with "Caderno de falas" (spec/recursos.md §6) pushed. Without `-OTADemoCasa falas` it shows the empty state ("Seu caderno ainda está vazio"). |
| `pedidos` | Início tab with "Pedir um filme" (or "Pedidos" for the admin, spec/recursos.md §9.1) pushed: the form and the requests. Without `-OTADemoCasa pedidos` / `pedidosadmin` the list is empty. |
| `comunidade` | Início tab with "Comunidade" (spec/recursos.md §11.4) pushed: the bell, the avatar row and the "Atividade" feed (or "Listas" with `-OTADemoCasa comunidadelistas`). Without one of the `comunidade…` modes of `OTADemoCasa` (see §3.3) it shows the empty state (no `/api` in demo mode). |
| `avisos` | Início tab with "Avisos" (Comunidade) pushed. |
| `pessoa:<uid>` | Início tab with the Comunidade profile of `<uid>` pushed. `pessoa:eu` is the demo user's own profile; `pessoa` alone (or `pessoa:demo-vi`) is Vi's. The fake people are `demo-vi`, `demo-mae` and `demo-ota`. |
| `resenha:<id>` | Início tab with Vi's review of the film `<id>` pushed (only the route film has one in the fake data, with three comments). |
| `listacomunidade:<listId>` | Início tab with a Comunidade list pushed (`lista` is the Minha lista tab). `demo-l1` = Vi's "Para chorar no sofá" (the default), `demo-l2` = ota's numbered "Maratona Harry Potter", `demo-l3` = the demo user's own "Domingo à noite" (with Editar / Apagar). |
| `todos` | Início tab with the "Todos os filmes" grid pushed (sorted by name, pt-BR). |
| `genero:<name>` | Início tab with that genre grid pushed. `<name>` is the Jellyfin genre name and may contain spaces. |
| `colecao:<key>` | Início tab with that collection grid pushed. `<key>` is the lowercase, accent-free key (spec/home.md §5.3, for example `harry potter`). |
| `player:<id>` | Detail for `<id>` pushed on Início, with the full-screen player presented over it, as after tapping "Assistir"/"Continuar". When `<id>` is an **episode**, the series page is pushed instead and the player plays the episode (title "Série · T1:E2 · Nome", spec/telas.md T11). |
| `player-tracks:<id>` | Same as `player:<id>`, plus the "Áudio e legendas" menu open (spec/player.md §10), showing the default selection (§11). |
| `player-next:<id>` | Same as `player:<id>`, plus the "Próximo" card open (spec/player.md P1) when `<id>` is a saga movie with a following one, or an episode with a following one in the series (the next one in `/Shows/{id}/Episodes`, crossing seasons; the card opens as soon as that list arrives). Paused, no countdown. |

Everything after the first `:` is the argument (ids are 32 lowercase hex characters). An
unknown route or unknown id falls back to `home`. Log a line about it.

### 3.5 `OTADemoScroll`
Apply it once, after the route's first content has rendered (Home: after the shelves
appear), with no animation. Use the same coordinate as `window.scrollY` on the web: points from
the top of the content, so the top bar's solid state at more than 40 pt applies. Clamp it to the content height.

### 3.6 Player routes
- Skip the curtain (opening screen).
- Start at `OTADemoPlayerTime` seconds and stay **paused**. The center play button shows the "play" glyph.
- **Controls always visible**: no auto-hide in demo mode. Title, scrubber, elapsed time and
  remaining time are all visible.
- **The mock serves one 60 s test clip for every film**, while `RunTimeTicks` says about 2 h
  (Azkaban: 2 h 22 min). Seeking the real player to 1830 s would run past the end of the clip. So in demo mode:
  - seek the real player to at most `duration - 1` s (or not at all), and **ignore end-of-item**
    (`AVPlayerItemDidPlayToEndTime`, `rate == 0` at the end): do not close the player, do not mark the film as watched;
  - draw the scrubber at `OTADemoPlayerTime / (RunTimeTicks / 1e7)` and the labels from the same two numbers
    (elapsed `30:30`, remaining `-1:51:30` for Azkaban), never from `AVPlayerItem.duration`.
- If the stream is not ready within about 4 s, show the paused state anyway: spinner hidden, scrubber and labels
  as above, no error toast (log it instead).
- Playback reports (`/Sessions/Playing...`) may be sent. The mock accepts them and **stores the position**, so they
  change "Continue assistindo" for later launches. This is why the player screens come last in `screens.json`. Do not send
  `/Sessions/Playing/Stopped` when the demo app is terminated.

### 3.7 Orientation
`landscape` means `UIInterfaceOrientation.landscapeRight` (Home indicator on the right).
Request it at launch with `UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))`,
and let the root view allow that orientation. `portrait` (or no key) requests `.portrait`. The app must
re-request it on every launch, because the previous launch may have left the simulator in landscape.
If a landscape screenshot comes back tall, `shoot.py` keeps it as `<name>.raw.png` and saves a copy rotated 90° counterclockwise as `<name>.png`.

### 3.8 Readiness log
When a route has finished rendering, print one line to stdout (`print`, not only `os_log`):

```
OTADemo ready route=<route> scroll=<n> orientation=<o>
```

and `OTADemo error <message>` on failures. The workflow saves each launch's stdout and stderr to
`shots/logs/<screen>.out|.err`.

## 4. Fixture ids and data the screens rely on

`ids.json` holds the stable item ids (32 lowercase hex characters), shared with the mock (`tools/mockjf`):

| Key | Film | Used by |
|---|---|---|
| `azkaban` | Harry Potter e o Prisioneiro de Azkaban | `detail:`, `player:`, `player-tracks:`, `player-next:` |
| `camara` | Harry Potter e a Câmara Secreta | `detail-resume` fallback |
| `ordem` | Harry Potter e a Ordem da Fênix (saga film 5 of 8, never started, not watched) | `18`/`19`/`20` (saga line, "Na saga" row, Duração with "termina às") |
| `esperanca` | Jogos Vorazes: A Esperança - O Final (watched) | `26-home-proximo` seed (marked watched "now") |
| `pedra`, `calice`, `enigma`, `reliquias1`, `reliquias2` | the other Harry Potter films | Coleções, `search:harry`, `colecao:harry potter` |
| `cantiga`, `aranhaverso`, `atraves`, `devoradores`, `lalaland`, `incendios` | other films | shelves, genres, grid |

What the mock (`tools/mockjf/fixtures/library.json`) actually serves, checked against the web app with
`tools/mockjf/web_replay.py`:
- **Azkaban:** audio `1` = `por` AAC stereo (default) and `2` = `eng` AC3 5.1; text subtitles (`DeliveryMethod: External`, served as
  WebVTT) `3` = `por` full and `4` = `por` forced. Both menu sections ("Áudio", "Legendas") appear. `RunTimeTicks` = 2 h 22 min.
  It **has a resume point** at 48:30 (`LastPlayedDate` 2026-12-01), so `04-detail-azkaban` shows "Continuar", the resume bar
  and "Do começo". The web's default selection (spec/player.md §11) is audio `1` + subtitle `4` (forced PT follows PT audio);
  the tracks menu in `12-player-tracks` must show that.
- **Resume items:** Azkaban (48:30), La La Land (71:12, last played 2026-11-30) and Através do Aranhaverso (25:00, 2026-11-29),
  in that order in "Continue assistindo". `shoot.py` picks the most recently played resumable film **other than Azkaban** for
  `05-detail-resume`, which is **La La Land** (`3def5acd37ad02ff3041cd750b828e06`). `camara` is watched (`Played: true`) and is only the fallback.
- **Favorites (Minha lista):** Pedra Filosofal, No Aranhaverso, Devoradores de Estrelas, Incêndios (4).
- **Watched:** Câmara Secreta, Cálice de Fogo, A Esperança - O Final.
- **Coleções (sagas):** `harry potter` (8), `jogos vorazes` (2) and `homem-aranha` (2). The current web rule (`sagaInfo` in app.js,
  spec/home.md "ATUALIZAÇÃO 2026-12-02") takes the text before `: ` when it has at most 4 words ("Jogos Vorazes", "Homem-Aranha"),
  else the text before ` - ` when it has at most 3 words, else a hyphenated first word, else the first two words ("Harry Potter").
  So the two Aranhaverso films **do group** now, as "Homem-Aranha" (key `homem-aranha`, the hyphen stays). Items are ordered by year.
  - Harry Potter: 2 of 8 watched (Câmara, Cálice), Azkaban (film 3) in progress, so the header CTA is "Continuar o filme 3".
  - Jogos Vorazes: Esperança (2015) is film 1 and watched, Cantiga (2023) film 2 and unseen: "1 de 2 vistos", "Assistir o filme 2".
  - Homem-Aranha: none watched ("2 filmes"), Através (film 2) in progress: "Continuar o filme 2".
- **"Próximo filme" in Continue assistindo:** a saga qualifies when its most recently watched film (Played, last played within 30
  days of the device clock) is followed by a film neither watched nor in progress, and no film of the saga is in progress. With the
  fixtures only Jogos Vorazes qualifies (Cantiga), and only while the clock is within 30 days of Esperança's `LastPlayedDate`
  (2026-11-05), so `02-home` may or may not show it (at the end of the row). `26-home-proximo` does not depend on the clock: it
  marks Esperança watched "now" through the mock first (§6), so Cantiga's "Próximo filme" card is the **first** card of the row.
- **`search:harry`:** the web filters on the client over name, original title, year, genres and people names: 8 results (the 8 HP films).
- **Users:** any username and password log in (password `errada` gives 401). The returned `User.Name` is the username typed
  (`demo`). `Policy.IsAdministrator` is `true`. No screen depends on it.
- **Series "Sinal Fraco"** (added by `server.py`, not in `library.json`; ids are md5 of `tv:<name>`, so they are stable): `tv_sinalfraco`,
  2 seasons (Temporada 1: "A primeira transmissão", "Estática", "Quem está ouvindo?"; Temporada 2: "Frequência nova", "Fim do sinal"),
  episodes of 45 to 49 min. T1:E1 is watched (two days before the mock started) and T1:E2 (`tv_s1e2`) is stopped at 20:00 (one day
  before), so the series page shows "Continuar T1:E2", and Continue assistindo has the T1:E2 card ("T1:E2 · Faltam 26min"), which is
  the most recent one, so it comes **first**. `tv_s1e3` is T1:E3 (the last one of season 1: its "Próximo" card is T2:E1 "Frequência
  nova", `tv_s2e1`). The poster and backdrop are borrowed from Devoradores de Estrelas, the episode stills from other films.
- **Video:** every film plays the same 60 s clip (see §3.6). Devoradores de Estrelas is `mkv`, so the web uses HLS (`master.m3u8`) for it.

## 5. Screens captured

| Screenshot | Arguments (besides server, user and password) |
|---|---|
| `01-login` | `-OTADemoRoute home -OTADemoLoggedOut YES` |
| `02-home` | `-OTADemoRoute home` |
| `03-home-scrolled` | `-OTADemoRoute home -OTADemoScroll 900` |
| `04-detail-azkaban` | `-OTADemoRoute detail:{azkaban}` |
| `05-detail-resume` | `-OTADemoRoute detail:{resume}` |
| `06-search` | `-OTADemoRoute search` |
| `07-search-harry` | `-OTADemoRoute search:harry` |
| `08-lista` | `-OTADemoRoute lista` |
| `09-grid-todos` | `-OTADemoRoute todos` |
| `10-colecao-harry-potter` | `-OTADemoRoute "colecao:harry potter"` |
| `11-player` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830` |
| `12-player-tracks` | `-OTADemoRoute player-tracks:{azkaban} -OTADemoPlayerTime 1830` |
| `13-player-landscape` | as 11, plus `-OTADemoOrientation landscape` |
| `14-player-tracks-landscape` | as 12, plus `-OTADemoOrientation landscape` |
| `16-player-next` | `-OTADemoRoute player-next:{azkaban} -OTADemoPlayerTime 8400` |
| `17-player-next-landscape` | as 16, plus `-OTADemoOrientation landscape` |
| `18-detail-saga` | `-OTADemoRoute detail:{ordem}` (saga line "Harry Potter · Filme 5 de 8" and the eye button) |
| `19-detail-saga-row` | as 18, plus `-OTADemoScroll 800` ("Na saga Harry Potter" row with the current-film ring and seen ticks) |
| `20-detail-duracao` | as 18, plus `-OTADemoScroll 1300` (Duração "2h 18min · termina às HH:MM") |
| `21-colecao-jogos-vorazes` | `-OTADemoRoute "colecao:jogos vorazes"` (header "1 de 2 vistos" + "Assistir o filme 2") |
| `22-colecao-homem-aranha` | `-OTADemoRoute colecao:homem-aranha` (header "2 filmes" + "Continuar o filme 2") |
| `23-todos-nao-vistos` | `-OTADemoRoute todos -OTADemoTodosUnseen YES` ("12 de 15 filmes", A–Z and Não vistos pressed) |
| `24-search-recentes` | `-OTADemoRoute search -OTADemoRecent "harry\|aranhaverso\|la la land"` |
| `25-search-vazio` | `-OTADemoRoute search:xyzzy` (no results: magnifier circle, text, "Limpar busca") |
| `26-home-proximo` | `-OTADemoRoute home -OTADemoScroll 450`, after `POST /mock/reset` and `POST /UserPlayedItems/{esperanca}` (§6) |
| `27-player-scrub` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoScrub 4200` (balloon "1:10:00") |
| `28-cast-mini` | `-OTADemoRoute home -OTADemoCast mini` (cast mini bar over Início) |
| `29-cast-controle` | `-OTADemoRoute home -OTADemoCast expanded` (full-screen TV controller) |
| `30-cast-audio` | `-OTADemoRoute home -OTADemoCast audio` (controller with the "Áudio" list open) |
| `31-cast-legendas` | `-OTADemoRoute home -OTADemoCast subtitle` (controller with the "Legendas" list open) |
| `32-sessao-convite` | `-OTADemoRoute home -OTADemoSessao convite` (invite banner under the top bar) |
| `33-sessao-pessoas` | `-OTADemoRoute detail:{azkaban} -OTADemoSessao pessoas` ("Assistir com…" sheet) |
| `34-sessao-sala` | `-OTADemoRoute detail:{azkaban} -OTADemoSessao sala` (waiting room, "Pronto?") |
| `35-sessao-contagem` | `-OTADemoRoute detail:{azkaban} -OTADemoSessao contagem` (waiting room with the big "2") |
| `36-sessao-player` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoSessao player` ("Juntos com Vi" and "Vi pausou · pipoca") |
| `37-sessao-motivos` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoSessao motivos` (Pipoca / Banheiro / Volto já pills) |
| `38-nota-curador` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa nota` (curator's note between the buttons and the synopsis, "Fica!" line, "— ota · na Cápsula desde …") |
| `39-nota-admin` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa admin` (the same note with the admin's pencil) |
| `40-nota-editor` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa editor` ("Nota do curador" editor sheet, fields filled) |
| `41-cena-pos-creditos` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 8100 -OTADemoCasa cena` ("Pular para a cena" pill bottom right) |
| `42-chegou-home` | `-OTADemoRoute home -OTADemoScroll 450 -OTADemoCasa chegou` ("Chegou desde a sua última visita" shelf, NOVO badges) |
| `43-chegou-copia` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa copia` ("Cópia nova: agora em …" under the meta line) |
| `44-chegou-selos` | as 43, plus `-OTADemoScroll 1450` (Informações with the 1080p / 5.1 / Dublado / Legenda pt-BR seals; the offset may need tuning) |
| `45-diario` | `-OTADemoRoute diario -OTADemoCasa diario` ("Meu diário": months, ticket stubs, the "Seu 10º filme" milestone) |
| `46-diario-eai` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa eai` ("E aí?" sheet: stars, "Com quem?", phrase) |
| `47-diario-nacasa` | `-OTADemoRoute detail:{azkaban} -OTADemoScroll 300 -OTADemoCasa nacasa` ("Na casa" with Vi's and Mãe's ratings under the synopsis) |
| `48-falas` | `-OTADemoRoute falas -OTADemoCasa falas` ("Caderno de falas": three films, poster, "2 falas · 2004", time and line cards) |
| `49-sono` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa sono` ("Você dormiu em 1:12:03." sheet with "Voltar ao começo da cena" / "Continuar de onde parei") |
| `50-ingles` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoCasa ingles` ("O que ele disse?" left of −10 s, the revealed line on the video) |
| `51-ingles-menu` | `-OTADemoRoute player-tracks:{azkaban} -OTADemoPlayerTime 1830 -OTADemoCasa ingles` (menu with "Só quando eu pedir" checked and the "Dormir" section) |
| `52-elenco` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoCasa elenco` ("Elenco" and "Guardar a cena" next to the close button, the "Elenco" sheet open) |
| `53-guardar-cena` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoCasa guardar` (share sheet with the scene card) |
| `54-dormir` | `-OTADemoRoute player:{azkaban} -OTADemoPlayerTime 1830 -OTADemoCasa dormir` (moon "30:00" before the tracks button) |
| `55-nossa-detalhe` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa nossa` (filled double-heart button in the compact action row) |
| `56-nossa-comquem` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa comquem` ("Com quem?" sheet: Vi checked, Mãe not, "Pronto") |
| `57-nossa-home` | `-OTADemoRoute home -OTADemoScroll 450 -OTADemoCasa nossa` ("Nossa lista · com Vi" shelf, "Juntos · paramos em 1:12") |
| `58-nossa-trapaca` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa trapaca` ("Esse é da Nossa lista. Assistir sem Vi?" sheet) |
| `59-pedidos` | `-OTADemoRoute pedidos -OTADemoCasa pedidos` ("Pedir um filme": form and "Meus pedidos" with the status pills) |
| `60-pedidos-admin` | `-OTADemoRoute pedidos -OTADemoCasa pedidosadmin` ("Pedidos": "Abertos" / "Resolvidos", status pills and the answer field) |
| `61-pedido-chegou` | `-OTADemoRoute home -OTADemoCasa pedidochegou` ("Chegou o filme que você pediu: …" banner under the top bar) |
| `62-lombadas` | `-OTADemoRoute "colecao:jogos vorazes" -OTADemoCasa lombadas` (three dimmed "FALTA" posters before O Final) |
| `63-lombadas-pedir` | `-OTADemoRoute "colecao:jogos vorazes" -OTADemoCasa pedir` ("Pedir este filme?" sheet, prefilled) |
| `64-comunidade-feed` | `-OTADemoRoute comunidade -OTADemoCasa comunidade` ("Comunidade": bell with "2", avatar row with "Você" first, "Atividade" feed with the three card types and the spoiler blur) |
| `65-comunidade-listas` | `-OTADemoRoute comunidade -OTADemoCasa comunidadelistas` (the "Listas" tab: the "Nova lista" pill, then cards with four fanned posters, owner, "N filmes", likes) |
| `66-comunidade-perfil` | `-OTADemoRoute pessoa:demo-vi -OTADemoCasa comunidade` (Vi's profile: avatar, bio, "48 filmes · 31 em … · média 3,9", Favoritos, the "Diário" tab by month) |
| `67-comunidade-numeros` | `-OTADemoRoute pessoa:demo-vi -OTADemoCasa numeros` (the "Números" tab: "Filmes por mês em …", stars, "Horas em …: 62") |
| `68-comunidade-editar-perfil` | `-OTADemoRoute pessoa:eu -OTADemoCasa editarperfil` ("Editar perfil" sheet: bio, four favourite slots, the watched-films picker) |
| `69-comunidade-resenha` | `-OTADemoRoute resenha:{azkaban} -OTADemoScroll 260 -OTADemoCasa comunidade` (Vi's review: poster, "vi em …", stars, heart, full text, "2 curtidas", three comments and "Escreva um comentário…") |
| `70-comunidade-escrever` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa escrever` ("Escrever resenha" sheet: stars, "Gostei", "Vi em", "Já tinha visto antes", "O que você achou?", "Tem spoiler") |
| `71-comunidade-detalhe` | `-OTADemoRoute detail:{azkaban} -OTADemoScroll 700 -OTADemoCasa comunidade` ("Da comunidade" under the synopsis: "4,3 ★ · 3 avaliações", the bars, who watched, reviews with like, "Está em 1 lista", "Avaliar" / "Adicionar a uma lista") |
| `72-comunidade-lista` | `-OTADemoRoute listacomunidade:demo-l2 -OTADemoCasa comunidade` (ota's numbered "Maratona Harry Potter" with a note on the route film) |
| `73-comunidade-editor-lista` | `-OTADemoRoute listacomunidade:demo-l3 -OTADemoCasa editorlista` (list editor: Título, Descrição, "Numerada", "Adicionar filmes", the films with a short note each) |
| `74-comunidade-adicionar-lista` | `-OTADemoRoute detail:{azkaban} -OTADemoCasa adicionarlista` ("Adicionar a uma lista" sheet: "Nova lista" and "Suas listas") |
| `75-comunidade-avisos` | `-OTADemoRoute avisos -OTADemoCasa comunidade` ("Avisos": "vi comentou na sua resenha de …: “concordo demais”", red dots on the two unread) |
| `76-home-series` | `-OTADemoRoute home -OTADemoScroll 450` (Continue assistindo with the T1:E2 episode card first: "Sinal Fraco", "T1:E2 · Faltam 26min"; then Minha lista and the new "Séries" row) |
| `77-home-series-row` | `-OTADemoRoute home -OTADemoScroll 800` (the "Séries" row with the "Sinal Fraco" poster; the offset may need tuning) |
| `78-serie` | `-OTADemoRoute serie:{tv_sinalfraco}` (series page: hero, "2 temporadas", "Continuar: T1:E2 · Estática", "Continuar T1:E2" with the progress bar and "Faltam …", Minha lista, ⋯) |
| `79-serie-temporada-2` | `-OTADemoRoute serie:{tv_sinalfraco} -OTADemoSeason 2 -OTADemoScroll 560` (the "Temporada 2" pill pressed and its two episode rows; the offset may need tuning) |
| `80-serie-menu` | `-OTADemoRoute serie:{tv_sinalfraco} -OTADemoMenu YES` (the ⋯ open: "Assistir T1:E2 do começo", "Marcar a série como vista", "Tirar de Continue assistindo") |
| `81-detail-menu` | `-OTADemoRoute detail:{azkaban} -OTADemoMenu YES` (the two-line "Continuar" button and the ⋯ open: "Assistir do começo", "Marcar como visto", "Tirar de Continue assistindo") |
| `82-player-episodio` | `-OTADemoRoute player:{tv_s1e2} -OTADemoPlayerTime 1200` (player over the series page, title "Sinal Fraco · T1:E2 · Estática", 20:00 of 46:00) |
| `83-player-proximo-episodio` | `-OTADemoRoute player-next:{tv_s1e3} -OTADemoPlayerTime 2760` ("Próximo" card with the T2:E1 still and "T2:E1 · Frequência nova") |

`04-detail-azkaban` and `05-detail-resume` are the screens with a resume point: they show the resume block with
"Tirar de Continue assistindo" alone on the second line, right-aligned under "Do começo". `09-grid-todos` is the default
sort (A–Z pressed, Não vistos off).

Every player screen (11 to 17, 27, 36, 37, 41, 50 to 54, 82 and 83) also gets `-OTADemoShowPiP 1`, so the right-hand pill shows
[tracks][PiP][fullscreen] like the web (54 adds the moon before the tracks button). The tracks button now always shows,
since the menu also carries "Dormir" (spec/recursos.md §7.3).

Every launch also gets `-OTADemoOrientation portrait` unless the screen is a landscape one. Before the
first screen, a warm-up launch with route `home` runs and is not photographed. The artifact `OTACine-screens` contains the PNGs, `index.json` (device,
point size, resolved ids, the exact arguments per screen, and the status `ok`, `crashed`, `launch-failed` or `no-screenshot`), and `logs/`.

## 6. Mock state per screen (`reset`, `seed`)

A screen in `screens.json` may carry two extra fields, applied by `shoot.py` right before that launch:

- `"reset": true` → `POST {root}/mock/reset` (`root` is the server without `/jf`), back to the fixtures.
- `"seed": [["POST", "/UserPlayedItems/{esperanca}"], ...]` → each call goes to the mock's Jellyfin API with the demo user's
  token, `?userId=` appended and `{key}` replaced from `ids.json`. Any route the mock implements works (`/UserPlayedItems/{id}`,
  `/UserFavoriteItems/{id}`, `/UserItems/{id}/UserData`...).

The app itself never seeds anything: it just reads the mock as usual. `index.json` records what was done in `mock` for each such screen.
Seeded screens sit after the plain ones and before the player screens, so they do not change what the earlier screens show.
