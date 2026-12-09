# OTA Cine iOS: core contract

This file is for the agents that build the screens. The core (everything in `OTACine/Core`, plus
`OTACineApp.swift`, `RootView.swift` and `project.yml`) belongs to the core agent. **Do not edit
core files.** If you need something the core lacks, write it as a `private` or `fileprivate` helper
inside one of your own files. Name it with your area as a prefix (for example `HomeHeroDots`), so
two agents never declare the same type.

## Build facts

- The only build is in GitHub Actions: macOS 15, Xcode 16, XcodeGen, an unsigned `-target OTACine` build.
- Swift 5 language mode, iOS 17.0, iPhone only. The only package is the official Google Cast iOS SDK (SwiftPM `GoogleCastDynamic`, pinned 4.8.6, see `spec/cast.md`); the build uses `-scheme OTACine`.
- XcodeGen compiles every file under `OTACine/` recursively. New files need no project change.
- Fonts:
  - `Font.anton(size)` is the only bundled font, Anton-Regular.
  - For text the web sets in the system UI font, use `Font.ui(size, weight)`.
  - Where the web uses DM Mono, use `Font.mono(size, weight)` or `.monoStyle(size)`.
- Assets:
  - `Image("3d-play")`, `Image("3d-lua")` and `Image("3d-camera")`: 320×320 PNGs from `referencia-web/img/3d`.
  - `AppIcon`, `AccentColor` and `LaunchBackground` are already in the catalog.
- Strings shown to the user must be the exact Portuguese strings in the spec. Toast and login messages are in `OTAStrings`.
- Never hardcode credentials. The server address is whatever the user types (`session.serverURL`, default `OTADefaults.server`).
- Do not commit or push. Do not edit `spec/` or `referencia-web/`.

## File ownership

| Agent | Owns (replace the placeholder files entirely) |
|---|---|
| core | `OTACine/Core/*`, `OTACine/OTACineApp.swift`, `OTACine/RootView.swift`, `project.yml`, `OTACine/Assets.xcassets/*` |
| home | `OTACine/Screens/Home/*`, `OTACine/Screens/TopBar.swift`, `OTACine/Screens/TabBar.swift`, `OTACine/Screens/AvatarMenu.swift` |
| screens | `OTACine/Screens/Detail/*`, `OTACine/Screens/Search/*`, `OTACine/Screens/MyList/*`, `OTACine/Screens/Grid/*` |
| login | `OTACine/Screens/Login/*`, `OTACine/Screens/States/*` (skeletons, empty library, offline card, toast view) |
| player | `OTACine/Player/*` |

You may add more files inside your own folders. Home-agent extras go in `Screens/Home/`.

### Entry points the core calls

Keep these exact signatures. The placeholders compile today.

| Type | How it is created | Owner |
|---|---|---|
| `HomeView` | `HomeView()` | home |
| `TopBar` | `TopBar()` | home |
| `TabBar` | `TabBar()` | home |
| `AvatarMenu` | `AvatarMenu()` | home |
| `DetailView` | `DetailView(itemId: String)` | screens |
| `SearchView` | `SearchView()` | screens |
| `MyListView` | `MyListView()` | screens |
| `GridView` | `GridView(kind: GridKind)` | screens |
| `LoginView` | `LoginView()` | login |
| `LoadingSkeleton` | `LoadingSkeleton(kind: SkeletonKind)` (used by home and screens) | login |
| `OfflineCard` | `OfflineCard(onRetry: @escaping () -> Void)` (used by home and screens) | login |
| `EmptyLibraryCard` | `EmptyLibraryCard()` (used by home) | login |
| `ToastOverlay` | `ToastOverlay()` | login |
| `PlayerView` | `PlayerView(request: PlaybackRequest)` | player |

Stored properties marked `@EnvironmentObject private var`, `@Environment private var` or
`@State private var x = …` keep the memberwise initializer usable. If you add a stored property
without a default value, write the initializer yourself, using the signature above.

## How the app is put together (RootView)

