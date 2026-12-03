## The playtest pause hook: lets a Ravensight playtest freeze this game's
## clock between the playtester's decisions.
##
## Ravensight.gd starts it on its own, and only when the playtest runner
## launched the game with RAVENSIGHT_PLAYTEST_CONTROL, RAVENSIGHT_PLAYTEST_TOKEN
## and RAVENSIGHT_PLAYTEST_RUN_ID set, on a desktop platform or a test device
## (an Android emulator, where they come as the launch intent's extras, or the
## iOS Simulator). A player's build never has those variables, so it never
## opens a socket and never pauses; a real phone never starts it at all.
##
## The game connects to the runner on 127.0.0.1 only. Each side proves it
## holds the per launch secret by answering the other's random challenge with
## an HMAC; the secret itself is never sent, and the game obeys nothing until
## the runner has proved it. The runner can then pause (Engine.time_scale = 0), slow down
## (0 < scale <= 1), run an exact stretch of game time, and resume. A pause
## always ends: after its timeout without word from the runner, the game
## resumes by itself, and it resumes at once if the runner goes away.
## Nothing here sends analytics or talks to the Ravensight API.
##
## Contract: docs/playtest/PAUSE_HOOK_CONTRACT.md in the Ravensight platform
## repository, vectors in tests/pause-hook-vectors.json.
extends Node

const PROTOCOL := 1
const MAX_LINE_BYTES := 65536
const CONNECT_ATTEMPTS := 40
const CONNECT_INTERVAL_MS := 250
const CAPABILITIES := ["pause", "resume", "time_scale", "advance", "state"]

## Set by Ravensight.gd before the node enters the tree.
var sdk_version: String = ""
var run_id: String = ""
var port: int = 0
var nonce: String = ""
## A game's own clock handler: func(scale: float) -> bool, 0 means paused.
var handler: Callable = Callable()
## True when the game said nothing driven by real time moves while paused.
var unscaled_time_stops: bool = false
## A game's 3D view provider (contract section 9): func() -> Dictionary or
## null. Read when the hello is sent and on each state request that asks.
var view_provider: Callable = Callable()

var core: Core = null
var _peer: StreamPeerTCP = null
var _attempts: int = 0
var _next_attempt_ms: int = 0
var _hello_sent: bool = false
var _authed: bool = false
var _game_challenge: String = ""
var _dead: bool = false
var _buffer: PackedByteArray = PackedByteArray()
var _queue: Array = []
var _last_real_us: int = 0
var _applied_scale: float = 1.0
var _initial_scale: float = 1.0

## Parses RAVENSIGHT_PLAYTEST_CONTROL. Returns {port, nonce}, or {} when the
## value is anything but tcp://127.0.0.1:<port>/<64 lower case hex>.
static func parse_control_string(value: String) -> Dictionary:
	var re := RegEx.new()
	re.compile("^tcp://127\\.0\\.0\\.1:([1-9][0-9]{0,4})/([0-9a-f]{64})\\z")
	var m := re.search(value)
	if m == null:
		return {}
	var p := int(m.get_string(1))
	if p < 1 or p > 65535:
		return {}
	return {"port": p, "nonce": m.get_string(2)}

## True for exactly 64 lower case hex characters (a nonce, challenge or proof).
static func is_hex64(value: Variant) -> bool:
	if not (value is String) or value.length() != 64:
		return false
	for i in 64:
		var c: int = value.unicode_at(i)
		if not ((c >= 48 and c <= 57) or (c >= 97 and c <= 102)):
			return false
	return true

## proof(label, challenge): HMAC-SHA256 keyed with the nonce's 32 bytes over
## "label|challenge", as lower case hex.
static func proof(key_hex: String, label: String, challenge: String) -> String:
	var ctx := HMACContext.new()
	ctx.start(HashingContext.HASH_SHA256, key_hex.hex_decode())
	ctx.update((label + "|" + challenge).to_utf8_buffer())
	return ctx.finish().hex_encode()

## Constant time comparison of two well formed hex strings.
static func same_hex(a: Variant, b: Variant) -> bool:
	if not is_hex64(a) or not is_hex64(b):
		return false
	var left: PackedByteArray = (a as String).to_ascii_buffer()
	var right: PackedByteArray = (b as String).to_ascii_buffer()
	if left.size() != right.size():
		return false
	var diff := 0
	for i in left.size():
		diff |= left[i] ^ right[i]
	return diff == 0

