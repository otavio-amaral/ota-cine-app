# SyncPlay: protocol notes (binding for mock, web, iOS)

Sources: jellyfin `master` (identical to tag `v12.4`), `v10.10.7`/`v10.11.11` for diffs, jellyfin-web `master` `src/plugins/syncPlay/`.
**This machine runs Jellyfin 12.4.0 with `EnableLegacyAuthorization=false`** (both `system.xml`). Protocol = 10.10/10.11 plus: `New` returns a body (10.10: 204), a 30 s group-wait timeout, a 60 s catch-up tolerance.

## 1. Auth and sessions

- With legacy auth off the server only takes `Authorization: MediaBrowser Client="…", Device="…", DeviceId="…", Version="…", Token="…"` or the query `?ApiKey=<token>`. **`api_key=`, `X-Emby-Token` and `X-Emby-Authorization` are ignored** (contract §2.1 says `api_key` and §0.3 says `X-Emby-Token`: both fail here; use `ApiKey` and the `Authorization` header).
- A WebSocket upgrade works on **any path** (`/socket` by convention). The `deviceId` query param is **never read**. With only `?ApiKey=`, Client/DeviceId/Device/Version come from the token's device record, meaning the values used at `AuthenticateByName`.
- Session key = `Client + DeviceId + UserId`. SyncPlay messages go to the session that made the REST call. If that session has no socket, **nothing arrives**. So REST must use the same `Client` and `DeviceId` as the login. iOS can also set the `Authorization` header on the `URLRequest` of the socket (do both). Browsers can only use `?ApiKey=`.
- Policies: the whole controller needs `SyncPlayHasAccess` (user `SyncPlayAccess` = `CreateAndJoinGroups`|`JoinGroups`, or already in a group). `New` needs `CreateAndJoinGroups`. `Join`, `List` and `GET /SyncPlay/{id}` need either. Everything else needs `SyncPlayIsInGroup` (user has *any* session in a group). Denied → 403. API keys (no user) → 401.
- **Closing the socket ends the session**, and the server auto-`Leave`s the group (others get `UserLeft`). No `KeepAlive` for 60 s → the socket is disposed (same effect). iOS in background = leaves the group; on return, reconnect and `Join` again.

## 2. WebSocket

Every server message: `{"MessageType":"…","MessageId":"<guid N>","Data":…}`. Client→server: `{"MessageType":"KeepAlive"}`. Exact PascalCase, case-sensitive.
- On connect (and again after 45 s of silence): `{"MessageType":"ForceKeepAlive","Data":60}`. Send `KeepAlive` every `Data/2` s (30 s). The server answers each one with `{"MessageType":"KeepAlive"}`. Ignore that reply.
- `SyncPlayCommand.Data`: `{"GroupId","PlaylistItemId","When","PositionTicks","Command","EmittedAt"}`. `Command` ∈ `Unpause|Pause|Stop|Seek`.
```json
{"MessageType":"SyncPlayCommand","Data":{"GroupId":"3f2a…","PlaylistItemId":"9c1e…","When":"2026-12-06T21:00:01.5123456Z","PositionTicks":36000000000,"Command":"Unpause","EmittedAt":"2026-12-06T21:00:00.512Z"}}
```
- `SyncPlayGroupUpdate.Data`: `{"GroupId","Type","Data"}`, where `Data` depends on `Type`:

| Type | Data |
|---|---|
| `GroupJoined` | `{"GroupId","GroupName","State","Participants":["ota","vi"],"LastUpdatedAt"}` |
| `UserJoined` / `UserLeft` | user name string |
| `GroupLeft` | group id string |
| `PlayQueue` | `{"Reason","LastUpdate","Playlist":[{"ItemId","PlaylistItemId"}],"PlayingItemIndex","StartPositionTicks","IsPlaying","ShuffleMode":"Sorted","RepeatMode":"RepeatNone"}` |
| `StateUpdate` | `{"State":"Idle|Waiting|Paused|Playing","Reason":"<PlaybackRequestType>"}` |
| `NotInGroup`, `GroupDoesNotExist` | `""`, outer `GroupId` = 32 zeros |
| `LibraryAccessDenied` | `""` |

