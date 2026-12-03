<img src="logo.png" width="96" alt="Ravensight" />

# Ravensight Godot SDK

Official Godot 4 SDK for [Ravensight](https://ravensight.io): player
analytics for indie games. One autoload script gives your game:

- **Batched event tracking** with an offline queue and automatic retry. It
  keeps up to 500 events queued while offline.
- **Session management**: a random device id, a publishable ingest key,
  token refresh
- **Rate-limit aware**: honours 429 and Retry-After, backs off when offline
- **Server kill switch**: disable tracking remotely without shipping a patch
- **Player privacy**: a random per-install device id, no advertising
  identifier, `set_tracking_enabled(false)` (saved) and `reset_device_id()`
  for games that show their own consent or settings screen; no tracking
  permission prompt needed. What your store label can say:
  https://ravensight.io/docs/#privacy-label
- **In-game player feedback**: bug reports and ratings straight from players
- **Suggestions API** (experimental): machine-readable tuning hints derived
  from Ravensight's weekly AI analysis

Version 0.3.0. See [CHANGELOG.md](CHANGELOG.md) for what changed. Shipping
a build anyone can download? Read "Public builds" below.

## Install

1. Copy `Ravensight.gd` into your project (e.g. `res://addons/ravensight/`),
   with `RavensightPlaytestControl.gd` beside it if you want playtests to
   pause your game between decisions (see "Pausing for a playtest").
2. Project > Project Settings > Autoload: add it, named `Ravensight`.
3. Set your game's `ingest_key` (`gt_live_...`, from the Ravensight
   dashboard) before Ravensight's `_ready()` runs: edit the default at the
   top of `Ravensight.gd`, set it from an autoload listed above
   `Ravensight`, or set the project setting `ravensight/ingest_key`. The
   same goes for every option below. With no key the SDK is inert (see
   "Public builds").

The ingest key is publishable and safe to ship in your binary: it can open
sessions, read the tracking kill switch and read this game's design
suggestions. It cannot read analytics or feedback, or manage your account.

## Use

```gdscript
Ravensight.track_event("level_start", {"level": "level_3"})
Ravensight.track_event("player_died", {"level": "level_3", "cause": "spikes"})
Ravensight.submit_feedback("The boss feels unfair", "complaint", 2)
```

`track_event()` only queues. Events go out in batches of up to 50: 5 seconds
(`flush_interval`) after the first waiting event, at once when 50 are
waiting, on `flush()`, when the app goes to the background, and on quit.
It is safe to call from any autoload, even before Ravensight's own
`_ready()`: such events wait for the opt-out and kill switch checks.

## Options

| Option | Default | Notes |
| --- | --- | --- |
| `api_url` | `https://api.ravensight.io` | With or without `/api/v1`, with or without a trailing slash. Empty means the default. `api_base()` returns the normalised root. |
| `ingest_key` | `""` | Your game's publishable `gt_live_` key, or a public `gt_pub_` key. Empty falls back to the project setting `ravensight/ingest_key`; empty there too, the SDK is inert for the run. |
| `optional` | `false` | `true` silences the one warning an inert start (no key) prints. |
| `consent` | `"opt_out"` | `"opt_in"` sends nothing, and makes no device id, until `set_tracking_enabled(true)`. See Public builds. |
| `distribution` | `""` | A short label for this build, such as `"native-demo"` or `"web-itch"`, sent on the session. At most 40 characters, no control characters, otherwise not sent. |
| `game_version` | `1.0.0` | Sent with every session. |
| `enabled` | `true` | `false` turns the SDK off for this run: no request of any kind, nothing queued, no `game_started`, until `set_enabled(true)`. Never saved. `set_tracking_enabled()` still saves the player's choice while it is `false`. |
| `max_queue_size` | `500` | Unsent events kept, in memory and on disk, at most 500. The oldest are dropped first; this run's `game_started` is kept. |
| `flush_interval` | `5.0` | Seconds an event waits so it can go out with others. 50 waiting events go at once. |
| `handle_quit` | `true` | Take over the window close (and the Android back button when it quits) to send the last events, holding the quit at most 1.5 seconds. See Quitting. |
| `performance` | `false` | Opt in to one `health` event per session with frame rate, memory and boot time. See Typed events. |
| `error_capture` | `true` | Automatic error capture on Godot 4.5 and later. `false` opts the game out. See Automatic error capture. |
| `session_timeout` | `1800.0` | Android and iOS only: seconds in the background after which the session counts as over. See Automatic events. |

## Functions

