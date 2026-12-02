## The playtest pause hook: lets a Ravensight playtest freeze this game's
## clock between the playtester's decisions.
##
## Ravensight.gd starts it on its own, and only when the playtest runner
## launched the game with RAVENSIGHT_PLAYTEST_CONTROL, RAVENSIGHT_PLAYTEST_TOKEN
## and RAVENSIGHT_PLAYTEST_RUN_ID set, on a desktop platform. A player's build
## never has those variables, so it never opens a socket and never pauses.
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
## lists nothing, whatever the game declared.
static func hello_mode(engine_clock: bool, hooked: bool, stops: bool) -> Dictionary:
	if hooked:
		return {"pause_mode": "callback", "unscaled_time": "stops" if stops else "keeps_running", "capabilities": CAPABILITIES.duplicate()}
	if engine_clock:
		return {"pause_mode": "engine", "unscaled_time": "keeps_running", "capabilities": CAPABILITIES.duplicate()}
	return {"pause_mode": "none", "unscaled_time": "unknown", "capabilities": []}

## Whether the channel may start: all three variables, a valid control
## string, a desktop platform, and the game has not switched it off.
static func should_activate(env: Dictionary, platform: String, switched_off: bool) -> bool:
	if switched_off or platform != "desktop":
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
	var mode := hello_mode(true, handler.is_valid(), unscaled_time_stops)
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
				if paused and watchdog_at >= 0.0:
					_arm(timeout_ms)
				return _ok(id)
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