Formats: GUIDs are **32 lowercase hex chars, no dashes** (`Guid.Empty` = 32 zeros). Enums are strings. `PlayQueue.Reason` ∈ `NewPlaylist, SetCurrentItem, RemoveItems, MoveItem, Queue, QueueNext, NextItem, PreviousItem, RepeatMode, ShuffleMode`. `StateUpdate.Reason` ∈ `Play, SetPlaylistItem, …, Unpause, Pause, Stop, Seek, Buffer, Ready, …, Ping, IgnoreWait`. Dates are UTC ISO 8601 with `Z` and **1–7 fractional digits** (`.0000000Z` when ms = 0). Parse by cutting the fraction to 3 digits (Swift: do not rely on `ISO8601DateFormatter`). **Ticks: 10,000,000 per second** (10,000 per ms).

## 3. REST (all `POST` unless noted; body JSON, PascalCase recommended, server is case-insensitive)

| Endpoint | Body | Reply |
|---|---|---|
| `GET /SyncPlay/List` | – | `[GroupInfoDto]` (only groups whose queue you can see) |
| `GET /SyncPlay/{id}` | – | `GroupInfoDto` or 404 |
| `/SyncPlay/New` | `{"GroupName":"…"}` | 200 `GroupInfoDto` (10.10: 204). Leaves any current group first |
| `/SyncPlay/Join` | `{"GroupId":"…"}` | **always 204**. Errors only via WS (`GroupDoesNotExist`, `LibraryAccessDenied`) |
| `/SyncPlay/Leave` | – | 204 (`NotInGroup` via WS if not in one) |
| `/SyncPlay/SetNewQueue` | `{"PlayingQueue":["<itemId>"],"PlayingItemPosition":0,"StartPositionTicks":0}` | 204 |
| `/SyncPlay/Buffering`, `/SyncPlay/Ready` | `{"When":"<server ISO>","PositionTicks":n,"IsPlaying":bool,"PlaylistItemId":"…"}` | 204 |
| `/SyncPlay/Pause`, `/SyncPlay/Unpause`, `/SyncPlay/Stop` | – | 204 |
| `/SyncPlay/Seek` | `{"PositionTicks":n}` | 204 |
| `/SyncPlay/Ping` | `{"Ping":<ms one-way, integer>}` | 204 |
| `/SyncPlay/SetIgnoreWait` | `{"IgnoreWait":bool}` | 204 |
| `GET /GetUtcTime` | – | `{"RequestReceptionTime","ResponseTransmissionTime"}` |

A request from a session that is not in a group → WS `NotInGroup`, HTTP still 204.

## 4. Server state machine

Group fields: `PositionTicks`, `LastActivity` (server time at which `PositionTicks` is/was true), `RunTimeTicks` of the playing item, members `{Ping=500, IsBuffering}`. Constants: `DefaultPing` 500 ms, `MaxPing` 10 s, `TimeSyncOffset` 2 s, `MaxPlaybackOffset` 500 ms, `MaxCatchUpOffset` 60 s, group-wait 30 s. A command is always `{PlaylistItemId: current, When: LastActivity, PositionTicks, EmittedAt: now}`. **Start delay** `D = max(2 × highest member Ping, 500 ms)`. All positions are clamped to `[0, RunTimeTicks]` (so an item without runtime clamps everything to 0).

- **New**: state `Idle` (unless the creating session is *currently reporting playback*: then its now-playing item becomes the queue and the state is `Waiting`). The creator gets `GroupJoined`. Then, in Idle, **`Stop` command to the creator** (PlaylistItemId = zeros).
- **Join**: joiner gets `GroupJoined`, others get `UserJoined`. Then by state:
  - Idle → `Stop` to the joiner.
  - Playing → Waiting (resume=true). `PositionTicks += now − LastActivity`, `LastActivity = now`. Joiner gets `PlayQueue{Reason:NewPlaylist, IsPlaying:false, StartPositionTicks:current}`. The joiner is marked buffering. `Pause` goes to every non-buffering member, so **the people already watching are paused until the joiner is Ready**.
  - Paused → same, with resume=false.
- **SetNewQueue**: → Waiting, resume=true. `PositionTicks = Start`, `LastActivity = now`. `PlayQueue{NewPlaylist}` to **all**, all members buffering. Invalid index or no library access → silently ignored.
- **Ready** (in Waiting): if `PlaylistItemId` ≠ current → resend `PlayQueue{SetCurrentItem}` to that member only, stay buffering. Otherwise `clientPos = PositionTicks + (IsPlaying && |now−When| ≤ 2 s ? now−When : 0)` and `delay = group.PositionTicks − clientPos`.
  - resume=true: tolerance = 60 s if `IsPlaying` and no jump happened (catching up after buffering), else 500 ms. Outside the tolerance → `Seek` to that member, still buffering, `StateUpdate`. Inside → not buffering:
    - Others still buffering → `Pause{When = now + delay}` to this member.
    - All ready, `delay > 2×Ping` → `LastActivity = now + delay`, `Unpause` to the others (to all if `!IsPlaying`).
    - All ready, otherwise → `LastActivity = now + D`, `Unpause` to **all**.
    - Then state = Playing and `StateUpdate{Playing, Ready}` to all.
  - resume=false: `|group.PositionTicks − PositionTicks| > 500 ms` → `Seek` to that member. When all are ready → Paused with `Pause` to all and `StateUpdate{Paused, …}`.
