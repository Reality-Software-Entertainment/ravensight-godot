# Pause hook tests, run headless from the repository root:
#
#   godot --headless --script tests/playtest_control.gd
#
# The engine neutral core against the shared vectors
# (tests/pause-hook-vectors.json, a copy of the platform's), the activation
# rules through Ravensight.gd, and a live loopback session in which this
# script plays the runner against the real node and Engine.time_scale.
extends SceneTree

const PC := preload("res://RavensightPlaytestControl.gd")
const FakeSdk := preload("res://tests/fake_control_sdk.gd")
const NONCE := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

var _failures: Array = []
var _checks: int = 0
var _current: String = ""
var vectors: Dictionary = {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	vectors = JSON.parse_string(FileAccess.get_file_as_string("res://tests/pause-hook-vectors.json"))
	for t in ["test_control_strings", "test_activation", "test_requests", "test_sessions", "test_hello_modes", "test_refused_handler", "test_sdk_starts_only_with_variables", "test_live_session", "test_live_refusing_handler", "test_runner_garbage_closes_and_resumes", "test_handshake_vectors", "test_wrong_handshake_answer_closes", "test_view3d_limits", "test_view3d_encode", "test_view3d_requests", "test_view3d_hello", "test_view3d_failing_provider_rearms", "test_view3d_sdk_api", "test_view3d_live", "test_web_view3d_publish", "test_web_view3d_sdk", "test_test_device_platform", "test_test_device_activation", "test_sdk_starts_on_a_test_device"]:
		_current = t
		Engine.time_scale = 1.0
		await call(t)
	Engine.time_scale = 1.0
	if _failures.is_empty():
		print("PASS: %d checks" % _checks)
		quit(0)
	else:
		for f in _failures:
			print("FAIL: " + f)
		print("%d checks failed" % _failures.size())
		quit(1)

func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append("%s: %s" % [_current, what])

func same(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) < 0.001
	return a == b

func subset(actual: Dictionary, expected: Dictionary, label: String) -> void:
	for k in expected:
		check(actual.has(k) and same(actual[k], expected[k]), "%s: %s is %s, want %s" % [label, k, actual.get(k), expected[k]])

func test_control_strings() -> void:
	for v in vectors["control_strings"]:
		var parsed: Dictionary = PC.parse_control_string(v["value"])
		if v["valid"]:
			check(parsed.get("port") == int(v["port"]) and parsed.get("nonce") == v["nonce"], "valid " + v["value"])
		else:
			check(parsed.is_empty(), "invalid " + JSON.stringify(v["value"]))

func test_activation() -> void:
	for v in vectors["activation"]:
		check(PC.should_activate(v["env"], v["platform"], v["switched_off"]) == v["active"], v["name"])

func test_requests() -> void:
	for v in vectors["requests"]:
		var core: PC.Core = PC.Core.new()
		if v["start"] == "paused":
			core.handle({"jsonrpc": "2.0", "id": 1, "method": "pause"})
		var answer: Variant = core.handle(v["request"])
		var expect: Dictionary = v["expect"]
		if expect.has("error"):
			check(answer is Dictionary and answer.has("error") and int(answer["error"]["code"]) == int(expect["error"]), v["name"] + " error code")
			subset(core.state(), expect["after"], v["name"])
		else:
			check(answer is Dictionary and answer.has("result"), v["name"] + " result")
			if answer is Dictionary and answer.has("result"):
				subset(answer["result"], expect["result"], v["name"])

func test_sessions() -> void:
	for session in vectors["sessions"]:
		# A session with "handler": true runs with a recording game handler
		# that accepts until a handler_refuses step says otherwise.
		var rec := {"refuses": false, "last": null}
		var recorder := func(s: float) -> bool:
			rec["last"] = s
			return not rec["refuses"]
		var core: PC.Core = PC.Core.new(1.0, recorder) if session.get("handler", false) else PC.Core.new()
		var held: Array = []
		for step in session["steps"]:
			var label: String = session["name"] + ": " + JSON.stringify(step)
			if step.has("handler_refuses"):
				rec["refuses"] = step["handler_refuses"]
			elif step.has("expect_handler_scale"):
				check(rec["last"] != null and same(rec["last"], step["expect_handler_scale"]), "%s (handler last asked %s)" % [label, rec["last"]])
			elif step.has("frame"):
				core.frame(float(step["frame"]["real_ms"]), float(step["frame"].get("scaled_ms", -1.0)))
				held.append_array(core.take())
			elif step.has("request"):
				var answer: Variant = core.handle(step["request"])
				if step["expect"] is String:
					check(answer == null, label)
				elif step["expect"].has("error"):
					check(answer is Dictionary and answer.has("error") and int(answer["error"]["code"]) == int(step["expect"]["error"]), label)
				else:
					check(answer is Dictionary and answer.has("result"), label)
					if answer is Dictionary and answer.has("result"):
						subset(answer["result"], step["expect"]["result"], label)
			elif step.has("expect_state"):
				subset(core.state(), step["expect_state"], label)
			elif step.has("expect_no_answer"):
				check(held.is_empty(), label)
			elif step.has("expect_answer"):
				var found: Variant = null
				for m in held:
					if m.has("id") and same(m["id"], step["expect_answer"]["id"]):
						found = m
				check(found != null, label)
				if found != null:
					subset(found["result"], step["expect_answer"]["result"], label)
					held.erase(found)
			elif step.has("expect_notification"):
				var note: Variant = null
				for m in held:
					if m.get("method") == step["expect_notification"]["method"]:
						note = m
				check(note != null, label)
				if note != null:
					subset(note["params"], step["expect_notification"]["params"], label)
					held.erase(note)
			elif step.has("disconnect"):
				core.disconnect_runner()
			elif step.has("expect_engine_scale"):
				check(same(core.engine_scale(), step["expect_engine_scale"]), label)
			else:
				check(false, "unknown step " + label)

func test_hello_modes() -> void:
	var rows := 0
	for c in vectors["hello_modes"]["cases"]:
		if not c["engine_clock"]:
			continue
		rows += 1
		var got: Dictionary = PC.hello_mode(true, c["handler"], c["unscaled_time_stops"])
		var want: Dictionary = c["expect"]
		check(got["pause_mode"] == want["pause_mode"] and got["unscaled_time"] == want["unscaled_time"] and got["capabilities"] == want["capabilities"], "%s: %s" % [c["name"], got])
	check(rows == 3, "three engine clock rows")

func test_refused_handler() -> void:
	var core: PC.Core = PC.Core.new(1.0, func(_s: float) -> bool: return false)
	var answer: Dictionary = core.handle({"jsonrpc": "2.0", "id": 1, "method": "pause"})
	check(int(answer["error"]["code"]) == -32000, "a refusing handler answers -32000")
	check(core.paused == false, "and nothing changed")

func _sdk(env: Dictionary, platform: String = "desktop", switched_on: bool = true) -> Node:
	var sdk: Node = FakeSdk.new()
	sdk.fake_env = env
	sdk.fake_platform = platform
	sdk.playtest_control = switched_on
	root.add_child(sdk)
	return sdk

func test_sdk_starts_only_with_variables() -> void:
	var good := {"RAVENSIGHT_PLAYTEST_CONTROL": "tcp://127.0.0.1:9/" + NONCE, "RAVENSIGHT_PLAYTEST_TOKEN": "pt_x", "RAVENSIGHT_PLAYTEST_RUN_ID": "run_1"}
	var sdk := _sdk(good)
	var node: Node = sdk.playtest_control_node()
	check(node != null and node.port == 9 and node.nonce == NONCE and node.run_id == "run_1", "starts with all three variables")
	sdk.queue_free()
	for c in [[{}, "desktop", true, "no variables (a player's build)"], [good, "web", true, "web"], [good, "mobile", true, "mobile"], [good, "desktop", false, "switched off"]]:
		var other := _sdk(c[0], c[1], c[2])
		check(other.playtest_control_node() == null, "inert: " + c[3])
		other.queue_free()
	await process_frame
	check(Engine.time_scale == 1.0, "nothing touched the clock")

## Reads one line from the runner side, waiting at most `ms` real time.
func _read_line(peer: StreamPeerTCP, buf: Array, ms: int = 3000) -> Variant:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		peer.poll()
		var n := peer.get_available_bytes()
		if n > 0:
			buf[0] = (buf[0] as PackedByteArray) + (peer.get_data(n)[1] as PackedByteArray)
		var b: PackedByteArray = buf[0]
		var end := b.find(10)
		if end != -1:
			buf[0] = b.slice(end + 1)
			return JSON.parse_string(b.slice(0, end).get_string_from_utf8())
		await process_frame
	return null

func _write(peer: StreamPeerTCP, message: Variant) -> void:
	peer.put_data((JSON.stringify(message) + "\n").to_utf8_buffer())

func _wait_ms(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame

## A runner listening on loopback and a control node connected to it.
func _connect(view_provider: Callable = Callable()) -> Array:
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var node: Node = PC.new()
	node.view_provider = view_provider
	node.port = server.get_local_port()
	node.nonce = NONCE
	node.run_id = "run_live"
	node.sdk_version = "test"
	root.add_child(node)
	var until := Time.get_ticks_msec() + 3000
	while not server.is_connection_available() and Time.get_ticks_msec() < until:
		await process_frame
	var peer: StreamPeerTCP = server.take_connection() if server.is_connection_available() else null
	return [server, node, peer]

## Plays the runner's side of the handshake (steps 2 and 4).
func _prove(peer: StreamPeerTCP, buf: Array, hello: Variant) -> void:
	var gc: String = hello["params"]["game_challenge"]
	var rc := PC.new_challenge()
	_write(peer, {"jsonrpc": "2.0", "id": 0, "result": {"protocol": 1, "runner_proof": PC.proof(NONCE, "runner", gc), "runner_challenge": rc}})
	var step3: Variant = await _read_line(peer, buf)
	check(step3 is Dictionary and step3.get("method") == "hello_proof" and PC.same_hex(step3["params"]["game_proof"], PC.proof(NONCE, "game", rc)), "the game proves the nonce for the runner's challenge")

func test_live_session() -> void:
	var made: Array = await _connect()
	var node: Node = made[1]
	var peer: StreamPeerTCP = made[2]
	check(peer != null, "the game connected to the runner")
	if peer == null:
		return
	var buf := [PackedByteArray()]
	var hello: Variant = await _read_line(peer, buf)
	check(hello is Dictionary and hello["method"] == "hello" and int(hello["id"]) == 0, "hello first")
	var p: Dictionary = hello["params"]
	check(not p.has("nonce") and not JSON.stringify(hello).contains(NONCE), "the hello never carries the nonce")
	check(PC.is_hex64(p["game_challenge"]) and p["run_id"] == "run_live" and int(p["protocol"]) == 1 and p["sdk"] == "godot", "hello carries a challenge, the run id and the protocol")
	check(p["pause_mode"] == "engine" and p["unscaled_time"] == "keeps_running" and "advance" in p["capabilities"], "hello says engine defaults")
	await _prove(peer, buf, hello)
	check(node.is_connected_to_runner(), "authenticated after both proofs")
	_write(peer, {"jsonrpc": "2.0", "id": 1, "method": "pause"})
	var a1: Variant = await _read_line(peer, buf)
	check(a1 is Dictionary and int(a1["id"]) == 1 and a1["result"]["paused"] == true, "pause answered")
	check(Engine.time_scale == 0.0, "pause sets Engine.time_scale to 0")
	var frozen: float = a1["result"]["clock_ms"]
	await _wait_ms(150)
	_write(peer, {"jsonrpc": "2.0", "id": 2, "method": "state"})
	var a2: Variant = await _read_line(peer, buf)
	check(same(a2["result"]["clock_ms"], frozen), "the game clock stood still for 150 ms")
	_write(peer, {"jsonrpc": "2.0", "id": 3, "method": "advance", "params": {"ms": 100}})
	var a3: Variant = await _read_line(peer, buf)
	check(a3 is Dictionary and int(a3["id"]) == 3 and a3["result"]["paused"] == true and float(a3["result"]["advanced_ms"]) >= 100.0 and not a3["result"].has("cut_short"), "advance ran 100 ms of game time, then paused: %s" % [a3])
	check(Engine.time_scale == 0.0, "paused again after advance")
	_write(peer, {"jsonrpc": "2.0", "id": 4, "method": "time_scale", "params": {"scale": 0.5}})
	_write(peer, {"jsonrpc": "2.0", "id": 5, "method": "resume"})
	var a4: Variant = await _read_line(peer, buf)
	var a5: Variant = await _read_line(peer, buf)
	check(int(a4["id"]) == 4 and int(a5["id"]) == 5 and a5["result"]["paused"] == false, "answers in order")
	check(is_equal_approx(Engine.time_scale, 0.5), "resume runs at the slow motion scale")
	_write(peer, {"jsonrpc": "2.0", "id": 6, "method": "time_scale", "params": {"scale": 2}})
	var a6: Variant = await _read_line(peer, buf)
	check(int(a6["error"]["code"]) == -32602 and is_equal_approx(Engine.time_scale, 0.5), "a scale above 1 is refused")
	_write(peer, {"jsonrpc": "2.0", "id": 7, "method": "pause", "params": {"timeout_ms": 1000}})
	await _read_line(peer, buf)
	var note: Variant = await _read_line(peer, buf, 3000)
	check(note is Dictionary and note.get("method") == "auto_resumed", "a forgotten pause resumes by itself")
	check(is_equal_approx(Engine.time_scale, 0.5), "at the running scale")
	_write(peer, {"jsonrpc": "2.0", "id": 8, "method": "pause"})
	await _read_line(peer, buf)
	check(Engine.time_scale == 0.0, "paused before the runner goes away")
	peer.disconnect_from_host()
	await _wait_ms(200)
	check(Engine.time_scale == 1.0, "losing the runner gives the game its own clock back")
	check(not node.is_connected_to_runner(), "and the channel is closed for good")
	node.queue_free()
	made[0].stop()

## A game handler that refuses to resume: the watchdog still ends the pause,
## says handler_refused, and the next pause asks the handler again.
func test_live_refusing_handler() -> void:
	var asked: Array = []
	var rec := {"refuse": false}
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var node: Node = PC.new()
	node.port = server.get_local_port()
	node.nonce = NONCE
	node.run_id = "run_live"
	node.sdk_version = "test"
	node.handler = func(s: float) -> bool:
		asked.append(s)
		return not rec["refuse"]
	root.add_child(node)
	var until := Time.get_ticks_msec() + 3000
	while not server.is_connection_available() and Time.get_ticks_msec() < until:
		await process_frame
	var peer: StreamPeerTCP = server.take_connection() if server.is_connection_available() else null
	check(peer != null, "the game connected")
	if peer == null:
		return
	var buf := [PackedByteArray()]
	var hello: Variant = await _read_line(peer, buf)
	check(hello["params"]["pause_mode"] == "callback", "a handler says callback")
	await _prove(peer, buf, hello)
	_write(peer, {"jsonrpc": "2.0", "id": 1, "method": "pause", "params": {"timeout_ms": 1000}})
	var a1: Variant = await _read_line(peer, buf)
	check(a1["result"]["paused"] == true and asked == [0.0] and Engine.time_scale == 1.0, "the handler paused, the engine scale untouched")
	rec["refuse"] = true
	var note: Variant = await _read_line(peer, buf, 3000)
	check(note is Dictionary and note.get("method") == "auto_resumed" and note["params"]["handler_refused"] == true, "the watchdog resumes and says the handler refused: %s" % [note])
	check(asked == [0.0, 1.0], "the handler was asked once for the running scale: %s" % [asked])
	_write(peer, {"jsonrpc": "2.0", "id": 2, "method": "state"})
	var a2: Variant = await _read_line(peer, buf)
	check(a2["result"]["paused"] == false and same(a2["result"]["scale"], 1.0) and node.core.engine_scale() == 1.0, "the state runs again")
	rec["refuse"] = false
	_write(peer, {"jsonrpc": "2.0", "id": 3, "method": "pause"})
	var a3: Variant = await _read_line(peer, buf)
	check(a3["result"]["paused"] == true and asked.back() == 0.0 and asked.size() == 3, "the next pause asks the handler again: %s" % [asked])
	peer.disconnect_from_host()
	await _wait_ms(200)
	check(asked.back() == 1.0 and not node.is_connected_to_runner(), "losing the runner asks the handler for the running scale")
	node.queue_free()
	server.stop()

func test_runner_garbage_closes_and_resumes() -> void:
	var made: Array = await _connect()
	var node: Node = made[1]
	var peer: StreamPeerTCP = made[2]
	var buf := [PackedByteArray()]
	var h: Variant = await _read_line(peer, buf)
	await _prove(peer, buf, h)
	_write(peer, {"jsonrpc": "2.0", "id": 1, "method": "pause"})
	await _read_line(peer, buf)
	check(Engine.time_scale == 0.0, "paused")
	peer.put_data("{not json\n".to_utf8_buffer())
	await _wait_ms(200)
	check(Engine.time_scale == 1.0 and not node.is_connected_to_runner(), "garbage from the runner closes the channel and resumes")
	node.queue_free()
	made[0].stop()

func test_handshake_vectors() -> void:
	for v in vectors["handshake"]["proofs"]:
		check(PC.proof(v["nonce"], v["label"], v["challenge"]) == v["proof"], "proof %s %s" % [v["label"], v["challenge"]])
	var g: Dictionary = vectors["handshake"]["game"]
	check(PC.verify_runner_answer(g["accept"]["answer"], g["nonce"], g["game_challenge"]) == g["accept"]["game_proof"], "the valid answer is accepted with the right game proof")
	for v in g["rejects"]:
		check(PC.verify_runner_answer(JSON.parse_string(v["line"]), g["nonce"], g["game_challenge"]) == "", "refused: " + v["name"])
	check(not PC.same_hex("é".repeat(64), "a".repeat(64)) and not PC.same_hex("A".repeat(64), "A".repeat(64)), "same_hex checks the shape first")
	check(PC.new_challenge() != PC.new_challenge() and PC.is_hex64(PC.new_challenge()), "challenges are fresh 64 hex")

## Every refused step 2 answer from the vectors, sent live: the game closes,
## never pauses, and obeys nothing that follows.
func test_wrong_handshake_answer_closes() -> void:
	var answers: Array = []
	for v in vectors["handshake"]["game"]["rejects"]:
		answers.append(v["line"] + "\n")
	answers.append_array(["ÿþ\n", "{\"jsonrpc\":\"2.0\",\"id\":0,\"result\":{\"ok\":true,\"protocol\":1}}\n"])
	for answer in answers:
		var made: Array = await _connect()
		var node: Node = made[1]
		var peer: StreamPeerTCP = made[2]
		var buf := [PackedByteArray()]
		var hello: Variant = await _read_line(peer, buf)
		# A replay of the game's own challenge back as the runner's.
		var line: String = answer
		peer.put_data(line.to_utf8_buffer())
		peer.put_data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"pause\"}\n".to_utf8_buffer())
		await _wait_ms(150)
		check(not node.is_connected_to_runner() and Engine.time_scale == 1.0, "a refused answer closes without pausing: " + line.strip_edges().left(80))
		node.queue_free()
		made[0].stop()
	# Live: a proof bound to the game's challenge, but the runner reuses that challenge as its own.
	var m2: Array = await _connect()
	var b2 := [PackedByteArray()]
	var h2: Variant = await _read_line(m2[2], b2)
	var gc: String = h2["params"]["game_challenge"]
	_write(m2[2], {"jsonrpc": "2.0", "id": 0, "result": {"protocol": 1, "runner_proof": PC.proof(NONCE, "runner", gc), "runner_challenge": gc}})
	_write(m2[2], {"jsonrpc": "2.0", "id": 1, "method": "pause"})
	await _wait_ms(150)
	check(not m2[1].is_connected_to_runner() and Engine.time_scale == 1.0, "a replayed challenge is refused live")
	m2[1].queue_free()
	m2[0].stop()
	# Live: a runner with the wrong nonce.
	var m3: Array = await _connect()
	var b3 := [PackedByteArray()]
	var h3: Variant = await _read_line(m3[2], b3)
	_write(m3[2], {"jsonrpc": "2.0", "id": 0, "result": {"protocol": 1, "runner_proof": PC.proof("f".repeat(64), "runner", h3["params"]["game_challenge"]), "runner_challenge": PC.new_challenge()}})
	await _wait_ms(150)
	check(not m3[1].is_connected_to_runner() and Engine.time_scale == 1.0, "a runner without the nonce is refused live")
	m3[1].queue_free()
	m3[0].stop()

# --- The 3D view (contract section 9, vectors view3d) -------------------------

## A vectors view with "NaN", "Infinity" and "-Infinity" strings as numbers.
func _numbers_in(value: Variant) -> Variant:
	if value is String:
		match value:
			"NaN":
				return NAN
			"Infinity":
				return INF
			"-Infinity":
				return -INF
		return value
	if value is Array:
		var out: Array = []
		for v in value:
			out.append(_numbers_in(v))
		return out
	if value is Dictionary:
		var out := {}
		for k in value:
			out[k] = _numbers_in(value[k])
		return out
	return value

## Exact key sets, numbers within 0.001 (never NaN), null for null.
func _deep_same(a: Variant, b: Variant) -> bool:
	if b == null:
		return a == null
	if b is bool:
		return a is bool and a == b
	if b is float or b is int:
		return (a is float or a is int) and is_finite(float(a)) and absf(float(a) - float(b)) <= 0.001 + 1e-9
	if b is String:
		return a is String and a == b
	if b is Array:
		if not (a is Array) or a.size() != b.size():
			return false
		for i in b.size():
			if not _deep_same(a[i], b[i]):
				return false
		return true
	if b is Dictionary:
		if not (a is Dictionary) or a.size() != b.size():
			return false
		for k in b:
			if not a.has(k) or not _deep_same(a[k], b[k]):
				return false
		return true
	return false

func test_view3d_limits() -> void:
	var l: Dictionary = vectors["view3d"]["limits"]
	check(int(l["max_bytes"]) == PC.View3d.MAX_BYTES, "max_bytes")
	check(int(l["max_name_chars"]) == PC.View3d.MAX_NAME_CHARS, "max_name_chars")
	check(float(l["max_abs"]) == PC.View3d.MAX_ABS, "max_abs")
	check(float(l["min_direction_length"]) == PC.View3d.MIN_DIRECTION, "min_direction_length")
	check(int(l["decimals"]) == PC.View3d.DECIMALS, "decimals")
	check(PC.View3d.round3(-0.0004) == 0.0 and 1.0 / PC.View3d.round3(-0.0004) > 0.0, "never -0")
	check(PC.View3d.round3(0.0005) == 0.001 and PC.View3d.round3(-0.0005) == -0.001, "half away from zero")

func test_view3d_encode() -> void:
	var rows := 0
	for v in vectors["view3d"]["encode"]:
		rows += 1
		var got: Variant = PC.View3d.encode(_numbers_in(v.get("view")))
		check(_deep_same(got, v["expect"]), "%s: %s" % [v["name"], JSON.stringify(got)])
	check(rows == 21, "21 encode rows")
	# Vector3 is accepted wherever a three number Array is.
	var typed := {"camera": {"position": Vector3(0, 1.7, 4), "forward": Vector3(0, 0, -2), "up": Vector3.UP, "obstructed": false}, "game_paused": false}
	check(_deep_same(PC.View3d.encode(typed), {"camera": {"position": [0, 1.7, 4], "forward": [0, 0, -1], "up": [0, 1, 0], "obstructed": false}, "game_paused": false}), "Vector3 vectors")
	check(PC.View3d.encode({"camera": {"position": [0, "1", 0], "forward": [0, 0, -1], "up": [0, 1, 0]}}) == null, "a number given as a string is no view")
	check(PC.View3d.encode("not a view") == null and PC.View3d.encode(null) == null, "not a Dictionary is no view")
	check(PC.View3d.clean_name("\U01F600".repeat(70)).length() == 64, "names are cut to 64 code points")

## The provider a vectors request row names. GDScript has no exceptions, so
## "throws" is a provider that returns something that is not a view.
func _row_provider(row: Dictionary) -> Callable:
	match row["provider"]:
		"view":
			var view: Variant = _numbers_in(row["view"])
			return func() -> Variant: return view
		"no_view":
			return func() -> Variant: return null
		"throws":
			return func() -> Variant: return "the provider failed"
	return Callable()

func test_view3d_requests() -> void:
	var rows := 0
	for v in vectors["view3d"]["requests"]:
		rows += 1
		var core: PC.Core = PC.Core.new()
		core.view_provider = _row_provider(v)
		if v["start"] == "paused":
			core.handle({"jsonrpc": "2.0", "id": 99, "method": "pause"})
		var answer: Variant = core.handle(v["request"])
		var expect: Dictionary = v["expect"]
		if expect.has("error"):
			check(answer is Dictionary and answer.has("error") and not answer.has("result") and int(answer["error"]["code"]) == int(expect["error"]), v["name"] + " error code")
			subset(core.state(), expect["after"], v["name"])
			continue
		check(answer is Dictionary and answer.has("result"), v["name"] + " result")
		if not (answer is Dictionary and answer.has("result")):
			continue
		var result: Dictionary = answer["result"]
		subset(result, expect["result"], v["name"])
		if expect.get("no_view3d", false):
			check(not result.has("view3d"), v["name"] + ": no view3d key")
		else:
			check(result.has("view3d") and _deep_same(result["view3d"], expect["view3d"]), "%s: %s" % [v["name"], JSON.stringify(result.get("view3d"))])
		check(not JSON.stringify(answer).contains("nan") and not JSON.stringify(answer).contains("inf"), v["name"] + ": no NaN or infinity on the wire")
	check(rows == 10, "10 request rows")
	# An invalid Callable is no provider: the plain state.
	var plain: PC.Core = PC.Core.new()
	plain.view_provider = Callable()
	var a: Dictionary = plain.handle({"jsonrpc": "2.0", "id": 1, "method": "state", "params": {"view3d": true}})
	check(not a["result"].has("view3d"), "an invalid Callable answers the plain state")
	check(PC.View3d.answer(Callable()) == null, "answer() of an invalid Callable is null")

func test_view3d_hello() -> void:
	var rows := 0
	for c in vectors["view3d"]["hello"]:
		if not c["engine_clock"]:
			continue
		rows += 1
		var got: Dictionary = PC.hello_mode(true, c["handler"], false, c["view3d"])
		check(got["capabilities"] == c["expect"]["capabilities"], "%s: %s" % [c["name"], got["capabilities"]])
	check(rows == 3, "three engine clock rows")
	check(PC.hello_mode(false, false, false, true)["capabilities"] == [], "a none hello never offers the view")

func test_view3d_failing_provider_rearms() -> void:
	var core: PC.Core = PC.Core.new()
	core.view_provider = func() -> Variant: return 42
	core.handle({"jsonrpc": "2.0", "id": 1, "method": "pause", "params": {"timeout_ms": 1000}})
	core.frame(900.0, 0.0)
	var a: Dictionary = core.handle({"jsonrpc": "2.0", "id": 2, "method": "state", "params": {"view3d": true}})
	check(a["result"].has("view3d") and a["result"]["view3d"] == null, "a failing provider answers null")
	core.frame(900.0, 0.0)
	check(core.paused and core.take().is_empty(), "the state request re-armed the watchdog")
	core.frame(200.0, 0.0)
	check(not core.paused, "and the pause still ends")

func test_view3d_sdk_api() -> void:
	var good := {"RAVENSIGHT_PLAYTEST_CONTROL": "tcp://127.0.0.1:9/" + NONCE, "RAVENSIGHT_PLAYTEST_TOKEN": "pt_x", "RAVENSIGHT_PLAYTEST_RUN_ID": "run_1"}
	var sdk: Node = FakeSdk.new()
	sdk.fake_env = good
	var provider := func() -> Variant: return null
	sdk.set_playtest_view_provider(provider)
	root.add_child(sdk)
	var node: Node = sdk.playtest_control_node()
	check(node != null and node.view_provider == provider and node.core.view_provider == provider, "a provider set before _ready reaches the node and its core")
	sdk.set_playtest_view_provider(Callable())
	check(not node.view_provider.is_valid() and not node.core.view_provider.is_valid(), "an invalid Callable clears it")
	sdk.queue_free()
	await process_frame
	Engine.time_scale = 1.0

func test_view3d_live() -> void:
	var view := {"camera": {"position": Vector3(0, 1.7, 4), "forward": Vector3(0, 0, -1), "up": Vector3(0, 1, 0), "obstructed": true, "obstructed_by": "Wall_03"}, "game_paused": false}
	var made: Array = await _connect(func() -> Variant: return view)
	var node: Node = made[1]
	var peer: StreamPeerTCP = made[2]
	check(peer != null, "the game connected to the runner")
	if peer == null:
		return
	var buf := [PackedByteArray()]
	var hello: Variant = await _read_line(peer, buf)
	check(hello is Dictionary and hello["params"]["capabilities"] == ["pause", "resume", "time_scale", "advance", "state", "view3d"], "the hello offers view3d after state")
	await _prove(peer, buf, hello)
	_write(peer, {"jsonrpc": "2.0", "id": 1, "method": "state", "params": {"view3d": true}})
	var a: Variant = await _read_line(peer, buf)
	check(a is Dictionary and _deep_same(a["result"].get("view3d"), {"camera": {"position": [0, 1.7, 4], "forward": [0, 0, -1], "up": [0, 1, 0], "obstructed": true, "obstructed_by": "Wall_03"}, "game_paused": false}), "the view crosses the socket: %s" % [a])
	_write(peer, {"jsonrpc": "2.0", "id": 2, "method": "state", "params": {"view3d": "yes"}})
	var b: Variant = await _read_line(peer, buf)
	check(b is Dictionary and int(b["error"]["code"]) == -32602, "a non boolean view3d is -32602 on the wire")
	peer.disconnect_from_host()
	await _wait_ms(200)
	node.queue_free()
	made[0].stop()
	Engine.time_scale = 1.0

# --- The 3D view on a web page (contract section 10, vectors web) -------------

## A provider for a web.publish row: the view, no view, or none (GDScript
## cannot throw; a provider that fails returns null to its caller, the same
## as no view).
func _web_provider(row: Dictionary) -> Callable:
	match row["provider"]:
		"view":
			var view: Variant = _numbers_in(row["view"])
			return func() -> Variant: return view
		"no_view", "throws":
			return func() -> Variant: return null
	return Callable()

func test_web_view3d_publish() -> void:
	var w: Dictionary = vectors["web"]
	check(w["global"] == "__ravensightView3d" and w["marker"] == "__RAVENSIGHT_PLAYTEST__", "the page globals")
	for row in w["publish"]:
		var provider := _web_provider(row)
		var published: bool = row.has("marker") and PC.web_is_marker(row["marker"]) and provider.is_valid()
		check(published == row["expect"]["published"], row["name"] + ": published")
		if not published:
			continue
		var text: String = PC.web_view_text(provider)
		var answered: Variant = null if text.is_empty() else JSON.parse_string(text)
		check(_deep_same(answered, row["expect"]["view3d"]), row["name"] + ": " + text)
		check(text.to_utf8_buffer().size() <= 4096, row["name"] + ": capped")

func test_web_view3d_sdk() -> void:
	var view: Dictionary = _numbers_in(vectors["web"]["publish"][0]["view"])
	# A player's page: never marked, nothing published even with a provider.
	var player: Node = FakeSdk.new()
	player.set_playtest_view_provider(func() -> Variant: return view)
	root.add_child(player)
	await process_frame
	await process_frame
	check(player.web_published.is_empty(), "a page that is not marked gets nothing")
	player.queue_free()
	# A marked page: nothing until a provider is set, then the view when it changes.
	var sdk: Node = FakeSdk.new()
	sdk.fake_web_marked = true
	root.add_child(sdk)
	await process_frame
	await process_frame
	check(sdk.web_published.is_empty(), "no provider, no global")
	var y := [0.9]
	sdk.set_playtest_view_provider(func() -> Variant:
		var v: Dictionary = view.duplicate(true)
		v["player"]["position"] = [0, y[0], 4]
		return v)
	await process_frame
	await process_frame
	check(sdk.web_published.size() == 1, "published once while it does not change: %d" % sdk.web_published.size())
	var first: Variant = JSON.parse_string(sdk.web_published[0]) if sdk.web_published.size() > 0 else null
	check(first is Dictionary and _deep_same(first["player"]["position"], [0, 0.9, 4]), "the encoded view")
	y[0] = -42.12345
	await process_frame
	var last: Variant = JSON.parse_string(sdk.web_published[-1])
	check(last is Dictionary and _deep_same(last["player"]["position"], [0, -42.123, 4]), "a new view each frame it changes")
	sdk.set_playtest_view_provider(Callable())
	await process_frame
	check(sdk.web_published[-1] == "", "a cleared provider publishes no view")
	# Switched off: nothing at all.
	var off: Node = FakeSdk.new()
	off.playtest_control = false
	off.fake_web_marked = true
	off.set_playtest_view_provider(func() -> Variant: return view)
	root.add_child(off)
	await process_frame
	await process_frame
	check(off.web_published.is_empty(), "playtest_control = false publishes nothing")
	sdk.queue_free()
	off.queue_free()
	await process_frame

## Test devices (contract section 12, tests/pause-hook-test-device-vectors.json).
func _test_device_vectors() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://tests/pause-hook-test-device-vectors.json"))

func test_test_device_platform() -> void:
	var v: Dictionary = _test_device_vectors()
	check(PC.ANDROID_EMULATOR_MODELS == v["android_model_prefixes"], "the emulator model prefixes are the vectors'")
	for c in v["platform"]:
		check(PC.platform_of(c["os"], c["model"], c["simulator_udid"]) == c["platform"], c["name"])

func test_test_device_activation() -> void:
	for c in _test_device_vectors()["activation"]:
		check(PC.should_activate(c["env"], c["platform"], c["switched_off"]) == c["active"], c["name"])

func test_sdk_starts_on_a_test_device() -> void:
	var good := {"RAVENSIGHT_PLAYTEST_CONTROL": "tcp://127.0.0.1:9/" + NONCE, "RAVENSIGHT_PLAYTEST_TOKEN": "pt_x", "RAVENSIGHT_PLAYTEST_RUN_ID": "run_1"}
	var sdk := _sdk(good, "test_device")
	var node: Node = sdk.playtest_control_node()
	check(node != null and node.port == 9 and node.run_id == "run_1", "starts on an emulator or simulator with all three variables")
	sdk.queue_free()
	for c in [[{}, "test_device", true, "a test device with no variables"], [good, "test_device", false, "a test device, switched off"], [good, "mobile", true, "a real phone"]]:
		var other := _sdk(c[0], c[1], c[2])
		check(other.playtest_control_node() == null, "inert: " + c[3])
		other.queue_free()
	await process_frame
	check(Engine.time_scale == 1.0, "nothing touched the clock")