```
RootView (GeometryReader, ignores all safe areas, publishes \.metrics)
├─ Color.breu
├─ LoginView                      when !session.isLoggedIn
├─ MainShell                      when session.isLoggedIn
│   ├─ TabStack(.inicio) NavigationStack(path: $router.homePath)   root HomeView
│   ├─ TabStack(.buscar) NavigationStack(path: $router.searchPath) root SearchView
│   ├─ TabStack(.lista)  NavigationStack(path: $router.listPath)   root MyListView
│   │     destinations: Route.movie(id:) → DetailView(itemId:), Route.grid(kind) → GridView(kind:)
│   │     every page: system nav bar hidden, Color.breu background (ignoring safe area),
│   │                 \.pageTab = that tab, \.pageIsRoot = true (root) / false (pushed)
│   ├─ TopBar     full screen, top-aligned, ignores the TOP container safe area   (zIndex 20)
│   ├─ TabBar     full screen, bottom-aligned, .padding(.bottom, metrics.tabBarBottom),
│   │             ignores the bottom container safe area and the keyboard           (zIndex 20)
│   └─ if router.isAvatarMenuOpen: a transparent full-screen tap catcher (closes the menu)
│        + AvatarMenu full screen, aligned .topTrailing, ignores the top safe area  (zIndex 30/31)
├─ PlayerView(request:)           when playback.request != nil (.id(request.id), ignores safe area, zIndex 60)
└─ ToastOverlay                   always, zIndex 80 (above the player); only the pill takes touches (the "Desfazer" button)
```

- **Tabs stay alive.**
  - All three tabs exist all the time; only the active tab is visible (opacity) and gets touches.
  - Each tab keeps its own stack and its scroll position.
  - Every root view's `onAppear`/`.task` runs at launch, even while it is hidden. Read `router.tab` if you need to know which tab is visible.
- **Pushes.**
  - The Router changes paths inside a transaction with animations disabled, so there is no iOS slide.
  - Every page (Home, Detail, Grid, Search, Minha lista) must call `.otaPageFadeIn()` on its root content, to match the web's 0.45 s page-in.
  - Do not use it on skeletons, error cards or Login.
- **Orientation.**
  - The app is portrait only.
  - RootView calls `OrientationController.allowLandscape(true)` when a playback request appears, and `allowLandscape(false)` when it goes away (this rotates back to portrait).
  - The player can call `OrientationController.rotate(to: .landscapeRight)` for its fullscreen button.

## Conventions

### Safe areas and metrics

- Read `@Environment(\.metrics) private var metrics` (`ScreenMetrics`).
- Every page scrolls inside **`OTAScrollView { … }`**, which ignores the safe area, so content starts at y = 0 under the status bar.
- Write the web's `calc(… + safe-top)` paddings yourself, with `metrics.safeTop` and `metrics.safeBottom`.
- Values you will need:

  | Value | Meaning |
  |---|---|
  | `metrics.pageTopPadding` | `80 + safeTop`: top of Search, Minha lista and Grid |
  | `metrics.contentBottomPadding` | `74 + safeBottom`: put it after the footer, the last thing in a page |
  | `metrics.posterWidth` | poster width in shelves |
  | `metrics.wideWidth` | 16:9 card width |
  | `metrics.heroHeight` | Home carousel height |
  | `metrics.width`, `metrics.height` | the full screen size |

- Use `OTALayout.gutter` (20), `OTALayout.gap` (10) and `OTALayout.radius` (12) for spacing and corners.

### Top bar solid/transparent

- `OTAScrollView` reports to `ChromeState` when its page has scrolled more than 40 pt.
- TopBar reads `chrome.isSolid(router.tab)` (an `@EnvironmentObject ChromeState`).
- On pushed pages, the page's own OTAScrollView updates the same tab entry.
- Re-tapping the active tab when it is already at its root increments `router.topTick(for:)`. `OTAScrollView` then scrolls to the top on its own, but only on root pages.

### Images

- Always use **`RemoteImage(url:mode:fade:curve:)`**. It handles the memory cache, the disk cache (URLCache), decoding off the main thread, and the web's fade-in.
- It draws no placeholder, so put your background behind it (for example `Color.breu2`).
- If the image is already in the cache, it shows at once with no fade.
- Build URLs from `session.client` (an optional `JellyfinClient`):
  - `primaryURL(item)`
  - `wideURL(item, maxWidth:)`
  - `backdropURL`
  - `logoURL`
  - `thumbURL`
  - `upNextURL(item)`
  - `personURL(person)`