- **Ready** in Playing → `Unpause` (current command) to that member only. In Paused → `Pause` to that member only. In Idle → `Stop` to that member only.
- **Buffering**: wrong PlaylistItemId → as above. From Playing → Waiting, resume=true. `PositionTicks += elapsed`, `LastActivity = now`. `Pause` to all non-buffering members, `StateUpdate{Waiting, Buffer}`. From Paused → Waiting, `Pause` to the sender. Ignored right after a forced Unpause.
- **Pause** (Playing): `PositionTicks += now − LastActivity`, `LastActivity = now`. `Pause` to all, `StateUpdate{Paused, Pause}`. In Waiting: resume=false + StateUpdate.
- **Unpause** (Paused): `LastActivity = now + D`. `Unpause` to all, `StateUpdate{Playing, Unpause}`. **No Ready round.** In Waiting: forces start, ignoring members still buffering. In Idle: restarts the item at 0 (NewPlaylist), so avoid it.
- **Seek** (Playing/Paused): → Waiting, resume = was Playing. `PositionTicks = clamp(x)`, `LastActivity = now`. `Seek` to all, all buffering, `StateUpdate{Waiting, Seek}`. Then everyone must send `Ready`.
- **Leave**: leaver gets `GroupLeft`, others get `UserLeft`. In Waiting, if nobody is still buffering → Playing (Unpause, all) or Paused. **When the last member leaves, the group is deleted**. A later Join gets `GroupDoesNotExist`.
- **Group wait (12.x)**: still Waiting with a buffering member 30 s after the wait began → resume ? forced `Unpause` : `Pause` to all + `StateUpdate{Paused, Pause}`.
- `PlayQueue.LastUpdate` changes only when the queue changes. A rejoin after playback started resends the *same* `LastUpdate`.

## 5. How jellyfin-web sequences it

- **Time sync**: `GET /GetUtcTime`. t0 = local send, t1 = `RequestReceptionTime`, t2 = `ResponseTransmissionTime`, t3 = local receive. `offset = ((t1−t0)+(t2−t3))/2`, `delay = (t3−t0)−(t2−t1)`, `ping = round(delay/2)`. Keep the last 8, use the sample with the smallest `delay`. Polls every 1 s for the first 4, then every 60 s. `serverNow = localNow + offset`, `local(When) = When − offset`. After each sample: `POST /SyncPlay/Ping {Ping: ping}`. Commands are queued until the first sample arrives.
- Ignores commands with `EmittedAt < GroupJoined.LastUpdatedAt`, PlayQueue with `LastUpdate <= last applied`, and commands whose `PlaylistItemId` ≠ its current one (except `Stop`). **Duplicate** (same When+PositionTicks+Command+PlaylistItemId as the last one): no re-run, only a fix if the player state disagrees. This is how the `Unpause` echo sent after every Ready is absorbed.
- **PlayQueue NewPlaylist** → `localPlay(startTicks = StartPositionTicks + (serverNow − LastUpdate))`. Prefer the last command's estimate if it is newer. On playback start: `localPause()`, then `Ready{When: serverNow, PositionTicks: current, IsPlaying: false (just paused), PlaylistItemId: Playlist[PlayingItemIndex].PlaylistItemId}`.
- **Buffering/Ready during playback**: HTML `waiting` event → after 3 s still waiting → `Buffering`. `playing` event → cancel that timer and send `Ready`. Both carry the current position, `IsPlaying` and `When = serverNow`.
- **Applying commands** (`whenLocal = When − offset`):
  - `Unpause`: if `whenLocal` is in the future, seek to `PositionTicks` only if ahead by > 400 ms, then `setTimeout(play, whenLocal − now)`. If it is in the past, play and seek to `PositionTicks + (serverNow − When)`. Sync correction is enabled 1.5 s later.
  - `Pause`: at `whenLocal`, pause then seek to `PositionTicks`.
  - `Seek`: at `When`, play + seek to `PositionTicks`. On `playing`, pause and send `Ready`.
  - `Stop`: stop the player.
  - Every new command clears the scheduled one and resets the playback rate to 1.0.