| Function | What it does |
| --- | --- |
| `track_event(name, data = {})` | Queue an event. |
| `track_event_at(name, position, data = {})` | Queue an event with a `Vector2` position for Level heatmaps. See Positions for Level heatmaps. |
| `sample_positions(getter)` | Sample where the player is, once per interval, when the game's settings turn it on. Returns `false` for an invalid `Callable`. See Sampled positions. |
| `stop_sampling_positions()` | Stop sampling positions. |
| `flush()` | Send what is queued now instead of waiting for the timer. Cuts a backoff wait short; a server's Retry-After wait still holds. |
| `quit(exit_code = 0)` | Send `game_exited` and the queue, then quit. Call it from your own Quit button instead of `get_tree().quit()`. |
| `submit_feedback(message, category = "", rating = 0)` | Send player feedback. `category` is optional and one of `FEEDBACK_CATEGORIES`: `bug`, `suggestion`, `complaint`, `praise`, `playtest`, `other`. `rating` is 0 to leave it out, or a whole number from 1 to 5. Needs an open session. |
| `set_tracking_enabled(on)` | The player's opt-out, saved across launches. See Player privacy. |
| `is_tracking_enabled()` | `true` while events are collected: a key, enabled, not opted out (or opted in), kill switch on, key accepted. |
| `is_enabled()` | The same answer as `is_tracking_enabled()`. Use it to skip work that only feeds analytics. |
| `reset_device_id()` | Start a fresh analytics identity for this install. Returns the new id. |
| `identify(account_id)` | Link this device to your game's own account after sign-in. Returns `false` for a refused value. See Identify players who sign in. |
| `reset_identity()` | On sign-out: forget the account and switch to a fresh device id. |
| `is_identified()` | `true` while an account is set by `identify()`. |
| `set_enabled(on)` | The game's own switch for this run (see `enabled`). |
| `get_status_reason()` | Why nothing is being sent, or `""`. See Startup and failures. |
| `api_base()` | The API root requests go to, e.g. `https://api.ravensight.io/api/v1`. |
| `is_playtest()` | `true` in a run driven by the Ravensight playtest runner. |
| `set_playtest_context(ctx)` | Puts a running game into playtest mode. The SDK already does this from the playtest runner's variables, so a game never needs to call it by hand. |
| `track_purchase(item_type, item_id, amount, currency, options = {})` | Queue a real-money purchase. `amount` is whole minor units. See Typed events. |
| `track_resource(flow, resource, amount, options = {})` | Queue a resource gained (`source`) or spent (`sink`). |
| `track_progression(status, p1, options = {})` | Queue a progression step: `start`, `complete` or `fail`. |
| `track_error(severity, message, options = {})` | Queue an error: `debug`, `info`, `warning`, `error` or `critical`. |
| `set_error_capture(on)` | Turns automatic error capture on or off for this run. Never saved. |
| `is_error_capture_active()` | `true` while the capture hook is installed. |
| `track_ad(network, format, result, options = {})` | Queue an ad lifecycle step. Returns `false` and sends nothing when a field is malformed. See Ads and attribution. |
| `track_ad_revenue(network, format, placement, revenue_micros, currency)` | Queue a paid impression (`result` `shown`). |
| `micros_from_decimal_string(text)`, `micros_from_revenue(value)` | Static. Revenue in micros as a digit string, without multiplying a float. |
| `set_attribution(attribution)` | Queue where this install was acquired, once per install. |
| `set_campaign_link(link_id)` | Send a Ravensight campaign link id with the next session. Returns `false` for anything but a link id. A web build reads it from the page address by itself. See Campaign links. |
| `get_device_id()` | This install's random device id, for an attribution partner's customer user id. |
| `get_config(key, fallback)` | A remote config value. The first read in a session marks running experiments as exposed. See Remote configuration and experiments. |
| `get_delivery_stats()` | Events let go of since launch: `dropped_overflow`, `dropped_too_old`, `dropped_refused`. |
| `fetch_suggestions()` | Experimental. Answers on `suggestions_received`; while tracking is off nothing is requested and it answers with an empty list. |

`Ravensight.session_token` is the open session's token, or `""` until one
opens. If your game server should report into the player's session, hand it
this token and have it send it as `joinToken` when it opens its own session
(see the HTTP API in the docs). The SDK never computes a session id itself.

## Signals

| Signal | Arguments | When |
| --- | --- | --- |
| `session_ready` | | A session is open. |
| `session_failed` | `reason` | Opening a session failed: `"invalid_key"` for a refused key, otherwise the server's error code or `"offline"`. Retried for you unless the key was refused. |
| `tracking_disabled` | `source` | `"server"` for the kill switch, `"player"` after an opt-out (or a start with `consent = "opt_in"` and no yes yet), `"init"` when `enabled` is `false` or after `set_enabled(false)`, `"key"` when the server refused the ingest key and the run ended. |
| `status_changed` | `reason` | `get_status_reason()` changed. |
| `events_flushed` | `count` | A batch was accepted. `count` is the number sent; the server may store fewer, e.g. it drops events older than 90 days. |
| `flush_failed` | `reason` | A batch failed. It is retried for you, except one event the server refuses with 400 or 413, which is dropped. `"event_too_large"` for an event whose data is over 8,192 bytes as JSON, dropped before it was queued. |
| `feedback_submitted` | | Feedback was accepted. |
| `feedback_failed` | `reason` | Feedback failed: `"disabled"`, `"empty_message"`, `"invalid_category"`, `"invalid_rating"` or `"no_session"` before sending (no request is made), or the server's error code. |
| `event_tracked` | `name, data` | Every queued event, with the data actually queued (a copy carrying `rs_event_id`). |
| `suggestions_received` | `suggestions` | The answer to `fetch_suggestions()`. |

## Automatic events

The SDK sends these events by itself: `game_started` and `game_exited`
below, and `rs_exposure` (see Remote configuration and experiments).

- **`game_started`**, once per session. It is queued at launch, first in the
  queue with the launch time, and sent once the kill switch check allows it.
  It is never queued while the SDK is disabled or the player has opted out;
  a game enabled later in the run queues it then, once.
- **`game_exited`**, once, when the game quits through `Ravensight.quit()`,
  or through the window close or the Android back button when the SDK
  handles that quit (`handle_quit`). Losing focus on a desktop is not an exit: it only sends what is
  queued.

**Android and iOS.** Going to the background tries to send what is queued
(the engine stops its main loop there, so it may not finish) and saves a
small marker (`user://ravensight_bg.save`); no event is sent. The marker is
what guarantees the exit event. Back in the
foreground within 30 minutes (`session_timeout`), nothing happens. After 30
minutes or more, the old session gets `game_exited` stamped with the moment
the app went to the background, and a new session starts with
`game_started`. If the player swipes the app away while it is in the
background, the next launch queues that `game_exited` from the marker, under the old
session's origin, and deletes the marker; it is delivered and retried like
any queued event.

**Web export.** The browser gives a Godot web game no close notification,
so a web build never sends `game_exited`. `game_started` and everything you
track are sent as usual.

## Quitting

So the last events (including `game_exited`) are actually sent, the SDK
takes over the window close: it sets `get_tree().auto_accept_quit = false`,
flushes on a close request, and quits when the flush is answered or after
1.5 seconds, whichever comes first.

From your own Quit button, call `Ravensight.quit()` instead of
`get_tree().quit()`. It does the same, whatever `handle_quit` is:

```gdscript
func _on_quit_pressed() -> void:
	Ravensight.quit()
```

If your game has its own "really quit?" dialog on the window close, set
`Ravensight.handle_quit = false` before Ravensight's `_ready()`. The SDK
then only flushes on a close request, so a cancelled close sends no exit,
and your dialog calls `Ravensight.quit()` when the player confirms, which
sends `game_exited`.