- Fade timings from the web:

  | Image | Fade |
  |---|---|
  | Hero, detail backdrop | 0.8 s `Animation.otaEase` |
  | Logo | 0.6 s `otaEase` |
  | Collection banner | 0.7 s `otaEase` |
  | Poster, up-next card, collection and genre cards, person photos | 0.5 s `Animation.cssEase` (the default) |

- Use `mode: .fill(UnitPoint(x:y:))` for `object-position`, and `.fit` for logos.

### Navigation (Router, `@EnvironmentObject private var router: Router`)

| Call | What it does |
|---|---|
| `router.openMovie(id)` | Pushes Detail on the current tab |
| `router.openGrid(.todos / .genero(name) / .colecao(key))` | Pushes a grid on the current tab |
| `router.back()` | Pops; at a root it goes Home |
| `router.goHome()` | Home tab at its root |
| `router.showRoot(.lista)` | That tab, at its root |
| `router.select(tab)` | Tab bar tap: switch tab, or pop to root, or scroll to top |
| `router.searchFor(name)` | Cast tap: fills the search text and opens Buscar at its root |
| `router.searchQuery` | The search text; keep it as the TextField binding (`$router.searchQuery`) so it survives navigation |
| `router.showsBackButton`, `router.highlightedTab`, `router.isAvatarMenuOpen` | State the TopBar, TabBar and AvatarMenu need |

### Toasts

- Call `toasts.show(text)` (default 3600 ms) or `toasts.show(text, duration: ToastDuration.favorite)` (2200 ms). `toasts` is an `@EnvironmentObject ToastCenter`.
- A toast with an undo button: `toasts.show(text) { … }` (label "Desfazer", 6000 ms; `actionLabel:`/`duration:` optional). The core already uses it for "Marcado como visto", "Marcado como não visto", "Removido de Continue assistindo" and "Removido da Minha lista".
- A new toast replaces the current one.
- `toasts.entrance` changes only when a toast appears with no other toast on screen. Run the `toast-in` animation then.
- `ToastOverlay` (login agent) draws `toasts.current`.

### Library data (`@EnvironmentObject private var library: LibraryStore`)

- **Loading.** In each library screen's `.task`, call `await library.ensureLoaded()`.
- **Which view to show.** Switch on `library.state`:

  | State | Show |
  |---|---|
  | `.loading` | `LoadingSkeleton` |
  | `.failed` | `OfflineCard(onRetry: { Task { await library.refresh() } })` |
  | `.empty` | `EmptyLibraryCard` on Home |
  | `.ready` | The content |

- **Stale content.** Reloading keeps the old content on screen.
- **Lists to read:**
  - `featured`
  - `continueWatching`
  - `myList` (updates at once when a favorite is toggled)
  - `collections`
  - `recentlyAdded`
  - `genreRows`
  - `allGenres`
  - `movies`
- **Queries:**
  - `movie(id:)`
  - `search(query)`
  - `grid(kind)`, which returns a `GridContent`
  - `randomPick()`
- **Favorites.**
  - Always read the state with `library.isFavorite(item)`, never with `item.isFavorite`.
  - Toggle with `library.toggleFavorite(item)`. It is optimistic, shows the toast, and rolls back on failure.
  - `FavoriteButton(item:)` already does both.
- **Revision.** `library.revision` increments after every successful load: after the player closes, after "Procurar filmes novos", and so on. **The Detail screen must refetch its item (`client.item(id:)`) when `revision` changes.**
- **Admin actions.** "Procurar filmes novos" is `app.refreshLibrary()` and "Sair" is `app.logout()`, where `app` is `@EnvironmentObject AppState`. Both close the avatar menu.

### Starting playback

- Call `playback.play(itemId: item.id)` to resume or play (`playback` is an `@EnvironmentObject PlaybackLauncher`), or `playback.play(itemId: id, start: 0)` for "Do começo".
- The launcher fetches the full item and shows the two error toasts.
- On success it publishes `playback.request`, and RootView presents `PlayerView(request:)` full screen.
- Track choices come from `tracks.selection(for: item)`. Change them with `tracks.setAudio(i, for: item)` or `tracks.setSubtitle(i, for: item)` (-1 means no subtitles). `tracks` is an `@EnvironmentObject TrackSelectionStore`.

