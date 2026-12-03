# Ravensight.gd: Ravensight SDK for Godot 4
# Global autoload script for tracking game events against the hosted
# Ravensight API (/api/v1).
#
# Setup: Project -> Project Settings -> Autoload -> add this script,
# name it "Ravensight", enable it. Then set `ingest_key` (and `api_url` if
# you do not use https://api.ravensight.io) before the autoload's _ready()
# runs, e.g. from an earlier autoload, by editing the defaults below, or
# through the project setting ravensight/ingest_key. With no key the SDK is
# inert: no files, no requests, every call a no-op.
#
# Full guide: https://ravensight.io/docs/#godot-sdk

extends Node

## The SDK version. Bumped with every tagged release.
const VERSION := "0.9.0"

## --- Signals -------------------------------------------------------------

## Emitted once a session token has been issued and is ready to use.
signal config_ready(source: String)

signal session_ready
## Emitted when opening a session fails. `reason` is "invalid_key" when the
## ingest key was refused, otherwise the server's error code (or "offline").
signal session_failed(reason: String)
## Emitted when tracking turns off: source "server" for the kill switch,
## "player" for the player's opt-out (set_tracking_enabled(false)) or, with
## consent = "opt_in", for a start with no yes saved yet, "init" when the
## game turned the SDK off (enabled = false or set_enabled(false)), "key"
## when the server refused the ingest key and the run ended.
signal tracking_disabled(source: String)
## Emitted whenever get_status_reason() changes. `reason` is one of
## "no_key", "disabled", "invalid_key", "tracking_disabled", "offline",
## "rate_limited", "session_failed", "playtest_job_closed", or "" when
## nothing is wrong.
signal status_changed(reason: String)
## Emitted after a batch of events is delivered (the server answered 2xx).
## `count` is the number sent; the server may store fewer, e.g. it drops
## events whose timestamp is older than 90 days.
signal events_flushed(count: int)
## Emitted when a batch flush attempt fails (it is retried automatically,
## except a single event the server refuses with 400, which is dropped).
## Also emitted with "event_too_large" for an event whose data is over
## MAX_EVENT_BYTES as JSON, which is dropped before it is queued.
signal flush_failed(reason: String)
## Emitted when a feedback submission is accepted.
signal feedback_submitted
## Emitted when a feedback submission fails, locally ("disabled",
## "empty_message", "invalid_category", "invalid_rating", "no_session") or
## on the server (its error code).
signal feedback_failed(reason: String)
## EXPERIMENTAL: emitted with the result of fetch_suggestions().
## Suggestions are AI-generated design hints and may change shape over time.
signal suggestions_received(suggestions: Array)
## Emitted every time an event is queued, with the data actually queued
## (playtest tags included, in a playtest run). Lets something else in the
## running game mirror tracked events, e.g. a playtest driver watching
## gameplay from outside the process.
signal event_tracked(event_name: String, data: Dictionary)

## --- Configuration ---------------------------------------------------------

## The Ravensight API host. With or without a trailing "/api/v1" and with or
## without a trailing slash: see api_base(). Empty means the default.
@export var api_url: String = "https://api.ravensight.io"

## Your game's PUBLISHABLE ingest key (gt_live_... or, for a build anyone
## can download, a public gt_pub_... key), copied from the Ravensight
## dashboard. This key is safe to ship inside your game binary: it can open
## sessions, read the tracking kill switch and read this game's design
## suggestions. It can NOT read analytics, feedback, or manage your account.
## Rotate it from the dashboard if it ever needs to change.
## Empty (the default) falls back to the project setting
## ravensight/ingest_key; empty there too, the SDK is inert for the run: it
## writes no files, makes no request and every call is a quiet no-op.
@export var ingest_key: String = ""

## True silences the one warning an inert start (no key) prints.
@export var optional: bool = false

## "opt_out" (the default): tracking runs until the player turns it off.
## "opt_in": nothing happens before the player's yes through
## set_tracking_enabled(true): no device id, no settings check, no session,
## and events tracked before the yes are dropped. The yes is saved at
## OPTIN_PATH. Anything else counts as "opt_out".
@export var consent: String = "opt_out"

## A short label of your own for this build, such as "native-release",
## "web-itch" or "native-demo", sent on the session as `distribution`. At
## most 40 characters (UTF-16 units, as the server counts them), no control
## characters; anything else is not sent (one warning). Empty sends nothing.
@export var distribution: String = ""

## Reported to the server as the client's game version.
@export var game_version: String = "1.0.0"

## False turns the SDK off for this run: no request of any kind, nothing
## queued, no game_started, until set_enabled(true). Never saved. For a
## player's own choice use set_tracking_enabled(), which is saved.
@export var enabled: bool = true
## Lets a Ravensight playtest pause this game between the playtester's
## decisions (RavensightPlaytestControl.gd). It only ever starts when the
## playtest runner launched the game; set false to switch it off anyway.
@export var playtest_control: bool = true

## Maximum number of not-yet-sent events kept in memory while offline or
## between flushes. Oldest events are dropped first once this is exceeded
## (a queued game_started is kept).
@export var max_queue_size: int = 500

## Seconds an event may wait so it can go out with others. 50 waiting
## events are sent at once without waiting.
@export var flush_interval: float = 5.0

## On Android and iOS: how long the app may sit in the background before
## the session counts as over (game_exited at the moment it went to the
## background, then a new session with game_started on return).
@export var session_timeout: float = 1800.0

## Opt-in per-session performance sampling. When true the SDK samples the
## frame time once per second, and sends one `health` event per session
## (frames per second median and 10th percentile, memory where the platform
## exposes it, boot time) when the app goes to the background (mobile), the
## page is hidden (web) or the game quits (desktop). Off by default.
@export var performance: bool = false

## Automatic error capture, on by default (Godot 4.5 and later only; on
## older 4.x it is simply unavailable). Script errors, push_error() and
## push_warning() become ordinary `error` events. Nothing is installed
## without a key, before the player's consent, or while the game's
## Errors setting on the server is off. Set false to opt the game out; see
## set_error_capture() for changing it during the run.
@export var error_capture: bool = true

## --- Constants --------------------------------------------------------------

const MAX_BATCH_SIZE: int = 50          # server hard limit on /track/batch
const DEFAULT_RETRY_SECONDS: float = 10.0
const MAX_BACKOFF_SECONDS: float = 300.0  # cap exponential backoff at 5 min
## Backoff waits are multiplied by a random factor of at least this and
## below 1, so many games that failed together do not retry together.
## Retry-After is never spread.
const JITTER_MIN_FACTOR: float = 0.5
## The largest event the API accepts, measured as the server measures it:
## the JSON of the event's data. Bigger events are dropped before queueing.
const MAX_EVENT_BYTES: int = 8192
const MAX_DISTRIBUTION_LENGTH: int = 40
const CONSENT_OPT_OUT := "opt_out"
const CONSENT_OPT_IN := "opt_in"
## Every request gives up after this long and counts as offline.
const REQUEST_TIMEOUT_SECONDS: float = 15.0
## A batch 401 reopens the session at most this many times in a row; the
## next 401 in a row waits for the backoff.
const MAX_REAUTH_ATTEMPTS: int = 1
## The categories the feedback endpoint accepts. Anything else is refused
## before it is sent.
const FEEDBACK_CATEGORIES: Array[String] = ["bug", "suggestion", "complaint", "praise", "playtest", "other"]
## Where this install's random device id lives (see _load_or_create_device_id).
const HEALTH_RESERVOIR_SIZE: int = 600
const HEALTH_SAMPLE_SECONDS: float = 1.0
const MAX_ERROR_MESSAGE_CHARS: int = 200
const MAX_ERROR_STACK_CHARS: int = 2000
const MAX_ERROR_TYPE_CHARS: int = 100
## Device caps on automatic capture, per session. Over a cap the capture
## is dropped silently. Manual track_error() calls are never capped.
const ERROR_CAPTURE_MAX_PER_SESSION: int = 30
const ERROR_CAPTURE_MAX_PER_KEY: int = 3
const ERROR_CAPTURE_MAX_TRAILS: int = 10
## A token bucket: at most this many captures a minute, refilled evenly.
const ERROR_CAPTURE_PER_MINUTE: int = 6
## Boot errors held in memory until the game's switch is known.
const MAX_HELD_ERRORS: int = 5
## Engine source files that log the SDK's own request failures (HTTP, TLS,
## sockets). With an SDK request in flight and no script frame, an error
## from one of them is the SDK's own and never captured.
const SDK_NETWORK_FILES: Array[String] = ["scene/main/http_request", "core/io/http_client", "core/io/stream_peer", "core/io/ip", "core/io/net_socket", "drivers/unix/net_socket", "drivers/unix/ip_unix", "drivers/windows/net_socket", "platform/web/http_client", "modules/mbedtls/"]
## The trail: the last TRAIL_LINES lines, each at most TRAIL_LINE_CHARS,
## sent joined (oldest first) and at most TRAIL_CHARS.
const TRAIL_LINES: int = 20
const TRAIL_LINE_CHARS: int = 120
const TRAIL_CHARS: int = 1500
## The ErrorType names of Godot's Logger, sent as rs_error_type.
const LOGGER_ERROR_TYPES: Array[String] = ["ERROR", "WARNING", "SCRIPT", "SHADER"]

## The Logger subclass behind automatic capture. Kept as source and
## compiled at run time, only on Godot 4.5 and later: a script that extends
## Logger does not parse on older engines, and this keeps the SDK one file.
## It runs on whatever thread logged, so it only copies plain values into a
## Mutex-guarded buffer; the SDK drains that buffer on the main thread.
const _LOGGER_SOURCE := """extends Logger
const MAX_ERRORS := 64
const MAX_MESSAGES := 32
const MAX_FRAMES := 20
var active := true
var want_messages := false
var sdk_busy := false
var sdk_requests := 0
var _mutex := Mutex.new()
var _errors: Array = []
var _messages: Array = []
var _seq := 0

func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	if not active:
		return
	var frames: Array = []
	for bt in script_backtraces:
		if bt == null:
			continue
		for i in mini(bt.get_frame_count(), MAX_FRAMES):
			frames.append([bt.get_frame_function(i), bt.get_frame_file(i), bt.get_frame_line(i)])
	var own := sdk_busy and OS.get_thread_caller_id() == OS.get_main_thread_id()
	_push(_errors, MAX_ERRORS, {"kind": "error", "function": function, "file": file, "line": line, "code": code.substr(0, 1000), "rationale": rationale.substr(0, 1000), "type": error_type, "frames": frames, "own": own, "net": sdk_requests > 0, "ms": Time.get_ticks_msec()})

func _log_message(message: String, error: bool) -> void:
	if not active or not want_messages:
		return
	_push(_messages, MAX_MESSAGES, {"kind": "message", "text": message.substr(0, 400), "error": error, "ms": Time.get_ticks_msec()})

## Errors and printed lines have separate buffers, so a flood of printed
## lines never pushes out an error.
func _push(buffer: Array, limit: int, entry: Dictionary) -> void:
	_mutex.lock()
	_seq += 1
	entry["seq"] = _seq
	if buffer.size() < limit:
		buffer.append(entry)
	_mutex.unlock()

## Everything buffered, in the order it was logged.
func drain() -> Array:
	_mutex.lock()
	var out := _errors + _messages
	_errors = []
	_messages = []
	_mutex.unlock()
	out.sort_custom(func(x, y): return x["seq"] < y["seq"])
	return out
"""

## The persisted queue (docs: delivery contract). One file per ingest key,
## named by the 64-bit FNV-1a hash of the key, written atomically.
const QUEUE_DIR: String = "user://ravensight/"
const QUEUE_FORMAT_VERSION: int = 2
## The most events kept, across every session's group.
const QUEUE_MAX_EVENTS: int = 500
## Events older than this are dropped when the queue is loaded: the server
## keeps nothing past 90 days.
const QUEUE_MAX_AGE_MS: int = 89 * 86400 * 1000
## Request bodies of at least this many bytes are sent gzip compressed.
const GZIP_MIN_BYTES: int = 1024

## Device fields sent on the session: each at most this many characters.
const DEVICE_FIELD_MAX_CHARS: int = 128

## Ads and attribution (docs: ads and attribution contract).
const AD_FORMATS: Array[String] = ["banner", "interstitial", "rewarded", "native", "app_open", "other"]
const AD_RESULTS: Array[String] = ["shown", "clicked", "failed", "rewarded"]
## Present once this install has sent its attribution event.
const ATTRIBUTION_SENT_PATH: String = "user://ravensight_attribution.save"

const DEVICE_ID_PATH: String = "user://device_id.save"
## identify(): {"salt", "accountHash"} as JSON, beside the device id. Never
## the account id.
const IDENTITY_PATH: String = "user://ravensight_identity.save"
const IDENTIFY_MAX_BYTES: int = 256
## A campaign link id: 24 hex characters, sent lowercased.
const CAMPAIGN_LINK_LENGTH: int = 24
## Present only while the player has opted out (see set_tracking_enabled).
const OPTOUT_PATH: String = "user://ravensight_optout.save"
## With consent = "opt_in": present only once the player has said yes.
const OPTIN_PATH: String = "user://ravensight_optin.save"
## Present only while the app is in the background on Android or iOS.
const BACKGROUND_MARKER_PATH: String = "user://ravensight_bg.save"
const INVALID_KEY_MESSAGE := "Ravensight: ingest key refused (invalid_key), sending stopped for this run. Check your gt_live_ key."

## --- State -------------------------------------------------------------------

var device_id: String = ""
var _config_document: Dictionary = {}
var _config_scope: String = ""
var _config_pending: bool = false
var _config_generation: int = 0
const CONFIG_PATH := "user://ravensight_config.json"


## The open session's token, or "" until one opens. Read it if your game
## server should join the same session (send it as `joinToken`, see the
## HTTP API). Never write it.
var session_token: String = ""

## identify(): {"salt", "accountHash"} once hashed, else {}.
var _identity: Dictionary = {}
## A valid account id waiting for the salt or the player's yes. Memory only.
var _held_account_id: String = ""
var _has_held_account: bool = false
## The game's identify salt from the session answer; _identify_salt_state
## is 0 before any answer, 1 known, 2 when the answer had none (an older
## server: identify is unavailable this launch).
var _identify_salt: String = ""
var _identify_salt_state: int = 0
## Bumped whenever the identity is replaced or forgotten: a late answer for
## an older one changes nothing.
var _identify_generation: int = 0
## The session token identify was last sent on: once per session.
var _identify_sent_on: String = ""
## A 404 or invalid_account_hash: no more tries this launch.
var _identify_stopped: bool = false
var _identify_no_session_retried: bool = false
## A second no_session in a row: no more tries until reset_identity().
var _identify_no_session_stopped: bool = false
## The campaign link waiting for the next session this SDK opens for its own
## player (24 lowercase hex characters), or "". Memory only, never saved.
var _campaign_link: String = ""
var session_expires_at: int = 0
var _session_request_pending: bool = false
## Bumped every time a session is requested or dropped. Bound into each
## session request's callback so a stale response (from a request
## superseded by a newer one, e.g. set_playtest_context() switching identity
## mid-flight) is ignored instead of clobbering session state.
var _session_request_generation: int = 0

## Read-only: true while events are collected and sent. False when the game
## turned the SDK off (enabled), the player opted out, the server kill
## switch is off, or a playtest run was refused.
var tracking_enabled: bool:
	get:
		return _is_active()
	set(_value):
		push_warning("Ravensight: tracking_enabled is read-only, use set_tracking_enabled() or set_enabled()")

## The player's persisted opt-out, read from OPTOUT_PATH when the SDK is
## constructed, before anything can queue or send an event.
var _player_opted_out: bool = false
## The server kill switch said off (settings check or a 403
## tracking_disabled). Final for the rest of the run.
var _killed: bool = false
## The server refused the ingest key (401 or 403 that is not the kill
## switch or a playtest refusal). Final for the rest of the run.
var _key_refused: bool = false
## Started with no ingest key: inert for the rest of the run.
var _no_key: bool = false
## The distribution label actually sent, after validation.
var _distribution: String = ""
## rs_event_id parts: a per-launch nonce from the secure random source and
## a counter.
var _event_nonce: String = ""
var _event_counter: int = 0
var _settings_checked: bool = false
var _settings_pending: bool = false
## Set at the end of _ready(). Before that, track_event() only queues.
var _is_ready: bool = false

var pending_events: Array = []
var _flush_in_progress: bool = false
## Bumped every time the queue is discarded (opt-out, reset_device_id(), the
## kill switch). Bound into each batch request's callback so a response for
## a batch taken from the old queue is ignored, instead of slicing that
## many events off the front of the new one.
var _queue_generation: int = 0
## When a 400 forced a split, flushes use this reduced batch size until the
## poison event is isolated and dropped (0 = no split active).
var _split_batch_size: int = 0
## When above 0, the first this-many queued events belong to the current
## session and the session is dropped once they are delivered (the mobile
## background rule: game_exited goes out under the old session, then a new
## one opens for game_started).
var _session_boundary: int = 0
## _now() when the oldest unsent event was queued, or -1.
var _first_queued_at: float = -1.0
var _reauth_attempts: int = 0

var _backoff_seconds: float = DEFAULT_RETRY_SECONDS
## _now() at which the retry wait ends, or -1 when none is running.
var _retry_at: float = -1.0
## True when the running wait came from the server (Retry-After), which an
## explicit flush() does not cut short.
var _retry_from_server: bool = false

var _started_queued: bool = false
var _exit_queued: bool = false
## Unix time the SDK was constructed.
var _start_unix: int = 0
## The same moment in milliseconds: game_started's timestamp.
var _start_unix_ms: int = 0
## Unix time the app went to the background on Android or iOS, or 0.
var _backgrounded_at: int = 0
## The same moment in milliseconds: the old session's game_exited timestamp.
var _backgrounded_at_ms: int = 0

var _status_reason: String = ""
## The latest transient failure: "", "offline", "rate_limited" or
## "session_failed". get_status_reason() reports it when nothing worse holds.
var _transient_reason: String = ""
var _logged_once: Dictionary = {}

## The open session's `origin` from the /session answer, stored exactly as
## received, or {}. Every event queued under the session keeps a reference
## to it, so an event sent by a later session can say where it came from.
var _session_origin: Dictionary = {}
## The open session's signing secret, in memory only, or "".
var _signing_secret: String = ""
## Seconds to add to the device clock for a signature timestamp, measured
## from the session answer's serverTime.
var _clock_offset: int = 0
## True once the persisted queue has been read this run.
var _queue_loaded: bool = false
## True while a deferred queue write is scheduled.
var _queue_write_scheduled: bool = false
## Set by a 415 (or a 413 for one compressed event): the next batch is sent
## uncompressed, once.
var _send_plain: bool = false
## Events at the queue's front in the batch in flight.
var _inflight_size: int = 0
## Whether the last batch went gzip compressed.
var _last_batch_compressed: bool = false
## Events the SDK let go of, by reason. See get_delivery_stats().
var _delivery_stats: Dictionary = {"dropped_overflow": 0, "dropped_too_old": 0, "dropped_refused": 0}
## Experiments this session has used, key to variant (see get_config()).
var _exposed: Dictionary = {}
## Compiled once: the characters JSON must escape.
var _json_control: RegEx = null

## --- Quit handling --------------------------------------------------------------

## When true (the default), the SDK takes over the window close so the last
## events, including game_exited, can be sent: it sets the SceneTree's
## auto_accept_quit to false in _ready(), and on a close request it flushes,
## then quits once the flush is answered or after
## QUIT_FLUSH_TIMEOUT_SECONDS, whichever comes first. The Android back
## button is handled the same way when the project's
## application/config/quit_on_go_back setting is on. Set this to false
## before the autoload is ready if your game manages the window close
## itself, e.g. with a confirm dialog; the SDK then only flushes on a close
## request, and your game quits with Ravensight.quit(), which sends
## game_exited.
## It is also treated as false when auto_accept_quit is already off at
## _ready().
@export var handle_quit: bool = true