## Startup and failures

`get_status_reason()` says why nothing is being sent, and `status_changed`
fires when that changes:

| Reason | Meaning |
| --- | --- |
| `""` | Nothing is wrong: a session is open, or opening normally. |
| `no_key` | Started with no ingest key. Inert for the run. |
| `disabled` | `enabled` is `false`, the player opted out, or `consent = "opt_in"` and the player has not said yes. |
| `invalid_key` | The server refused the ingest key (401, or a 403 that is not one of the codes below), on the settings check, the session, a batch or feedback. Logged once as `Ravensight: ingest key refused (invalid_key), sending stopped for this run. Check your gt_live_ key.` Nothing more is sent or retried this run; the queued events stay on disk for the next launch. A 401 on a batch is an expired session or a refused signature instead: the SDK opens a new session once, and a second 401 in a row waits for the backoff. |
| `tracking_disabled` | The kill switch is off for your game. Nothing more is sent this run; the queued events stay on disk. |
| `offline` | No answer (no connection, or no reply within 15 seconds). Retried after 10 seconds, doubling up to 5 minutes, each wait multiplied by a random factor from 0.5 up to 1; events are kept. |
| `rate_limited` | The server said slow down (429, or 503 with Retry-After). The SDK waits exactly the Retry-After time. |
| `session_failed` | Opening a session failed for another reason (retried with the same backoff), or a playtest token was refused. |
| `playtest_job_closed` | The playtest job this run belongs to has closed. Nothing more is sent. |

## Delivery

Events are never lost to a crash, a closed game or a dead connection:

- **Saved queue.** Unsent events are written to
  `user://ravensight/queue-<16 hex>.json` (one file per ingest key, named by
  a hash of the key), with a temporary file renamed over the old one so a
  partial write never replaces a good file. The file is read once when
  sending starts. At most 500 events are kept across launches, oldest
  dropped first (an automatic error is always dropped before a gameplay
  event, and queues behind gameplay), and events older than 89 days are
  dropped when it is read (the server keeps nothing past 90).
  `get_delivery_stats()` counts both. A captured error's `rs_trail` is never
  written to the file.
- **Device backups.** The file holds origin stamps and scrubbed error
  captures, so it should stay out of device backups. Godot gives a script
  no way to exclude a file, so the game does it:
  - **Android:** `user://` is in the app's internal files, which Auto Backup
    copies. Turn backup off with the export option
    `user_data_backup/allow`, or, in a custom Gradle build, exclude the
    folder with a backup rules file: `<exclude domain="file"
    path="ravensight/" />` in both `full-backup-content` and
    `data-extraction-rules`.
  - **iOS:** set `NSURLIsExcludedFromBackupKey` on the `ravensight` folder
    inside the user data folder (`OS.get_user_data_dir()`) from a small
    native plugin.
  - Desktop builds need nothing.
- **Removed only when delivered.** An event leaves the file only after a 2xx
  answer, or a 400 that refuses it, and that removal is saved first.
- **Origin.** Each session's events are saved with the session answer's
  `origin`. When a later launch sends them, every one carries that origin, so
  the server files them under the session, build and platform they happened
  in. The origin's `stamp` is a credential for that old session; it is kept
  only in the queue file and never logged.
- **Ids.** Every event carries an `rs_event_id` made when it was tracked, and
  keeps it on every resend, so a resend whose first delivery was stored is
  dropped as a duplicate (within the key's duplicate window, 24 hours by
  default).
- **Compression.** A request body of 1,024 bytes or more is sent gzip
  compressed. A 415 (or a 413 for one event) is sent once more uncompressed.
- **Signing.** When the session answer has `signing` (public keys), every
  batch carries `X-Ravensight-Timestamp` and an HMAC-SHA256
  `X-Ravensight-Signature` over the uncompressed body, with the device clock
  corrected by the server's time. The secret stays in memory, never on disk.
- **Refusals.** A 400 naming one event by `index` drops that event and resends
  the rest. Only `batch_too_large` and 413 halve the batch. Any other 400
  drops the request's events. Every drop is
  logged once, reported on `flush_failed` and counted. A 429, or a 503 with
  Retry-After, waits exactly the server's time. Turning tracking off as the
  player (`set_tracking_enabled(false)`) or resetting the identity deletes the
  saved queue.

## Public builds

For a game anyone can download, fork or play in a browser: a demo, a game
jam entry, an open source project. Nothing here changes a game that sets a
key and none of these options.

- **No key, no analytics.** With an empty `ingest_key` (the default) and no
  `ravensight/ingest_key` project setting, the SDK is inert: it writes no
  files, makes no request, runs no timer, leaves the window close alone,
  and every call is a quiet no-op. It prints one warning;
  `optional = true` silences it. `get_status_reason()` is `"no_key"`. So
  a public repository can ship with no key in it, and a clone or a
  development build sends nothing.
- **Inject the key at build time, never commit it.** Use a public
  `gt_pub_` key for builds anyone can download. Leave `ingest_key` empty in
  the repository and have your release step add the project setting on the
  build machine's copy only, just before the export:

  ```bash
  printf '\n[ravensight]\n\ningest_key="%s"\n' "$RAVENSIGHT_PUBLIC_KEY" >> project.godot
  godot --headless --export-release "Windows Desktop" build/game.exe
  ```

  Do not commit that change. `ravensight/ingest_key` is read only when
  `ingest_key` itself is empty.
- **`is_enabled()`** is true only while the SDK is collecting: it has a
  key, and nobody switched it off (`enabled`, the player, the opt-in
  consent, the server, or a refused key).
- **`consent = "opt_in"`** sends nothing until the player says yes: no
  device id is made, and not even the settings check is sent, before
  `set_tracking_enabled(true)`. The yes is saved as
  `user://ravensight_optin.save`, and `set_tracking_enabled(false)` removes
  it. The default, `"opt_out"`, keeps the 0.2.0 behaviour. Events tracked
  before the yes are dropped, not held for later; events tracked right
  after it are queued while the settings check runs. `device_id` is `""`
  before the first yes. Saying no again stops everything but keeps the
  device id; to forget it too, call `reset_device_id()`. Set `consent`
  with the other options, before Ravensight's `_ready()`.
