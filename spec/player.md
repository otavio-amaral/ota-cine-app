# Spec: player

> Gerado lendo referencia-web (snapshot do site). A seção 'CORREÇÕES DO REVISOR' no final TEM PRIORIDADE sobre o texto acima quando houver conflito.

# OTA Cine: video player spec (web reference to native SwiftUI)

Sources: referencia-web/index.html lines 101-153 (markup), styles.css lines 590-717 plus the media queries at 773-806, and app.js lines 854-1109 (player logic), 108-145 (track selection), 20-21 (diag), 60-76 (api/auth).
The design comment in the CSS says the controls sit in the center, as on Apple TV: "Player — controles no centro, como no Apple TV".

---------------------------------------------------------------------
## 0. Design tokens the player uses

```
--vermelho  #E0121C   (accent: scrubber fill, spinner arc, checkmarks, curtain logo)
--gelo      #EEF0F8   (all icon/text color, scrubber thumb)
--cinza     #A99EA1   (menu section headers)
--linha     rgba(238,240,248,.12)  (menu/toast 1px border)
--fill      rgba(238,240,248,.14)  (menu item hover; irrelevant on iPhone)
--ease      cubic-bezier(.2,.8,.2,1)
--spring    cubic-bezier(.34,1.56,.64,1)   (overshoot spring used for press-scale)
--f-ui      -apple-system / SF Pro Text      -> SwiftUI .system(...)
--f-title   -apple-system / SF Pro Display   -> SwiftUI .system(...) (Display optical size)
```
For SwiftUI, approximate `--spring` with `.timingCurve(0.34, 1.56, 0.64, 1, duration:)` (SwiftUI accepts control points > 1). `--ease` maps to `.timingCurve(0.2, 0.8, 0.2, 1, duration:)`.

All player SVG icons are 24x24 viewBox line icons: `fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round` unless noted otherwise. The fill-style play triangle uses `fill: currentColor; stroke: none`.

---------------------------------------------------------------------
## 1. Overview and how it opens

- **Trigger:** any element with `data-play="<itemId>"`, optionally `data-start="0"`. Triggers include the detail-page main button "Assistir"/"Continuar", the detail-page link "Do começo" (data-start=0), the hero slide button, and the "Continue assistindo" cards.
- `play(id, {start})`:
  1. `GET /jf/Items/{id}?userId={userId}`. On 404/405 it falls back to `GET /jf/Users/{userId}/Items/{id}`. On failure it shows the toast **"Não consegui abrir este filme."**
  2. If a Chromecast session is connected, it casts instead (desktop Chrome only, not relevant on iPhone).
  3. `ms = item.MediaSources[0]`. If there is none, toast **"Este filme não tem arquivo de vídeo."**
  4. Takes the audio/subtitle selection from `getSel(item)` (see §9) and creates a new PlaySessionId: a random UUID without dashes (32 hex characters).
  5. Sets the title text (`#pTitle`) to `item.Name`.
  6. Shows the player as a **full-screen fixed overlay**: `position:fixed; inset:0; z-index:60; background:#000`. That puts it above the topbar (z30), tab bar (z35) and castbar (z50); only the toast (z80) sits above it. Body scroll is locked with `overflow:hidden`. `user-select:none; touch-action:manipulation`.
  7. The **curtain** starts closed (class `is-open` removed). A fallback timer adds `is-open` after **3500 ms** no matter what.
  8. Builds the tracks menu, then `startAt = start ?? resumeSec(item)`, then `loadSource(startAt)`, then `diag('start')`, then `POST /Sessions/Playing`, then starts the 10 s progress interval, then `wake()`.
- **Orientation:** the web app does **not** lock or rotate the in-page player on iPhone. The overlay simply follows the device orientation. `screen.orientation.lock('landscape')` is only attempted after `requestFullscreen()`, which iPhone Safari does not support. So on iPhone, the "Tela cheia" button calls `video.webkitEnterFullscreen()` and **hands off to the native iOS AVPlayer UI**. The code comment reads: "no iPhone usa o player nativo do iOS (que gira a tela sozinho)". This is why the user perceives "no own player". The native rebuild should keep the custom overlay in full screen, support landscape (auto-rotate, or rotate on open), and not hand off to AVPlayerViewController.
- There is **no in-player resume prompt**. The resume choice lives on the detail page (see §12). The player itself starts directly at `startAt`.

---------------------------------------------------------------------
## 2. Layer tree (z-order, back to front)

```
section.player  (fixed, inset 0, #000)
├─ video               object-fit: contain, bg #000, 100% x 100%   (z auto)
├─ .player__shade      gradient scrim, pointer-events none          (z auto, after video)
├─ .curtain            black + breathing OTA logo                    z 2
├─ .skipfx--l / --r    double-tap ripple panels                      z 2
├─ .player__top        top bar (close pill | tracks/cast/fullscreen) z 5
├─ .player__center     back10 | play/pause | fwd10                   z 3
├─ .player__spinner    loading ring, centered                        z 4
└─ .player__bottom     title + scrubber + times                      z 3
(toast #toast is outside the player, fixed, z 80)
```
Because of this z-order, **the controls draw on top of the black curtain** while it is still closed. The spinner (z4) sits exactly at screen center, over the curtain logo, which is also centered. That matches the real behavior: during the first seconds you see the black curtain, the red breathing OTA logo, the spinner ring over it, the ±10 buttons flanking it, and the top and bottom bars.

---------------------------------------------------------------------
## 3. Shade (scrim)

```css
background: linear-gradient(to bottom,
  rgba(0,0,0,.6) 0%, rgba(0,0,0,.1) 22%, rgba(0,0,0,.1) 60%, rgba(0,0,0,.75) 100%);
transition: opacity .35s;          /* fades out with the controls when idle */
```
It covers the whole player, not just the video rect.

---------------------------------------------------------------------
## 4. Curtain (opening screen)

```css
.curtain { position:absolute; inset:0; z-index:2; display:grid; place-items:center;
  background:#000; pointer-events:none; transition: opacity .7s var(--ease) .1s; }
.curtain .ota { font-size: clamp(64px, 9vw, 110px); animation: breathe 1.6s ease-in-out infinite; }
.player.is-open .curtain { opacity: 0; }
@keyframes breathe { 50% { transform: scale(.94); opacity: .7; } }
```
- **Logo:** the OTA mark in #E0121C. Height = font-size; width = height x 740/460. On a 390 px wide iPhone, 9vw = 35 px, so the clamp gives 64 px tall by about 103 px wide. In landscape at 844 px, 9vw = 76 px, so about 76 x 122 px.
- **Breathe:** 0% → 50% → 100% goes scale 1 → .94 → 1 and opacity 1 → .7 → 1. Duration 1.6 s, ease-in-out, infinite.
- **Opening:** `is-open` is added on the first `canplay` event, the first `playing` event, or after the 3500 ms fallback. The curtain then fades to opacity 0 over 0.7 s with `--ease`, after a 0.1 s delay. It stays in the tree with opacity 0.
- On every new `play()`, `is-open` is removed again, so the curtain is back. Changing the audio track does NOT close the curtain, because `loadSource` does not remove `is-open`.
- With prefers-reduced-motion, the curtain is `display:none` and all animations and transitions are off.
- Logo vector: viewBox `30 170 740 460`. Three paths, all filled #E0121C; paths 1 and 3 use the evenodd fill rule. The same artwork is in `img/ota.svg`.
```
P1 (O, evenodd): M80 330C150 312 250 300 300 305C345 310 365 350 362 410C358 500 300 610 205 618C120 622 60 520 42 420C35 370 45 340 80 330ZM172 445C190 435 225 428 233 440C240 455 222 492 205 495C185 498 165 475 168 455Z
P2 (T): M360 178H540Q585 178 585 222V262Q585 305 545 308H522V430C522 480 490 497 448 497C405 497 375 478 375 430V308H358Q315 305 315 262V222Q315 178 360 178Z
P3 (A, evenodd): M600 318C612 307 640 305 660 315C678 324 685 340 690 355L757 568C767 603 742 621 714 619C692 617 678 605 670 592L652 582C642 574 612 574 600 582L588 597C575 615 555 621 535 619C505 614 488 592 497 567L570 345C577 333 588 325 600 318ZM612 428C622 418 640 420 645 432L653 465C655 474 645 478 630 477L605 476C596 475 594 468 597 460Z
```

---------------------------------------------------------------------
## 5. Top bar (`.player__top`, z5)

