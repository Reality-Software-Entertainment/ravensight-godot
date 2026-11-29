## Optional Player Reports transport. Add as a child of the Ravensight autoload.
## The publishable SDK session is used; no dashboard or storage secret belongs here.
extends Node

signal report_submitted(report_id: String)
signal report_failed(reason: String)

@export var sdk_path: NodePath = NodePath("..")
signal _transport_response(response: Array)
var _bound_session := ""
var _bound_device := ""
var _bound_endpoint := ""
var _busy: bool = false
var _retry_payload: Dictionary = {}
var _retry_image: PackedByteArray = PackedByteArray()
var _submission_id: String = ""
## Why the last report failed, set before every report_failed signal and
## cleared when a report attempt starts or succeeds. Read it, do not set it.
## "invalid_upload": the upload address was refused, nothing was sent.
## "upload_failed": the upload was answered with anything but a 2xx (a
## redirect included). "report_session_changed", "no_session",
## "report_failed", "invalid_response", "report_canceled": as named. Empty
## for a refused screenshot, a report still processing, or a report that
## may already be saved.
var last_failure_code: String = ""

func _sdk() -> Node:
	return get_node_or_null(sdk_path)

## Longest a report waits for the SDK to open or refresh its session.
const SESSION_WAIT_SECONDS: float = 10.0

func _allowed() -> bool:
	var sdk: Node = _sdk()
	return sdk != null and sdk._is_active()

## True once the SDK holds an unexpired session. An expired or missing one is
## refreshed through the SDK's own session start (the same path track_event()
## uses), then waited on for up to SESSION_WAIT_SECONDS, so an expired token
## is never sent.
func _ensure_session() -> bool:
	var sdk: Node = _sdk()
	if sdk == null or not sdk._is_active():
		return false
	if sdk._is_session_valid():
		return true
	sdk._start_session()
	var waited := 0.0
	while waited < SESSION_WAIT_SECONDS:
		await get_tree().create_timer(0.5).timeout
		waited += 0.5
		if not sdk._is_active():
			return false
		if sdk._is_session_valid():
			return true
	return false

func _scope_ok() -> bool:
	var sdk := _sdk()
	return _allowed() and sdk.session_token == _bound_session and sdk.device_id == _bound_device and sdk.api_base() == _bound_endpoint

func _wire(method: String, path: String, headers: Array, body: Variant) -> Array:
	_sdk()._send(method, path, headers, body, func(code: int, response_headers: PackedStringArray, response_body: PackedByteArray) -> void:
		_transport_response.emit([code, response_headers, response_body]))
	return await _transport_response

func _request(method: HTTPClient.Method, path: String, data: Dictionary = {}) -> Dictionary:
	if not _scope_ok():
		return {"error": "Report session changed or tracking disabled. No new submission was made.", "code": "report_session_changed"}
	var method_name := "GET" if method == HTTPClient.METHOD_GET else ("DELETE" if method == HTTPClient.METHOD_DELETE else "POST")
	var response: Array = await _wire(method_name, "/reports" + path, _sdk()._session_headers(), JSON.stringify(data))
	if not _scope_ok():
		return {"error": "Report session changed or tracking disabled.", "code": "report_session_changed"}
	var parsed = JSON.parse_string(response[2].get_string_from_utf8())
	if not parsed is Dictionary:
		return {"error": "The report server could not be reached.", "code": "report_failed"}
	if response[0] < 200 or response[0] >= 300:
		return {"error": parsed.get("error", "Could not submit report."), "code": "report_failed"}
	return parsed