- **`distribution`** is a short label of your own, such as
  `"native-release"`, `"itch-demo"` or `"web-itch"`, sent on the session so
  you can tell builds apart. It is not sent when unset.
- **`rs_event_id`** is added to every event's data: the first 16
  characters of the device id, the launch time in hex, a random 8 hex
  character value made once per launch from the secure random source, and
  a counter. An event sent again after a failure carries the same id, so
  the server can recognise it. The SDK does not save its queue between
  launches.
- **Size cap.** An event whose data is over 8,192 bytes as JSON is dropped
  before it is queued, with one warning for the run and
  `flush_failed("event_too_large")` for each.
- **A refused key ends the run.** A 401 or 403 on the settings check or the
  session (other than the kill switch or a refused playtest token) clears
  the queue and stops; a later `set_tracking_enabled(true)` saves the
  choice and restarts nothing.

## Compatibility

| ravensight-godot | Godot | API | Notes |
| --- | --- | --- | --- |
| 0.2.0 | 4.x (CI on 4.5-stable) | `/api/v1` | The shared SDK contract. |
| Unreleased | 4.x, error capture on 4.5+ (CI on 4.5-stable) | `/api/v1` | Automatic error capture needs the API's error capture support; turn it off with `error_capture = false` against an older API. |
| 0.3.0 | 4.x (CI on 4.5-stable) | `/api/v1` | Public builds. `gt_pub_` keys, the `distribution` field and recognising a resent `rs_event_id` need the API's public key support; an API without it ignores `distribution` and stores `rs_event_id` as an ordinary property. |
| 0.5.0 | 4.x (CI on 4.5-stable) | `/api/v1` | Saved queue, origin, gzip and signing, ads and attribution, exposure tagging, device fields. Needs a Ravensight server that keeps millisecond timestamps, accepts `origin`, gzip and signatures, and knows the `rs_ad_*` and `rs_attr_*` keys. |
| 0.6.0 | 4.x (CI on 4.5-stable) | `/api/v1` | `track_event_at()` sends positions as `rs_x` and `rs_y` for Level heatmaps. |
| 0.7.0 | 4.x (CI on 4.5-stable) | `/api/v1` | `identify()` and `reset_identity()`. Needs the API's identify support (`POST /identify` and `identify.salt` on the session answer); an API without it gets no identify request. Campaign links: `campaignLink` on the session, which an API without campaign links ignores. |
| 0.7.1 | 4.x (CI on 4.5-stable) | `/api/v1` | Scrub contract 7: long secrets with no digit, and slashed secrets shaped like paths, become `[token]`. |
| 0.8.0 | 4.x (CI on 4.5-stable) | `/api/v1` | `sample_positions()` for Level heatmaps (needs an API that answers `positionSampling`; an API without it never turns sampling on). Scrub contract 8: a URL joined to the word before it loses its query and password, IPv4-mapped IPv6 becomes one `[ip]`, and every scrub rule runs in linear time. Screenshot uploads only go to Ravensight's own file host. |

## Levels and deaths

Ravensight builds the level funnel, per-level deaths and journeys from your
event names, with no configuration: names containing `died`, `destroyed` or
`killed` count as deaths, `start`, `begin` or `enter` as level starts, and
`complet`, `finish`, `win` or `clear` as completions. The `level`,
`location` or `track` field says where.

To say what an event means instead, set `rs_kind` in its data to
`level_start`, `level_complete`, `death` or `none`. It is read before the
name, and `none` opts an event out:

```gdscript
Ravensight.track_event("boss_phase_begin", {"level": "castle", "rs_kind": "none"})
Ravensight.track_event("run_over", {"level": "castle", "rs_kind": "death"})
```

Keys that start with `rs_` are reserved for Ravensight. The SDK sets
`rs_event_id` itself.

## Positions for Level heatmaps

`track_event_at(name, position, data = {})` is `track_event()` with a
position. It sends `position.x` and `position.y` as the reserved keys `rs_x`
and `rs_y`, as floats, in your game's own world units: one top-down plane per
level, with y growing downward, as in Godot 2D. Put the level in `data` so the
map knows which level the point belongs to.

```gdscript
Ravensight.track_event_at("player_died", player.global_position, {"level": "cave_2", "rs_kind": "death"})
```

It is one ordinary event, sent and counted like any other: nothing extra is
sent. `rs_x` and `rs_y` win over the same keys in `data`, and your dictionary
is not changed. If a component is `NAN` or `INF`, the event is still sent,
without `rs_x` and `rs_y`. Level heatmaps read `rs_x` and `rs_y` first, then
plain `x` and `y`, so events you already send with `x` and `y` keep working.

## Sampled positions

`sample_positions(getter)` shows where players spend their time on a Level
heatmap. Give it a `Callable` that returns where the player is, in your
game's own world units, with the level name, or `null` when there is nothing
to sample (a menu, a cutscene):

```gdscript
func _ready() -> void:
	Ravensight.sample_positions(func():
		if not is_instance_valid(player):
			return null
		return {"position": player.global_position, "level": current_level})
```

`{"x": float, "y": float, "level": String}` works too. It is off by default:
the studio turns it on in the game's settings and picks how often, every 2,
5, 10, 30 or 60 seconds. Until then the SDK never calls your getter. Each
sample is one `rs_position` event with `rs_kind` `position`, `rs_x`, `rs_y`
and `level`, sent like any other event, so it is one event on the event
meter: at every 5 seconds, an hour of play is 720 events. Turning it off in
the settings stops the samples, also for builds already shipped.

- At most 3,600 samples a session; the count starts over with a new session.
- Nothing without a key or the player's consent, while tracking is off, while
  the app is in the background or the web page is hidden.
- A getter that returns something else (no level, a `NAN`) sends nothing and
  logs one warning. A getter whose object was freed is skipped the same way.
  An error inside your getter is reported by the engine and sends nothing;
  the game keeps running.