```css
position:absolute; top:0; left:0; right:0; display:flex; justify-content:space-between; align-items:flex-start; gap:12px;
padding: max(14px, safe-top) max(16px, safe-right) 0 max(16px, safe-left);
transition: opacity .3s, transform .3s var(--ease);
idle: opacity 0; transform: translateY(-8px); pointer-events none
```
On iPhone portrait the top inset is the safe area (47 pt on notch phones, 59 on Dynamic Island phones); the sides are 16. In landscape the sides use the safe insets (about 47 to 59 on the notch side) and the top is 14.

**Pill group (`.pgroup`), used twice:**
```css
display:flex; align-items:center; gap:2px; padding:4px; border-radius:999px;
background: rgba(36,32,33,.55); backdrop-filter: blur(22px) saturate(1.6);
```
SwiftUI equivalent: Capsule() with `.ultraThinMaterial`-like blur at radius 22 and saturation 1.6, plus a fill of rgb(36,32,33) at 55%. There is no border and no shadow. Pill height = 42 + 2x4 = **50 pt**.

**Button (`.pbtn`):** 42x42 circle, no background. Icon 22x22, stroke 2, color #EEF0F8. Pressed: `scale(.88)` with `transform .2s var(--spring)`. Hover background rgba(255,255,255,.14) does not apply on iPhone.

**Left pill:** one button.
- `#pBack`, aria "Fechar o filme". Icon is an X: `M6 6l12 12M18 6 6 18`. Action: closePlayer() (§14).

**Right pill, left to right:**
1. Volume slider (`label.volume`): **hidden on touch devices** (`@media (hover:none){.volume{display:none}}`). Skip it on iOS. For reference: speaker icon `M4 9v6h4l5 4V5L8 9zM16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12` at 21 px, stroke 1.9; slider 86 px wide; value saved in localStorage `cine.vol`.
2. `#pTracksBtn`, aria "Áudio e legendas" (opens the menu in §10). **Hidden when the item has ≤1 audio track AND no text subtitles.** Icon (speech bubble with lines):
   `M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z` + `M7 10h4M13 10h4M7 13.5h7`
3. `#pCast`, aria "Transmitir na TV". Hidden unless the Google Cast framework is available (desktop/Android Chrome only), so it is never visible on iPhone Safari. Icon: `M2 16.5a5.5 5.5 0 0 1 5.5 5.5M2 12.5a9.5 9.5 0 0 1 9.5 9.5M2 20.5a1.5 1.5 0 0 1 1.5 1.5M4 8V5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H15`. The natural native equivalent is AirPlay (AVRoutePickerView) in this slot; the web app has no AirPlay button.
4. `#pFull`, aria "Tela cheia". Icon (four corners): `M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5`. On iPhone it opens the native iOS full-screen player (see §1). Natively, use it to toggle landscape/fill instead.

So on iPhone the right pill is [tracks][fullscreen], 94 pt wide, or just [fullscreen], 50 pt.

There is **no** title or subtitle text in the top bar. The title is in the bottom bar.

---------------------------------------------------------------------
## 6. Center controls (`.player__center`, z3)

```css
position:absolute; left:50%; top:50%; transform:translate(-50%,-50%);
display:flex; align-items:center; gap: clamp(34px, 9vw, 110px);
pointer-events:none (buttons: auto); transition: opacity .3s;
idle: opacity 0, buttons pointer-events none
```
- Gap: about **35 pt** in portrait at 390 wide and about **76 pt** in landscape at 844 wide.
- **Round buttons (`.pbig`):**
```css
border-radius:50%; background: rgba(36,32,33,.45); backdrop-filter: blur(18px); color:#EEF0F8;
transition: transform .2s var(--spring), background .2s, opacity .2s;
:active { transform: scale(.86); }
```
- **Sizes:**
  - Default: skip 62, play 84.
  - At **max-width 560 (iPhone portrait): skip 56x56, play 76x76.**
  - At **max-height 500 (iPhone landscape): skip 52x52, play 68x68.** This rule comes later in the CSS and wins.
  - Icon sizes do not change: skip icons 32x32 at stroke 1.9; play/pause icon 40x40 at stroke 2.6.
- **Buttons, left to right:**
  1. `#pBack10`, aria "Voltar 10 segundos". Circular arrow, counter-clockwise: `M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7`, plus the text "10" inside: `<text x="12.4" y="15.2" text-anchor="middle">`, filled, no stroke, font 700 at 6.4 viewBox units. At 32 pt that renders as about 8.5 pt bold system font. Action: skip(-10) then wake().
  2. `#pPlay` (`.pbig--play`), aria "Pausar" while playing and "Continuar" while paused. Two glyphs, swapped by the `is-paused` class on the player:
     - pause (shown while playing): two stroked bars `M8.5 5v14M15.5 5v14`, stroke 2.6, round caps
     - play (shown while paused): filled rounded triangle `M8 5.5v13a1 1 0 0 0 1.5.86l10.6-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z`
     - Action: toggle play/pause. The swap is instant, with no cross-fade.
     - While loading (`is-loading`): `opacity:0; pointer-events:none`, fading over 0.2 s. The spinner takes its place.
  3. `#pFwd10`, aria "Avançar 10 segundos". Mirrored arrow: `M20.5 12a8.5 8.5 0 1 1-2.8-6.3l2.8 2.5M20.5 3.5v4.7h-4.7`, text "10" at x=11.6, y=15.2. Action: skip(+10) then wake().
- Both skip buttons also fire the side ripple (§8).

### Loading spinner (`#pSpin`, z4)
```css
.spinner { width:46px; height:46px; border-radius:50%; border:3.5px solid rgba(238,240,248,.2);
  border-top-color: #E0121C; animation: spin .8s linear infinite; }   /* 360° per 0.8 s */
position:absolute; left:50%; top:50%; margin:-23px 0 0 -23px;  display:none -> block when .is-loading
```
SwiftUI version: a full circle stroked at 3.5 pt in #EEF0F8 at 20% opacity, plus a quarter arc (top quadrant, butt ends, as with a CSS border) in #E0121C, rotating linearly at 0.8 s per turn. The **spinner is NOT hidden by idle**, so it stays visible when the controls auto-hide.
- `is-loading` is added at the start of `loadSource()` and on the video `waiting` event.
- It is removed on `canplay`, on `playing`, and on `error` (non-HLS.js path).

---------------------------------------------------------------------
## 7. Bottom bar (`.player__bottom`, z3)

```css
position:absolute; left:0; right:0; bottom:0; display:grid; gap:4px;
padding: 0 max(22px, safe-right) max(18px, safe-bottom) max(22px, safe-left);
transition: opacity .3s, transform .3s var(--ease);
idle: opacity 0; translateY(8px); pointer-events none
```
Portrait iPhone: side padding 22, bottom padding 34 (the home-indicator inset). Landscape: bottom about 21; sides use the safe insets, at least 22.

Rows, top to bottom:

1. **Title** `#pTitle`: `item.Name` only, with no year or subtitle line.
   ```css
   font: 700 17px/1.25 SF Pro Display;  margin-bottom:4px (plus the 4px grid gap)
   text-shadow: 0 1px 8px rgba(0,0,0,.6);  single line, ellipsis;  color #EEF0F8
   ```
2. **Scrubber** (`.seek__track`): 24 pt tall touch row, with the track centered vertically.
   - Track: 6 pt tall, capsule radius 999.
   - Three visual layers, back to front:
     a. Base (unbuffered, unplayed): white at 12% (`inset box-shadow rgba(255,255,255,.12)` across the full width).
     b. **Buffered** `#pBuf`: rgba(255,255,255,.32), from x=0 to `buffered.end(last)/duration`. The 12% base sits above it, so the buffered area reads as about 40% white.
     c. **Played** fill: #E0121C from 0 to `currentTime/duration`.
   - **Thumb:** 16x16 circle in #EEF0F8, `box-shadow 0 1px 6px rgba(0,0,0,.5)`, centered on the track. While being dragged it scales to **1.3** with `transform .2s var(--spring)`.
   - Range is 0 to 1000, step 1. The value is `currentTime/duration*1000` and is only written when not dragging.
   - Duration source: `video.duration`, falling back to `RunTimeTicks/1e7`.
   - Dragging (`input` event) sets `dragging=true`, repaints the fill, and sets the current-time label to the scrubbed time. The remaining-time label is NOT updated while dragging.
   - Release (`change` event) sets `dragging=false` and seeks to `value/1000*duration`.
   - Quirk: `timeupdate` keeps overwriting the current-time label while dragging, so it flickers. The native version should show the scrub position consistently while dragging.
   - Buffered is computed from the last buffered range only, and only on the `progress` event.