### Player duties (player agent)

1. **Start.**
   - Activate the audio session: `try? AVAudioSession.sharedInstance().setActive(true)`. The category `.playback` / `.moviePlayback` is already set at launch.
   - Hide the status bar and the home indicator: `.statusBarHidden(true)`, `.persistentSystemOverlays(.hidden)`.
2. **Get the stream.**
   - Call `client.stream(for: request.item, source: request.mediaSource, audioIndex: sel.audio, playSessionId: id)`. It returns direct play or HLS transcode.
   - When the audio track changes, create a new `JellyfinClient.newPlaySessionId()`. If the old method was transcode, also call `client.stopTranscoding(playSessionId: old)`.
3. **Subtitles.** Use `client.subtitleURL(itemId:mediaSourceId:streamIndex:)` (WebVTT) and render the cues in your own view.
4. **Report progress.** Call `client.report(.playing, …)` once, then `.progress` every 10 s and on pause/seek, then `.stopped` when closing. Build each report with `PlaybackReport(itemId:mediaSourceId:playSessionId:positionSeconds:isPaused:playMethod:audioStreamIndex:subtitleStreamIndex:)`.
5. **Close.**
   - Stop the AVPlayer: pause it and set the item to nil, in your close path **and** in `onDisappear`.
   - Call `stopTranscoding` if needed.
   - Finally call **`playback.dismiss()`**. This removes the player, rotates back to portrait, and reloads the library.
6. **AirPlay.** Show an `AVRoutePickerView` (wrapped in UIViewRepresentable) in the player only. There is no Chromecast.
7. **Errors.** Toast `OTAStrings.videoFailed` or `OTAStrings.playerAudioFailed`.

### Login (login agent)

- `session.serverURL` is a `@Published` String; bind it to the server field.
- `let error = await session.login(username:password:)` returns nil on success, or the exact error string (`OTAStrings.loginWrong` / `.loginOffline`).
- On success, RootView switches to the shell on its own.
- A 401 during use calls `session.expire()`: you return to Login with the toast `OTAStrings.sessionExpired`.

## Public core API (signatures)

### Theme.swift

- **Colors.**
  - Defined on `Color` and on ShapeStyle-where-Color: `.vermelho`, `.vermelho2`, `.vermelho3`, `.vermelhoAnel`, `.vinho`, `.laranja`, `.gelo`, `.breu`, `.breu2`, `.breu3`, `.cinza`, `.linha`, `.otaFill`, `.otaFill2`, `.gelo82`, `.painel`.
  - Initializers: `Color(hex: UInt32, opacity: Double = 1)`, `Color(rgba: r, g, b, a = 1)` (r, g, b are 0–255).
- **`enum OTALayout`.** `gutter` 20, `gap` 10, `radius` 12, `tabbar` 74, `posterWidth(screenWidth:)`, `wideWidth(screenWidth:)`.
- **`struct ScreenMetrics`.**
  - Stored: `size`, `safe`.
  - Computed: `width`, `height`, `safeTop`, `safeBottom`, `posterWidth`, `wideWidth`, `heroHeight`, `contentBottomPadding`, `tabBarBottom`, `pageTopPadding`.
  - `static let fallback`.
  - Read it as `EnvironmentValues.metrics`.
- **Animations.**
  - `Animation.otaEase(_ d:)` is cubic-bezier(.2,.8,.2,1).
  - `Animation.otaSpring(_ d:)` is cubic-bezier(.34,1.56,.64,1).
  - `Animation.cssEase(_ d:)`.
- **Fonts and text.**
  - `Font.anton(_:)`, `Font.ui(_ size:, _ weight: = .regular)`, `Font.mono(_ size:, _ weight: = .regular)`.
  - `View.lineHeight(_ multiple:, fontSize:)`.
  - `View.monoStyle(_ size: = 13, weight: = .regular)`.
- **Gradients.**
  - `cssGradientPoints(angle:size:) -> (start: UnitPoint, end: UnitPoint)`.
  - `CSSLinearGradient(angle: Double, stops: [Gradient.Stop])`.