- Calling it again replaces the getter. `stop_sampling_positions()` stops it,
  and so does the SDK leaving the tree.

## Typed events

Four helpers send events Ravensight understands without any naming rules.
Each one only builds the reserved `rs_*` properties and calls
`track_event()`, so queueing, batching, retries and the player's opt-out
work exactly as before. Every helper takes an optional `options` dictionary:
`data` adds your own properties (the reserved keys win if they clash) and
`event_name` replaces the default event name.

```gdscript
# Money is whole minor units: 499 is 4.99 USD. The currency is upper-cased.
Ravensight.track_purchase("iap", "gem_pack_small", 499, "usd",
		{"cart": "summer_sale", "transaction_id": "T-1001"})

# A resource gained or spent. Default names: resource_source, resource_sink.
Ravensight.track_resource("source", "gold", 25)
Ravensight.track_resource("sink", "gold", 10, {"item_type": "weapon", "item_id": "sword"})

# Progression nodes. Default names: progression_start, _complete, _fail.
Ravensight.track_progression("start", "world1", {"p2": "level3"})
Ravensight.track_progression("complete", "world1", {"p2": "level3", "p3": "boss", "score": 1200})

# Errors. The message is cut to 200 characters and the stack to 2000.
Ravensight.track_error("critical", "save file corrupt", {"stack": str(get_stack())})
```

The helpers never throw and do not check your values beyond passing them
on. A wrong amount or an unknown status becomes an event the server flags,
which shows on the Implementation health card in the dashboard.

| Option | Used by | Becomes |
| --- | --- | --- |
| `cart`, `transaction_id` | `track_purchase` | `rs_cart`, `rs_transaction_id` |
| `item_type`, `item_id` | `track_resource` | `rs_item_type`, `rs_item_id` |
| `p2`, `p3`, `score` | `track_progression` | `rs_p2`, `rs_p3`, `rs_score` |
| `stack` | `track_error` | `rs_stack` |
| `data`, `event_name` | all | extra properties, event name |

### Automatic error capture

On Godot 4.5 and later the SDK reports errors on its own, as ordinary
`error` events through the same queue. It is on by default and needs no
code. It adds a logger with `OS.add_logger()`, which only listens: Godot
still prints and handles every error exactly as before.

| What happens | `rs_source` | `rs_severity` | `rs_error_type` |
| --- | --- | --- | --- |
| A script error at run time, such as a call on `null` | `uncaught` | `error` | `SCRIPT` |
| `push_error()`, or an engine error | `log` | `error` | `ERROR` |
| `push_warning()`, or an engine warning | `log` | `warning` | `WARNING` |
| A shader error | `log` | `warning` | `SHADER` |

`rs_stack` holds the script backtrace, most recent call first, one
`at <function> (<file>:<line>)` per line. Errors raised on other threads
are captured too, and queued on the main thread.

**Stacks in release builds.** Godot records script backtraces only in
editor and debug builds unless you turn on the project setting
`debug/settings/gdscript/always_track_call_stacks`. Without it, a release
build still sends a script error's own function, file and line, and
`push_error()` arrives with no stack.

**When it runs.** Nothing is installed without a key, before the
player's consent (`consent = "opt_in"`), or while the SDK is off. The hook
goes in at startup so errors during boot are not lost, but until the
settings check answers, at most 5 captures are held in memory: they are
sent once an answer says capture is on, and discarded unsent if it is off
or the game quits first. A failed settings check keeps them held until the
session answer decides. Engine HTTP and TLS errors logged while one of the
SDK's own requests is in flight count as the SDK's own.
The error capture setting in the game's settings turns capture off for
every player; `error_capture = false` or `set_error_capture(false)` turns
it off in your build. Opting out, or the server's kill switch, removes the
hook and drops anything held at once.

**What is never sent.** The SDK's own requests and log lines are never
captured. Messages, stacks and the trail are scrubbed on the device before
they are queued: email addresses become `[email]`, tokens, `gt_` keys and
long random strings become `[token]` with or without a digit. A file path
such as `res://addons/inventory2/slot.gd` or `Assets/Slot.cs` is kept unless
one of its folders looks like a random id; a long function name made of
words such as `_on_inventory_slot_pressed` is kept in a stack frame or a
call; a relative folder with no file extension is not kept; IP addresses become `[ip]`, IPv6
short forms included (`::1`, `fe80::1`, `::ffff:1.2.3.4`), home
folders (the whole name, spaces included) become `~`, and a URL loses any `user:password@`, its query and its fragment,
even when it is joined to the word before it.

**Bounded spend.** One captured error is one event on your usage meter.
Each session captures at most 30 errors, 3 of the same error (same type,
same message once numbers and quoted text are set aside, same first
frame), and 6 a minute. Anything over is dropped on the device. When the
queue is full, captured errors are dropped before any gameplay event.

**The trail.** With the trail switch on in the game's settings, an error
carries `rs_trail`: the last 20 printed lines and tracked event names
before it, oldest first, as `+<ms since session start> <level> <text>`.
Event data is never in the trail. It is kept in memory only, never written
to disk, and sent at most 10 times a session.

**Before Godot 4.5**, the `Logger` class does not exist, so capture is
simply unavailable (one line says so) and everything else works as
before. `track_error()` works on every version and is never capped or
switched off.

**Failed requests.** The SDK does not hook your game's `HTTPRequest`
nodes. Report a failed request yourself with `track_error()`; anything the
engine logs about it is captured like any other error.

### Performance health

Set `performance = true` (in the inspector, or on the autoload before it is
ready) to opt in. The SDK then samples the frame time once per second, keeps
at most 600 samples, and sends exactly one `health` event per session with
`rs_fps_median`, `rs_fps_p10`, and `rs_memory_mb` and `rs_boot_ms` where the
platform provides them. It goes out when the app is backgrounded (Android
and iOS), when the page is hidden (web) or when the game quits (desktop).
With no sample taken nothing is sent, and sampling never sends anything
itself. It is off by default.

## Ads and attribution