3. **Times** (`.seek__times`): flex, space-between.
   ```css
   font: 600 12px/1 SF Pro Text; font-variant-numeric: tabular-nums (.monospacedDigit()); color rgba(238,240,248,.82)
   ```
   - Left `#pCur` shows the current time. Initial text "0:00".
   - Right `#pLeft` shows **remaining** time with a leading hyphen-minus: "-1:42:07". Initial text "-0:00".
   - Format `clock(sec)`: floor the seconds; if there are hours, `H:MM:SS`, otherwise `M:SS`. Minutes are not zero-padded when there are no hours (examples: "0:00", "9:05", "1:02:03").

There is no speed control, no PiP button, no chapters, no "pular abertura" (skip intro) and no next-episode UI. iOS PiP is only available inside the native full-screen handoff.

---------------------------------------------------------------------
## 8. Double-tap seek ripple (`.skipfx`, z2)

```css
.skipfx { position:absolute; top:0; bottom:0; width:38%; pointer-events:none; opacity:0;
  display:grid; place-content:center; justify-items:center; gap:4px; font: 700 14px SF Pro Text; color #EEF0F8 }
.skipfx--l { left:0;  border-radius: 0 50% 50% 0 / 0 50% 50% 0;
  background: radial-gradient(ellipse at left,  rgba(255,255,255,.16), rgba(255,255,255,0) 70%); }
.skipfx--r { right:0; border-radius: 50% 0 0 50% / 50% 0 0 50%;
  background: radial-gradient(ellipse at right, rgba(255,255,255,.16), rgba(255,255,255,0) 70%); }
.skipfx.is-on { animation: skipfx .7s var(--ease); }
@keyframes skipfx { 15% { opacity:1; } 100% { opacity:0; } }
```
- **Shape:** each panel is 38% of the player width and full height. The inner edge is a half-ellipse bulge (a D shape: left panel rounded on its right side, right panel rounded on its left side). The fill is a radial gradient from white 16% at the outer screen edge to transparent at 70%.
- **Content** (vertically stacked, centered, 4 pt gap):
  - Left: double chevron icon `M11 6 5 12l6 6M19 6l-6 6 6 6`, 30x30, stroke 2.2, round.
  - Right: `m13 6 6 6-6 6M5 6l6 6-6 6`, same styling.
  - Below the icon, the text **"10 s"** (with a space).
- **Animation:** 0.7 s with `--ease`. Opacity goes 0 → 1 at 15% → 0 at 100%. Each new skip restarts it, via a reflow trick. The label always reads "10 s" and does not accumulate to "20 s".

---------------------------------------------------------------------
## 9. Gestures and auto-hide (touch)

**Auto-hide (`wake()`):** removes `is-idle`, then schedules hiding after **2800 ms**. When the timer fires it hides only if the video is not paused **and** the tracks menu is closed.
- When idle, the top bar, bottom bar, center group and shade go to opacity 0 and pointer-events none. Top moves -8 pt, bottom +8 pt. Durations: 0.3 s for top/bottom/center, 0.35 s for the shade.
- `wake()` is called on: play() start, the `playing` event, the `pause` event, the ±10 buttons, and keyboard shortcuts.
- While paused, controls stay visible indefinitely.
- Pressing play/pause or a top button does not itself call wake(). Play/pause triggers wake indirectly through the playing/pause events.

**Tap handling** on the player surface (taps on buttons, inputs, labels or the menu panel are ignored):
- If the tracks menu is open, the tap only closes it.
- Zones by tap x: **left < 36% width**, **right > 64%**, center otherwise.
- Second tap on the **same side** zone within **330 ms** of the previous tap: `skip(±10)` with the ripple. The single-tap action is cancelled. `lastTap` is updated, so a third quick tap seeks again (tap-tap-tap = -20/-30 s).
- **Single tap:** after a delay of **280 ms in a side zone** (waiting for a possible double tap) or **0 ms in the center zone**, toggle the controls. If idle, call wake(). Otherwise hide immediately (clear the timer, add `is-idle`).
- A single tap never toggles playback on touch. Only the center button does.
- There are no swipe gestures (no brightness, volume or swipe-seek) and no pinch-to-zoom.
- The web version's mouse behavior (click = play/pause, double-click = full screen) does not apply on iPhone.

**`skip(sec)`:** `currentTime = clamp(currentTime + sec, 0, duration)`. Fires the left ripple when sec < 0 and the right ripple otherwise.

**Keyboard (low priority):** Space or K toggles playback; ←/→ seek -10/+10 s with no ripple; F full screen; M mute; Escape closes the player (when not in browser full screen). Each of these calls wake().

---------------------------------------------------------------------
## 10. Tracks menu ("Áudio e legendas") (`#pTracks`)

Opened by `#pTracksBtn`. Tapping the button toggles the menu and sets aria-expanded; its tap does not reach the player handler.

**Panel:** absolute, anchored under the button: `top: calc(100% + 12px); right: 0`.
```css
min-width:280px; max-height:60vh; overflow:auto;
background: rgba(30,23,25,.92); border:1px solid rgba(238,240,248,.12); border-radius:16px;
backdrop-filter: blur(24px) saturate(1.6); padding:6px; box-shadow: 0 22px 60px rgba(0,0,0,.55); z-index:40;
animation: pop .22s var(--ease);   /* from { opacity:0; transform: scale(.96) translateY(-4px) } */
```
**Content**, built by `buildTracksMenu()`:
- Audio section, only when there are >1 audio tracks:
  - Header **"Áudio"**.
  - One row per audio stream, label `trackName(a)`.
- Subtitle section, only when there are ≥1 text subtitles:
  - Header **"Legendas"**.
  - First row **"Sem legendas"** (index -1).
  - One row per subtitle, label `trackName(s)`.
- Header style (h3): `font: 700 12px/1 system; letter-spacing:.08em; text-transform:uppercase; color:#A99EA1; margin: 12px 14px 4px` (renders as "ÁUDIO" and "LEGENDAS").
- Row (button): full width, left aligned, `padding: 11px 14px 11px 38px; border-radius:10px; font-size:15px; weight 400`.
- **Selected row:** weight 700, plus a **checkmark** drawn as an 11x6 box with left and bottom borders of 2.5 pt in #E0121C, rotated -45°, positioned at left 15 pt, vertically centered (margin-top -5). In SwiftUI, a red stroked "check" path of about 11x6 at x=15.
- Pressed and hover backgrounds are not used on iPhone. The hover color is rgba(238,240,248,.14) if you want a pressed state.

**Behavior:**
- Choosing a subtitle sets `P.sub` and the per-movie selection, rebuilds the menu and calls `applySubs()`. Only the displayed text track changes: there is no reload and no report call; the next Progress report carries the new SubtitleStreamIndex.
- Choosing an audio track that differs from the current one:
  1. `setAudio()`. The forced-subtitle rule: if the current subtitle is off or a forced track, switch to the forced subtitle that matches the new audio language, or to -1 if there is none.
  2. Rebuild the menu.
  3. Remember `at = currentTime`.
  4. If the mode was Transcode: `DELETE /jf/Videos/ActiveEncodings?deviceId={deviceId}&playSessionId={oldPsid}` (fire and forget).
  5. Create a **new PlaySessionId**.
  6. `loadSource(at)`, which reloads the stream (the spinner shows; the curtain does not come back).
  7. `POST /Sessions/Playing` with the new session. No Stopped report is sent for the old session.
- The panel closes after any choice. Tapping anywhere else (player surface or document) also closes it.
- While the panel is open, auto-hide is suspended. After a choice, nothing calls wake(), so the controls stay up until the next tap.

**Track labels (Portuguese, exact):**
- `langLabel(code)`, case-insensitive map: por, pt, pt-br → "Português"; eng, en → "Inglês"; spa, es → "Espanhol"; fre, fra → "Francês"; jpn → "Japonês". Any other code is shown upper-cased; a missing code shows "Desconhecido".
- Audio label: `[lang, ch].join(' · ')`, where ch is "5.1" for ≥6 channels, "estéreo" for 2, `"N canais"` for any other count, and omitted when unknown. Examples: "Português · 5.1", "Inglês · estéreo".
- Subtitle label: `[lang, kind].join(' · ')`, where kind is "só falas estrangeiras" when IsForced, "para surdos" when IsHearingImpaired or when /sdh|cc/i matches Title + DisplayTitle + Path, and omitted otherwise. Example: "Português · só falas estrangeiras".
- The separator is " · " (U+00B7 with a space on each side).

---------------------------------------------------------------------
## 11. Default track selection (`getSel`), cached per movie in memory

- Audio: the first Portuguese track (language matching `^(por|pt|pt-br)$`, case-insensitive) whose codec matches /aac|mp3/. Otherwise any Portuguese track, otherwise the track with IsDefault, otherwise the first audio track, otherwise `ms.DefaultAudioStreamIndex`.
- Subtitle: the forced subtitle (`IsForced`) whose Language equals the chosen audio's Language, otherwise -1 (off).
- The detail page's "Áudio e legendas" pills write into the same selection object, so the player starts with whatever the user picked there. The selection persists for the session (in memory, not in localStorage).