## Upload host check, version 1. The screenshot form is posted only to an
## address that passes upload_url_allowed(), checked before any connection is
## opened; a refused address sends nothing. The request never follows a
## redirect (see _new_http_request() in Ravensight.gd).
const UPLOAD_URL_MAX_LENGTH := 8192
const UPLOAD_HOSTS := ["files.ravensight.io"]
## The storage hosts the API signs for today, kept until our own files host is
## switched on; see the platform's files domain plan. Each is the lower-case
## hex SHA-256 of the host name in lower case.
const LEGACY_UPLOAD_HOST_SHA256 := [
	"122a74a5f5c4b2117d5164b9ee95b65acdcf84a07cd7f61f9c7866e77dce5d3b",
	"06c38eaa529f42579c9f1c736ab9dedcb576ed537a927fc107ba49db7ba6e5b6",
	"d6659f726f4a58691c4004f477056bc8ea49bbc3a2e5215b7fea69cb0224a649",
]

## True when `url` may receive a screenshot upload: 1 to 8192 printable ASCII
## characters with no "@", backslash or "#", starting with exactly "https://", and a
## host (up to the first "/" or the end) of only letters, digits, "." and "-"
## that, in lower case, is one of `allowed_hosts` or whose SHA-256 is one of
## `legacy_sha256`. Pure, so it is tested without the network.
static func upload_url_allowed(url: Variant, allowed_hosts: Array = UPLOAD_HOSTS, legacy_sha256: Array = LEGACY_UPLOAD_HOST_SHA256) -> bool:
	if not url is String:
		return false
	var text: String = url
	if text.length() < 1 or text.length() > UPLOAD_URL_MAX_LENGTH:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		if c < 0x21 or c > 0x7E or c == 0x40 or c == 0x5C or c == 0x23:
			return false
	if not text.begins_with("https://"):
		return false
	var rest := text.substr(8)
	var slash := rest.find("/")
	var host := rest if slash < 0 else rest.substr(0, slash)
	if host.is_empty():
		return false
	for i in host.length():
		var c := host.unicode_at(i)
		var letter := (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A)
		if not (letter or (c >= 0x30 and c <= 0x39) or c == 0x2E or c == 0x2D):
			return false
	var lower := host.to_lower()
	if allowed_hosts.has(lower):
		return true
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(lower.to_ascii_buffer())
	return legacy_sha256.has(hashing.finish().hex_encode())

## The failure code of one upload, or "" when it was accepted.
func _upload(form: Dictionary, bytes: PackedByteArray) -> String:
	if not _scope_ok():
		return "report_session_changed"
	if not upload_url_allowed(form.get("url")):
		return "invalid_upload"
	if not form.get("fields") is Dictionary:
		return "upload_failed"
	var boundary := "ravensight" + Crypto.new().generate_random_bytes(12).hex_encode()
	var body := PackedByteArray()
	for field in form.fields:
		if not field is String or not form.fields[field] is String or field.contains("\r") or field.contains("\n") or field.contains('"'):
			return "upload_failed"
		body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % [boundary, field, form.fields[field]]).to_utf8_buffer())
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"screenshot\"\r\nContent-Type: application/octet-stream\r\n\r\n" % boundary).to_utf8_buffer())
	body.append_array(bytes)
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var response: Array = await _wire("POST", form.url, ["Content-Type: multipart/form-data; boundary=" + boundary], body)
	if not _scope_ok():
		return "report_session_changed"
	return "" if response[0] >= 200 and response[0] < 300 else "upload_failed"