```gdscript
# A paid impression from a mediation callback. Revenue is MICROS of the
# currency as a digit string: 0.0015 USD is "1500". Never multiply a float.
Ravensight.track_ad_revenue("admob", "rewarded", "level_end", ad_value.value_micros, ad_value.currency_code)
Ravensight.track_ad_revenue("applovin", "interstitial", "", Ravensight.micros_from_revenue(revenue), "USD")
# Clicks, rewards and failures carry no revenue.
Ravensight.track_ad("applovin", "rewarded", "rewarded", {"placement": "shop"})
# Where this install came from, sent once per install.
Ravensight.set_attribution({"source": "store_referrer", "campaign": "spring"})
```

`format` is one of `banner`, `interstitial`, `rewarded`, `native`,
`app_open`, `other`; `result` one of `shown`, `clicked`, `failed`,
`rewarded`. Revenue goes on `shown` only and always with a three letter
currency, which is never converted. `micros_from_revenue()` formats the
double to 6 decimals and `micros_from_decimal_string()` rounds half up on the
digits. A malformed call returns `false`, logs one warning and sends
nothing. The events are named `rs_ad` and `rs_attribution` unless you pass
`event_name`.

`set_attribution()` takes `source` (`utm`, `store_referrer`, `organic` or a
partner name), `network`, `campaign`, `adset`, `creative` and `touch_time`
(epoch milliseconds). It is sent once per install: a flag saved in
`user://ravensight_attribution.save` stops later calls, and
`reset_device_id()` clears it. To let an attribution partner's install
callback name this device, pass `Ravensight.get_device_id()` to the partner
as its customer user id before the partner starts.

## Campaign links

A Ravensight campaign link adds `rs_link=<link id>` to the address it
redirects to. When that address is your game's web build, the SDK reads
`rs_link` from the page address (`location.search`) once, when it starts,
and sends it as `campaignLink` with the first session it opens. Nothing to
call.

A native build passes it on itself. Point the campaign link at your own
https page, and call `set_campaign_link()` from the deep link, universal
link, App Link or install referrer handler your game already has, with the
`rs_link` value of the incoming address:

```gdscript
# url is the address your link handler hands the game, such as
# https://yourgame.example/play?rs_link=64b0000000000000000000a1
func _on_link_opened(url: String) -> void:
	var query := url.get_slice("#", 0).get_slice("?", 1)
	for pair in query.split("&", false):
		if pair.get_slice("=", 0) == "rs_link":
			Ravensight.set_campaign_link(pair.get_slice("=", 1))
			break
```

`set_campaign_link()` returns `true` when the value is a link id (24 hex
characters, in any case) and `false`, changing nothing, for anything else.
A valid call replaces a link still waiting. Call it before the first session
opens if you can; a later call goes with the next session the SDK opens.

- **Sent once.** Only a session answer with a token clears it, so a failed
  attempt keeps it for the next one. Later sessions carry none.
- **Same consent as everything else.** With `consent = "opt_in"` it goes
  with the first session after the player's yes. An opted out player, a run
  with `enabled = false` or without a key sends nothing, and a playtest run
  never sends it.
- **Nothing is stored**, and the page address is left exactly as it is. The
  id is one your studio made, not personal data.
- The server keeps it only when it names a link of the same game. The player
  and the session are then counted on the Campaign links page, by link, and
  those players open in Player insights.

## Player privacy

The device id is 16 random bytes from the operating system's secure random
source, as hex, plus the OS name, generated on first run and saved in
`user://`. It is never derived from hardware or an advertising identifier,
so a game that sends gameplay events and nothing else needs no tracking
permission prompt. If your game offers a privacy setting, wire it:

```gdscript
Ravensight.set_tracking_enabled(false)  # saved; nothing is sent while off
Ravensight.reset_device_id()            # forget this install's analytics identity
```

Besides the events your game tracks, the SDK sends, when the engine reports
them without a permission prompt:

- **Device fields** on the session: `model` (`OS.get_model_name()`, left out
  on desktop where Godot has none), `osVersion` (`OS.get_version()`, the
  version only) and `gpu` (`RenderingServer.get_video_adapter_name()`). Each
  is at most 128 printable characters; none is a hardware identifier.
  Country is never sent by the SDK.
- **Campaign link**, once, on the next session: the `rs_link` value of the
  page address in a web build, or the id given to `set_campaign_link()`,
  when it is a link id. Nothing else from the address is read.

`set_tracking_enabled()` writes the choice at once and can be called at any
time, even from an autoload that runs before Ravensight's `_ready()`, or
while `enabled` is `false`. A saved opt-out wins over `enabled = true`: on
the next launch nothing is sent, not even the kill switch check. Turning it
off drops the queue and deletes the saved queue file. `reset_device_id()`
saves a new random id, drops the queue (and its file), the session and the
attribution flag, and returns the new id.

## Identify players who sign in

If your game has its own login, call `identify()` once the player signs in
and `reset_identity()` when they sign out. One person on two devices, or
before and after signing in, then counts as one player.

```gdscript
Ravensight.identify(account.analytics_id)  # after your own sign-in: a random id stored with the account
Ravensight.reset_identity()                # on sign-out
```