---------------------------------------------------------------------
## 12. Resume ("continuar de onde parou")

- `resumeSec(m) = (!UserData.Played && UserData.PlaybackPositionTicks > 0) ? ticks/1e7 : 0`.
- There is no dialog. The detail page decides:
  - The main white button reads **"Continuar"** when there is a resume position and **"Assistir"** otherwise, with the play icon. It plays from the resume position.
  - Under it, the line `.dhero__resume` (600, 14 px, rgba(238,240,248,.82), flex-wrap, gap 6/12):
    - a 4 pt progress bar: track rgba(238,240,248,.32), fill #E0121C, flex 1, 60 to 160 pt wide;
    - the text **"Faltam {runtime}"**, where runtime is "1h 05min" or "47min";
    - a link button on the right **"Do começo"** with the restart icon `M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7` (17 pt). It plays with start = 0.
  - The home "Continue assistindo" cards play from the resume position, with aria "Continuar {Name}, faltam {runtime}".
- In the player, the initial seek happens on `loadedmetadata` by setting `currentTime = startAt` (direct MP4 or native HLS). HLS.js uses `startPosition` instead.
- Reports use `PositionTicks = currentTime > 1 ? currentTime : startAt`, so an early Stopped never wipes the saved progress.

---------------------------------------------------------------------
## 13. Stream URL, subtitles, playback engine

All requests go to the same origin under `/jf` (the Jellyfin reverse proxy). The token is passed as the query param `ApiKey` (URL-encoded) on media URLs.

**Direct play** when `canDirect(ms, audio)` is true:
- `ms.Container` matches /mp4|m4v|mov/;
- the first Video stream has Codec == "h264";
- the **first** audio stream's codec matches /aac|mp3/;
- the selected audio is that first audio stream.
```
GET /jf/Videos/{itemId}/stream.mp4?static=true&mediaSourceId={ms.Id}&ApiKey={token}
PlayMethod = "DirectPlay"
```
**Otherwise, HLS transcode:**
```
GET /jf/Videos/{itemId}/master.m3u8?mediaSourceId={ms.Id}&ApiKey={token}&DeviceId={deviceId}&PlaySessionId={psid}
    &AudioStreamIndex={audioIndex}&VideoCodec=h264&AudioCodec=aac&TranscodingMaxAudioChannels=2
    &SegmentContainer=ts&MinSegments=1&BreakOnNonKeyFrames=True
PlayMethod = "Transcode"
```
- On iOS the web app sets `video.src` to the m3u8 directly (native HLS). HLS.js 1.5.13 is only a fallback for other browsers (`maxBufferLength: 40`, `startPosition`). AVPlayer plays both URLs as-is.
- `<video playsinline preload="auto" crossorigin="anonymous">`. Autoplay: `video.play()` right after setting the source. If that is rejected, the player gets `is-paused` (the play glyph shows) and sends `diag('play-blocked')`.
- On every `loadSource`, the previous source is torn down (pause, remove src, remove tracks) and `is-loading` is set.

**Subtitles:** only text subtitles are used (`Type=="Subtitle" && IsTextSubtitleStream !== false`); image subtitles such as PGS are excluded. Each one is added as a WebVTT side track:
```
GET /jf/Videos/{itemId}/{ms.Id}/Subtitles/{streamIndex}/0/Stream.vtt?ApiKey={token}
```
- Track language: por/pt → "pt-BR", eng/en → "en", spa → "es", otherwise the raw code, or "und" if there is none.
- On `loadedmetadata`, the track whose index equals `P.sub` is set to "showing" and all others to "disabled".
- **Cue styling:**
  ```css
  video::cue { font-family: system UI; font-size: clamp(18px, 2.6vw, 34px); background: rgba(0,0,0,.55); }
  ```
  That gives 18 pt in portrait at 390 wide and about 22 pt in landscape at 844 wide. Text is white, the default regular weight, on a 55% black box per line. Native: parse the VTT and render it in an overlay above the video and below the controls (or use AVPlayer legible media options with an AVTextStyleRule that matches).

---------------------------------------------------------------------
## 14. Jellyfin playback reporting

Auth header on every API call:
```
Authorization: MediaBrowser Client="Cine Capsula", Device="Navegador", DeviceId="{deviceId}", Version="1.0.0", Token="{token}"
Content-Type: application/json   (when there is a body)
```
`deviceId` is a random 32-hex ID kept in localStorage `cine.device`. Any 401 triggers logout.

Body, the same for all three calls:
```json
{ "ItemId": "...", "MediaSourceId": "...", "PlaySessionId": "{psid}",
  "PositionTicks": floor(at*1e7), "IsPaused": video.paused, "CanSeek": true,
  "PlayMethod": "DirectPlay"|"Transcode", "AudioStreamIndex": n, "SubtitleStreamIndex": n|-1 }
```

| When | Call |
|---|---|
| after loadSource on open; also after an audio switch (with the new psid) | `POST /jf/Sessions/Playing` |
| every **10 000 ms** while not paused (setInterval) | `POST /jf/Sessions/Playing/Progress` |
| on every `pause` event | `POST /jf/Sessions/Playing/Progress` |
| close (X / Escape / ended / switching to cast) | `POST /jf/Sessions/Playing/Stopped` (awaited) |
| page hide / app backgrounded (`pagehide`) | `POST /jf/Sessions/Playing/Stopped` with `keepalive: true` |

- Errors are swallowed silently.
- On close, when the mode was Transcode, there is an extra call: `DELETE /jf/Videos/ActiveEncodings?deviceId={deviceId}&playSessionId={psid}`.

**closePlayer():**
1. clear the interval;
2. await Stopped;
3. (DELETE ActiveEncodings when transcoding);
4. destroy hls;
5. pause and clear the source;
6. exit full screen;
7. hide the overlay and unlock body scroll;
8. `P.item = null`;
9. **invalidate the movie cache and re-render the current route**, so the progress bars and "Continue assistindo" refresh.

The overlay simply disappears: there is no closing animation.

---------------------------------------------------------------------
## 15. End of movie

`ended` → closePlayer(). The overlay closes immediately and returns to the page it came from (usually the detail page, re-rendered). There are **no credits detection, no "next" suggestion and no auto-play of anything else**. Jellyfin marks the item Played from the Stopped position.

---------------------------------------------------------------------
## 16. Errors and toasts (there is no error overlay)

| Situation | Toast text (exact) |
|---|---|
| item fetch failed | "Não consegui abrir este filme." |
| no MediaSources | "Este filme não tem arquivo de vídeo." |
| `<video>` error (native path) | "O vídeo não carregou. Veja se o Time Capsule está ligado." (also removes is-loading; the curtain still opens at 3.5 s) |
| HLS.js script failed to load (non-iOS) | "Não consegui carregar o tocador para esse áudio." |

**Toast style:**
```css
position:fixed; left:50%; top: calc(70px + safe-top); transform:translateX(-50%); z-index:80;
background: rgba(30,23,25,.9); backdrop-filter: blur(20px); border:1px solid rgba(238,240,248,.12);
padding:12px 20px; border-radius:999px; box-shadow: 0 14px 40px rgba(0,0,0,.5);
font: 600 15px system; color #EEF0F8; max-width: calc(100% - 32px);
animation: toast-in .4s var(--spring);  /* from { opacity:0; transform: translate(-50%,-10px) scale(.94) } */
```
It auto-dismisses after 3600 ms by disappearing instantly, with no exit animation. A new toast replaces the current one.

---------------------------------------------------------------------
## 17. Client diagnostics: `POST /api/log`

```js
fetch('/api/log', { method:'POST', keepalive:true, body: JSON.stringify({
  ev, mode: P.mode,                                   // "DirectPlay" | "Transcode" | null
  src: currentSrc.replace(/ApiKey=[^&]+/, '').slice(0,120),   // token stripped (param name too), max 120 chars
  err: video.error && { code, msg },                  // null when no error
  rs: video.readyState, ns: video.networkState, ...extra }) })
```
- There is no auth header and no Content-Type (the body is sent as a text/plain JSON string). Failures are ignored. The server writes these entries to acessos.log.
- `src` is the same-origin relative URL, e.g. "/jf/Videos/…".

Events:
- `start` sent right after loadSource on open, with extra `{ hlsNative: canPlayType('application/vnd.apple.mpegurl'), mp4: canPlayType('video/mp4; codecs="avc1.640028, mp4a.40.2"'), at: round(startAt) }`. canPlayType returns "", "maybe" or "probably".
- `playing` sent on the first `playing` event after each loadSource, with `{ t: round(currentTime) }`.
- `play-blocked` sent when the play() promise rejects, with `{ name: error.name }` (e.g. "NotAllowedError").
- `video-error` sent on the `<video>` error event.