## 32 bytes from the engine's cryptographic generator, as hex.
static func new_challenge() -> String:
	return Crypto.new().generate_random_bytes(32).hex_encode()

## Step 3 of the handshake: the game's check of the runner's answer to its
## hello. Returns the game_proof to send, or "" to close and resume.
static func verify_runner_answer(message: Variant, key_hex: String, game_challenge: String) -> String:
	if not (message is Dictionary) or message.get("jsonrpc") != "2.0":
		return ""
	if Core.int_or_null(message.get("id")) != 0 or message.has("method"):
		return ""
	var result: Variant = message.get("result")
	if not (result is Dictionary) or Core.int_or_null(result.get("protocol")) != PROTOCOL:
		return ""
	if not same_hex(result.get("runner_proof"), proof(key_hex, "runner", game_challenge)):
		return ""
	var runner_challenge: Variant = result.get("runner_challenge")
	if not is_hex64(runner_challenge) or runner_challenge == game_challenge:
		return ""
	return proof(key_hex, "game", runner_challenge)

## The hello's pause_mode, unscaled_time and capabilities (the vectors'
## hello_modes). Godot always has an engine clock; the other arguments keep
## the rule whole: "none" (no engine clock, no handler) says unknown and
## lists nothing, whatever the game declared. With a view provider,
## "view3d" follows "state" (vectors view3d.hello), never in a "none" hello.
static func hello_mode(engine_clock: bool, hooked: bool, stops: bool, view: bool = false) -> Dictionary:
	var caps: Array = CAPABILITIES.duplicate()
	if view:
		caps.append("view3d")
	if hooked:
		return {"pause_mode": "callback", "unscaled_time": "stops" if stops else "keeps_running", "capabilities": caps}
	if engine_clock:
		return {"pause_mode": "engine", "unscaled_time": "keeps_running", "capabilities": caps}
	return {"pause_mode": "none", "unscaled_time": "unknown", "capabilities": []}

## The model names Android emulator system images report (contract section 12).
const ANDROID_EMULATOR_MODELS := ["sdk_gphone", "sdk_phone", "gphone", "google_sdk", "emulator", "Android SDK built for"]

## Which platform a build is on: "desktop", "web", "mobile" (a real phone or
## tablet) or "test_device" (an Android emulator or the iOS Simulator), from
## what the device itself reports (contract section 12). `os_name` is
## "android", "ios", "web" or anything else for a desktop.
static func platform_of(os_name: String, model: String, simulator_udid: String) -> String:
	if os_name == "android":
		for prefix in ANDROID_EMULATOR_MODELS:
			if model.begins_with(prefix):
				return "test_device"
		return "mobile"
	if os_name == "ios":
		return "mobile" if simulator_udid.strip_edges().is_empty() else "test_device"
	if os_name == "web":
		return "web"
	return "desktop"

## Whether the channel may start: all three variables, a valid control
## string, a desktop platform or a test device (an emulator or simulator on
## the developer's machine, never a phone), and the game has not switched it
## off.
static func should_activate(env: Dictionary, platform: String, switched_off: bool) -> bool:
	if switched_off or not (platform == "desktop" or platform == "test_device"):
		return false
	if str(env.get("RAVENSIGHT_PLAYTEST_TOKEN", "")).is_empty() or str(env.get("RAVENSIGHT_PLAYTEST_RUN_ID", "")).is_empty():
		return false
	return not parse_control_string(str(env.get("RAVENSIGHT_PLAYTEST_CONTROL", ""))).is_empty()

func _ready() -> void:
	# Runs while the tree is paused and while Engine.time_scale is 0.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_initial_scale = Engine.time_scale if Engine.time_scale > 0.0 else 1.0
	_applied_scale = _initial_scale
	core = Core.new(_initial_scale, _apply_scale)
	core.view_provider = view_provider
	_last_real_us = Time.get_ticks_usec()