## Longest the SDK delays a quit while it waits for the final flush.
const QUIT_FLUSH_TIMEOUT_SECONDS: float = 1.5

## True when the SDK owns the window close (see handle_quit).
var _owns_close_quit: bool = false
## True when the SDK owns the Android back button quit (see handle_quit).
var _owns_go_back_quit: bool = false
## Set once the flush then quit sequence has started.
var _quitting: bool = false
var _quit_called: bool = false
var _quit_deadline: float = -1.0
var _quit_exit_code: int = 0

## Health sampling state: a ring of at most HEALTH_RESERVOIR_SIZE frames
## per second readings, the seconds since the last reading, and whether this
## session already sent its one health event.
var _fps_samples: Array = []
var _fps_next: int = 0
var _sample_clock: float = 0.0
var _health_sent: bool = false
var _boot_ms: int = -1
var _last_memory_mb: float = -1.0

## Error capture state. The game's switch arrives on the settings and
## session answers as errorCapture: {enabled, trail}; absent means enabled,
## no trail. Before the first answer the Logger is already installed, but
## what it captures is held (at most MAX_HELD_ERRORS) and sent only once an
## answer says capture is on, otherwise discarded unsent.
var _error_settings_known: bool = false
var _held_errors: Array = []
var _error_server_enabled: bool = true
var _error_trail_enabled: bool = false
## The installed Logger (an instance of _LOGGER_SOURCE), or null.
var _error_logger: Object = null
var _error_logger_script: GDScript = null
## Set once compiling the Logger failed, so it is never retried this run.
var _error_logger_failed: bool = false
var _template_rules: Array = []
var _long_run_rules: Array = []
## _ticks_msec() when the current session began: trail lines count from it.
var _session_start_ms: int = 0
## Per session caps (see ERROR_CAPTURE_MAX_PER_SESSION and friends).
var _errors_captured: int = 0
var _errors_by_key: Dictionary = {}
var _trails_sent: int = 0
var _error_tokens: float = float(ERROR_CAPTURE_PER_MINUTE)
var _error_tokens_at: float = -1.0
## The trail ring: at most TRAIL_LINES formatted lines, oldest first.
var _trail: Array = []
var _scrub_rules: Array = []
var _jwt_rules: Array = []
var _email_at: RegEx = null

## Sampled positions for Level heatmaps. The game's switch arrives on the
## settings and session answers as positionSampling: {intervalSeconds};
## only POSITION_SAMPLE_SECONDS turn it on, anything else (absent, 0, 1) is
## off. Nothing is sampled until the game also calls sample_positions().
const POSITION_SAMPLE_SECONDS: Array[int] = [2, 5, 10, 30, 60]
## The most position samples one session sends.
const MAX_POSITION_SAMPLES: int = 3600
## Seconds between samples from the latest answer, or 0 (off).
var _position_sample_seconds: int = 0
var _position_getter: Callable = Callable()
var _position_getter_set: bool = false
## _now() at which the next sample is due, or -1.0 while not sampling.
var _position_next_at: float = -1.0
## Samples sent in this session, and the session token they count against.
var _position_count: int = 0
var _position_count_token: String = ""
var _position_shape_warned: bool = false
var _position_freed_warned: bool = false
## Set while the app is paused or hidden (NOTIFICATION_APPLICATION_PAUSED,
## sent on mobile backgrounding and when a web page is hidden).
var _app_paused: bool = false

## --- Playtest mode ------------------------------------------------------------
##
## Set from RAVENSIGHT_PLAYTEST_TOKEN and RAVENSIGHT_PLAYTEST_RUN_ID (or the
## --ravensight-playtest-token= and --ravensight-playtest-run-id= launch
## args) when this run is driven by the Ravensight CLI's playtest runner.
## Empty in a normal player build, which never sends the playtest header or
## tags below.

## The playtest auth token, sent as the X-Ravensight-Playtest header on every
## request. Empty outside a playtest run.
var playtest_token := ""
## Tags merged into every tracked event's data while playtest_token is set;
## see set_playtest_context().
var _playtest_tags := {}
## Set when the server has permanently rejected this run's playtest token,
## reports the job closed, or a token arrived without a run id. Nothing is
## sent for the rest of the run. Cleared only by a fresh
## set_playtest_context() call, which is a genuinely new attempt.
var _playtest_blocked: bool = false
var _playtest_reason: String = ""

## --- Lifecycle ----------------------------------------------------------------

func _init() -> void:
	_start_unix = _unix_now()
	_session_start_ms = _ticks_msec()
	_start_unix_ms = _unix_now_ms()
	_apply_playtest_env()
	if playtest_token.is_empty():
		# Read only: a saved id is used, but none is created before _ready()
		# knows there is a key and, with consent = "opt_in", a yes.
		device_id = _read_saved_device_id()
		_identity = _read_saved_identity()
		# Read now, so a track_event() or set_tracking_enabled() from an
		# earlier autoload already sees the player's choice.
		_player_opted_out = not _saved_choice()

func _ready() -> void:
	_is_ready = true
	# Before the key check: a keyless development build can still be paused.
	_start_playtest_control()
	_start_web_view3d()
	if ingest_key.strip_edges().is_empty():
		ingest_key = str(ProjectSettings.get_setting("ravensight/ingest_key", "")).strip_edges()
	if ingest_key.strip_edges().is_empty():
		# A keyless clone or a development build: inert, not an error. No
		# file, no request, no timer, and the window close is left alone.
		_no_key = true
		_clear_queue()
		set_process(false)
		if not optional:
			_log_once("no_key", "Ravensight: no ingest_key, so analytics is off for this run (set optional = true to silence this line)", true)
		_update_reason()
		return
	# Keep the timers running while the game is paused, so a paused game
	# still sends and still quits.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_take_over_quit()
	_distribution = _validated_distribution()
	_read_page_campaign_link()

	if playtest_token.is_empty():
		# The game may have set `consent` after construction: read the
		# choice again for the final mode.
		_player_opted_out = not _saved_choice()
		if not _player_opted_out:
			_load_identity()
		else:
			# Never used before the player's yes (an opt-out deleted it anyway).
			_identity = {}
	_is_ready = true
	_boot_ms = _ticks_msec()

	_send_exit_marker_if_any()

	if _playtest_blocked:
		_clear_queue()
		_update_reason()
		return
	if not enabled:
		_clear_queue()
		print("Ravensight: disabled for this run (enabled = false)")
		_update_reason()
		tracking_disabled.emit("init")
		return
	if _player_opted_out:
		# Nothing leaves the device, not even the settings check, and
		# anything an earlier autoload tracked is dropped.
		_clear_queue(true)
		if _consent_mode() == CONSENT_OPT_IN:
			print("Ravensight: waiting for the player to opt in (consent = \"opt_in\")")
		else:
			print("Ravensight: tracking disabled by player opt-out")
		_update_reason()
		tracking_disabled.emit("player")
		return
	_activate(true)

func _process(delta: float) -> void:
	_tick()
	_sample_frame(delta)

## Runs the timers: the retry wait, the batching window and the quit
## deadline. Called every frame.
func _tick() -> void:
	_drain_error_logger()
	var t := _now()
	if _retry_at >= 0.0 and t >= _retry_at:
		_retry_at = -1.0
		_retry_from_server = false
		_flush_pending()
	if _retry_at < 0.0 and _first_queued_at >= 0.0 and t - _first_queued_at >= flush_interval:
		_flush_pending()
	if _quitting and _quit_deadline >= 0.0 and t >= _quit_deadline:
		_finish_quit()
	if _position_next_at >= 0.0 and t >= _position_next_at:
		# One sample per interval: a long frame never sends a burst.
		_position_next_at = t + float(_position_sample_seconds)
		_sample_position()

## Starts tracking once the SDK is ready and active: queues game_started
## (once per run) and runs the kill switch check if it has not run.
## `at_boot` stamps game_started with the launch time; a game enabled later
## in the run stamps it with the time it was enabled.
func _activate(at_boot: bool = false) -> void:
	if not _is_ready or not _is_active():
		return
	_update_reason()
	_load_queue()
	_queue_game_started(at_boot)
	if not _settings_checked:
		_check_server_settings()
	else:
		_flush_pending()

## Godot quits the moment a close request arrives while auto_accept_quit is
## on, which leaves no time to send anything. Unless the game opted out (see
## handle_quit), the SDK turns that off and quits itself after the final
## flush. The Android back button quits through a separate switch,
## quit_on_go_back, so it is taken over only when the project has it on.
func _take_over_quit() -> void:
	var tree := get_tree()
	if not handle_quit or not tree.auto_accept_quit:
		return
	tree.auto_accept_quit = false
	_owns_close_quit = true
	if bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)) and tree.quit_on_go_back:
		tree.quit_on_go_back = false
		_owns_go_back_quit = true

func _exit_tree() -> void:
	# Errors the logger buffered are queued, then the queue is saved for the
	# next launch.
	_drain_error_logger()
	_persist_queue()
	_uninstall_error_logger()
	stop_sampling_positions()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			if _owns_close_quit:
				_flush_then_quit(0)
			else:
				_flush_on_close_request()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if _owns_go_back_quit:
				_flush_then_quit(0)
			else:
				# The back button does not quit this project: just send what
				# is queued, in case the app is about to be backgrounded.
				_flush_pending(true)
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
			if _is_mobile():
				_on_backgrounded()
			else:
				if _is_web():
					_send_health_once()
				_flush_pending(true)
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
			if _is_mobile():
				_on_foregrounded()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			# Focus loss is not an exit: nothing is queued, the queue is sent.
			_flush_pending(true)

## Quits the game after sending game_exited and the queue, holding the quit
## at most QUIT_FLUSH_TIMEOUT_SECONDS. Call it from your own Quit button
## instead of get_tree().quit(); it works whatever handle_quit is.
func quit(exit_code: int = 0) -> void:
	_flush_then_quit(exit_code)

## The game manages the window close itself, e.g. with a "really quit?"
## dialog that may be cancelled: send what is queued. game_exited is left to
## the game's own Ravensight.quit(), so a cancelled close sends no exit.
func _flush_on_close_request() -> void:
	_flush_pending(true)

## Records game_exited, sends the queue and quits when that flush is answered
## or after QUIT_FLUSH_TIMEOUT_SECONDS, whichever comes first. A flush already
## in flight is not interrupted: game_exited is queued behind it and sent by
## the follow-up flush that a successful response starts.
func _flush_then_quit(exit_code: int) -> void:
	if _quitting:
		return
	_quitting = true
	_quit_exit_code = exit_code
	_send_health_once()
	_queue_game_exited()
	_persist_queue()
	if not _is_ready or not _is_active() or pending_events.is_empty():
		_finish_quit()
		return
	_flush_pending(true)
	if not (_flush_in_progress or _session_request_pending):
		# Nothing could go out (no session and none could be opened).
		_finish_quit()
		return
	_quit_deadline = _now() + QUIT_FLUSH_TIMEOUT_SECONDS

func _finish_quit() -> void:
	if _quit_called:
		return
	_quit_called = true
	_quit_tree(_quit_exit_code)

func _quit_tree(exit_code: int) -> void:
	# quit() may be called before this node is in the tree.
	var tree := get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree
	if tree:
		tree.quit(exit_code)

## --- Mobile background (Android and iOS) -------------------------------------

func _is_mobile() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios")

func _is_web() -> bool:
	return OS.has_feature("web")

func _ticks_msec() -> int:
	return Time.get_ticks_msec()

## Megabytes of memory in use, or -1.0 where the platform does not say.
func _memory_mb() -> float:
	var bytes := OS.get_static_memory_usage()
	if bytes <= 0:
		return -1.0
	return float(bytes) / 1048576.0

## The app went to the background. Mobile may kill it there without another
## notification, so the queue is sent now and a small marker is saved: if
## the app never comes back, the next launch reports game_exited for this
## session from the marker. No event is queued.
func _on_backgrounded() -> void:
	if not _is_ready or not _is_active():
		return
	_backgrounded_at = _unix_now()
	_backgrounded_at_ms = _unix_now_ms()
	_send_health_once()
	# The app may be killed in the background without another word.
	_persist_queue()
	_flush_pending(true)
	if playtest_token.is_empty() and not session_token.is_empty():
		_write_text(BACKGROUND_MARKER_PATH, JSON.stringify({
			"sessionToken": session_token,
			"expiresAt": session_expires_at,
			"backgroundedAt": _backgrounded_at,
			"backgroundedAtMs": _backgrounded_at_ms,
			"origin": _session_origin,
		}))

## Back in the foreground. Under session_timeout nothing happens. At or past
## it, the old session ends with game_exited at the moment the app went to
## the background, and a new one starts with game_started now.
func _on_foregrounded() -> void:
	# A resume delivered before _ready() is the launch itself: the marker
	# from an earlier run is _ready()'s to read.
	if not _is_ready:
		return
	_remove_file(BACKGROUND_MARKER_PATH)
	var backgrounded_at := _backgrounded_at
	_backgrounded_at = 0
	if backgrounded_at <= 0 or not _is_active():
		return
	if float(_unix_now() - backgrounded_at) < session_timeout:
		return
	_queue_game_exited(_backgrounded_at_ms)
	# Everything queued so far belongs to the old session; once it is
	# delivered the session is dropped and a new one opens. What is queued
	# from now on joins the new session, not the old one's origin.
	_session_boundary = pending_events.size()
	_session_origin = {}
	_reset_session_scope()
	_health_sent = false
	_fps_samples.clear()
	_fps_next = 0
	_started_queued = false
	_exit_queued = false
	_reset_error_session()
	_queue_game_started(false)
	_flush_pending(true)

## On launch: a marker left by a run that was killed in the background
## reports that run's game_exited, one attempt, then the marker is deleted
## whatever the answer.
func _send_exit_marker_if_any() -> void:
	if not playtest_token.is_empty():
		return
	var text := _read_text(BACKGROUND_MARKER_PATH)
	if text.is_empty():
		return
	_remove_file(BACKGROUND_MARKER_PATH)
	if not enabled or _player_opted_out:
		return
	var marker = JSON.parse_string(text)
	if not (marker is Dictionary):
		return
	var token := str(marker.get("sessionToken", ""))
	var expires_at := int(marker.get("expiresAt", 0))
	var backgrounded_at := int(marker.get("backgroundedAt", 0))
	# A marker from before milliseconds holds seconds, which the server still reads.
	var exited_at := int(marker.get("backgroundedAtMs", backgrounded_at))
	var origin = marker.get("origin")
	if origin is Dictionary and not origin.is_empty() and backgrounded_at > 0:
		# Queued like any event and sent under this run's session with the
		# old session's origin, so it is retried and signed like the rest.
		if _enqueue("game_exited", {}, exited_at) != null:
			pending_events[-1]["_origin"] = origin
		return
	if token.is_empty() or backgrounded_at <= 0 or _unix_now() >= expires_at:
		return
	var body := JSON.stringify({"events": [{"event": "game_exited", "data": {}, "timestamp": exited_at}]})
	_send("POST", "/track/batch", ["Content-Type: application/json", "X-Session-Token: " + token], body, _ignore_response)