Native mapping: rs/ns can be approximated from AVPlayerItem.status and playback-likely-to-keep-up; `err.code`/`msg` from AVPlayerItem.error (domain/code, localizedDescription); hlsNative="probably" and mp4="probably".

---------------------------------------------------------------------
## 18. Accessibility strings (aria, Portuguese, exact)

- Region: "Reprodutor".
- Close: "Fechar o filme".
- Volume label: "Volume".
- Tracks button: "Áudio e legendas".
- Cast button: "Transmitir na TV".
- Full screen: "Tela cheia".
- Back 10: "Voltar 10 segundos".
- Play button: "Pausar" while playing, "Continuar" while paused.
- Forward 10: "Avançar 10 segundos".
- Scrubber: "Posição do filme".

---------------------------------------------------------------------
## 19. Reference geometry, iPhone 390x844 portrait (Dynamic Island, safe area 59 top / 34 bottom)

- **Video:** a 16:9 film is letterboxed to 390x219, centered (y about 312 to 531). The shade covers the full screen.
- **Top:**
  - Close pill 50x50 at x=16, y=59.
  - Right pill [tracks][fullscreen] 94x50, right edge at x=374, y=59.
- **Center:**
  - Row width 56+35+76+35+56 = 258 pt, centered at (195, 422).
  - The spinner (46) takes the place of the 76 pt play button while loading.
- **Bottom** (from the bottom up):
  - 34 bottom padding;
  - times line 12;
  - 4 gap;
  - scrubber row 24 (6 pt track);
  - 4 gap;
  - title about 21 pt line plus a 4 pt margin.
  - Side padding 22.
- **Landscape 844x390:**
  - pbig 52 and 68, gap about 76.
  - Cues about 22 pt.
  - Top padding 14; sides use the safe insets.
  - Bottom padding max(18, 21) = 21.

---------------------------------------------------------------------
## 20. Edge cases and quirks to preserve or fix deliberately

1. **Curtain:** it never stays more than 3.5 s; controls render on top of it, and the spinner overlaps the logo.
2. **Autoplay rejected:** the player shows the paused state with the curtain still up until the 3.5 s fallback.
3. **Pausing:** a Progress report goes out immediately, and the controls stay visible indefinitely.
4. **Play/pause button:** it is hidden while loading, including mid-playback stalls (the `waiting` event).
5. **Audio switch:** it reloads the whole stream at the current position with a new PlaySessionId. The old session is not reported as Stopped (only the transcode is killed when there was one).
6. **Subtitle switch:** it is client-side only, with no reload.
7. **Track button:** it is hidden if there is ≤1 audio and no text subtitles. The audio section is hidden if there is ≤1 audio.
8. **Scrubber while dragging:** *(SUPERADO pela ATUALIZAÇÃO 2026-12-02 (2), P3: agora há balão de tempo e área de 44 pt.)* the current-time label flickers (a web bug). Native: show the scrub time steadily and optionally a thumbnail-free time bubble. The web app has no bubble.
9. **Seek clamp:** skip clamps to [0, duration]. The ArrowRight shortcut does not clamp.
10. **Ending:** *(SUPERADO pela ATUALIZAÇÃO 2026-12-02 (2), P1/P2: agora há o cartão "Próximo" nos filmes de saga.)* the movie end closes the player immediately; there is no up-next.
11. **Backgrounding:** it sends Stopped with keepalive. Reopening restarts from the server resume position because the cache is invalidated on close.
12. **Volume:** *(PiP SUPERADO pela ATUALIZAÇÃO 2026-12-02 (2), P6: agora há Imagem em imagem. Volume e velocidade continuam sem interface no iPhone.)* there is no volume UI on iPhone (hardware buttons only), no speed, and no PiP inside the custom UI.
13. **Reduced motion:** all animations and transitions are off and the curtain is hidden.
14. **Cast (desktop Chrome only):** the "Transmitir na TV" button stops local playback silently (Stopped report) and continues on the TV at the same position.


## Assets needed
- OTA logo vector (curtain): viewBox '30 170 740 460', 3 paths, fill #E0121C (paths 1 and 3 evenodd), file referencia-web/img/ota.svg; path data quoted in spec §4
- Close X icon: M6 6l12 12M18 6 6 18 (24 viewBox, stroke 2, round)
- Tracks/subtitles speech-bubble icon: M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z + M7 10h4M13 10h4M7 13.5h7
- Fullscreen corners icon: M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5
- Cast icon (only if an AirPlay/Cast slot is kept): M2 16.5a5.5 5.5 0 0 1 5.5 5.5M2 12.5a9.5 9.5 0 0 1 9.5 9.5M2 20.5a1.5 1.5 0 0 1 1.5 1.5M4 8V5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H15
- Back-10 icon: M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7 + text '10' at (12.4,15.2), 700 weight, 6.4 units
- Forward-10 icon: M20.5 12a8.5 8.5 0 1 1-2.8-6.3l2.8 2.5M20.5 3.5v4.7h-4.7 + text '10' at (11.6,15.2)
- Play (filled) icon: M8 5.5v13a1 1 0 0 0 1.5.86l10.6-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z
- Pause icon: M8.5 5v14M15.5 5v14 (stroke 2.6, round caps)
- Double-tap ripple chevrons: left M11 6 5 12l6 6M19 6l-6 6 6 6, right m13 6 6 6-6 6M5 6l6 6-6 6 (30pt, stroke 2.2)
- Restart icon for 'Do começo' on detail page: M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7
- Volume icon (web only, hidden on touch): M4 9v6h4l5 4V5L8 9zM16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12
- Fonts: system SF Pro Text/Display only for the player (Anton/DM Mono not used in player)

## Open questions
- On iPhone the web 'Tela cheia' button calls webkitEnterFullscreen and hands off to the native iOS player, and the in-page overlay never forces landscape. Should the native app open the custom player straight into landscape, or follow device rotation and keep the full-screen button only as a rotate/fill toggle?
- Should the native player add AirPlay (AVRoutePickerView) in the cast slot of the right pill? The web Cast button never appears on iPhone.
- iOS PiP and speed control exist only in the native handoff today. Should the custom UI add them, or omit them to match the web reference exactly?
- Known web quirks: the current-time label flickers while scrubbing, the ripple label stays '10 s' on repeated taps instead of accumulating, an audio switch sends no Stopped report for the old PlaySessionId, and nothing calls wake() after a menu choice. Should the native build replicate these or fix them?
- Subtitle rendering: custom VTT overlay (pixel-faithful 18pt on a rgba(0,0,0,.55) box) or AVPlayer legible options with AVTextStyleRule? AVPlayer cannot load the side-loaded VTT for direct MP4 without a custom composition or overlay.
- The curtain overlap (spinner drawn over the centered OTA logo, controls over the black curtain) is the actual web behavior. Keep it as is, or hide the spinner and controls until the curtain opens?
- The /api/log diagnostics endpoint is on the same origin as the web UI (not under /jf). Confirm the base URL the native app should use for /api/log and /api/config.

