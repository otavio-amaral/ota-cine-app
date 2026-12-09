# Spec: home

> Gerado lendo referencia-web (snapshot do site). A seção 'CORREÇÕES DO REVISOR' no final TEM PRIORIDADE sobre o texto acima quando houver conflito.

# OTA Cine: global tokens and HOME screen, a spec for a native SwiftUI rebuild (iPhone, iOS 16+)

Source: referencia-web/index.html, styles.css (v=20), app.js (v=20), manifest.webmanifest, img/.
All values below are **resolved for a 390×844 iPhone viewport**. Every rule under `@media (max-width: 820px)` and `@media (max-width: 560px)` applies; desktop-only parts are listed in §9 so you can skip them. In SwiftUI, 1 CSS px = 1 pt.

---

## 0. Overview

OTA Cine is a dark, Apple TV / Disney+ style front-end for Jellyfin, using the "OTA" brand red. The Home screen, top to bottom:

1. A full-bleed **hero carousel** (up to 6 movies) that runs under a transparent, fixed **top bar** (OTA logo on the left, avatar on the right).
2. Horizontal **shelves**, in this order: Continue assistindo → Minha lista → Coleções → Adicionados recentemente → up to 6 genre rows.
3. A small **footer**.
4. A floating **glass pill tab bar** (Início / Buscar / Minha lista).

**Status bar:** `apple-mobile-web-app-status-bar-style = black-translucent`, so content runs under the status bar and the status bar text is light. Use `.preferredColorScheme(.dark)` and make the hero ignore the top safe area.

---

## 1. Design tokens (`:root`)

### 1.1 Colors

| Token | Value | Usage |
|---|---|---|
| `--vermelho` | **#E0121C** | Brand red: OTA logo, avatar, active tab, progress fill, "favorited" button, focus ring on search |
| `--vermelho-2` | #C80E17 | Board ring 2 |
| `--vermelho-3` | #B00B13 | Board ring 1 (innermost) |
| (literal) | #D3101A | Board ring 3 |
| `--vinho` | #6E0912 | Collection tile base, cast art placeholder |
| `--laranja` | #FF6A13 | Live cast state, castbar device label |
| `--gelo` | **#EEF0F8** | Primary text, white button background |
| `--breu` | **#0E0B0C** | App background (body), btn--dark |
| `--breu-2` | #191315 | Image placeholder bg, skeleton base |
| `--breu-3` | #261D20 | Card placeholder bg, skeleton highlight |
| `--cinza` | #A99EA1 | Secondary text ("Faltam…", chevrons, footer) |
| `--linha` | rgba(238,240,248,.12) | Hairlines and borders |
| `--fill` | rgba(238,240,248,.14) | Subtle fills, active tab background |
| `--fill-2` | rgba(238,240,248,.22) | Stronger fill |
| secondary text 82% | rgba(238,240,248,.82) | Hero meta and resume line |

- `color-scheme: dark`.
- Body: `background:#0E0B0C; color:#EEF0F8; font: 400 16px/1.45`.
- Manifest: `background_color #0E0B0C`, `theme_color #E0121C`. HTML `<meta theme-color>` is #0E0B0C.

### 1.2 Typography

**Source.** One Google Fonts stylesheet:

```
https://fonts.googleapis.com/css2?family=Anton&family=DM+Mono:wght@400;500&family=Schibsted+Grotesk:wght@400;500;600;700;800&display=swap
```

**Font stacks:**

```
--f-ui:      -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI Variable Text", "Segoe UI", "Schibsted Grotesk", system-ui, sans-serif;
--f-title:   -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI Variable Display", "Segoe UI", "Schibsted Grotesk", system-ui, sans-serif;
--f-display: "Anton", "Arial Narrow", Impact, sans-serif;
--f-mono:    "DM Mono", ui-monospace, "Cascadia Mono", Consolas, monospace;
```

**What the iPhone actually renders:**
- `--f-ui` and `--f-title` both resolve to the **system font (SF Pro Text / SF Pro Display)**. In SwiftUI use `Font.system(size:weight:)`; it switches between Text and Display optical sizes by itself. Schibsted Grotesk is never reached on Apple devices, so do not bundle it.
- **Anton Regular (400)** is the only custom face Home needs. It is used for collection tile names, and for the empty/offline "big type" headlines. Elsewhere it is used for banner titles and the "Sem ideia do que ver?" title. Bundle `Anton-Regular.ttf`; it is already in OTACine/Fonts.
- **DM Mono 400/500** is not used on Home. It appears only in `.mono` (cast bar times, login field labels, login "cine" tag at weight 500) and in `<code>` inside the empty state. Bundle DM Mono only if you rebuild those parts; the `<code>` can fall back to `.monospaced`.
- **BagelFatOne-Regular.ttf, which sits in OTACine/Fonts, is NOT used anywhere in the web app.** The OTA wordmark is a custom vector (§1.6), not a font. Drawing the logo with Bagel Fat One is one of the visible differences between the two apps.

**Weights used:** 400, 500, 600, 700, 800. Map them to `.regular`, `.medium`, `.semibold`, `.bold`, `.heavy`.

`.mono` helper: `font-size 13px; letter-spacing .02em; tabular-nums`.

### 1.3 Spacing and size tokens

| Token | CSS | Resolved at 390 wide |
|---|---|---|
| `--gutter` | clamp(20px, 4vw, 60px) | **20** |
| `--gap` (between cards in a row) | clamp(10px, 1.1vw, 18px) | **10** |
| `--pw` (poster width, mobile override) | clamp(112px, 30vw, 170px) | **117** (height 175.5 at 2:3) |
| `--ww` (wide card width, mobile override) | min(78vw, 360px) | **304.2** (height 171.1 at 16:9) |
| `--r` (card/button radius) | 12px | **12** |
| `--tabbar` (mobile) | 74px | 74 |

Use 30% of screen width for posters and 78% (max 360) for wide cards, so other iPhone sizes scale the same way.

### 1.4 Motion

- `--ease: cubic-bezier(.2,.8,.2,1)` → `Animation.timingCurve(0.2, 0.8, 0.2, 1, duration:)`
- `--spring: cubic-bezier(.34,1.56,.64,1)` (overshoot) → `timingCurve(0.34, 1.56, 0.64, 1, duration:)`, or a snappy `.spring(response:0.3, dampingFraction:0.6)`
- Page enter: `.page { animation: page-in .45s ease both }`, opacity 0→1. Every screen fades in over 0.45 s.
- Image fade-in (`img[data-fade]`): opacity 0 → 1 when loaded. Hero backdrop 0.8 s ease, title logo 0.6 s ease, poster/upnext/collection 0.5 s. If an image fails, it is removed and the placeholder background shows.
- `prefers-reduced-motion`: all animation and transitions off, images shown at opacity 1, hero autoplay disabled. Honor `accessibilityReduceMotion`.
- `prefers-reduced-transparency`: tab bar background becomes rgba(34,27,29,.88) and roundbtn becomes rgba(60,52,55,.9). Honor `accessibilityReduceTransparency`.

### 1.5 Glass recipe (`.glass`, used by the tab bar)

```css
backdrop-filter: blur(18px) saturate(1.7);
background-image: linear-gradient(180deg, rgba(255,255,255,.12), rgba(255,255,255,0) 60%);
box-shadow: inset 0 1px 0 rgba(255,255,255,.32),   /* top inner highlight */
            inset 0 0 0 1px rgba(255,255,255,.1),   /* 1px inner border */
            0 10px 30px rgba(0,0,0,.35);            /* drop shadow */
```

The element also sets its own tint as `background-color`; for the tab bar that is rgba(34,27,29,.58).

The JS "liquid glass" SVG displacement refraction runs only in Chrome/Edge desktop (`window.chrome && !CriOS`). **On iPhone Safari it never runs**, so the iPhone shows plain frosted glass.

SwiftUI equivalent, in layer order:
1. `.ultraThinMaterial`
2. `Color(red:34/255, green:27/255, blue:29/255).opacity(0.58)`
3. `LinearGradient(white .12 → clear, endPoint at 60%)`
4. An inner top highlight: a 1 pt stroke of white .32, top edge only
5. `strokeBorder(Color.white.opacity(0.10), lineWidth: 1)`
6. `.shadow(color: .black.opacity(0.35), radius: 15, y: 10)`. A CSS blur of 30 maps to roughly radius 15.

### 1.6 OTA logo (custom vector; draw it as a SwiftUI Shape or bundle it as a template SVG)

- viewBox `30 170 740 460`, aspect 740:460 (≈1.6087:1).
- Fill is `currentColor`, which is #E0121C (`.ota { color: var(--vermelho) }`), everywhere on Home, including the footer.
- Paths 1 and 3 use `fill-rule="evenodd"` (the counters of O and A).

```
O: M80 330C150 312 250 300 300 305C345 310 365 350 362 410C358 500 300 610 205 618C120 622 60 520 42 420C35 370 45 340 80 330ZM172 445C190 435 225 428 233 440C240 455 222 492 205 495C185 498 165 475 168 455Z
T: M360 178H540Q585 178 585 222V262Q585 305 545 308H522V430C522 480 490 497 448 497C405 497 375 478 375 430V308H358Q315 305 315 262V222Q315 178 360 178Z
A: M600 318C612 307 640 305 660 315C678 324 685 340 690 355L757 568C767 603 742 621 714 619C692 617 678 605 670 592L652 582C642 574 612 574 600 582L588 597C575 615 555 621 535 619C505 614 488 592 497 567L570 345C577 333 588 325 600 318ZM612 428C622 418 640 420 645 432L653 465C655 474 645 478 630 477L605 476C596 475 594 468 597 460Z
```