func _ignore_response(_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	pass

## --- Device ID persistence ----------------------------------------------------

func _load_or_create_device_id() -> String:
	# A saved id is kept only when it has the random shape that
	# _generate_device_id() produces. SDKs before the random id saved
	# OS.get_unique_id() + "_" + OS.get_name() + "_" + a timestamp, which is
	# derived from the hardware or OS install; such an id is replaced with a
	# fresh random one (and saved) so an upgraded install carries no hardware
	# identifier either. That install starts a new analytics identity.
	var saved_id := _read_saved_device_id()
	if not saved_id.is_empty():
		return saved_id
	var new_id := _generate_device_id()
	_write_text(DEVICE_ID_PATH, new_id)
	return new_id

## The saved device id when it has the random shape, otherwise "". Never
## writes.
func _read_saved_device_id() -> String:
	var saved_id := _read_text(DEVICE_ID_PATH).strip_edges()
	return saved_id if _is_random_device_id(saved_id) else ""

## Makes sure this install has a device id: called once there is a key and
## the player's choice allows it. Events queued before it get their
## rs_event_id here.
func _load_identity() -> void:
	if not playtest_token.is_empty():
		return
	if device_id.is_empty():
		device_id = _load_or_create_device_id()
	_stamp_event_ids()

## --- Consent ------------------------------------------------------------------

## "opt_in" or "opt_out" from the consent option; anything else is opt_out.
func _consent_mode() -> String:
	return CONSENT_OPT_IN if consent == CONSENT_OPT_IN else CONSENT_OPT_OUT

## The player's saved choice for the consent mode: true when tracking may
## run. opt_out: on unless an opt-out was saved. opt_in: off unless a yes
## was saved.
func _saved_choice() -> bool:
	if _consent_mode() == CONSENT_OPT_IN:
		return FileAccess.file_exists(_path(OPTIN_PATH))
	return not FileAccess.file_exists(_path(OPTOUT_PATH))

## Saves the player's choice in the file the consent mode reads.
func _save_choice(on: bool) -> void:
	if _consent_mode() == CONSENT_OPT_IN:
		if on:
			_write_text(OPTIN_PATH, "1")
		else:
			_remove_file(OPTIN_PATH)
	elif on:
		_remove_file(OPTOUT_PATH)
	else:
		_write_text(OPTOUT_PATH, "1")

## The distribution option when it is valid, otherwise "" (one warning).
func _validated_distribution() -> String:
	var label := distribution.strip_edges()
	if label.is_empty():
		return ""
	var control := RegEx.new()
	control.compile("[\\x00-\\x1f\\x7f]")
	# Counted in UTF-16 units, as the server counts characters.
	if label.to_utf16_buffer().size() / 2 > MAX_DISTRIBUTION_LENGTH or control.search(label) != null:
		_log_once("bad_distribution", "Ravensight: distribution must be at most %d characters with no control characters; it is not sent" % MAX_DISTRIBUTION_LENGTH, true)
		return ""
	return label

## True when `id` has the shape _generate_device_id() produces: exactly 32
## lowercase hex characters, a dash, then the lowercased OS name. A legacy
## hardware derived id never matches, since it joins its parts with
## underscores and keeps the OS name's capitals.
func _is_random_device_id(id: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^[0-9a-f]{32}-[a-z0-9]+$")
	return pattern.search(id) != null

## A new device id: 16 random bytes from the platform's secure random source
## as lowercase hex, a dash, and the lowercased OS name (kept because the
## per-OS split in analytics reads it), e.g. "3f1c...9a-windows". It
## identifies this install of this game and nothing else. It is never
## derived from an account; only identify() links it to the game's own
## account, and only when the game calls it.
func _generate_device_id() -> String:
	var random_bytes := Crypto.new().generate_random_bytes(16)
	return "%s-%s" % [random_bytes.hex_encode(), OS.get_name().to_lower()]

## --- Storage --------------------------------------------------------------------

## Where the SDK's files live. Tests point this somewhere else.
func _storage_dir() -> String:
	return "user://"

func _path(user_path: String) -> String:
	return _storage_dir() + user_path.trim_prefix("user://")

func _read_text(user_path: String) -> String:
	var p := _path(user_path)
	if not FileAccess.file_exists(p):
		return ""
	var file := FileAccess.open(p, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text

func _write_text(user_path: String, text: String) -> void:
	var file := FileAccess.open(_path(user_path), FileAccess.WRITE)
	if file:
		file.store_string(text)
		file.close()

func _remove_file(user_path: String) -> void:
	var p := _path(user_path)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)

## --- Persisted queue --------------------------------------------------------------

## True when the queue is kept on disk: a real player's run with a key. A
## playtest run keeps its throwaway queue in memory only.
func _persist_enabled() -> bool:
	return playtest_token.is_empty() and not ingest_key.strip_edges().is_empty()

## This key's queue file: queue-<16 hex>.json, the hex being the 64-bit
## FNV-1a hash of the key's UTF-8 bytes. It separates keys; it is no secret.
func _queue_path() -> String:
	return QUEUE_DIR + "queue-%s.json" % fnv1a64_hex(ingest_key.strip_edges())

## 64-bit FNV-1a of the UTF-8 bytes of `text`, as 16 lowercase hex
## characters. Computed in two 32-bit halves, so no step overflows.
static func fnv1a64_hex(text: String) -> String:
	var hi := 0xcbf29ce4
	var lo := 0x84222325
	for b in text.to_utf8_buffer():
		lo = lo ^ b
		# Multiply by the prime 0x100000001b3 modulo 2^64.
		var lo_product := lo * 0x1b3
		hi = (hi * 0x1b3 + lo * 0x100 + (lo_product >> 32)) & 0xffffffff
		lo = lo_product & 0xffffffff
	return "%08x%08x" % [hi, lo]

## Saves the queue at the end of this frame, once however many events were
## queued in it.
func _schedule_persist() -> void:
	if _queue_write_scheduled or not _queue_loaded or not _persist_enabled():
		return
	_queue_write_scheduled = true
	call_deferred("_persist_queue")

## Writes the queue now: format version 2, one group per session with that
## session's origin as received, written to a temporary file and renamed
## over the old one so a partial file never replaces a good one. An empty
## queue deletes the file. Only while sending is allowed (or `stopping`,
## the last write before the queue is let go of in memory) and the file has
## been read, so a stopped run never overwrites what the next launch needs.
func _persist_queue(stopping: bool = false) -> void:
	_queue_write_scheduled = false
	if not _queue_loaded or not _persist_enabled() or not (stopping or _is_active()):
		return
	var path := _queue_path()
	if pending_events.is_empty():
		_remove_queue_files(path)
		return
	var groups: Array = []
	var last_session = null
	for e in pending_events:
		var origin = e.get("_origin")
		if not (origin is Dictionary):
			origin = {}
		var session := str(origin.get("session", ""))
		if groups.is_empty() or session != last_session:
			var group := {"events": []}
			if not origin.is_empty():
				group["origin"] = origin
			groups.append(group)
			last_session = session
		var data: Dictionary = e.get("data", {})
		if data.has("rs_trail"):
			# A capture's trail is never written to the queue file.
			data = data.duplicate()
			data.erase("rs_trail")
		groups[-1]["events"].append({"event": e["event"], "timestamp": e["timestamp"], "data": data})
	DirAccess.make_dir_recursive_absolute(_path(QUEUE_DIR))
	var tmp := path + ".tmp"
	var file := FileAccess.open(_path(tmp), FileAccess.WRITE)
	if file == null:
		return
	file.store_string(_json({"version": QUEUE_FORMAT_VERSION, "groups": groups}))
	file.close()
	if DirAccess.rename_absolute(_path(tmp), _path(path)) != OK:
		_remove_file(tmp)

## Deletes the queue file and any temporary file a write left behind.
func _remove_queue_files(path: String) -> void:
	_remove_file(path)
	_remove_file(path + ".tmp")

## Reads the queue once, when sending starts: its events go ahead of
## anything queued this run. A missing, unreadable, malformed or unknown
## version file is an empty queue. Version 1 groups have no origin. Events
## older than QUEUE_MAX_AGE_MS are dropped (dropped_too_old), and the oldest
## past the cap (dropped_overflow).
func _load_queue() -> void:
	if _queue_loaded:
		return
	_queue_loaded = true
	if not _persist_enabled():
		return
	var doc = _parse_json(_read_text(_queue_path()).to_utf8_buffer())
	var version = doc.get("version") if doc is Dictionary else null
	if not ((version is int or version is float) and (int(version) == 1 or int(version) == 2)) or not (doc.get("groups") is Array):
		_persist_queue()
		return
	var cutoff := _unix_now_ms() - QUEUE_MAX_AGE_MS
	var loaded: Array = []
	var too_old := 0
	for group in doc["groups"]:
		if not (group is Dictionary) or not (group.get("events") is Array):
			continue
		var origin = group.get("origin") if int(version) == 2 else null
		if not (origin is Dictionary):
			origin = {}
		for ev in group["events"]:
			if not (ev is Dictionary) or not (ev.get("event") is String) or str(ev["event"]).is_empty():
				continue
			var ts = ev.get("timestamp")
			if not (ts is int or ts is float):
				continue
			var timestamp := int(ts)
			# A timestamp below 10^12 is in seconds (an older SDK's queue).
			var timestamp_ms := timestamp if timestamp >= 1000000000000 else timestamp * 1000
			if timestamp_ms < cutoff:
				too_old += 1
				continue
			var data = ev.get("data")
			loaded.append({"event": ev["event"], "data": data if data is Dictionary else {}, "timestamp": timestamp, "_origin": origin})
	_delivery_stats["dropped_too_old"] += too_old
	# Gameplay goes before captured errors (nothing is in flight yet).
	var combined: Array = loaded + pending_events
	var gameplay: Array = combined.filter(func(e): return not (e.get("data") is Dictionary and _is_captured_error(e["data"])))
	var captures: Array = combined.filter(func(e): return e.get("data") is Dictionary and _is_captured_error(e["data"]))
	pending_events = gameplay + captures
	if _session_boundary > 0:
		_session_boundary += loaded.size()
	_trim_queue()
	if not pending_events.is_empty() and _first_queued_at < 0.0:
		_first_queued_at = _now()
	# Saves what was dropped and anything an earlier autoload queued.
	_persist_queue()

## Events the SDK let go of since launch, by reason: "dropped_overflow"
## (past the 500 event cap, oldest first), "dropped_too_old" (older than 89
## days when the queue was read) and "dropped_refused" (refused by the
## server with a 400 or after a 413 or 415). Events the server stores fewer
## of than were sent (accepted lower than sent) are not counted here.
func get_delivery_stats() -> Dictionary:
	return _delivery_stats.duplicate()

## --- Clocks and transport (replaced in tests) -------------------------------------

## Monotonic seconds, for timers.
func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

## Unix seconds, for session expiry and the background timeout.
func _unix_now() -> int:
	return int(Time.get_unix_time_from_system())

## Unix milliseconds, for event timestamps.
func _unix_now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

## 0 <= x < 1, for backoff jitter.
func _random() -> float:
	return randf()

## 4 bytes from the platform's secure random source as 8 hex characters.
func _random_nonce() -> String:
	return Crypto.new().generate_random_bytes(4).hex_encode()

## Every request the SDK makes goes through here. `path` is relative to
## api_base(); `callback` is called with (status, headers, body), where
## status is 0 for a network failure or a timeout.
func _send(method: String, path: String, headers: Array, body: Variant, callback: Callable) -> void:
	# Anything the engine logs while the SDK makes its own request is the
	# SDK's, never a capture.
	_set_sdk_busy(true)
	_send_http(method, path, headers, body, callback)
	_set_sdk_busy(false)

## SDK requests started and not yet answered. The engine logs HTTP and TLS
## failures later, from C++, with no script frame: while this is above 0
## such errors are taken as the SDK's own (see SDK_NETWORK_FILES).
var _requests_in_flight: int = 0

func _request_started() -> void:
	_requests_in_flight += 1
	if _error_logger != null:
		_error_logger.set("sdk_requests", _requests_in_flight)

func _request_finished() -> void:
	_requests_in_flight = maxi(0, _requests_in_flight - 1)
	if _error_logger != null:
		_error_logger.set("sdk_requests", _requests_in_flight)

## One request's HTTPRequest. It never follows a redirect: a 3xx answer is
## returned as it is, so a screenshot upload is never sent on to another host.
func _new_http_request() -> HTTPRequest:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT_SECONDS
	http.max_redirects = 0
	return http

func _send_http(method: String, path: String, headers: Array, body: Variant, callback: Callable) -> void:
	var http := _new_http_request()
	add_child(http)
	_request_started()
	http.request_completed.connect(func(result: int, code: int, response_headers: PackedStringArray, response_body: PackedByteArray) -> void:
		_request_finished()
		http.queue_free()
		var status := code if result == HTTPRequest.RESULT_SUCCESS else 0
		callback.call(status, response_headers, response_body))
	var http_method := HTTPClient.METHOD_POST if method == "POST" else (HTTPClient.METHOD_DELETE if method == "DELETE" else HTTPClient.METHOD_GET)
	var url := path if path.begins_with("https://") else api_base() + path
	var err: int
	if body is PackedByteArray:
		err = http.request_raw(url, PackedStringArray(headers), http_method, body)
	else:
		err = http.request(url, PackedStringArray(headers), http_method, str(body))
	if err != OK:
		_request_finished()
		http.queue_free()
		callback.call_deferred(0, PackedStringArray(), PackedByteArray())

## The API root every request goes to: api_url with surrounding whitespace,
## every trailing "/" and a trailing "/api/v1" removed, then "/api/v1"
## appended. Empty means https://api.ravensight.io.
func api_base() -> String:
	var base := api_url.strip_edges()
	while base.ends_with("/"):
		base = base.substr(0, base.length() - 1)
	if base.ends_with("/api/v1"):
		base = base.substr(0, base.length() - "/api/v1".length())
		while base.ends_with("/"):
			base = base.substr(0, base.length() - 1)
	if base.is_empty():
		base = "https://api.ravensight.io"
	return base + "/api/v1"

func _key_headers() -> Array:
	var headers := ["X-API-Key: " + ingest_key]
	if not playtest_token.is_empty():
		headers.append("X-Ravensight-Playtest: " + playtest_token)
	return headers

func _session_headers() -> Array:
	var headers := ["Content-Type: application/json", "X-Session-Token: " + session_token]
	if not playtest_token.is_empty():
		headers.append("X-Ravensight-Playtest: " + playtest_token)
	return headers

## --- Playtest mode setup --------------------------------------------------------

## Reads RAVENSIGHT_PLAYTEST_TOKEN/RUN_ID/JOB_ID/PERSONA from the environment
## (set by the Ravensight CLI's playtest runner before it launches the game),
## or the --ravensight-playtest-token= and --ravensight-playtest-run-id=
## user args, and applies them the same way set_playtest_context() would.
## A token without a run id never runs as a real player: the run is stopped.
## A no-op when no token is present, which is every normal player build.
func _apply_playtest_env() -> void:
	var token := OS.get_environment("RAVENSIGHT_PLAYTEST_TOKEN")
	if token.is_empty():
		token = _get_cmdline_arg_value("ravensight-playtest-token")
	if token.is_empty():
		return
	var run_id := OS.get_environment("RAVENSIGHT_PLAYTEST_RUN_ID")
	if run_id.is_empty():
		run_id = _get_cmdline_arg_value("ravensight-playtest-run-id")
	if run_id.is_empty():
		playtest_token = token
		device_id = ""
		_playtest_blocked = true
		_playtest_reason = "session_failed"
		_log_once("playtest_no_run", "Ravensight: playtest token without a run id, nothing will be sent this run", true)
		return

	set_playtest_context({
		"token": token,
		"run_id": run_id,
		"job_id": OS.get_environment("RAVENSIGHT_PLAYTEST_JOB_ID"),
		"persona": OS.get_environment("RAVENSIGHT_PLAYTEST_PERSONA"),
	})

func _get_cmdline_arg_value(arg_name: String) -> String:
	var prefix := "--%s=" % arg_name
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return ""

## Switches this SDK instance into playtest mode: every request carries the
## playtest header, sessions use the playtest platform, device_id becomes
## "pt-<run_id>" (never read from or written to disk), the player's saved
## opt-out is ignored, and every tracked event is tagged as synthetic.
## Called automatically when the SDK is constructed from the
## RAVENSIGHT_PLAYTEST_* environment (see _apply_playtest_env()); call it
## directly if you wire a driver up some other way.
##
## ctx keys: "token" and "run_id" are required; "job_id", "persona" and
## "tier" are optional (persona/job_id default to "", tier defaults to
## "T2_driven_build"). Restarts the session if one is already open or in
## flight, so every event from this point on carries the new tags.
func set_playtest_context(ctx: Dictionary) -> void:
	var token := str(ctx.get("token", ""))
	var run_id := str(ctx.get("run_id", ""))
	if token.is_empty() or run_id.is_empty():
		push_warning("Ravensight: set_playtest_context() needs both token and run_id")
		return

	playtest_token = token
	device_id = "pt-" + run_id
	# A fresh context is a fresh attempt, even if the previous one ended in
	# a fatal rejection.
	_playtest_blocked = false
	_playtest_reason = ""
	# A playtest run ignores the player's opt-out; the flag on disk is left
	# exactly as the player set it.
	_player_opted_out = false

	_playtest_tags = {
		"synthetic": true,
		"persona": str(ctx.get("persona", "")),
		"pt_job": str(ctx.get("job_id", "")),
		"pt_run": run_id,
		"pt_source": "sdk",
		"pt_tier": str(ctx.get("tier", "T2_driven_build")),
	}

	_reset_session_scope()
	var had_session := not session_token.is_empty() or _session_request_pending
	if had_session:
		# Dropping bumps the generation, so a response for the old identity
		# still in flight is ignored when it lands.
		_drop_session()
		_start_session()
	elif _is_ready:
		_activate()

## True in a run driven by the Ravensight playtest runner.
func is_playtest() -> bool:
	return not playtest_token.is_empty()

## --- Server kill switch (GET /api/v1/settings) ---------------------------------

func _check_server_settings() -> void:
	if not _is_ready or not _is_active() or _settings_pending:
		return
	_settings_pending = true
	_send("GET", "/settings", _key_headers(), "", _on_settings_response)

func _on_settings_response(code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	_settings_pending = false
	_settings_checked = true
	var error := _extract_error(body, "")
	if code == 200:
		var parsed = _parse_json(body)
		if parsed is Dictionary and parsed.has("trackingEnabled") and not bool(parsed["trackingEnabled"]):
			_on_server_tracking_disabled()
			return
		_apply_error_capture_settings(parsed, true)
		_apply_position_sampling(parsed)
	elif code == 403 and error == "tracking_disabled":
		_on_server_tracking_disabled()
		return
	elif code == 403 and _is_fatal_playtest_error(error):
		_on_playtest_refused(error)
		return
	elif code == 401 or code == 403:
		_refuse_key()
		return
	elif code == 429 or (code == 503 and _extract_retry_after(headers) >= 0.0):
		# The kill switch is assumed on; the session waits the server's time.
		_transient_reason = "rate_limited"
		_update_reason()
		_schedule_retry(_extract_retry_after(headers))
		return
	else:
		_log_once("settings_failed", "Ravensight: could not fetch settings (HTTP %d); assuming tracking enabled" % code, false)
	# A failed settings check says nothing about the game's switch: boot
	# errors stay held until the session answer decides.
	_flush_pending()

## --- Session management (POST /api/v1/session) ---------------------------------

func _is_session_valid() -> bool:
	return session_token.length() > 0 and _unix_now() < session_expires_at

## Opens a session unless one is open or opening, nothing may be sent, or a
## wait is running. `explicit` (flush(), quit, background) cuts a backoff
## wait short and makes one more attempt after a refused key; a server's
## Retry-After wait always holds.
func _start_session(explicit: bool = false) -> void:
	if not _is_ready or not _is_active() or not _settings_checked:
		return
	if _session_request_pending or device_id.is_empty():
		return
	if not _can_send_now(explicit):
		return
	_session_request_pending = true
	_session_request_generation += 1
	var generation := _session_request_generation

	var headers := ["Content-Type: application/json", "X-API-Key: " + ingest_key]
	var platform := OS.get_name()
	if not playtest_token.is_empty():
		headers.append("X-Ravensight-Playtest: " + playtest_token)
		platform = "ravensight-playtest"

	var session_body := {
		"deviceId": device_id,
		"gameVersion": game_version,
		"platform": platform,
		"sdk": "godot/" + VERSION,
	}
	if not _distribution.is_empty():
		session_body["distribution"] = _distribution
	var device := _device_fields()
	if not device.is_empty():
		session_body["device"] = device
	# The player's own session only, never a playtest run, and once.
	var campaign_link := _campaign_link if playtest_token.is_empty() else ""
	if not campaign_link.is_empty():
		session_body["campaignLink"] = campaign_link
	_send("POST", "/session", headers, _json(session_body), _on_session_response.bind(generation, campaign_link))

## The device fields sent on the session: model, OS version and GPU name,
## each only when the engine reports it without a permission prompt. No
## hardware identifier is ever read. Values are trimmed, printable and at
## most DEVICE_FIELD_MAX_CHARS characters; an empty one is left out.
func _device_fields() -> Dictionary:
	var raw := _device_raw()
	var out := {}
	for key in ["model", "osVersion", "gpu"]:
		var value := _clean_device_field(str(raw.get(key, "")))
		if not value.is_empty():
			out[key] = value
	return out

## What the engine reports. Replaced in tests.
func _device_raw() -> Dictionary:
	var model := OS.get_model_name()
	# Desktop platforms answer a placeholder, which says nothing.
	if model == "GenericDevice":
		model = ""
	return {"model": model, "osVersion": OS.get_version(), "gpu": RenderingServer.get_video_adapter_name()}

func _clean_device_field(value: String) -> String:
	var control := RegEx.new()
	control.compile("[\\x00-\\x1f\\x7f]")
	return control.sub(value, "", true).strip_edges().left(DEVICE_FIELD_MAX_CHARS).strip_edges()

func _on_session_response(code: int, headers: PackedStringArray, body: PackedByteArray, generation: int, campaign_link: String = "") -> void:
	# The campaign link this request carried opened a session, so it is never
	# sent again, even when the answer is otherwise ignored below. A link set
	# while the request was in flight waits for the next session.
	if code == 201 and not campaign_link.is_empty() and campaign_link == _campaign_link:
		var opened = _parse_json(body)
		if opened is Dictionary and opened.has("token"):
			_campaign_link = ""
	# A newer session attempt has started (or the session was dropped) since
	# this request went out. Ignore it rather than let it overwrite state.
	if generation != _session_request_generation:
		return
	_session_request_pending = false
	var error := _extract_error(body, "")

	if code == 201:
		var parsed = _parse_json(body)
		if parsed is Dictionary and parsed.has("token"):
			session_token = str(parsed["token"])
			# The server sends expiresIn (seconds) and expiresAt (an ISO
			# string, which int() would mangle). expiresIn is the contract.
			var expires_in := int(parsed.get("expiresIn", 86400))
			session_expires_at = _unix_now() + expires_in
			_apply_error_capture_settings(parsed, false)
			_adopt_session_extras(parsed)
			_count_positions_for(session_token)
			_apply_position_sampling(parsed)
			_read_identify_salt(parsed)
			_backoff_seconds = DEFAULT_RETRY_SECONDS
			# A success ends any wait an explicit flush cut short.
			_stop_retry()
			_transient_reason = ""
			_update_reason()
			print("Ravensight: session ready")
			session_ready.emit()
			_flush_pending()
			_send_identify()
			fetch_config()
		else:
			push_error("Ravensight: malformed session response")
			_transient_reason = "session_failed"
			_update_reason()
			session_failed.emit("malformed_response")
			_schedule_retry()
	elif code == 403 and error == "tracking_disabled":
		session_failed.emit("tracking_disabled")
		_on_server_tracking_disabled()
		return
	elif code == 403 and _is_fatal_playtest_error(error):
		session_failed.emit(error)
		_on_playtest_refused(error)
		return
	elif code == 401 or code == 403:
		session_failed.emit("invalid_key")
		_refuse_key()
	elif code == 429 or (code == 503 and _extract_retry_after(headers) >= 0.0):
		var reason := error if not error.is_empty() else "rate_limited"
		push_warning("Ravensight: session creation rate-limited (%s)" % reason)
		_transient_reason = "rate_limited"
		_update_reason()
		session_failed.emit(reason)
		_schedule_retry(_extract_retry_after(headers))
	else:
		var reason2 := error if not error.is_empty() else ("offline" if code == 0 else "http_%d" % code)
		push_warning("Ravensight: session creation failed (%s)" % reason2)
		_transient_reason = "offline" if code == 0 else "session_failed"
		_update_reason()
		session_failed.emit(reason2)
		_schedule_retry()

	# Quitting and no session came of it: nothing more can be sent.
	if _quitting and code != 201:
		_finish_quit()

## Keeps the session answer's origin and signing secret. The origin is
## stored exactly as received; events queued while no session was open
## belong to this one. The secret stays in memory only.
func _adopt_session_extras(answer: Dictionary) -> void:
	var origin = answer.get("origin")
	_session_origin = origin if origin is Dictionary else {}
	var signing = answer.get("signing")
	_signing_secret = ""
	if signing is Dictionary and str(signing.get("algorithm", "")) == "HMAC-SHA256" and int(signing.get("version", 0)) == 1 and signing.get("secret") is String:
		_signing_secret = signing["secret"]
		var server_time = signing.get("serverTime")
		_clock_offset = int(server_time) - _unix_now() if (server_time is int or server_time is float) else 0
	if not _session_origin.is_empty():
		var adopted := false
		for e in pending_events:
			if not e.has("_origin"):
				e["_origin"] = _session_origin
				adopted = true
		if adopted:
			_persist_queue()

## --- Retry / backoff ------------------------------------------------------------

## Waits before the next automatic attempt: `server_wait_seconds` exactly
## when the server gave one (Retry-After), otherwise the backoff, which
## starts at 10 seconds and doubles up to 5 minutes, multiplied by a random
## factor in [JITTER_MIN_FACTOR, 1).
func _schedule_retry(server_wait_seconds: float = -1.0) -> void:
	var wait := _backoff_seconds
	if server_wait_seconds >= 0.0:
		wait = server_wait_seconds
		_retry_from_server = true
	else:
		var factor := JITTER_MIN_FACTOR + (1.0 - JITTER_MIN_FACTOR) * _random()
		wait = minf(_backoff_seconds, MAX_BACKOFF_SECONDS) * factor
		_backoff_seconds = minf(_backoff_seconds * 2.0, MAX_BACKOFF_SECONDS)
		_retry_from_server = false
	_retry_at = _now() + wait

func _stop_retry() -> void:
	_retry_at = -1.0
	_retry_from_server = false

func _can_send_now(explicit: bool) -> bool:
	if _retry_at < 0.0:
		return true
	if _retry_from_server:
		return false
	return explicit

## --- Public API: event tracking --------------------------------------------------

## Queue an event. It is sent with others: flush_interval seconds after the
## first waiting event, at once when 50 are waiting, on flush(), when the
## app goes to the background, and on quit. Safe to call from any autoload,
## even before this one is ready: such events wait for the opt-out and kill
## switch checks.
func track_event(event_name: String, data: Dictionary = {}) -> void:
	if not _is_active():
		return
	if str(data.get("rs_kind", "")) != "error" and _error_logger != null:
		# Lines the Logger buffered came first: take them before this one.
		_drain_error_logger()
		_trail_add(_ticks_msec(), "event", event_name)
	_enqueue_and_emit(event_name, data)
	if not _is_ready:
		return
	if pending_events.size() >= MAX_BATCH_SIZE:
		_flush_pending()

## track_event() with a position for Level heatmaps. `position` is in the
## game's own world units, one top-down plane per level, y growing downward
## (Godot 2D). It is sent as the reserved keys rs_x and rs_y (floats) on a
## copy of `data`, and they win over the same keys in it. When a component is
## not finite (NAN or INF) the event is still sent, without rs_x and rs_y.
## Put the level in `data` so the map knows which level the point is in.
func track_event_at(event_name: String, position: Vector2, data: Dictionary = {}) -> void:
	var props := data.duplicate()
	if is_finite(position.x) and is_finite(position.y):
		props["rs_x"] = float(position.x)
		props["rs_y"] = float(position.y)
	else:
		props.erase("rs_x")
		props.erase("rs_y")
	track_event(event_name, props)

## --- Sampled positions for Level heatmaps ---------------------------------------

## Samples where the player is, at the interval the game's settings give
## (positionSampling.intervalSeconds on the settings and session answers:
## 2, 5, 10, 30 or 60 seconds; absent or anything else is off, so nothing is
## sent until the studio turns it on). `getter` takes no arguments and
## returns {"x": float, "y": float, "level": String} in your game's own
## world units (or {"position": Vector2, "level": String}), or null when
## there is nothing to sample (a menu, a cutscene). Each sample is one
## rs_position event with rs_kind "position", queued by track_event(), so
## consent, the queue and batching apply. At most MAX_POSITION_SAMPLES a
## session; none without a key or consent, while tracking is off, or while
## the app is paused in the background or the web page is hidden. Calling it
## again replaces the getter. Returns false when `getter` is not a valid
## Callable.
func sample_positions(getter: Callable) -> bool:
	if not getter.is_valid():
		return false
	_position_getter = getter
	_position_getter_set = true
	_position_next_at = -1.0
	_sync_position_timer()
	return true

## Stops sampling positions. Safe to call at any time.
func stop_sampling_positions() -> void:
	_position_getter = Callable()
	_position_getter_set = false
	_sync_position_timer()

## True while samples are being scheduled: a getter is set, the game's
## settings give an interval, and tracking is on.
func is_sampling_positions() -> bool:
	return _position_next_at >= 0.0

## Seconds between samples from the latest settings or session answer, or 0.
func get_position_sample_seconds() -> int:
	return _position_sample_seconds

## Reads positionSampling: {intervalSeconds} from a settings or session
## answer. Absent, 0, 1 or any other value is off. A changed interval
## restarts the timer; 0 stops it.
func _apply_position_sampling(parsed: Variant) -> void:
	var seconds := 0
	var value = parsed.get("positionSampling") if parsed is Dictionary else null
	if value is Dictionary:
		var n = value.get("intervalSeconds")
		if (n is int or n is float) and is_finite(float(n)) and float(n) == floorf(float(n)) and POSITION_SAMPLE_SECONDS.has(int(n)):
			seconds = int(n)
	if seconds != _position_sample_seconds:
		_position_sample_seconds = seconds
		_position_next_at = -1.0
	_sync_position_timer()

## Starts, restarts or stops the schedule to match the getter, the interval
## and whether tracking is on.
func _sync_position_timer() -> void:
	var want := _position_getter_set and _position_sample_seconds > 0 and _is_ready and _is_active()
	if not want:
		_position_next_at = -1.0
	elif _position_next_at < 0.0:
		_position_next_at = _now() + float(_position_sample_seconds)

## A new session starts a fresh count of samples. The first session of the
## launch keeps what was sampled before it opened.
func _count_positions_for(token: String) -> void:
	if not _position_count_token.is_empty() and token != _position_count_token:
		_position_count = 0
	_position_count_token = token

## One tick: asks the game where the player is and queues one sample.
## GDScript has no exceptions: a getter whose object was freed is skipped
## with one warning, and a script error inside the getter is reported by the
## engine and returns null, which sends nothing.
func _sample_position() -> bool:
	if not _position_getter_set or not _is_ready or not _is_active():
		return false
	if _app_paused or _backgrounded_at > 0:
		return false
	if _position_count >= MAX_POSITION_SAMPLES:
		return false
	if not _position_getter.is_valid():
		if not _position_freed_warned:
			_position_freed_warned = true
			push_warning("Ravensight: sample_positions: the getter's object was freed; no sample sent (further misses are not logged)")
		return false
	var position = _position_getter.call()
	if position == null:
		return false
	var x = null
	var y = null
	var level = null
	if position is Dictionary:
		level = position.get("level")
		var at = position.get("position")
		if at is Vector2:
			x = at.x
			y = at.y
		else:
			x = position.get("x")
			y = position.get("y")
	var good_level: bool = (level is String or level is StringName) and not str(level).is_empty()
	if not ((x is float or x is int) and (y is float or y is int) and is_finite(float(x)) and is_finite(float(y)) and good_level):
		if not _position_shape_warned:
			_position_shape_warned = true
			push_warning("Ravensight: sample_positions: the getter must return {\"x\": float, \"y\": float, \"level\": String} with finite numbers and a level name, or null; no sample sent (further bad positions are not logged)")
		return false
	track_event("rs_position", {"rs_kind": "position", "rs_x": float(x), "rs_y": float(y), "level": str(level)})
	_position_count += 1
	return true

## Config is public game data, never secrets. Invalid/offline responses keep
## the last valid cache for this exact endpoint, key, player and build.
func _current_config_scope() -> String:
	return JSON.stringify([api_base(), ingest_key, device_id, _config_platform(), game_version]).sha256_text()

func _config_platform() -> String:
	return OS.get_name() if playtest_token.is_empty() else "ravensight-playtest"

func _config_matches(pattern: String, value: Variant) -> bool:
	if not value is String:
		return false
	var regex := RegEx.new()
	regex.compile(pattern)
	return regex.search(value) != null

func _config_json_safe(value: Variant, depth: int = 0) -> bool:
	if depth > 20:
		return false
	if value is Dictionary:
		for key in value:
			if not key is String or key in ["__proto__", "prototype", "constructor"] or not _config_json_safe(value[key], depth + 1):
				return false
	elif value is Array:
		for child in value:
			if not _config_json_safe(child, depth + 1):
				return false
	elif value is float:
		return is_finite(value)
	elif not (value == null or value is String or value is bool or value is int):
		return false
	return true

func _valid_config(value: Variant) -> bool:
	if not value is Dictionary or not value.get("values") is Dictionary or not value.get("experiments") is Array:
		return false
	if value["values"].size() > 50 or value["experiments"].size() > 10 or not _config_matches('^"[a-f0-9]{64}"$', value.get("etag")):
		return false
	for key in value["values"]:
		if not _config_matches("^[a-z][a-z0-9_]{0,63}$", key) or key in ["constructor", "prototype"] or not _config_json_safe(value["values"][key]) or JSON.stringify(value["values"][key]).to_utf8_buffer().size() > 8192:
			return false
	var seen := {}
	for row in value["experiments"]:
		if not row is Dictionary or not _config_matches("^[a-z][a-z0-9_]{0,63}$", row.get("key")) or not _config_matches("^[a-z][a-z0-9_-]{0,39}$", row.get("variant")) or seen.has(row["key"]):
			return false
		seen[row["key"]] = true
	return true

func _cached_config() -> Dictionary:
	if not _is_active() or ingest_key.strip_edges().is_empty() or device_id.is_empty():
		return {}
	var scope := _current_config_scope()
	if _config_scope == scope:
		return _config_document
	_config_scope = scope
	_config_document = {}
	if playtest_token.is_empty():
		var text := _read_text(CONFIG_PATH)
		var cached = JSON.parse_string(text) if not text.is_empty() else null
		if cached is Dictionary and cached.get("scope") == scope and _valid_config(cached.get("document")):
			_config_document = cached["document"]
	return _config_document

## No type coercion, except JSON numbers support both int and float defaults.
## Integer defaults accept only whole numbers within the exact JSON range.
##
## A read is how the game uses a value, so the first read in a session marks
## every running experiment in the config as exposed: from then on every
## event queued this session carries rs_exp_<key> = <variant>, and one
## rs_exposure event is sent at that moment. A fetch alone tags nothing.
func get_config(key: String, fallback: Variant) -> Variant:
	_note_exposure()
	var values: Dictionary = _cached_config().get("values", {})
	if not values.has(key):
		return fallback
	var value: Variant = values[key]
	if fallback is int and (value is float or value is int):
		return int(value) if is_finite(float(value)) and float(value) == floor(float(value)) and abs(float(value)) <= 9007199254740991.0 else fallback
	if fallback is float and (value is float or value is int):
		return float(value)
	if typeof(value) != typeof(fallback):
		return fallback
	return value.duplicate(true) if value is Dictionary or value is Array else value

func fetch_config() -> void:
	if not _is_active() or ingest_key.strip_edges().is_empty() or _quitting or device_id.is_empty() or _config_pending:
		return
	var cached := _cached_config()
	var headers := _key_headers()
	if cached.has("etag"):
		headers.append("If-None-Match: " + cached["etag"])
	_config_pending = true
	_config_generation += 1
	var path := "/ingest/config?deviceId=" + device_id.uri_encode() + "&platform=" + _config_platform().uri_encode() + "&gameVersion=" + game_version.uri_encode()
	_send("GET", path, headers, "", _on_config_response.bind(_config_generation, _current_config_scope()))

func _on_config_response(code: int, _headers: PackedStringArray, body: PackedByteArray, generation: int, scope: String) -> void:
	if generation != _config_generation:
		return
	_config_pending = false
	if not _is_active() or scope != _current_config_scope():
		return
	var source := "cache" if not _cached_config().is_empty() else "default"
	if code == 200 and body.size() <= 430000:
		var parsed = _parse_json(body)
		if _valid_config(parsed):
			_config_document = parsed
			_config_scope = scope
			source = "network"
			if playtest_token.is_empty():
				_write_text(CONFIG_PATH, JSON.stringify({"scope": scope, "document": parsed}))
	config_ready.emit(source)

## --- Experiment exposure ---------------------------------------------------------

const _EXPERIMENT_KEY_PATTERN := "^[a-z][a-z0-9_]{0,63}$"
const _VARIANT_PATTERN := "^[a-z][a-z0-9_-]{0,39}$"

## Marks every experiment in the current config as exposed for this
## session, and sends one rs_exposure event when any was not yet.
func _note_exposure() -> void:
	if not _is_active():
		return
	var newly := false
	for assignment in _cached_config().get("experiments", []):
		if not _exposed.has(assignment["key"]):
			_exposed[assignment["key"]] = assignment["variant"]
			newly = true
	if newly:
		track_event("rs_exposure", {})

## Adds rs_exp_<key> = <variant> for each exposed experiment still in the
## config (one that stopped is no longer tagged). A well-formed value the
## game set itself is left alone; a malformed one is replaced.
func _apply_exposure_tags(event_data: Dictionary) -> void:
	if _exposed.is_empty():
		return
	for assignment in _cached_config().get("experiments", []):
		var key: String = assignment["key"]
		if not _exposed.has(key):
			continue
		var tag := "rs_exp_" + key
		if event_data.has(tag) and _config_matches(_VARIANT_PATTERN, event_data[tag]):
			continue
		event_data[tag] = assignment["variant"]

## --- Ads and attribution ------------------------------------------------------------

## One ad lifecycle step as an `ad` event (default name "rs_ad").
## `network` is the network that served the ad (1 to 64 characters),
## `format` one of AD_FORMATS, `result` one of AD_RESULTS. `options`:
## placement (1 to 100 characters), revenue_micros and currency (revenue on
## "shown" only), data, event_name. Revenue is whole MICROS of the currency
## (1,000,000 is one major unit) as a digit string of 1 to 18 digits, or a
## non-negative int; never a float: convert a mediation callback's double
## with micros_from_revenue(). Returns false, and sends nothing, when
## anything is malformed, including revenue without a currency.
func track_ad(network: String, format: String, result: String, options: Dictionary = {}) -> bool:
	var props := _typed_base(options)
	props["rs_kind"] = "ad"
	if network.strip_edges().is_empty() or _utf16_length(network) > 64 or not AD_FORMATS.has(format) or not AD_RESULTS.has(result):
		return _refuse_typed("ad", "network is 1 to 64 characters, format one of %s and result one of %s" % [AD_FORMATS, AD_RESULTS])
	props["rs_ad_network"] = network
	props["rs_ad_format"] = format
	props["rs_ad_result"] = result
	var placement = options.get("placement")
	if placement != null and not str(placement).is_empty():
		if _utf16_length(str(placement)) > 100:
			return _refuse_typed("ad", "placement is at most 100 characters")
		props["rs_ad_placement"] = str(placement)
	var revenue = options.get("revenue_micros")
	var currency = options.get("currency")
	if revenue != null:
		var micros := _micros_text(revenue)
		if micros.is_empty():
			return _refuse_typed("ad", "revenue_micros is a digit string of 1 to 18 digits, never a float")
		if result != "shown":
			return _refuse_typed("ad", "revenue goes on a shown ad only")
		if currency == null or not _config_matches("^[A-Za-z]{3}$", currency):
			return _refuse_typed("ad", "revenue needs a three letter currency")
		props["rs_revenue_micros"] = micros
		props["rs_currency"] = str(currency).to_upper()
	elif currency != null:
		return _refuse_typed("ad", "a currency is sent only with revenue")
	track_event(str(options.get("event_name", "rs_ad")), props)
	return true

## A paid impression: track_ad() with result "shown".
func track_ad_revenue(network: String, format: String, placement: String, revenue_micros: Variant, currency: String, options: Dictionary = {}) -> bool:
	var merged := options.duplicate()
	merged["placement"] = placement
	merged["revenue_micros"] = revenue_micros
	merged["currency"] = currency
	return track_ad(network, format, "shown", merged)

## Micros from decimal text in major units, worked on the digits so no
## float is ever multiplied: "0.0015" is "1500", "1.23456789" is "1234568"
## (half up at the seventh decimal). "" for anything that is not a plain
## non-negative decimal or does not fit 18 digits.
static func micros_from_decimal_string(text: String) -> String:
	var t := text.strip_edges()
	var regex := RegEx.new()
	regex.compile("^([0-9]*)(?:\\.([0-9]*))?$")
	var m := regex.search(t)
	if m == null or (m.get_string(1).is_empty() and m.get_string(2).is_empty()):
		return ""
	var whole := m.get_string(1)
	var fraction := m.get_string(2) + "0000000"
	var digits := whole + fraction.substr(0, 6)
	var round_up := fraction.unicode_at(6) >= "5".unicode_at(0)
	# Strip leading zeros, keeping one.
	while digits.length() > 1 and digits.begins_with("0"):
		digits = digits.substr(1)
	if round_up:
		var chars := digits.to_utf8_buffer()
		var i := chars.size() - 1
		while i >= 0:
			if chars[i] == 57:
				chars[i] = 48
				i -= 1
			else:
				chars[i] += 1
				break
		digits = chars.get_string_from_utf8()
		if i < 0:
			digits = "1" + digits
	if digits.length() > 18:
		return ""
	return digits

## Micros from a mediation callback's revenue double in major units: the
## double is formatted to 6 decimals by the engine's decimal formatter, then
## converted with micros_from_decimal_string(). "" for a negative, infinite
## or NaN value.
static func micros_from_revenue(value: float) -> String:
	if is_nan(value) or is_inf(value) or value < 0.0:
		return ""
	return micros_from_decimal_string(String.num(value, 6))

func _micros_text(value: Variant) -> String:
	if value is int:
		return str(value) if value >= 0 and str(value).length() <= 18 else ""
	if value is String and _config_matches("^[0-9]{1,18}$", value):
		return value
	return ""

## Where this device was acquired, sent once per install as an
## `attribution` event (default name "rs_attribution"). `attribution`:
## source (required, 1 to 64 characters: "utm", "store_referrer",
## "organic" or a partner name), network (1 to 100), campaign, adset,
## creative (1 to 200 each), touch_time (epoch milliseconds), event_name.
## Empty fields are left out. Returns true when queued; false when it was
## already sent for this install (a "sent" flag is saved beside the device
## id), the SDK is not tracking, or a field is malformed.
func set_attribution(attribution: Dictionary) -> bool:
	if not _is_active() or FileAccess.file_exists(_path(ATTRIBUTION_SENT_PATH)):
		return false
	var props := {"rs_kind": "attribution"}
	var source := str(attribution.get("source", "")).strip_edges()
	if source.is_empty() or _utf16_length(source) > 64:
		return _refuse_typed("attribution", "source is 1 to 64 characters")
	props["rs_attr_source"] = source
	for field in [["network", "rs_attr_network", 100], ["campaign", "rs_campaign", 200], ["adset", "rs_adset", 200], ["creative", "rs_creative", 200]]:
		var value = attribution.get(field[0])
		if value == null or str(value).is_empty():
			continue
		if _utf16_length(str(value)) > field[2]:
			return _refuse_typed("attribution", "%s is at most %d characters" % [field[0], field[2]])
		props[field[1]] = str(value)
	var touch = attribution.get("touch_time")
	if touch != null:
		if not (touch is int) or touch < 0 or touch > 9007199254740991:
			return _refuse_typed("attribution", "touch_time is whole epoch milliseconds")
		props["rs_touch_time"] = touch
	track_event(str(attribution.get("event_name", "rs_attribution")), props)
	if playtest_token.is_empty():
		_write_text(ATTRIBUTION_SENT_PATH, "1")
	return true

func _refuse_typed(kind: String, why: String) -> bool:
	push_warning("Ravensight: %s event not sent: %s" % [kind, why])
	return false

## This install's random device id, "" before one exists. Pass it to an
## attribution partner as its customer user id so install callbacks name the
## same device.
func get_device_id() -> String:
	return device_id

## --- Typed events ---------------------------------------------------------------
##
## Thin helpers over track_event(): each builds the reserved rs_* properties
## and queues an ordinary event, so batching, retries and opt-out are the
## same. `options` may carry `data` (extra properties, merged first so the
## reserved keys win) and `event_name` (replaces the default name). Nothing
## here validates or throws: the server flags a malformed event instead.

## A real-money purchase. `amount` is whole minor units of `currency` (499 is
## 4.99 USD), an integer or a digit string. `options`: cart, transaction_id,
## data, event_name.
func track_purchase(item_type: Variant, item_id: Variant, amount: Variant, currency: Variant, options: Dictionary = {}) -> void:
	var props := _typed_base(options)
	props["rs_kind"] = "purchase"
	props["rs_amount"] = amount
	props["rs_currency"] = str(currency).to_upper()
	props["rs_item_type"] = item_type
	props["rs_item_id"] = item_id
	_typed_optional(props, options, "rs_cart", "cart")
	_typed_optional(props, options, "rs_transaction_id", "transaction_id")
	track_event(str(options.get("event_name", "purchase")), props)

## An in-game resource gained (`source`) or spent (`sink`). `amount` is a
## number. `options`: item_type, item_id, data, event_name.
func track_resource(flow: Variant, resource: Variant, amount: Variant, options: Dictionary = {}) -> void:
	var props := _typed_base(options)
	props["rs_kind"] = "resource"
	props["rs_flow"] = flow
	props["rs_resource"] = resource
	props["rs_amount"] = amount
	_typed_optional(props, options, "rs_item_type", "item_type")
	_typed_optional(props, options, "rs_item_id", "item_id")
	track_event(str(options.get("event_name", "resource_" + str(flow))), props)

## A progression step: `status` is `start`, `complete` or `fail`, `p1` the
## node. `options`: p2, p3, score, data, event_name.
func track_progression(status: Variant, p1: Variant, options: Dictionary = {}) -> void:
	var props := _typed_base(options)
	props["rs_kind"] = "progression"
	props["rs_status"] = status
	props["rs_p1"] = p1
	_typed_optional(props, options, "rs_p2", "p2")
	_typed_optional(props, options, "rs_p3", "p3")
	_typed_optional(props, options, "rs_score", "score")
	track_event(str(options.get("event_name", "progression_" + str(status))), props)

## An error. `severity` is `debug`, `info`, `warning`, `error` or `critical`.
## The message is cut to 200 characters and the stack to 2000. `options`:
## stack, data, event_name.
func track_error(severity: Variant, message: Variant, options: Dictionary = {}) -> void:
	var props := _typed_base(options)
	props["rs_kind"] = "error"
	props["rs_severity"] = severity
	props["rs_message"] = str(message).substr(0, MAX_ERROR_MESSAGE_CHARS)
	if options.get("stack") != null:
		props["rs_stack"] = str(options["stack"]).substr(0, MAX_ERROR_STACK_CHARS)
	track_event(str(options.get("event_name", "error")), props)

## The caller's extra properties, copied, ready for the reserved keys.
func _typed_base(options: Dictionary) -> Dictionary:
	var extra = options.get("data", {})
	return (extra as Dictionary).duplicate() if extra is Dictionary else {}

func _typed_optional(props: Dictionary, options: Dictionary, key: String, option: String) -> void:
	if options.get(option) != null:
		props[key] = options[option]

## --- Automatic error capture (Godot 4.5 and later) ---------------------------------
##
## A Logger added with OS.add_logger() sees every error, warning and printed
## line. Each script error (rs_source "uncaught") or push_error() and
## push_warning() (rs_source "log") becomes one ordinary error event,
## scrubbed on the device, within the per session caps. Printed lines and
## tracked event names feed the trail, sent with an error only when the
## game's trail switch is on.

## Turns automatic capture on or off for this run (see `error_capture`).
## Never saved. Manual track_error() calls are not affected.
func set_error_capture(value: bool) -> void:
	error_capture = value
	_update_error_capture()

## True while the capture Logger is installed.
func is_error_capture_active() -> bool:
	return _error_logger != null

## True on engines with the Logger API (Godot 4.5 and later).
func _error_capture_supported() -> bool:
	var v := Engine.get_version_info()
	var major := int(v.get("major", 0))
	var minor := int(v.get("minor", 0))
	if major < 4 or (major == 4 and minor < 5):
		return false
	return ClassDB.class_exists("Logger") and OS.has_method("add_logger")

## Reads errorCapture: {enabled, trail} from a settings or session answer.
## A missing key leaves a known switch alone and otherwise means the
## default: enabled, no trail.
func _apply_error_capture_settings(parsed: Variant, _from_settings: bool) -> void:
	var value = parsed.get("errorCapture") if parsed is Dictionary else null
	if value is Dictionary:
		_error_server_enabled = not (value.get("enabled") is bool and value.get("enabled") == false)
		_error_trail_enabled = value.get("trail") is bool and value.get("trail") == true
		_error_settings_known = true
	elif not _error_settings_known:
		_error_server_enabled = true
		_error_trail_enabled = false
		_error_settings_known = true
	if not _error_trail_enabled:
		_trail.clear()
	_update_error_capture()
	_release_held_errors()

## The switch is known: boot errors held so far are queued when capture is
## on (and the SDK still running), otherwise dropped unsent.
func _release_held_errors() -> void:
	var held := _held_errors
	_held_errors = []
	if _error_logger == null:
		return
	for props in held:
		track_event("error", props)

## Installs or removes the Logger so that it runs exactly while there is a
## key, consent, an active SDK, the game's own error_capture and the
## server's switch is not known to be off. Before the switch is known it
## runs too, holding what it captures (see _held_errors).
func _update_error_capture() -> void:
	var wanted := _is_ready and _is_active() and error_capture and (not _error_settings_known or _error_server_enabled)
	if wanted and _error_logger == null:
		_install_error_logger()
	elif not wanted and _error_logger != null:
		_uninstall_error_logger()
	if not wanted:
		_held_errors.clear()
	if _error_logger != null:
		_error_logger.set("want_messages", _error_trail_enabled)

func _install_error_logger() -> void:
	if not _error_capture_supported():
		_log_once("error_capture_unavailable", "Ravensight: automatic error capture needs Godot 4.5 or later; track_error() still works", false)
		return
	if _error_logger_failed:
		return
	if _error_logger_script == null:
		_error_logger_script = _compile_logger_script()
		if _error_logger_script == null:
			# Never tried again this run.
			_error_logger_failed = true
			_log_once("error_capture_unavailable", "Ravensight: automatic error capture could not start on this engine; track_error() still works", false)
			return
	var logger: Object = _error_logger_script.new()
	logger.set("want_messages", _error_trail_enabled)
	logger.set("sdk_requests", _requests_in_flight)
	OS.call("add_logger", logger)
	_error_logger = logger

## Compiles _LOGGER_SOURCE, or returns null when the engine refuses it.
func _compile_logger_script() -> GDScript:
	var script := GDScript.new()
	script.source_code = _LOGGER_SOURCE
	if script.reload() != OK:
		return null
	return script

func _uninstall_error_logger() -> void:
	if _error_logger == null:
		return
	var logger := _error_logger
	_error_logger = null
	logger.set("active", false)
	OS.call("remove_logger", logger)
	_trail.clear()
	_held_errors.clear()

func _set_sdk_busy(value: bool) -> void:
	if _error_logger != null:
		_error_logger.set("sdk_busy", value)

## Main thread: turns what the Logger buffered into trail lines and events.
func _drain_error_logger() -> void:
	if _error_logger == null:
		return
	var entries: Array = _error_logger.call("drain")
	for entry in entries:
		if _error_logger == null:
			return
		if entry.get("kind") == "message":
			var text := str(entry.get("text", "")).strip_edges()
			if not text.is_empty() and not _is_sdk_text(text):
				_trail_add(int(entry.get("ms", 0)), "error" if entry.get("error") else "info", text)
		else:
			_capture_logged_error(entry)

func _is_network_file(file: String) -> bool:
	for prefix in SDK_NETWORK_FILES:
		if file.contains(prefix):
			return true
	return false

func _is_sdk_text(text: String) -> bool:
	return text.begins_with("Ravensight")

## The SDK's own scripts, by path: this file and any script extending it.
func _is_sdk_file(file: String) -> bool:
	if file.is_empty():
		return false
	var script: Script = get_script()
	while script != null:
		if script.resource_path == file:
			return true
		script = script.get_base_script()
	return file.get_file() == "Ravensight.gd"

## One buffered _log_error() call: builds the event, or drops it when it is
## the SDK's own, over a cap, or empty.
func _capture_logged_error(entry: Dictionary) -> void:
	var rationale := str(entry.get("rationale", ""))
	var message := rationale if not rationale.is_empty() else str(entry.get("code", ""))
	message = message.strip_edges()
	var frames: Array = entry.get("frames", [])
	var file := str(entry.get("file", ""))
	if message.is_empty() or entry.get("own") or _is_sdk_text(message) or _is_sdk_file(file):
		return
	if not frames.is_empty() and _is_sdk_file(str(frames[0][1])):
		return
	if entry.get("net") and frames.is_empty() and _is_network_file(file):
		return
	var type_index := int(entry.get("type", 0))
	var error_type: String = LOGGER_ERROR_TYPES[type_index] if type_index >= 0 and type_index < LOGGER_ERROR_TYPES.size() else "ERROR"
	var is_script := type_index == 2
	var stack_lines: Array = []
	for f in frames:
		stack_lines.append("at %s (%s:%d)" % [f[0], f[1], int(f[2])])
	if stack_lines.is_empty() and is_script and file.begins_with("res://"):
		# A release build without call stack tracking still names the place.
		stack_lines.append("at %s (%s:%d)" % [entry.get("function", ""), file, int(entry.get("line", 0))])
	var level := "error" if (is_script or type_index == 0) else "warning"
	var first_frame := ""
	if not frames.is_empty():
		first_frame = "%s:%s" % [frames[0][1], frames[0][0]]
	elif is_script:
		first_frame = "%s:%s" % [file, entry.get("function", "")]
	if _errors_captured >= ERROR_CAPTURE_MAX_PER_SESSION or _refill_error_tokens() < 1.0:
		_trail_add(int(entry.get("ms", 0)), level, message)
		return
	# The caps come before the template and the scrub, so a flood costs no
	# scrub work.
	var key := "%s|%s|%s" % [error_type, _message_template(message), first_frame]
	if _allow_capture(key):
		var scrubbed := _scrub(message, MAX_ERROR_MESSAGE_CHARS)
		var props := {
			"rs_kind": "error",
			"rs_severity": level,
			"rs_source": "uncaught" if is_script else "log",
			"rs_error_type": error_type.substr(0, MAX_ERROR_TYPE_CHARS),
			"rs_message": scrubbed.substr(0, MAX_ERROR_MESSAGE_CHARS),
		}
		if not stack_lines.is_empty():
			props["rs_stack"] = _scrub("\n".join(stack_lines), MAX_ERROR_STACK_CHARS)
		if _error_trail_enabled and not _trail.is_empty() and _trails_sent < ERROR_CAPTURE_MAX_TRAILS:
			_trails_sent += 1
			props["rs_trail"] = _trail_text()
		if not _error_settings_known:
			# A boot error: held until the game's switch is known.
			if _held_errors.size() < MAX_HELD_ERRORS:
				_held_errors.append(props)
		else:
			track_event("error", props)
	# The error itself is context for the next one.
	_trail_add(int(entry.get("ms", 0)), level, message)

## The caps: 30 a session, 3 per dedupe key, and a token bucket of 6 a
## minute. Counts only what passes.
func _allow_capture(key: String) -> bool:
	if _errors_captured >= ERROR_CAPTURE_MAX_PER_SESSION:
		return false
	if int(_errors_by_key.get(key, 0)) >= ERROR_CAPTURE_MAX_PER_KEY:
		return false
	if _refill_error_tokens() < 1.0:
		return false
	_error_tokens -= 1.0
	_errors_captured += 1
	_errors_by_key[key] = int(_errors_by_key.get(key, 0)) + 1
	return true

## Refills the token bucket to now and returns the tokens left.
func _refill_error_tokens() -> float:
	var t := _now()
	if _error_tokens_at >= 0.0:
		_error_tokens = minf(float(ERROR_CAPTURE_PER_MINUTE), _error_tokens + (t - _error_tokens_at) * ERROR_CAPTURE_PER_MINUTE / 60.0)
	_error_tokens_at = t
	return _error_tokens

## A new session (mobile, after the background timeout) gets fresh caps.
func _reset_error_session() -> void:
	_session_start_ms = _ticks_msec()
	_errors_captured = 0
	_errors_by_key.clear()
	_trails_sent = 0
	_error_tokens = float(ERROR_CAPTURE_PER_MINUTE)
	_error_tokens_at = -1.0
	_trail.clear()

## Adds one line to the trail ring, only while capture runs with the trail
## switch on. Never written to disk.
func _trail_add(ms: int, level: String, text: String) -> void:
	if _error_logger == null or not _error_trail_enabled:
		return
	# Cut to 4 times the line limit before any copy, as the scrub would.
	var cut := text.substr(0, TRAIL_LINE_CHARS * 4)
	var line := "+%d %s %s" % [maxi(0, ms - _session_start_ms), level, _scrub(cut.replace("\n", " ").replace("\r", " ").strip_edges(), TRAIL_LINE_CHARS)]
	_trail.append(line.substr(0, TRAIL_LINE_CHARS))
	while _trail.size() > TRAIL_LINES:
		_trail.pop_front()

## The trail joined oldest first, dropping the oldest lines to fit.
func _trail_text() -> String:
	var lines := _trail.duplicate()
	var text := "\n".join(lines)
	while text.length() > TRAIL_CHARS and lines.size() > 1:
		lines.pop_front()
		text = "\n".join(lines)
	return text.substr(0, TRAIL_CHARS)

func _is_captured_error(data: Dictionary) -> bool:
	return str(data.get("rs_kind", "")) == "error" and data.has("rs_source") and str(data["rs_source"]) != "manual"

## The first queued automatic error outside the batch in flight, or -1. The
## batch in flight is the queue's front and is removed by count when it is
## answered, so nothing inside it may move.
func _first_captured_error_index() -> int:
	for i in range(_inflight_size if _flush_in_progress else 0, pending_events.size()):
		var d = pending_events[i].get("data")
		if d is Dictionary and _is_captured_error(d):
			return i
	return -1

## The contract's scrub, applied on the device before anything is queued.
## The input is cut to 4 times `limit` first (a huge log line never costs
## more than a bounded scrub) and the result to `limit`. Contract version 8:
## every rule is linear in its input. Patterns spell out both cases instead
## of (?i): Godot's RegEx is in UTF mode, where a caseless "s" or "k" also
## matches non-ASCII letters the server's patterns never match.
func _scrub(text: String, limit: int = MAX_ERROR_STACK_CHARS) -> String:
	if _scrub_rules.is_empty():
		# The server's \s (JavaScript's white space), so every rule stops where
		# the server's does. Godot's RegEx \b and \d are ASCII, like the server's.
		var ws := "\\t\\n\\x{0B}\\f\\r \\x{A0}\\x{1680}\\x{2000}-\\x{200A}\\x{2028}\\x{2029}\\x{202F}\\x{205F}\\x{3000}\\x{FEFF}"
		# The last two passes find "://" after a word that starts at a word
		# boundary: ASCII letters, digits, "_", "+", ".", "-" and every
		# character outside ASCII are word characters; the word may be empty.
		# Every character outside ASCII counts, except white space.
		var word := "A-Za-z0-9_+.\\-\\x{80}-\\x{9F}\\x{A1}-\\x{167F}\\x{1681}-\\x{1FFF}\\x{200B}-\\x{2027}\\x{202A}-\\x{202E}\\x{2030}-\\x{205E}\\x{2060}-\\x{2FFF}\\x{3001}-\\x{FEFE}\\x{FF00}-\\x{10FFFF}"
		var hex := "[0-9A-Fa-f]"
		var rules := [
			# In the server's order. 1: version 7's URL rule. A URL loses any
			# user:password@ (up to the last "@" before the path), its query
			# and its fragment; a "(" does not end the query.
			["(?<![A-Za-z0-9+.-])([A-Za-z][A-Za-z0-9+.-]*://)(?:[^" + ws + "/?#'\"<>]*@)?([^" + ws + "?#'\"<>]*)(?:[?#][^" + ws + "'\"<>]*)?", "$1$2", 0],
			["\\b[Bb][Ee][Aa][Rr][Ee][Rr][" + ws + "]+[A-Za-z0-9\\-._~+/]+=*", "[token]", 0],
			# A JWT: see _replace_jwts().
			["\\beyJ", "[token]", 4],
			["\\bgt_[A-Za-z0-9_]+", "[token]", 0],
			["(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", "[email]", 0],
			# A home folder is the whole segment up to the next slash, quote,
			# <, >, ':' or end of line, spaces included, possibly empty.
			["[A-Za-z]:[\\\\/](?:[Uu][Ss][Ee][Rr][Ss]|[Dd][Oo][Cc][Uu][Mm][Ee][Nn][Tt][Ss] [Aa][Nn][Dd] [Ss][Ee][Tt][Tt][Ii][Nn][Gg][Ss])[\\\\/][^/\\\\'\"<>:\\r\\n]*", "~", 0],
			["/(?:Users|home)/[^/\\\\'\"<>:\\r\\n]*", "~", 0],
			["\\b(?:[0-9]{1,3}\\.){3}[0-9]{1,3}\\b", "[ip]", 0],
			["\\b(?:" + hex + "{1,4}:){7}" + hex + "{1,4}\\b", "[ip]", 0],
			# A compressed IPv6 address needs a digit, so a C++ scope such as
			# Face::Add stays.
			["(?:\\b" + hex + "{1,4}(?::" + hex + "{1,4}){0,6})?::(?:" + hex + "{1,4}(?::" + hex + "{1,4}){0,6}\\b)?", "[ip]", 1],
			# Long base64 or hex runs: see _scrub_long_runs().
			["", "", 2],
			# An address glued to the end of an [email]: see
			# _replace_glued_emails().
			["", "", 5],
			# An IPv4-mapped address (::ffff:1.2.3.4, already ::ffff:[ip]
			# here) is one [ip] when it has "::". After the long runs, so it
			# never starts inside one.
			["(?<![0-9A-Fa-f:])[0-9A-Fa-f:]*:\\[ip\\]", "[ip]", 3],
			# Last, after every "://": its user:password@, then its query and
			# fragment, so contract version 8 only ever removes more than 7.
			["(?<![" + word + "])([" + word + "]*://)[^" + ws + "/?#'\"<>]*@", "$1", 0],
			["(?<![" + word + "])([" + word + "]*://)([^" + ws + "?#'\"<>]*)(?:[?#][^" + ws + "'\"<>]*)?", "$1$2", 0],
		]
		for r in rules:
			var re := RegEx.new()
			if not str(r[0]).is_empty():
				re.compile(r[0])
			_scrub_rules.append([re, r[1], r[2]])
	var out := text.substr(0, limit * 4)
	for rule in _scrub_rules:
		match rule[2]:
			2:
				out = _scrub_long_runs(out)
			1, 3:
				out = _replace_matches(out, rule[0], rule[2])
			4:
				out = _replace_jwts(out, rule[0])
			5:
				out = _replace_glued_emails(out)
			_:
				out = (rule[0] as RegEx).sub(out, rule[1], true)
	return out.substr(0, limit)

## Version 7's JWT rule in linear time: at each "eyJ" after an ASCII word
## boundary, the whole pattern is tried there; when it fails, every later
## start in the same [A-Za-z0-9_-] segment would fail the same way, so the
## search goes on after the segment (contract version 8).
func _replace_jwts(text: String, start_re: RegEx) -> String:
	if _jwt_rules.is_empty():
		for pattern in ["\\GeyJ[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]*", "\\G[A-Za-z0-9_-]*"]:
			var re := RegEx.new()
			re.compile(pattern)
			_jwt_rules.append(re)
	var parts := PackedStringArray()
	var copied := 0
	var at := 0
	while true:
		var found := start_re.search(text, at)
		if found == null:
			break
		var jwt := (_jwt_rules[0] as RegEx).search(text, found.get_start())
		if jwt != null:
			parts.append(text.substr(copied, found.get_start() - copied))
			parts.append("[token]")
			copied = jwt.get_end()
			at = copied
		else:
			at = maxi((_jwt_rules[1] as RegEx).search(text, found.get_start()).get_end(), found.get_end())
	if copied == 0:
		return text
	parts.append(text.substr(copied))
	return "".join(parts)

## After the long runs: at the end of each [email], another address may
## start exactly there (user@mail.com_admin@mail.com); each one glued on
## becomes [email] too (contract version 8). The email rule itself is
## version 7's, so this only ever removes more.
func _replace_glued_emails(text: String) -> String:
	if _email_at == null:
		_email_at = RegEx.new()
		_email_at.compile("\\G[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
	var parts := PackedStringArray()
	var copied := 0
	var at := text.find("[email]")
	while at != -1:
		var end := at + 7
		var glued := 0
		while true:
			var m := _email_at.search(text, end)
			if m == null:
				break
			glued += 1
			end = m.get_end()
		if glued > 0:
			parts.append(text.substr(copied, at - copied))
			parts.append("[email]".repeat(glued + 1))
			copied = end
		at = text.find("[email]", end)
	if copied == 0:
		return text
	parts.append(text.substr(copied))
	return "".join(parts)

## Replaces a match with [ip] when it qualifies: kind 1 (compressed IPv6)
## when it has a digit, kind 3 (IPv4-mapped) when it has "::".
func _replace_matches(text: String, re: RegEx, kind: int) -> String:
	var parts := PackedStringArray()
	var at := 0
	for m in re.search_all(text):
		var hit := m.get_string()
		parts.append(text.substr(at, m.get_start() - at))
		var replace := false
		if kind == 3:
			replace = hit.contains("::")
		else:
			for ch in hit:
				if ch >= "0" and ch <= "9":
					replace = true
					break
		parts.append("[ip]" if replace else hit)
		at = m.get_end()
	parts.append(text.substr(at))
	return "".join(parts)

## A run of 32 or more base64 characters becomes [token] unless it is a
## name or a path (contract version 7, ported from the server's
## errorScrub.js). Scrubbing wins on doubt. A word part is lowercase,
## CamelCase or an acronym of 1 to 6 capitals or digits, always under 32
## characters; its digits are one run of at most 4 at its end, and an
## all-caps part with a letter and a digit is at most 3 characters (slot2,
## Level2, 2026, UE5; not abc123def456 or AB12). Text is made of words when
## every part between "_" or "-" is empty or a word part. A name has no
## digit and no "/", is made of words, and reads as code: followed by "("
## or " (", or right after "." or "::". A path has a "/", every piece
## between slashes is empty or under 32 characters and made of words, and
## it starts with "/" (res://, user://, /Game/) or is followed by a real
## extension: "." and 1 to 6 letters or digits, then the end or a character
## outside the run alphabet.
func _scrub_long_runs(text: String) -> String:
	if _long_run_rules.is_empty():
		for pattern in ["(?<![A-Za-z0-9+/=_-])[A-Za-z0-9+/=_-]{32,}", "[0-9/]", "^[a-z0-9]+$", "^[A-Z][a-z0-9]*(?:[A-Z][a-z0-9]+)*$", "^[A-Z0-9]{1,6}$", "^[^0-9]*[0-9]{0,4}$", "^\\.[A-Za-z0-9]{1,6}(?![A-Za-z0-9+/=_-])", "[A-Z]", "[0-9]"]:
			var re := RegEx.new()
			re.compile(pattern)
			_long_run_rules.append(re)
	var parts := PackedStringArray()
	var at := 0
	for m in (_long_run_rules[0] as RegEx).search_all(text):
		var run := m.get_string()
		var start := m.get_start()
		parts.append(text.substr(at, start - at))
		var before := text.substr(maxi(0, start - 2), mini(2, start))
		parts.append(run if _keep_long_run(run, before, text.substr(m.get_end(), 8)) else "[token]")
		at = m.get_end()
	parts.append(text.substr(at))
	return "".join(parts)

## True for a name or a path; `before` is the two characters before the run,
## `after` the eight after it.
func _keep_long_run(run: String, before: String, after: String) -> bool:
	if (_long_run_rules[1] as RegEx).search(run) == null:
		var code := _call_after(after, 0) or (after.begins_with(" ") and _call_after(after, 1)) or before.ends_with(".") or before == "::"
		return code and _is_words(run)
	return _is_path_run(run, after)

## A "(" at `at` that no combining mark follows (a mark fails closed).
func _call_after(after: String, at: int) -> bool:
	if after.length() <= at or after[at] != "(":
		return false
	if after.length() <= at + 1:
		return true
	var c := after.unicode_at(at + 1)
	return not ((c >= 0x0300 and c <= 0x036F) or (c >= 0x1AB0 and c <= 0x1AFF) or (c >= 0x1DC0 and c <= 0x1DFF) or (c >= 0x20D0 and c <= 0x20FF) or (c >= 0xFE20 and c <= 0xFE2F))

func _is_path_run(run: String, after: String) -> bool:
	if not run.contains("/"):
		return false
	if not run.begins_with("/") and (_long_run_rules[6] as RegEx).search(after) == null:
		return false
	for piece in run.split("/"):
		if piece.is_empty():
			continue
		if piece.length() >= 32 or not _is_words(piece, false):
			return false
	return true

## Every part between "_" or "-" is a word part; an empty part is allowed
## only in a name (`allow_empty`), never in a path piece.
func _is_words(text: String, allow_empty: bool = true) -> bool:
	for part in text.replace("-", "_").split("_"):
		if part.is_empty():
			if allow_empty:
				continue
			return false
		if part.length() >= 32 or (_long_run_rules[5] as RegEx).search(part) == null:
			return false
		var acronym := (_long_run_rules[4] as RegEx).search(part) != null
		if acronym and part.length() > 3 and (_long_run_rules[7] as RegEx).search(part) != null and (_long_run_rules[8] as RegEx).search(part) != null:
			return false
		if not (acronym or (_long_run_rules[2] as RegEx).search(part) != null or (_long_run_rules[3] as RegEx).search(part) != null):
			return false
	return true

## The message with its variable parts replaced, for the local dedupe key.
func _message_template(message: String) -> String:
	if _template_rules.is_empty():
		for pair in [
			["[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", "<uuid>"],
			["\\b[a-zA-Z][a-zA-Z0-9+.-]*://\\S+", "<url>"],
			["\"[^\"]*\"|'[^']*'", "<str>"],
			["\\b[0-9a-fA-F]{8,}\\b", "<hex>"],
			["\\d+(\\.\\d+)?", "<n>"],
		]:
			var re := RegEx.new()
			re.compile(pair[0])
			_template_rules.append([re, pair[1]])
	var out := message.substr(0, MAX_ERROR_MESSAGE_CHARS * 4)
	for rule in _template_rules:
		out = (rule[0] as RegEx).sub(out, rule[1], true)
	return out

## --- Health sampling ---------------------------------------------------------------

## Called every frame. Takes one reading per HEALTH_SAMPLE_SECONDS, never
## sends anything.
func _sample_frame(delta: float) -> void:
	if not performance or delta <= 0.0:
		return
	_sample_clock += delta
	if _sample_clock < HEALTH_SAMPLE_SECONDS:
		return
	_sample_clock = 0.0
	_add_fps_sample(1.0 / delta)
	var mb := _memory_mb()
	if mb >= 0.0:
		_last_memory_mb = mb

## Keeps at most HEALTH_RESERVOIR_SIZE readings; the oldest is replaced.
func _add_fps_sample(fps: float) -> void:
	if _fps_samples.size() < HEALTH_RESERVOIR_SIZE:
		_fps_samples.append(fps)
	else:
		_fps_samples[_fps_next] = fps
		_fps_next = (_fps_next + 1) % HEALTH_RESERVOIR_SIZE

## The health properties for the samples taken, or {} when there are none.
func _health_summary() -> Dictionary:
	if _fps_samples.is_empty():
		return {}
	var sorted := _fps_samples.duplicate()
	sorted.sort()
	var n := sorted.size()
	var median: float = sorted[n / 2] if n % 2 == 1 else (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
	var p10: float = sorted[maxi(ceili(0.1 * n) - 1, 0)]
	var props := {
		"rs_kind": "health",
		"rs_fps_median": snappedf(median, 0.01),
		"rs_fps_p10": snappedf(p10, 0.01),
	}
	if _last_memory_mb >= 0.0:
		props["rs_memory_mb"] = snappedf(_last_memory_mb, 0.1)
	if _boot_ms >= 0:
		props["rs_boot_ms"] = _boot_ms
	return props

## Queues the session's one health event, if sampling is on and any sample
## was taken. Goes through track_event(), so opt-out and the kill switch
## apply. Never called from the frame hook.
func _send_health_once() -> void:
	if not performance or _health_sent or not _is_active():
		return
	var props := _health_summary()
	if props.is_empty():
		return
	_health_sent = true
	track_event("health", props)

## Send what is queued now instead of waiting for the timer. Cuts a backoff
## wait short; a server's Retry-After wait still holds.
func flush() -> void:
	_flush_pending(true)

## --- Public API: status ----------------------------------------------------------

## Why the SDK is not sending, or "" when nothing is wrong (a session is open
## or opening normally). One of "no_key" (started with no ingest key),
## "disabled" (enabled is false, the player opted out, or consent =
## "opt_in" and no yes yet), "invalid_key", "tracking_disabled" (the server
## kill switch), "offline", "rate_limited", "session_failed",
## "playtest_job_closed". status_changed fires whenever it changes.
func get_status_reason() -> String:
	return _status_reason

func _update_reason() -> void:
	var reason := _transient_reason
	if _no_key:
		reason = "no_key"
	elif not enabled or _player_opted_out:
		reason = "disabled"
	elif _killed:
		reason = "tracking_disabled"
	elif _playtest_blocked:
		reason = _playtest_reason if not _playtest_reason.is_empty() else "session_failed"
	elif _key_refused:
		reason = "invalid_key"
	if reason != _status_reason:
		_status_reason = reason
		status_changed.emit(reason)
	_update_error_capture()
	_sync_position_timer()

func _is_active() -> bool:
	return enabled and not _player_opted_out and not _killed and not _playtest_blocked and not _no_key and not _key_refused

## True only while the SDK is collecting: it has a key, and nobody switched
## it off (enabled, the player, consent = "opt_in" without a yes, the
## server, or a refused key). Use it to skip work that only feeds
## analytics. The same answer as is_tracking_enabled().
func is_enabled() -> bool:
	return _is_active()

## --- Public API: switching the SDK on and off ------------------------------------

## The game's own switch for this run, never saved (see `enabled`). false
## drops the queue and stops every request; true starts again, running the
## kill switch check and sending game_started if they have not run yet.
func set_enabled(value: bool) -> void:
	if value == enabled:
		return
	enabled = value
	if not _is_ready:
		return
	if not value:
		_clear_queue()
		_stop_retry()
		_update_reason()
		tracking_disabled.emit("init")
	else:
		_update_reason()
		_activate()
		# Back on inside a session that is still open.
		_send_identify()

## --- Public API: player privacy -------------------------------------------------
##
## Ravensight ships no consent UI. If your game shows its own consent or
## privacy screen, or a settings toggle, wire it to the two calls below.

## Turns tracking off or on for this player and remembers the choice across
## launches (written at once: the flag file at OPTOUT_PATH, or with consent =
## "opt_in" the yes at OPTIN_PATH). Safe to call at any time, even from an
## earlier autoload, while enabled is false or while inert with no key (the
## choice is saved, nothing starts). While off: no session is opened,
## track_event() drops the event, anything already queued is discarded, and
## nothing is sent, not even the settings check on the next boot. Turning
## it on starts again (with "opt_in", this is the first moment a device id
## is made); events tracked right after the yes are queued while the
## settings check runs. Turning it off again keeps the device id; use
## reset_device_id() to forget it. game_started is sent at most once per
## run. After a refused key the choice is saved and nothing restarts this
## run. A no-op in a playtest run.
func set_tracking_enabled(value: bool) -> void:
	if not playtest_token.is_empty():
		print("Ravensight: set_tracking_enabled() ignored in a playtest run")
		return
	_save_choice(value)
	# Opting out, or withdrawing consent, forgets the signed-in account.
	if not value:
		_forget_identity()
	if value != _player_opted_out:
		# Already as asked.
		return
	_player_opted_out = not value

	if _player_opted_out:
		_drop_session()
		_clear_queue(true)
		_stop_retry()
		print("Ravensight: tracking disabled by player opt-out")
		_update_reason()
		# Before ready, _ready() announces it.
		if _is_ready:
			tracking_disabled.emit("player")
	else:
		if _is_ready and not _no_key and not _key_refused:
			_load_identity()
			if _identity.is_empty() and not _has_held_account:
				_identity = _read_saved_identity()
			_hash_held_account()
		_update_reason()
		_activate()

## True when events are being collected: the SDK is enabled, the player has
## not opted out, and the server kill switch is on. The same answer as
## reading tracking_enabled.
func is_tracking_enabled() -> bool:
	return _is_active()

## Forgets this install's analytics identity: generates a fresh random
## device id and saves it, and drops the current session and the queue, so
## the next tracked event opens a new session under the new id. Returns the
## new id. Wire this to a "reset my analytics identity" setting if you offer
## one. Events already on the server stay under the old id, which nothing
## links back to this player. A no-op in a playtest run, whose id is a
## throwaway that is never saved, and while inert with no key. With consent
## = "opt_in" and no yes, it forgets the saved id and makes none, returning
## "".
func reset_device_id() -> String:
	if not playtest_token.is_empty():
		print("Ravensight: reset_device_id() ignored in a playtest run")
		return device_id
	if _no_key:
		return device_id
	# A new identity is a new install for attribution and a new session.
	_remove_file(ATTRIBUTION_SENT_PATH)
	_reset_session_scope()
	if _consent_mode() == CONSENT_OPT_IN and _player_opted_out:
		_remove_file(DEVICE_ID_PATH)
		device_id = ""
		_drop_session()
		_clear_queue(true)
		return ""
	device_id = _generate_device_id()
	_write_text(DEVICE_ID_PATH, device_id)
	_drop_session()
	_clear_queue(true)
	if _is_ready and _is_active():
		_load_queue()
	return device_id

## --- Public API: identify players who sign in --------------------------------

## Links this device to the game's own account once the player signs in, so
## one person on two devices, or before and after sign-in, counts as one
## player. Pass a random, high-entropy id (a random UUID or analytics id
## stored with the account), never a sequential database key, an email, a
## name or a handle: the salt reaches every client, so a guessable id can be
## matched. The hash is a pseudonymous identifier to declare in the game's
## privacy notice. A String, or a whole number used as its decimal digits.
##
## Only accountHash, an HMAC-SHA256 of the id keyed with the game's salt from
## the session answer, leaves the device or is saved (beside the device id,
## in IDENTITY_PATH). The id is held in memory until that salt is known. It
## is sent once per session with the session token, one event on the usage
## meter per identified session; the same account again sends nothing. A
## different account first does reset_identity(). It never enters the event
## queue or delays an event. Without a key, before the opt-in yes, or in a
## playtest run it is held in memory only.
##
## Returns false, with one warning, for a value that is not text or a whole
## number, is empty, is over 256 bytes of UTF-8, or contains "@". Nothing
## changes then.
func identify(account_id: Variant) -> bool:
	var reason := _identify_refusal(account_id)
	if not reason.is_empty():
		push_warning("Ravensight: identify() refused (%s): pass a non-empty internal id of at most %d bytes with no @" % [reason, IDENTIFY_MAX_BYTES])
		return false
	var id := _identify_text(account_id)
	# A different account than the one stored or held: a sign-out first.
	if not _is_same_account(id):
		reset_identity()
	if _identify_salt_state == 2:
		_log_once("identify_unavailable", "Ravensight: identify is not offered by this server, nothing is sent this launch", false)
		return true
	if _identify_salt_state == 0 or not _identity_allowed():
		# No salt this launch yet, or not allowed to save: hold the id in
		# memory only, and hash it under whichever salt the answer brings.
		_held_account_id = id
		_has_held_account = true
		return true
	if _identity.is_empty():
		_identity = {"salt": _identify_salt, "accountHash": _identify_hash(_identify_salt, id)}
		_write_identity()
	_held_account_id = ""
	_has_held_account = false
	if _is_session_valid():
		_send_identify()
	else:
		_start_session()
	return true

## For sign-out: forgets the stored or held account and switches to a fresh
## device id as reset_device_id() does, so the next session is not linked to
## the previous account. Sends nothing. Does nothing (and keeps the device
## id) when no account is stored or held.
func reset_identity() -> void:
	# An identity saved by an earlier launch counts too, even before the
	# opt-in yes, when it was never loaded.
	var on_disk := playtest_token.is_empty() and FileAccess.file_exists(_path(IDENTITY_PATH))
	if _identity.is_empty() and not _has_held_account and not on_disk:
		return
	_forget_identity()
	reset_device_id()

## True while an account is stored or held by identify(). The account id
## itself is never readable.
func is_identified() -> bool:
	return not _identity.is_empty() or _has_held_account

## "" when identify() accepts `account_id`, otherwise the reason: not_text,
## empty, too_long or looks_like_email.
func _identify_refusal(account_id: Variant) -> String:
	var kind := typeof(account_id)
	if kind == TYPE_FLOAT:
		var f: float = account_id
		if is_nan(f) or is_inf(f) or f != floorf(f) or absf(f) > 9007199254740991.0:
			return "not_text"
	elif kind != TYPE_STRING and kind != TYPE_STRING_NAME and kind != TYPE_INT:
		return "not_text"
	var text := _identify_text(account_id)
	if text.is_empty():
		return "empty"
	if text.to_utf8_buffer().size() > IDENTIFY_MAX_BYTES:
		return "too_long"
	if text.contains("@"):
		return "looks_like_email"
	return ""

## The account id as text, exactly as given: never trimmed or normalised.
func _identify_text(account_id: Variant) -> String:
	match typeof(account_id):
		TYPE_INT:
			return str(account_id)
		TYPE_FLOAT:
			return str(int(account_id))
		TYPE_STRING, TYPE_STRING_NAME:
			return String(account_id)
	return ""

## Lowercase hex HMAC-SHA256, keyed with the UTF-8 bytes of the salt text as
## given (not hex-decoded), over the UTF-8 bytes of the account id.
func _identify_hash(salt: String, id: String) -> String:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, salt.to_utf8_buffer(), id.to_utf8_buffer()).hex_encode()

## Whether identify may hash and save now: a key, the player's choice, not a
## playtest run.
func _identity_allowed() -> bool:
	return _is_ready and not _no_key and not _player_opted_out and playtest_token.is_empty()

## True when `id` is the account stored or held, or when none is.
func _is_same_account(id: String) -> bool:
	if _has_held_account:
		return _held_account_id == id
	if not _identity.is_empty():
		return _identify_hash(_identity["salt"], id) == _identity["accountHash"]
	return true

func _forget_identity() -> void:
	_identify_generation += 1
	_identify_sent_on = ""
	_held_account_id = ""
	_has_held_account = false
	_identity = {}
	_identify_no_session_retried = false
	_identify_no_session_stopped = false
	# Never the player's saved identity in a playtest run.
	if playtest_token.is_empty():
		_remove_file(IDENTITY_PATH)

## The saved identity when it is well formed, otherwise {}. Never writes.
func _read_saved_identity() -> Dictionary:
	var text := _read_text(IDENTITY_PATH)
	if text.is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary and _is_hex64(parsed.get("salt")) and _is_hex64(parsed.get("accountHash")):
		return {"salt": parsed["salt"], "accountHash": parsed["accountHash"]}
	return {}

func _is_hex64(value: Variant) -> bool:
	if not value is String:
		return false
	var pattern := RegEx.new()
	pattern.compile("^[0-9a-f]{64}$")
	return pattern.search(value) != null

func _write_identity() -> void:
	if _identity.is_empty() or not _identity_allowed():
		return
	_write_text(IDENTITY_PATH, _json(_identity))

## Hashes a held account id once the salt is known and saving is allowed.
func _hash_held_account() -> void:
	if not _has_held_account or _identify_salt_state != 1 or not _identity_allowed():
		return
	_identity = {"salt": _identify_salt, "accountHash": _identify_hash(_identify_salt, _held_account_id)}
	_held_account_id = ""
	_has_held_account = false
	_write_identity()

## Reads identify.salt from a session answer. The first answer decides
## whether this server offers identify this launch; a salt other than the
## saved one (another game's key) deletes the saved identity unsent.
func _read_identify_salt(answer: Dictionary) -> void:
	if _identify_salt_state == 2:
		return
	var block = answer.get("identify")
	var salt = block.get("salt") if block is Dictionary else null
	if not _is_hex64(salt):
		if _identify_salt_state == 0:
			_identify_salt_state = 2
			_held_account_id = ""
			_has_held_account = false
			_identify_generation += 1
		return
	_identify_salt = salt
	_identify_salt_state = 1
	if not _identity.is_empty() and _identity["salt"] != salt:
		var held := _held_account_id
		var has_held := _has_held_account
		_forget_identity()
		_held_account_id = held
		_has_held_account = has_held
	_hash_held_account()

## Sends the identity on the open session, once per session. Never queued,
## and never in a playtest run, even one a driver started with
## set_playtest_context() after the player's saved identity was read.
func _send_identify() -> void:
	if _identity.is_empty() or _identify_salt_state != 1 or _identity["salt"] != _identify_salt:
		return
	if _identify_stopped or _identify_no_session_stopped or not playtest_token.is_empty():
		return
	if not _is_active() or not _is_session_valid():
		return
	if _identify_sent_on == session_token:
		return
	_identify_sent_on = session_token
	var headers := ["Content-Type: application/json", "X-API-Key: " + ingest_key, "X-Session-Token: " + session_token]
	_send("POST", "/identify", headers, _json({"accountHash": _identity["accountHash"]}), _on_identify_response.bind(_identify_generation))

func _on_identify_response(code: int, _headers: PackedStringArray, body: PackedByteArray, generation: int) -> void:
	var error := _extract_error(body, "")
	# The server does not offer identify, or calls the hash malformed (a
	# bug): whatever identity is current, retrying this launch cannot help.
	if code == 404:
		_identify_stopped = true
		return
	if code == 400 and error == "invalid_account_hash":
		_identify_stopped = true
		_log_once("identify_invalid_hash", "Ravensight: identify was refused as invalid_account_hash; not retried this launch", true)
		return
	# A late answer for an identity since replaced or forgotten.
	if generation != _identify_generation:
		return
	if code == 200:
		_identify_no_session_retried = false
	elif code == 400 and error == "no_session":
		# Again once, when the next session opens; twice in a row stops it
		# until reset_identity().
		if _identify_no_session_retried:
			_identify_no_session_stopped = true
		_identify_no_session_retried = true
	else:
		_identify_no_session_retried = false
	# Anything else (409, 429 identify_limited, rate_limited or needs_funds,
	# 5xx, offline): the identity is kept, this session is not tried again,
	# and the next session tries once more.

## Starts experiment exposure over for a new session.
func _reset_session_scope() -> void:
	_exposed.clear()

## Ends the current session without touching the queue. Bumping the request
## generation makes _on_session_response() ignore any session request still
## in flight for the old identity.
func _drop_session() -> void:
	session_token = ""
	session_expires_at = 0
	_session_origin = {}
	_signing_secret = ""
	_session_request_pending = false
	_session_request_generation += 1
	_config_generation += 1
	_config_pending = false
	_config_document = {}
	_config_scope = ""

## Discards every queued event from memory. Bumping _queue_generation makes
## the response to any batch still in flight a no-op (see
## _on_batch_response()), and the in-flight flag is released so events
## queued from now on can go out without waiting for that stale answer.
## `forget` also deletes the persisted queue (the player's opt-out, a reset
## identity); otherwise the file stays for the next launch and is read again
## if this run starts sending later.
func _clear_queue(forget: bool = false) -> void:
	if not forget and _queue_loaded:
		# Keep what this run queued (a write may still be scheduled).
		_persist_queue(true)
	pending_events.clear()
	_queue_generation += 1
	_flush_in_progress = false
	_split_batch_size = 0
	_session_boundary = 0
	_first_queued_at = -1.0
	_queue_loaded = false
	if forget and _persist_enabled():
		_remove_queue_files(_queue_path())

## The kill switch is off (settings said so, or a 403 tracking_disabled):
## final for the rest of the run. Nothing is queued, sent or retried.
func _on_server_tracking_disabled() -> void:
	_killed = true
	_drop_session()
	_clear_queue()
	_stop_retry()
	_log_once("killed", "Ravensight: tracking disabled by server kill switch", false)
	_update_reason()
	tracking_disabled.emit("server")
	if _quitting:
		_finish_quit()

## The ingest key was refused (revoked, rotated, wrong). Retrying cannot
## help, so the run ends here: the queue is cleared, nothing more is sent
## or retried, and a later set_tracking_enabled(true) restarts nothing.
func _refuse_key() -> void:
	if _key_refused:
		return
	_key_refused = true
	_drop_session()
	_clear_queue()
	_stop_retry()
	_log_once("invalid_key", INVALID_KEY_MESSAGE, true)
	_update_reason()
	tracking_disabled.emit("key")
	if _quitting:
		_finish_quit()

## The playtest token is bad or the job has closed: neither resolves itself.
func _on_playtest_refused(error: String) -> void:
	_playtest_blocked = true
	_playtest_reason = "playtest_job_closed" if error == "playtest_job_closed" else "session_failed"
	_drop_session()
	_clear_queue()
	_stop_retry()
	_log_once("playtest_refused", "Ravensight: playtest run refused (%s), nothing more will be sent" % error, true)
	_update_reason()
	if _quitting:
		_finish_quit()

func _is_fatal_playtest_error(error: String) -> bool:
	return error == "invalid_playtest_token" or error == "playtest_job_closed"

## --- Public API: campaign links ---------------------------------------------------

## Sends a Ravensight campaign link with the next session this SDK opens, so
## the player is counted on the Campaign links page. A web build reads
## `rs_link` from the page address by itself; in a native build, call this
## from the deep link, universal link, App Link or install referrer handler
## your game already has, with the `rs_link` value of the incoming address.
## Best called before the first session opens; a later call goes with the
## next session the SDK opens.
##
## Returns true when `link_id` is a link id (24 hex characters, in any case),
## which then replaces any link waiting. Returns false for anything else,
## and nothing changes. The link is held in memory only, sent once, never in
## a playtest run, and only when a session may open (a key, and with
## consent = "opt_in" the player's yes).
func set_campaign_link(link_id: Variant) -> bool:
	var link := _campaign_link_id(link_id)
	if link.is_empty():
		return false
	_campaign_link = link
	return true

## `value` lowercased when it is a campaign link id, otherwise "". Never
## trimmed: surrounding spaces make it invalid.
func _campaign_link_id(value: Variant) -> String:
	if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
		return ""
	var text := String(value)
	if text.length() != CAMPAIGN_LINK_LENGTH:
		return ""
	for i in text.length():
		if not "0123456789abcdefABCDEF".contains(text[i]):
			return ""
	return text.to_lower()

## A web build reads the campaign link the page was reached by, once, at
## start. A link the game set before this keeps its place. The address is
## never changed and the link is never saved.
func _read_page_campaign_link() -> void:
	if not _is_web() or not _campaign_link.is_empty():
		return
	_campaign_link = _campaign_link_from_search(_page_search())

## The page's location.search in a web build, or "" when the bridge is
## missing or answers anything but text. Read as a property of the page's
## location object, never by evaluating text: a page whose content policy has
## no 'unsafe-eval' (the hosted playtest runner's among them) answers it too.
## Replaced in tests.
func _page_search() -> String:
	if not Engine.has_singleton("JavaScriptBridge"):
		return ""
	return _location_search(Engine.get_singleton("JavaScriptBridge").get_interface("location"))

## The `search` of a location object, read as a property, or "" when there is
## no object or its answer is not text.
func _location_search(location) -> String:
	if not (location is Object) or not is_instance_valid(location):
		return ""
	var search = location.get("search")
	return search if search is String else ""

## The first `rs_link` of a query string, read the way a browser's
## URLSearchParams reads it, when it is a link id; otherwise "". A leading
## "?" is skipped and anything from "#" on is left out, as location.search
## leaves out the fragment.
func _campaign_link_from_search(search: String) -> String:
	var query := search.get_slice("#", 0)
	if query.begins_with("?"):
		query = query.substr(1)
	for pair in query.split("&", false):
		var eq_at := pair.find("=")
		var key := pair if eq_at < 0 else pair.substr(0, eq_at)
		if _form_decode(key) == "rs_link":
			return _campaign_link_id(_form_decode("" if eq_at < 0 else pair.substr(eq_at + 1)))
	return ""

## application/x-www-form-urlencoded decoding as browsers do it: "+" is a
## space and %XX (either case) a byte, read as UTF-8; a "%" not followed by
## two hex digits stays as it is. String.uri_decode() differs on lower case
## escapes, so it is not used.
func _form_decode(text: String) -> String:
	var src := text.replace("+", " ").to_utf8_buffer()
	var out := PackedByteArray()
	var hex := "0123456789abcdef"
	var i := 0
	while i < src.size():
		if src[i] == 0x25 and i + 2 < src.size():
			var high := hex.find(char(src[i + 1]).to_lower())
			var low := hex.find(char(src[i + 2]).to_lower())
			if high >= 0 and low >= 0:
				out.append(high * 16 + low)
				i += 3
				continue
		out.append(src[i])
		i += 1
	return out.get_string_from_utf8()

## --- Queue ---------------------------------------------------------------------------

## Queues the event and announces it on event_tracked with the data actually
## queued. An event too large to send is dropped and not announced.
func _enqueue_and_emit(event_name: String, data: Dictionary, timestamp: int = -1, at_front: bool = false) -> void:
	var queued_data = _enqueue(event_name, data, timestamp, at_front)
	if queued_data is Dictionary:
		event_tracked.emit(event_name, queued_data)

## Queues the event and returns the data dictionary actually stored (a copy
## carrying rs_event_id, plus the playtest tags in a playtest run), or null
## when the data is over MAX_EVENT_BYTES as the server measures it and the
## event was dropped.
func _enqueue(event_name: String, data: Dictionary, timestamp: int = -1, at_front: bool = false):
	# Never mutate the caller's dictionary.
	var event_data := data.duplicate()
	_apply_exposure_tags(event_data)
	if not playtest_token.is_empty():
		event_data.merge(_playtest_tags, true)
	if not device_id.is_empty():
		event_data["rs_event_id"] = _next_event_id()
	if _event_bytes(event_data) > MAX_EVENT_BYTES:
		_log_once("event_too_large", "Ravensight: dropped event \"%s\": larger than %d bytes as JSON (further drops are not logged)" % [event_name, MAX_EVENT_BYTES], true)
		flush_failed.emit("event_too_large")
		return null

	# Full: an automatic error goes first, so a storm of them can never push
	# gameplay out; an automatic error never evicts a gameplay event, it is
	# dropped itself.
	# Nothing in the batch in flight is ever evicted: with nothing else to
	# make room, the incoming event is the one dropped.
	var automatic := _is_captured_error(event_data)
	while not pending_events.is_empty() and pending_events.size() >= _queue_cap():
		var error_index := _first_captured_error_index()
		var victim := error_index if error_index >= 0 else (-1 if automatic else _oldest_droppable_index())
		_delivery_stats["dropped_overflow"] += 1
		if victim < 0:
			return null
		_remove_queued(victim)

	var event := {
		"event": event_name,
		"data": event_data,
		"timestamp": timestamp if timestamp >= 0 else _unix_now_ms(),
	}
	# The session it was queued under, so a later session can send it with
	# its origin. Events queued before a session opens join the next one.
	if not _session_origin.is_empty():
		event["_origin"] = _session_origin
	if at_front:
		# This run's game_started: never dropped to make room.
		event["_keep"] = true
		pending_events.push_front(event)
		if _session_boundary > 0:
			_session_boundary += 1
	elif not automatic and _first_captured_error_index() >= 0:
		# Gameplay events keep their place ahead of automatic errors.
		var at := _first_captured_error_index()
		pending_events.insert(at, event)
		if at < _session_boundary:
			_session_boundary += 1
	else:
		pending_events.append(event)
	if _first_queued_at < 0.0:
		_first_queued_at = _now()
	_schedule_persist()
	return event_data

## The queue cap: max_queue_size, at most QUEUE_MAX_EVENTS.
func _queue_cap() -> int:
	return clampi(max_queue_size, 1, QUEUE_MAX_EVENTS)

## The oldest event that may make room: outside the batch in flight and not
## this run's game_started (unless it is all that is left), or -1.
func _oldest_droppable_index() -> int:
	var index := _inflight_size if _flush_in_progress else 0
	if index >= pending_events.size():
		return -1
	while index < pending_events.size() - 1 and pending_events[index].get("_keep", false):
		index += 1
	return index

## Drops events past the queue cap, automatic errors first, then the oldest
## (keeping this run's game_started), and counts them.
func _trim_queue() -> void:
	while pending_events.size() > _queue_cap():
		var error_index := _first_captured_error_index()
		var victim := error_index if error_index >= 0 else _oldest_droppable_index()
		if victim < 0:
			return
		_remove_queued(victim)
		_delivery_stats["dropped_overflow"] += 1

## An error event's text fields and the length within which each counts one
## byte a character toward the 8 KB ceiling (delivery contract, section 6,
## which defers to the errors contract for the cuts).
const ERROR_TEXT_CAPS := {"rs_message": 200, "rs_stack": 2000, "rs_trail": 1500}

## The serialized size of an event's data, as the server measures it: the
## UTF-8 bytes of its JSON, except that an error event's rs_message, rs_stack
## and rs_trail, each within its cap, count one byte a character, so
## escaping never pushes an allowed text over the limit.
func _event_bytes(data: Dictionary) -> int:
	var size := _json(data).to_utf8_buffer().size()
	if str(data.get("rs_kind", "")) != "error":
		return size
	for key in ERROR_TEXT_CAPS:
		var value = data.get(key)
		var cap: int = ERROR_TEXT_CAPS[key]
		if value is String and _utf16_length(value) <= cap:
			size -= _json(value).to_utf8_buffer().size() - _utf16_length(value)
	return size

## Characters as the server counts them: UTF-16 code units.
func _utf16_length(text: String) -> int:
	return text.to_utf16_buffer().size() / 2

## JSON text the server can parse. GDScript's JSON.stringify writes most
## control characters raw, which is not valid JSON; they are escaped here.
## Raw control characters can only occur inside strings, so this never
## changes the structure.
func _json(value: Variant) -> String:
	var text := JSON.stringify(value)
	if _json_control == null:
		_json_control = RegEx.new()
		_json_control.compile("[\\x00-\\x1f]")
	if _json_control.search(text) == null:
		return text
	var out := ""
	var last := 0
	for m in _json_control.search_all(text):
		out += text.substr(last, m.get_start() - last)
		out += "\\u%04x" % m.get_string().unicode_at(0)
		last = m.get_end()
	return out + text.substr(last)

## The next rs_event_id: the first 16 characters of the device id, the
## launch time in hex, a per-launch nonce of 8 hex characters and a
## counter, e.g. "3f1c0a9be2d4c711-6b49d200-9e0c11aa-1". It is kept inside
## the event's data, so a resend after a failure carries the same id and the
## server can recognise it.
func _next_event_id() -> String:
	if _event_nonce.is_empty():
		_event_nonce = _random_nonce()
	_event_counter += 1
	var prefix := device_id.substr(0, 16)
	var unsafe := RegEx.new()
	unsafe.compile("[^A-Za-z0-9_-]")
	prefix = unsafe.sub(prefix, "_", true)
	return "%s-%x-%s-%d" % [prefix, _start_unix, _event_nonce, _event_counter]

## Gives every queued event that has none an rs_event_id. Events tracked
## before this install had a device id (an earlier autoload on the very
## first launch) get theirs here, before anything is sent.
func _stamp_event_ids() -> void:
	if device_id.is_empty():
		return
	for e in pending_events:
		var d = e.get("data")
		if d is Dictionary and not d.has("rs_event_id"):
			d["rs_event_id"] = _next_event_id()

func _remove_queued(index: int) -> void:
	pending_events.remove_at(index)
	if index < _session_boundary:
		_session_boundary -= 1

## Drops the first `count` queued events (they were delivered or refused),
## and saves the queue before anything else happens, so a crash right after
## the answer resends as little as possible. When that finishes the old
## session's share (see _session_boundary), the session is dropped so the
## rest opens a new one.
func _drop_front(count: int) -> void:
	pending_events = pending_events.slice(count, pending_events.size())
	_persist_queue()
	if _session_boundary > 0:
		_session_boundary = maxi(0, _session_boundary - count)
		if _session_boundary == 0:
			_drop_session()

## game_started, once per session: first in the queue at boot, carrying the
## time the SDK was constructed.
func _queue_game_started(at_boot: bool) -> void:
	if _started_queued or not _is_active():
		return
	_started_queued = true
	if at_boot:
		_enqueue_and_emit("game_started", {}, _start_unix_ms, true)
	else:
		_enqueue_and_emit("game_started", {})

## game_exited, once.
func _queue_game_exited(timestamp: int = -1) -> void:
	if _exit_queued or not _is_active():
		return
	_exit_queued = true
	_enqueue_and_emit("game_exited", {}, timestamp)

## Sends the next batch, opening a session first when there is none.
func _flush_pending(explicit: bool = false) -> void:
	if not _is_ready or not _is_active():
		return
	if _flush_in_progress or pending_events.is_empty():
		return
	if not _is_session_valid():
		_start_session(explicit)
		return
	if not _can_send_now(explicit):
		return
	_flush_in_progress = true
	_first_queued_at = -1.0
	_stamp_event_ids()

	var batch_size: int = mini(MAX_BATCH_SIZE, pending_events.size())
	if _split_batch_size > 0:
		batch_size = mini(batch_size, _split_batch_size)
	if _session_boundary > 0:
		batch_size = mini(batch_size, _session_boundary)
	_inflight_size = batch_size
	var wire: Array = []
	for e in pending_events.slice(0, batch_size):
		wire.append(_wire_event(e))
	var body := _json({"events": wire})
	var headers := _signed_headers(_session_headers(), body)
	var payload: Variant = _encode_body(body, headers, not _send_plain)
	_last_batch_compressed = payload is PackedByteArray
	_send("POST", "/track/batch", headers, payload,
		_on_batch_response.bind(batch_size, _queue_generation))

## One queued event as it goes on the wire: name, data and timestamp, plus
## the `origin` of the session it was queued under when that is not the
## current session (copied verbatim, never rebuilt).
func _wire_event(e: Dictionary) -> Dictionary:
	var out := {"event": e["event"], "data": e.get("data", {}), "timestamp": e["timestamp"]}
	var origin = e.get("_origin")
	if origin is Dictionary and not origin.is_empty() and str(origin.get("session", "")) != str(_session_origin.get("session", "")):
		out["origin"] = origin
	return out

## The headers for a body, signed when the session gave a signing secret:
## HMAC-SHA256 over "v1:" + timestamp + ":" + the uncompressed body.
func _signed_headers(headers: Array, body: String) -> Array:
	if _signing_secret.is_empty():
		return headers
	var t := _unix_now() + _clock_offset
	var out := headers.duplicate()
	out.append("X-Ravensight-Timestamp: %d" % t)
	out.append("X-Ravensight-Signature: v1=" + _sign(_signing_secret, t, body))
	return out

## The lowercase hex HMAC-SHA256 of "v1:<t>:<body>", keyed with the secret's
## UTF-8 bytes (the secret is used as text, never decoded).
func _sign(secret: String, t: int, body: String) -> String:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret.to_utf8_buffer(), ("v1:%d:" % t + body).to_utf8_buffer()).hex_encode()

## The body as sent: gzip compressed, with Content-Encoding appended to
## `headers`, when it is at least GZIP_MIN_BYTES before compression and
## `compress` is true; otherwise the text unchanged. A signature is always
## over the uncompressed text.
func _encode_body(body: String, headers: Array, compress: bool) -> Variant:
	var bytes := body.to_utf8_buffer()
	if not compress or bytes.size() < GZIP_MIN_BYTES:
		return body
	headers.append("Content-Encoding: gzip")
	return bytes.compress(FileAccess.COMPRESSION_GZIP)

func _on_batch_response(code: int, headers: PackedStringArray, body: PackedByteArray, batch_size: int, generation: int) -> void:
	# The queue this batch was taken from has been discarded since it went
	# out (see _clear_queue()). Its events are gone, so slicing batch_size
	# off the front now would drop events queued afterwards; the flag was
	# already released by the clear.
	if generation != _queue_generation:
		return
	_flush_in_progress = false
	_inflight_size = 0
	var parsed = _parse_json(body)
	var error := str(parsed.get("error", "")) if parsed is Dictionary else ""
	if code != 413 and code != 415:
		_send_plain = false

	if code >= 200 and code < 300:
		_drop_front(batch_size)
		_backoff_seconds = DEFAULT_RETRY_SECONDS
		_stop_retry()
		_split_batch_size = 0
		_reauth_attempts = 0
		_transient_reason = ""
		_update_reason()
		events_flushed.emit(batch_size)
		if not pending_events.is_empty():
			_flush_pending(_quitting)
	elif code == 401:
		# The session expired, was revoked or a signature was refused. Queued
		# events stay; a fresh session (and secret) is opened once, then a
		# second 401 in a row waits for the backoff.
		session_token = ""
		session_expires_at = 0
		_signing_secret = ""
		_reauth_attempts += 1
		if _reauth_attempts <= MAX_REAUTH_ATTEMPTS:
			push_warning("Ravensight: session refused (%s), opening a new one" % (error if not error.is_empty() else "http_401"))
			_start_session(_quitting)
		else:
			flush_failed.emit(error if not error.is_empty() else "http_401")
			_schedule_retry()
	elif code == 403 and error == "tracking_disabled":
		_on_server_tracking_disabled()
		return
	elif code == 403 and _is_fatal_playtest_error(error):
		_on_playtest_refused(error)
		return
	elif code == 403:
		flush_failed.emit("invalid_key")
		_refuse_key()
	elif code == 429 or (code == 503 and _extract_retry_after(headers) >= 0.0):
		var reason := error if not error.is_empty() else "rate_limited"
		push_warning("Ravensight: track/batch rate-limited (%s)" % reason)
		_transient_reason = "rate_limited"
		_update_reason()
		flush_failed.emit(reason)
		_schedule_retry(_extract_retry_after(headers))
	elif code == 400 or code == 413 or code == 415:
		_on_batch_refused(code, error, parsed, batch_size)
		_flush_pending(_quitting)
	else:
		var reason2 := error if not error.is_empty() else ("offline" if code == 0 else "http_%d" % code)
		push_warning("Ravensight: batch flush failed (%s), will retry" % reason2)
		if code == 0:
			_transient_reason = "offline"
			_update_reason()
		flush_failed.emit(reason2)
		_schedule_retry()

	# Quitting: this answer is what the quit was waiting for. Keep going only
	# while the queue is still draining (more batches, a split, or a session
	# refresh); a failure is not retried. The quit deadline bounds the wait.
	if _quitting:
		var still_sending := _flush_in_progress or _session_request_pending
		if not still_sending:
			_finish_quit()

## A 400, 413 or 415 for a batch of `batch_size` events at the queue's front:
## - a 400 naming an event by `index`: that event is dropped, the rest sent;
## - 400 batch_too_large or a 413: the batch is halved, and one event that
##   is still too large is dropped;
## - a 415 (or a 413 for one compressed event): sent once more uncompressed,
##   then dropped;
## - any other 400: the request's events are dropped (one event or many;
##   only batch_too_large and 413 halve a batch).
## Every dropped event is logged once and counted as dropped_refused.
func _on_batch_refused(code: int, error: String, parsed: Variant, batch_size: int) -> void:
	var reason := error if not error.is_empty() else "http_%d" % code
	var index = parsed.get("index") if parsed is Dictionary else null
	if code == 400 and (index is int or index is float) and int(index) >= 0 and int(index) < batch_size:
		_remove_queued(int(index))
		_persist_queue()
		_count_refused(1, reason)
		_split_batch_size = 0
		return
	if code == 415 or (code == 413 and batch_size <= 1):
		# A 413 for one event that went uncompressed is never retried as is.
		if not _send_plain and (code == 415 or _last_batch_compressed):
			_send_plain = true
			return
		_send_plain = false
		_drop_front(batch_size)
		_count_refused(batch_size, reason)
		return
	var halves := code == 413 or error == "batch_too_large"
	if halves and batch_size > 1:
		_split_batch_size = maxi(1, batch_size / 2)
		push_warning("Ravensight: batch refused (%s), splitting to %d" % [reason, _split_batch_size])
		return
	_drop_front(batch_size)
	_count_refused(batch_size, reason)

func _count_refused(count: int, reason: String) -> void:
	_delivery_stats["dropped_refused"] += count
	_log_once("dropped_400", "Ravensight: dropped events the server refused (%s)" % reason, false)
	flush_failed.emit(reason)

## --- Public API: feedback (POST /api/v1/feedback) --------------------------------

## Submit free-form player feedback. `category` is optional and one of
## FEEDBACK_CATEGORIES; `rating` is optional, 0 to omit it or a whole number
## from 1 to 5. Anything else fails at once on feedback_failed
## ("invalid_category" or "invalid_rating") and nothing is sent.
func submit_feedback(message: String, category: String = "", rating: int = 0) -> void:
	if not _is_active():
		feedback_failed.emit("disabled")
		return
	if message.is_empty():
		push_warning("Ravensight: feedback message is empty")
		feedback_failed.emit("empty_message")
		return
	if not category.is_empty() and not FEEDBACK_CATEGORIES.has(category):
		push_warning("Ravensight: feedback category '%s' is not one of bug, suggestion, complaint, praise, playtest, other" % category)
		feedback_failed.emit("invalid_category")
		return
	if rating != 0 and (rating < 1 or rating > 5):
		push_warning("Ravensight: feedback rating must be 1 to 5, or 0 to omit it")
		feedback_failed.emit("invalid_rating")
		return
	if not _is_session_valid():
		push_warning("Ravensight: no valid session yet, cannot submit feedback")
		feedback_failed.emit("no_session")
		_start_session()
		return

	var payload := {"message": message}
	if not category.is_empty():
		payload["category"] = category
	if rating != 0:
		payload["rating"] = rating
	_send("POST", "/feedback", _session_headers(), JSON.stringify(payload), _on_feedback_response)

func _on_feedback_response(code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var error := _extract_error(body, "")
	if code == 201:
		feedback_submitted.emit()
		return
	push_warning("Ravensight: feedback submission failed (HTTP %d)" % code)
	feedback_failed.emit(error if not error.is_empty() else ("offline" if code == 0 else "http_%d" % code))
	if code == 403 and error == "tracking_disabled":
		_on_server_tracking_disabled()
	elif code == 403 and _is_fatal_playtest_error(error):
		_on_playtest_refused(error)
	elif code == 403:
		_refuse_key()
	elif code == 401:
		# The session expired; the next send opens a new one.
		session_token = ""
		session_expires_at = 0

## --- EXPERIMENTAL: agent suggestions (GET /api/v1/agent/suggestions) -------------
##
## This hits an AI-generated suggestions endpoint that is still evolving on
## the server side (empty array until your game has accumulated enough data
## for weekly digests). Shape may change; treat this as experimental and
## don't build critical game logic around it. While tracking is off nothing
## is requested and suggestions_received fires with an empty list.

func fetch_suggestions() -> void:
	if not _is_ready or not _is_active():
		# Deferred, so a caller that awaits the signal after calling still
		# receives it.
		call_deferred("_emit_no_suggestions")
		return
	_send("GET", "/agent/suggestions", _key_headers(), "", _on_suggestions_response)

func _emit_no_suggestions() -> void:
	suggestions_received.emit([])

func _on_suggestions_response(code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if code == 200:
		var parsed = _parse_json(body)
		if parsed is Dictionary and parsed.has("suggestions") and parsed["suggestions"] is Array:
			suggestions_received.emit(parsed["suggestions"])
		else:
			suggestions_received.emit([])
		return
	push_warning("Ravensight: fetch_suggestions failed (HTTP %d)" % code)
	suggestions_received.emit([])
	var error := _extract_error(body, "")
	if code == 403 and error == "tracking_disabled":
		_on_server_tracking_disabled()
	elif code == 403 and _is_fatal_playtest_error(error):
		_on_playtest_refused(error)
	elif code == 401 or code == 403:
		_refuse_key()

## --- Helpers ------------------------------------------------------------------

func _parse_json(body: PackedByteArray):
	var json := JSON.new()
	var err := json.parse(body.get_string_from_utf8())
	if err != OK:
		return null
	return json.data

func _extract_error(body: PackedByteArray, fallback: String) -> String:
	var parsed = _parse_json(body)
	if parsed is Dictionary and parsed.has("error"):
		return str(parsed["error"])
	return fallback

## Parses a Retry-After header (delta-seconds form) if present. Returns -1.0
## when absent so callers fall back to their own exponential backoff.
func _extract_retry_after(headers: PackedStringArray) -> float:
	for h in headers:
		if h.to_lower().begins_with("retry-after:"):
			var parts := h.split(":", true, 1)
			if parts.size() == 2:
				var val := parts[1].strip_edges()
				if val.is_valid_int():
					return float(int(val))
	return -1.0

## Logs a message the first time `key` is seen this run, at warning level
## when `warning` is true, otherwise as a plain print.
func _log_once(key: String, message: String, warning: bool) -> void:
	if _logged_once.has(key):
		return
	_logged_once[key] = true
	if warning:
		push_warning(message)
	else:
		print(message)

## --- Playtest pause hook ---------------------------------------------------------

var _playtest_control: Node = null
var _playtest_time_handler: Callable = Callable()
var _playtest_unscaled_time_stops: bool = false
var _playtest_view_provider: Callable = Callable()

## For a game with its own clock: the pause hook calls handler(scale) with
## the scale to run at (0 means paused) instead of setting Engine.time_scale,
## and the handler returns true when it applied it. Pass
## unscaled_time_stops = true when nothing driven by real time moves while
## paused. Call before the SDK's _ready() (from an earlier autoload's
## _init) for it to apply to the first playtest connection.
func set_playtest_time_handler(handler: Callable, unscaled_time_stops: bool = false) -> void:
	_playtest_time_handler = handler
	_playtest_unscaled_time_stops = unscaled_time_stops
	if _playtest_control != null:
		_playtest_control.handler = handler
		_playtest_control.unscaled_time_stops = unscaled_time_stops

## Offers the playtest runner this game's 3D view through the pause hook
## (and, in a web export, on the page: see _start_web_view3d()),
## so a playtest can spot a player stuck on geometry or fallen out of the
## world, a camera inside a wall or upside down, and moves that get nowhere.
## provider() returns null when there is no 3D view right now, or a
## Dictionary in metres with Y up:
##   {"camera": {"position": v, "forward": v, "up": v, "obstructed": bool,
##     "obstructed_by": "name"},
##    "player": {"name": "Player", "position": v, "velocity": v,
##     "grounded": bool, "against_wall": bool},
##    "world": {"min": v, "max": v}, "game_paused": bool}
## where each v is a Vector3 or an Array of three numbers; "player",
## "world" and "obstructed_by" may be left out. Anything else it returns
## counts as no view. It runs only when the runner asks, and only the runner
## that launched the game on this machine reads it; nothing is sent to
## Ravensight. Register it before the SDK's _ready() so the first hello
## offers it. An invalid Callable (Callable()) removes it. For runs through
## the playtest driver addon the addon reads the view itself; this provider
## is for runs through the pause hook.
func set_playtest_view_provider(provider: Callable) -> void:
	_playtest_view_provider = provider
	if _playtest_control != null:
		_playtest_control.set_view_provider(provider)

## The node running the pause hook, or null when this run has none.
func playtest_control_node() -> Node:
	return _playtest_control

## The three variables the playtest runner sets. Tests replace this.
const _PLAYTEST_CONTROL_NAMES := ["RAVENSIGHT_PLAYTEST_CONTROL", "RAVENSIGHT_PLAYTEST_TOKEN", "RAVENSIGHT_PLAYTEST_RUN_ID"]

## The runner's three variables: the environment, or on an Android emulator
## the launch intent's string extras of the same names, since an Android app
## has no launch environment (pause hook contract section 12).
func _playtest_control_env() -> Dictionary:
	var env := {}
	var extras := _android_launch_extras() if OS.has_feature("android") else {}
	for name in _PLAYTEST_CONTROL_NAMES:
		env[name] = str(extras.get(name, "")) if OS.has_feature("android") else OS.get_environment(name)
	return env

## The launch intent's string extras for the three names, read once at
## startup through the AndroidRuntime singleton (Godot 4.4 or later). Empty
## when there are none, or on an engine without the singleton.
func _android_launch_extras() -> Dictionary:
	var out := {}
	if not Engine.has_singleton("AndroidRuntime"):
		return out
	var runtime: Object = Engine.get_singleton("AndroidRuntime")
	var activity: Variant = runtime.call("getActivity")
	if not (activity is Object) or activity == null:
		return out
	var intent: Variant = (activity as Object).call("getIntent")
	if not (intent is Object) or intent == null:
		return out
	for name in _PLAYTEST_CONTROL_NAMES:
		var value: Variant = (intent as Object).call("getStringExtra", name)
		if value is String and not (value as String).is_empty():
			out[name] = value
	return out

## "desktop", "web", "mobile" or "test_device" (an Android emulator or the
## iOS Simulator, pause hook contract section 12).
func _playtest_platform() -> String:
	if _is_web():
		return "web"
	if not _is_mobile():
		return "desktop"
	var path := _playtest_control_script_path()
	if path.is_empty() or not ResourceLoader.exists(path):
		return "mobile"
	var control_script: Script = load(path)
	if control_script == null:
		return "mobile"
	return str(control_script.call("platform_of", "android" if OS.has_feature("android") else "ios", OS.get_model_name(), OS.get_environment("SIMULATOR_UDID")))

## The pause hook script beside the SDK's own file, wherever it was copied.
func _playtest_control_script_path() -> String:
	var script: Script = get_script()
	while script != null and script.get_base_script() != null:
		script = script.get_base_script()
	if script == null or script.resource_path.is_empty():
		return ""
	return script.resource_path.get_base_dir().path_join("RavensightPlaytestControl.gd")

func _start_playtest_control() -> void:
	if _playtest_control != null:
		return
	var path := _playtest_control_script_path()
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var control_script: Script = load(path)
	if control_script == null:
		return
	# The platform first: a phone, a web page or a switched off game never
	# reads the variables (or, on Android, the launch intent) at all.
	var platform := _playtest_platform()
	if not playtest_control or not (platform == "desktop" or platform == "test_device"):
		return
	var env := _playtest_control_env()
	if not control_script.call("should_activate", env, platform, not playtest_control):
		return
	var parsed: Dictionary = control_script.call("parse_control_string", str(env["RAVENSIGHT_PLAYTEST_CONTROL"]))
	var node: Node = control_script.new()
	node.name = "RavensightPlaytestControl"
	node.sdk_version = VERSION
	node.run_id = str(env["RAVENSIGHT_PLAYTEST_RUN_ID"])
	node.port = parsed["port"]
	node.nonce = parsed["nonce"]
	node.handler = _playtest_time_handler
	node.unscaled_time_stops = _playtest_unscaled_time_stops
	node.view_provider = _playtest_view_provider
	_playtest_control = node
	add_child(node)

## --- Playtest 3D view on a web page (contract section 10) --------------------

## A web export has no socket for the pause hook, so on a page the playtest
## runner marked as a playtest (window.__RAVENSIGHT_PLAYTEST__ is an object)
## the view from set_playtest_view_provider() is published on the page as
## window.__ravensightView3d: a function answering the encoded view (the same
## checked, rounded and 4 KB capped view the pause hook answers) or null,
## replaced each frame the view changes. Nothing is published before a
## provider is set, a player's page is never marked, and the view is never
## sent anywhere. No JavaScript is evaluated from text, so a page with a
## strict content policy works too: the global is JSON.parse bound to the
## view's text.
const _WEB_PLAYTEST_MARKER := "__RAVENSIGHT_PLAYTEST__"
const _WEB_VIEW3D_GLOBAL := "__ravensightView3d"

var _web_view_on: bool = false
var _web_view_script: Script = null
var _web_view_published: bool = false
var _web_view_sent: String = ""

func _start_web_view3d() -> void:
	if _web_view_on or not playtest_control:
		return
	var path := _playtest_control_script_path()
	if path.is_empty() or not ResourceLoader.exists(path) or not _web_page_marked():
		return
	_web_view_script = load(path)
	if _web_view_script == null:
		return
	_web_view_on = true
	# Every frame, paused or not, with or without an ingest key.
	get_tree().process_frame.connect(_publish_web_view3d)

## Once a frame on a marked page: the provider's view, published when it
## changed. A provider cleared after one was published answers null.
func _publish_web_view3d() -> void:
	if not _web_view_on:
		return
	if not _playtest_view_provider.is_valid() and not _web_view_published:
		return
	var text := _web_view3d_text()
	if _web_view_published and text == _web_view_sent:
		return
	if _web_publish_view3d(text):
		_web_view_published = true
		_web_view_sent = text

## The text the page global answers now: the encoded view as JSON, or "".
func _web_view3d_text() -> String:
	if _web_view_script == null or not _playtest_view_provider.is_valid():
		return ""
	return str(_web_view_script.call("web_view_text", _playtest_view_provider))

## Whether this page is a marked playtest. Replaced in tests.
func _web_page_marked() -> bool:
	if not _is_web() or not Engine.has_singleton("JavaScriptBridge"):
		return false
	return Engine.get_singleton("JavaScriptBridge").get_interface(_WEB_PLAYTEST_MARKER) is JavaScriptObject

## Sets window.__ravensightView3d (not enumerable) to JSON.parse bound to the
## text ("" answers null). Replaced in tests.
func _web_publish_view3d(text: String) -> bool:
	if not Engine.has_singleton("JavaScriptBridge"):
		return false
	var bridge = Engine.get_singleton("JavaScriptBridge")
	var json = bridge.get_interface("JSON")
	var object = bridge.get_interface("Object")
	var window = bridge.get_interface("window")
	if json == null or object == null or window == null:
		return false
	# A JavaScriptObject's own methods are called by name; call() would look on the Godot side.
	var answer = json.parse.bind(json, "null" if text.is_empty() else text)
	var descriptor = bridge.create_object("Object")
	descriptor.value = answer
	descriptor.configurable = true
	object.defineProperty(window, _WEB_VIEW3D_GLOBAL, descriptor)
	return true