## CORREÇÕES DO REVISOR (prioridade)
- **§7 Scrubber played-fill color** → The played fill is not drawn as pure #E0121C. The track rule is `.seek__track input[type=range]::-webkit-slider-runnable-track { background: linear-gradient(to right, var(--vermelho) var(--p), transparent var(--p)); box-shadow: inset 0 0 0 100px rgba(255,255,255,.12); }`. An inset box-shadow paints ABOVE the element's own background, so the 12% white wash covers the red fill too, not just the buffered div. The effective played color is about rgb(228,46,55) / #E42E37. To match it natively, draw red #E0121C and then a full-width white 12% capsule on top of both the red and the buffered layer (or fill with #E42E37). The buffered area reads as about 40% white (.32 under .12), as the spec says.
- **§14 / §20.11 Backgrounding claim** → The only handler is `window.addEventListener('pagehide', () => { if (P.item) report('Stopped', { keepalive: true }); })`. There is no visibilitychange handler. On iOS, switching apps or locking the phone does NOT fire pagehide, so nothing is reported. pagehide fires only when the page is unloaded, navigated away from, the tab is closed, or the page enters the bfcache. Also, after a bfcache restore the player is still open and playing under the same psid, and no new /Sessions/Playing is sent. Natively, choose the behavior on purpose: for example, send Progress (IsPaused) when the app goes to background and Stopped when it terminates.
- **Side effects of the `pause` event (missing)** → The pause listener is `pause → add is-paused, aria-label 'Continuar', wake(), report('Progress')`. It fires in three places the spec does not mention. (a) Audio switch: loadSource() calls video.pause() first. If the video was playing, this adds is-paused, shows the controls (wake) and sends an extra POST /Sessions/Playing/Progress with IsPaused:true. Because P.psid was already replaced and report('Playing') runs in the same microtask chain, the order is Playing(new psid) then Progress(new psid). (b) Natural end: the browser fires `pause` before `ended`, so a Progress report goes out just before Stopped. (c) closePlayer: video.pause() runs after P.item=null, so report() returns early and no report is sent. It does still add `is-paused` and schedule a wake timer.
- **Initial play/pause state when reopening** → play() never resets `is-paused` or the aria-label. closePlayer pauses the video, which adds is-paused through the pause event, so every open after the first starts with is-paused set (play-triangle glyph, aria 'Continuar'). It switches to the pause glyph and 'Pausar' only on the first `playing` event. This is visually masked because `.is-loading .pbig--play {opacity:0}` hides the button until canplay/playing. Natively, initialise the state as loading, then follow the actual player state.
- **§20.2 Autoplay rejected: curtain timing is wrong** → The curtain does not wait for the 3.5 s fallback. With preload=auto, `canplay` still fires after the data loads even when play() is rejected, and `canplay` both removes is-loading and adds is-open. So the curtain fades out and the spinner disappears at canplay, revealing a paused first frame with the play triangle (from the `.catch` adding is-paused). The 3.5 s fallback matters only when canplay never arrives (slow network or error).
- **§1 Opening sequence: nothing is shown during item fetch** → `await loadItem(id)` runs BEFORE `playerEl.hidden = false`. While GET /jf/Items/{id} is in flight there is no overlay, spinner or pressed feedback, and the user stays on the detail page. The player (curtain + spinner) appears only after the item JSON arrives. On failure only the toast shows and the player never opens.
- **§9 Controls reappear on every `playing` event** → The `playing` handler calls wake(). `playing` fires again after any rebuffer, for example after a seek causes waiting→playing, a double-tap skip or a scrub that stalls. So while controls are hidden, a seek that needs buffering pops the controls back up for 2.8 s once playback resumes. A seek that plays from buffer without stalling does not. Natively, decide whether to reproduce this; tie it to the AVPlayer timeControlStatus change to .playing.
- **§9 Tap targets that are excluded vs not** → The handler excludes only `e.target.closest('button, input, label, .menu__panel')`. Taps on non-interactive parts of the control layers DO toggle the controls (instantly in the center zone, after 280 ms in a side zone): the title text, the time labels, the bottom bar padding, the 4px padding ring of a .pgroup pill, and the gaps between the center buttons (`.player__center` has pointer-events:none, so those taps reach the player). While idle, all control layers have pointer-events:none, so a tap where a button would be just wakes the controls and does not trigger the button.
- **§10 Closing the tracks menu: precise behavior** → There are two handlers. (1) In the player click handler, a tap on a non-control area of the player with the panel open ONLY closes the panel and returns (no toggle, no wake). (2) The document-level click handler closes `tracksPanel` for any click not inside `.menu`. As a result, tapping another control while the panel is open (±10, play/pause, close X, fullscreen, the scrubber) performs that control's action AND closes the panel in the same tap. Tapping the tracks button toggles the panel (stopPropagation). After an audio choice the panel is hidden only after `await loadSource(at)`. That is effectively immediate on iOS, which has no await inside, but on the HLS.js path it waits for the script to load.
- **§10 Tracks panel anchor geometry** → The panel's containing block is the `.menu` wrapper around the TRACKS BUTTON ONLY (42x42), not the whole right pill. So `right:0` aligns the panel's right edge with the tracks button's right edge, which sits to the left of the fullscreen button. Geometry on a 390x844 portrait iPhone (safe top 59): the pill spans x 280–374, so the tracks button spans x 284–326 and y 63–105. The panel's right edge is at x=326, its top at y=105+12=117, and it is min 280 wide, so it extends left to x≤46. max-height 60vh = 506.4 pt, scrolling. The base `.menu__panel` min-width 230 is overridden by `.tracks{min-width:280px}`. The panel is inside `.player__top` (stacking context z5), so it draws above the center controls (z3) and the spinner (z4).
- **§10 Track row typography (missing line-height/color)** → Rows inherit the body line-height 1.45: 15px × 1.45 = 21.75 line, plus padding 11/11, so each row is about 43.75 pt tall. Text color inherits #EEF0F8. Rows are `display:block; width:100%; text-align:left; border:0; background:none`. Long labels wrap (white-space normal). The h3 headers use line-height 1, so a header is 12 pt tall with margins 12/14/4/14. The first header sits 6 (panel padding) + 12 = 18 pt below the panel top. Rows are role=menuitemradio with aria-checked, and the button has aria-haspopup=true and aria-expanded.
- **§7 Scrubber duration fallback scope** → Only `timeupdate` uses `video.duration || RunTimeTicks/1e7`. The scrubber `input` and `change` handlers use `video.duration || 0` with no RunTimeTicks fallback. If duration is NaN or 0 (metadata not loaded), dragging shows 0:00 and releasing seeks to 0. `progress` (buffered) also uses video.duration only and returns early when it is missing.
- **§14 Audio switch: stale startAt in reports** → After an audio switch, P.startAt is NOT updated to the new position `at`. report() uses `video.currentTime > 1 ? currentTime : P.startAt`, and the report('Playing') sent right after loadSource runs while currentTime is still 0 (metadata not yet loaded). So the new session's Playing report (and the extra pause-triggered Progress) carry the ORIGINAL open position (resume point or 0), not the switch position. The native app should report `at` instead.
- **§6 Spinner geometry and arc ends** → box-sizing is border-box globally (`* { box-sizing: border-box; }`), so 46px is the OUTER diameter including the 3.5px border. A centered stroke therefore sits on a circle of diameter 42.5 (radius 21.25), stroke width 3.5. The red top segment of a CSS border spans the top 90° (from -135° to -45°) with DIAGONAL mitred ends where it meets the side borders, not butt ends. A trim of 0.375→0.625 on a circle whose start is rotated to the left, with butt caps, is close enough. Rotation is 0.8 s per turn, linear, infinite.
- **§16 Toast width quirk on iPhone** → The toast is `position:fixed; left:50%; transform:translateX(-50%)` with auto width. Shrink-to-fit width is limited by the space to the right of left:50%, which is 195 px on a 390 px screen, not by max-width calc(100% - 32px). So the box is at most 195 px wide (about 153 px of text after padding 20+20 and a 1px border). Long messages such as 'O vídeo não carregou. Veja se o Time Capsule está ligado.' wrap to 3–4 lines inside a radius-999 box. Toast text inherits the body font (--f-ui), weight 600, 15px, line-height 1.45, left-aligned. Natively, a single-line or two-line capsule up to screenWidth-32 is the intended look; document this choice explicitly.
- **§9 Keyboard shortcut keys are case-sensitive** → The code checks `k === ' ' || k === 'k'`, `'f'` and `'m'` in lowercase only (Shift+K etc. do nothing). Shortcuts are ignored when focus is in an input or select (`e.target.closest('input, select')`), which includes the focused scrubber. Low priority.
- **§4 Curtain fallback timer handling** → play() calls `clearTimeout(P.curtain)` before setting the new 3500 ms timer, so a stale timer from a previous open cannot open the new curtain early. The timer is never cleared on close. If the player closes and reopens within 3.5 s, the old timer was already cleared by the new play(). The curtain logo `.ota` is `display:block; height:1em; aspect-ratio:740/460; overflow:visible`, with fill currentColor = #E0121C.
- **§20.14 / §5 Cast button visibility source** → `$('#pCast').hidden = !Cast.available` is set on every play(). initCast only runs when `window.isSecureContext && /Chrome|CriOS|Edg\//.test(navigator.userAgent)`. CriOS (Chrome on iOS) passes this UA check, but the Cast framework never reports available there, so the button stays hidden on all iPhone browsers in practice.
## ATUALIZAÇÃO 2026-12-02: proteção do "continuar" (prioridade máxima; vale também para AirPlay/Chromecast)

The website's player (app.js v=22) has this rule, and the native player must implement it exactly.

**Before (bug).** Opening a movie and closing it within seconds, or pressing "Do começo" and leaving, sent Stopped with a position near 0. Jellyfin treats any position under 5% as "not started" and erases the saved resume point.

**State:**
- `resumeAt`: the server's saved position at open (resumeSec(m): 0 if Played). Keep it even when the user chose "Do começo" (start = 0).
- `watched`: seconds actually played in this session. Add each time delta only while not paused and not seeking, and only when the delta is between 0 and 2 s, so seeks never count.
  - On iOS, use a periodic time observer (~0.5–1 s) with timeControlStatus == .playing.
- `startAt`: the requested start position.

