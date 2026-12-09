# Spec: telas

> Gerado lendo referencia-web (snapshot do site). A seção 'CORREÇÕES DO REVISOR' no final TEM PRIORIDADE sobre o texto acima quando houver conflito.

# OTA Cine: spec for the screens other than Home and Player (iPhone, 390x844)

## 0. Overview and global tokens

The app is a single page with hash routing. One `<main>` is re-rendered for each route. A fixed top bar and a floating glass tab bar sit over every authenticated screen. The Detail screen is a full scrolling page at `#/filme/{id}`. It is **not** a modal or sheet.

### 0.1 Colors (`:root`)
| token | value | use |
|---|---|---|
| --vermelho | #E0121C | accent, avatar, active tab, fav-on, progress fill |
| --vermelho-2 | #C80E17 | board ring |
| --vermelho-3 | #B00B13 | board ring |
| --vinho | #6E0912 | login ring, castbar art placeholder |
| --laranja | #FF6A13 | cast "live" color, castbar device label, login ring |
| --gelo | #EEF0F8 | main text, white buttons |
| --breu | #0E0B0C | page background, dark buttons |
| --breu-2 | #191315 | image placeholders, shimmer base |
| --breu-3 | #261D20 | placeholders, shimmer highlight, genre tile bg |
| --cinza | #A99EA1 | secondary text |
| --linha | rgba(238,240,248,.12) | hairlines/borders |
| --fill | rgba(238,240,248,.14) | pills, search box, icon circle |
| --fill-2 | rgba(238,240,248,.22) | focused search box |

The body background is #0E0B0C and the text color is #EEF0F8. `color-scheme: dark`. The status bar is `black-translucent`, so content draws under it.

### 0.2 Fonts
- `--f-ui`: -apple-system, i.e. **SF Pro Text**. Body is `400 16px/1.45`.
- `--f-title`: -apple-system, i.e. **SF Pro Display**. Used for headings.
- `--f-display`: **"Anton"** (Google Fonts, 400 only). Used for giant uppercase brand type.
- `--f-mono`: **"DM Mono"** 400/500. Used for login field labels and castbar times. `.mono` = 13px (.8125rem), letter-spacing .02em, tabular numbers.
- Schibsted Grotesk is loaded but only appears as a fallback. On iOS, SF is always used.

### 0.3 Layout tokens at 390px
- `--gutter` = clamp(20px, 4vw, 60px) → **20px**
- `--gap` = clamp(10px, 1.1vw, 18px) → **10px**
- `--pw` (poster width in rows, mobile) = clamp(112px, 30vw, 170px) → **117px**
- `--ww` (wide card) = min(78vw, 360px) → 304px
- `--r` = **12px** (standard corner radius)
- `--tabbar` = 74px
- Easing `--ease` = cubic-bezier(.2,.8,.2,1). Use SwiftUI `.timingCurve(0.2,0.8,0.2,1,duration:)`.
- Spring `--spring` = cubic-bezier(.34,1.56,.64,1), which overshoots. Use `.timingCurve(0.34,1.56,0.64,1,duration:)` or `.spring(response≈0.35, dampingFraction≈0.6)`.

### 0.4 Surfaces

**`.glass`** (used by the tab bar, castbar and login form):
```
backdrop-filter: blur(18px) saturate(1.7);
background-image: linear-gradient(180deg, rgba(255,255,255,.12), rgba(255,255,255,0) 60%);
box-shadow: inset 0 1px 0 rgba(255,255,255,.32),   /* top highlight line */
            inset 0 0 0 1px rgba(255,255,255,.1),   /* hairline stroke */
            0 10px 30px rgba(0,0,0,.35);            /* drop shadow */
```
The JS "liquid glass" refraction (SVG displacement filter) only runs in desktop Chrome. On iPhone Safari it is skipped, so the frosted CSS above is the reference look. In SwiftUI this maps to `.ultraThinMaterial` plus a tint color, a top-down white 12%→0 gradient, a 1px inner stroke at white 10%, a top inner highlight at white 32%, and a shadow (black 35%, radius 30, y 10).

**`.board`** (brand red panel, used by Login, the empty/offline cards and the Search "surprise" card):
```
background: radial-gradient(circle at 50% 128%, #B00B13 0 24%, #C80E17 24% 37%, #D3101A 37% 50%, transparent 50%), #E0121C;
```
These are hard-edged concentric rings (no blending), centered horizontally and 128% down from the top of the box, over flat #E0121C. Ring radii are 24/37/50% of the gradient's "farthest-corner" radius.

### 0.5 Stroke icon style
All UI icons use a 24x24 viewBox with `fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round`, unless noted otherwise. SVG path data:
- back: `M15 5l-7 7 7 7`
- chev (right): `M9 5l7 7-7 7`
- play (**filled**, `.i-fill`): `M8 5.5v13a1 1 0 0 0 1.5.86l10.6-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z`
- plus: `M12 5v14M5 12h14`
- check: `M5 12.5l4.5 4.5L19 7.5`
- cast: `M2 16.5a5.5 5.5 0 0 1 5.5 5.5M2 12.5a9.5 9.5 0 0 1 9.5 9.5M2 20.5a1.5 1.5 0 0 1 1.5 1.5M4 8V5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H15`
- restart ("Do começo"): `M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7`
- search: `<circle cx="11" cy="11" r="6.5"/>` + `m20 20-4.2-4.2`
- shuffle: `M3 7h3.5c5 0 6 10 11 10H21M3 17h3.5c2 0 3.2-1.6 4.2-3.5M13.3 10.5C14.3 8.6 15.5 7 17.5 7H21M18 4l3 3-3 3M18 14l3 3-3 3`
- info (home only): `<circle cx="12" cy="12" r="8.5"/>` + `M12 11v5.5M12 7.6v.1`
- tab Início (home): `M4 10.4 12 4l8 6.4V19a1.5 1.5 0 0 1-1.5 1.5H15v-6H9v6H5.5A1.5 1.5 0 0 1 4 19z`
- tab Buscar: the search icon above
- tab Minha lista (bookmark): `M6.5 3.5h11a1 1 0 0 1 1 1v16l-6.5-4.2-6.5 4.2v-16a1 1 0 0 1 1-1z`
- castbar back 10 s: `M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5` + text "10" (x12, y15.5, centered, 700 6.4px, filled)
- castbar forward 10 s: `M21 12a9 9 0 1 1-3-6.7L21 8M21 3v5h-5` + text "10"
- castbar pause: `M8 5v14M16 5v14`. Castbar play (filled): `M7 4.5v15l12-7.5z`
- audio/subtitles (speech bubble): `M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z` + `M7 10h4M13 10h4M7 13.5h7`