- **Glass, panels and shadows.**
  - `OuterShadow(shape:color:radius:y:)`.
  - `GlassBackground(shape:tint:reducedTint:shadow:)`.
  - `View.otaGlass(_ shape: InsettableShape, tint:, reducedTint:, shadow: = true)`.
  - `View.otaPanel(cornerRadius: = 16)`.
  - `View.cardShadow()`.
  - `View.otaPageFadeIn()`.
- **Press styles.**
  - `OTAPressStyle(scale:animation:)`.
  - Presets: `.pressPoster`, `.pressUpNext`, `.pressBtn`, `.pressRound`, `.pressCirc`, `.pressIcon`, `.pressTab`, `.pressPill`, `.pressTile`, `.pressPlayerSmall`, `.pressPlayerBig`, `.pressNone`.
- **Small views.**
  - `RatingBadge(code: String)`. Pass `item.ratingCode`.
  - `OTAProgressBar(pct: Double, height: CGFloat = 4)`. `pct` is 0–100.
- **`enum OTAFormat`.**
  - `runtime(_ sec:)`, `faltam(_ leftSec:)`, `score(_:)`, `clock(_ sec:)`, `plural(_ n:, _ one:, _ many:)`.
  - `ratingAccessibilityLabel(_:)`, `ratingDescription(_:)`, `longDate(_:)`.

### SVGPath.swift / Icons.swift

- **SVG.**
  - `SVGPathParser.parse(_ d: String) -> Path`.
  - `SVGShape(path: String, viewBox: CGRect)` is a Shape that aspect-fits and centers the path.
  - `SVGCircleShape(cx:cy:r:viewBox:)`.
  - `SVGPathCache.shared`.
- **`enum OTAGlyph`** has these cases: `play`, `plus`, `check`, `chev`, `back`, `info`, `restart`, `search`, `shuffle`, `cast`, `home`, `bookmark`, `tracks`, `close`, `fullscreen`, `back10`, `fwd10`, `pause`, `skipLeft`, `skipRight`, `volume`, `castBack10`, `castFwd10`, `castPause`, `castPlay`, `eye`, `eyeOn`.
- **`OTAIcon(_ glyph:, size: = 24, strokeWidth: CGFloat? = nil)`.**
  - The color comes from `.foregroundStyle`.
  - `strokeWidth` is in 24-unit viewBox units.
- **`OTALogo(color: = .vermelho, height:)`** and `OTALogoPaths`.

### Components.swift

- **Layout.**
  - `enum SkeletonKind { home, detail, grid, shelf }` (`.shelf` = the place of "Você também pode gostar" while `/Similar` loads, same height as the real shelf).
  - `enum FlowAlignment { leading, center, trailing }`.
  - `FlowLayout(spacing: = 8, lineSpacing: = 8, alignment: = .leading)`, a Layout that wraps rows.
- **Text.** `MetaLine(item:, genres: = 2, score: = false, alignment: = .center)`, the web's metaLine.
- **Poster.** `PosterCard(item:, width: CGFloat? = nil, showsSeen: Bool = false, isCurrent: Bool = false, action: (() -> Void)? = nil)`.
  - `showsSeen`: the seen tick (grids and the saga row only, never Home or Similar) and ", visto" in the label.
  - `isCurrent`: the open film in the saga row (2 pt gelo ring, `.isSelected`).
  - A broken image shows the name (`RemoteImage(onFailure:)`).
  - The default tap opens Detail.
  - With a nil `width`, the poster takes the width of its cell at 2:3.
- **Shelves.**
  - `ShelfHeader(_ title:, onTap: (() -> Void)? = nil)`. A non-nil `onTap` adds the chevron.
  - `ShelfRow { cards }`: the horizontal scroller, with 20 pt margins, a gap of 10, and view-aligned snapping.
  - `Shelf(_ title:, items: [Identifiable], itemWidth:, topMargin: = 24, onTitleTap: = nil) { item in card }`.
- **Buttons.**
  - `FavoriteButton(item:)`: the 50 pt round "Minha lista" button.
  - `enum OTAButtonKind { white, dark, play }`.
  - `OTAButton(_ title:, icon: OTAGlyph? = nil, kind: = .white, width: CGFloat? = nil, action:)`. `width` can be nil, `.infinity` or a fixed number.
  - `OTALinkButton(_ title:, icon: = nil, weight: = .semibold, action:)`: opacity .7 while pressed and a ~44 pt invisible hit area.
  - `.buttonStyle(.pressLink)` (`OTALinkPressStyle`) and `View.otaLinkHitArea(top:bottom:horizontal:)` for hand-made text links.