**Every position sent** (Playing, Progress, Stopped, and the final report on background/close):
- `raw = currentTime > 1 ? currentTime : startAt`
- `at = (watched < 15 && resumeAt > raw) ? resumeAt : raw`

**Carry-over:** keep `resumeAt` and `watched` across an audio-track switch and across a hand-off from the local player to AirPlay/Chromecast. Do not reset them.

**Verified on the web, 2026-12-02:**
- "Do começo" then close after 4 s → 10:00 is kept.
- "Do começo" then 33 s of real playback, then close → position resets (intended).
- Resume from 10:00, seek to 1:40, close within 15 s → 10:00 is kept.

## ATUALIZAÇÃO 2026-12-02 (2): adições do web

Fonte: o web publicado (2026-12-02: `app.js`, `styles.css`, `index.html`) e o `MUDANCAS.md` ("Para o app de iPhone"). Sem redesenho, sem tokens novos, sem ícone de play gigante. Esta seção vale sobre as anteriores quando houver conflito. **Substitui** §20.8 (agora há balão de tempo), §20.10 (agora há "Próximo") e **§20.12 (agora há Imagem em imagem)**. O comentário "Sem Picture in Picture (player.md §20.12)" do `PlayerModel.swift` deixa de valer.

### P0. Só do PC (NÃO se aplica ao iPhone)
- Atalhos: espaço/K pausa, ←/J e →/L ±10 s, ↑/↓ volume (toast "Volume N%", 900 ms), F tela cheia, M som (toast "Sem som"/"Som ligado", 900 ms), P imagem em imagem, Esc fecha (cartão → menu de faixas → player). Atalhos com Ctrl/Meta/Alt são ignorados.
- A **contagem de 10 s** do cartão "Próximo" (barra que enche, ou "Começa em N s" com Reduzir Movimento) e o avanço automático no fim do filme. No toque a contagem nunca roda: o cartão só tem os botões, e no fim do filme o player fecha como sempre.
- Clique pausa / duplo clique tela cheia, o balão de tempo seguindo o mouse sem clicar, o slider de volume.
- Foco do teclado indo para o play ao abrir e voltando ao botão de origem ao fechar.

### P1. Cartão "Próximo" (`#pNext`, `.menu__panel.nextcard`, `role=group`)
**Quando aparece** (avaliado a cada tique de tempo):
- O filme é de uma saga e tem um próximo: `P.next` = o item seguinte ao atual em `collectionsOf(todos os filmes)` (ordem por ano), calculado em segundo plano depois de abrir (não atrasa o vídeo). Sem próximo, nunca aparece.
- Faltam `≤ max(30, min(180, 0.03 × duração))` segundos (`d - t`). Exemplos: filme de 2 h → 180 s; filme de 1h40 → 180 s; filme de 50 min → 90 s; curta de 10 min → 30 s.
- E: está tocando (não pausado), o dedo não está arrastando a barra, o menu de faixas está fechado, e o cartão está "armado".
- Aparece **uma vez** por filme: ao aparecer, desarma. Voltar na barra para antes do limite esconde o cartão e arma de novo. **Pausar** esconde o cartão e arma de novo (ele volta quando o filme continuar, se ainda estiver no trecho final).
- O cartão não some com os controles ociosos (fica visível mesmo com a interface escondida).
**Conteúdo e medidas (retrato):**
- Superfície dos menus: fundo `rgba(30,23,25,.92)`, borda 1 pt `--linha`, raio 16, desfoque 24 + saturação 1.6, sombra `0 22 60 rgba(0,0,0,.55)`, padding 12.
- Posição: `right max(22, safe-right)`, `bottom max(18, safe-bottom) + 88`; largura `min(340, largura − max(22,safe-left) − max(22,safe-right))`.
- Grade de 2 colunas `112 pt | 1fr`, gap 12, itens centralizados na vertical:
  - Miniatura 16:9 de 112 pt de largura, raio 12, fundo `--breu-3`, imagem `Thumb 480`, senão a larga (Backdrop/Thumb/Primary) 480; sem imagem, a miniatura some.
  - Texto: "Próximo" (600 13, cinza, `margin-bottom 2`) e o título (700 16/1.25, gelo, até 2 linhas).
  - Linha inteira embaixo: `[ Assistir agora ]` (botão branco: altura 50, raio 12, 700 17, padding 0 20, cresce, **sem ícone**) e `Ver créditos` (linkbtn 600 15, padding 6 0, sem quebrar), gap 16.
  - A barra de contagem e o texto "Começa em N s" ficam escondidos no iPhone (são da contagem do PC).
- **Paisagem** (altura ≤ 500): largura `min(300, …)`, uma coluna, gap 10, **sem miniatura**, botão com padding 0 16; e os **controles centrais** (±10 e play) somem (opacidade 0, sem toque) enquanto o cartão está aberto.
**Ações:**
- "Assistir agora" → `advance(user: true)` (P2).
- "Ver créditos" → esconde o cartão (não arma de novo; o filme segue até o fim e fecha como sempre).
**Acessibilidade:** ao aparecer, anunciar (60 ms depois) `"Próximo: {título}."` (`UIAccessibility.post(.announcement)`; no web `#pLive`, `aria-live=polite`). O foco não sai de onde está. O cartão é um grupo com rótulo "Próximo, {título}".

### P2. `advance()`: passar para o próximo filme
1. Se já está avançando, ou não há filme/próximo, não faz nada. (Com Chromecast o web só fecha; **não se aplica**. Com **AirPlay** o nativo avança normalmente, a rota externa continua.)
2. Esconde o cartão, fecha a cortina (a abertura preta com o logo volta).
3. Encerra o filme atual **com a mesma ordem de rede do fechar**: `POST /Sessions/Playing/Stopped` (com a proteção do "continuar": `at = (watched < 15 && resumeAt > raw) ? resumeAt : raw`) e depois, se transcodificava, `DELETE /Videos/ActiveEncodings?deviceId=…&playSessionId=…`.
4. Invalida a lista em cache e abre o próximo como uma reprodução nova: busca o item, `resumeAt = resumeSec(next)`, `watched = 0`, novo PlaySessionId, faixas pela regra P8, começa do ponto salvo do próximo (ou do começo), `Playing` + `Progress` a cada 10 s como sempre. O próximo do próximo é calculado de novo.
5. Se a pessoa estava na página do filme anterior, a página por baixo passa a ser a do novo filme: troca a última rota da pilha da aba de `.movie(anterior)` para `.movie(próximo)` **sem empilhar** (no web `history.replaceState`). Ao fechar o player, a pessoa volta para a página do filme que estava passando.
6. Se a pessoa pediu para fechar no meio do avanço, termina o avanço e fecha. Se o próximo não abrir, fecha o player como sempre (com o toast de erro de sempre).
- O web marca o filme aberto pelo avanço automático para não emendar outro sozinho; no iPhone não há avanço automático, então isso não se aplica.

### P3. Barra de tempo no toque (scrub com balão)
- **Área de toque de 44 pt** de altura (o desenho continua: trilho de 6 pt dentro de uma linha de 24; a área extra é invisível, 10 pt acima e abaixo).
- Encostar o dedo em **qualquer ponto** já leva a bolinha até lá (sem buscar ainda). Arrastar atualiza ao vivo a bolinha, o tempo atual à esquerda (`#pCur`) e o **balão**. **Um único seek ao soltar** (`commitSeek`). (O nativo já busca só no fim; falta o balão e a área de 44.)
- **Balão (`.seek__bubble`)**: texto `clock(fração × duração)` (duração = a do vídeo, senão `RunTimeTicks`); fica 6 pt acima do topo da linha de 24 (`bottom: calc(100% + 6px)`), centralizado no dedo, preso para não sair da barra (`left = clamp(x, meia largura, largura − meia largura)`); padding 4 9, raio 999, fundo `rgba(30,23,25,.9)`, borda 1 pt `--linha`, texto 600 12/1 com algarismos tabulares, gelo 82%. Some ao soltar. Sem acessibilidade (decorativo).
- Enquanto o dedo está na barra, os controles não se escondem; o cartão "Próximo" não aparece.
- Acessibilidade: valor = `"12:30 de 2:21:05"` (`"{clock(t)} de {clock(d)}"`), atualizado a cada 10 s de filme e ao vivo durante o arrasto. As ações ajustáveis do VoiceOver continuam ±10 s.