func _process(delta: float) -> void:
	if _dead:
		return
	var now_us := Time.get_ticks_usec()
	var real_ms := float(now_us - _last_real_us) / 1000.0
	_last_real_us = now_us
	if not _pump():
		return
	# Engine mode: delta is already scaled by Engine.time_scale. With the
	# game's own handler the core works the game time out from its scale.
	if handler.is_valid():
		core.frame(real_ms)
	else:
		core.frame(real_ms, delta * 1000.0)
	_flush()

## Applies a scale to the engine, or hands it to the game's handler.
func _apply_scale(scale: float) -> bool:
	if is_equal_approx(scale, _applied_scale):
		return true
	if handler.is_valid():
		var ok: Variant = handler.call(scale)
		if not (ok is bool and ok):
			# The game's own scale is now unknown (a watchdog resume moves on
			# without it), so the next change always reaches the handler.
			_applied_scale = -1.0
			return false
	else:
		Engine.time_scale = scale
	_applied_scale = scale
	return true

## Connects, says hello, reads lines. False once the channel is closed.
func _pump() -> bool:
	if _peer == null:
		if Time.get_ticks_msec() < _next_attempt_ms:
			return true
		if _attempts >= CONNECT_ATTEMPTS:
			_close()
			return false
		_attempts += 1
		_next_attempt_ms = Time.get_ticks_msec() + CONNECT_INTERVAL_MS
		_peer = StreamPeerTCP.new()
		if _peer.connect_to_host("127.0.0.1", port) != OK:
			_peer = null
		return true
	_peer.poll()
	var status := _peer.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTING:
		return true
	if status != StreamPeerTCP.STATUS_CONNECTED:
		if _hello_sent:
			# Connected once and lost it: never again in this process.
			_close()
			return false
		_peer = null
		return true
	if not _hello_sent:
		_hello_sent = true
		# A fresh challenge per connection; the nonce itself is never sent.
		_game_challenge = new_challenge()
		_send(_hello())
	var available := _peer.get_available_bytes()
	if available > 0:
		var got := _peer.get_data(available)
		if got[0] != OK:
			_close()
			return false
		_buffer.append_array(got[1])
	while true:
		var end := _buffer.find(10)
		if end == -1:
			if _buffer.size() > MAX_LINE_BYTES:
				_close()
				return false
			break
		if end > MAX_LINE_BYTES:
			_close()
			return false
		var line := _buffer.slice(0, end).get_string_from_utf8()
		_buffer = _buffer.slice(end + 1)
		var json := JSON.new()
		if json.parse(line) != OK or not (json.data is Dictionary):
			_close()
			return false
		var message: Dictionary = json.data
		if not _authed:
			# Step 3: the runner must prove the nonce before anything is obeyed.
			var game_proof := verify_runner_answer(message, nonce, _game_challenge)
			if game_proof.is_empty():
				_close()
				return false
			_send({"jsonrpc": "2.0", "method": "hello_proof", "params": {"game_proof": game_proof}})
			_authed = true
			continue
		_queue.append(message)
	return true

## Answers queued requests in order; an advance holds the queue until done.
func _flush() -> void:
	for message in core.take():
		_send(message)
	while _authed and not core.busy() and not _queue.is_empty():
		var answer: Variant = core.handle(_queue.pop_front())
		if answer != null:
			_send(answer)

func _hello() -> Dictionary:
	var info := Engine.get_version_info()
	var mode := hello_mode(true, handler.is_valid(), unscaled_time_stops, view_provider.is_valid())
	return {"jsonrpc": "2.0", "id": 0, "method": "hello", "params": {
		"protocol": PROTOCOL,
		"game_challenge": _game_challenge,
		"run_id": run_id,
		"sdk": "godot",
		"sdk_version": sdk_version,
		"engine": "Godot %s.%s.%s" % [info.get("major", 0), info.get("minor", 0), info.get("patch", 0)],
		"capabilities": mode["capabilities"],
		"pause_mode": mode["pause_mode"],
		"unscaled_time": mode["unscaled_time"],
		"clock_ms": core.clock_ms,
		"frame": core.frames,
	}}

func _send(message: Dictionary) -> void:
	if _peer == null or _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	var bytes := (JSON.stringify(message) + "\n").to_utf8_buffer()
	if _peer.put_data(bytes) != OK:
		_close()