- **Backgrounds and footer.**
  - `BoardBackground()`: the red background with hard rings. Use it as `.background(BoardBackground())`, then clip.
  - `OTAFooter()`: the site footer, one line on the phone (logo only + "Filmes guardados no Time Capsule", truncated). It goes Home when tapped, except on the Home root. Put `metrics.contentBottomPadding` after it.

### RemoteImage.swift

- `RemoteImage(url: URL?, mode: RemoteImageMode = .fill(.center), fade: Double = 0.5, curve: @escaping (Double) -> Animation = Animation.cssEase)`.
- `enum RemoteImageMode { fill(UnitPoint), fit }`.
- `ImageLoader.load(_ url:) async -> UIImage?`.
- `ImageMemoryCache.shared`.

### Navigation.swift

- **Routes.**
  - `enum AppTab { inicio, buscar, lista }`, each with `title` and `glyph`.
  - `enum Route { movie(id:), grid(GridKind) }`.
- **`@MainActor final class Router: ObservableObject`.**
  - Published: `tab`, `homePath`, `searchPath`, `listPath`, `searchQuery`, `isAvatarMenuOpen`, and `scrollToTopTick` (private(set)).
  - Queries: `path(for:)`, `currentPath`, `currentRoute`, `showsBackButton`, `highlightedTab`, `topTick(for:)`.
  - Actions: `select(_:)`, `showRoot(_:)`, `goHome()`, `push(_:)`, `openMovie(_:)`, `openGrid(_:)`, `back()`, `searchFor(_:)`, `reset()`.
- **`@MainActor final class ChromeState: ObservableObject`.** `solid`, `isSolid(_ tab:)`, `setSolid(_:for:)`.
- **Environment.** `EnvironmentValues.pageTab: AppTab` and `EnvironmentValues.pageIsRoot: Bool`.
- **`OTAScrollView(showsIndicators: = true) { content }`.**
- **Orientation.**
  - `OrientationLock.shared.mask`.
  - `OrientationController.allowLandscape(_:)` and `OrientationController.rotate(to:)`.
  - `AppDelegate`.

### Models.swift

- **Decoding helpers.** `AnyCodingKey`, `JellyfinJSON.makeDecoder()`, `KeyedDecodingContainer.lenient(_:_:)`, `FailableDecodable<T>`, `JellyfinDate.parse(_:)`.
- **Text helpers.** `OTAText.norm(_:)` (removes accents and lowercases), `OTAText.ptBRAscending(_:_:)`, `OTAText.nonEmpty(_:)`, `OTAText.nobrName(_:)` (U+2011 inside hyphenated words, display only).
- **Auth and small records.**
  - `AuthResult { accessToken, user }`, `AuthUser { id, name, policy }`, `UserPolicy { isAdministrator }`.
  - `ImageTags { primary, logo, thumb }`.
  - `UserItemData { played, playbackPositionTicks, lastPlayedDate, isFavorite, playedPercentage }`.
  - `NameIdPair { name, id }`.
- **`Person`.**
  - Fields: `id`, `name`, `role`, `type`, `primaryImageTag`, plus `roleLabel` and `initials`.
  - It is not Identifiable, so use indices in `ForEach`.
- **`MediaStream`.**
  - Fields: `index`, `type`, `codec`, `language`, `displayTitle`, `title`, `channels`, `isDefault`, `isForced`, `isHearingImpaired`, `isTextSubtitleStream`, `isExternal`, `path`.
  - Computed: `isAudio`, `isVideo`, `isTextSubtitle`, `isPortuguese`, `languageLabel`, `trackName`, `subtitleLanguageTag`.
  - Static: `languageLabel(_:)`.
- **`MediaSource`.**
  - Fields: `id`, `container`, `defaultAudioStreamIndex`, `mediaStreams`.
  - Computed: `streams`, `audioStreams`, `subtitleStreams`, `videoStream`.
  - `canDirectPlay(audioIndex:)`.