- **What is sent:** a salted hash of the id (`accountHash`, 64 hex
  characters, keyed with your game's own salt from the session answer) and
  the session token, once per session. The raw account id, an email or a
  name is never sent and never saved; until the first session answer the id
  is held in memory only.
- **Pass a random, high-entropy id**, such as a random UUID or a random
  analytics id you make once for each account and store with it, never a
  sequential database key, an email, a name or a handle. Your game's salt
  reaches every copy of the game, so anyone could hash 1, 2, 3 and onward
  and match a guessable id; a random one cannot be guessed. The hash is
  still a pseudonymous identifier for the player: declare it in your game's
  privacy notice. Pass it as a `String`; a whole number is accepted and used
  as its decimal digits, but a sequential number is exactly the guessable
  kind. A value that is empty, over 256 bytes of UTF-8 or contains `@` is
  refused: `identify()` returns `false` with one warning and nothing
  changes.
- **One event per identified session** on your usage balance. The same
  account again in the same session sends nothing; a refused or failed
  request is tried once more at the next session, never in a loop. A
  server without identify (404) or a hash it calls malformed stops it until
  the next launch; a second `no_session` answer in a row stops it until
  `reset_identity()`.
- **A different account** on the same device first does `reset_identity()`,
  which deletes the saved hash and switches to a fresh device id (as
  `reset_device_id()` does), so the next player is not linked to the last
  one. `reset_device_id()` alone keeps the identity.
- The hash is saved beside the device id in
  `user://ravensight_identity.save`. It never enters the event queue and
  never delays an event. Without a key, before the opt-in yes, or in a
  playtest run it is held in memory only; `set_tracking_enabled(false)`
  deletes it.

## Telling players

You do not need a permission prompt, but saying what the game sends is good
manners. A paragraph your game can show, in a settings screen or on its
store page:

> This game sends anonymous gameplay events (what happens in the game, never
> who you are) to Ravensight so we can improve it. You can turn this off in
> Settings at any time.

And the toggle behind "turn this off":

```gdscript
# an "Analytics" switch in your settings screen
func _on_analytics_toggled(on: bool) -> void:
	Ravensight.set_tracking_enabled(on)  # remembered across launches

# a "Forget me" button: a fresh random identity from now on
func _on_forget_me_pressed() -> void:
	Ravensight.reset_device_id()
```

## Playtest

When the Ravensight playtest runner launches your game, it passes
`RAVENSIGHT_PLAYTEST_TOKEN` and `RAVENSIGHT_PLAYTEST_RUN_ID` (or the
`--ravensight-playtest-token=` and `--ravensight-playtest-run-id=` launch
arguments). The SDK then sends the `X-Ravensight-Playtest` header on every
request, uses the device id `pt-<run id>` without reading or writing the
saved one, ignores the player's saved opt-out, and tags every event as
synthetic, so persona sessions never mix with real players.
`set_tracking_enabled()` and `reset_device_id()` do nothing in such a run
(they print one line), so a settings screen that re-applies a saved choice
cannot stop a paid run. A token without a run id sends nothing at all.

### Pausing for a playtest

A native game keeps running while the playtester decides what to do next.
With `RavensightPlaytestControl.gd` next to `Ravensight.gd`, the playtest
runner can freeze your game's clock while the playtester thinks, let it run
for a moment after each input, and slow it down.

- **Only in a playtest.** It starts only when the runner launched the game
  with `RAVENSIGHT_PLAYTEST_CONTROL`, `RAVENSIGHT_PLAYTEST_TOKEN` and
  `RAVENSIGHT_PLAYTEST_RUN_ID` set, on Windows, macOS or Linux, or on a
  test device: an Android emulator (where the runner sends the three as
  extras of the launch intent, read through the `AndroidRuntime` singleton
  of Godot 4.4 or later) or the iOS Simulator. A real phone or tablet never
  starts it. A player's build never has them, so it never opens a
  connection and never pauses. Launch arguments do not turn it on. Set
  `playtest_control = false` to switch it off anyway. On Android the game
  needs the INTERNET permission for the connection, as it does to send
  analytics.
- **This machine only.** The game connects to the runner on `127.0.0.1`.
  Each side proves it holds a secret that changes on every launch by
  answering the other's random challenge, and the secret itself is never
  sent; the game obeys nothing until the runner has proved it. Nothing is
  sent to Ravensight and nothing is charged.
- **A pause always ends.** After 30 seconds without word from the runner the
  game resumes by itself, and it resumes at once if the runner goes away.
  Your handler (below) is asked once for the running scale; if it returns
  `false`, the SDK still leaves the paused state and tells the runner, so
  only your own code can keep your game still. The runner can never set a
  scale above 1.
- **How it pauses.** `Engine.time_scale = 0`, and `Engine.time_scale = s`
  for slow motion; your own scale comes back when the runner lets go.
  Anything driven by real time (a UI tween set to ignore the time scale,
  `Time.get_ticks_msec()`) keeps moving, and the report says so. A game with
  its own clock can take over:

```gdscript
# In an autoload listed above Ravensight:
func _init() -> void:
	Ravensight.set_playtest_time_handler(_set_clock, true)  # true: nothing driven by real time moves while paused

func _set_clock(scale: float) -> bool:
	MyClock.speed = scale  # 0 means paused
	return true
```

### 3D view for the playtest

A 3D game can also let the runner read its camera, its player and its level
bounds, so the playtest can spot a player stuck on geometry or fallen out of
the world, a camera inside a wall or upside down, and moves that get
nowhere. It is opt in: register a view provider, in the same autoload as
above so the first connection offers it.

```gdscript
func _init() -> void:
	Ravensight.set_playtest_view_provider(_playtest_view)

func _playtest_view() -> Variant:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null  # a menu or a loading screen: no 3D view right now
	var player: CharacterBody3D = get_tree().get_first_node_in_group("player")
	return {
		"camera": {"position": cam.global_position, "forward": -cam.global_basis.z,
			"up": cam.global_basis.y, "obstructed": false},
		"player": {"name": player.name, "position": player.global_position,
			"velocity": player.velocity, "grounded": player.is_on_floor(),
			"against_wall": player.is_on_wall()},
		"world": {"min": Vector3(-30, -1, -30), "max": Vector3(30, 12, 30)},
		"game_paused": get_tree().paused,
	}
```

- **The shape.** Units are metres and Y is up. Each vector is a `Vector3`
  or an `Array` of three numbers. `forward` and `up` need not be unit
  length. `player`, `world` and `camera.obstructed_by` (the name of what is
  in the way, sent only when `obstructed` is `true`) may be left out.
  `game_paused` is your own pause menu, never the playtest's pause.
- **No view is never an error.** Return `null` when there is no 3D view.
  Anything that is not a `Dictionary`, a number that is not finite or is
  more than 1,000,000 in size, or a vector that is not three numbers counts
  as no view for that read. Names lose control characters and are cut to 64
  characters. Pass `Callable()` to remove the provider.
- **Read only when asked, on this machine only.** The provider runs only
  when the runner asks, and only the runner that launched the game reads
  the view. It is not sent to Ravensight; only the findings the runner draws
  from it join the playtest report.
- **Runs through the playtest driver addon** read the 3D view through the
  addon instead. This provider is for runs that use this pause hook.
- **Web exports** have no pause hook, and the same provider still works:
  on a page the playtest runner marked as a playtest, the SDK publishes the
  view on the page each frame, through `JavaScriptBridge`, for the runner
  to read when it measures each move. A player's page is never marked, so
  for players nothing is published. Nothing is published before a provider
  is set, or with `playtest_control = false`.

## Running the tests

The behaviour tests run headless with a fake transport and a fake clock, so
they need a Godot 4 binary but no network and no project:

```bash
bash tests/run.sh path/to/godot                      # the behaviour tests
bash check-gdscript.sh path/to/godot Ravensight.gd   # the parse check
```

`tests/run.sh` wraps `godot --headless --script tests/run.gd`, because
Godot's command line exits 0 even when a script fails to parse. For 0.3.0
both were run on macOS with Godot v4.8.dev1 (322 checks in 51 tests, all
passing). CI runs both with Godot 4.5-stable on every push
(`.github/workflows/parse.yml`). The tests replace the network layer; for
0.2.0 the real `HTTPRequest` path was also run once, by hand, against a
local stub server (settings, session, two batches, quit, and a request that
never answers giving up after 15 seconds), not against the hosted API.

For automatic error capture the tests drive the real `OS.add_logger()`
hook with `push_error()`, `push_warning()` and a worker thread, and skip
those engine checks on engines before 4.5. It was also run by hand on
Godot v4.8.dev1 in a sample project with the SDK as an autoload, against a
local stub server: a real script error, `push_error()`, a worker thread
warning and a repeated error all arrived as expected, within the caps and
scrubbed. It has not been run on a real engine older than 4.5.

## Full documentation

https://ravensight.io/docs/#godot-sdk

## License

MIT

## Remote configuration and experiments

Held release: the platform config endpoint must be deployed first. Config is
public game data, never a place for secrets. A successful session starts an
asynchronous config fetch using the existing ingest key.

```gdscript
Ravensight.config_ready.connect(func(source):
    var speed: float = Ravensight.get_config("movement_speed", 4.0)
    print("Config source: ", source, ", speed: ", speed))
Ravensight.fetch_config() # Explicit refresh with the cached ETag.
```

The readiness source is `network`, `cache` or `default`. Requests share an
in-flight fetch and use the SDK's bounded HTTP timeout. Network failures and
invalid documents preserve the last valid cache. A single persistent cache is
scoped to endpoint, key, device, platform and build. Playtests never persist it.
Opt-out and identity changes discard late responses. Getters use your fallback
for missing keys or a different type; JSON numbers accept float defaults and
whole numbers accept integer defaults. Arrays and dictionaries are copied.

A fetch alone exposes nothing: the player has not seen a variant until the
game uses a value. The first `get_config()` read in a session marks every
running experiment in the config as exposed. From then on every event
queued in that session carries `rs_exp_<key> = <variant>`, and one
`rs_exposure` event is sent at that moment, so a session with no later
gameplay still counts. A new session (on mobile, after `session_timeout`)
starts untagged until its own first read. An experiment that is gone from a
later fetch is no longer tagged. A well-formed `rs_exp_<key>` your game
sets itself is left alone. Tags are added when an event is queued, so an
event sent later from the saved queue keeps its variant. A fresh config response
uses one ordinary event; an unchanged ETag response is free. Keep safe defaults
in the game for its first launch and offline play.


## Screenshot Player Reports

Add `RavensightReports.gd` as a child of the Ravensight autoload. Optional
`RavensightReportOverlay.gd` supplies a capture/redaction UI; configure its
transport path and input action. Direct use:

```gdscript
$Ravensight/Reports.report_submitted.connect(func(id): print(id))
$Ravensight/Reports.report_failed.connect(func(reason): print(reason))
$Ravensight/Reports.submit_report("The door is stuck", screenshot_image)
# On an uncertain result, retry this helper without calling submit_report again:
$Ravensight/Reports.retry_report()
```

Images are copied, resized to at most 1600 pixels on the longest edge and encoded
as JPEG below 1,000,000 bytes. Redact private content before submission. The
server also validates and sanitizes images. Uploads use a presigned HTTPS form;
no SDK key or session token is sent to storage. The form is sent only to
Ravensight's own file host (or today's storage host until the switch); any other
address is refused before anything is sent and the report fails with the usual
upload failure. Uploads never follow a redirect.