Size is set by `font-size` (height = 1em): top bar 30pt tall (≈48.3pt wide), footer 26pt, player curtain 64pt.

### 1.7 Icon set

Every UI icon is an inline SVG on a 24×24 viewBox with `fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round`. The exception is icons with class `i-fill` (filled, no stroke). Redraw them as Shapes, or as custom SF-Symbol-like template SVGs in Assets, so they match exactly.

| Name | Path data | Notes |
|---|---|---|
| play (filled) | `M8 5.5v13a1 1 0 0 0 1.5.86l10.6-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z` | |
| plus | `M12 5v14M5 12h14` | |
| check | `M5 12.5l4.5 4.5L19 7.5` | |
| chev (right) | `M9 5l7 7-7 7` | |
| back | `M15 5l-7 7 7 7` | |
| info (desktop only) | `<circle cx="12" cy="12" r="8.5"/>` + `M12 11v5.5M12 7.6v.1` | |
| restart | `M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7` | |
| search | `<circle cx="11" cy="11" r="6.5"/>` + `m20 20-4.2-4.2` | |
| shuffle | `M3 7h3.5c5 0 6 10 11 10H21M3 17h3.5c2 0 3.2-1.6 4.2-3.5M13.3 10.5C14.3 8.6 15.5 7 17.5 7H21M18 4l3 3-3 3M18 14l3 3-3 3` | |
| cast | `M2 16.5a5.5 5.5 0 0 1 5.5 5.5M2 12.5a9.5 9.5 0 0 1 9.5 9.5M2 20.5a1.5 1.5 0 0 1 1.5 1.5M4 8V5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H15` | Hidden on iPhone |
| tab Início (house) | `M4 10.4 12 4l8 6.4V19a1.5 1.5 0 0 1-1.5 1.5H15v-6H9v6H5.5A1.5 1.5 0 0 1 4 19z` | |
| tab Buscar | `<circle cx="11" cy="11" r="6.5"/>` + `m20 20-4.2-4.2` | |
| tab Minha lista (bookmark) | `M6.5 3.5h11a1 1 0 0 1 1 1v16l-6.5-4.2-6.5 4.2v-16a1 1 0 0 1 1-1z` | |

### 1.8 Brazilian age-rating badge (`.rating`)

**Shape:** `min-width 22; height 22; padding 0 5px; border-radius 5; font 800 12px/1 (SF heavy); color #fff; default background #5a5a5a`.

**Value logic:** `r = OfficialRating`, strip the `^BR-` prefix (case-insensitive), then uppercase. The badge text is `r`. The accessibility label is "Classificação: Livre" for L, "Classificação: {n} anos" for digits, otherwise "Classificação: {r}". If there is no `OfficialRating`, show no badge.

| r | Background | Text |
|---|---|---|
| L | #0C9447 | #fff |
| 10 | #0F7DC2 | #fff |
| 12 | #F8C411 | **#111** |
| 14 | #E67824 | #fff |
| 16 | #DB2827 | #fff |
| 18 | #000 | #fff, plus an inner 1.5 px white ring (`box-shadow: inset 0 0 0 1.5px #fff`) |
| anything else (PG-13, R, …) | #5a5a5a | #fff |

### 1.9 Progress bar (`.progress`)

- Track: height 4, radius 999, color rgba(238,240,248,.32), clipped.
- Fill: #E0121C, width = pct%.
- **Overlay variant** (on posters): absolute, left 8 / right 8 / bottom 8.
- **Inline variant** (`.progress--inline`): flex 1, min-width 60, max-width 160. Inside continue-watching cards the max-width is removed.

**pct** = `min(100, resumeSec / runtimeSec × 100)`.
**resumeSec** = `!UserData.Played && UserData.PlaybackPositionTicks > 0 ? PlaybackPositionTicks/1e7 : 0`.
The bar renders only when pct > 0.

### 1.10 Time formatting

- `runtime(sec)`: `min = round(sec/60)`. If `h > 0` → `"{h}h {mm}min"` with minutes zero-padded to 2 digits ("1h 05min", "2h 17min"); otherwise `"{m}min"` ("45min").
- "Faltam X" = `runtime(runTimeSec − resumeSec)`.
- Community score (not shown on Home): `★ 7,4` (one decimal, comma separator).

---

## 2. Layout tree (Home, top to bottom; z-order in brackets)

```
ZStack
├─ ScrollView (vertical), background #0E0B0C, page fades in over 0.45 s
│   ├─ HeroCarousel           height 577.2 (=min(80svh,148vw); 148vw wins on 390×844), ignores the top safe area
│   ├─ Shelves VStack         margin-top -14 (overlaps hero bottom), z-index 2
│   │   ├─ Shelf "Continue assistindo"   (wide upnext cards)   (only if non-empty)
│   │   ├─ Shelf "Minha lista" ›          (posters)             (only if non-empty)
│   │   ├─ Shelf "Coleções"               (wide collection tiles)(only if non-empty)
│   │   ├─ Shelf "Adicionados recentemente" › (posters, max 20)
│   │   └─ ≤6 genre shelves "{Genre}" ›   (posters)
│   ├─ Footer
│   └─ bottom padding = 74 + safe-area-bottom (keeps content clear of the tab bar)
├─ TopBar   [z 30]  fixed, overlays the hero
├─ TabBar   [z 35]  floating glass pill
├─ Avatar menu panel [z 40]
└─ Toast    [z 80]  (player z 60, cast bar z 50 are out of scope)
```

Measured vertical rhythm at 390 wide:

| Element | y |
|---|---|
| Hero | 0 – 577.2 |
| First shelf title top | 587.2 (−14 shelves offset + 24 shelf margin) |
| Title block | 25 tall + 4 margin |
| Cards start | 8 pt row top padding below that |
| Row bottom padding | 16 |
| Spacing between shelves | 24 (shelf margin-top) |

---

## 3. Top bar (`header.topbar`)

**Position:** fixed top, left/right 0, z 30. Mobile grid is `1fr auto`: brand on the left, actions on the right. The center nav pill is hidden on mobile.

**Padding:** top = 10 + safe-area-top, left/right 20, bottom 10. Content row height 38 (brand 30 + 4+4 padding), so the bar is 58 + safe-top tall.

### 3.1 Transparent state (scrollY ≤ 40)

No background. A scrim (`::before`) covers the bar and extends **40 pt below it**: `linear-gradient(to bottom, rgba(0,0,0,.55), rgba(0,0,0,0))`, and it does not take touches.

### 3.2 Solid state (`.is-solid` when window.scrollY > 40)

```css
background-color: rgba(14,11,12,.78);
backdrop-filter: saturate(1.8) blur(22px);
box-shadow: 0 1px 0 rgba(238,240,248,.12);   /* bottom hairline */
```

The scrim fades to opacity 0. Background, shadow and scrim opacity all transition over **0.3 s**.

SwiftUI: track the scroll offset (GeometryReader preference) and cross-fade the gradient scrim with `.ultraThinMaterial` + #0E0B0C @ .78 + a bottom 1 pt line.

### 3.3 Left side (gap 10)

- **Back button** (`#topBack`, 40×40 circle): hidden on Home. It shows only on detail and grid routes.
- **Brand** (link to `#/`, padding 4/2, gap 8):
  - OTA logo, 30 pt tall, #E0121C, `filter: drop-shadow(0 2px 8px rgba(0,0,0,.35))`.
  - The "cine" tag next to it (`700 11.5px, letter-spacing .22em, uppercase, #EEF0F8`) is **hidden at ≤560 px**, so the iPhone shows **logo only**.
  - The brand is hidden on detail and grid routes on mobile; on Home it is shown.

### 3.4 Right side (gap 8)

- **Cast button**: 40×40 circle, bg rgba(38,29,32,.55), blur 16. Hidden unless a Chromecast is available, which never happens on iPhone Safari. Omit it, or use AirPlay if wanted.
- **Avatar button** (`#userBtn`):
  - 36×36 circle, background #E0121C, text #EEF0F8, `font 700 16px/1 SF Display`, uppercase.
  - Content is the **first character of `userName`** ("?" if missing).
  - Accessibility label: `Conta de {userName}`.
  - Press: spring scale (hover 1.08 is irrelevant).
  - Tapping toggles the menu.

### 3.5 Avatar menu (`.menu__panel`)

**Panel:**

```css
position: absolute; right 0; top: avatar bottom + 10; min-width 230;
background: rgba(30,23,25,.92); border: 1px solid rgba(238,240,248,.12); border-radius 16;
backdrop-filter: blur(24px) saturate(1.6); padding 6; box-shadow: 0 22px 60px rgba(0,0,0,.55);
animation: pop .22s ease  /* from opacity 0, scale .96, translateY -4 */
```

**Contents, in order:**

1. `<p>` "**Conectado como {userName}**": margin 8/14, color #A99EA1, 13 px.
2. Button "**Procurar filmes novos**".
3. Button "**Sair**".

Buttons are full width, left aligned, padding 11 vertical / 14 horizontal, radius 10, 15 px weight 400, color #EEF0F8. The pressed highlight is `--fill`.