- **`BaseItem`** (Identifiable, Hashable).
  - **Fields:** `id`, `name`, `originalTitle`, `overview`, `taglines`, `genres`, `productionYear`, `officialRating`, `communityRating`, `runTimeTicks`, `dateCreated`, `premiereDate`, `imageTags`, `backdropImageTags`, `userData`, `people`, `mediaSources`, `studios`, `type`.
  - **Progress:** `resumeSec`, `hasResume`, `runtimeSec`, `pct`, `leftSec`, `isPlayed`, `isFavorite`. For favorites, use `library.isFavorite` instead.
  - **Dates:** `dateCreatedValue`, `lastPlayedValue`, `premiereValue`.
  - **Rating:** `ratingCode`.
  - **Image tags:** `primaryTag`, `logoTag`, `thumbTag`, `backdropTag`, `hasWideImage`.
  - **Text:** `metaParts(genres:score:)`, `yearRuntimeLine`, `posterAccessibilityLabel`, `posterAccessibilityLabel(seen:)`.
  - **Tracks:** `firstMediaSource`, `audioStreams`, `subtitleStreams`, `hasTrackChoices`.
  - **People:** `castAndCrew`, `names(ofType:limit: = 4)`, `searchHaystack`.
- **`ItemsResponse { items }`.**
- **`TrackSelection { audio: Int?, sub: Int }`.** `defaults(for:)`, `changingAudio(to:in:)`.
- **Groups.**
  - `MovieCollection { key, name, items, id, newest, countLabel }`.
  - `GenreGroup { name, items, id }`.
- **Grids.**
  - `enum GridKind { todos, genero(String), colecao(String) }`.
  - `GridContent { title, items, collection, showsBanner, countLabel }`.
- **`enum Catalog`.** `featured`, `continueWatching`, `recentlyAdded`, `collectionName(for:)`, `collections`, `genres`, `homeGenreRows`, `search(_:query:)`, `grid(_:movies:)`, `randomPick`. Normally go through `LibraryStore` instead.

### Jellyfin.swift

- **Errors.**
  - `enum JellyfinError` (Equatable) cases: `badURL`, `notLoggedIn`, `unauthorized`, `http(Int)`, `network(String)`, `decoding`, `cancelled`.
  - `statusCode` gives the HTTP code.
- **Playback types.**
  - `enum PlayMethod { directPlay, transcode }`.
  - `PlaybackStream { url, playMethod, isTranscode }`.
  - `enum PlaybackEvent { playing, progress, stopped }`.
  - `PlaybackReport(itemId:mediaSourceId:playSessionId:positionSeconds:isPaused:playMethod:audioStreamIndex:subtitleStreamIndex:canSeek: = true)`.
- **`struct JellyfinClient: Sendable`.**
  - **Stored:** `baseURL`, `deviceId`, `token`, `userId`.
  - **Statics:** `clientName`, `deviceName`, `version`, `movieFields`, `normalizeServer(_:)`, `newPlaySessionId()`, `ticks(seconds:)`.
  - **Requests:**
    - `authenticate(username:password:)`
    - `logout()`
    - `refreshLibrary()`
    - `movies()`
    - `item(id:)`
    - `similar(id:limit: = 12)`
    - `setFavorite(_:itemId:)`
    - `report(_ event:, _ report:)`
    - `stopTranscoding(playSessionId:)`
  - **Image URLs:**
    - `imageURL(itemId:type:tag:maxWidth:quality: = 88)`
    - `primaryURL(_:maxWidth: = 420)`
    - `logoURL(_:maxWidth:)`
    - `thumbURL(_:maxWidth:)`
    - `backdropURL(_:maxWidth:)`
    - `wideURL(_:maxWidth:)`
    - `upNextURL(_:)`
    - `personURL(_:maxWidth: = 260)`
  - **Video:** `stream(for:source:audioIndex:playSessionId:) -> PlaybackStream?`, `subtitleURL(itemId:mediaSourceId:streamIndex:)`.
  - **Low level:** `send`, `get`, `decode`, `url(_:_:)`, `authorizationHeader`.
- **Storage.** `TokenStore.get()`, `TokenStore.set(_:)`, `DeviceIdentity.current`.

### AppState.swift (all `@MainActor ObservableObject`, injected as EnvironmentObjects)