`report_failed` still carries only a message. To tell failures apart, read
`last_failure_code` on the reports node when the signal arrives. It is set
before every `report_failed` and cleared when an attempt starts or succeeds:

| Code | Meaning |
| --- | --- |
| `invalid_upload` | The upload address was refused; nothing was sent. |
| `upload_failed` | The upload was answered with anything but a 2xx, a redirect included. |
| `report_session_changed` | The session, device or endpoint changed, or tracking was turned off. |
| `no_session` | No session could be opened. |
| `report_failed` | The report server refused the request or could not be reached. |
| `invalid_response` | The report server's answer could not be read. |
| `report_canceled` | The screenshot could not be saved. |

It is empty for a refused screenshot (empty or too large), a report that is
still processing, and a text-only send that may already be saved. The helper polls finalization for
up to 70 seconds; a timeout is pending, not success. Retry retains the client ID,
capture time, hash and session. Identity changes or revoked consent stop retries
instead of creating another paid report. Retry state is memory-only; keep the
helper alive. Starting a new submission is a new operation. Text-only fallback
requires the explicit `send_text_only()` action and cancellation of an existing
incomplete upload. Screenshot reports reserve 20,001 weighted events; text-only
reports use 1. Unfinished reservations expire server-side. Never auto-fallback.

## Contributing

Install the local checks once per clone: `git config core.hooksPath .githooks`. The pre-push hook then runs this repository's tests before every push, with a time limit, and refuses the push if they fail. CI runs nightly and on demand, not on pushes or pull requests, so this hook is where a change is checked first.