**Behavior:**
- **Procurar filmes novos:** close the menu, then `POST /jf/Library/Refresh`.
  - On success: toast "**Procurando filmes novos no Time Capsule…**". After **9000 ms**, invalidate the movie cache and re-render.
  - On failure: toast "**Só a conta de administrador pode procurar filmes novos.**"
- **Sair:** `POST /jf/Sessions/Logout` (fire and forget). Clear the stored auth and the movie cache, then go to Login.
- A tap anywhere outside closes the menu.

In SwiftUI, a `Menu` with a disabled first row, or a custom popover, both work. The custom popover matches the look better.

---

## 4. Hero carousel (`section.carousel`)

### 4.1 Item choice

```js
movies = all movies sorted DateCreated DESC   // from the API, see §8
unseen = movies.filter(m => !m.UserData?.Played)
featured = [...unseen, ...movies.filter(m => !unseen.includes(m))].slice(0, 6)
```

Result: the newest **unwatched** movies first, padded with watched ones, **max 6**.

### 4.2 Track

- Horizontal paging: `scroll-snap-type: x mandatory; scroll-snap-stop: always`, so one slide per swipe. Overscroll is contained and the scrollbar hidden.
- Each slide is 100 % wide.
- SwiftUI: `TabView(.page(indexDisplayMode: .never))`, or a paging ScrollView (iOS 17). On iOS 16, TabView page style is the practical choice.

### 4.3 Slide

Height **577.2** (`min(80svh, 148vw)`), content anchored to the bottom.

**Media layer (z −2):**
- Background #191315.
- Image = `wide(m, 1920)`, which picks the first available of **Backdrop/0 → Thumb → Primary** at maxWidth=1920.
- `object-fit: cover; object-position: 50% 30%` (mobile). Horizontally centered; vertically, 30 % from the top is kept in view.
- Fades in over 0.8 s ease.
- Slides after the first load lazily.

**Gradient overlay over the image.** The mobile rule replaces the desktop pair and keeps only one gradient:

```css
linear-gradient(to top, #0E0B0C 0%, rgba(14,11,12,.9) 18%, rgba(14,11,12,0) 56%)
```

The top bar's own scrim darkens the top.

**Tap target (z −1):** a full-slide link to `#/filme/{Id}`. Tapping anywhere outside the buttons opens Detail. The info block has `pointer-events:none` except its buttons.

**Info block (`.slide__info`):**
- Full width, `padding: 0 20px 54px`.
- Vertical stack, **gap 12**, **centered** (items and text center-aligned).
- Children, top to bottom:

**a) Title art**
- If `ImageTags.Logo` exists, show the logo image `/Items/{Id}/Images/Logo?maxWidth=760&quality=88&tag=…`.
  - Max width 304.2 (78vw), max height **118**, `object-fit: contain`, anchored center-bottom.
  - `drop-shadow(0 4px 24px rgba(0,0,0,.45))`.
  - Fades in over 0.6 s.
  - Accessibility label = movie name.
- Otherwise show the **text fallback**: `m.Name`, `font 800 32px` (clamp min 2rem), line-height 1.02, letter-spacing −0.02em (−0.64 pt), balanced wrapping, centered, #EEF0F8.

**b) Meta line** (`.slide__meta`)
- Flex wrap, centered, row gap 4, column gap 7.
- `font 600 14px`, color rgba(238,240,248,.82).
- Parts, in order:
  - **up to 2 genres**: `Genres.slice(0,2)`
  - `ProductionYear`
  - `runtime(RunTimeTicks)`
- Parts are separated by a "·" span with opacity .55.
- Then, if present, the **rating badge** (§1.8), separated by the same 7 pt gap and no dot.
- Example: `Ação · Aventura · 2023 · 2h 17min [14]`.

**c) Resume line**: removed on 2026-12-09 (web v32/33). With resumeSec > 0, the hero's white button is now the two-line "▶ Continuar / [bar] Faltam {runtime(left)}" button described in telas.md §2.6. The hero image also fades into the ambient tint of the slide showing (telas.md §2.15) and gets the same 0.3× parallax.

**d) Overview:** hidden on mobile.

**e) Actions row**
- Gap 12, margin-top 6 (on top of the 12 stack gap).
- **Primary button**:
  - Height 50, horizontal padding 28, radius 12, width **218.4** (`min(240px, 56vw)`).
  - Background #EEF0F8, text #000, `font 700 17px/1`.
  - Content: icon gap 8, then a filled play icon 20×20, then the label "**Assistir**" (or "**Continuar**" if resumeSec > 0).
  - Press: scale .97 over 0.2 s ease.
  - Tap → play immediately from resumeSec (0 if none). This does not navigate.
- **"+" Minha lista button** (`.roundbtn`): see §4.5.
- The info "i" button is hidden on mobile.

### 4.4 Pagination dots (only if featured.count > 1)

- Absolute, centered, **bottom 22**, z 3. Horizontal row, gap 8.
- Inactive dot: 8×8 capsule, rgba(238,240,248,.35).
- Active dot: **width 30**, width animated over 0.4 s ease.
  - Inside it, a #EEF0F8 fill grows from the left: `scaleX 0→1`, **linear over 8 s**.
  - The dot works as an autoplay progress indicator.
- Hit area extends 10 pt vertically and 4 pt horizontally beyond each dot.
- Tapping a dot goes to that slide.
- Accessibility: the group is "Escolher destaque"; each dot's label is the movie name. Slides are labelled "{n} de {total}: {Name}".

### 4.5 Minha lista round button (`.roundbtn`, also used on Detail)

- 50×50 circle, background rgba(238,240,248,.17), `backdrop-filter: blur(16px) saturate(1.5)`, icon #EEF0F8.
- **plus** icon, 24×24, stroke width **2.2**.
- **Pressed / favorited** (`aria-pressed=true`): background **#E0121C**, the plus is hidden, and the **check** icon shows with a `tick` animation: scale .4 → 1 over 0.35 s spring.
- Press feedback: scale .9 with spring (0.25 s).
- Accessibility label: "Minha lista".

**Behavior (`toggleFav`):**
1. Optimistically flip every button showing the same item.
2. Call `POST` (to add) or `DELETE` (to remove) `/jf/UserFavoriteItems/{id}?userId={userId}`. If that returns 404 or 405, retry the same method on `/jf/Users/{userId}/FavoriteItems/{id}`.
3. On success: update `UserData.IsFavorite` in the cache, then show a toast for **2200 ms**: "**Adicionado à Minha lista**" or "**Removido da Minha lista**". If the current route is Minha lista, re-render it.
4. On failure: revert the button and show the toast "**Não consegui atualizar a Minha lista.**" (3600 ms). No toast on 401, which triggers logout instead.

Note: the web version does **not** live-update the Home "Minha lista" shelf after a toggle; it appears on the next render. A native app may update it reactively.

### 4.6 Autoplay and swipe

- `HERO_MS = 8000`. A `setInterval` advances to `(i+1) % count` every 8 s, but only when:
  - not "holding" (mouse hover or keyboard focus, which do not apply on iPhone),
  - the page is visible,
  - no player is open.
- The last slide wraps to the first. The web scrolls back through the slides smoothly; a native crossfade or jump to index 0 is fine.
- **Any slide change**, whether a swipe, a dot tap or autoplay, resets the 8 s timer and restarts the active dot's fill animation from 0.
- The current index comes from `round(scrollLeft / width)`.
- Reduced motion: no autoplay.
- When the route changes, the timer is cleared.
- The `.is-holding` state pauses the dot fill animation. Optional on iOS: pause while the user is dragging.

---

## 5. Shelves (`.shelves` > `.shelf`)

**Container:** `margin-top: -14px`, z 2 (overlaps the hero gradient). Each shelf has margin-top **24**.

### 5.1 Shelf header (`.shelf__head`)

- Horizontal padding 20, margin-bottom 4.
- Title: `font 700 20px/1.25` (25 pt line), letter-spacing −0.012em (−0.24 pt), #EEF0F8, SF Display.
- If the shelf has a destination (`href`), the title is a tappable link: the title plus a **chevron** (`M9 5l7 7-7 7`), 20×20, stroke **2.6**, color #A99EA1, gap 4.
- Shelves without `href` have a plain title and no chevron.

### 5.2 Row (`.shelf__row`)

- Horizontal scroll, scrollbar hidden.
- Padding: top 8, left/right 20, bottom 16. Gap 10.
- `scroll-snap-type: x mandatory; scroll-padding-inline: 20px`. Cards snap so their leading edge lines up with the 20 pt gutter.
- Each item has a fixed width: 117 for posters, 304.2 for wide cards.
- SwiftUI: `ScrollView(.horizontal, showsIndicators:false)` + `LazyHStack(spacing:10)` + `.padding(.horizontal,20)`. On iOS 17 add `.scrollTargetBehavior(.viewAligned)`; on iOS 16, free scrolling is acceptable.
- The desktop prev/next gradient arrows are not shown on touch.

### 5.3 Shelf order and data

| # | Title (exact) | Items | Card | `href` (chevron) |
|---|---|---|---|---|
| 1 | **Continue assistindo** | `movies.filter(resumeSec>0)` sorted by `UserData.LastPlayedDate` DESC | Up-next wide card | none |
| 2 | **Minha lista** | `movies.filter(UserData.IsFavorite)` (DateCreated DESC order) | Poster | `#/lista` (Minha lista tab) |
| 3 | **Coleções** | `collectionsOf(movies)` | Collection tile (wide) | none |
| 4 | **Adicionados recentemente** | `movies.slice(0,20)` (newest DateCreated) | Poster | `#/todos` ("Todos os filmes" grid, sorted by name pt-BR) |
| 5… | **{Genre name}** (as returned by Jellyfin) | movies having that genre (DateCreated DESC) | Poster | `#/genero/{name}` |