## Ends the channel for good and gives the game its own clock back.
func _close() -> void:
	if _dead:
		return
	_dead = true
	if core != null:
		core.disconnect_runner()
	if _peer != null:
		_peer.disconnect_from_host()
		_peer = null
	set_process(false)

func _exit_tree() -> void:
	_close()

## Sets or clears (an invalid Callable) the game's 3D view provider.
func set_view_provider(provider: Callable) -> void:
	view_provider = provider
	if core != null:
		core.view_provider = provider

## Whether the channel is connected and authenticated. Tests and diagnostics.
func is_connected_to_runner() -> bool:
	return _authed and not _dead


## The engine neutral core: the same rules as every other SDK, checked against
## the shared vectors. `apply` is called with the scale the game should run at
## (0 paused) whenever it changes, and returns false to refuse it.
class Core:
	const TIMEOUT_DEFAULT := 30000
	const TIMEOUT_MIN := 1000
	const TIMEOUT_MAX := 300000
	const ADVANCE_MIN := 1
	const ADVANCE_MAX := 10000
	const GUARD_EXTRA := 5000.0

	var paused: bool = false
	var scale: float = 1.0
	var initial_scale: float = 1.0
	var clock_ms: float = 0.0
	var frames: int = 0
	var real_now: float = 0.0
	var watchdog_at: float = -1.0
	var timeout_ms: int = TIMEOUT_DEFAULT
	var advance: Dictionary = {}
	var out: Array = []
	var apply: Callable
	## The game's 3D view provider, or an invalid Callable for none.
	var view_provider: Callable = Callable()

	func _init(start_scale: float = 1.0, apply_scale: Callable = Callable()) -> void:
		scale = start_scale
		initial_scale = start_scale
		apply = apply_scale

	## JSON numbers arrive as floats: an integral number is an int, anything
	## else (a fraction, a string, null) is null.
	static func int_or_null(value: Variant) -> Variant:
		if value is int:
			return value
		if value is float and is_finite(value) and value == floor(value):
			return int(value)
		return null

	func engine_scale() -> float:
		return 0.0 if paused else scale

	func state() -> Dictionary:
		return {"paused": paused, "scale": scale, "clock_ms": clock_ms, "frame": frames}

	func busy() -> bool:
		return not advance.is_empty()

	func take() -> Array:
		var taken := out
		out = []
		return taken

	func _error(id: Variant, code: int, message: String) -> Dictionary:
		return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}

	func _ok(id: int) -> Dictionary:
		return {"jsonrpc": "2.0", "id": id, "result": state()}

	func _arm(t: int) -> void:
		timeout_ms = t
		watchdog_at = real_now + t

	## Moves to (new_paused, new_scale) if the engine accepts it.
	func _move(new_paused: bool, new_scale: float) -> bool:
		var target := 0.0 if new_paused else new_scale
		if apply.is_valid() and not is_equal_approx(target, engine_scale()):
			if not apply.call(target):
				return false
		paused = new_paused
		scale = new_scale
		return true

	## The timeout_ms param as an int, or an error answer.
	func _timeout(params: Dictionary, id: int) -> Variant:
		if not params.has("timeout_ms"):
			return TIMEOUT_DEFAULT
		var t: Variant = int_or_null(params["timeout_ms"])
		if t == null or t < TIMEOUT_MIN or t > TIMEOUT_MAX:
			return _error(id, -32602, "timeout_ms out of range")
		return t

	## Handles one request. Returns the answer, or null when it is deferred
	## (advance answers from frame() once the game time has run).
	func handle(request: Variant) -> Variant:
		if not (request is Dictionary):
			return _error(null, -32600, "invalid request")
		var id: Variant = int_or_null(request.get("id"))
		if id == null or not (request.get("method") is String):
			return _error(request.get("id"), -32600, "invalid request")
		if request.has("params") and not (request["params"] is Dictionary):
			return _error(id, -32602, "params must be an object")
		var params: Dictionary = request.get("params", {})
		match String(request["method"]):
			"pause":
				var t: Variant = _timeout(params, id)
				if t is Dictionary:
					return t
				if not _move(true, scale):
					return _error(id, -32000, "the game refused to pause")
				_arm(t)
				return _ok(id)
			"resume":
				if not _move(false, scale):
					return _error(id, -32000, "the game refused to resume")
				watchdog_at = -1.0
				return _ok(id)
			"time_scale":
				var s: Variant = params.get("scale")
				if not (s is float or s is int) or not is_finite(float(s)) or float(s) <= 0.0 or float(s) > 1.0:
					return _error(id, -32602, "scale must be above 0 and at most 1")
				if not _move(paused, float(s)):
					return _error(id, -32000, "the game refused the scale")
				return _ok(id)
			"advance":
				var ms: Variant = int_or_null(params.get("ms"))
				if ms == null or ms < ADVANCE_MIN or ms > ADVANCE_MAX:
					return _error(id, -32602, "ms out of range")
				var t: Variant = _timeout(params, id)
				if t is Dictionary:
					return t
				if not _move(false, scale):
					return _error(id, -32000, "the game refused to run")
				watchdog_at = -1.0
				advance = {"id": id, "ms": ms, "timeout": t, "start_clock": clock_ms, "start_real": real_now, "guard": float(ms) / scale + GUARD_EXTRA}
				return null
			"state":
				var wants_view: Variant = params.get("view3d", false)
				if params.has("view3d") and not (wants_view is bool):
					return _error(id, -32602, "view3d must be true or false")
				if paused and watchdog_at >= 0.0:
					_arm(timeout_ms)
				var result := state()
				# The 3D view: only with a provider; one that fails answers null.
				if wants_view and view_provider.is_valid():
					result["view3d"] = View3d.answer(view_provider)
				return {"jsonrpc": "2.0", "id": id, "result": result}
			_:
				return _error(id, -32601, "unknown method")

	func _finish_advance(cut_short: bool) -> void:
		var done := advance
		advance = {}
		_move(true, scale)
		_arm(done["timeout"])
		var result := state()
		result["advanced_ms"] = clock_ms - float(done["start_clock"])
		if cut_short:
			result["cut_short"] = true
		out.append({"jsonrpc": "2.0", "id": done["id"], "result": result})

	## One engine frame: real milliseconds, and the game milliseconds the
	## engine ran (worked out from the scale when not given).
	func frame(real_ms: float, scaled_ms: float = -1.0) -> void:
		real_now += real_ms
		frames += 1
		clock_ms += scaled_ms if scaled_ms >= 0.0 else (0.0 if paused else real_ms * scale)
		if not advance.is_empty():
			if clock_ms - float(advance["start_clock"]) >= float(advance["ms"]):
				_finish_advance(false)
			elif real_now - float(advance["start_real"]) >= float(advance["guard"]):
				_finish_advance(true)
		elif paused and watchdog_at >= 0.0 and real_now >= watchdog_at:
			var refused := _force_resume(scale)
			watchdog_at = -1.0
			out.append({"jsonrpc": "2.0", "method": "auto_resumed", "params": {"reason": "timeout", "clock_ms": clock_ms, "handler_refused": refused}})

	## Ends a pause whatever the game answers (contract section 4, rules 1
	## and 2): the handler is asked once, and the state runs at new_scale
	## even when it refuses. Returns true when it refused or failed.
	func _force_resume(new_scale: float) -> bool:
		var refused := not _move(false, new_scale)
		paused = false
		scale = new_scale
		return refused

	## The runner is gone: the game's own clock comes back, whatever it was told.
	func disconnect_runner() -> void:
		advance = {}
		watchdog_at = -1.0
		_force_resume(initial_scale)