## No image analysis runs here. The image must already contain any desired redactions.
## Context is developer-selected scalar data; never pass secrets, arbitrary logs or chat.
func submit_report(message: String, screenshot: Image = null, options: Dictionary = {}) -> void:
	if _busy:
		return
	_bound_session = ""
	_retry_payload = {"clientId": Crypto.new().generate_random_bytes(16).hex_encode(), "message": message,
		"category": options.get("category", "other"), "level": options.get("level", ""),
		"context": options.get("context", {}), "capturedAt": options.get("capturedAt", int(Time.get_unix_time_from_system())), "source": options.get("source", "player"),
		"expected": options.get("expected", ""), "steps": options.get("steps", ""), "frequency": options.get("frequency", "")}
	_retry_image = PackedByteArray()
	_submission_id = ""
	last_failure_code = ""
	if screenshot != null and screenshot.is_empty():
		report_failed.emit("Screenshot is empty. No report was sent.")
		_retry_payload = {}
		return
	if screenshot != null:
		var image := screenshot.duplicate()
		image.convert(Image.FORMAT_RGB8)
		var scale := minf(1.0, 1600.0 / maxf(image.get_width(), image.get_height()))
		image.resize(maxi(1, int(image.get_width() * scale)), maxi(1, int(image.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
		_retry_image = image.save_jpg_to_buffer(0.78)
		if _retry_image.size() > 1000000:
			image.resize(maxi(1, image.get_width() / 2), maxi(1, image.get_height() / 2))
			_retry_image = image.save_jpg_to_buffer(0.65)
		if _retry_image.is_empty() or _retry_image.size() > 1000000:
			_retry_payload = {}
			report_failed.emit("Screenshot is too large. Send text only.")
			return
	if not _retry_image.is_empty():
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(_retry_image)
		_retry_payload.merge({"image": true, "bytes": _retry_image.size(), "sha256": hashing.finish().hex_encode()})
	await retry_report()

## Same ID and payload are retained across retries. Never automatically create another paid upload.
func retry_report() -> void:
	if _busy or _retry_payload.is_empty():
		return
	_busy = true
	last_failure_code = ""
	if _bound_session.is_empty():
		if not await _ensure_session():
			_finish_error("No session available.", "no_session")
			return
		_bound_session = _sdk().session_token
		_bound_device = _sdk().device_id
		_bound_endpoint = _sdk().api_base()
	var result: Dictionary = await _request(HTTPClient.METHOD_POST, "", _retry_payload)
	if result.has("error"):
		_finish_error(result.error, result.get("code", ""))
		return
	if not result.get("id") is String or not result.get("status") is String:
		_finish_error("Invalid report response.", "invalid_response")
		return
	_submission_id = result.id
	if result.status == "pending":
		var form: Dictionary = await _request(HTTPClient.METHOD_POST, "/" + _submission_id + "/upload")
		if form.has("error"):
			_finish_error(form.error, form.get("code", ""))
			return
		var upload_code := await _upload(form, _retry_image)
		if not upload_code.is_empty():
			_finish_error("Screenshot upload failed. Retry or send text only.", upload_code)
			return
		result = await _request(HTTPClient.METHOD_POST, "/" + _submission_id + "/finalize")
	for attempt in range(35):
		if result.has("error") or result.get("status") == "canceled":
			_finish_error(result.get("error", "Screenshot could not be saved. Send text only."), result.get("code", "report_canceled"))
			return
		if result.get("status") == "complete":
			_busy = false
			last_failure_code = ""
			_retry_payload = {}
			_retry_image = PackedByteArray()
			report_submitted.emit(str(result.get("reportId", "")))
			return
		await get_tree().create_timer(2.0).timeout
		result = await _request(HTTPClient.METHOD_GET, "/" + _submission_id)
	_finish_error("Report is still processing. Retry to check its status.")

func _finish_error(reason: String, code: String = "") -> void:
	_busy = false
	last_failure_code = code
	report_failed.emit(reason)

## Cancel an incomplete upload before making the text-only submission, avoiding duplicate reports.
func send_text_only() -> void:
	if _busy or _retry_payload.is_empty():
		return
	if not _submission_id.is_empty():
		var result: Dictionary = await _request(HTTPClient.METHOD_DELETE, "/" + _submission_id)
		if result.has("error"):
			_finish_error(result.error, result.get("code", ""))
			return
		if not result.get("canceled", false):
			var state: Dictionary = await _request(HTTPClient.METHOD_GET, "/" + _submission_id)
			if state.get("status") == "canceled":
				var text_data := _retry_payload.duplicate(true)
				await submit_report(text_data.message, null, text_data)
				return
			_finish_error(result.get("error", "Report may already be saved. Retry to check its status."))
			return
	var data := _retry_payload.duplicate(true)
	await submit_report(data.message, null, data)

func discard_local() -> void:
	if not _busy:
		_retry_payload = {}
		_retry_image = PackedByteArray()