- **Constants.**
  - `OTAStrings`: every toast and login string.
  - `OTADefaults.server`.
  - `ToastDuration.standard` (3600), `.favorite` (2200), `.action` (6000), `.exit` (250), `.resumeMinimum` (2500).
- **`ToastCenter`.** `current: Toast? { id, text, duration, actionLabel }`, `entrance: Int`, `leaving: Bool` (last 250 ms), `showsAction`, `show(_:duration: = 3600)`, `show(_:actionLabel: = "Desfazer", duration: = 6000, action:)`, `pause()`, `resume()`, `performAction()`, `hide()`.
- **`SessionStore`.**
  - State: `serverURL`, `user { id, name, isAdmin: Bool? }`, `client: JellyfinClient?`, `deviceId`, `isLoggedIn`, `userName`, `isAdmin: Bool?` (nil = unknown), `isGuest` (`isAdmin == false`: hide "Procurar filmes novos").
  - Actions: `login(username:password:) async -> String?`, `logout()`, `expire()`.
- **`enum LibraryState { loading, failed, empty, ready }`.**
- **`LibraryStore`.**
  - Published: `movies`, `phase`, `revision`, `favoriteOverrides`, `userDataOverrides`, `seenOverrides`, `todosOptions`, `featured`, `continueWatching` (resume only), `continueEntries` (`[ContinueEntry]`: resume + saga "Próximo filme", `isNext`, `sagaName`, `accessibilityLabel`), `myList`, `collections`, `recentlyAdded`, `genreRows`, `allGenres`.
  - Queries: `state`, `movie(id:)`, `isFavorite(_:)`, `isFavorite(id:)`, `isPlayed(_:)` (with the optimistic eye paint), `userData(for:)`, `patched(_:)` (a Detail copy with the newest UserData), `lastLoadedAt`, `isStale`.
  - Loading: `ensureLoaded()`, `refresh()`, `invalidate()`, `reset()`, `silentRefresh(stillQuiet:)` (AppState calls it on `scenePhase == .active`).
  - Actions: `toggleFavorite(_:)`, `setSeen(_:)`, `unresume(_:)`, `restoreUserData(id:snapshot:)`, `search(_:)` (every word), `grid(_:)` (`.todos` follows `todosOptions`; `GridContent.filteredFrom`, `.allSeen`), `setTodosOptions(_:)`, `randomPick()` (unseen, sagas collapsed). Seen/unresume/undo refuse the movie open in the player with "Feche o filme antes." and show "Não consegui atualizar." on failure (never on 401).
- **`TrackSelectionStore`.** `selection(for:)` (this session's choice, else saved `cine.sel` → `cine.tracks` preference → defaults), `setAudio(_:for:)`, `setSubtitle(_:for:)` (both write `cine.sel.<userId>` and `cine.tracks.<userId>`), `forget()` (sign-in/sign-out).
- **`LocalPrefs`** (LocalPrefs.swift, UserDefaults; memory only in demo mode): `todos`, `recentSearches(userId:)`, `addRecentSearch(_:userId:)`, `clearRecentSearches(userId:)`, `savedSelection(itemId:userId:)`, `trackPrefs(userId:)`, `rememberSelection(...)`, `playerShowsEndTime` (`cine.leftmode`), `volume` (`cine.vol`).
- **Router extras.** `searchFocusTick` (SearchView focuses the field), `isSearchFocused` (SearchView keeps it), `reset()` now also clears `searchQuery`.
- **`RemoteImage(..., onFailure:)`** is called when the URL exists but the image failed (for the poster name / initials / text-title fallbacks).
- **`PlaybackRequest`.** `id`, `item`, `mediaSource`, `startAt`, `selection`, `playSessionId`.
- **`PlaybackLauncher`.** `request`, `isOpening`, `isPlaying`, `play(itemId:start: = nil)`, `dismiss()`, `cancel()`.
- **`AppState`.**
  - Stores: `toasts`, `session`, `library`, `tracks`, `playback`, `router`, `chrome`.
  - Actions: `refreshLibrary()`, `logout()`.

### Environment objects available on every view

`AppState`, `SessionStore`, `LibraryStore`, `TrackSelectionStore`, `PlaybackLauncher`, `Router`, `ChromeState`, `ToastCenter`.