- Empty shelves are omitted entirely.
- There are **no numbered / top-10 rows**. There are **no 3D images on Home** when it has content (see §7).

**Genre rows:**
1. Build genre → movies.
2. Sort by count DESC, then by name (`localeCompare`).
3. Drop genres with fewer than 2 items.
4. Drop a genre that contains *every* movie, when there are more than 2 movies.
5. Drop genres whose item set is identical to one already kept (signature = sorted IDs joined).
6. Keep the first **6**.

**Collections (`collectionsOf`):**
1. For each movie, cut the name at the first `:`, `-`, `–` or `—`, trim it, and take the **first 2 words**. Skip names with fewer than 2 words.
2. Group by the accent-stripped, lowercased key. The display name is the first-seen original casing.
3. Keep groups with **more than 1 movie**.
4. Sort items by `ProductionYear` ASC.

Examples: "Jogos Vorazes", "Harry Potter".

### 5.4 Poster card (`.poster`)

- Width 117, `aspect-ratio 2/3` (175.5 tall), radius 12, clipped.
- Placeholder background: `linear-gradient(160deg, #261D20, #191315)`.
- Shadow: `0 6px 16px rgba(0,0,0,.35)`.
- Overlay inner stroke: `inset 0 0 0 1px rgba(255,255,255,.08)` (a 1 pt white 8 % hairline inside the radius).
- **Image:** Primary, `/Items/{Id}/Images/Primary?maxWidth=420&quality=88&tag={ImageTags.Primary}`, aspect fill, fades in over 0.5 s.
- **No Primary image:** the movie name centered, `700 15px/1.25 SF Display`, padding 12.
- **Progress bar** overlay (left/right/bottom 8, height 4) if partially watched.
- **No title or text under the poster** in shelves. Titles under posters appear only in the grid pages.
- **Tap:** go to Detail `#/filme/{Id}`. Press: scale .97 over 0.35 s ease.
- Accessibility label: "{Name}, {Year}".

### 5.5 Continue-watching card (`.upnext`)

A vertical stack, gap 8, width 304.2.

**Art button** (16:9, 171.1 tall):
- Radius 12, background #261D20, shadow `0 6px 16px rgba(0,0,0,.35)`.
- Image: **Thumb** at maxWidth 720 if present; otherwise `wide(m,720)` (Backdrop → Thumb → Primary). Fades in over 0.5 s.
- Overlay: `linear-gradient(to top, rgba(0,0,0,.7), rgba(0,0,0,0) 45%)`.
- Bottom bar: absolute, left 12, right 12, bottom 11. Row with gap 9: a **filled play icon 15×15** in #EEF0F8, then an inline progress bar filling the remaining width (track white 32 %, fill #E0121C, 4 tall).
- **Tap the art → start playback immediately at the resume point** (Disney+ style). It does not open Detail.
- Press: scale .98.
- Accessibility label: "Continuar {Name}, faltam {runtime}".

**Text block** (tappable → Detail), padding 0/2, row gap 1:
- Title: `600 15px/1.3`, single line, ellipsis, #EEF0F8.
- "**Faltam {runtime(left)}**", e.g. "Faltam 1h 05min": 13 px (line-height 1.45), #A99EA1.

### 5.6 Collection tile (`.coltile`)

- Width 304.2, 16:9, radius 12, clipped. Padding 16 vertical / 18 horizontal.
- Base color #6E0912. Shadow `0 6px 16px rgba(0,0,0,.35)`.
- **Image:** `wide(lastItem, 760)`, where the last item is the newest by year. Aspect fill, fades in over 0.5 s.
- **Tint over the image:** `linear-gradient(28deg, rgba(110,9,18,.95) 0%, rgba(224,18,28,.55) 42%, rgba(14,11,12,0) 78%)`. 28deg means the gradient runs from bottom-left (dark wine) toward top-right (clear).
- **Text** is bottom-left aligned, vertical gap 4:
  - Name: **Anton 400, 27.2 pt** (clamp min 1.7rem), line-height .92, **UPPERCASE**, letter-spacing .005em, #EEF0F8.
  - Count: `600 13px`, opacity .9: "**{n} filmes**" or "**1 filme**".
- **Tap:** collection grid `#/colecao/{key}`.

### 5.7 Footer (`.footer`)

- margin-top 56. Padding: top 22, sides 20, bottom max(28, safe-bottom).
- Border-top: 1 px rgba(238,240,248,.12).
- Flex wrap, `space-between`, gaps 10 (row) / 24 (column). Color #A99EA1, 13 px.
- **Left:** brand link (→ Home), gap 7.
  - OTA logo 26 pt in **#E0121C** (the `.ota` class forces red).
  - "**cine**": `700 10.9px`, letter-spacing .18em, uppercase, #A99EA1.
- **Right / next line:** "**Filmes guardados no Time Capsule · Servidor Jellyfin neste PC**".

Main content then has bottom padding 74 + safe-area-bottom so it scrolls above the tab bar.

---

## 6. Bottom tab bar (`nav.tabbar.glass`)

**Position:**
- Fixed, z 35, horizontally centered.
- `bottom: max(14px, safe-area-inset-bottom)`, which is **34 pt above the screen edge** on Face ID iPhones (14 on home-button phones).
- Width min(380, screen − 40), so **350** on a 390 screen.

**Shape:** horizontal row, gap 2, padding **5**, radius 999 (a full capsule).

**Material:** background rgba(34,27,29,.58) plus the glass recipe (§1.5):

```
blur 18 + saturate 1.7
top-to-60% white .12 sheen
inset 0 1px 0 white .32
inset 1px white .10 ring
0 10px 30px black .35
```

**Items** (3, each flex 1):
- Vertical stack, centered, gap 2. Padding 7 top, 4 sides, 6 bottom. Radius 999.
- Icon **24×24, stroke 1.9**.
- Label: `font 600 11px/1.1` (SF Text).
- Inactive color rgba(238,240,248,.78).
- Item height ≈ 7 + 24 + 2 + 12.1 + 6 = 51.1, so the bar is ≈ **61 pt** tall.

| Label | Icon | Route |
|---|---|---|
| **Início** | house (§1.7) | `#/` |
| **Buscar** | search circle and handle | `#/buscar` |
| **Minha lista** | bookmark | `#/lista` |

**Active (selected) tab:**
- Icon and label color **#E0121C**.
- Item background **rgba(238,240,248,.14)**, a lighter capsule behind it.
- Icon stroke **2.3**.
- Background and color transition over 0.25 s.

**Press:** scale .94.

**Visibility:**
- Re-tapping the current tab does nothing (no scroll-to-top in the web app).
- The tab bar is hidden on Login and while the player is open (the player covers it at z 60).
- On Detail and grid pages it stays visible with no tab highlighted.

**SwiftUI:** do **not** use the system `TabView` tab bar. Build a custom overlay (`.overlay(alignment:.bottom)`) and keep the selected tab in state. To keep content scrolling behind the glass, give the content a bottom inset of about 74 + safe-bottom.

---

## 7. States

### 7.1 Loading (`.skel`)

- Shown while the movie list loads. Padding-bottom 40.
- **Hero block:** 520 pt tall. The CSS is `clamp(520px, 84vh, 58vw)`; on a phone the max is below the min, so the min wins.
- **Title bar:** 200×22, radius 6, margin 24 top / 20 sides / 14 bottom.
- **Row:** 8 poster placeholders, 117 wide, 2:3, radius 12, gap 10, horizontal padding 20, clipped.
- **Shimmer** on all three: `linear-gradient(100deg, #191315 30%, #261D20 50%, #191315 70%)` at 300 % width, background-position animating to −150 %, **1.4 s linear, infinite**.

### 7.2 Library empty (0 movies): a board card replaces Home

**`.board` background:**

```css
radial-gradient(circle at 50% 128%, #B00B13 0 24%, #C80E17 24% 37%, #D3101A 37% 50%, transparent 50%), #E0121C
```

Hard-edged concentric rings rising from below the bottom edge. The circle is farthest-corner sized and its center sits 128 % down.

**Card `.empty`:**
- Margin 110 top / 20 sides / 40 bottom. Padding 32. Radius **32**.
- Vertical stack, gap 22, leading aligned. Clipped.

**Contents, in order:**

1. **3D icon `img/3d/play.webp`** (a red glossy 3D play triangle).
   - 110×110, `drop-shadow(0 10px 18px rgba(0,0,0,.35))`.
   - **float** animation: 5 s ease-in-out infinite. At 50 %: translateY −14 and rotate 4°.
2. **Big type headline "SESSÃO EM / BREVE"**.
   - Anton 400, uppercase, line-height .9, letter-spacing −.005em, #EEF0F8.
   - The **last line is #0E0B0C** (`.board .big__line--hot`).
   - Font size = min(78vw / (cols × 0.5), 118), where cols = longest line length (min 4). Here cols = 9, so **≈67.6 pt**.
   - Each line is clipped and slides up from translateY 108 % over 0.8 s ease, with a delay of 60 ms + 85 ms × line index.
   - **Line-breaking rule:** uppercase the text, then greedy-wrap words to at most `max` characters (max 10 here); " - " forces a break. Lines after the first that contain an accented capital (ÁÀÂÃÉÊÍÓÔÕÚ) get extra top padding: .24em instead of .14em.