### P4. Toques duplos somam
- Na lateral (esquerda < 36%, direita > 64% da largura), um toque a menos de 330 ms do anterior no mesmo lado pula 10 s. Cada toque extra rápido no mesmo lado pula **mais 10 s**, e o rótulo do aviso mostra o **total da sequência**: `"10 s"`, `"20 s"`, `"30 s"`…
- Regra: `chain = (mesmo lado da sequência && agora − últimoPulo < 700 ms) ? chain + 10 : 10`; cada pulo é de 10 s; o aviso lateral (`.skipfx`) reinicia a animação de 0,7 s a cada pulo e mostra `"{chain} s"`.
- **700 ms** depois do último pulo, os rótulos voltam a `"10 s"`.
- Os botões ±10 do meio continuam mostrando `"10 s"`.

### P5. Tempo restante ⇄ "termina às" (`#pLeft`)
- O tempo da direita vira um botão: tocar alterna entre `"-1:23:45"` (`"-" + clock(d − t)`) e `"termina às HH:MM"` (agora + restante, pt-BR 24 h com 2 dígitos). Tocar também acorda os controles.
- A escolha fica em `cine.leftmode` (`"left"` padrão / `"end"`), igual para todas as pessoas do aparelho, e volta ao reabrir o player.
- No modo "termina às", o horário se atualiza a cada tique e também a cada 20 s (inclusive pausado, quando o horário "anda").
- Mesmo desenho do texto de hoje (600 12, tabular, gelo 82%). Área de toque invisível inset −14 −12 −18 (≈ 44 pt).
- Acessibilidade: botão cujo rótulo é o próprio texto, com a dica **"Alterna entre o tempo restante e o horário de término"** (`aria-describedby="pLeftHint"` → `accessibilityHint`).

### P6. Imagem em imagem (substitui §20.12)
- Botão novo `#pPip` na pílula da direita do topo, **depois** do de transmitir (AirPlay) e **antes** do de tela cheia: `[faixas] [AirPlay] [PiP] [tela cheia]`. Mesmo `.pbtn` de 42 pt. Ícone (viewBox 24, traço como os outros, sem preenchimento): `rect x=3 y=5 w=18 h=14 rx=2` + `rect x=12 y=11.5 w=6 h=4.5 rx=1`. Rótulo **"Imagem em imagem"**.
- Só aparece se o aparelho tem suporte (`AVPictureInPictureController.isPictureInPictureSupported()`).
- Nativo: `AVPictureInPictureController(playerLayer:)` sobre o `AVPlayerLayer` do `PlayerVideoSurface`. Tocar alterna `start`/`stopPictureInPicture()`. Começa só pelo botão (`canStartPictureInPictureAutomaticallyFromInline = false`, como o web). Falha (`failedToStartPictureInPictureWithError`) → toast **"Não consegui ativar a imagem em imagem."**
- Sessão de áudio `.playback` / `.moviePlayback` (já configurada no início do app; `UIBackgroundModes: audio` já está no `project.yml`).
- O player **continua aberto** durante o PiP (como no web): os relatórios ao servidor seguem normais (Progress a cada 10 s, a proteção do "continuar" vale). Voltar do PiP (`restoreUserInterfaceForPictureInPictureStop`) volta para o player em tela cheia (`completionHandler(true)`).
- **Fechar o player sai do PiP** (parar o PiP antes do teardown).
- **Segundo plano:** com o PiP ativo (ou começando), ir para o fundo **não pausa** o filme (hoje `didEnterBackground` pausa e manda Progress com `IsPaused=true`; essa pausa fica só para o caso sem PiP e sem AirPlay) e o `AVPlayerLayer` continua ligado ao player.
- Limitação conhecida do nativo: a legenda é desenhada por uma view própria (WebVTT), então **não aparece dentro da janelinha** do PiP (no Safari aparece porque usa as faixas de texto do `<video>`). Aceitável nesta versão; anotar.

### P7. Tela de bloqueio e Central de Controle (Media Session → `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`)
- Ao abrir o filme: `MPMediaItemPropertyTitle` = nome do filme; `MPMediaItemPropertyArtist` = **"OTA Cine"**; arte = `Primary maxWidth=420`, senão a larga (Backdrop/Thumb/Primary) `maxWidth=1280` (`MPMediaItemArtwork`); `MPMediaItemPropertyPlaybackDuration` = duração; `MPNowPlayingInfoPropertyElapsedPlaybackTime` = posição; `MPNowPlayingInfoPropertyPlaybackRate` = 1 tocando / 0 pausado.
- Posição/duração/velocidade atualizadas **no máximo 1 vez por segundo** (e na hora em play/pause/seek).
- Comandos ligados: `play` → tocar; `pause` → pausar; `togglePlayPause` → alternar (é o que fones e o botão do iPhone mandam; equivale ao play/pause do web); `skipBackwardCommand` e `skipForwardCommand` com `preferredIntervals = [10]` → `skip(∓10)` + acordar os controles (mostra o aviso lateral); `changePlaybackPositionCommand` → seek para `positionTime`.
- **Sem** `nextTrackCommand` / `previousTrackCommand` (desligados).
- Ao fechar (e ao passar para o próximo, antes de preencher de novo): `nowPlayingInfo = nil` e remover os alvos dos comandos.

### P8. Áudio e legenda lembrados (`getSel` novo)
A escolha por filme continua em memória durante a sessão (o Detalhe e o player compartilham), mas agora o **padrão** de um filme segue esta ordem:
1. **O que foi salvo para este filme** (`cine.sel.<userId>[itemId]`): vale se existe um áudio com o **mesmo Index e o mesmo idioma** (`Language`, nulo = nulo) e, se havia legenda salva, se ela também existe com o mesmo Index e idioma. Aplica o áudio (com a regra da legenda forçada de `setAudio`) e depois a legenda salva (ou `-1` se a salva era "Sem legendas").
2. Senão, **a preferência da pessoa** (`cine.tracks.<userId>`):
   - Áudio: o primeiro com `Language == audioLang` **e** codec AAC/MP3 (`/aac|mp3/`). Só troca se é diferente do padrão e (`canDirect(pa)` **ou** o padrão já não tocava direto), isto é, nunca tira o filme do direct play.
   - Legenda: se `subOn` e `subLang`, a primeira legenda de **texto** com `Language == subLang` e **não forçada**.
3. Senão, a lógica de hoje (§11: português primeiro, forçada no idioma do áudio).
- **Gravar** (`rememberSel`): sempre que a pessoa escolhe uma faixa, no Detalhe ou no menu do player. Grava em `cine.sel.<userId>` `{audio: {index, lang} | null, sub: {index, lang} | null}` (sub null = "Sem legendas"), movendo o filme para o fim e mantendo no máximo 50; e em `cine.tracks.<userId>` `{audioLang, subLang, subOn}`, onde uma legenda forçada conta como **desligada** (`subOn=false`, `subLang=null`).
- A memória em RAM (`selections`) é limpa ao sair e ao entrar (home.md H7). O que está no aparelho fica (é por pessoa).
- A configuração do usuário no Jellyfin nunca é escrita.

### P9. Modal e acessibilidade
- Com o player aberto, o resto do app fica fora do alcance do VoiceOver (no web `inert` em main, topbar, tabbar, castbar e no link de pular, também no toque; `#player` com `role=dialog` e `aria-modal`). Nativo: `.accessibilityAddTraits(.isModal)` no player (ou `accessibilityViewIsModal`) e esconder as camadas de trás (`.accessibilityHidden(true)`) enquanto o player está aberto.
- O botão de play continua com os rótulos "Pausar"/"Continuar".

### P10. Sem mudança (manter exatamente)
- A **proteção do "continuar"** (`guardPos`, `GUARD_SEC = 15`, `resumeAt`, `watched`; seção "ATUALIZAÇÃO 2026-12-02: proteção do continuar"), inclusive na troca de áudio, no AirPlay e no avanço (P2 encerra o anterior com a proteção e começa o próximo com `watched = 0`).
- O fluxo 401 → login. O comportamento do AirPlay. A troca de áudio recarregando o stream com novo PlaySessionId.
- O contrato de argumentos do modo demo (`OTACine/Core/Demo.swift`): só acrescentar chaves novas, nunca mudar as que existem.

### Atualização 2026-12-09: HLS sempre recodifica o vídeo
O link `master.m3u8` leva também `&AllowVideoStreamCopy=false`. Copiando o vídeo, o Jellyfin só corta no quadro-chave e o relógio do HLS fica alguns segundos fora do filme quando começa no meio (troca de áudio, continuar): a legenda (`<track>` VTT) sai da fala. Medido no Devoradores (áudio inglês, início em 1300 s): 2,7 s → 0,0 s.
Custo: o vídeo é codificado no processador (aceleração de hardware do Jellyfin = nenhuma; i5-10400). Duas transmissões ao mesmo tempo: cada uma a ~5,5× o tempo real, processador a 100% enquanto codifica (sem "throttling" o ffmpeg vai até o fim do filme). A reprodução direta (mp4 com o 1º áudio) não muda.