**OTA logo** (viewBox `30 170 740 460`, aspect 740/460 = 1.6087, default color #E0121C, three filled paths):
1. `fill-rule=evenodd` `M80 330C150 312 250 300 300 305C345 310 365 350 362 410C358 500 300 610 205 618C120 622 60 520 42 420C35 370 45 340 80 330ZM172 445C190 435 225 428 233 440C240 455 222 492 205 495C185 498 165 475 168 455Z`
2. `M360 178H540Q585 178 585 222V262Q585 305 545 308H522V430C522 480 490 497 448 497C405 497 375 478 375 430V308H358Q315 305 315 262V222Q315 178 360 178Z`
3. `fill-rule=evenodd` `M600 318C612 307 640 305 660 315C678 324 685 340 690 355L757 568C767 603 742 621 714 619C692 617 678 605 670 592L652 582C642 574 612 574 600 582L588 597C575 615 555 621 535 619C505 614 488 592 497 567L570 345C577 333 588 325 600 318ZM612 428C622 418 640 420 645 432L653 465C655 474 645 478 630 477L605 476C596 475 594 468 597 460Z`

The logo is sized by height: `height:1em`, so the font-size is the height.

**App icon** (icon.svg, 512x512): a rect with rx 112 filled #E0121C, with the same three paths in #EEF0F8 at `translate(31 39) scale(.56)`. The PNG versions (apple-touch-icon, 192, 512, maskable-512) are in img/. Manifest: background #0E0B0C, theme #E0121C.

### 0.6 Shared components
- **Rating badge** `.rating`: min-width 22, height 22, padding 0 5, radius 5, font `800 12px/1` white, vertical-align -5px. Backgrounds: default #5a5a5a, L #0C9447, 10 #0F7DC2, 12 #F8C411 (text #111), 14 #E67824, 16 #DB2827, 18 #000 with an inset 1.5px #fff ring. The value is `OfficialRating` with the `BR-` prefix removed, uppercased. Accessibility label: "Classificação: Livre" or "Classificação: 14 anos".
- **Meta line** (`metaLine`): `[up to N genres] · year · runtime [· ★ 7,3]` followed by the rating badge after a space. The "·" separators have opacity .55. Runtime format: `1h 05min` (minutes zero-padded) or `48min`. Score is `★ ` + CommunityRating to 1 decimal with a comma ("★ 7,3").
- **Progress bar** `.progress`: height 4, radius 999, track rgba(238,240,248,.32), fill #E0121C. The inline variant is flex 1, min 60px, max 160px. On a poster it is absolute at left/right/bottom 8px.
- **Poster** `.poster`: 2:3, radius 12. Background linear-gradient(160deg, #261D20, #191315). Shadow `0 6px 16px rgba(0,0,0,.35)`, inner 1px stroke rgba(255,255,255,.08). Image is `Primary` at maxWidth 420, object-fit cover, fades in .5s. With no image, the name shows centered (`700 15px/1.25` SF Display, padding 12). On press, scale .97 with a .35s ease. If the movie has resume progress, a progress bar sits at the bottom. Tap goes to `#/filme/{id}`.
- **Image fade-in**: every `img[data-fade]` starts at opacity 0 and gets `.is-in` (opacity 1) on load. Backdrops fade over .8s, logos .6s, posters/tiles .5s, banner .7s, all with --ease. On load **error the img element is removed**, leaving the placeholder background.
- **Buttons**
  - `.btn`: height 50, padding 0 28, radius 12, font `700 17px/1`, gap 8, icon 20px. Press: scale .97 over .2s.
  - `.btn--white`: bg #EEF0F8, text #000.
  - `.btn--dark`: bg #0E0B0C, text #EEF0F8.
  - `.btn--play`: bg #E0121C, text gelo (overridden on the login screen).
  - `.roundbtn`: 50x50 circle, bg rgba(238,240,248,.17) with blur(16px) saturate(1.5), icon 24px at stroke 2.2. Press: scale .9 with a .25s spring.
  - `.linkbtn`: no background, `600 15px`, gelo, padding 6px 0, gap 6, icon 17px.
  - `.textbtn`: `600`, cinza, padding 8 12, radius 999.
  - `.circbtn` (top bar): 40x40 circle, bg rgba(38,29,32,.55) with blur(16px), icon 22px. Press: scale .9 spring.
  - `.iconbtn`: 42x42 transparent circle, icon 22px at stroke 1.8. `--big` is 50x50 with bg gelo and a black icon.

## 1. Navigation and routing

| hash | screen | top bar tab highlighted |
|---|---|---|
| `#/` (or empty) | Home (not in this spec) | Início |
| `#/buscar` | Buscar | Buscar |
| `#/lista` | Minha lista | Minha lista |
| `#/filme/{itemId}` | Detail | none |
| `#/todos` | Grid "Todos os filmes" | none |
| `#/genero/{encodedGenre}` | Grid for a genre | none |
| `#/colecao/{encodedKey}` | Grid for a collection, with a banner | none |
| `#/entrar` or any route without auth | Login | top bar and tab bar hidden |

- Every hash change runs `route()`. A **new** hash scrolls to the top. For the three root tabs (`#/`, `#/buscar`, `#/lista`) the scroll position is remembered and restored (`scrollMem`). Re-entering the same hash keeps the current scroll position.
- **Page transition**: each rendered page root has `.page { animation: page-in .45s var(--ease) both }` with `@keyframes page-in { from { opacity:0 } }`. This is an opacity fade-in only: no slide, no push, no zoom. In SwiftUI, use a plain .opacity transition of about 0.45s with the ease curve and no NavigationStack slide. Alternatively, keep the native push if you want it to feel iOS-like, but the reference is a fade.
- **Back button** (`#topBack`, circbtn with the back chevron) shows only on Detail and Grid routes. It calls `history.back()` if the user has navigated at least once in this session, otherwise it goes to `#/`.
- Tapping a person in the cast row sets the search query to that person's name and goes to `#/buscar`.
- Closing the player clears the movie cache and re-runs `route()`, so the current screen (for example Detail) re-renders with fresh resume data.
- Any API response of 401 while logged in calls `logout(expired=true)`: it clears auth and the cache, shows the toast "Sua sessão expirou. Entre de novo." and goes to `#/entrar`.

### 1.1 Top bar on these screens (mobile)
- Fixed, z 30. A 2-column grid (`1fr auto`) with gap 12. Padding `calc(10px + safe-top) 20px 10px`. The desktop pill nav is hidden.
- A scrim (`::before`) extends 40px below the bar: `linear-gradient(to bottom, rgba(0,0,0,.55), transparent)`.
- **Solid state** when scrollY > 40: bg rgba(14,11,12,.78), backdrop `saturate(1.8) blur(22px)`, bottom hairline `0 1px 0 rgba(238,240,248,.12)`, scrim at opacity 0. Background and shadow transition over .3s.
- **Left side**:
  - On **Detail and Grid**: only the 40px back circbtn. The brand is hidden by `body[data-route=detail|grid] .brand {display:none}`.
  - On **Buscar and Minha lista**: the brand, which is the OTA logo 30px tall (≈48px wide), red, with `drop-shadow(0 2px 8px rgba(0,0,0,.35))`. The "cine" tag next to it is hidden at ≤560px. The brand links to `#/`.
- **Right side** (gap 8):
  - Cast circbtn, only if cast devices are available (see §9).
  - **Avatar**: a 36px circle, bg #E0121C, the first letter of userName uppercased, `700 16px/1` SF Display, gelo. See §7.

### 1.2 Tab bar (floating glass pill, mobile only)
- Fixed, z 35. Centered, `bottom: max(14px, safe-bottom)` (34px on Face ID iPhones). Width `min(380px, 100% - 40px)` = 350px. Padding 5, gap 2, radius 999, bg rgba(34,27,29,.58) plus `.glass`.
- Three items, each flex 1, a vertical stack with gap 2, padding 7 4 6, radius 999:
  - Icon 24px at stroke 1.9.
  - Label `600 11px/1.1`, color rgba(238,240,248,.78).
  - Labels: "Início", "Buscar", "Minha lista".
- **Active** item: text and icon #E0121C, bg rgba(238,240,248,.14), icon stroke 2.3. Press: scale .94. Background and color transition over .25s.
- The tab bar is visible on Detail and Grid too, with no item active. It is hidden on Login.
- `main` has a bottom padding of `74px + safe-bottom`, or 130px when the castbar is showing.

## 2. Movie DETAIL page (`#/filme/{id}`)

### 2.1 Loading
The detail skeleton shows right away (§10). Then the app calls `GET /jf/Items/{id}?userId={userId}`. If that returns 404 or 405, it falls back to `GET /jf/Users/{userId}/Items/{id}`. On any other failure (except 401), the **offline card** (§11.1) replaces the page.

### 2.2 Layout tree, top to bottom
```
.page.page--detail                 (no top padding; the top bar overlays it)
 ├ section.dhero  (display:block; padding-top: min(118vw, 64svh) → 460px)
 │   ├ .dhero__media   absolute top:0, height = 460 + 120 = 580px, full width, bg #191315
 │   │    img backdrop (cover, object-position 50% 22%) + gradient overlay
 │   └ .dhero__info   margin-top -120px; padding 0 20px; centered column; gap 14px; text centered
 │        ├ title (logo image OR text)
 │        ├ meta line
 │        ├ actions row  [ Assistir/Continuar (grows) ] [ ＋/✓ ] [ cast ]
 │        ├ resume row (only if partially watched)
 │        └ overview (text-align left) + "mais"/"menos"
 ├ shelf "Elenco e equipe"         (people, horizontal)
 ├ shelf "Você também pode gostar" (posters, horizontal; filled in asynchronously)
 ├ section.block "Áudio e legendas"
 ├ section.block "Informações"
 └ footer
```

### 2.3 Hero media
- Image: `wide(m,1920)`, which is the first available of:
  - `Backdrop/0?maxWidth=1920&quality=88&tag={BackdropImageTags[0]}`
  - `Thumb?maxWidth=1920…`
  - `Primary?maxWidth=1920…`
- object-fit cover, object-position **50% 22%**. Fades in over .8s with the ease curve.
- **Since 2026-12-09 (web v32/33):** the media box fades out instead of ending in solid breu. It has `mask-image: linear-gradient(to top, transparent 0%, #000 46%)` (50% on desktop), so its bottom shows the **ambient tint** behind it (§2.15). Mobile overlay on top: `linear-gradient(to top, tint@85% 0%, transparent 50%)`.
- With no image, only the #191315 box (masked the same way) shows.
- Parallax: while scrolling, the media box moves down by `min(scrollY, viewport height) × 0.3` (`translate3d`). Off with reduced motion.
- The info block starts at y ≈ 340px, so it overlaps the bottom 120px of the image.

### 2.4 Title
- If an `ImageTags.Logo` exists, show `Logo?maxWidth=820&quality=88&tag=…` as an `<img>`:
  - max-width 80vw (312px), max-height 120px, object-fit contain, anchored center-bottom.
  - `filter: drop-shadow(0 4px 24px rgba(0,0,0,.45))`. Fades in over .6s.
- Otherwise show the text: `800 32px/1.02` SF Display (clamp(2rem,4.4vw,3.6rem) resolves to 2rem), letter-spacing -.02em, balanced wrap, centered.

### 2.5 Meta
- `metaLine(m, {genres:2, score:true})`. Example: `Aventura · Drama · 2021 · 2h 05min · ★ 7,3 [14]`.
- `600 14px`, color rgba(238,240,248,.82), centered, wraps with row gap 4 and column gap 7.

### 2.6 Actions row
Flex, gap 12, full width, margin-top 4.
**Changed 2026-12-09 (web v32/33):** the row is Play, ＋, the feature buttons (Juntos, Nossa lista), then ⋯. The old resume row, the eye button and the cast button are gone from here.
1. `.btn.btn--white.btn--grow`, filling the remaining width. Tap starts playback with the chosen tracks (`data-play`).
   - No resume position: filled play icon (20px) + "**Assistir**".
   - With a resume position (`.btn--resume`), two lines stacked in the 50px button, like Apple TV:
     - "▶ **Continuar**" (play icon 17px).
     - Below it, `600 11px` rgba(0,0,0,.58): a 46×3px progress bar (track rgba(0,0,0,.16), fill #E0121C), gap 7, then "Faltam {runtime}".
   - The home hero uses the same button (`playBtn(m)`).
2. Favorite `.roundbtn`, accessibility label "Minha lista", `aria-pressed` = IsFavorite.
   - Off: plus icon, bg rgba(238,240,248,.17).
   - On: bg #E0121C with the check icon, which pops in with `tick .35s spring` (scale .4 → 1).
   - Tap toggles the favorite (§5.2).
3. The `detailActions` buttons from sessao.js / casa.js (Juntos, Nossa lista).
4. **⋯** `.roundbtn` (three filled dots), label "Mais opções", `aria-expanded`. It opens a glass menu (the `.menu__panel` style, min-width 264px, right-aligned under the button). Rows are 20px icon + label, gap 12. In order:
   - "Assistir do começo" (restart icon), only with a resume position. Plays from 0.
   - "Marcar como visto" / "Marcar como não visto" (eye / eye-with-tick), `aria-pressed` = Played. Toggles with the Desfazer toast.
   - "Tirar de Continue assistindo" (trash icon), only with a resume position.
   - "Transmitir na TV" (cast icon), hidden unless `Cast.available` (§9).
   - Choosing a row closes the menu. Tapping outside or Esc also closes it (Esc returns focus to ⋯).

### 2.7 Resume row
Removed on 2026-12-09: the progress and "Faltam" moved into the Continuar button (§2.6), and "Do começo" / "Tirar de Continue assistindo" moved into ⋯. The "termina às HH:MM" time is now in Informações › Duração, also for a resumed movie (it counts the time left).

### 2.8 Overview
- Container max-width 60ch, **text-align left** on mobile.
- Text: 16px/1.45, rgba(238,240,248,.86), clamped to **3 lines**.
- A toggle button sits below: linkbtn `700 15px`, padding 2px 0, label "**mais**". It is hidden unless the text is actually truncated (checked one frame after render: `scrollHeight > clientHeight + 2`).
- Tapping expands to unlimited lines and changes the label to "**menos**". Tapping again collapses it. There is no animation.
- The whole block is omitted if there is no `Overview`.

### 2.9 Shelf "Elenco e equipe" (people)
- People list: first up to 18 `Type=="Actor"`, then up to 6 with Type Director, Writer or Producer. The shelf is omitted if the list is empty.
- Shelf spacing:
  - Section margin-top 24px.
  - Header padding 0 20, margin-bottom 4.
  - Title `700 20px/1.25` SF Display, letter-spacing -.012em. Not tappable, no chevron.
- Row: horizontal scroll, scrollbar hidden, x snap (mandatory) aligned to start with scroll padding 20. Padding `8px 20px 16px`, gap 10px.
- Each item is **86px** wide, a centered vertical stack with gap 2:
  - **Photo**: circle 86x86, bg #261D20, margin-bottom 6. Image `/jf/Items/{personId}/Images/Primary?maxWidth=260&quality=85&tag={PrimaryImageTag}`, cover, object-position 50% 18%, fades in over .5s. With no image, the initials (first letter of up to 2 words) show centered in `700 22.4px` SF Display, color #A99EA1.
  - **Name**: `600 13px/1.25`.
  - **Role**: `12px/1.25` #A99EA1, clamped to 2 lines. Actors show `p.Role` or "Elenco". Others map Director → "Direção", Writer → "Roteiro", Producer → "Produção", Composer → "Trilha sonora".
- Tap: go to Buscar with the query set to the person's name. Accessibility label: "{Nome}, {papel}. Buscar filmes".

### 2.10 Shelf "Você também pode gostar"
- Loaded after the page renders. A placeholder `#similar` is replaced in place, with no skeleton.
- Request: `GET /jf/Items/{id}/Similar?userId={uid}&limit=12&Fields=Genres,RunTimeTicks`.
- If the result is empty or the call fails, it falls back to the **whole movie list minus the current movie** (the cached `/Items` call).
- The result is ignored if the user has already navigated to another movie.
- Same shelf chrome as above, with no chevron. Items are posters 117px wide (2:3, so ≈175.5px tall) with radius 12 (§0.6). Tap goes to that movie's detail page.

### 2.11 Block "Áudio e legendas"
- `.block`: padding 0 20, margin-top 30px. Title `700 20px/1.25` -.012em, margin-bottom 14.
- `.choices`: a vertical stack with gap 18. Each `.choice` is a stack with gap 8:
  - **Label** `600 13px` #A99EA1: "Áudio" or "Legendas".
  - **Pills**: wrap with gap 8. Each pill is height 40, padding 0 16, radius 999, bg rgba(238,240,248,.14), gelo text, `600 15px`. Selected (`aria-checked=true`): bg #EEF0F8, text #000. Press: scale .95. Background and color transition over .2s.
- The **Áudio** group appears only when there are more than one audio stream. One pill per audio stream, labeled by `trackName`.
- The **Legendas** group appears only when there are text subtitles (`IsTextSubtitleStream !== false`). The first pill is "**Sem legendas**" (value -1), then one per subtitle.
- If neither group applies, show the paragraph "**Uma faixa de áudio, sem legendas.**" in #A99EA1.
- **Track labels** (`trackName`):
  - Language map: por/pt/pt-br → "Português", eng/en → "Inglês", spa/es → "Espanhol", fre/fra → "Francês", jpn → "Japonês". Any other code is shown uppercased. A missing code shows "Desconhecido".
  - Audio label: language + " · " + channels, where channels ≥6 → "5.1", 2 → "estéreo", other n → "{n} canais". Example: "Português · 5.1".
  - Subtitle label: language + " · " + kind, where `IsForced` → "só falas estrangeiras", hearing-impaired (or /sdh|cc/i in Title/DisplayTitle/Path) → "para surdos". Example: "Inglês · para surdos".
- **Default selection** (`getSel`, cached per movie id in memory):
  - Audio: the first Portuguese track with codec aac/mp3; else the first Portuguese track; else the track with IsDefault; else the first track; else `DefaultAudioStreamIndex`.
  - Subtitle: the forced subtitle whose language matches the chosen audio, else -1 (none).
- **Changing audio** (`setAudio`): if the current subtitle is none or a forced track, the subtitle is re-picked as the forced track matching the new audio language, or none.
- Tapping a pill re-renders the group and keeps focus on the tapped pill. The selection is used by Play and Cast.

### 2.12 Block "Informações"
- Same block chrome as above, title "Informações".
- Optional tagline (first `Taglines[0]`): italic 17px, rgba(238,240,248,.8), margin -4px 0 18px.
- Facts list: a grid of `repeat(auto-fill, minmax(min(100%,230px),1fr))` with gap 18 32. At 350px of content width this gives **one column**.
  - Term: `600 13px` #A99EA1, margin-bottom 3.
  - Value: `15px/1.4`.
  - A row is omitted when its value is empty.
- Rows, in order:
  1. **Lançamento**: `PremiereDate` formatted pt-BR as `{d} de {mês por extenso} de {aaaa}` in the UTC timezone (e.g. "5 de março de 2021"). Falls back to ProductionYear.
  2. **Duração**: runtime, e.g. "2h 05min".
  3. **Classificação**: rating badge (margin-right 4) + "Não recomendado para menores de {N} anos" for numeric ratings, or "Livre para todos os públicos" for L, otherwise the raw value.
  4. **Gêneros**: all genres, comma-separated.
  5. **Direção**: up to 4 Director names.
  6. **Roteiro**: up to 4 Writer names.
  7. **Estúdio**: up to 3 `Studios[].Name`.
  8. **Título original**: shown only if it differs from Name.
  9. **Áudio**: unique language labels of the audio streams.
  10. **Legendas**: unique language labels of the subtitles.

### 2.13 Footer (also on Search, List and Grid)
- margin-top 56px. Padding `22px 20px max(28px, safe-bottom)`. Top border 1px rgba(238,240,248,.12). Wrapping row, space-between, gap 10 24. #A99EA1, 13px.
- Left: OTA logo 26px tall in red, plus "CINE" (`700 10.9px`, letter-spacing .18em, uppercase, cinza), gap 7. Tap goes to home.
- Right: "Filmes guardados no Time Capsule · Servidor Jellyfin neste PC".

### 2.14 Closing
There is no modal close and no swipe-down. The user leaves via the top-bar back button (history back) or a tab. Returning to a root tab restores its scroll position.

### 2.15 Ambient tint and the poster transition (added 2026-12-09, web v32/33)
- **Ambient tint**, like Apple TV:
  - The hero image is drawn onto a 40×24 canvas.
  - Each pixel is weighted by `saturation² × value + 0.002`, and the weighted average color is converted to HSL.
  - Keep the hue. Saturation is min(s, 62%), times 0.4 if s < 12%. Lightness is fixed at **14%**.
  - The result goes in `--tint`, a registered `<color>` that transitions over 1.1s. With no image, it falls back to #0E0B0C.
- Where the tint shows:
  - Detail page: tint of the movie's backdrop.
  - Home: tint of the hero slide currently showing; it changes as the carousel moves.
  - Every other screen: breu.
- Ambient layer: absolute at the top of the page, height max(1100px, 150svh). Gradient: tint 0–42%, then 45% tint mixed into breu at 70%, then breu at 100%. The solid top bar also uses tint@78%.
- **Poster → detail transition:** tapping a poster grows it into the detail hero image (View Transition named `ota-art`, .55s, ease `cubic-bezier(.2,.8,.2,1)`, object-fit cover on both snapshots). The rest of the page cross-fades in .4s. Only when coming from a poster tap, never on back. Off with reduced motion. Native equivalent: a zoom/matched-geometry transition from the poster.

## 3. BUSCAR (`#/buscar`)

### 3.1 Data
There is **no server-side search** and **no debounce**. The screen uses the cached full movie list (`/Items` call, §12.2). Filtering is synchronous on every `input` event.
- Normalization: NFD with diacritics stripped, then lowercased.
- Haystack: `Name | OriginalTitle | ProductionYear | all Genres | all People names`.
- Match: substring contains.
- Results keep the library order (DateCreated descending).

While the list loads, the grid skeleton shows (§10). On error, the offline card shows.

### 3.2 Layout
```
.page--search  padding-top: calc(80px + safe-top)
 ├ header.pagehead (padding 0 20, margin 8px 0 20px)
 │    h1 "Buscar"  800 33.6px/1.08 SF Display, letter-spacing -.025em
 ├ .searchbar (flex, gap 14, padding 0 20, margin-bottom 24)
 │    ├ .searchbox (flex 1)
 │    └ linkbtn "Limpar" (only when the field has text)
 ├ #results
 └ footer
```

### 3.3 Search box
- Height 46, padding 0 14, radius 12, bg rgba(238,240,248,.14), gap 8.
- Focused: bg rgba(238,240,248,.22) and a ring `0 0 0 2px #E0121C`. Transitions over .2s.
- Leading search icon 19px, color #A99EA1, stroke 2.3.
- Input: 17px, no border, no native clear button.
  - Placeholder "**Filmes, atores, diretores e gêneros**" in rgba(238,240,248,.45).
  - `type=search`, return key "search", no autocorrect, no spellcheck.
  - Pressing Enter just dismisses the keyboard (blur).
  - It does **not** autofocus on touch devices.
- "**Limpar**" (linkbtn `600 15px` gelo) clears the field, redraws the results and refocuses the field.
- The query is kept in memory (`lastQuery`) across navigation, so returning to Buscar shows it pre-filled. Tapping a cast/crew member on Detail also sets it.

### 3.4 Empty query state
- Subhead "**Navegar por gênero**": margin 0 20 12, `700 20px/1.25` SF Display, -.012em.
- Genre grid: `repeat(auto-fill, minmax(min(44%,250px),1fr))` with gap 12, which gives **2 columns of ≈169px**.
  - Genres are sorted by movie count (descending), then by name.
  - Each `.genretile` is 16:9 (≈95px tall), radius 12, bg #261D20, padding 12 14, with the label at bottom-left in `700 17px/1.2` SF Display.
  - Image: `wide(firstMovieOfGenre, 560)` (Backdrop → Thumb → Primary), cover, fades in over .5s.
  - Overlay: `linear-gradient(to top, rgba(14,11,12,.9), rgba(14,11,12,.15) 70%)`.
  - Press: scale .97. Tap goes to `#/genero/{name}`.
- **"Surprise" card** (`.surprise.board`, red board background):
  - margin 34px 20px 0, padding 22px, radius 22, overflow clipped.
  - A wrapping row with space-between and gap 18. On iPhone the button wraps to its own full-width line.
  - Title "**Sem ideia do que ver?**": Anton `400 30.4px/.95`, uppercase, gelo, margin-bottom 6.
  - Text "**Eu sorteio um filme que você ainda não viu.**" in weight 600.
  - Button `.btn--dark`, width 100%: shuffle icon + "**Sortear um filme**". It picks a random unplayed movie (any movie if all are played) and goes to its detail page.

### 3.5 Results state
- Count line: "{n} resultado" or "{n} resultados", margin 0 20 14, #A99EA1, weight 500.
- **Poster grid** (`.pgrid`, shared with List and Grid): padding 0 20, columns `repeat(auto-fill, minmax(clamp(100px,27vw,190px),1fr))`. That gives **3 columns of ≈110px**, row gap 24, column gap 10. Each cell contains:
  - The poster (§0.6).
  - Name: margin-top 9, `600 14px/1.25`, clamped to 2 lines.
  - Meta: margin-top 2, 13px #A99EA1, "2021 · 2h 05min" (year and runtime only, joined by " · ").

### 3.6 No results
`.nores`: padding 44px 20px, a centered stack with gap 8, #A99EA1, max-width 42ch for text.
- Title: "**Nada encontrado para “{query}”**" (curly quotes) in gelo, `700 20px/1.3` SF Display.
- Body: "**Tente o nome de um ator, de um diretor ou um gênero, como “Aventura”.**"

## 4. Grid pages (`#/todos`, `#/genero/{g}`, `#/colecao/{key}`)
- Shown with the back button and no brand. Padding-top `calc(80px + safe-top)`, except for collections (`page--banner`), which have padding-top 0.
- The data comes from the cached list:
  - **todos**: title "Todos os filmes", sorted with `localeCompare(…,'pt-BR')` by Name.
  - **genero**: title = genre name, the movies that include that genre.
  - **colecao**: movies grouped by their first two words of `Name` (text before any `: - – —`), groups with more than one movie, sorted by year ascending. The key is the normalized name.
- Plain header: h1 `.pagetitle` (800 33.6px/1.08, -.025em) + subtitle `.pagesub` (margin-top 4, #A99EA1, weight 500) reading "{n} filme" or "{n} filmes".
- **Collection banner** instead of the header:
  - Height clamp(300px,46vw,520px) → **300px**, margin-bottom 26, content at the bottom.
  - Image: `wide(lastMovie,1920)`, cover, position 50% 25%, fades in over .7s.
  - Overlays: `linear-gradient(to top, #0E0B0C 0%, rgba(14,11,12,.55) 40%, rgba(14,11,12,.1) 75%)` and `linear-gradient(28deg, rgba(110,9,18,.85), rgba(224,18,28,.25) 45%, transparent 70%)`.
  - Text padding 0 20 6:
    - Kicker "**COLEÇÃO**": `700 12px`, letter-spacing .18em, uppercase, rgba(238,240,248,.85), margin-bottom 6.
    - Title: Anton `400 48px/.9`, uppercase.
    - Subtitle "{n} filmes": weight 600, .85 opacity white.
- Then the `.pgrid` (§3.5) and the footer.
- Empty grid: `.nores` with title "**Nada por aqui**", body "**Esta seção ficou vazia.**" and a `.btn--white` "**Voltar ao início**" (margin-top 14) linking to `#/`.

## 5. MINHA LISTA (`#/lista`)

### 5.1 Screen
- Data: **Jellyfin favorites**, i.e. the cached `/Items` list filtered by `UserData.IsFavorite`, in library order (DateCreated descending).
- Padding-top `calc(80px + safe-top)`. The brand shows in the top bar and the "Minha lista" tab is active.
- Header: h1 "**Minha lista**". The subtitle "{n} filme guardado" or "{n} filmes guardados" shows only if n > 0.
- Content: the `.pgrid` poster grid (3 columns, name + meta), then the footer.
- **Empty state** (`.nores.nores--list`, padding-top 12vh ≈ 101px, centered):
  - `.nores__icon`: 64px circle, bg rgba(238,240,248,.14), gelo plus icon 30px, margin-bottom 6.
  - Title "**Sua lista está vazia**": gelo, `700 20px/1.3`.
  - Body "**Toque no ＋ de um filme para guardar aqui o que você quer ver depois.**" (note: the character is the full-width plus U+FF0B), #A99EA1.
  - `.btn--white` "**Explorar filmes**", margin-top 14, links to `#/`.

### 5.2 Toggle favorite (from the Detail ＋ button or the home hero)
1. **Optimistic**: every button with `data-fav={id}` immediately flips `aria-pressed`.
2. API call:
   - Add: `POST /jf/UserFavoriteItems/{id}?userId={uid}`.
   - Remove: `DELETE /jf/UserFavoriteItems/{id}?userId={uid}`.
   - If that returns 404 or 405, retry the same method on the legacy `/jf/Users/{uid}/FavoriteItems/{id}`.
   - No body.
3. On success:
   - Update the cached `UserData.IsFavorite` (in the list cache and the current detail item).
   - Toast "**Adicionado à Minha lista**" or "**Removido da Minha lista**" (2200ms).
   - If the current route is the list, re-render it.
4. On failure: revert the button state and show the toast "**Não consegui atualizar a Minha lista.**" (3600ms). There is no toast on 401, which logs the user out instead.

## 6. LOGIN (`#/entrar`, or whenever there is no token)

There is no profile picker or "who's watching" screen. Login is a single username/password form against Jellyfin. The top bar and tab bar are hidden.

### 6.1 Layout (mobile, single column)
```
section.login.board   min-height 100vh; padding 72px 20px 48px; 1 column; items centered; gap 40; overflow hidden
 ├ ::before decorative rings
 ├ .login__brand (relative, width fit-content, centered)
 │    ├ h1 OTA logo, gelo colored, height 110px (≈177px wide)
 │    ├ p "CINE" tag
 │    └ img 3D camera (floating)
 └ .login__card (width 350, vertical stack gap 26)
      ├ giant stacked type "EU / PROJETO, / VOCÊ / ASSISTE"
      ├ form.glass
      └ p hint
```

### 6.2 Background
- Red `.board` background (§0.4).
- Decorative circle (`::before`):
  - Width 120vw = 468px, square, radius 50%.
  - right −50vw, top 18% of the section, translateY(−50%). On an 844pt-tall section its center is at about (351, 152) with a radius of 234, partly off-screen at the top right.
  - Three concentric inset rings drawn with box-shadow (outermost first): 0–14px **#FF6A13**, 14–28px **#6E0912**, 28–42px **#C80E17**. The inside of the circle is transparent.
  - Opacity .9, behind the content.

### 6.3 Brand block
- Logo `font-size: clamp(110px,19vw,290px)` → 110px tall, color #EEF0F8.
- Tag "cine": margin 6px 0 0 .3em, `DM Mono 500 14.4px/1`, letter-spacing .3em, uppercase, gelo.
- 3D icon `img/3d/camera.webp`:
  - Absolute, right −18%, top −38% of the brand block, 104x104.
  - `drop-shadow(0 10px 18px rgba(0,0,0,.35))`.
  - Animation `float 6s ease-in-out infinite`: at 50%, `translateY(-14px) rotate(4deg)`.

### 6.4 Giant type (`bigType`)
- Text "Eu projeto, você assiste" with max 9 characters per line produces 4 lines: `EU` / `PROJETO,` / `VOCÊ` / `ASSISTE`.
- Anton `400`, `font-size = min(84vw / (cols*.5), 74px)` with cols = 8, which gives **74px**. Line-height .9, letter-spacing −.005em, uppercase, gelo.
- **The last line is "hot"**: on a board background it is colored #0E0B0C (black). On non-board backgrounds, hot is #E0121C.
- Each line is masked (overflow hidden, padding-top .14em, margin-top −.14em). Lines after the first that contain an accented capital (ÁÀÂÃÉÊÍÓÔÕÚ) get extra top room: padding-top .24em, margin-top −.12em. Here that is "VOCÊ".
- **Entrance**: each line's inner span slides up from `translateY(108%)` to 0 over .8s with the ease curve. The delay is `i*85ms + 60ms` (60, 145, 230, 315 ms).

**General `bigType` algorithm** (also used for the error cards):
1. Uppercase the text and collapse whitespace.
2. Split on " - ", " – " or " — " into forced breaks.
3. Greedily pack words into lines of at most `max` characters.
4. `cols` = max(4, longest line length).
5. The last line is hot only if there is more than one line.

### 6.5 Form
- `.glass` with bg rgba(14,11,12,.5), radius 28, padding 26, a vertical stack with gap 12, left-aligned.
- Labels "USUÁRIO" and "SENHA": DM Mono 11.5px, letter-spacing .16em, uppercase, gelo, margin `2px 0 -4px 18px`.
- Inputs:
  - Height 52, padding 0 18, radius 999 (capsule), bg rgba(14,11,12,.55), border 1.5px rgba(238,240,248,.18), 16px text.
  - Focused: border becomes #EEF0F8, no outline.
  - Username: autocomplete username, no autocapitalize, autofocused on render.
  - Password: secure field, autocomplete current-password.
- Error line: color #FFD9C7, `600 14.4px`, min-height 1.4em (space is always reserved), announced as an alert.
- Submit button: height 50, `700 17px`, width 100%, margin-top 8, capsule, **bg #EEF0F8, text #0E0B0C**. Label "**Entrar**". While the request runs it is disabled with the label "**Entrando…**".
- Hint below the form: "**Use o mesmo usuário e senha que você criou no Jellyfin.**" in gelo 14px at opacity .85.

### 6.6 Behavior
- `POST /jf/Users/AuthenticateByName` with body `{"Username": "<trimmed>", "Pw": "<password>"}` and Content-Type application/json.
- On success, store auth as `{token: AccessToken, userId: User.Id, userName: User.Name, isAdmin: User.Policy.IsAdministrator}` (localStorage `cine.auth`), then go to `#/`.
- Errors:
  - 400 or 401 → "**Usuário ou senha incorretos.**"
  - Anything else → "**O Jellyfin não respondeu. Confira se ele está aberto neste PC.**"
  - In both cases the button is re-enabled with the label "Entrar".

## 7. Profile / avatar menu
- Trigger: the 36px red avatar circle with the initial. Accessibility label "Conta de {userName}".
- Panel:
  - Absolute, right-aligned, 10px below the avatar. min-width 230, z 40.
  - bg rgba(30,23,25,.92), border 1px rgba(238,240,248,.12), radius 16, backdrop `blur(24px) saturate(1.6)`, padding 6, shadow `0 22px 60px rgba(0,0,0,.55)`.
  - Enters with `pop .22s ease`, from opacity 0, scale .96 and translateY(−4px). There is no exit animation.
- Contents:
  1. "**Conectado como {userName}**": #A99EA1, 13px, margin 8px 14px.
  2. Button "**Procurar filmes novos**".
  3. Button "**Sair**".
  - Buttons are full width, left-aligned, padding 11 14, radius 10, 15px. The pressed/hover background is rgba(238,240,248,.14).
- Tapping outside any menu closes it.
- **Procurar filmes novos**: closes the menu, then `POST /jf/Library/Refresh`.
  - Success: toast "**Procurando filmes novos no Time Capsule…**", then after 9000ms clear the cache and re-render the current route.
  - Failure (non-admin): toast "**Só a conta de administrador pode procurar filmes novos.**"
- **Sair**: `POST /jf/Sessions/Logout` (fire-and-forget), clear auth and the cache, go to Login. There is no confirmation dialog.

## 8. Toasts
- One global toast that replaces any current one. There is no queue.
- Position: fixed, centered horizontally, top `calc(70px + safe-top)`, z 80.
- Style: bg rgba(30,23,25,.9), backdrop blur(20px), border 1px rgba(238,240,248,.12), radius 999, padding 12 20, `600 15px` gelo, shadow `0 14px 40px rgba(0,0,0,.5)`, max-width `100% − 32px`.
- Enters with `toast-in .4s spring`, from opacity 0, translateY(−10px) and scale .94. It disappears instantly when the timer ends. The default duration is 3600ms.
- All strings:
  - "Adicionado à Minha lista" (2200)
  - "Removido da Minha lista" (2200)
  - "Não consegui atualizar a Minha lista."
  - "Sua sessão expirou. Entre de novo."
  - "Procurando filmes novos no Time Capsule…"
  - "Só a conta de administrador pode procurar filmes novos."
  - "Não consegui abrir este filme."
  - "Este filme não tem arquivo de vídeo."
  - Player only: "Não consegui carregar o tocador para esse áudio." and "O vídeo não carregou. Veja se o Time Capsule está ligado."
  - Cast:
    - "A TV não conseguiu abrir o filme. Confira se o Chromecast está na mesma rede deste PC." (6000)
    - "A TV não conseguiu abrir esse áudio. Volte para o português estéreo." (6000)
    - "A TV não aceitou essa legenda."
    - "Trocando o áudio na TV…" (2500)

## 9. Chromecast entry points
- The SDK is only initialized in a secure context when the user agent contains Chrome, CriOS or Edg/. **On iPhone Safari or the PWA, cast UI never appears.** The native app should decide whether to use the Google Cast iOS SDK or AirPlay (see open questions).
- All cast buttons are hidden unless the cast state is not `NO_DEVICES_AVAILABLE`.
- **Entry points**:
  1. **Top bar** `#castBtn` (circbtn with the cast icon, accessibility label "Transmitir na TV"). Its icon turns **#FF6A13** (`.is-live`) while connected. Tap opens the device picker (`requestSession`).
  2. **Detail** actions row: the third round button. Tap loads the item and casts it from the resume position with the chosen audio/subtitle tracks.
  3. **Player** top bar `#pCast`. It switches local playback to the TV at the current time.
  4. Pressing **Play** anywhere while a session is connected casts instead of playing locally.
- **Castbar** (mini-player shown while casting; mobile ≤560px):
  - Fixed, centered, bottom `max(14px,safe-bottom) + 70px` (just above the tab bar). Width `100% − 24px` = 366px. z 50.
  - `.glass` with bg rgba(30,23,25,.72), radius 22, padding 10 12 10 10.
  - Single column with gap 16. The artwork thumbnail is hidden at this width.
  - Info section:
    - "**TRANSMITINDO PARA {device name}**": `700 11.2px/1.2`, letter-spacing .12em, uppercase, #FF6A13.
    - Title: `700 16px`, single line with ellipsis, margin 2px 0 4px.
    - Seek row: a 3-column grid (auto, 1fr, auto) with gap 10, color #A99EA1. Times are DM Mono 13px, e.g. "0:00". The slider track is 6px, radius 999, red fill up to the position and rgba(255,255,255,.22) after it. The thumb is a 16px gelo circle with shadow `0 1px 6px rgba(0,0,0,.5)`.
  - Controls row (space-between): back 10 s (iconbtn 42), play/pause (iconbtn--big, 50px gelo circle with a black icon), forward 10 s, audio/subtitle menu button (panel opens **upward**, 14px above), and the textbtn "**Parar**".
  - Tracks panel:
    - min-width 280, max-height 60vh, scrollable, same panel style as §7.
    - Section headers "ÁUDIO" and "LEGENDAS": `700 12px`, letter-spacing .08em, uppercase, #A99EA1, margin 12 14 4.
    - Rows have padding-left 38. The checked row is weight 700 with a red check mark: a rotated L, 11x6px with a 2.5px stroke, at left 15px.
    - Rows: "Sem legendas" + the track names.
  - Progress is reported to Jellyfin every 10 s (`POST /Sessions/Playing`, `…/Progress`, `…/Stopped`, same body as the player).
  - When the castbar shows, `main` gets 130px of bottom padding.

## 10. Loading skeletons
`loadingHTML(kind)`. Container padding-bottom 40.
- **Shimmer**, applied to every block: `linear-gradient(100deg, #191315 30%, #261D20 50%, #191315 70%)` with background-size 300% 100%, animated `shimmer 1.4s linear infinite` to `background-position: -150% 0`. The highlight sweeps right to left.
- **Detail** (`skel--detail`): a hero block of full width and **520px** tall (`clamp(520px,84vh,58vw)` resolves to its 520 minimum on a phone).
- **Search, List and Grid** (`skel--grid`): no hero (height 0, margin-top 90px).
- Below the hero: a title bar 200x22, radius 6, margin `24px 20px 14px`. Then a row of 8 poster placeholders, 117px wide, 2:3, radius 12, gap 10, padding 0 20, overflow clipped.
- The spinner (46px ring, 3.5px rgba(238,240,248,.2) border with a #E0121C top, `spin .8s linear infinite`) is only used in the player.

## 11. Empty and error states
### 11.1 Offline / server error (any screen whose data load fails, except 401)
- `.empty.board`: margin `110px 20px 40px`, padding 32, radius 32, a vertical stack with gap 22, left-aligned, clipped.
- 3D icon `img/3d/lua.webp`: 110x110, drop-shadow, `float 5s ease-in-out infinite`.
- bigType "**O servidor está dormindo**" with max 10 gives the lines `O SERVIDOR` / `ESTÁ` / `DORMINDO`. cols = 10, so `font-size = min(78vw/(10*.5), 118px)` ≈ **60.8px**. Anton, gelo, with the last line hot (#0E0B0C). "ESTÁ" gets the accent padding.
- Text: "**O Jellyfin não respondeu. Confira se ele está aberto neste PC e tente de novo.**" at 17px weight 500, max 56ch.
- `.btn--dark` "**Tentar de novo**" re-runs the route.

### 11.2 Empty library (Home only, same card style)
- 3D icon `play.webp`, bigType "Sessão em breve".
- Text: "Sua cápsula ainda não tem filmes. Coloque os arquivos em `Z:\Filmes`, cada um na sua pasta com o nome e o ano, e peça para procurar." The inline code uses DM Mono on rgba(14,11,12,.3), padding 2 8, radius 6.
- Button "Procurar filmes novos".

### 11.3 Other empty states
Empty grid, empty list and no search results are covered in §4, §5.1 and §3.6.

## 12. Data and API (all under `/jf`, the Jellyfin proxy)

### 12.1 Headers
Every call sends:
`Authorization: MediaBrowser Client="Cine Capsula", Device="Navegador", DeviceId="{uuid persisted in cine.device}", Version="1.0.0"`
After login, `, Token="{AccessToken}"` is appended. A JSON body adds `Content-Type: application/json`.

### 12.2 Calls
1. **Movie list** (cached in memory and reused by Search, List and Grid; cleared after the player closes, on library refresh and on logout):
   `GET /Items?userId={uid}&IncludeItemTypes=Movie&Recursive=true&SortBy=DateCreated&SortOrder=Descending&Fields=Overview,Genres,ProductionYear,OfficialRating,CommunityRating,RunTimeTicks,Taglines,People,MediaSources,DateCreated,OriginalTitle&EnableUserData=true` → `.Items`
2. **Item**: `GET /Items/{id}?userId={uid}`, falling back to `GET /Users/{uid}/Items/{id}` on 404/405.
3. **Similar**: `GET /Items/{id}/Similar?userId={uid}&limit=12&Fields=Genres,RunTimeTicks`
4. **Favorite**: `POST|DELETE /UserFavoriteItems/{id}?userId={uid}`, falling back to `/Users/{uid}/FavoriteItems/{id}`.
5. **Login**: `POST /Users/AuthenticateByName` with `{Username, Pw}`.
6. **Logout**: `POST /Sessions/Logout`.
7. **Refresh library**: `POST /Library/Refresh` (admin only).

### 12.3 Image URLs
- Pattern: `/jf/Items/{id}/Images/{Primary|Logo|Thumb}?maxWidth={w}&quality=88&tag={ImageTags[type]}`
- Backdrop: `/jf/Items/{id}/Images/Backdrop/0?maxWidth={w}&quality=88&tag={BackdropImageTags[0]}`
- People: `/jf/Items/{personId}/Images/Primary?maxWidth=260&quality=85&tag={PrimaryImageTag}`
- Widths used:

| element | image | maxWidth |
|---|---|---|
| detail backdrop | wide | 1920 |
| detail logo | Logo | 820 |
| posters | Primary | 420 |
| genre tile | wide | 560 |
| collection banner | wide | 1920 |
| castbar art | wide | 400 |

  "wide" means Backdrop, then Thumb, then Primary, whichever exists first.
- Resume math: position = `PlaybackPositionTicks/1e7` if not Played. Percent = position / (RunTimeTicks/1e7).

## 13. Edge cases
- No backdrop: the #191315 box plus the gradient. No logo: the text title.
- No overview: the overview block is omitted. Short overview: no "mais" button.
- No people: the cast shelf is omitted. Similar is empty or fails: the shelf shows the whole library minus the current movie, which can be long.
- One audio track and no subtitles: "Uma faixa de áudio, sem legendas."
- Image load errors: the image is removed and the placeholder shows.
- Missing `MediaSources` when pressing Play: toast "Este filme não tem arquivo de vídeo."
- 401 anywhere: logout plus the expired-session toast.
- Quick navigation between movies: the stale similar-titles result is discarded.
- Favorite toggle failure: the button reverts.
- Reduced motion: all animations and transitions are disabled, faded images show at opacity 1, and the hero carousel does not autoplay.
- Reduced transparency: the tab bar background becomes rgba(34,27,29,.88), the castbar rgba(30,23,25,.94), and round buttons rgba(60,52,55,.9).

## Assets needed
- Anton-Regular font (Google Fonts, weight 400): used for the giant stacked type on Login and error cards, the surprise card title, the collection banner title and collection tiles
- DM Mono font, Regular 400 and Medium 500: login field labels, the login 'cine' tag, castbar times
- OTA logo vector: the 3 SVG paths in viewBox '30 170 740 460' (in index.html/app.js and referencia-web/img/ota.svg). Needed as a template image or SwiftUI Shape; tinted red (#E0121C) in the brand, footer and curtain, gelo (#EEF0F8) on Login
- App icon: referencia-web/icon.svg (red #E0121C rounded square, rx 112/512, with the gelo OTA logo at translate(31 39) scale(.56)), plus img/apple-touch-icon.png, img/icone-192.png, img/icone-512.png, img/icone-maskable-512.png to generate the iOS AppIcon set
- 3D icons (3dicons.co, CC0) in referencia-web/img/3d/: camera.webp (Login), lua.webp (offline/error card), play.webp (empty library). Also present: estrela.webp, fone.webp, relogio.webp (unused in these screens). WebP should be converted to PNG for the asset catalog
- The stroke icon SVG paths listed in spec §0.5 (back, chevron, play-filled, plus, check, cast, restart, search, shuffle, the 3 tab icons, ±10 s, speech-bubble tracks icon). They can be redrawn as SwiftUI Paths or mapped to SF Symbols, but the custom paths are what match pixel-for-pixel

## Open questions
- Cast on iPhone: the web app only starts the Chromecast SDK in Chrome-family browsers, so on iPhone Safari/PWA no cast button ever appears. Should the native app add the Google Cast iOS SDK (GCKUICastButton, with the LAN base URL from /api/config `lanBase`), use AirPlay (AVRoutePickerView), or leave cast out?
- Page transitions: the web app only fades each new page in (opacity, .45s, cubic-bezier(.2,.8,.2,1)), with no push/slide. Should the native app copy that fade exactly, or use the standard NavigationStack push for Detail and Grid?
- Detail is a full page, not a modal. Confirm it should stay a pushed or fading full screen (no sheet, no swipe-down to dismiss). The only ways out are the top-bar back button and the tabs.
- The 'liquid glass' refraction effect (SVG displacement) only runs in desktop Chrome. On iPhone the reference look is the frosted CSS (blur 18 + saturate 1.7 + white gradient + inner strokes). Should the native app use SwiftUI materials to match that, or the iOS 26 Liquid Glass APIs where available (the target is iOS 16+)?
- Search is fully client-side over the cached movie list with no debounce and no Jellyfin /Search call. Keep that exactly (load the whole library once), or switch to a server search for large libraries?
- 'Você também pode gostar' falls back to the entire library (minus the current movie) when /Similar returns nothing. Keep that behavior, or cap it (e.g. at 12 items)?
- The client identity sent to Jellyfin is Client="Cine Capsula", Device="Navegador", Version="1.0.0". Should the native app send something like Device="iPhone" and Client="OTA Cine" instead, accepting that it shows up as a separate device in Jellyfin?
- The base URL: the web app calls a same-origin '/jf' proxy (plus '/api/config' and '/api/log' on the custom server). Which base URL should the native app use: the Tailscale serve host plus /jf, or the Jellyfin server directly?

## CORREÇÕES DO REVISOR (prioridade)
- **§8 Toast: max-width / real rendered width** → The CSS is `position:fixed; left:50%; transform:translateX(-50%); max-width:calc(100% - 32px)` with width auto. A fixed box with `left:50%` and `right:auto` can only shrink-to-fit into the 50% of the viewport left of it. So on a 390px iPhone the toast is at most about 195px wide, including the 20px side padding and 1px border. Most messages ("Adicionado à Minha lista", "Sua sessão expirou. Entre de novo.", the cast errors) wrap to 2–4 centered lines inside the radius-999 capsule. The `100% − 32px` (358px) limit is never reached. Tell the SwiftUI dev: either copy this narrow multi-line toast exactly, or knowingly use one line up to 358px.
- **§6.2 Login decorative circle position ("on an 844pt-tall section its center is at about (351,152)")** → At 390px wide the login content is taller than the viewport, so the section grows past min-height 100vh and the page scrolls. Height ≈ 72 top padding + ~130 brand (110 logo + 6 + 14.4 tag) + 40 gap + ~695 card + 48 bottom padding ≈ 985px. The card is ~275 big type + 26 + ~348 form + 26 + ~20 hint. `top:18%` resolves against the section height, so the circle's center is at about (351, 177), not 152. The 72px top padding is a fixed value with no safe-area inset added. On a notch iPhone (black-translucent status bar) the logo starts 72pt from the top of the screen, partly under the status bar.
- **§6.3/6.4 Login alignment** → At ≤1000px: `.login{justify-items:center; text-align:left}` and `.login__brand{justify-items:center}`. So the brand block (fit-content, ≈177px wide) is centered horizontally, and the "CINE" tag is centered under the logo inside that block (plus its 0.3em left margin). The `.login__card` (350px) is centered. The giant 'EU / PROJETO, / VOCÊ / ASSISTE' type, the labels and the hint are LEFT-aligned inside the card, not centered.
- **§1 Page transition: which screens fade** → Only roots with class `.page` get `page-in .45s` (Home, Detail, Grid, Search, List). These are NOT wrapped in `.page` and appear instantly with no fade: the loading skeleton (`.skel`), the offline card (`.empty.board`), the empty-library card, and the Login section (`.login.board`). On Login only the big-type lines animate (line-up .8s, staggered 60/145/230/315ms).
- **§2.8 Overview width/alignment** → `.dhero__info` is a grid with `justify-items:center`, so `.overview` is a centered shrink-to-fit grid item with max-width 60ch. Its text is left-aligned (`text-align:left`), and the 'mais'/'menos' linkbtn sits at its left edge. A long synopsis fills the full 350px. A short one gives a narrower block, centered horizontally, with the text inside it left-aligned. The hero has no bottom padding on mobile (`.dhero__info` padding is `0 20px`). The next element (people shelf, margin-top 24) follows the overview/actions directly.
- **§4 Collection grid: grouping rule and fallbacks** → (a) The title is cut at the first `:`, `-`, `–` or `—` with regex `/[:\-–—].*$/`, which also cuts at an unspaced hyphen: 'Spider-Man 2' → 'Spider'. Then it takes the first 2 words. Titles that end up with fewer than 2 words are excluded from every collection. (b) If the `#/colecao/{key}` key matches no collection, the page renders with the DEFAULT title "Todos os filmes", the plain header, subtitle "0 filmes" and the 'Nada por aqui' empty state. (c) If the collection exists but its last (newest) movie has no Backdrop/Thumb/Primary image, there is no banner. The page uses the plain `.pagehead` (title = collection name, padding-top calc(80px+safe-top), no `page--banner`).
- **§4 Genre grid order** → `#/genero/{g}` keeps the library order of the cached list (DateCreated descending). Only `#/todos` is re-sorted by Name with localeCompare 'pt-BR'.
- **§4 Banner subtitle** → `.banner__sub`: margin 8px 0 0 (8px above), weight 600, color rgba(238,240,248,.85), i.e. gelo at 85% alpha, not 'white'. `.banner__title` margin 0. The kicker is written "Coleção" in the source and uppercased by CSS to "COLEÇÃO".
- **§3.3 Search input attributes** → The input has exactly: `type=search`, `enterkeyhint="search"`, `autocomplete="off"`, `spellcheck="false"`, placeholder "Filmes, atores, diretores e gêneros". It has NO `autocorrect` and NO `autocapitalize` attribute, so the spec's 'no autocorrect' is not in the code. For native, set `.autocorrectionDisabled()` only if you want it, and `.textInputAutocapitalization` is unspecified. Also, 'Limpar' visibility uses the untrimmed value (`clear.hidden = !q.value`). A whitespace-only query shows 'Limpar' while the genre/surprise empty state is displayed, because filtering uses the trimmed value.
- **§1.1 Top bar brand spacing** → `.topbar__left` is a flex row with gap 10px (back button + brand). `.brand` is inline-flex with gap 8px and padding 4px 2px. The logo is 30px tall in #E0121C with drop-shadow(0 2px 8px rgba(0,0,0,.35)). The brand has no press animation on touch (the path wiggle is hover-only).
- **§7 Avatar / menu behavior** → Tapping the avatar TOGGLES the menu (a second tap closes it) and sets aria-expanded. There is no press-scale on touch (scale 1.08 is hover-only). The outside-tap close runs only when the tapped element is not inside `.menu` AND has no data-play/data-cast/data-action/data-fav/data-search/data-scroll attribute. That same handler also closes the player and castbar track panels. The menu is not closed on route change except by that tap. Effective stacking: the panel's z-index 40 is inside the fixed topbar's stacking context (z 30), so it sits below the tab bar (35), castbar (50) and toast (80).
- **§7 'Procurar filmes novos' failure condition** → The toast "Só a conta de administrador pode procurar filmes novos." shows on ANY failure of POST /jf/Library/Refresh (`.catch`), including network errors, not only for non-admins. The same action (data-action="refresh") is also triggered by the empty-library card button.
- **§9 Cast: session end re-renders and track button visibility** → (a) When the castbar is hidden while an item is being cast (Parar, media unloaded on the TV, or the cast state going to NOT_CONNECTED), `hideCastbar()` sets cache.movies = null and re-runs route(), so the current screen re-renders with fresh resume data. This is skipped on #/entrar. (b) The castbar audio/subtitle button `#castTracksBtn` is hidden when there is ≤1 audio track and no text subtitles. (c) Picking a different audio on the TV: send POST /Sessions/Playing/Stopped. If transcoding, also send DELETE /jf/Videos/ActiveEncodings?deviceId={deviceId}&playSessionId={psid}. Toast "Trocando o áudio na TV…" (2500ms), then reload the media at the current time with a new PlaySessionId. Picking a subtitle sends editTracksInfo plus a Progress report. (d) The cast metadata image is `{lanBase}/Items/{id}/Images/Backdrop/0?maxWidth=1280&quality=85` (no tag). The castbar artwork uses wide(m,400) but is hidden at ≤560px. (e) The device line reads "Transmitindo para {friendlyName}" (uppercased by CSS); it falls back to 'TV' and its initial text is "Transmitindo".
- **§1 Routing: #/entrar while logged in / unknown routes** → When authenticated, any unmatched page, including `#/entrar`, falls through to renderHome(). The hash stays as-is and the Início tab is highlighted. When not authenticated, Login renders under whatever hash is current. The hash is not rewritten to #/entrar except by logout(). After a successful login the app sets `#/` and calls route().
- **§2.11 Pill tap re-render scope** → Tapping any pill re-renders the WHOLE `#choices` container (both the Áudio and Legendas groups), not just the tapped group, because changing the audio can change the subtitle selection via setAudio. Focus then returns to the pill with the same data value. The selection lives in the in-memory `selections[movieId]` map, which is never cleared, not even on logout.
- **§2.9 Role map** → The crew list only includes Director, Writer and Producer (`['Director','Writer','Producer']`), so 'Composer → Trilha sonora' never appears even though it is in the map. Any unmapped type would show the raw `p.Type`. Initials are the first character of each of the first two whitespace-separated words, as-is, with no uppercase transform.
- **§11.2 Empty library big type (detail missing)** → bigType('Sessão em breve', max 10) gives lines "SESSÃO EM" / "BREVE". cols = 9, so font-size = min(78vw/(9*.5), 118px) = 304.2/4.5 ≈ 67.6px. The last line "BREVE" is hot (#0E0B0C on the board). "SESSÃO EM" is line 0, so it gets no accent padding (the accent rule only applies to lines after the first). The 3D icon is img/3d/play.webp at 110px with float 5s.
- **§0.5 / manifest: theme color** → The manifest has theme_color #E0121C, but the HTML `<meta name="theme-color">` is #0E0B0C, and that is what Safari uses for UI tinting. App name / home-screen title: "OTA Cine". Manifest description: "Os filmes do Time Capsule, do jeito OTA."
- **§0.6 Image fade-in edge** → settleImages adds `.is-in` right away for images already loaded (`complete && naturalWidth`). In that case there is effectively no visible fade. The load/error listeners are attached only to images not yet complete. An image that already failed before settleImages ran (complete with naturalWidth 0) is neither removed nor shown. It stays at opacity 0, so the placeholder background shows either way.
- **§1.2 Tab bar press** → `.tabbar a:active{transform:scale(.94)}`, but the tab links only transition background and color (.25s). The scale snaps instantly with no easing. In contrast, `.circbtn`, `.roundbtn` and `.iconbtn` animate transform over .25s with the spring curve.

## ATUALIZAÇÃO 2026-12-02 (2): adições do web

Fonte: o web publicado (2026-12-02) e o `MUDANCAS.md` ("Para o app de iPhone"). Sem redesenho e sem tokens novos. As regras gerais (render no mesmo lugar, toast com "Desfazer", API de visto/UserData, armazenamento por pessoa, atualização silenciosa, aba ativa, convidada, imagem quebrada, rodapé) estão em `home.md`, seção de mesmo título (H0–H11). Aqui ficam as telas. Esta seção vale sobre as anteriores quando houver conflito.

**Só do PC (não se aplica ao iPhone):** " · termina às HH:MM" ao lado de "Faltam …" (`.dhero__endat`, só acima de 560 px), o botão de transmitir na página do filme (Chromecast), atalhos de teclado (Z desfaz), foco do teclado no campo de busca ao abrir Buscar, e hover.

### T1. Página do filme (`#/filme/{id}`)

**T1.1 Linha da saga (`.dhero__saga`)**, logo abaixo da meta (`.dhero__meta`), só se o filme está numa saga de `collectionsOf(todos os filmes)`:
- Conteúdo: `[nome da saga]` + ` · ` + `Filme {N} de {M}`. N = posição na saga (ordem por ano crescente, base 1), M = tamanho da saga. Exemplo: "Harry Potter · Filme 3 de 8". O ponto é `<span class="dot" aria-hidden>·</span>` com um espaço de cada lado.
- O nome da saga é um `.linkbtn` (gelo, 600, herda o tamanho) que abre a coleção (`router.openGrid(.colecao(key))`). Área de toque ≈ 44 pt (`padding 3px 0; margin -3px 0` mais a área invisível do linkbtn).
- Tipografia: 600, **14 pt no celular** (15 no PC), cor gelo 82% (`rgba(238,240,248,.82)`), centralizada como a meta. Pressionar o link: opacidade .7.
- Se a lista de filmes já está em memória, a linha é desenhada no primeiro quadro (sem pular o layout). Senão entra quando a lista chega, sem animação.

**T1.2 Fileira "Na saga {nome}"**, entre "Elenco e equipe" e "Você também pode gostar":
- Título `Na saga {nome}` com chevron (›), que abre a coleção. Pôsteres normais na ordem da saga.
- Cada pôster mostra o tique de visto (T3.3) quando visto, com ", visto" no rótulo de acessibilidade.
- O filme aberto tem `aria-current` (no nativo: `.accessibilityAddTraits(.isSelected)`) e um anel gelo fino por dentro: `box-shadow: inset 0 0 0 2px var(--gelo)` no recorte do pôster (raio 12). Tocar nele não faz nada (no web o link aponta para a rota atual, então nada acontece); no nativo, não empilhar o mesmo filme de novo.
- Rolagem inicial: só rola se o filme atual estiver **menos de 90% visível** (`L.right - L.width*0.1 > R.right`). Nesse caso alinha na margem esquerda (gutter 20) o pôster **anterior** ao atual (ou o próprio atual se ele é o primeiro). Sem animação. Num redesenho, a fileira mantém a rolagem que tinha.
- **Filmes da saga saem de "Você também pode gostar".** Ordem: `similar = GET /Items/{id}/Similar…` (erro → []); se vier vazio, usar a biblioteca menos este filme; depois tirar os filmes da saga. Se o resultado ficar vazio, a fileira não aparece.
- Toda escrita assíncrona confere se a página ainda é a do mesmo filme antes de mexer.

**T1.3 Ações (`.dhero__actions`)**: `[ Continuar/Assistir (cresce) ] [ ＋ ] [ olho ]` (o cast do PC fica fora; AirPlay só no player).
- Olho = `.roundbtn` igual ao ＋ (mesmo tamanho, mesmo fundo, mesma animação). Rótulo de acessibilidade **fixo "Visto"** com estado pressionado (no nativo: `accessibilityLabel("Visto")` + `accessibilityAddTraits(.isSelected)` quando visto, e `accessibilityHint` = o `title` do web: "Marcar como visto" quando não visto, "Marcar como não visto" quando visto).
- Ícones (viewBox 24, traço 2, pontas redondas, sem preenchimento, como os outros):
  - não visto `i-eye`: `M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z` + `circle cx=12 cy=12 r=3`
  - visto `i-eyeon`: o mesmo contorno de olho + `M8.6 12.2l2.3 2.3 4.5-4.6` (tique no lugar da pupila)
- Pressionado (`aria-pressed=true`): fundo **vermelho** da marca (igual ao ＋ ligado), o ícone troca para `i-eyeon` com a animação `tick .35s spring` (de scale .4 para 1). Sem Reduzir Movimento só.
- Tocar: `setSeen` (home.md H8). Toast "Marcado como visto" / "Marcado como não visto" com Desfazer. Ao marcar como visto, a posição salva vai a 0 (o bloco de retomada some e "Continuar" vira "Assistir"); ao desfazer, volta tudo.

**T1.4 Bloco de retomada (`.dhero__resume`)**, só com ponto salvo. Duas linhas, largura total:
- Linha 1: barra (como hoje) + "Faltam 1h 34min" (600 14, gelo 82%) + "Do começo" à direita (linkbtn 14, ícone de recomeçar 17). (No PC entra " · termina às HH:MM" depois do "Faltam"; **não no iPhone**.)
- Linha 2: **"Tirar de Continue assistindo"** sozinho, alinhado à direita, embaixo de "Do começo" (linkbtn 600 14 gelo, sem ícone). Espaçamento entre as linhas: `gap 6` com `margin-top -6` (as duas linhas ficam coladas, ≈ 0 de folga visual entre as caixas de 6+6 de padding). As áreas de toque não se sobrepõem: a de "Do começo" para 3 pt abaixo dele, a de "Tirar…" começa 3 pt acima dele.
- Tocar em "Tirar de Continue assistindo": `unresume` (home.md H8). Toast "Removido de Continue assistindo" com Desfazer (que devolve o `PlaybackPositionTicks` antigo). O bloco some, "Continuar" vira "Assistir" e a Duração passa a mostrar o horário de término (T1.5).

**T1.5 Duração com horário de término** (bloco "Informações"):
- Em filme **não começado** (sem ponto salvo) e com `RunTimeTicks`: `"2h 32min · termina às 07:43"`.
- `termina às HH:MM` = agora + duração, formato pt-BR de 24 h com 2 dígitos (`toLocaleTimeString('pt-BR', {hour:'2-digit', minute:'2-digit'})` → "07:43").
- O horário se atualiza **a cada 20 s** enquanto a página está aberta (no nativo: `TimelineView(.periodic(from:by: 20))` ou um timer).
- Com ponto salvo, Duração mostra só "2h 32min".

**T1.6 Áudio e legendas (`#choices`)**: tocar numa pílula grava a escolha no aparelho (`cine.sel.<userId>` e `cine.tracks.<userId>`, home.md H9) além da memória. A regra de prioridade está em `player.md` P8.

**T1.7 Redesenho no lugar**: depois de visto/desfazer/tirar de Continue/fechar o player, a página não volta ao esqueleto, a rolagem fica, a linha e a fileira da saga e "Você também pode gostar" continuam até serem trocadas, a sinopse aberta continua aberta.

### T2. Coleção (`#/colecao/{key}`, com banner)
- `.banner__sub` passa a ser `"{vistos} de {n} vistos"` quando pelo menos um foi visto; senão `"{n} filmes"` (`"1 filme"`).
- Embaixo do subtítulo, `margin-top 14`, um `.btn--white` (o botão branco de sempre, altura 50, raio 12, 700 17, ícone de play 20 à esquerda, padding 0 28, largura do conteúdo):
  - `t` = o primeiro com ponto salvo; senão o primeiro não visto; senão o primeiro (a regra do `collapseSagas`). N = posição de `t` na saga (base 1).
  - Todos vistos → **"Assistir de novo"**, toca o filme 1 com `start = 0`.
  - `t` com ponto salvo → **"Continuar o filme {N}"** (toca do ponto salvo).
  - senão → **"Assistir o filme {N}"**.
  - Acessibilidade: `"{rótulo} – {Name do alvo}"` (travessão meia-risca com espaços).
- Até 560 px (sempre no iPhone) o banner com botão (`.banner--cta`) cresce: altura automática, `min-height 340`, `padding-top calc(76px + safe-top)`; o conteúdo continua encostado embaixo. Num iPhone 390×844 o título fica por volta de y≈195.
- Coleção sem banner (sem imagem larga) ou inexistente: sem mudança.

### T3. Todos os filmes (`#/todos`)
**T3.1 Pílulas** (`.pills.sortbar`, `role=group`, aria-label "Ordenar e filtrar"), entre o cabeçalho e a grade, margem `0 20 20`:
- **A–Z** (aria-label "Ordem alfabética") e **Recentes** se excluem (uma sempre ligada). **Não vistos** liga e desliga.
- Pílula: `.pill` de sempre (altura 40, padding 0 16, raio 999, fundo `--fill`, 600 15 gelo, gap 8); ligada = fundo gelo e texto preto; pressionar scale .95 (0,2 s otaEase). Estado: `aria-pressed` → no nativo `.isSelected`.
- Tocar na pílula de ordem já ligada não faz nada.
**T3.2 Ordens**:
- A–Z: chave = nome da saga para filmes de saga, senão o nome do filme; compara com `localeCompare('pt-BR')`, depois ano crescente, depois o nome. Assim a saga fica junta e na ordem certa.
- Recentes: `DateCreated` decrescente.
- Não vistos: filtra `!Played` antes de ordenar.
- A escolha fica em `cine.todos` (home.md H9) e volta ao reabrir.
**T3.3 Tique de visto (`.poster__seen`)**, em **todas as grades** (Todos, Gênero, Coleção, Minha lista, resultados da busca) e na fileira "Na saga"; **não** na Início nem em "Você também pode gostar":
- Círculo de 20 pt, `top 8 right 8` dentro do pôster, fundo `rgba(30,23,25,.9)`, borda 1 pt `--linha`, ícone `i-check` (`M5 12.5l4.5 4.5L19 7.5`) de 12 pt, traço 2.6, cor gelo.
- Rótulo de acessibilidade do pôster ganha `", visto"` no fim: `"{Name}, {ano}, visto"`.
**T3.4 Redesenho**: trocar pílula redesenha só a grade e o subtítulo (sem fade de página, sem voltar ao topo). Subtítulo: com "Não vistos" ligado, `"{k} de {n} filmes"`; sem, `"{n} filmes"`.
**T3.5 Vazio com filtro** (todos vistos e "Não vistos" ligado): `.nores` com o círculo de 64 e o ícone de tique (30 pt), título **"Você já viu todos os filmes"**, botão branco **"Mostrar todos"** (desliga "Não vistos"; o foco de acessibilidade vai para a pílula "Não vistos"). Sem o parágrafo.

### T4. Buscar
**T4.1 Várias palavras**: normaliza (sem acentos, minúsculas), tira espaços das pontas, divide por espaços; **todas** as palavras precisam aparecer em qualquer ordem no texto `Name | OriginalTitle | ano | gêneros | pessoas` (normalizado). "potter pedra" acha "Harry Potter e a Pedra Filosofal".
**T4.2 Buscas recentes** (com o campo vazio), acima de "Navegar por gênero":
- Cabeçalho: `h2.subhead` **"Buscas recentes"** à esquerda e o linkbtn **"Limpar"** à direita (aria-label "Limpar buscas recentes"), numa linha `space-between`, margem `0 20 12`.
- Pílulas (`.pills.recent`, gap 8, padding 0 20, `margin-bottom 28`): `.pill` com o texto da busca, uma linha, reticências, largura máxima = a da linha.
- Tocar numa pílula: preenche o campo com o texto, grava de novo (vai para o primeiro lugar) e mostra os resultados.
- A busca é gravada em `cine.recent.<userId>` (home.md H9): ao confirmar no teclado (Return/"Buscar") **com pelo menos um resultado** (e o teclado fecha); ao tocar num pôster do resultado (com texto no campo); ao tocar numa pessoa no Detalhe (o nome da pessoa vira a busca); ao tocar numa busca recente.
- "Limpar" apaga todas. Depois de limpar, o foco de acessibilidade vai para o título "Navegar por gênero" (no toque; no PC vai para o campo).
**T4.3 Sem resultado**: `.nores` com o círculo de 64 (fundo `--fill`) e a lupa (30 pt), título `Nada encontrado para “{texto}”` (700 20/1.3, gelo, quebra equilibrada), o parágrafo de sempre "Tente o nome de um ator, de um diretor ou um gênero, como “Aventura”." e o botão branco **"Limpar busca"** (`margin-top 14`), que faz o mesmo que "Limpar" do campo: esvazia e foca o campo.
**T4.4 Sortear**: `fresh` = filmes não vistos; `pool = fresh.isEmpty ? todos : collapseSagas(fresh, collectionsOf(todos))`; abre o Detalhe de um item aleatório do `pool`. Numa saga sugere só o próximo da ordem (nunca o 5º antes do 4º).
**T4.5** Tocar na aba Buscar já no topo foca o campo (home.md H5). O texto do campo é esquecido ao sair/entrar (home.md H7).

### T5. Minha lista
- Sem mudança de layout. As grades agora mostram o tique de visto (T3.3). "Removido da Minha lista" tem Desfazer (home.md H2).

### T6. Menu do avatar e biblioteca vazia
- Convidada (`isAdmin === false`): sem "Procurar filmes novos" no menu e sem o botão no cartão "Sessão em breve" (home.md H6).

### T7. Esqueletos com o formato da tela (substituem §10 para Grade e Detalhe)
Mesmo brilho de sempre (degradê 100° `--breu-2`/`--breu-3`, 300% de largura, 1,4 s).
- **`.skel--grid`** (Todos, Gênero, Coleção, Buscar, Minha lista): `padding-top 80 + safe-top`; sem o bloco do destaque; barra de título com **60% da largura (máx. 320) × 2,4 rem (38,4 pt)**, raio 6, margem `8 20 20`; depois uma **grade de 3 colunas com 9 itens** (as colunas da grade real: `minmax(clamp(100px, 27vw, 190px), 1fr)`, gap `24 10`), cada um 2:3, raio 12.
- **`.skel--detail`**: destaque com altura `min(118vw, 64svh)` (a do Detalhe no celular) e um degradê por cima de `--breu` (0%) para transparente (52%), de baixo para cima; barra de título **centralizada**, 60% da largura × 38,4 pt, `margin-top -56`, `margin-bottom 22`; **um botão** de 50 pt de altura, raio 12, largura total menos o gutter (margem 0 20). **Sem** fileira de pôsteres.
- **`.skel--shelf`** (no lugar de "Você também pode gostar" enquanto `/Similar` não chega): `margin-top 24`, `padding-bottom 16`; barra de título com a altura do título real menos 6 (`clamp(1.25rem,1.55vw,1.5rem)*1.25 - 6` ≈ 19 pt), margem `3 20 18`, largura 200; fileira de 6 pôsteres. Tem a **mesma altura** da fileira real, para as seções de baixo não pularem. Quando a fileira chega, entra com o fade de página (0,45 s); se vier vazia, o espaço some.
- **`.skel--home`**: o de hoje (destaque + título + 8 pôsteres).

### T8. Imagem quebrada e texto (resumo; regra em home.md H11)
- Pôster: nome do filme no lugar. Pessoa: iniciais (primeira letra das duas primeiras palavras). Logo do Detalhe: volta para o título em texto (800 32/1.02).
- Nomes de pessoas: no máximo 2 linhas. Hífen inseparável (U+2011) só na exibição dos nomes na grade.

## ATUALIZAÇÃO 2026-12-09: séries (web v34)

### T9. Página da série (`#/serie/{id}`)
Dados: `GET /Items/{id}` (Type `Series`), `GET /Shows/{id}/Seasons?userId=…&EnableUserData=true`, `GET /Shows/{id}/Episodes?userId=…&Fields=Overview,MediaSources,DateCreated&EnableUserData=true` (já vem em ordem de temporada/episódio). Link de filme para série ou episódio (`#/filme/{id}` com Type `Series`/`Episode`) troca para `#/serie/{seriesId}` sem entrar no histórico.
- **Destaque**: igual ao do filme (fundo da série, logo ou título, fundo pintado da cor da imagem). Linha de dados: até 2 gêneros · anos (`2019–2023` se `Status = Ended` e `EndDate` em outro ano, senão o ano de estreia) · "N temporadas" (sem contar Especiais; se não houver temporada, "N episódios") · ★ nota · selo da classificação.
- **Episódio da vez** (regra única, usada no botão, na lista e no "Continue assistindo"): entre os episódios com `LastPlayedDate`, visto ou com posição, pega o mais recente. Com posição → **Continuar T1:E2** (botão de continuar com barra e "Faltam …"). Visto → o próximo não visto depois dele (ou o primeiro não visto da série) → **Assistir T1:E3**. Nada começado → **Assistir T1:E1**. Tudo visto → **Assistir de novo T1:E1** (começa do zero). Acima do botão: "Continuar: T1:E2 · Nome" / "A seguir: …" / "Você já viu tudo: …".
- Botões: o do episódio, Minha lista, Assistir com…, Nossa lista e ⋯ (ver T12). Embaixo deles, a nota (Escrever nota). Depois dos episódios, "Da comunidade".
- **Temporadas**: pílulas roláveis na horizontal (`.pill`, a escolhida preenchida em `--gelo`). Abre na temporada do episódio da vez; a escolha fica guardada enquanto o app está aberto. Uma temporada só → título "Temporada 1" no lugar das pílulas. Temporada 0 = "Especiais". Episódio sem temporada → grupo "Outros episódios".
- **Lista de episódios**: uma coluna no celular; no computador, colunas de no mínimo 520 px. Cada linha: cena 16:9 (raio 10, 42% da largura no celular) com botão ▶ redondo e barra de progresso se começado; número em Anton (`--f-display`) cinza (branco no episódio da vez); nome (até 2 linhas); linha cinza com etiqueta vermelha **A SEGUIR** no episódio da vez · duração · "Faltam …" · data de exibição; sinopse (2 linhas no celular, 3 no computador); à direita um botão redondo de visto (✓; preenchido em `--gelo` quando visto; cena fica dessaturada). Tocar a cena toca o episódio.
- Imagem do episódio: `Images/Primary` do episódio; sem ela, o fundo da série (`ParentBackdropItemId` + `ParentBackdropImageTags[0]`).
- Depois: Elenco e equipe (atores e convidados até 18, direção/roteiro/produção até 6), "Você também pode gostar" (`/Items/{id}/Similar`, só séries e filmes), Informações (Estreia, Situação "Em exibição"/"Encerrada", Episódios "N episódios em M temporadas", Classificação, Gêneros, Emissora = `Studios`, Título original).

### T10. Séries no resto do app
- **Início**: fileira **Séries** (pôsteres, ordem de chegada) logo depois de Minha lista. Minha lista mistura filmes e séries. Biblioteca vazia só quando não há filme **nem** série.
- **Continue assistindo**: um cartão por série — o episódio pela metade (`/Users/{u}/Items/Resume?IncludeItemTypes=Episode`) ou o próximo (`/Shows/NextUp?disableFirstEpisode=true&enableResumable=false`). Cena do episódio; tocar a imagem toca o episódio; o texto mostra o nome da série e "T1:E2 · Faltam 26min" ou "T1:E3 · Próximo episódio" e leva à página da série. Entra na mesma ordenação dos filmes (data da última vez que viu).
- **Buscar**: séries entram nos resultados (mesmos campos); texto do campo "Filmes, séries, atores e gêneros".
- **Pôster de série**: leva a `#/serie/{id}`; sem barra de progresso e sem faixas NOVO/CÓPIA NOVA.

### T11. Player com episódio
- Título "Série · T1:E2 · Nome" (também no AirPlay/Chromecast e no Now Playing: título "T1:E2 · Nome", artista = nome da série).
- Cartão **Próximo** nos créditos: o episódio seguinte da lista da série (passa de temporada), com a cena do episódio e "T1:E3 · Nome"; contagem de 10 s sempre que a contagem de filmes de saga seria permitida (mesmas exceções: toque, tela cheia do iOS, TV, Sessão a dois, Modo cama).
- Ao fechar: "E aí?" só depois do **último** episódio disponível, perguntando sobre a série (ver T12). Sem Diário.

### T12. Séries com os recursos dos filmes (web v35)
Chave de série, temporada e episódio: **sempre `item:<Id>`**, nunca `tmdb:` (o TMDB de uma série pode ser igual ao de um filme). O `server.js` (`itemInfo`) segue a mesma regra.
- **Página da série** ganha o mesmo que a do filme: nota, "Da comunidade" (resenhas, curtidas, listas com a chave da série, depois da lista de episódios), Nossa lista (a série inteira), selos de qualidade (do episódio da vez).
- **Assistir com…**: chama para o **episódio da vez** (o mesmo do botão principal). Convite, nome do grupo e sala mostram "Série · T1:E2 · Nome". Série chamada pela Nossa lista → o app escolhe o episódio da vez antes de criar a sessão.
- **Próximo episódio na sessão**: quem toca "Assistir agora" (ou o automático) troca a fila do grupo (`/SyncPlay/SetNewQueue` com o próximo episódio, posição 0); todos abrem o episódio juntos e a sessão continua.
- **⋯ da série**: "Assistir T1:E2 do começo" (se pela metade), "Marcar a série como vista/não vista", "Tirar de Continue assistindo", "Transmitir T1:E2 na TV".
- **Tirar de Continue assistindo**: zera a posição do episódio pela metade e esconde a série do Continue assistindo neste aparelho (`cine.tvHide.<userId>`), com Desfazer (devolve a posição). Volta sozinha quando a pessoa toca um episódio dela.
- **"Você dormiu em…"** (Modo cama) vale também para episódios.
- **Continua só para filmes**: Diário/vistos do ano, Chegou e Pedidos, "Sem trapaça". *Divergência conhecida:* o site (web v35, `play()`) pergunta o "Sem trapaça" também ao tocar um episódio sozinho, usando a série (`item:<IdDaSérie>`) quando ela está na Nossa lista; o app do iPhone segue esta spec e só pergunta para filmes. Não "corrigir" o iPhone para igualar o site sem antes mudar esta linha.