3. Paragraph (17 px, weight 500, max 56ch): "**Sua cápsula ainda não tem filmes. Coloque os arquivos em `Z:\Filmes`, cada um na sua pasta com o nome e o ano, e peça para procurar.**"
   - `Z:\Filmes` is in DM Mono on rgba(14,11,12,.3), padding 2/8, radius 6.
4. **btn--dark** "**Procurar filmes novos**": background #0E0B0C, text #EEF0F8, 50 tall, padding 28, radius 12, `700 17px`. Same action as the menu item (§3.5).

### 7.3 Offline / server error (any non-401 failure loading movies)

Same board card, with:
- **`img/3d/lua.webp`** (an orange 3D crescent moon).
- Big type "**O servidor está dormindo**" (max 10). Lines: "O SERVIDOR / ESTÁ / DORMINDO"; cols 10, so **≈60.8 pt**; "ESTÁ" gets the accent padding; "DORMINDO" is #0E0B0C.
- Paragraph: "**O Jellyfin não respondeu. Confira se ele está aberto neste PC e tente de novo.**"
- Button btn--dark "**Tentar de novo**", which re-runs the route.

### 7.4 401 anywhere

Clear auth, show the toast "**Sua sessão expirou. Entre de novo.**" and go to Login.

### 7.5 Toast (`.toast`)

```css
position: fixed; top: 70 + safe-top; centered; z 80;
background: rgba(30,23,25,.9); backdrop-filter: blur(20px); border: 1px solid rgba(238,240,248,.12);
padding 12/20; radius 999; shadow 0 14px 40px rgba(0,0,0,.5); font 600 15px #EEF0F8; max-width: screen − 32;
animation: toast-in .4s spring  /* from opacity 0, translateY −10, scale .94 */
```

Default duration 3600 ms; favorite toasts 2200 ms. A new toast replaces the current one.

### 7.6 Other edge cases

- **One featured movie:** no dots, no autoplay.
- **Movie with no images:** dark #191315 hero background with the text title; poster shows the name as text.
- **Movie with no Logo:** text title.
- **No OfficialRating:** no badge.
- **No RunTimeTicks:** runtime part omitted; pct = 0, so no progress bar.
- **Data refresh:** the movie list is cached in memory and invalidated after closing the player, after Library Refresh (+9 s), on logout, and when a cast session ends. Home then re-renders, so "Continue assistindo" updates after watching.
- **Scroll position:** each root tab (Início / Buscar / Minha lista) remembers its own scroll offset when you switch away and back.

### 7.7 Where the 3D images are used

The assets come from 3dicons.co, CC0, 200×200 webp, class `.ico3d`.
- `play.webp` → library-empty state (Home).
- `lua.webp` → offline state (any screen).
- `camera.webp` → Login screen (floating near the logo).
- `estrela.webp`, `fone.webp`, `relogio.webp` are bundled but **unused**.

---

## 8. Data and API (Jellyfin, proxied under `/jf`; native should call the server base URL directly)

**Auth header** on every call:

```
Authorization: MediaBrowser Client="Cine Capsula", Device="Navegador", DeviceId="{persisted random id}", Version="1.0.0", Token="{AccessToken}"
```

For native, use Device="iPhone" or similar and keep the DeviceId persisted. Add `Content-Type: application/json` when there is a body. **401 → logout.**

**Home movie list** (one call feeds everything on Home):

```
GET /Items?userId={userId}&IncludeItemTypes=Movie&Recursive=true&SortBy=DateCreated&SortOrder=Descending
    &Fields=Overview,Genres,ProductionYear,OfficialRating,CommunityRating,RunTimeTicks,Taglines,People,MediaSources,DateCreated,OriginalTitle
    &EnableUserData=true
→ { Items: [...] }
```

Fields used: `Id, Name, Genres, ProductionYear, RunTimeTicks, OfficialRating, ImageTags{Primary,Logo,Thumb}, BackdropImageTags[], UserData{Played, PlaybackPositionTicks, LastPlayedDate, IsFavorite}`.

**Image URLs:**

```
/Items/{Id}/Images/{Primary|Logo|Thumb}?maxWidth={w}&quality=88&tag={ImageTags[type]}
/Items/{Id}/Images/Backdrop/0?maxWidth={w}&quality=88&tag={BackdropImageTags[0]}
```

Build a URL only when the tag exists. `wide(m, w)` = Backdrop → Thumb → Primary.

| Use | Type and width |
|---|---|
| Hero background | wide @1920 |
| Hero title logo | Logo @760 |
| Poster | Primary @420 |
| Up-next card | Thumb @720, else wide @720 |
| Collection tile | wide @760 (newest item) |

**Favorites:**

```
POST|DELETE /UserFavoriteItems/{id}?userId={userId}
fallback on 404/405: POST|DELETE /Users/{userId}/FavoriteItems/{id}
```

**Play** (Assistir / Continuar / up-next tap):
1. `GET /Items/{id}?userId={userId}`. On 404/405, fall back to `GET /Users/{userId}/Items/{id}`.
2. Open the player at `startAt = resumeSec` (unless an explicit start is given, e.g. "Do começo" on Detail → 0).
3. Report `POST /Sessions/Playing`, then `/Sessions/Playing/Progress` every 10 s, then `/Sessions/Playing/Stopped`. Body: `{ItemId, MediaSourceId, PlaySessionId, PositionTicks, IsPaused, CanSeek:true, PlayMethod, AudioStreamIndex, SubtitleStreamIndex}`.

If the item has no MediaSources: toast "**Este filme não tem arquivo de vídeo.**" If the load fails: toast "**Não consegui abrir este filme.**" The player itself is another area's spec.

**Menu actions:** `POST /Library/Refresh` (admin only) and `POST /Sessions/Logout`.

---

## 9. Desktop-only parts to ignore on iPhone

- Center top nav pill ("Início / Buscar / Minha lista" with white active pill).
- Carousel prev/next circular arrows and shelf edge arrows (need hover).
- Hero overview text and the info "i" round button.
- Left-aligned hero with a horizontal 90° gradient.
- "cine" tag next to the top bar logo.
- Hover scales.
- Liquid-glass SVG refraction (Chrome only).
- Volume slider.

---

## 10. App icon (the user wants the native icon to match)

**Correct artwork:** `img/icone-512.png`, 512×512, full-bleed, no transparency.
- Background is red #E0121C with **concentric darker arcs rising from the bottom center**: the board motif, roughly #D3101A, #C80E17 and #B00B13 toward the center.
- The OTA wordmark is centered in **#EEF0F8**, at about 72 % of the icon width (O starts at x≈70 and A ends at x≈440 out of 512; T top at y≈148, baseline at y≈372).
- `icone-maskable-512.png` is the same design with a smaller logo (safe-zone version).

For iOS AppIcon (1024×1024), upscale or re-render **icone-512.png**'s composition with no rounded corners; iOS applies its own mask.

**Warning, broken exports:** `img/apple-touch-icon.png` (180) and `img/icone-192.png` (192) are **cropped**: they show only a zoomed-in corner of the "O". Do not use them as sources.

`icon.svg` is a flat variant: a red rounded rect (rx 112) with the logo at `translate(31 39) scale(.56)` and no rings. The PNG with rings is the one the installed web app shows on Android/desktop, so match the ring version.