## The 3D view on a web page (contract section 10, vectors web): the text
## the page global answers, the encoded view as JSON, or "" for no view.
static func web_view_text(provider: Callable) -> String:
	var view: Variant = View3d.answer(provider)
	return "" if view == null else JSON.stringify(view)

## Whether a page's playtest marker marks it: a JavaScript object (as JSON,
## a Dictionary or an Array). The page itself is asked the same in
## Ravensight.gd; this is the rule the vectors check.
static func web_is_marker(value: Variant) -> bool:
	return value is Dictionary or value is Array


## The 3D view for a playtest (contract section 9, "What an SDK sends";
## vectors view3d.encode). A view is a Dictionary with the wire's keys:
## camera {position, forward, up, obstructed, obstructed_by}, player {name,
## position, velocity, grounded, against_wall} or absent, world {min, max} or
## absent, game_paused. Vectors are Vector3 or Arrays of three numbers, in
## metres with Y up. Nothing here leaves the machine but the runner's socket.
class View3d:
	const MAX_BYTES := 4096
	const MAX_NAME_CHARS := 64
	const MAX_ABS := 1000000.0
	const MIN_DIRECTION := 0.000001
	const DECIMALS := 3

	var bad: bool = false

	## Rounded to 3 decimals, half away from zero, never -0.
	static func round3(value: float) -> float:
		var r: float = signf(value) * floorf(absf(value) * 1000.0 + 0.5) / 1000.0
		return 0.0 if r == 0.0 else r

	## No control characters (below U+0020, and U+007F), at most 64 code points.
	static func clean_name(value: Variant) -> String:
		if not (value is String or value is StringName):
			return ""
		var text := String(value)
		var out := ""
		var count := 0
		for i in text.length():
			var c := text.unicode_at(i)
			if c < 0x20 or c == 0x7f:
				continue
			if count >= MAX_NAME_CHARS:
				break
			out += String.chr(c)
			count += 1
		return out

	## Three finite numbers within the cap, rounded; marks the view bad otherwise.
	func _numbers(value: Variant) -> Array:
		var raw: Array = []
		if value is Vector3 or value is Vector3i:
			raw = [float(value.x), float(value.y), float(value.z)]
		elif value is Array and value.size() == 3:
			for n in value:
				if not (n is float or n is int):
					bad = true
					return [0.0, 0.0, 0.0]
				raw.append(float(n))
		else:
			bad = true
			return [0.0, 0.0, 0.0]
		for n in raw:
			if not is_finite(n) or absf(n) > MAX_ABS:
				bad = true
				return [0.0, 0.0, 0.0]
		return raw

	func _vector(value: Variant) -> Array:
		var v := _numbers(value)
		return [round3(v[0]), round3(v[1]), round3(v[2])]

	func _unit(value: Variant) -> Array:
		var v := _numbers(value)
		if bad:
			return [0.0, 0.0, 0.0]
		var length := sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
		if not is_finite(length) or length < MIN_DIRECTION:
			bad = true
			return [0.0, 0.0, 0.0]
		return [round3(v[0] / length), round3(v[1] / length), round3(v[2] / length)]

	## The view3d Dictionary to answer, or null when there is no view to send.
	static func encode(raw: Variant) -> Variant:
		if not (raw is Dictionary) or not (raw.get("camera") is Dictionary):
			return null
		var check := View3d.new()
		var c: Dictionary = raw["camera"]
		var obstructed: bool = c.get("obstructed") is bool and c["obstructed"]
		var camera := {"position": check._vector(c.get("position")), "forward": check._unit(c.get("forward")), "up": check._unit(c.get("up")), "obstructed": obstructed}
		if obstructed:
			var by := clean_name(c.get("obstructed_by"))
			if not by.is_empty():
				camera["obstructed_by"] = by
		var out := {"camera": camera}
		if raw.get("player") is Dictionary:
			var p: Dictionary = raw["player"]
			var name := clean_name(p.get("name"))
			out["player"] = {
				"name": name if not name.is_empty() else "player",
				"position": check._vector(p.get("position")),
				"velocity": check._vector(p.get("velocity")),
				"grounded": p.get("grounded") is bool and p["grounded"],
				"against_wall": p.get("against_wall") is bool and p["against_wall"],
			}
		if raw.get("world") is Dictionary:
			var lo := check._vector(raw["world"].get("min"))
			var hi := check._vector(raw["world"].get("max"))
			if lo[0] <= hi[0] and lo[1] <= hi[1] and lo[2] <= hi[2]:
				out["world"] = {"min": lo, "max": hi}
		out["game_paused"] = raw.get("game_paused") is bool and raw["game_paused"]
		if check.bad:
			return null
		if JSON.stringify(out).to_utf8_buffer().size() > MAX_BYTES:
			return null
		return out

	## Calls the provider for a state request: its encoded view, or null when
	## it gives null, something that is not a Dictionary, or an invalid
	## Callable (GDScript has no exceptions; a script error in the provider
	## returns null to here and so answers null too).
	static func answer(provider: Callable) -> Variant:
		if not provider.is_valid():
			return null
		return encode(provider.call())