- **Correction** (only while the last command is `Unpause`, checked at most every 1.5 s): `expected = PositionTicks + (serverNow − When)`, `diff = expected − current`. If |diff| is 60 ms–3 s: rate `1 + diff/1000` for 1 s. If ≥ 400 ms (and the rate change was not used): seek. Note `enableSyncCorrection` defaults to **false** in web. **Our contract (§2.5) overrides this**: > 1 s seek, 0.12–1 s rate 0.95/1.05, check every 1 s.
- **No echo**: user play/pause/seek only send the REST request (web also pauses locally on Pause). Only incoming commands touch the player (`localX`). Player `pause`/`play` events never send requests.

## 6. Pitfalls

1. `Ready`/`Buffering` **must** carry `PlaylistItemId` from `PlayQueue.Playlist[PlayingItemIndex]` (not the ItemId). Otherwise the server loops on `PlayQueue{SetCurrentItem}`.
2. After New/Join in Idle a `Stop` arrives with `PlaylistItemId` = zeros. **Ignore Stop when nothing is playing.** It must not close the waiting room.
3. Report `Sessions/Playing/Stopped` before `New`, or the group inherits your now-playing item.
4. A late joiner pauses everyone. On rejoin, reset the stored `LastUpdate`, otherwise the identical PlayQueue is dropped.
5. Send `When` as server time (`localNow + offset`, `toISOString()`). |error| > 2 s → the server ignores elapsed time.
6. Until Ping is reported every member counts as 500 ms, so start delay = 1 s.
7. Join/Leave return 204 even on failure. Watch the WS.
8. The proxy must pass the WS through with the query intact (`ApiKey`).

## 7. Minimal client algorithm

```
connect wss://host/jf/socket?ApiKey=TOKEN        (iOS: also Authorization header)
on ForceKeepAlive(n): every n/2 s send {"MessageType":"KeepAlive"}
timeSync: 5 samples, then 1/30 s; offset from min-delay sample; POST Ping
POST New|Join → wait GroupJoined (joinedAt = LastUpdatedAt); lastUpdate = 0
on PlayQueue q: if q.LastUpdate <= lastUpdate: return; lastUpdate = q.LastUpdate
   pid = q.Playlist[q.PlayingItemIndex].PlaylistItemId
   open player paused at q.StartPositionTicks (+ elapsed if q.IsPlaying)
   when loaded: pause; POST Ready{When: serverNow, PositionTicks: pos, IsPlaying: false, PlaylistItemId: pid}
on Command c: if c.EmittedAt < joinedAt or (c.PlaylistItemId != pid and c != Stop): return
   if c == last command: verify state only; return
   last = c; cancel timer; rate = 1
   Unpause: at local(c.When): seek(c.PositionTicks + max(0, serverNow − c.When)); play
   Pause:   at local(c.When): pause; seek(c.PositionTicks)
   Seek:    pause; seek(c.PositionTicks); when seekable: POST Ready{…, IsPlaying: false}
   Stop:    if playing: stop
every 1 s while last == Unpause: expected = last.PositionTicks + (serverNow − last.When); correct per contract
player stalls > 3 s (web) → POST Buffering{…}; resumes → POST Ready{…, IsPlaying: true}
UI play/pause/seek → POST Unpause|Pause|Seek only
close → POST Leave; close socket
```

## 8. Minimal mock server behaviour

- HTTP + WS on one port. Accept `?ApiKey=` and `Authorization … Token="…"`. Map token → user, and identify the session by token (one socket per token). Send `ForceKeepAlive 60` on connect, answer `KeepAlive`.
- `GET /GetUtcTime` with real UTC and 7-digit fractions. Each item needs `RunTimeTicks`.
- One group dict: `{id, name, state, positionTicks, lastActivity, queue:[{ItemId, PlaylistItemId}], index, lastUpdate, members:{sid:{user, ping:500, buffering, resume}}}`.
- Implement section 4 for New, Join, Leave, SetNewQueue, Ready, Buffering, Pause, Unpause, Seek, Ping (Idle/Waiting/Paused/Playing, the `D` delay, the 500 ms check, PlaylistItemId check, AllReady targeting, `StateUpdate`s, auto-leave on socket close, delete when empty). Group wait timeout and catch-up are optional.
- Output in exact Jellyfin shapes: GUID `N` format, string enums, PascalCase, `Z` dates.
- Test: two clients converge to one `Unpause` with the same `When`/`PositionTicks`. Pause/Seek from either side reach both. A join during Playing pauses the first client, then both resume.