## Assets needed
- Anton-Regular.ttf (already in OTACine/Fonts): collection tile names and empty/offline big-type headlines
- No Schibsted Grotesk needed: on Apple devices the web font stacks resolve to the system font (SF Pro Text/Display), so use Font.system
- DM Mono Regular/Medium only if the cast bar, login labels or the <code> style are rebuilt; not needed for Home
- Remove BagelFatOne-Regular.ttf: the web app never uses it; the OTA wordmark is a vector
- OTA logo vector: 3 paths, viewBox 30 170 740 460, fill #E0121C (source: referencia-web/img/ota.svg); add as a template SVG asset with preserved vector data, or as a SwiftUI Shape
- App icon source: referencia-web/img/icone-512.png, re-rendered or upscaled to 1024x1024 for AppIcon (red board rings + #EEF0F8 OTA). Do NOT use apple-touch-icon.png or icone-192.png: both are cropped/broken
- 3D icons from referencia-web/img/3d/: play.webp (library-empty state), lua.webp (offline state), camera.webp (login); convert to PNG if needed for Assets.xcassets. estrela/fone/relogio are unused
- Custom stroke icons as template SVGs or Shapes (24x24, stroke 2, round caps): house, search, bookmark (tab bar); play-filled, plus, check, chevron-right, back, restart, shuffle, cast; path data is in spec section 1.7

## Open questions
- Collection tiles show an aggressive 28deg red tint and Anton text. Keep them as on the web? The user asked for the two apps to be identical, so the default should be yes.
- Hero autoplay wraps last→first by scrolling back through every slide. Use that exact animation natively, or a direct jump/crossfade to slide 1?
- On iOS 16 a paging TabView gives one-slide-per-swipe in the hero, but horizontal shelves cannot snap cards to the 20pt gutter (viewAligned needs iOS 17). Is free scrolling acceptable on iOS 16, or should the deployment target move to iOS 17?
- The web Home does not refresh the 'Minha lista' shelf right after toggling the + button (it updates on the next render). Should native update it reactively? Recommended yes.
- Re-tapping the active tab does nothing on the web. Native iOS users expect scroll-to-top; add it or stay identical?
- The Chromecast button and cast bar never appear on iPhone Safari. Replace with AirPlay (AVRoutePickerView) in the native app, or omit?
- The user also said the native app has 'no player of its own'. The web player (Apple TV-style centered controls, curtain with breathing OTA logo, double-tap ±10 s, glass control groups) is outside this Home spec and needs its own spec pass.
- Jellyfin base URL for native: the web uses the same-origin /jf proxy (Tailscale serve). Confirm the native app should hit the same proxied HTTPS host plus /jf, or the Jellyfin server directly.

## CORREÇÕES DO REVISOR (prioridade)
- **§1.4 Motion: easing of page fade, hero image, logo, menu, dot width and big-type lines** → These use var(--ease) = cubic-bezier(.2,.8,.2,1), not the CSS keyword `ease`. The rules are: `.page{animation:page-in .45s var(--ease) both}`, `.slide__media img{transition:opacity .8s var(--ease)}`, `.slide__title--logo img{transition:opacity .6s var(--ease)}`, `.menu__panel{animation:pop .22s var(--ease)}`, `.dots button{transition:width .4s var(--ease), background .3s}` and `.big__line>span{animation:line-up .8s var(--ease) both}`. Only the poster, upnext and coltile image fades (`transition:opacity .5s`) use the default `ease`, i.e. cubic-bezier(.25,.1,.25,1). Use timingCurve(0.2,0.8,0.2,1) for the first group.
- **§3.4 Avatar 'Press: spring scale'** → `.avatar` has no :active rule. Its only transform is `.avatar:hover{transform:scale(1.08)}` with `transition: transform .25s var(--spring)`. On iOS Safari the hover state usually sticks after a tap, so the avatar grows to 1.08 and stays there. Natively, use a scale of 1.08 or none; there is no shrink-on-press. The menu buttons likewise only have `:hover{background:var(--fill)}` and no :active state.
- **§5.3 Collections: shelf order** → Groups are not sorted. They keep Map insertion order, which is the first time each key appears while walking `movies` (DateCreated DESC). So the collection whose member was added most recently comes first. Only the items inside each group are sorted, by ProductionYear ASC, with a missing year counting as 0 and sorting first.
- **§5.6 Collection tile: what the 28deg tint angle means** → In CSS, 0deg points to the top and 90deg to the right, so 28deg runs mostly bottom→top, tilted 28° to the right. It is NOT a bottom-left to top-right corner diagonal (on a 304.2×171.1 tile that would be about 60.6deg). Gradient line length = w·sin28 + h·cos28 = 142.8 + 151.1 = 293.9pt. SwiftUI equivalent: LinearGradient(stops: [rgba(110,9,18,.95) @0, rgba(224,18,28,.55) @0.42, rgba(14,11,12,0) @0.78], startPoint: UnitPoint(x:0.2735, y:1.258), endPoint: UnitPoint(x:0.7265, y:-0.258)). For other tile sizes, recompute from the 28° vector.
- **§7.5 Toast: max-width 'screen − 32'** → The toast is `position:fixed; left:50%; transform:translateX(-50%)` with width auto, so its shrink-to-fit width is limited by the space right of left:50%, which is 195pt on a 390 screen. `max-width: calc(100% - 32px)` = 358 never applies. In practice, toasts wider than about 155pt of text (195 − 2×20 padding) wrap to two lines inside the 999-radius pill. 'Procurando filmes novos no Time Capsule…' and 'Só a conta de administrador pode procurar filmes novos.' wrap this way. Natively, choose deliberately: copy the quirk (max width about 50% of the screen) or use the intended max of screen − 32. Also, the toast-in animation only plays when the toast goes from hidden to shown. If a new toast replaces a visible one, the text swaps with no animation, and the hide timer restarts.
- **§7.7 3D images: '200×200 webp'** → The files are 320×320 px. 200×200 is only the HTML width/height attribute. On screen, CSS sizes them to 110×110pt (`.empty .ico3d{width:clamp(110px,12vw,160px);aspect-ratio:1}`), which overrides the `.ico3d` default of 56×56. Bundle them at 320 (@3x ≈ 330 for 110pt).
- **§7.2 Big type: line box metrics** → Each line is `.big__line{display:block;overflow:hidden;padding-top:.14em;margin-top:-.14em}`. Accented lines use `.big__line--acc{padding-top:.24em;margin-top:-.12em}`. So a normal line adds no extra height: its padding exists only so the clipping window holds the cap height. An accented line adds a net .12em (≈7.3pt at 60.8pt) above itself. The font is `400 var(--fs)/.9 Anton` with uppercase and letter-spacing −.005em. The slide-up clip uses that padded box.
- **§7.2/7.3 Empty and offline states: wrapper** → The empty-library card and the offline card are put straight into <main> without the `.page` wrapper. So there is no 0.45s page fade-in and no footer. The top bar (avatar) and the tab bar stay visible, and the bottom padding 74 + safe-bottom still applies. Only the big-type line-up animation and the 3D float animation run.
- **§1.9 Progress fill shape** → The fill has rounded ends too: `.progress>span{border-radius:inherit}`, so it is a capsule with radius 999, not a square-ended bar clipped only by the track. Its width is `pct.toFixed(1)%`.
- **§5.5 / §4.3c Resume item with no RunTimeTicks** → Missing edge case. If resumeSec > 0 but RunTimeTicks is 0 or missing, the item still appears in Continue assistindo and the hero still shows 'Continuar'. pct is 0, so no progress bar renders: the upnext bar shows only the 15pt play icon, and the hero resume line shows only the text. leftSec = max(0, 0 − resume) = 0, so the copy reads 'Faltam 0min', with the accessibility label 'Continuar {Name}, faltam 0min'.
- **§4.6 Autoplay timer reset rule** → `restart()` runs only when the index computed during scroll (`Math.round(scrollLeft/clientWidth)`) differs from the current one. So tapping the dot that is already active, or swiping partway and snapping back, does NOT reset the 8s timer. During the smooth wrap from the last slide back to 0, every intermediate index fires set() and restart(), so the active dot jumps through each dot on the way back. The dot fill restarts because the ::after pseudo-element is regenerated when aria-current flips, not because of the inline `style.animation` reset, which targets the button. The fill uses `both`, so if autoplay is blocked (page hidden or player open) the active dot stays fully filled until the next change.
- **§6 Tab bar press feedback** → `.tabbar a:active{transform:scale(.94)}` has no transform transition (only `background .25s, color .25s`), so the scale snaps instantly with no animation. By comparison, the poster press (.97) animates over .35s var(--ease), the upnext art (.98) over .35s var(--ease), and roundbtn (.9) and circbtn (.9) over .25s var(--spring). `.btn` (.97) animates over .2s var(--ease).
- **§3.2 Top bar solid-state transition** → Only background-color, box-shadow (`.3s`) and the scrim opacity (`.3s`) transition. backdrop-filter `saturate(1.8) blur(22px)` is not in the transition list, so the blur switches on instantly when scrollY passes 40. To match exactly, snap the material in and cross-fade only the tint (#0E0B0C @ .78), the 1pt hairline and the scrim.
- **§3.5 Avatar menu closing and refresh details** → (a) The outside-tap close fires only when the tapped element has none of the data-play/data-fav/data-action/data-cast/data-search/data-scroll attributes. Tapping the hero 'Assistir' or '+' while the menu is open leaves the menu open, and only the refresh action closes it explicitly. (b) After a successful refresh, the 9000 ms timeout clears the cache and re-runs the CURRENT route, not necessarily Home. (c) The admin-only failure toast fires on ANY error, including the server being offline. On a 401, logout(true) first shows 'Sua sessão expirou. Entre de novo.' and the admin toast then replaces it.
- **§3.3 Brand tap on Home** → Missing behavior. The brand is `href="#/"`. On Home the hash does not change, so hashchange never fires: nothing happens, with no scroll-to-top and no re-render. Tapping the footer brand on Home does the same (nothing).
- **§4.3 Hero height on other devices / in Safari** → Treat 577.2 as the result of the formula, not a constant: height = min(0.8 × screen height, 1.48 × width). In standalone/black-translucent mode, svh = full screen height. On iPhone SE (375×667): min(533.6, 555) = 533.6, so the height term wins. In regular Safari with toolbars, 80svh is about 530 on a 390×844 phone. Native should use min(0.8·UIScreen height, 1.48·width).
- **§10 App icon: which icon the iPhone currently shows** → index.html declares `<link rel="apple-touch-icon" href="img/apple-touch-icon.png?v=2">`. iOS 'Add to Home Screen' uses that file, which is the broken, cropped 180px export. So the web app on the user's iPhone currently shows the zoomed-in corner of the 'O', not the ringed icon. Only Android and desktop installs use icone-512 or the maskable icon from the manifest. The intended design, matching icone-512.png (red #E0121C, three darker concentric arcs rising from below the bottom center, wordmark in #EEF0F8), should be the native AppIcon. Re-exporting apple-touch-icon.png from icone-512 would make the PWA match as well. The favicon is icon.svg: a flat rounded rect (rx 112) with no rings.
- **§5.7 Footer layout at 390pt** → With `flex-wrap:wrap; justify-content:space-between`, the info text (13px, about 380pt for 'Filmes guardados no Time Capsule · Servidor Jellyfin neste PC') cannot share the row with the brand. It wraps to its own line, which starts at the left edge (left aligned, 10pt row gap) and can itself wrap to two lines inside the 350pt content width. Its color is #A99EA1 with line-height 1.45.
## ATUALIZAÇÃO 2026-12-02: prateleiras e coleções (prioridade máxima; substitui §5.3 "Genre rows" e "Collections")

The website changed (live app.js v=21). The native app must match it exactly.

**Shelf order:**
1. Continue assistindo
2. Minha lista
3. Coleções
4. Adicionados recentemente
5. One "Saga {name}" row per collection with **4 or more** movies, in `collectionsOf` order. Items are in ProductionYear ASC order, poster cards, chevron → collection grid `#/colecao/{key}`.
6. Genre rows (max **5**)

**sagaName(title)**, applied to the trimmed title:
1. Split on the first `\s*:\s+`. If that changed the title and the part before it has **4 or fewer words**, return that part. Example: "Homem-Aranha: Através…" → "Homem-Aranha".
2. Otherwise split on the first ` - `, ` – ` or ` — ` (spaces required). If that changed the title and the part before it has **3 or fewer words**, return that part. Example: "Jogos Vorazes - A Esperança - O Final" → "Jogos Vorazes". "Harry Potter e as Relíquias da Morte - Parte 1" is not cut here (7 words).
3. Otherwise, if the first word contains an inner hyphen (`\S-\S`) and there is more than one word, return the first word. Example: "Homem-Aranha no Aranhaverso" → "Homem-Aranha".
4. Otherwise return the first 2 words, or "" if there are fewer than 2.

**collectionsOf(movies):**
- Group by norm(sagaName), lowercased and accent-stripped. The display name is the first-seen sagaName.
- Keep groups with more than 1 movie.
- Sort items by ProductionYear ASC.
- Current library result: Homem-Aranha (2), Harry Potter (8), Jogos Vorazes (2).

**collapseSagas(list, cols):** walk `list` in order.
- A movie not in any saga is kept.
- For the first movie of a saga, emit ONE representative and skip that saga's later movies. The representative is chosen among the saga's movies that are also in `list`, in saga order:
  - the first with a resume position (resumeSec > 0);
  - else the first not Played;
  - else the first.

**Adicionados recentemente** = `collapseSagas(movies sorted DateCreated DESC, cols).slice(0, 20)`.

**Genre rows:** iterate `genresOf(movies)` (count DESC, then name localeCompare). For each genre, take `items = collapseSagas(genre.items, cols)` and skip it when any of these holds:
- items.count < 3;
- items.count == recent.count and recent.count > 2 (a row identical in size to "Adicionados");
- its Jaccard overlap on Ids is ≥ 0.6 with any already-shown row. "Adicionados" counts as shown from the start.

Stop at 5 genre rows.

## ATUALIZAÇÃO 2026-12-02 (2): adições do web

Fonte: o web publicado (`app.js`, `styles.css`, `index.html` em produção, 2026-12-02) e as notas "Para o app de iPhone" do `MUDANCAS.md`. **Sem redesenho:** nenhum token novo de cor, tipografia ou espaçamento. Tudo reutiliza o que já existe (`--breu`, gelo `#EEF0F8`, vermelho da marca, fonte do sistema; Anton só no login, nas coleções e no Sortear). Nada de ícone de play gigante. Esta seção vale sobre as anteriores quando houver conflito. As telas que não são a Início estão em `telas.md` (mesma data, mesmo título) e o player em `player.md`.

### H0. O que é só do PC (NÃO se aplica ao iPhone)
- Atalhos de teclado (espaço/K, J/L, setas, F, M, P, Esc, Z/Ctrl+Z para desfazer).
- Toda regra `:hover` (fica dentro de `@media (hover: hover)` no web). No iPhone só existem os estados de pressionar.
- As setas do carrossel aparecendo com foco do teclado (`:focus-within`).
- A contagem de 10 s do cartão "Próximo" (no toque a pessoa escolhe em "Assistir agora").
- O " · termina às HH:MM" ao lado de "Faltam …" na página do filme (só acima de 560 px; `.dhero__endat` some no celular).
- Volume pelas setas e o toast "Volume N%" (no iPhone o volume é só o do aparelho).
- Toast com ação durando 8 s (no toque são 6 s).
- Foco do teclado voltando para o botão de origem depois de "Desfazer" (no iPhone vale só a parte de acessibilidade, ver H2).

### H1. Render no mesmo lugar (sem piscar)
- Quando a mesma tela é redesenhada (fechar o player, marcar como visto, desfazer, atualização silenciosa), **não** mostrar o esqueleto e **não** repetir o fade de 0,45 s da página (`.page--still`).
- Cada fileira horizontal guarda e restaura a posição de rolagem (chave = id da fileira ou o título), o carrossel fica no mesmo slide e o foco (VoiceOver) fica no mesmo botão.
- No nativo: as views já ficam vivas; o que importa é (a) `LibraryStore.refresh()` manter o conteúdo (já faz), (b) nenhuma `ScrollView` horizontal ganhar `.id(...)` novo a cada revisão (isso zera a rolagem) e (c) `.otaPageFadeIn()` não rodar de novo numa recarga da mesma página.
- Página do filme: durante o redesenho, manter a linha da saga, a fileira da saga, "Você também pode gostar" e a sinopse aberta ("menos") até chegarem os dados novos, para a página não encolher. Uma carga mais nova descarta a resposta de uma mais velha (`detailSeq` no web; no nativo, `.task(id:)` + `Task.isCancelled`).

### H2. Toast com ação ("Desfazer")
- Assinatura web: `toast(msg, ms, {fn, label, id})`. O texto é texto puro; o botão é de verdade: rótulo `"Desfazer"` (padrão), peso **700**, mesma cor gelo e mesmo tamanho (15) do texto, `gap 14` entre texto e botão, na mesma linha. Área de toque invisível do botão: inset −12 −10 (≈ 44 pt de altura).
- Duração: toast com ação = **6000 ms no toque**. Sem ação continua 3600 ms (padrão) e "Adicionado à Minha lista" 2200 ms.
- **Pausa:** com o dedo em cima do toast, o tempo para; ao soltar recomeça com `max(2500, duração/2)` ms. (No web: pointerenter/focusin seguram, pointerleave/focusout reiniciam.) Com o VoiceOver focado no toast, o tempo também para.
- **Saída:** começa 250 ms antes do fim: fade para opacidade 0 com 6 pt para cima, 0,25 s `otaEase`. Com Reduzir Movimento, some na hora.
- **Largura (substitui a "peculiaridade de 195 px" das correções de home.md §7.5 e telas.md §8):** o web agora usa `.toast { width: max-content; display:flex; align-items:center; gap:14px; text-align:center }` com `max-width: calc(100% - 32px)`. Ou seja: o toast cresce até caber numa linha e só quebra quando passa de **tela − 32** (358 pt num iPhone de 390). No nativo: `ToastOverlay.narrowLikeWeb = false`.
- Ao tocar "Desfazer": o toast some na hora (sem a saída), a ação roda e, se a página foi redesenhada, o foco de acessibilidade volta para o botão que gerou o aviso (olho, ＋, "Tirar de Continue assistindo"; senão o botão de tocar do filme).
- Um toast novo substitui o atual (sem fila). Um toast sem ação que chega por cima de um com ação descarta a ação.
- O toast com ação precisa receber toques (hoje o `ToastOverlay` tem `allowsHitTesting(false)` no RootView): só a pílula recebe toques; o resto da tela continua passando os toques adiante.
- Textos novos (exatos):
  - "Marcado como visto" · "Marcado como não visto" (com Desfazer)
  - "Removido de Continue assistindo" (com Desfazer)
  - "Removido da Minha lista" (**agora com Desfazer e 6000 ms**; o Desfazer liga o favorito de novo e mostra "Adicionado à Minha lista")
  - "Não consegui atualizar." (falha de visto / tirar de Continue / desfazer; em 401 não aparece, vai para o login)
  - "Feche o filme antes." (o filme está tocando: no nativo, só possível com o player em Imagem em imagem)
  - "Pare a transmissão antes." (só existe com Chromecast; **não se aplica ao iPhone**, que usa AirPlay dentro do player)
  - "Não consegui ativar a imagem em imagem." (player)

### H3. Estados de pressionar e toque longo
- `.coltile:active` scale .97 · `.person:active .person__photo` scale .95 · `.linkbtn:active` e `.upnext__text:active` opacidade .7 (os outros, como pôster .97, `.btn` .97, `.pill` .95, `.roundbtn` .9, continuam como estão).
- Botões de texto (`.linkbtn`: "Do começo", "mais", "Limpar", "Ver créditos", nome da saga…) ganham área de toque invisível inset −8 −6 (≈ 44 pt), sem mudar o desenho. No nativo: `.contentShape(Rectangle().inset(by: -8))` ou padding + `contentShape`.
- **Sem menu de toque longo** em pôster, bloco de coleção, bloco de gênero, Continue assistindo, slides do destaque e pessoas (`-webkit-touch-callout:none`). No nativo: não pôr `.contextMenu` nem prévia de link nesses elementos.

### H4. Atualização silenciosa (volta do segundo plano)
- Gatilho web: `visibilitychange` para visível. Nativo: `scenePhase` indo para `.active`.
- Só roda se **todas** valem: logado; lista já carregada; player fechado (e sem transmissão); tela atual é **Início, Minha lista ou Todos os filmes** (raiz da aba Início, raiz da aba Minha lista, ou a grade `.todos` no topo da pilha); nenhum menu aberto (avatar, faixas); nenhum toast **com ação** na tela; campo de busca sem foco; e a lista foi carregada há **mais de 5 min** (`SILENT_MS = 5*60*1000`, contado a partir da última carga bem-sucedida).
- Busca `/Items` de novo em segundo plano, sem esqueleto. Calcula a assinatura `Id:Played(0/1):PlaybackPositionTicks:IsFavorite(0/1)` de cada filme, juntadas com `|`. Se for igual à atual, só atualiza a hora da carga e não redesenha. Se mudou, troca a lista e redesenha a tela no lugar (H1), mas só se as condições ainda valem e a tela ainda é a mesma.
- Erro: fica com o que já tinha, sem toast.

### H5. Tocar na aba em que você já está
- Na raiz da aba: rola até o topo (**sem animação com Reduzir Movimento**; hoje o nativo sempre anima com `otaEase(0.5)`).
- Em **Buscar**, se a página já está no topo (rolagem < 10 pt), em vez de rolar **foca o campo de busca** (abre o teclado).
- Fora da raiz (Detalhe/Grade empilhados), tocar na aba volta para a raiz (já é assim).

### H6. Convidada (sem administrador)
- Com `isAdmin === false`: esconder "Procurar filmes novos" no menu do avatar e o botão "Procurar filmes novos" do cartão de biblioteca vazia ("Sessão em breve"). O texto do cartão continua.
- Com `isAdmin` **desconhecido** (sessão antiga, sem o dado salvo), manter o comportamento de hoje (mostrar). No nativo isso exige guardar `isAdmin` como opcional (hoje `UserDefaults.bool` devolve `false` quando a chave não existe).

### H7. Memória por pessoa
- Ao sair **e** ao entrar, limpar tudo o que fica em memória: escolhas de faixa por filme (`selections`), a última busca (texto do campo), o filme aberto.
- Tudo o que fica salvo no aparelho por pessoa usa uma chave com o `userId` (tabela H9).

### H8. API (Jellyfin) nova
| Ação | Chamada principal | Alternativa (em 404/405) |
|---|---|---|
| Marcar como visto | `POST /UserPlayedItems/{id}?userId={uid}` | `POST /Users/{uid}/PlayedItems/{id}` |
| Marcar como não visto | `DELETE /UserPlayedItems/{id}?userId={uid}` | `DELETE /Users/{uid}/PlayedItems/{id}` |
| Tirar de Continue assistindo | `POST /UserItems/{id}/UserData?userId={uid}` com corpo `{"PlaybackPositionTicks":0}` | `POST /Users/{uid}/Items/{id}/UserData` (mesmo corpo) |
| Desfazer | o mesmo `POST …/UserData`, com o retrato salvo antes da ação | idem |
| Similares | `GET /Items/{id}/Similar?userId={uid}&limit=12&Fields=Genres,RunTimeTicks` | sem alternativa; em erro, lista vazia |

- **Retrato para desfazer "visto"** (`snapUD`): `{Played: bool, PlaybackPositionTicks: n (0 se nulo), PlayCount: n (0 se nulo)}` e `LastPlayedDate` **só se** existir. O modelo nativo precisa ganhar `PlayCount` em `UserItemData`. O corpo vai com as chaves em PascalCase.
- **Retrato para desfazer "Tirar de Continue"**: só `{PlaybackPositionTicks: <valor antigo>}`.
- **Desfazer de "Removido da Minha lista"**: chama de novo o favorito (`POST /UserFavoriteItems/{id}`), que mostra "Adicionado à Minha lista".
- As respostas de visto/UserData trazem um `UserItemDataDto`. Se vier vazio ou sem objeto, aplicar localmente o valor esperado: visto → `{Played: on, PlaybackPositionTicks: 0}`; tirar de Continue → `{PlaybackPositionTicks: 0}`; desfazer → o próprio retrato.
- Depois de aplicar: atualizar o filme na lista em cache **e** o filme aberto no Detalhe, repintar todo botão de visto desse filme e redesenhar a tela atual no lugar (H1). As prateleiras (Continue assistindo, tiques de visto, coleções) se recalculam.
- **Otimista:** o olho troca na hora; em erro volta ao estado anterior e mostra "Não consegui atualizar." (401 continua indo para o login, sem esse toast).
- **Nunca mexer num filme que está tocando:** se o filme está aberto no player, recusar com "Feche o filme antes." (no web também "Pare a transmissão antes." com Chromecast; não se aplica).
- `LastPlayedDate` não volta a nulo depois de desfazer (nem o Jellyfin nem o mock aceitam). Sem efeito visível.
- A configuração de usuário do Jellyfin **nunca** é escrita. Preferências de faixa ficam só no aparelho.

### H9. Armazenamento local (por aparelho; no nativo, `UserDefaults` com as mesmas chaves)
| Chave | Conteúdo |
|---|---|
| `cine.todos` | `{sort: "az" \| "recent", unseen: bool}`. Não é por pessoa. Valor inválido → `az` / `false`. |
| `cine.recent.<userId>` | até 6 buscas (strings), a mais nova primeiro, sem repetir (comparação ignora maiúsculas e acentos; a nova substitui a antiga) |
| `cine.sel.<userId>` | faixas escolhidas por filme: `{<itemId>: {audio: {index, lang} \| null, sub: {index, lang} \| null}}`, até 50 filmes; regravar um filme o move para o fim; passando de 50 sai o mais antigo |
| `cine.tracks.<userId>` | `{audioLang, subLang, subOn}`. Legenda forçada ("só falas estrangeiras") não conta como ligada: `subOn = false`, `subLang = null` |
| `cine.leftmode` | `"left"` (padrão) ou `"end"`: o player mostra o tempo restante ou "termina às" |
| `cine.vol` | volume do player (só PC; **não se aplica**) |

### H10. Início: "Próximo filme" em Continue assistindo
- Para cada saga de `collectionsOf(movies)` (ordem da saga = ano de lançamento crescente):
  1. Se algum filme da saga está em andamento (`resumeSec > 0`), pular a saga.
  2. `seen` = filmes da saga com `Played` e `LastPlayedDate` nos últimos **30 dias** (`Date.now() - playedAt <= 30 * 864e5`). Sem nenhum, pular.
  3. `last` = o de `LastPlayedDate` mais recente; `nx` = o filme seguinte a `last` na ordem da saga.
  4. Se `nx` existe, não foi visto e não está em andamento, adicionar `{m: nx, at: playedAt(last), saga: c.name}`.
- A fileira = itens em andamento (`at` = o próprio `LastPlayedDate`) + os "próximos", tudo ordenado por `at` decrescente (ordenação estável).
- O cartão do próximo (`upNextItem(m, {next: saga})`): a mesma arte 16:9 (Thumb 720, senão wide 720); **sem** a barra de progresso e **sem** o glifo de play (a faixa de baixo some inteira); a linha de baixo troca "Faltam …" por **"Próximo filme"**; acessibilidade `"Assistir {Name}, próximo filme de {saga}"`. Tocar na arte toca do começo (não tem ponto salvo); tocar no texto abre o Detalhe.
- O resto da Início (carrossel, ordem das fileiras, `collapseSagas`, `overlap`, fileiras de saga) não mudou.

### H11. Acabamentos visuais que valem para todas as telas
- **Esqueletos com o formato da tela** (detalhes em `telas.md` T7): `.skel--home` (o de hoje), `.skel--grid`, `.skel--detail` e `.skel--shelf` (no lugar de "Você também pode gostar").
- **Imagem quebrada** (a URL existe mas a imagem falhou): pôster mostra o nome do filme no lugar (`.poster__fallback`: 700 15/1.25, centralizado, padding 12, sobre o degradê do cartão); foto de pessoa mostra as iniciais; logo do título (destaque e Detalhe) volta para o título em texto. Cartões 16:9 (coleção, gênero, continuar) ficam só com o próprio nome e o degradê. Hoje o nativo só faz isso quando a URL é nil; o `RemoteImage` precisa avisar a falha (por exemplo um `onFailure`/estado `failed`).
- **Texto:** `text-wrap: pretty` em sinopses e textos de estado vazio, `balance` em `.nores__title` (no nativo, iOS 17: deixar o sistema quebrar; se possível evitar uma palavra sozinha na última linha). Nomes de pessoas com no máximo **2 linhas**. Hífens dentro de palavras viram hífen que não quebra (U+2011) **só na exibição** (`nobrName`: `(\S)-(?=\S)` → `$1\u{2011}`), em títulos de Continue assistindo e nomes da grade; acessibilidade e busca usam o nome cru.
- **Rodapé no celular (até 560 px, ou seja, sempre no iPhone):** uma linha só, `nowrap`, gap 12, `margin-top` 40 (não 56); a marca sem o rótulo "CINE" (só o logo OTA de 26 pt); o texto vira só **"Filmes guardados no Time Capsule"** (" · Servidor Jellyfin neste PC" some), com reticências se não couber. Isso substitui a correção de home.md §5.7 (o texto não quebra mais em linha própria).
- **Barra de transmissão:** no web o rodapé da página fica acima da barra da TV. No iPhone não existe barra de transmissão (AirPlay fica dentro do player): **não se aplica**.
