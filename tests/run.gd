# Behaviour tests for Ravensight.gd, run headless:
#
#   godot --headless --script tests/run.gd
#
# from the repository root. No network, no project needed: every test uses
# tests/fake_ravensight.gd, which swaps the transport, the clocks, the
# storage folder and the quit for fakes. Exits 0 when every check passes,
# 1 otherwise.
extends SceneTree

const Fake := preload("res://tests/fake_ravensight.gd")

var _failures: Array = []
var _checks: int = 0
var _current: String = ""
var _signals: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# The tree is live once the first frame starts.
	await process_frame
	var tests := [
		"test_report_screenshot_retry",
		"test_report_rejects_unsafe_storage",
		"test_upload_host_vectors",
		"test_upload_host_length_limit",
		"test_upload_host_built_in_lists",
		"test_report_refused_upload_host_sends_nothing",
		"test_report_upload_redirect_is_a_failure",
		"test_requests_never_follow_redirects",
		"test_config_cache_and_exposure",
		"test_config_scope_and_consent",
		"test_config_invalid_and_stale",
		"test_api_base_forms",
		"test_disabled_start_makes_no_requests",
		"test_set_enabled_true_starts_once",
		"test_saved_optout_makes_no_requests_across_new_client",
		"test_optout_before_ready",
		"test_pre_ready_track_with_saved_optout",
		"test_pre_ready_track_waits_for_ready",
		"test_suggestions_and_feedback_while_disabled",
		"test_settings_401_one_request_then_none",
		"test_session_401_invalid_key_keeps_queue",
		"test_session_403_tracking_disabled_stops",
		"test_settings_kill_switch_clears_queue",
		"test_429_retry_after",
		"test_503_retry_after",
		"test_settings_429_waits_retry_after",
		"test_offline_backoff",
		"test_batch_400_split",
		"test_batching_window_and_batch_of_50",
		"test_queue_cap_500_keeps_game_started",
		"test_batch_401_reopens_once_then_backs_off",
		"test_feedback_validation",
		"test_playtest_header_id_and_no_writes",
		"test_playtest_job_closed_stops",
		"test_playtest_token_without_run_id",
		"test_reset_device_id",
		"test_game_started_once",
		"test_quit_sends_one_game_exited",
		"test_quit_holds_at_most_1_5_seconds",
		"test_quit_after_offline_sends_before_quitting",
		"test_later_enable_stamps_game_started_now",
		"test_close_request_without_handle_quit_once",
		"test_mobile_background_under_timeout",
		"test_mobile_background_past_timeout",
		"test_cold_launch_marker",
		"test_cold_launch_marker_expired_or_opted_out",
		"test_desktop_focus_out_sends_nothing_new",
		"test_no_key_is_inert",
		"test_no_key_optional_is_silent",
		"test_no_key_reads_project_setting_fallback",
		"test_opt_in_before_yes_does_nothing",
		"test_opt_in_after_yes_starts_and_queues",
		"test_opt_in_revoke_keeps_device_id",
		"test_opt_in_saved_yes_starts_next_launch",
		"test_distribution_on_session_body",
		"test_batch_403_ends_run",
		"test_jitter_bounds",
		"test_retry_after_not_jittered",
		"test_rs_event_id_shape_and_resend",
		"test_rs_event_id_stable_prefix_across_launches",
		"test_event_over_8kb_dropped",
		"test_default_key_only_unchanged",
		"test_session_request_carries_sdk",
		"test_track_purchase_properties",
		"test_track_resource_properties",
		"test_track_progression_properties",
		"test_track_error_properties",
		"test_typed_extra_data_reserved_keys_win",
		"test_typed_helpers_respect_optout",
		"test_track_event_at_sets_position",
		"test_track_event_at_non_finite_sends_no_position",
		"test_track_event_at_sends_numbers_and_respects_optout",
		"test_health_off_by_default",
		"test_health_summary_percentiles",
		"test_health_reservoir_is_bounded",
		"test_health_sampled_once_per_second",
		"test_health_one_send_on_quit",
		"test_health_mobile_background_once_per_session",
		"test_health_web_page_hide",
		"test_health_no_samples_sends_nothing",
		"test_error_capture_waits_for_settings",
		"test_error_capture_needs_key_consent_and_enabled",
		"test_error_capture_server_switch",
		"test_error_capture_game_opt_out",
		"test_error_capture_unsupported_engine",
		"test_push_error_and_warning_captured",
		"test_script_error_mapping",
		"test_error_from_another_thread",
		"test_sdk_own_lines_never_captured",
		"test_error_caps_per_key_and_session",
		"test_error_token_bucket",
		"test_trail_off_by_default",
		"test_trail_when_switch_on",
		"test_trail_ring_and_caps",
		"test_error_scrub_rules",
		"test_errors_never_jump_gameplay",
		"test_batch_413_splits_like_400",
		"test_error_capture_removed_on_optout_and_kill",
		"test_manual_track_error_with_switch_off",
		"test_boot_errors_held_then_sent",
		"test_boot_errors_discarded_when_switch_off",
		"test_boot_errors_cleared_on_optout_and_kill",
		"test_boot_errors_wait_for_session_after_settings_429",
		"test_tests_never_reach_the_network",
		"test_sdk_network_errors_skipped_while_in_flight",
		"test_logger_compile_failure_tried_once",
		"test_boot_errors_dropped_on_exit",
		"test_printed_lines_never_evict_errors",
		"test_shared_scrub_vectors",
		"test_scrub_cuts_long_input_fast",
		"test_shared_scrub_timing",
		"test_event_timestamps_are_milliseconds",
		"test_cold_launch_marker_in_milliseconds",
		"test_error_rule_1_gameplay_before_captures",
		"test_error_rule_2_full_queue",
		"test_error_rule_3_trail_never_on_disk_and_optout_deletes",
		"test_error_rule_inflight_never_evicted",
		"test_queue_temp_file_never_left_behind",
		"test_fnv_queue_file_name",
		"test_queue_persisted_with_origin_and_replayed",
		"test_queue_kept_until_2xx_and_removal_saved_first",
		"test_queue_file_unreadable_or_old_version",
		"test_queue_age_and_cap",
		"test_queue_forgotten_on_optout_and_reset_kept_on_403",
		"test_400_with_index_drops_that_event",
		"test_400_batch_too_large_halves_other_400_drops",
		"test_415_resends_uncompressed_once_then_drops",
		"test_413_splits_the_batch",
		"test_gzip_from_1024_bytes",
		"test_signing_vectors",
		"test_signed_batch_uses_server_clock",
		"test_event_size_vectors",
		"test_full_queue_evicts_automatic_errors_first",
		"test_json_escapes_control_characters",
		"test_device_fields_on_session",
		"test_background_marker_replays_through_queue_with_origin",
		"test_ad_revenue_conformance",
		"test_micros_without_float_multiply",
		"test_attribution_once_per_install",
		"test_exposure_fetch_alone_tags_nothing",
		"test_exposure_first_read_tags_later_events",
		"test_exposure_new_session_starts_untagged",
		"test_exposure_stopped_experiment_untagged",
		"test_exposure_offline_event_keeps_tag",
		"test_identify_accept_vectors",
		"test_identify_salts_differ",
		"test_identify_refuse_vectors",
		"test_identify_other_values_not_text",
		"test_identify_sequence",
		"test_identify_retry_answers",
		"test_identify_404_and_invalid_hash_stop_the_launch",
		"test_identify_no_session_once",
		"test_identify_reset_device_id_keeps_it",
		"test_identify_different_account_before_salt",
		"test_identify_request_shape",
		"test_identify_never_queued",
		"test_identify_no_key_inert",
		"test_identify_opt_in_holds_until_yes",
		"test_identify_optout_deletes",
		"test_identify_late_200_after_reset",
		"test_identify_malformed_stored_ignored",
		"test_identify_review_f2_new_salt_rehashes",
		"test_identify_review_f3_enable_in_open_session",
		"test_identify_review_f4_on_disk_before_yes",
		"test_identify_review_playtest_leaves_storage",
		"test_identify_review_f7_clock_ahead",
		"test_identify_no_session_twice_until_reset",
		"test_identify_playtest_context_sends_nothing",
		"test_campaign_link_setter_sent_lowercased_once",
		"test_campaign_link_invalid_inputs",
		"test_campaign_link_failed_session_keeps_it",
		"test_campaign_link_set_while_in_flight_goes_next",
		"test_campaign_link_stale_201_still_clears",
		"test_campaign_link_consent_and_gates",
		"test_campaign_link_playtest_never_attached",
		"test_campaign_link_from_search_vectors",
		"test_campaign_link_web_reads_page_once",
		"test_campaign_link_page_search_without_eval",
		"test_campaign_link_native_never_reads_page",
		"test_positions_off_by_default",
		"test_positions_on_from_session_answer",
		"test_positions_event_name_and_data",
		"test_positions_settings_change_restarts_and_zero_stops",
		"test_positions_bad_intervals_are_off",
		"test_positions_cap_and_reset_on_new_session",
		"test_positions_need_consent",
		"test_positions_need_a_key",
		"test_positions_stop_while_inactive",
		"test_positions_stop_while_backgrounded_or_hidden",
		"test_positions_null_getter_sends_nothing",
		"test_positions_freed_getter_warns_once",
		"test_positions_bad_shape_warns_once",
		"test_positions_stop_and_exit_tree",
	]
	# RAVENSIGHT_TEST=name1,name2 runs only those tests.
	var only := OS.get_environment("RAVENSIGHT_TEST")
	if not only.is_empty():
		tests = tests.filter(func(t): return only.split(",").has(t))
	for name in tests:
		_current = name
		_clean_storage()
		_signals.clear()
		_id_sessions = 0
		_id_salt = ""
		await call(name)
		for child in root.get_children():
			if child is Fake:
				check(child.network_attempts.is_empty(), "no real network request: %s" % str(child.network_attempts))
				root.remove_child(child)
				child.free()
		_unset_playtest_env()
	_clean_storage()
	if _failures.is_empty():
		print("PASS: %d checks in %d tests" % [_checks, tests.size()])
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL: " + f)
		printerr("%d of %d checks failed" % [_failures.size(), _checks])
		quit(1)

# --- helpers ------------------------------------------------------------------

func check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures.append("%s: %s" % [_current, what])

func eq(actual: Variant, expected: Variant, what: String) -> void:
	_checks += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		_failures.append("%s: %s (expected %s, got %s)" % [_current, what, str(expected), str(actual)])

func _clean_storage() -> void:
	for folder in [Fake.TEST_STORAGE_DIR, Fake.TEST_STORAGE_DIR + "ravensight/"]:
		DirAccess.make_dir_recursive_absolute(folder)
		var dir := DirAccess.open(folder)
		for f in dir.get_files():
			dir.remove(f)

func _file(name: String) -> String:
	return Fake.TEST_STORAGE_DIR + name

func _write(name: String, text: String) -> void:
	var f := FileAccess.open(_file(name), FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _read(name: String) -> String:
	if not FileAccess.file_exists(_file(name)):
		return ""
	return FileAccess.get_file_as_string(_file(name))

func _unset_playtest_env() -> void:
	for k in ["RAVENSIGHT_PLAYTEST_TOKEN", "RAVENSIGHT_PLAYTEST_RUN_ID", "RAVENSIGHT_PLAYTEST_JOB_ID", "RAVENSIGHT_PLAYTEST_PERSONA"]:
		OS.unset_environment(k)

## A fake SDK, not yet in the tree. Signals are recorded in _signals.
func make(props: Dictionary = {}) -> Fake:
	var sdk: Fake = Fake.new()
	for k in props:
		sdk.set(k, props[k])
	for sig in ["session_ready", "session_failed", "tracking_disabled", "status_changed", "events_flushed", "flush_failed", "feedback_submitted", "feedback_failed", "suggestions_received"]:
		var s: String = sig
		sdk.connect(s, func(a = null): _signals.append([s, a]))
	return sdk

## A fake SDK added to the tree (its _ready() has run).
func start(props: Dictionary = {}) -> Fake:
	var sdk := make(props)
	root.add_child(sdk)
	return sdk

## Started, settings answered, session open, game_started delivered.
func started_with_session(props: Dictionary = {}) -> Fake:
	var sdk := start(props)
	sdk.answer_all_ok()
	return sdk

func signal_args(name: String) -> Array:
	return _signals.filter(func(s): return s[0] == name).map(func(s): return s[1])

## How many times `name` was sent in a batch.
func sent_count(sdk: Fake, name: String) -> int:
	var n := 0
	for r in sdk.requests:
		if r["path"] == "/track/batch":
			n += sdk.event_names(r).count(name)
	return n

func queued_names(sdk: Fake) -> Array:
	return sdk.pending_events.map(func(e): return e["event"])

# --- tests ------------------------------------------------------------------------

func test_api_base_forms() -> void:
	var sdk := make()
	var forms := {
		"https://api.ravensight.io": "https://api.ravensight.io/api/v1",
		"https://api.ravensight.io/": "https://api.ravensight.io/api/v1",
		"https://api.ravensight.io///": "https://api.ravensight.io/api/v1",
		"https://api.ravensight.io/api/v1": "https://api.ravensight.io/api/v1",
		"https://api.ravensight.io/api/v1/": "https://api.ravensight.io/api/v1",
		"  https://self.example.com/api/v1  ": "https://self.example.com/api/v1",
		"http://localhost:3000": "http://localhost:3000/api/v1",
		"": "https://api.ravensight.io/api/v1",
		"   ": "https://api.ravensight.io/api/v1",
	}
	for f in forms:
		sdk.api_url = f
		eq(sdk.api_base(), forms[f], "api_base for '%s'" % f)
	var fresh := make()
	eq(fresh.api_url, "https://api.ravensight.io", "default api_url is the bare host")
	eq(Fake.REQUEST_TIMEOUT_SECONDS, 15.0, "request timeout")
	eq(fresh.max_queue_size, 500, "default queue cap")
	eq(Fake.VERSION, "0.9.0", "version constant")
	var plain: Node = load("res://Ravensight.gd").new()
	eq(plain.ingest_key, "", "default ingest_key is empty")
	eq(plain.consent, "opt_out", "default consent")
	eq(plain.distribution, "", "default distribution")
	plain.free()
	sdk.free()
	fresh.free()

func test_disabled_start_makes_no_requests() -> void:
	var sdk := start({"enabled": false})
	sdk.track_event("level_start", {"level": "1"})
	sdk.flush()
	sdk.fetch_suggestions()
	sdk.submit_feedback("hi", "bug", 3)
	sdk.advance(3600.0)
	sdk.quit()
	eq(sdk.requests.size(), 0, "no request of any kind")
	eq(sdk.pending_events.size(), 0, "nothing queued")
	check(signal_args("tracking_disabled").has("init"), "tracking_disabled(init) emitted")
	eq(sdk.get_status_reason(), "disabled", "reason")
	eq(sdk.quit_codes, [0], "quit still quits")

func test_set_enabled_true_starts_once() -> void:
	var sdk := start({"enabled": false})
	sdk.set_enabled(true)
	eq(sdk.paths(), ["/settings"], "settings check runs on enable")
	eq(queued_names(sdk), ["game_started"], "game_started queued on enable")
	sdk.answer_all_ok()
	sdk.set_enabled(false)
	eq(sdk.get_status_reason(), "disabled", "reason after set_enabled(false)")
	sdk.set_enabled(true)
	sdk.answer_all_ok()
	var started := sent_count(sdk, "game_started")
	eq(started, 1, "one game_started across enable, disable, enable")
	eq(sdk.paths().count("/settings"), 1, "settings checked once")

func test_saved_optout_makes_no_requests_across_new_client() -> void:
	var a := started_with_session()
	a.set_tracking_enabled(false)
	var before := a.requests.size()
	a.track_event("x")
	a.flush()
	a.advance(600.0)
	eq(a.requests.size(), before, "nothing sent after opting out")
	check(FileAccess.file_exists(_file("ravensight_optout.save")), "opt-out saved")
	root.remove_child(a)
	a.free()

	var b := start()
	b.track_event("level_start")
	b.flush()
	b.fetch_suggestions()
	b.submit_feedback("hello")
	b.advance(600.0)
	eq(b.requests.size(), 0, "a new client with the saved opt-out sends nothing")
	eq(b.pending_events.size(), 0, "and queues nothing")
	eq(b.get_status_reason(), "disabled", "reason")
	check(not b.is_tracking_enabled(), "is_tracking_enabled false")

func test_optout_before_ready() -> void:
	var sdk := make()
	sdk.set_tracking_enabled(false)
	check(FileAccess.file_exists(_file("ravensight_optout.save")), "written before ready")
	sdk.track_event("early")
	root.add_child(sdk)
	sdk.advance(60.0)
	eq(sdk.requests.size(), 0, "no requests")
	eq(sdk.pending_events.size(), 0, "nothing queued")
	eq(signal_args("tracking_disabled"), ["player"], "tracking_disabled(player) once, from _ready")

	# Written even when the client was constructed disabled.
	_clean_storage()
	var off := start({"enabled": false})
	off.set_tracking_enabled(false)
	check(FileAccess.file_exists(_file("ravensight_optout.save")), "written while enabled is false")
	off.set_tracking_enabled(true)
	check(not FileAccess.file_exists(_file("ravensight_optout.save")), "removed on opt-in")
	eq(off.requests.size(), 0, "opt-in does not override enabled = false")

func test_pre_ready_track_with_saved_optout() -> void:
	_write("ravensight_optout.save", "1")
	var sdk := make()
	sdk.track_event("from_an_earlier_autoload")
	eq(sdk.pending_events.size(), 0, "dropped before ready")
	root.add_child(sdk)
	sdk.set_tracking_enabled(true)
	sdk.answer_all_ok()
	for r in sdk.requests:
		if r["path"] == "/track/batch":
			check(not sdk.event_names(r).has("from_an_earlier_autoload"), "the opted-out event is never sent")

func test_pre_ready_track_waits_for_ready() -> void:
	var sdk := make()
	sdk.track_event("early", {"a": 1})
	eq(sdk.requests.size(), 0, "no request before ready")
	eq(queued_names(sdk), ["early"], "held in the queue")
	root.add_child(sdk)
	eq(queued_names(sdk), ["game_started", "early"], "game_started first")
	check(int(sdk.pending_events[0]["timestamp"]) <= int(sdk.pending_events[1]["timestamp"]), "game_started carries the start time")
	eq(sdk.paths(), ["/settings"], "only the settings check before its answer")
	sdk.answer_all_ok()
	eq(sdk.paths(), ["/settings", "/session", "/track/batch", "/ingest/config"], "then session and one batch")
	eq(sdk.event_names(sdk.requests[2]), ["game_started", "early"], "batch contents")

func test_suggestions_and_feedback_while_disabled() -> void:
	var sdk := start({"enabled": false})
	sdk.fetch_suggestions()
	sdk.submit_feedback("too hard", "complaint", 2)
	eq(signal_args("feedback_failed"), ["disabled"], "feedback refused locally with disabled")
	await process_frame
	eq(signal_args("suggestions_received"), [[]], "suggestions_received([]) still fires")
	eq(sdk.requests.size(), 0, "no request")

	# The kill switch counts as off too.
	_signals.clear()
	var killed := start()
	killed.answer(200, {"trackingEnabled": false})
	killed.fetch_suggestions()
	killed.submit_feedback("x")
	await process_frame
	eq(killed.requests.size(), 1, "only the settings check")
	eq(signal_args("feedback_failed"), ["disabled"], "feedback refused while killed")
	eq(signal_args("suggestions_received"), [[]], "empty suggestions while killed")

func test_settings_401_one_request_then_none() -> void:
	var sdk := start()
	sdk.track_event("before_answer")
	sdk.answer(401, {"error": "invalid_api_key"})
	eq(sdk.pending_events.size(), 0, "the queue is cleared")
	for i in 60:
		sdk.track_event("e%d" % i)
	sdk.advance(30.0)
	sdk.advance(600.0)
	eq(sdk.requests.size(), 1, "one request, then none")
	eq(sdk.get_status_reason(), "invalid_key", "reason")
	eq(sdk.pending_events.size(), 0, "events after the refusal are dropped")
	check(signal_args("tracking_disabled").has("key"), "tracking_disabled(key)")
	eq(sdk.is_enabled(), false, "is_enabled() false")
	sdk.flush()
	sdk.submit_feedback("hi")
	sdk.set_tracking_enabled(true)
	sdk.advance(600.0)
	eq(sdk.requests.size(), 1, "flush, feedback and a yes make no request: the run has ended")
	sdk.quit()
	eq(sdk.quit_codes, [0], "quit still quits")

func test_session_401_invalid_key_keeps_queue() -> void:
	# Kept name: a refused key on POST /session now ends the run.
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(403, {"error": "forbidden"})
	eq(sdk.get_status_reason(), "invalid_key", "a 403 that is not a known code is invalid_key")
	check(signal_args("session_failed").has("invalid_key"), "session_failed(invalid_key)")
	check(signal_args("tracking_disabled").has("key"), "tracking_disabled(key)")
	eq(sdk.pending_events.size(), 0, "queue cleared")
	sdk.advance(600.0)
	sdk.track_event("later")
	sdk.flush()
	sdk.advance(600.0)
	eq(sdk.requests.size(), 2, "no retry, no further request")
	var again := start()
	again.answer(200, {"trackingEnabled": true})
	again.answer(401, {"error": "invalid_api_key"})
	eq(again.get_status_reason(), "invalid_key", "a session 401 ends the run too")
	eq(again.pending_events.size(), 0, "and clears the queue")

func test_session_403_tracking_disabled_stops() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(403, {"error": "tracking_disabled"})
	sdk.track_event("after")
	sdk.flush()
	sdk.advance(600.0)
	eq(sdk.requests.size(), 2, "nothing after the 403")
	eq(sdk.pending_events.size(), 0, "queue cleared")
	eq(sdk.get_status_reason(), "tracking_disabled", "reason")
	check(signal_args("tracking_disabled").has("server"), "tracking_disabled(server)")
	sdk.set_tracking_enabled(false)
	sdk.set_tracking_enabled(true)
	sdk.advance(600.0)
	eq(sdk.requests.size(), 2, "the kill switch holds for the run")

func test_settings_kill_switch_clears_queue() -> void:
	var sdk := make()
	sdk.track_event("early")
	root.add_child(sdk)
	sdk.answer(200, {"trackingEnabled": false})
	eq(sdk.pending_events.size(), 0, "game_started and early events dropped")
	sdk.advance(600.0)
	eq(sdk.requests.size(), 1, "no session")

func test_429_retry_after() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(429, {"error": "rate_limited"}, ["Retry-After: 7"])
	eq(sdk.get_status_reason(), "rate_limited", "reason")
	sdk.advance(6.0)
	sdk.flush()
	eq(sdk.requests.size(), 2, "nothing before Retry-After, not even on flush()")
	sdk.advance(1.0)
	eq(sdk.paths(), ["/settings", "/session", "/session"], "retried at exactly Retry-After")
	sdk.answer_all_ok()
	eq(sdk.get_status_reason(), "", "reason clears")

func test_503_retry_after() -> void:
	var sdk := started_with_session()
	sdk.track_event("x")
	sdk.flush()
	sdk.answer(503, {"error": "storage_unavailable"}, ["Retry-After: 60"])
	sdk.advance(59.0)
	eq(sdk.unanswered().size(), 0, "waits the 503's Retry-After")
	sdk.advance(1.0)
	eq(sdk.unanswered().size(), 1, "then retries")

func test_offline_backoff() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(0, "")
	eq(sdk.get_status_reason(), "offline", "status 0 is offline")
	sdk.advance(9.0)
	eq(sdk.unanswered().size(), 0, "first wait 10 s")
	sdk.advance(1.0)
	eq(sdk.unanswered().size(), 1, "retried at 10 s")
	sdk.answer(500, {"error": "internal_error"})
	eq(sdk.get_status_reason(), "session_failed", "a 5xx is session_failed")
	sdk.advance(19.0)
	eq(sdk.unanswered().size(), 0, "second wait 20 s")
	sdk.advance(1.0)
	eq(sdk.unanswered().size(), 1, "retried at 20 s")
	for i in 10:
		sdk.answer(0, "")
		sdk.advance(300.0)
	eq(sdk.unanswered().size(), 1, "capped at 300 s and still retrying")
	sdk.answer_all_ok()
	eq(sdk.pending_events.size(), 0, "events kept and delivered")

func test_batch_400_split() -> void:
	# Only batch_too_large (and a 413) halve a batch; any other 400 without an
	# index drops the request's events.
	var sdk := started_with_session()
	for i in 4:
		sdk.track_event("e%d" % i)
	sdk.flush()
	var sizes := []
	# e2 is the poison event: a batch holding it is too large.
	for i in 20:
		var open := sdk.unanswered()
		if open.is_empty():
			break
		var names: Array = sdk.event_names(open[0])
		sizes.append(names.size())
		if names.has("e2"):
			sdk.answer(400, {"error": "batch_too_large"})
		else:
			sdk.answer(202, {})
	eq(sizes, [4, 2, 2, 1, 1], "halved until the bad event is alone, then the rest")
	eq(sdk.pending_events.size(), 0, "queue drained")
	check(signal_args("flush_failed").has("batch_too_large"), "the drop is reported on flush_failed")
	eq(signal_args("events_flushed"), [1, 2, 1], "game_started, then the other three are delivered")
	sdk.track_event("x")
	sdk.track_event("y")
	sdk.flush()
	sdk.answer(400, {"error": "event_too_large"})
	eq(sdk.pending_events.size(), 0, "a 400 about one event with no index drops the request")

func test_batching_window_and_batch_of_50() -> void:
	var sdk := started_with_session()
	var base := sdk.requests.size()
	sdk.track_event("one")
	sdk.advance(4.0)
	eq(sdk.requests.size(), base, "track_event does not send at once")
	sdk.advance(1.0)
	eq(sdk.requests.size(), base + 1, "sent flush_interval after the first waiting event")
	sdk.answer(202, {})
	for i in 49:
		sdk.track_event("e%d" % i)
	eq(sdk.requests.size(), base + 1, "49 waiting: no request")
	sdk.track_event("e49")
	eq(sdk.requests.size(), base + 2, "50 waiting: sent at once")
	eq(sdk.events_in(sdk.requests[base + 1]).size(), 50, "a batch of 50")
	sdk.answer(202, {})
	for i in 120:
		sdk.track_event("f%d" % i)
	sdk.answer_all_ok()
	for r in sdk.requests:
		if r["path"] == "/track/batch":
			check(sdk.events_in(r).size() <= 50, "no batch over 50")
	eq(sdk.pending_events.size(), 0, "everything delivered")

func test_queue_cap_500_keeps_game_started() -> void:
	var sdk := start()
	# The settings check is never answered, so nothing is sent.
	for i in 600:
		sdk.track_event("e%d" % i)
	eq(sdk.pending_events.size(), 500, "capped at 500")
	eq(sdk.pending_events[0]["event"], "game_started", "game_started kept")
	eq(sdk.pending_events[1]["event"], "e101", "oldest after it dropped")
	eq(sdk.pending_events[499]["event"], "e599", "newest kept")

func test_batch_401_reopens_once_then_backs_off() -> void:
	var sdk := started_with_session()
	sdk.track_event("x")
	sdk.flush()
	sdk.answer(401, {"error": "signature_expired"})
	sdk.answer(201, {"token": "t2", "expiresIn": 86400})
	sdk.answer(401, {"error": "invalid_session"})
	sdk.answer(304, "") # The config request from t2.
	var tail: Array = sdk.paths().slice(4)
	eq(tail, ["/track/batch", "/session", "/track/batch", "/ingest/config"], "one reopen, then stop")
	eq(sdk.unanswered().size(), 0, "no second reopen at once")
	sdk.advance(10.0)
	eq(sdk.unanswered().size(), 1, "the backoff takes over")
	eq(queued_names(sdk), ["x"], "the event is kept")

func test_feedback_validation() -> void:
	var sdk := started_with_session()
	var base := sdk.requests.size()
	sdk.submit_feedback("msg", "rant", 3)
	sdk.submit_feedback("msg", "bug", 6)
	sdk.submit_feedback("msg", "bug", -1)
	sdk.submit_feedback("", "bug", 3)
	eq(signal_args("feedback_failed"), ["invalid_category", "invalid_rating", "invalid_rating", "empty_message"], "local failures")
	eq(sdk.requests.size(), base, "no request for a local failure")
	eq(Fake.FEEDBACK_CATEGORIES.size(), 6, "six categories")
	sdk.submit_feedback("the boss is unfair", "complaint", 0)
	sdk.submit_feedback("love it", "praise", 5)
	sdk.submit_feedback("plain")
	eq(sdk.requests.size(), base + 3, "valid feedback is sent")
	eq(JSON.parse_string(sdk.requests[base]["body"]), {"message": "the boss is unfair", "category": "complaint"}, "rating 0 omitted")
	eq(JSON.parse_string(sdk.requests[base + 1]["body"]), {"message": "love it", "category": "praise", "rating": 5.0}, "rating sent")
	eq(JSON.parse_string(sdk.requests[base + 2]["body"]), {"message": "plain"}, "category omitted when empty")

func test_playtest_header_id_and_no_writes() -> void:
	OS.set_environment("RAVENSIGHT_PLAYTEST_TOKEN", "pt_tok")
	OS.set_environment("RAVENSIGHT_PLAYTEST_RUN_ID", "run42")
	_write("ravensight_optout.save", "1")
	var sdk := started_with_session()
	check(sdk.is_playtest(), "is_playtest")
	eq(sdk.device_id, "pt-run42", "pt- device id")
	check(not FileAccess.file_exists(_file("device_id.save")), "no device id written")
	check(sdk.is_tracking_enabled(), "the saved opt-out is ignored")
	check(sdk.requests.size() >= 3, "settings, session and batch sent")
	for r in sdk.requests:
		eq(sdk.header(r, "X-Ravensight-Playtest"), "pt_tok", "header on " + r["path"])
	var session_body = JSON.parse_string(sdk.requests[1]["body"])
	eq(session_body["deviceId"], "pt-run42", "session device id")
	eq(session_body["platform"], "ravensight-playtest", "session platform")
	var started = sdk.events_in(sdk.requests[2])[0]
	eq(started["data"].get("synthetic"), true, "events tagged synthetic")
	sdk.set_tracking_enabled(false)
	check(sdk.is_tracking_enabled(), "set_tracking_enabled is a no-op in a playtest run")
	eq(_read("ravensight_optout.save"), "1", "the player's flag is left as it was")
	_clean_storage()
	sdk.set_tracking_enabled(false)
	check(not FileAccess.file_exists(_file("ravensight_optout.save")), "nothing written by set_tracking_enabled")
	eq(sdk.reset_device_id(), "pt-run42", "reset_device_id is a no-op")
	check(not FileAccess.file_exists(_file("device_id.save")), "still nothing written")

func test_playtest_job_closed_stops() -> void:
	OS.set_environment("RAVENSIGHT_PLAYTEST_TOKEN", "pt_tok")
	OS.set_environment("RAVENSIGHT_PLAYTEST_RUN_ID", "run42")
	var sdk := started_with_session()
	sdk.track_event("a")
	sdk.flush()
	sdk.answer(403, {"error": "playtest_job_closed"})
	eq(sdk.get_status_reason(), "playtest_job_closed", "reason")
	eq(sdk.pending_events.size(), 0, "queue cleared")
	var n := sdk.requests.size()
	sdk.track_event("b")
	sdk.flush()
	sdk.fetch_suggestions()
	sdk.advance(600.0)
	eq(sdk.requests.size(), n, "nothing more is sent")

	_signals.clear()
	var other := start()
	other.answer(200, {"trackingEnabled": true})
	other.answer(403, {"error": "invalid_playtest_token"})
	eq(other.get_status_reason(), "session_failed", "an invalid playtest token is session_failed")
	other.advance(600.0)
	eq(other.requests.size(), 2, "and stops")

func test_playtest_token_without_run_id() -> void:
	OS.set_environment("RAVENSIGHT_PLAYTEST_TOKEN", "pt_tok")
	var sdk := start()
	sdk.track_event("x")
	sdk.flush()
	sdk.advance(600.0)
	eq(sdk.requests.size(), 0, "never runs as a real player")
	eq(sdk.get_status_reason(), "session_failed", "reason")
	check(not FileAccess.file_exists(_file("device_id.save")), "no device id written")

func test_reset_device_id() -> void:
	var sdk := started_with_session()
	var old := sdk.device_id
	check(old.length() > 33 and old.substr(32, 1) == "-", "32 hex, dash, OS name")
	eq(_read("device_id.save"), old, "saved")
	sdk.track_event("x")
	var fresh := sdk.reset_device_id()
	check(fresh != old, "a new id")
	eq(sdk.device_id, fresh, "in use")
	eq(_read("device_id.save"), fresh, "and saved")
	eq(sdk.pending_events.size(), 0, "queue cleared")
	eq(sdk.session_token, "", "session invalidated")
	sdk.track_event("y")
	sdk.flush()
	sdk.answer_all_ok()
	var session_body = JSON.parse_string(sdk.requests.filter(func(r): return r["path"] == "/session").back()["body"])
	eq(session_body["deviceId"], fresh, "the next session uses the new id")

	# An existing saved id is kept as it is.
	root.remove_child(sdk)
	sdk.free()
	var again := start()
	eq(again.device_id, fresh, "the saved id is read back unchanged")

func test_game_started_once() -> void:
	var sdk := started_with_session()
	sdk.set_tracking_enabled(false)
	sdk.set_tracking_enabled(true)
	sdk.set_enabled(false)
	sdk.set_enabled(true)
	sdk.track_event("x")
	sdk.flush()
	sdk.answer_all_ok()
	var started := sent_count(sdk, "game_started")
	eq(started, 1, "one game_started per run")
	eq(sdk.paths().count("/settings"), 1, "one settings check")

func test_quit_sends_one_game_exited() -> void:
	var sdk := started_with_session()
	sdk.track_event("last")
	sdk.quit(3)
	sdk.quit(3)
	sdk.answer_all_ok()
	var exits := sent_count(sdk, "game_exited")
	eq(exits, 1, "one game_exited")
	eq(sdk.event_names(sdk.requests[sdk.requests.size() - 1]), ["last", "game_exited"], "sent with the last events")
	eq(sdk.quit_codes, [3], "quit once, with the exit code, when the flush is answered")

func test_quit_holds_at_most_1_5_seconds() -> void:
	var sdk := started_with_session()
	sdk.quit()
	eq(sdk.unanswered().size(), 1, "the final batch is in flight")
	sdk.advance(1.4)
	eq(sdk.quit_codes, [], "still waiting at 1.4 s")
	sdk.advance(0.1)
	eq(sdk.quit_codes, [0], "quit at 1.5 s without an answer")

	# Nothing could be sent: quit at once.
	var off := start({"enabled": false})
	off.quit()
	eq(off.quit_codes, [0], "disabled: quit at once")

func test_close_request_without_handle_quit_once() -> void:
	var sdk := started_with_session({"handle_quit": false})
	sdk.track_event("before_close")
	sdk.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	eq(sdk.event_names(sdk.unanswered()[0]), ["before_close"], "a close request only flushes")
	sdk.answer_all_ok()
	sdk.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	eq(sent_count(sdk, "game_exited"), 0, "a cancelled close sends no game_exited")
	eq(sdk.quit_codes, [], "and does not quit")
	sdk.quit()
	sdk.answer_all_ok()
	eq(sent_count(sdk, "game_exited"), 1, "quit() sends the one game_exited")
	eq(sdk.quit_codes, [0], "quit() quits")

func test_mobile_background_under_timeout() -> void:
	var sdk := started_with_session({"mobile": true})
	sdk.track_event("before")
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	eq(sdk.unanswered().size(), 1, "flushed on background")
	eq(sdk.event_names(sdk.unanswered()[0]), ["before"], "no event queued on background")
	var marker = JSON.parse_string(_read("ravensight_bg.save"))
	check(marker is Dictionary, "marker saved")
	if marker is Dictionary:
		eq(marker["sessionToken"], sdk.session_token, "marker token")
		eq(int(marker["backgroundedAt"]), sdk.fake_unix, "marker time")
		eq(int(marker["backgroundedAtMs"]), sdk.fake_unix * 1000, "marker time in milliseconds")
		eq(int(marker["expiresAt"]), sdk.session_expires_at, "marker expiry")
	sdk.answer_all_ok()
	sdk.fake_unix += 1799
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(not FileAccess.file_exists(_file("ravensight_bg.save")), "marker deleted on return")
	eq(sdk.pending_events.size(), 0, "under 30 minutes nothing is queued")
	eq(sdk.unanswered().size(), 0, "and nothing sent")

func test_mobile_background_past_timeout() -> void:
	var sdk := started_with_session({"mobile": true})
	var old_token := sdk.session_token
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var backgrounded_at := sdk.fake_unix
	sdk.fake_unix += 1800
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var exit_req: Dictionary = sdk.unanswered()[0]
	eq(sdk.event_names(exit_req), ["game_exited"], "game_exited sent first, alone")
	eq(int(sdk.events_in(exit_req)[0]["timestamp"]), backgrounded_at * 1000, "at the moment it went to the background")
	eq(sdk.header(exit_req, "X-Session-Token"), old_token, "under the old session")
	sdk.answer(202, {})
	eq(sdk.unanswered()[0]["path"], "/session", "then a new session opens")
	sdk.answer(201, {"token": "fresh", "expiresIn": 86400})
	var start_req: Dictionary = sdk.unanswered()[0]
	eq(sdk.event_names(start_req), ["game_started"], "game_started in the new session")
	eq(sdk.header(start_req, "X-Session-Token"), "fresh", "under the new token")
	eq(int(sdk.events_in(start_req)[0]["timestamp"]), sdk.fake_unix * 1000, "at the return time")
	sdk.answer(202, {})
	sdk.quit()
	sdk.answer_all_ok()
	var exits := sent_count(sdk, "game_exited")
	eq(exits, 2, "the new session gets its own game_exited on quit")

func test_event_timestamps_are_milliseconds() -> void:
	var sdk := start()
	sdk.fake_ms = 200
	sdk.track_event("first")
	sdk.fake_ms = 700
	sdk.track_event("second")
	var stamps := {}
	for event in sdk.pending_events:
		stamps[event["event"]] = int(event["timestamp"])
	eq(stamps["first"], sdk.fake_unix * 1000 + 200, "the first event keeps its milliseconds")
	eq(stamps["second"], sdk.fake_unix * 1000 + 700, "and the second, in the same second, its own")
	var wire: Variant = JSON.parse_string(JSON.stringify({"timestamp": stamps["second"]}))
	eq(int(wire["timestamp"]), sdk.fake_unix * 1000 + 700, "a millisecond timestamp survives the JSON a batch is sent as")

func test_cold_launch_marker_in_milliseconds() -> void:
	_write("ravensight_bg.save", JSON.stringify({"sessionToken": "old_tok", "expiresAt": 1800000000 + 3600, "backgroundedAt": 1800000000 - 50, "backgroundedAtMs": 1799999950250}))
	var sdk := start()
	eq(int(sdk.events_in(sdk.requests[0])[0]["timestamp"]), 1799999950250, "the marker's milliseconds win")

func test_cold_launch_marker() -> void:
	_write("ravensight_bg.save", JSON.stringify({"sessionToken": "old_tok", "expiresAt": 1800000000 + 3600, "backgroundedAt": 1800000000 - 50}))
	var sdk := start()
	var first: Dictionary = sdk.requests[0]
	eq(first["path"], "/track/batch", "the first request is the old session's exit")
	eq(sdk.header(first, "X-Session-Token"), "old_tok", "with the marker's token")
	eq(sdk.events_in(first), [{"event": "game_exited", "data": {}, "timestamp": 1800000000.0 - 50}], "one game_exited at backgroundedAt")
	eq(sdk.requests[1]["path"], "/settings", "then the ordinary start")
	check(not FileAccess.file_exists(_file("ravensight_bg.save")), "marker deleted")
	sdk.answer(500, {"error": "internal_error"})
	sdk.advance(600.0)
	var marker_sends := 0
	for r in sdk.requests:
		if sdk.header(r, "X-Session-Token") == "old_tok":
			marker_sends += 1
	eq(marker_sends, 1, "one attempt, no retry")

func test_cold_launch_marker_expired_or_opted_out() -> void:
	_write("ravensight_bg.save", JSON.stringify({"sessionToken": "old_tok", "expiresAt": 1800000000 - 1, "backgroundedAt": 1800000000 - 50}))
	var expired := start()
	eq(expired.paths(), ["/settings"], "an expired marker sends nothing")
	check(not FileAccess.file_exists(_file("ravensight_bg.save")), "and is deleted")
	root.remove_child(expired)
	expired.free()

	_write("ravensight_bg.save", JSON.stringify({"sessionToken": "old_tok", "expiresAt": 1800000000 + 3600, "backgroundedAt": 1800000000 - 50}))
	_write("ravensight_optout.save", "1")
	var opted := start()
	eq(opted.requests.size(), 0, "an opted-out player sends nothing")
	check(not FileAccess.file_exists(_file("ravensight_bg.save")), "and the marker is deleted")

func test_desktop_focus_out_sends_nothing_new() -> void:
	var sdk := started_with_session()
	var base := sdk.requests.size()
	sdk.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	eq(sdk.requests.size(), base, "focus loss queues and sends nothing when nothing waits")
	eq(sdk.pending_events.size(), 0, "no event queued")
	check(not FileAccess.file_exists(_file("ravensight_bg.save")), "no marker on desktop")
	sdk.track_event("x")
	sdk.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	eq(sdk.requests.size(), base + 1, "what waits is flushed")
	eq(sdk.event_names(sdk.requests[base]), ["x"], "and only that")

func test_settings_429_waits_retry_after() -> void:
	var sdk := start()
	sdk.answer(429, {"error": "rate_limited"}, ["Retry-After: 30"])
	eq(sdk.get_status_reason(), "rate_limited", "reason")
	sdk.advance(29.0)
	eq(sdk.requests.size(), 1, "nothing before Retry-After")
	sdk.advance(1.0)
	eq(sdk.paths(), ["/settings", "/session"], "then the session, with the kill switch assumed on")

func test_quit_after_offline_sends_before_quitting() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(0, "")
	sdk.track_event("last")
	sdk.advance(3.0)
	sdk.quit()
	eq(sdk.unanswered().size(), 1, "quit cuts the backoff short and opens a session")
	sdk.answer(201, {"token": "t", "expiresIn": 86400})
	eq(sdk.unanswered().size(), 1, "the batch goes out once the session opens")
	if sdk.unanswered().size() == 1:
		eq(sdk.event_names(sdk.unanswered()[0]), ["game_started", "last", "game_exited"], "everything queued")
	eq(sdk.quit_codes, [], "not quit yet")
	sdk.answer(202, {})
	eq(sdk.quit_codes, [0], "quit once the batch is answered")
	eq(sdk.pending_events.size(), 0, "nothing left behind")

func test_later_enable_stamps_game_started_now() -> void:
	var sdk := start({"enabled": false})
	sdk.fake_unix += 120
	sdk.set_enabled(true)
	eq(int(sdk.pending_events[0]["timestamp"]), sdk.fake_unix * 1000, "game_started carries the time it was enabled")

	_write("ravensight_optout.save", "1")
	var opted := start()
	opted.fake_unix += 300
	opted.set_tracking_enabled(true)
	eq(int(opted.pending_events[0]["timestamp"]), opted.fake_unix * 1000, "and the time the player opted in")

	var quitter := make()
	quitter.quit()
	eq(quitter.quit_codes, [0], "quit() before the node is in the tree does not crash")
	quitter.free()

# --- public builds (0.3.0) -----------------------------------------------------------

func _storage_files() -> Array:
	var dir := DirAccess.open(Fake.TEST_STORAGE_DIR)
	return Array(dir.get_files()) if dir else []

## The events of every batch sent so far, in order.
func _sent_events(sdk: Fake) -> Array:
	var out: Array = []
	for r in sdk.requests:
		if r["path"] == "/track/batch":
			out.append_array(sdk.events_in(r))
	return out

func test_no_key_is_inert() -> void:
	var sdk := make({"ingest_key": ""})
	sdk.track_event("from_an_earlier_autoload")
	root.add_child(sdk)
	sdk.track_event("level_start", {"level": "1"})
	sdk.flush()
	sdk.submit_feedback("hi", "bug", 3)
	sdk.fetch_suggestions()
	sdk.set_enabled(false)
	sdk.set_enabled(true)
	sdk.reset_device_id()
	sdk.advance(3600.0)
	eq(sdk.requests.size(), 0, "no request of any kind")
	eq(sdk.pending_events.size(), 0, "nothing queued")
	eq(_storage_files(), [], "no file written")
	eq(sdk.device_id, "", "no device id made")
	eq(sdk.is_enabled(), false, "is_enabled() false")
	eq(sdk.is_tracking_enabled(), false, "is_tracking_enabled() false")
	eq(sdk.get_status_reason(), "no_key", "reason no_key")
	check(sdk._logged_once.has("no_key"), "one warning")
	eq(sdk.is_processing(), false, "no per-frame timer")
	eq(sdk._owns_close_quit, false, "the window close is left to the engine")
	sdk.quit()
	eq(sdk.quit_codes, [0], "quit still quits")
	# A whitespace-only key counts as none.
	var spaces := start({"ingest_key": "   "})
	eq(spaces.get_status_reason(), "no_key", "whitespace key is no key")
	eq(spaces.requests.size(), 0, "and sends nothing")

func test_no_key_optional_is_silent() -> void:
	var sdk := start({"ingest_key": "", "optional": true})
	check(not sdk._logged_once.has("no_key"), "optional = true prints no warning")
	eq(sdk.get_status_reason(), "no_key", "still inert")
	eq(sdk.requests.size(), 0, "no request")
	# The player's choice is still saved while inert, and nothing starts.
	sdk.set_tracking_enabled(false)
	eq(_read("ravensight_optout.save"), "1", "the choice is saved")
	sdk.set_tracking_enabled(true)
	eq(sdk.requests.size(), 0, "and a yes starts nothing")
	eq(_storage_files(), [], "the opt-out file is removed again, no other file")

func test_no_key_reads_project_setting_fallback() -> void:
	ProjectSettings.set_setting("ravensight/ingest_key", "gt_pub_from_settings")
	var sdk := start({"ingest_key": ""})
	ProjectSettings.set_setting("ravensight/ingest_key", null)
	eq(sdk.ingest_key, "gt_pub_from_settings", "the project setting fills an empty key")
	eq(sdk.paths(), ["/settings"], "and the SDK starts")
	eq(sdk.header(sdk.requests[0], "X-API-Key"), "gt_pub_from_settings", "with that key")

func test_opt_in_before_yes_does_nothing() -> void:
	var sdk := make({"consent": "opt_in"})
	sdk.track_event("from_an_earlier_autoload")
	root.add_child(sdk)
	sdk.track_event("before_yes")
	sdk.flush()
	sdk.submit_feedback("hi")
	sdk.advance(3600.0)
	eq(sdk.requests.size(), 0, "no settings check, no session, no request")
	eq(sdk.pending_events.size(), 0, "events before the yes are dropped")
	eq(_storage_files(), [], "no device id, no file")
	eq(sdk.device_id, "", "device_id empty before the yes")
	eq(sdk.is_enabled(), false, "is_enabled() false")
	eq(sdk.get_status_reason(), "disabled", "reason disabled")
	check(signal_args("tracking_disabled").has("player"), "tracking_disabled(player)")
	eq(sdk.reset_device_id(), "", "reset before the yes makes no id")
	eq(_storage_files(), [], "and writes nothing")

func test_opt_in_after_yes_starts_and_queues() -> void:
	var sdk := start({"consent": "opt_in"})
	sdk.track_event("before_yes")
	sdk.set_tracking_enabled(true)
	eq(_read("ravensight_optin.save"), "1", "the yes is saved")
	check(_read("device_id.save").length() > 33, "the device id is made now")
	eq(sdk.device_id, _read("device_id.save"), "and in use")
	eq(sdk.paths(), ["/settings"], "the settings check runs on the yes")
	sdk.track_event("right_after_yes")
	eq(queued_names(sdk), ["game_started", "right_after_yes"], "events right after the yes are queued while the check runs")
	sdk.answer_all_ok()
	eq(sdk.paths(), ["/settings", "/session", "/track/batch", "/ingest/config"], "then session and batch")
	var names := _sent_events(sdk).map(func(e): return e["event"])
	eq(names, ["game_started", "right_after_yes"], "the event before the yes was never sent")
	eq(sdk.is_enabled(), true, "is_enabled() true")
	check(not FileAccess.file_exists(_file("ravensight_optout.save")), "opt_in never writes the opt-out file")

func test_opt_in_revoke_keeps_device_id() -> void:
	var sdk := start({"consent": "opt_in"})
	sdk.set_tracking_enabled(true)
	sdk.answer_all_ok()
	var id := sdk.device_id
	var before := sdk.requests.size()
	sdk.set_tracking_enabled(false)
	check(not FileAccess.file_exists(_file("ravensight_optin.save")), "the yes is removed")
	eq(_read("device_id.save"), id, "the device id is kept")
	sdk.track_event("after_no")
	sdk.flush()
	sdk.advance(600.0)
	eq(sdk.requests.size(), before, "nothing sent after the no")
	eq(sdk.reset_device_id(), "", "reset after the no forgets the id")
	check(not FileAccess.file_exists(_file("device_id.save")), "and deletes it")

func test_opt_in_saved_yes_starts_next_launch() -> void:
	_write("ravensight_optin.save", "1")
	var sdk := start({"consent": "opt_in"})
	eq(sdk.paths(), ["/settings"], "a saved yes starts at once")
	check(not sdk.device_id.is_empty(), "with a device id")
	# The default mode ignores the opt-in file and still honours an opt-out.
	_clean_storage()
	_write("ravensight_optout.save", "1")
	var plain := start({"consent": "opt_out"})
	eq(plain.requests.size(), 0, "opt_out with a saved opt-out sends nothing")
	var odd := start({"consent": "something_else"})
	eq(odd.requests.size(), 0, "an unknown consent value counts as opt_out")

func test_distribution_on_session_body() -> void:
	var sdk := start({"distribution": "web-itch"})
	sdk.answer_all_ok()
	var body = JSON.parse_string(sdk.requests[1]["body"])
	eq(sdk.requests[1]["path"], "/session", "second request is the session")
	eq(body.get("distribution"), "web-itch", "distribution on the session body")
	for bad in ["x".repeat(41), "line\nbreak", "tab\there", "\U01F3AE".repeat(21)]:
		_clean_storage()
		var other := start({"distribution": bad})
		other.answer_all_ok()
		var b = JSON.parse_string(other.requests[1]["body"])
		check(not b.has("distribution"), "invalid distribution not sent: %s" % bad.c_escape())
		check(other._logged_once.has("bad_distribution"), "and warned once")
	var forty := start({"distribution": "y".repeat(40)})
	forty.answer_all_ok()
	eq(JSON.parse_string(forty.requests[1]["body"]).get("distribution"), "y".repeat(40), "40 characters is accepted")
	var none := start()
	none.answer_all_ok()
	check(not JSON.parse_string(none.requests[1]["body"]).has("distribution"), "unset sends no distribution key")

func test_batch_403_ends_run() -> void:
	var sdk := started_with_session()
	sdk.track_event("x")
	sdk.flush()
	sdk.answer(403, {"error": "forbidden"})
	eq(sdk.get_status_reason(), "invalid_key", "a batch 403 is a refused key")
	eq(sdk.pending_events.size(), 0, "queue cleared")
	var n := sdk.requests.size()
	sdk.track_event("y")
	sdk.flush()
	sdk.advance(600.0)
	eq(sdk.requests.size(), n, "nothing more is sent")

func test_jitter_bounds() -> void:
	# The lowest draw: half of 10 s.
	var low := start()
	low.fake_random = 0.0
	low.answer(200, {"trackingEnabled": true})
	low.answer(0, "")
	low.advance(4.9)
	eq(low.unanswered().size(), 0, "not before 5 s")
	low.advance(0.2)
	eq(low.unanswered().size(), 1, "retried by 5.1 s")
	# The highest draw: just under 10 s, never more.
	var high := start()
	high.fake_random = 0.999999
	high.answer(200, {"trackingEnabled": true})
	high.answer(0, "")
	high.advance(9.9)
	eq(high.unanswered().size(), 0, "not before 9.9 s")
	high.advance(0.1)
	eq(high.unanswered().size(), 1, "retried by 10 s")
	# Spread never passes the 5 minute cap.
	var capped := start()
	capped.fake_random = 0.999999
	capped.answer(200, {"trackingEnabled": true})
	for i in 8:
		capped.answer(0, "")
		capped.advance(400.0)
	capped.answer(0, "")
	capped.advance(300.0)
	eq(capped.unanswered().size(), 1, "a capped wait is at most 300 s")
	var half := start()
	half.fake_random = 0.0
	half.answer(200, {"trackingEnabled": true})
	for i in 8:
		half.answer(0, "")
		half.advance(400.0)
	half.answer(0, "")
	half.advance(149.0)
	eq(half.unanswered().size(), 0, "a capped wait is at least 150 s")
	half.advance(1.0)
	eq(half.unanswered().size(), 1, "and the lowest is exactly half of 300 s")

func test_retry_after_not_jittered() -> void:
	var sdk := start()
	sdk.fake_random = 0.0
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(429, {"error": "rate_limited"}, ["Retry-After: 30"])
	sdk.advance(29.0)
	eq(sdk.unanswered().size(), 0, "Retry-After 30 is not shortened")
	sdk.advance(1.0)
	eq(sdk.unanswered().size(), 1, "and is obeyed exactly")

func test_rs_event_id_shape_and_resend() -> void:
	var sdk := started_with_session()
	var shape := RegEx.new()
	shape.compile("^[A-Za-z0-9_-]{1,64}$")
	var caller := {"level": "1"}
	sdk.track_event("a", caller)
	sdk.track_event("b")
	check(not caller.has("rs_event_id"), "the caller's dictionary is not changed")
	sdk.flush()
	var first: Array = sdk.events_in(sdk.requests[sdk.requests.size() - 1])
	sdk.answer(500, {"error": "internal_error"})
	sdk.advance(10.0)
	sdk.answer_all_ok()
	var resent: Array = sdk.events_in(sdk.requests[sdk.requests.size() - 1])
	eq(resent.map(func(e): return e["data"]["rs_event_id"]), first.map(func(e): return e["data"]["rs_event_id"]), "a resend carries the same ids")
	var ids: Array = []
	for e in _sent_events(sdk):
		var id := str(e["data"].get("rs_event_id", ""))
		check(shape.search(id) != null, "shape: %s" % id)
		check(id.begins_with(sdk.device_id.substr(0, 16) + "-"), "prefix is the first 16 characters of the device id")
		var parts := id.split("-")
		eq(parts.size(), 4, "prefix, launch time, nonce, counter")
		eq(parts[2].length(), 8, "an 8 hex character nonce")
		if not ids.has(id):
			ids.append(id)
	eq(ids.size(), 3, "game_started, a and b have distinct ids")
	# Playtest ids are made the same way from pt-<run id>.
	var pt := started_with_session()
	pt.set_playtest_context({"token": "tok", "run_id": "run.with spaces"})
	pt.track_event("p")
	var pid := str(pt.pending_events[pt.pending_events.size() - 1]["data"]["rs_event_id"])
	check(shape.search(pid) != null, "a playtest id has the shape too: %s" % pid)

func test_rs_event_id_stable_prefix_across_launches() -> void:
	var one := started_with_session()
	var id1 := str(_sent_events(one)[0]["data"]["rs_event_id"])
	var two := started_with_session()
	var id2 := str(_sent_events(two)[0]["data"]["rs_event_id"])
	eq(id1.split("-")[0], id2.split("-")[0], "the per-install prefix survives a relaunch")
	check(id1.split("-")[2] != id2.split("-")[2], "the nonce is new per launch")
	# The first launch, with an event tracked before any device id existed.
	_clean_storage()
	var early := make()
	early.track_event("before_ready")
	eq(early.device_id, "", "no id before ready on a first launch")
	root.add_child(early)
	early.answer_all_ok()
	for e in _sent_events(early):
		check(str(e["data"].get("rs_event_id", "")).begins_with(early.device_id.substr(0, 16)), "stamped before sending: %s" % e["event"])

func test_event_over_8kb_dropped() -> void:
	var sdk := started_with_session()
	var tracked: Array = []
	sdk.event_tracked.connect(func(n, _d): tracked.append(n))
	sdk.track_event("huge", {"blob": "x".repeat(8200)})
	sdk.track_event("huge_again", {"blob": "x".repeat(9000)})
	eq(queued_names(sdk), [], "too large events are never queued")
	eq(signal_args("flush_failed").count("event_too_large"), 2, "flush_failed(event_too_large) for each")
	check(sdk._logged_once.has("event_too_large"), "one warning")
	eq(tracked, [], "and not announced on event_tracked")
	# Just under the cap still goes.
	sdk.track_event("fits", {"blob": "x".repeat(8000)})
	eq(queued_names(sdk), ["fits"], "an event under 8,192 bytes is queued")
	sdk.flush()
	sdk.answer_all_ok()
	eq(sent_count(sdk, "huge"), 0, "never sent")
	eq(sent_count(sdk, "fits"), 1, "the one that fits is sent")

func test_default_key_only_unchanged() -> void:
	# A game that passes only a key: no new file, the 0.2.0 requests.
	var sdk := started_with_session()
	var files := _storage_files()
	files.sort()
	eq(files, ["device_id.save"], "only the device id file, as in 0.2.0")
	eq(sdk.paths(), ["/settings", "/session", "/track/batch", "/ingest/config"], "settings, session, batch")
	var body = JSON.parse_string(sdk.requests[1]["body"])
	eq(body.keys().size(), 5, "the session body includes the SDK version and the device fields")
# --- typed events and health --------------------------------------------------

## The data of the last event queued.
func last_data(sdk: Fake) -> Dictionary:
	var data: Dictionary = sdk.pending_events[sdk.pending_events.size() - 1]["data"].duplicate()
	check(data.has("rs_event_id") and not str(data["rs_event_id"]).is_empty(), "typed events carry a dedupe id")
	data.erase("rs_event_id")
	return data

func last_name(sdk: Fake) -> String:
	return sdk.pending_events[sdk.pending_events.size() - 1]["event"]

func test_session_request_carries_sdk() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	var body = JSON.parse_string(sdk.requests[1]["body"])
	eq(body["sdk"], "godot/0.9.0", "sdk name and version on session create")

func test_track_purchase_properties() -> void:
	var sdk := start()
	sdk.track_purchase("iap", "gem_pack", 499, "usd")
	eq(last_name(sdk), "purchase", "default event name")
	eq(last_data(sdk), {
		"rs_kind": "purchase", "rs_amount": 499, "rs_currency": "USD",
		"rs_item_type": "iap", "rs_item_id": "gem_pack",
	}, "exact property set, currency upper-cased, no optional keys")
	sdk.track_purchase("iap", "gem_pack", "1299", "eur", {"cart": "c1", "transaction_id": "t9", "event_name": "bought"})
	eq(last_name(sdk), "bought", "event name override")
	eq(last_data(sdk), {
		"rs_kind": "purchase", "rs_amount": "1299", "rs_currency": "EUR",
		"rs_item_type": "iap", "rs_item_id": "gem_pack", "rs_cart": "c1", "rs_transaction_id": "t9",
	}, "digit string amount, cart and transaction id")
	sdk.track_purchase("iap", "x", 4.99, "us")
	eq(last_data(sdk)["rs_amount"], 4.99, "bad input passes through, no throw")
	eq(last_data(sdk)["rs_currency"], "US", "bad currency passes through upper-cased")

func test_track_resource_properties() -> void:
	var sdk := start()
	sdk.track_resource("source", "gold", 25)
	eq(last_name(sdk), "resource_source", "default name by flow")
	eq(last_data(sdk), {"rs_kind": "resource", "rs_flow": "source", "rs_resource": "gold", "rs_amount": 25}, "source property set")
	sdk.track_resource("sink", "gold", 10.5, {"item_type": "weapon", "item_id": "sword"})
	eq(last_name(sdk), "resource_sink", "sink name")
	eq(last_data(sdk), {
		"rs_kind": "resource", "rs_flow": "sink", "rs_resource": "gold", "rs_amount": 10.5,
		"rs_item_type": "weapon", "rs_item_id": "sword",
	}, "sink with item")
	sdk.track_resource("sink", "gold", 1, {"event_name": "spent"})
	eq(last_name(sdk), "spent", "override")

func test_track_progression_properties() -> void:
	var sdk := start()
	sdk.track_progression("start", "world1")
	eq(last_name(sdk), "progression_start", "start name")
	eq(last_data(sdk), {"rs_kind": "progression", "rs_status": "start", "rs_p1": "world1"}, "minimal")
	sdk.track_progression("complete", "world1", {"p2": "level3", "p3": "boss", "score": 1200})
	eq(last_name(sdk), "progression_complete", "complete name")
	eq(last_data(sdk), {
		"rs_kind": "progression", "rs_status": "complete", "rs_p1": "world1",
		"rs_p2": "level3", "rs_p3": "boss", "rs_score": 1200,
	}, "all nodes and score")
	sdk.track_progression("fail", "w", {"event_name": "oops"})
	eq(last_name(sdk), "oops", "override")
	sdk.track_progression("fail", "w")
	eq(last_name(sdk), "progression_fail", "fail name")

func test_track_error_properties() -> void:
	var sdk := start()
	sdk.track_error("warning", "low memory")
	eq(last_name(sdk), "error", "default name")
	eq(last_data(sdk), {"rs_kind": "error", "rs_severity": "warning", "rs_message": "low memory"}, "no stack key when none given")
	sdk.track_error("critical", "m".repeat(500), {"stack": "s".repeat(3000)})
	eq(last_data(sdk)["rs_message"].length(), 200, "message cut to 200")
	eq(last_data(sdk)["rs_stack"].length(), 2000, "stack cut to 2000")
	sdk.track_error("info", "x".repeat(200), {"stack": "y".repeat(2000), "event_name": "problem"})
	eq(last_data(sdk)["rs_message"].length(), 200, "200 is kept whole")
	eq(last_data(sdk)["rs_stack"].length(), 2000, "2000 is kept whole")
	eq(last_name(sdk), "problem", "override")

func test_typed_extra_data_reserved_keys_win() -> void:
	var sdk := start()
	var extra := {"level": "castle", "rs_kind": "none", "rs_amount": 1, "rs_currency": "xxx"}
	sdk.track_purchase("iap", "a", 100, "usd", {"data": extra})
	var d := last_data(sdk)
	eq(d["level"], "castle", "caller key kept")
	eq(d["rs_kind"], "purchase", "reserved kind wins")
	eq(d["rs_amount"], 100, "reserved amount wins")
	eq(d["rs_currency"], "USD", "reserved currency wins")
	eq(extra["rs_kind"], "none", "caller's dictionary is not modified")
	sdk.track_error("error", "boom", {"data": {"rs_message": "other", "rs_stack": "kept"}})
	eq(last_data(sdk)["rs_message"], "boom", "reserved message wins")
	eq(last_data(sdk)["rs_stack"], "kept", "unreserved-by-helper caller key survives when helper sets none")

func test_typed_helpers_respect_optout() -> void:
	var sdk := start({"enabled": false})
	sdk.track_purchase("iap", "a", 1, "usd")
	sdk.track_resource("source", "gold", 1)
	sdk.track_progression("start", "w")
	sdk.track_error("error", "e")
	sdk.flush()
	eq(sdk.requests.size(), 0, "no network while off")
	eq(sdk.pending_events.size(), 0, "nothing queued while off")

func test_track_event_at_sets_position() -> void:
	var sdk := start()
	var extra := {"level": "cave_2", "rs_kind": "death", "rs_x": 99, "rs_y": 98}
	sdk.track_event_at("player_died", Vector2(12.5, -3.0), extra)
	eq(last_name(sdk), "player_died", "event name")
	eq(last_data(sdk), {"level": "cave_2", "rs_kind": "death", "rs_x": 12.5, "rs_y": -3.0}, "position set, reserved keys win")
	eq(extra, {"level": "cave_2", "rs_kind": "death", "rs_x": 99, "rs_y": 98}, "caller's dictionary is not modified")
	sdk.track_event_at("spawn", Vector2.ZERO)
	eq(last_data(sdk), {"rs_x": 0.0, "rs_y": 0.0}, "zero is a position and data is optional")
	eq(typeof(last_data(sdk)["rs_x"]), TYPE_FLOAT, "rs_x is a float")
	eq(typeof(last_data(sdk)["rs_y"]), TYPE_FLOAT, "rs_y is a float")

func test_track_event_at_non_finite_sends_no_position() -> void:
	var sdk := start()
	var before := sdk.pending_events.size()
	var bad := [Vector2(NAN, 1.0), Vector2(1.0, NAN), Vector2(INF, 0.0), Vector2(0.0, -INF), Vector2(NAN, INF)]
	for i in bad.size():
		sdk.track_event_at("step", bad[i], {"level": "a", "rs_x": 1, "rs_y": 2})
		eq(last_name(sdk), "step", "still sent for bad case %d" % i)
		eq(last_data(sdk), {"level": "a"}, "no rs_x or rs_y for bad case %d" % i)
	eq(sdk.pending_events.size(), before + bad.size(), "every event is queued")

func test_track_event_at_sends_numbers_and_respects_optout() -> void:
	var sdk := started_with_session()
	sdk.track_event_at("player_died", Vector2(40.0, 7.5), {"level": "yard"})
	sdk.flush()
	var found := false
	for r in sdk.requests:
		if r["path"] != "/track/batch":
			continue
		for e in sdk.events_in(r):
			if e["event"] == "player_died":
				found = true
				eq(float(e["data"]["rs_x"]), 40.0, "rs_x sent")
				eq(float(e["data"]["rs_y"]), 7.5, "rs_y sent")
				check(typeof(e["data"]["rs_x"]) in [TYPE_FLOAT, TYPE_INT], "rs_x is a JSON number")
				eq(e["data"]["level"], "yard", "level sent")
	check(found, "the positioned event was sent in a batch")
	var off := start({"enabled": false})
	off.track_event_at("player_died", Vector2(1.0, 2.0))
	eq(off.pending_events.size(), 0, "nothing queued while off")
	eq(off.requests.size(), 0, "no network while off")

func test_health_off_by_default() -> void:
	var sdk := started_with_session()
	for i in 5:
		sdk._sample_frame(1.0)
	sdk.quit()
	eq(sent_count(sdk, "health") + queued_names(sdk).count("health"), 0, "no health without the performance flag")

func test_health_summary_percentiles() -> void:
	var sdk := start({"performance": true})
	for i in range(1, 101):
		sdk._add_fps_sample(float(i))
	var s := sdk._health_summary()
	eq(s["rs_kind"], "health", "kind")
	eq(s["rs_fps_median"], 50.5, "median of 1..100")
	eq(s["rs_fps_p10"], 10.0, "10th percentile of 1..100")
	eq(s["rs_memory_mb"] if s.has("rs_memory_mb") else -1.0, -1.0, "no memory until a reading was taken")
	eq(s["rs_boot_ms"], 2500, "boot time from the engine tick count at ready")
	var odd := start({"performance": true})
	for v in [30.0, 10.0, 60.0, 20.0, 50.0]:
		odd._add_fps_sample(v)
	var o := odd._health_summary()
	eq(o["rs_fps_median"], 30.0, "median of an odd set")
	eq(o["rs_fps_p10"], 10.0, "p10 of five is the lowest")

func test_health_reservoir_is_bounded() -> void:
	var sdk := start({"performance": true})
	for i in 1000:
		sdk._add_fps_sample(float(i))
	eq(sdk._fps_samples.size(), 600, "at most 600 samples")
	var s := sdk._health_summary()
	eq(s["rs_fps_p10"], 459.0, "oldest were replaced: 400..999 remain")

func test_health_sampled_once_per_second() -> void:
	var sdk := started_with_session({"performance": true})
	var base := sdk.requests.size()
	for i in 4:
		sdk._sample_frame(0.25)
	eq(sdk._fps_samples.size(), 1, "four 0.25 second frames make one reading")
	eq(sdk.pending_events.size(), 0, "sampling queues nothing")
	eq(sdk.requests.size(), base, "and sends nothing")
	sdk._sample_frame(1.0)
	eq(sdk._fps_samples.size(), 2, "a one second frame is a reading")
	eq(sdk._last_memory_mb, 128.0, "memory is read with the sample")
	sdk._sample_frame(0.0)
	eq(sdk._fps_samples.size(), 2, "a zero delta is ignored")

func test_health_one_send_on_quit() -> void:
	var sdk := started_with_session({"performance": true})
	sdk._sample_frame(1.0)
	sdk._sample_frame(0.5)
	sdk._sample_frame(0.5)
	sdk.quit()
	var names := sdk.event_names(sdk.unanswered()[0])
	eq(names, ["health", "game_exited"], "health goes out with the final flush, before game_exited")
	var h: Dictionary = sdk.events_in(sdk.unanswered()[0])[0]["data"]
	eq(h["rs_kind"], "health", "kind")
	eq(h["rs_fps_median"], 1.5, "median fps of 1 and 2")
	eq(h["rs_fps_p10"], 1.0, "p10 fps")
	eq(h["rs_memory_mb"], 128.0, "memory")
	eq(int(h["rs_boot_ms"]), 2500, "boot")
	sdk._send_health_once()
	eq(sent_count(sdk, "health"), 1, "never a second health event in the session")

func test_health_mobile_background_once_per_session() -> void:
	var sdk := started_with_session({"performance": true, "mobile": true, "session_timeout": 60.0})
	sdk._sample_frame(1.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	eq(sent_count(sdk, "health"), 1, "health on background entry")
	sdk.answer_all_ok()
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.answer_all_ok()
	eq(sent_count(sdk, "health"), 1, "a second background in the same session sends none")
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.advance(100.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.advance(100.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.answer_all_ok()
	sdk._sample_frame(1.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.answer_all_ok()
	eq(sent_count(sdk, "health"), 2, "a new session after the timeout sends its own")

func test_health_web_page_hide() -> void:
	var sdk := started_with_session({"performance": true, "web": true})
	sdk._sample_frame(1.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	eq(sdk.event_names(sdk.unanswered()[0]), ["health"], "page hide sends health")
	sdk.answer_all_ok()
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.answer_all_ok()
	eq(sent_count(sdk, "health"), 1, "only once")
	var desk := started_with_session({"performance": true})
	desk._sample_frame(1.0)
	desk.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	desk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	eq(desk.pending_events.size(), 0, "desktop focus loss sends no health")
	eq(desk.unanswered().size(), 0, "and nothing else")

func test_health_no_samples_sends_nothing() -> void:
	var sdk := started_with_session({"performance": true, "mobile": true})
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.quit()
	eq(sent_count(sdk, "health") + queued_names(sdk).count("health"), 0, "no samples, no health event")
	var names := sdk.event_names(sdk.unanswered()[0]) if sdk.unanswered().size() > 0 else []
	check(not names.has("health"), "not in the final flush either")

func _config_doc() -> Dictionary:
	return {"values": {"speed": 3, "hints": false, "rules": {"bonus": 2}}, "experiments": [{"key": "difficulty", "variant": "easy"}], "etag": '"' + "a".repeat(64) + '"'}

func test_config_cache_and_exposure() -> void:
	var sdk := started_with_session()
	var ready: Array = []
	sdk.config_ready.connect(func(source): ready.append(source))
	sdk.fetch_config()
	var req: Dictionary = sdk.unanswered()[0]
	check(req["path"].begins_with("/ingest/config?deviceId="), "existing config endpoint")
	eq(sdk.header(req, "X-API-Key"), sdk.ingest_key, "existing ingest key")
	sdk.fetch_config()
	eq(sdk.unanswered().size(), 1, "concurrent calls deduplicate")
	sdk.answer(200, _config_doc())
	eq(ready, ["network"], "ready signal")
	eq(sdk.get_config("speed", 0), 3, "integer getter accepts whole JSON number")
	eq(sdk.get_config("speed", 0.0), 3.0, "float getter")
	eq(sdk.get_config("hints", true), false, "boolean getter")
	eq(sdk.get_config("speed", "fallback"), "fallback", "no coercion")
	var rules: Dictionary = sdk.get_config("rules", {})
	rules["bonus"] = 99
	eq(sdk.get_config("rules", {})["bonus"], 2.0, "copy isolation")
	sdk.track_event("level", {"rs_exp_difficulty": "forged"})
	eq(sdk.pending_events.back()["data"]["rs_exp_difficulty"], "forged", "a well-formed value the game set is left alone")
	sdk.track_event("level", {"rs_exp_difficulty": "Not Valid!"})
	eq(sdk.pending_events.back()["data"]["rs_exp_difficulty"], "easy", "a malformed value the game set is replaced")
	sdk.fetch_config()
	eq(sdk.header(sdk.unanswered()[0], "If-None-Match"), _config_doc()["etag"], "ETag reused")
	sdk.answer(304, "")
	eq(ready.back(), "cache", "304 cache")
	sdk.fetch_config()
	sdk.answer(0, "")
	eq(sdk.get_config("speed", 0), 3, "offline fallback")
	var empty := _config_doc()
	empty["values"] = {}
	empty["experiments"] = []
	sdk.fetch_config()
	sdk.answer(200, empty)
	sdk.track_event("after")
	check(not sdk.pending_events.back()["data"].has("rs_exp_difficulty"), "stopped experiment cleared")
	eq(sdk.get_config("speed", 0), 0, "removed value cleared")

func test_config_scope_and_consent() -> void:
	var sdk := started_with_session()
	sdk.fetch_config()
	sdk.answer(200, _config_doc())
	var restored := make()
	root.add_child(restored)
	eq(restored.get_config("speed", 0), 3, "persistent cache restored")
	restored.game_version = "different"
	eq(restored.get_config("speed", 0), 0, "different build isolated")
	restored.game_version = sdk.game_version
	restored.ingest_key = "other"
	eq(restored.get_config("speed", 0), 0, "different key isolated")
	sdk.reset_device_id()
	eq(sdk.get_config("speed", 0), 0, "reset identity isolated")
	sdk.set_tracking_enabled(false)
	var before := sdk.requests.size()
	sdk.fetch_config()
	eq(sdk.requests.size(), before, "no request without consent")

func test_config_invalid_and_stale() -> void:
	var sdk := started_with_session()
	for word in ["constructor", "prototype"]:
		var candidate := _config_doc()
		candidate["values"] = {word: 1}
		eq(sdk._valid_config(candidate), false, "reserved config key rejected")
		candidate["values"] = {"nested": {word: 1}}
		eq(sdk._valid_config(candidate), false, "reserved nested key rejected")
		candidate["values"] = {}
		candidate["experiments"] = [{"key": word, "variant": word}]
		eq(sdk._valid_config(candidate), true, "experiment label is a safe string value")
	sdk.fetch_config()
	sdk.answer(200, _config_doc())
	var invalid := _config_doc()
	invalid["experiments"][0]["variant"] = "invalid value"
	sdk.fetch_config()
	sdk.answer(200, invalid)
	eq(sdk.get_config("speed", 0), 3, "malformed response keeps cache")
	var stale: Array = []
	sdk.config_ready.connect(func(source): stale.append(source))
	sdk.fetch_config()
	sdk.reset_device_id()
	sdk.answer(200, _config_doc())
	eq(sdk.get_config("speed", 0), 0, "late old identity discarded")
	eq(stale.size(), 0, "no readiness for stale response")

func test_report_screenshot_retry() -> void:
	var sdk := started_with_session()
	var reports = load("res://RavensightReports.gd").new()
	sdk.add_child(reports)
	var submitted: Array = []
	reports.report_submitted.connect(func(id): submitted.append(id))
	var image := Image.create(2, 2, false, Image.FORMAT_RGB8)
	reports.submit_report("Broken door", image)
	var original: String = sdk.unanswered()[0].body
	var payload = JSON.parse_string(original)
	check(payload.image and payload.bytes > 0 and payload.sha256.length() == 64, "image metadata before reservation")
	sdk.answer(201, {"id": "submission", "status": "pending"})
	sdk.answer(200, {"url": "https://files.ravensight.io/upload", "fields": {"key": "image", "policy": "signed"}})
	var upload: Dictionary = sdk.unanswered()[0]
	eq(upload.headers.size(), 1, "storage only has multipart content type")
	check(upload.body is PackedByteArray, "storage uses binary multipart")
	sdk.answer(503, {})
	eq(reports.last_failure_code, "upload_failed", "a failed upload answer is upload_failed")
	reports.retry_report()
	eq(sdk.unanswered()[0].body, original, "retry preserves client ID timestamp hash and body")
	sdk.answer(201, {"id": "submission", "status": "pending"})
	sdk.answer(200, {"url": "https://files.ravensight.io/upload", "fields": {"key": "image"}})
	sdk.answer(204, {})
	eq(sdk.unanswered()[0].path, "/reports/submission/finalize", "successful upload is finalized")
	sdk.answer(200, {"status": "complete", "reportId": "report"})
	eq(submitted, ["report"], "deduplicated complete receipt emitted")
	eq(reports.last_failure_code, "", "no failure code after success")

func test_report_rejects_unsafe_storage() -> void:
	var sdk := started_with_session()
	var reports = load("res://RavensightReports.gd").new()
	sdk.add_child(reports)
	var failures: Array = []
	reports.report_failed.connect(func(reason): failures.append(reason))
	reports.submit_report("Broken door", Image.create(2, 2, false, Image.FORMAT_RGB8))
	sdk.answer(201, {"id": "submission", "status": "pending"})
	sdk.answer(200, {"url": "http://storage.example/upload", "fields": {"key": "image"}})
	eq(sdk.unanswered().size(), 0, "insecure storage rejected without text fallback")
	eq(failures.size(), 1, "upload failure surfaced")
	eq(reports.last_failure_code, "invalid_upload", "plain http is a refused address")
	sdk.session_token = "changed"
	reports.retry_report()
	eq(sdk.unanswered().size(), 0, "retry cannot rebind to another session")
	eq(failures.size(), 2, "scope change surfaced")
	eq(reports.last_failure_code, "report_session_changed", "scope change has its code")

## tests/upload-host-vectors.json is copied unchanged from the platform repo's
## docs/files-domain/upload-host-vectors.json (upload host check, version 1).
func _upload_vectors() -> Dictionary:
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://tests/upload-host-vectors.json"))
	return doc if doc is Dictionary else {}

func test_upload_host_vectors() -> void:
	var doc := _upload_vectors()
	check(int(doc.get("version", 0)) == 1, "the fixture is check version 1")
	check(doc.get("cases") is Array and doc["cases"].size() >= 40, "the fixture loads with its cases")
	if not doc.get("cases") is Array:
		return
	var reports = load("res://RavensightReports.gd")
	var legacy := [str(doc["testLegacyHostSha256"])]
	for c in doc["cases"]:
		eq(reports.upload_url_allowed(c["url"], doc["allowedHosts"], legacy), bool(c["ok"]), "vector '%s'" % c["name"])

func test_upload_host_length_limit() -> void:
	var doc := _upload_vectors()
	var reports = load("res://RavensightReports.gd")
	var limit := int(doc.get("maxLength", 0))
	eq(limit, 8192, "the fixture names the length limit")
	var prefix := "https://files.ravensight.io/"
	var at_limit := prefix + "a".repeat(limit - prefix.length())
	eq(at_limit.length(), limit, "the long address is exactly the limit")
	check(reports.upload_url_allowed(at_limit), "an address of exactly the limit is allowed")
	check(not reports.upload_url_allowed(at_limit + "a"), "one character over the limit is refused")
	check(not reports.upload_url_allowed(null), "a missing address is refused")
	check(not reports.upload_url_allowed(42), "an address that is not text is refused")

func test_upload_host_built_in_lists() -> void:
	var doc := _upload_vectors()
	var reports = load("res://RavensightReports.gd")
	eq(reports.UPLOAD_HOSTS, doc.get("allowedHosts"), "built-in allowed hosts match the fixture")
	eq(reports.LEGACY_UPLOAD_HOST_SHA256, doc.get("legacyHostSha256"), "built-in legacy digests match the fixture")
	check(reports.upload_url_allowed("https://files.ravensight.io/reports/"), "the defaults allow our host")
	check(not reports.upload_url_allowed("https://" + str(doc.get("testLegacyHost", "")) + "/"), "the test legacy host is not built in")

## A grant naming a host outside the check: the storage request is never made
## and the existing upload failure is reported.
func test_report_refused_upload_host_sends_nothing() -> void:
	for url in ["https://files.ravensight.io.example.com/upload", "https://example.com@files.ravensight.io/", "https://storage.example/upload"]:
		var sdk := started_with_session()
		var reports = load("res://RavensightReports.gd").new()
		sdk.add_child(reports)
		var failures: Array = []
		reports.report_failed.connect(func(reason): failures.append(reason))
		reports.submit_report("Broken door", Image.create(2, 2, false, Image.FORMAT_RGB8))
		sdk.answer(201, {"id": "submission", "status": "pending"})
		var before := sdk.requests.size()
		sdk.answer(200, {"url": url, "fields": {"key": "image"}})
		eq(sdk.requests.size(), before, "no storage request for %s" % url)
		eq(sdk.unanswered().size(), 0, "nothing waiting for %s" % url)
		eq(failures, ["Screenshot upload failed. Retry or send text only."], "the upload failure is surfaced for %s" % url)
		eq(reports.last_failure_code, "invalid_upload", "a refused address is invalid_upload for %s" % url)
		root.remove_child(sdk)
		sdk.free()

## A 3xx answer to the storage form is a failed upload, never finalized.
func test_report_upload_redirect_is_a_failure() -> void:
	var sdk := started_with_session()
	var reports = load("res://RavensightReports.gd").new()
	sdk.add_child(reports)
	var failures: Array = []
	reports.report_failed.connect(func(reason): failures.append(reason))
	reports.submit_report("Broken door", Image.create(2, 2, false, Image.FORMAT_RGB8))
	sdk.answer(201, {"id": "submission", "status": "pending"})
	sdk.answer(200, {"url": "https://files.ravensight.io/upload", "fields": {"key": "image"}})
	var before := sdk.requests.size()
	sdk.answer(302, "", ["Location: https://example.com/elsewhere"])
	eq(sdk.requests.size(), before, "the redirect is not followed and nothing is finalized")
	eq(failures, ["Screenshot upload failed. Retry or send text only."], "a redirect is a failed upload")
	eq(reports.last_failure_code, "upload_failed", "a redirect answer is upload_failed")

## Every request, the storage upload included, is made by an HTTPRequest that
## follows no redirect.
func test_requests_never_follow_redirects() -> void:
	var sdk := make()
	var http: HTTPRequest = sdk._new_http_request()
	eq(http.max_redirects, 0, "redirects are never followed")
	http.free()
	sdk.free()

# --- automatic error capture ----------------------------------------------------

## True on an engine with the Logger API. Tests that need the real hook
## skip their engine checks on older 4.x, where capture is unavailable.
func logger_engine() -> bool:
	var v := Engine.get_version_info()
	return int(v["major"]) > 4 or (int(v["major"]) == 4 and int(v["minor"]) >= 5)

## Started, with the settings answer carrying `capture` as errorCapture.
func started_with_capture(capture: Variant = null, props: Dictionary = {}) -> Fake:
	var sdk := start(props)
	var settings := {"trackingEnabled": true}
	if capture != null:
		settings["errorCapture"] = capture
	sdk.answer(200, settings)
	sdk.answer_all_ok()
	return sdk

## A _log_error() call as the Logger buffers it.
func logged(message: String, type: int = 2, frames: Array = [["do_thing", "res://game/player.gd", 12]], extra: Dictionary = {}) -> Dictionary:
	var e := {"kind": "error", "function": "do_thing", "file": "res://game/player.gd", "line": 12, "code": message, "rationale": "", "type": type, "frames": frames, "own": false, "ms": 3000}
	e.merge(extra, true)
	return e

func queued_errors(sdk: Fake) -> Array:
	return sdk.pending_events.filter(func(e): return e["data"].get("rs_kind") == "error").map(func(e): return e["data"])

func test_error_capture_waits_for_settings() -> void:
	var sdk := start()
	eq(sdk.is_error_capture_active(), logger_engine(), "installed before the settings answer, to hold boot errors")
	eq(sdk.paths(), ["/settings"], "installing makes no request of its own")
	sdk.answer(200, {"trackingEnabled": true})
	eq(sdk.is_error_capture_active(), logger_engine(), "still installed once settings answer, absent errorCapture means on")
	sdk.answer_all_ok()
	var other := start()
	other.answer(500, {})
	eq(other.is_error_capture_active(), logger_engine(), "a failed settings check leaves it installed, holding")
	check(not other._error_settings_known, "and decides nothing about the switch")

func test_error_capture_needs_key_consent_and_enabled() -> void:
	var nokey := start({"ingest_key": ""})
	nokey.advance(10.0)
	check(not nokey.is_error_capture_active(), "no key: nothing installed")
	nokey.queue_free()
	root.remove_child(nokey)
	var optin := start({"consent": "opt_in"})
	optin.advance(10.0)
	check(not optin.is_error_capture_active(), "opt_in without a yes: nothing installed")
	eq(optin.requests.size(), 0, "and no request")
	root.remove_child(optin)
	optin.free()
	var off := start({"enabled": false})
	check(not off.is_error_capture_active(), "enabled = false: nothing installed")
	off.set_enabled(true)
	off.answer_all_ok()
	eq(off.is_error_capture_active(), logger_engine(), "installed once enabled and the settings answer")

func test_error_capture_server_switch() -> void:
	var sdk := started_with_capture({"enabled": false, "trail": true})
	check(not sdk.is_error_capture_active(), "the game's switch off: removed")
	push_error("switched off")
	sdk.advance(0.0)
	eq(queued_errors(sdk), [], "nothing captured")
	# A session answer that says on turns it on; one that omits it changes nothing.
	sdk._apply_error_capture_settings({"token": "t"}, false)
	check(not sdk.is_error_capture_active(), "an answer without errorCapture keeps it off")
	sdk._apply_error_capture_settings({"errorCapture": {"enabled": true}}, false)
	eq(sdk.is_error_capture_active(), logger_engine(), "an answer with enabled true installs it")
	sdk._apply_error_capture_settings({"errorCapture": {"enabled": false}}, false)
	check(not sdk.is_error_capture_active(), "and enabled false removes it")

func test_error_capture_game_opt_out() -> void:
	var sdk := started_with_capture(null, {"error_capture": false})
	check(not sdk.is_error_capture_active(), "error_capture = false: nothing installed")
	sdk.set_error_capture(true)
	eq(sdk.is_error_capture_active(), logger_engine(), "set_error_capture(true) installs it")
	sdk.set_error_capture(false)
	check(not sdk.is_error_capture_active(), "set_error_capture(false) removes it")

func test_error_capture_unsupported_engine() -> void:
	var sdk := make()
	sdk.logger_supported = false
	root.add_child(sdk)
	sdk.answer_all_ok()
	check(not sdk.is_error_capture_active(), "unavailable before Godot 4.5")
	check(sdk._logged_once.has("error_capture_unavailable"), "one line says so")
	sdk.track_error("error", "manual still works")
	eq(queued_errors(sdk).size(), 1, "track_error still queues")

func test_push_error_and_warning_captured() -> void:
	if not logger_engine():
		return
	var sdk := started_with_capture()
	push_error("door 42 failed to open")
	push_warning("low ammo")
	sdk.advance(0.0)
	var errors := queued_errors(sdk)
	eq(errors.size(), 2, "one event each")
	if errors.size() != 2:
		return
	eq(errors[0]["rs_source"], "log", "push_error is a log capture")
	eq(errors[0]["rs_severity"], "error", "push_error is an error, matching its type")
	eq(errors[0]["rs_error_type"], "ERROR", "error type from the Logger enum")
	eq(errors[0]["rs_message"], "door 42 failed to open", "message")
	check(str(errors[0].get("rs_stack", "")).begins_with("at test_push_error_and_warning_captured (res://tests/run.gd:"), "stack from the script backtrace: " + str(errors[0].get("rs_stack", "")))
	eq(errors[1]["rs_error_type"], "WARNING", "push_warning")
	eq(errors[1]["rs_severity"], "warning", "push_warning stays a warning")
	check(not errors[0].has("rs_trail"), "no trail while the switch is off")
	eq(sdk.pending_events[sdk.pending_events.size() - 1]["event"], "error", "default event name")

func test_script_error_mapping() -> void:
	var sdk := started_with_capture()
	sdk._capture_logged_error(logged("Invalid access to property or key 'foo' on a base object of type 'Nil'.", 2, [["bad", "res://game/player.gd", 14], ["_ready", "res://game/main.gd", 3]]))
	var d: Dictionary = queued_errors(sdk)[0]
	eq(d["rs_source"], "uncaught", "a script error is uncaught")
	eq(d["rs_severity"], "error", "and an error")
	eq(d["rs_error_type"], "SCRIPT", "type")
	eq(d["rs_stack"], "at bad (res://game/player.gd:14)\nat _ready (res://game/main.gd:3)", "frames, most recent first")
	# A release build without call stack tracking: the place from the call.
	sdk._capture_logged_error(logged("other failure", 2, []))
	eq(queued_errors(sdk)[1]["rs_stack"], "at do_thing (res://game/player.gd:12)", "fallback frame")
	# An engine error with a rationale prefers it, and has no stack without frames.
	sdk._capture_logged_error(logged("Condition \"x\" is true.", 0, [], {"rationale": "Texture missing", "file": "scene/main/node.cpp"}))
	var e: Dictionary = queued_errors(sdk)[2]
	eq(e["rs_message"], "Texture missing", "rationale wins")
	check(not e.has("rs_stack"), "no in-app frame, no stack")
	sdk._capture_logged_error(logged("shader broke", 3, []))
	eq(queued_errors(sdk)[3]["rs_error_type"], "SHADER", "shader errors are log captures")

func test_error_from_another_thread() -> void:
	if not logger_engine():
		return
	var sdk := started_with_capture()
	var t := Thread.new()
	t.start(func(): push_error("worker fell over"))
	t.wait_to_finish()
	eq(queued_errors(sdk).size(), 0, "nothing queued from the other thread")
	sdk.advance(0.0)
	eq(queued_errors(sdk).map(func(d): return d["rs_message"]), ["worker fell over"], "queued on the main thread")

func test_sdk_own_lines_never_captured() -> void:
	var sdk := started_with_capture({"enabled": true, "trail": true})
	if logger_engine():
		push_warning("Ravensight: something of the SDK's own")
		print("Ravensight: session ready")
		# An SDK request failure logs its own warning.
		sdk.track_event("x")
		sdk.flush()
		sdk.answer(500, {})
		sdk.advance(0.0)
	sdk._capture_logged_error(logged("busy", 0, [], {"own": true}))
	sdk._capture_logged_error(logged("inside the SDK", 0, [["_send", "res://Ravensight.gd", 700]]))
	sdk._capture_logged_error(logged("inside the SDK", 2, [], {"file": "res://addons/rs/Ravensight.gd"}))
	eq(queued_errors(sdk), [], "never captured")
	for line in sdk._trail:
		check(not str(line).contains("Ravensight"), "never in the trail: " + str(line))

func test_error_caps_per_key_and_session() -> void:
	var sdk := started_with_capture()
	for i in 5:
		sdk._capture_logged_error(logged("enemy %d not found" % i))
	eq(queued_errors(sdk).size(), 3, "3 per dedupe key (numbers are templated)")
	for i in 60:
		sdk.advance(20.0)
		sdk._capture_logged_error(logged("distinct failure %s" % char(65 + i % 26) + char(65 + i / 26)))
	eq(queued_errors(sdk).size(), 30, "30 per session")

func test_error_token_bucket() -> void:
	var sdk := started_with_capture()
	var letters := "ABCDEFGHIJ"
	for i in 8:
		sdk._capture_logged_error(logged("failure " + letters[i]))
	eq(queued_errors(sdk).size(), 6, "6 at once")
	sdk.advance(10.0)
	sdk._capture_logged_error(logged("failure I"))
	sdk._capture_logged_error(logged("failure J"))
	eq(queued_errors(sdk).size(), 7, "one more 10 seconds later")

func test_trail_off_by_default() -> void:
	var sdk := started_with_capture()
	if sdk._error_logger != null:
		eq(sdk._error_logger.get("want_messages"), false, "printed lines are not even buffered")
	sdk.track_event("level_start")
	sdk._capture_logged_error(logged("boom"))
	eq(sdk._trail, [], "no ring")
	check(not queued_errors(sdk)[0].has("rs_trail"), "no trail sent")

func test_trail_when_switch_on() -> void:
	if not logger_engine():
		return
	var sdk := started_with_capture({"enabled": true, "trail": true})
	print("opened the door for test@example.com")
	sdk.track_event("level_start", {"secret": "not in the trail"})
	sdk.advance(0.0)
	sdk._capture_logged_error(logged("boom"))
	var trail := str(queued_errors(sdk)[0].get("rs_trail", ""))
	var lines := trail.split("\n")
	eq(lines.size(), 2, "two lines, oldest first")
	var re := RegEx.new()
	re.compile("^\\+\\d+ info opened the door for \\[email\\]$")
	check(re.search(lines[0]) != null, "printed line, scrubbed: " + lines[0])
	check(lines[1].ends_with(" event level_start"), "tracked event name only: " + lines[1])
	check(not trail.contains("secret"), "never event data")

func test_trail_ring_and_caps() -> void:
	var sdk := started_with_capture({"enabled": true, "trail": true})
	if not sdk.is_error_capture_active():
		return
	for i in 30:
		sdk._trail_add(sdk._session_start_ms + i, "info", "line %d %s" % [i, "x".repeat(200)])
	eq(sdk._trail.size(), 20, "a ring of 20")
	check(sdk._trail.all(func(l): return str(l).length() <= 120), "each line at most 120")
	check(str(sdk._trail[0]).begins_with("+10 info line 10 "), "oldest dropped first")
	var text := sdk._trail_text()
	check(text.length() <= 1500, "joined at most 1500")
	check(text.ends_with(str(sdk._trail[19])), "the newest line is kept")
	for i in 12:
		sdk.advance(20.0)
		sdk._capture_logged_error(logged("trail failure %s" % "ABCDEFGHIJKL"[i]))
	var with_trail := queued_errors(sdk).filter(func(d): return d.has("rs_trail")).size()
	eq(with_trail, 10, "10 trails a session")

func test_error_scrub_rules() -> void:
	var sdk := make()
	var cases := {
		"mail me at a.b@example.com": "mail me at [email]",
		"Authorization: Bearer abc.def-123": "Authorization: [token]",
		"jwt eyJhbGciOi.eyJzdWIiOiIx.c2lnbmF0dXJl here": "jwt [token] here",
		"key gt_live_abc123 leaked": "key [token] leaked",
		"blob " + "a1".repeat(20): "blob [token]",
		"from 192.168.1.20 now": "from [ip] now",
		"v6 fe80::1ff:fe23:4567:890a end": "v6 [ip] end",
		"at 12:30:45 sharp": "at 12:30:45 sharp",
		"open /Users/jacob/game/save.dat": "open ~/game/save.dat",
		"open /home/jacob/save.dat": "open ~/save.dat",
		"open C:\\Users\\Jacob\\save.dat": "open ~\\save.dat",
		"GET https://api.example.com/v1/x?token=1#frag failed": "GET https://api.example.com/v1/x failed",
		"res://game/player.gd:12": "res://game/player.gd:12",
		"at handle_the_very_long_inventory_update_request (res://a.gd:3)": "at handle_the_very_long_inventory_update_request (res://a.gd:3)",
		"res://addons/inventory_system2/ui/inventory_slot.gd:42": "res://addons/inventory_system2/ui/inventory_slot.gd:42",
		"at f (res://addons/inventory_system2/ui/panels/inventory_slot_view.gd:7)": "at f (res://addons/inventory_system2/ui/panels/inventory_slot_view.gd:7)",
		"key abcdefghijklmnopqrstuvwxyz0123456789 end": "key [token] end",
	}
	for input in cases:
		eq(sdk._scrub(input), cases[input], "scrub '%s'" % input)
	eq(sdk._message_template("enemy 12 at 0x1f 'goblin' id 0123456789abcdef"), "enemy <n> at <n>x<n>f <str> id <hex>", "template")
	sdk.free()

func test_errors_never_jump_gameplay() -> void:
	var sdk := started_with_capture(null, {"max_queue_size": 4})
	for i in 4:
		sdk.track_event("play_%d" % i)
	sdk._capture_logged_error(logged("too late"))
	eq(queued_names(sdk), ["play_0", "play_1", "play_2", "play_3"], "a capture never evicts gameplay")
	sdk.pending_events.clear()
	sdk._capture_logged_error(logged("first"))
	sdk.track_event("play_a")
	sdk.track_event("play_b")
	sdk.track_event("play_c")
	sdk.track_event("play_d")
	eq(queued_names(sdk), ["play_a", "play_b", "play_c", "play_d"], "a queued capture goes before any gameplay event")
	sdk.pending_events.clear()
	sdk.track_event("play_e")
	sdk._capture_logged_error(logged("second"))
	eq(queued_names(sdk), ["play_e", "error"], "captures queue behind gameplay")

func test_batch_413_splits_like_400() -> void:
	var sdk := started_with_capture()
	for i in 4:
		sdk.track_event("e%d" % i)
	sdk.flush()
	sdk.answer(413, {"error": "payload_too_large"})
	eq(sdk._split_batch_size, 2, "split in half")
	sdk.answer(413, {})
	sdk.answer(413, {})
	eq(signal_args("flush_failed").has("http_413"), true, "the single refused event is dropped")
	sdk.answer_all_ok()
	eq(sdk.pending_events.size(), 0, "the rest delivered, nothing retried as is")

func test_error_capture_removed_on_optout_and_kill() -> void:
	var sdk := started_with_capture()
	sdk.set_tracking_enabled(false)
	check(not sdk.is_error_capture_active(), "removed on opt-out")
	sdk.set_tracking_enabled(true)
	eq(sdk.is_error_capture_active(), logger_engine(), "back on opt-in (settings already read)")
	sdk.set_enabled(false)
	check(not sdk.is_error_capture_active(), "removed when the game turns the SDK off")
	var killed := start()
	killed.answer(200, {"trackingEnabled": false})
	check(not killed.is_error_capture_active(), "never installed under the kill switch")
	var other := started_with_capture()
	root.remove_child(other)
	check(not other.is_error_capture_active(), "removed when the node leaves the tree")
	other.free()

func test_manual_track_error_with_switch_off() -> void:
	var sdk := started_with_capture({"enabled": false})
	sdk.track_error("error", "manual 1")
	var d: Dictionary = queued_errors(sdk)[0]
	eq(d["rs_message"], "manual 1", "manual track_error always queues")
	check(not d.has("rs_source"), "and carries no automatic source")

func test_boot_errors_held_then_sent() -> void:
	var sdk := start()
	for i in 7:
		sdk._capture_logged_error(logged("boot failure %s" % "ABCDEFG"[i]))
	eq(queued_errors(sdk), [], "nothing queued before the answer")
	eq(sdk._held_errors.size(), 5, "at most 5 held")
	sdk.answer(200, {"trackingEnabled": true, "errorCapture": {"enabled": true}})
	eq(queued_errors(sdk).map(func(d): return d["rs_message"]), ["boot failure A", "boot failure B", "boot failure C", "boot failure D", "boot failure E"], "the held 5 are queued once capture is on")
	eq(sdk._held_errors, [], "and no longer held")
	if logger_engine():
		push_error("real boot error")
		var fresh := start()
		push_error("real boot error")
		fresh.advance(0.0)
		eq(fresh._held_errors.size(), 1, "a real push_error before the answer is held")
		fresh.answer(500, {})
		eq(fresh._held_errors.size(), 1, "a failed settings check keeps it held")
		eq(queued_errors(fresh).size(), 0, "not sent yet")
		fresh.answer(201, {"token": "t", "expiresIn": 86400})
		eq(queued_errors(fresh).size(), 1, "the session answer (absent errorCapture means on) sends it")

func test_boot_errors_discarded_when_switch_off() -> void:
	var sdk := start()
	sdk._capture_logged_error(logged("boot failure"))
	eq(sdk._held_errors.size(), 1, "held")
	sdk.answer(200, {"trackingEnabled": true, "errorCapture": {"enabled": false}})
	eq(sdk._held_errors, [], "discarded")
	check(not sdk.is_error_capture_active(), "and the hook removed")
	sdk.answer_all_ok()
	eq(sent_count(sdk, "error"), 0, "never sent")
	var opted := start({"error_capture": false})
	check(not opted.is_error_capture_active(), "error_capture = false: not even installed for boot")

func test_boot_errors_cleared_on_optout_and_kill() -> void:
	var killed := start()
	killed._capture_logged_error(logged("boot failure"))
	eq(killed._held_errors.size(), 1, "held")
	killed.answer(200, {"trackingEnabled": false})
	eq(killed._held_errors, [], "the kill switch drops them")
	check(not killed.is_error_capture_active(), "and removes the hook")
	eq(killed.pending_events.size(), 0, "nothing queued")
	var sdk := start()
	sdk._capture_logged_error(logged("boot failure"))
	eq(sdk._held_errors.size(), 1, "held")
	sdk.set_tracking_enabled(false)
	eq(sdk._held_errors, [], "opt-out drops held errors")
	check(not sdk.is_error_capture_active(), "and removes the hook")

func test_boot_errors_wait_for_session_after_settings_429() -> void:
	var sdk := start()
	sdk._capture_logged_error(logged("boot failure"))
	sdk.answer(429, {}, ["Retry-After: 5"])
	eq(sdk._held_errors.size(), 1, "still held: no answer says on yet")
	sdk.advance(6.0)
	sdk.answer(201, {"token": "t", "expiresIn": 86400})
	eq(sdk._held_errors, [], "released by the session answer")
	eq(queued_errors(sdk).size(), 1, "and queued once")

func test_tests_never_reach_the_network() -> void:
	var sdk := make()
	sdk.api_url = "https://api.ravensight.io"
	sdk._send("GET", "/settings", [], "", func(_c, _h, _b): pass)
	eq(sdk.network_attempts, [], "the fake transport never reaches the real one")
	sdk._send_http("GET", "/settings", [], "", func(_c, _h, _b): pass)
	eq(sdk.network_attempts, ["GET /settings"], "and the real one is replaced too")
	sdk.free()

func test_sdk_network_errors_skipped_while_in_flight() -> void:
	var sdk := started_with_capture()
	var net := logged("Connection error", 0, [], {"file": "scene/main/http_request.cpp", "function": "_update_connection"})
	var tls := logged("TLS handshake error: -9984", 0, [], {"file": "modules/mbedtls/tls_context_mbedtls.cpp"})
	sdk._request_started()
	sdk._capture_logged_error(net.merged({"net": true}))
	sdk._capture_logged_error(tls.merged({"net": true}))
	eq(queued_errors(sdk), [], "engine network errors during an SDK request are the SDK's own")
	sdk._request_finished()
	sdk._capture_logged_error(net.merged({"net": false}))
	eq(queued_errors(sdk).size(), 1, "with no SDK request in flight they are the game's")
	if not logger_engine() or sdk._error_logger == null:
		return
	# Through the real Logger object: the in-flight flag is read at log time.
	var none: Array[ScriptBacktrace] = []
	sdk._request_started()
	sdk._error_logger.call("_log_error", "_update_connection", "scene/main/http_request.cpp", 10, "Connection refused", "", false, 0, none)
	sdk._request_finished()
	sdk.advance(0.0)
	eq(queued_errors(sdk).size(), 1, "a faked _log_error while in flight is skipped")
	sdk._error_logger.call("_log_error", "_update_connection", "scene/main/http_request.cpp", 10, "Connection refused", "", false, 0, none)
	sdk.advance(0.0)
	eq(queued_errors(sdk).size(), 2, "one logged after the request finished is the game's")

func test_logger_compile_failure_tried_once() -> void:
	var sdk := make()
	sdk.fail_logger_compile = true
	root.add_child(sdk)
	sdk.answer_all_ok()
	sdk.set_error_capture(false)
	sdk.set_error_capture(true)
	sdk.set_tracking_enabled(false)
	sdk.set_tracking_enabled(true)
	sdk._update_error_capture()
	check(not sdk.is_error_capture_active(), "not installed")
	if logger_engine():
		eq(sdk.compile_attempts, 1, "compiled once, never retried")
		check(sdk._logged_once.has("error_capture_unavailable"), "logged once")

func test_boot_errors_dropped_on_exit() -> void:
	var sdk := start()
	sdk._capture_logged_error(logged("boot failure"))
	sdk.answer(500, {})
	eq(sdk._held_errors.size(), 1, "held through a failed settings check")
	root.remove_child(sdk)
	eq(sdk._held_errors, [], "discarded unsent on shutdown")
	eq(sent_count(sdk, "error"), 0, "never sent")
	sdk.free()

func test_printed_lines_never_evict_errors() -> void:
	if not logger_engine():
		return
	var sdk := started_with_capture({"enabled": true, "trail": true})
	for i in 100:
		print("chatty line %d" % i)
	push_error("the real problem")
	sdk.advance(0.0)
	eq(queued_errors(sdk).map(func(d): return d["rs_message"]), ["the real problem"], "the error survives a flood of printed lines")
	var trail := str(queued_errors(sdk)[0].get("rs_trail", ""))
	var lines := trail.split("\n")
	eq(lines.size(), 20, "a full trail of buffered lines")
	check(lines[19].contains(" info chatty line "), "oldest first, the newest printed line last: " + lines[19])
	check(sdk._error_logger.call("drain").is_empty(), "the buffers are empty after the drain")

## tests/scrub-vectors.json is copied unchanged from the platform repo's
## docs/errors/scrub-vectors.json: the server and every SDK must agree.
func test_shared_scrub_vectors() -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://tests/scrub-vectors.json"))
	check(doc is Dictionary and doc.get("cases") is Array and doc["cases"].size() == 132, "the fixture loads with exactly 132 cases")
	check(doc is Dictionary and int(doc.get("version", 0)) == 8, "the fixture is contract version 8")
	if not doc is Dictionary:
		return
	var sdk := make()
	for c in doc["cases"]:
		eq(sdk._scrub(str(c["in"])), str(c["out"]), "vector '%s'" % c["name"])
		eq(sdk._scrub(sdk._scrub(str(c["in"]))), sdk._scrub(str(c["in"])), "vector '%s' is idempotent" % c["name"])
		eq(sdk._scrub(str(c["out"])), str(c["out"]), "vector '%s' output scrubs to itself" % c["name"])
	sdk.free()

func test_scrub_cuts_long_input_fast() -> void:
	var sdk := make()
	for blob in ["a1/".repeat(66667), "a".repeat(200000), "/ab1".repeat(50000), "a/b.c".repeat(40000), "1:".repeat(100000), "x@".repeat(100000), "https://u:p@".repeat(20000)]:
		var started := Time.get_ticks_msec()
		var out := sdk._scrub(blob, MAX_STACK)
		var took := Time.get_ticks_msec() - started
		check(took < 1000, "200,000 characters scrub fast (%d ms)" % took)
		check(out.length() <= MAX_STACK, "the result is cut to the limit")
	eq(sdk._scrub("m ".repeat(250), 200).length(), 200, "cut to the field limit after scrubbing")
	# Cut to 4 times the limit before scrubbing: a token past it is never read.
	eq(sdk._scrub("ok " + "x ".repeat(450) + " gt_live_abc", 200), "ok " + "x ".repeat(98) + "x", "input past 4 times the limit is dropped first")
	sdk.free()

const MAX_STACK := 2000

## Contract version 8: every rule is linear. Each `timing` case in the shared
## vectors file is scrubbed whole (no cut) within its time limit. The length
## is counted in UTF-16 code units, like the server.
func test_shared_scrub_timing() -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://tests/scrub-vectors.json"))
	check(doc is Dictionary and doc.get("timing") is Dictionary and doc["timing"].get("cases") is Array and doc["timing"]["cases"].size() == 51, "the fixture has exactly 51 timing cases")
	if not (doc is Dictionary and doc.get("timing") is Dictionary):
		return
	var timing: Dictionary = doc["timing"]
	var length := int(timing["length"])
	var max_ms := int(timing["max_ms"])
	var sdk := make()
	for c in timing["cases"]:
		var unit := str(c["repeat"])
		var units := 0
		for i in unit.length():
			units += 2 if unit.unicode_at(i) > 0xFFFF else 1
		var input := str(c["prefix"]) + unit.repeat(ceili(float(length) / units)) + str(c["suffix"])
		var started := Time.get_ticks_msec()
		var out := sdk._scrub(input, input.length() + 16)
		var took := Time.get_ticks_msec() - started
		check(took < max_ms, "timing '%s' scrubs in %d ms (limit %d)" % [c["name"], took, max_ms])
		if OS.get_environment("SCRUB_TIMING_LOG") != "":
			print("timing %s %d ms" % [c["name"], took])
		check(out is String, "timing '%s' returns text" % c["name"])
	sdk.free()

# --- delivery contract: persisted queue, origin, signing, gzip, refusals -------

const ORIGIN_A := {"session": "ses_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "build": "1.0.0", "platform": "macOS", "stamp": "o1.aaa.bbb"}
const ORIGIN_B := {"session": "ses_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "build": "1.1.0", "platform": "macOS", "stamp": "o1.ccc.ddd"}

func _queue_file(sdk: Fake) -> String:
	return "ravensight/queue-%s.json" % Fake.fnv1a64_hex(sdk.ingest_key)

func _queue_doc(sdk: Fake) -> Variant:
	var text := _read(_queue_file(sdk))
	return JSON.parse_string(text) if not text.is_empty() else null

## Started, settings on, a session that answers with `answer_extra` merged in.
func started_with_origin(origin: Dictionary, extra: Dictionary = {}, props: Dictionary = {}) -> Fake:
	var sdk := start(props)
	sdk.answer(200, {"trackingEnabled": true})
	var answer := {"token": "tok_o", "expiresIn": 86400, "origin": origin}
	answer.merge(extra, true)
	sdk.answer(201, answer)
	return sdk

func _vectors() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://tests/delivery-vectors.json"))

## {repeat, count} in a vector is the string repeated count times.
func _expand(value: Variant) -> Variant:
	if value is Dictionary and value.has("repeat"):
		return str(value["repeat"]).repeat(int(value["count"]))
	if value is Dictionary:
		var out := {}
		for k in value:
			out[k] = _expand(value[k])
		return out
	return value

func test_fnv_queue_file_name() -> void:
	eq(Fake.fnv1a64_hex(""), "cbf29ce484222325", "FNV-1a 64 of the empty string")
	eq(Fake.fnv1a64_hex("a"), "af63dc4c8601ec8c", "FNV-1a 64 of a")
	eq(Fake.fnv1a64_hex("gt_live_test"), "094acf328fe638e2", "FNV-1a 64 of the test key")
	eq(Fake.fnv1a64_hex("gt_pub_é"), "853d257447c0bc87", "hashed over UTF-8 bytes")
	var sdk := start()
	eq(sdk._queue_path(), "user://ravensight/queue-094acf328fe638e2.json", "one file per key, named by the hash")

func test_queue_persisted_with_origin_and_replayed() -> void:
	var one := started_with_origin(ORIGIN_A, {"signing": {"algorithm": "HMAC-SHA256", "version": 1, "secret": "s3cret-value", "serverTime": 1800000000}})
	one.track_event("pickup", {"n": 1})
	one._persist_queue()
	var doc = _queue_doc(one)
	check(doc is Dictionary, "the queue is on disk")
	eq(doc["version"], 2.0, "format version 2")
	eq(doc["groups"].size(), 1, "one session, one group")
	eq(doc["groups"][0]["origin"], ORIGIN_A, "the origin as received")
	eq(doc["groups"][0]["events"].map(func(e): return e["event"]), ["game_started", "pickup"], "both events")
	check(not _read(_queue_file(one)).contains("s3cret-value"), "the signing secret is never written")
	check(not _read(_queue_file(one)).contains("tok_o"), "the session token is not written")
	var first_ids: Array = doc["groups"][0]["events"].map(func(e): return e["data"]["rs_event_id"])
	var pickup_ts = doc["groups"][0]["events"][1]["timestamp"]
	# The process dies; the next launch opens a new session.
	root.remove_child(one)
	one.free()
	var two := started_with_origin(ORIGIN_B)
	var batch: Array = two.events_in(two.unanswered()[0])
	eq(batch.map(func(e): return e["event"]), ["game_started", "game_started", "pickup"], "this run's game_started, then the old run's events")
	eq(batch[0].has("origin"), false, "this session's events carry no origin")
	eq(batch[1].get("origin"), ORIGIN_A, "an earlier session's event carries its origin verbatim")
	eq(batch[2].get("origin"), ORIGIN_A, "on every event of the group")
	eq([batch[1]["data"]["rs_event_id"], batch[2]["data"]["rs_event_id"]], first_ids, "the same rs_event_id on the resend")
	eq(batch[2]["timestamp"], pickup_ts, "the original timestamp")
	for e in batch:
		for k in e.keys():
			check(k in ["event", "data", "timestamp", "origin"], "only the four wire fields: %s" % k)
	two.answer(202, {"accepted": 3})
	eq(_read(_queue_file(two)), "", "delivered: the file is gone")

func test_queue_kept_until_2xx_and_removal_saved_first() -> void:
	var sdk := started_with_origin(ORIGIN_A)
	sdk.answer(202, {})
	sdk.answer(304, "")
	sdk.track_event("a")
	sdk.track_event("b")
	sdk._persist_queue()
	sdk.flush()
	sdk.answer(500, {"error": "internal_error"})
	eq(_queue_doc(sdk)["groups"][0]["events"].size(), 2, "a 5xx keeps the events on disk")
	sdk.advance(10.0)
	sdk.answer(429, {"error": "rate_limited"}, ["Retry-After: 5"])
	eq(_queue_doc(sdk)["groups"][0]["events"].size(), 2, "a 429 keeps them")
	sdk.advance(5.0)
	sdk.answer(202, {})
	eq(_queue_doc(sdk), null, "a 2xx removes them and saves the removal")

func test_queue_file_unreadable_or_old_version() -> void:
	var probe := make()
	var name := "ravensight/queue-%s.json" % Fake.fnv1a64_hex(probe.ingest_key)
	probe.free()
	for text in ["not json", "{\"version\": 9, \"groups\": []}", "[]", "{\"version\": 2}"]:
		_clean_storage()
		_write(name, text)
		var sdk := start()
		eq(queued_names(sdk), ["game_started"], "an unusable file is an empty queue: %s" % text)
		root.remove_child(sdk)
		sdk.free()
	_clean_storage()
	# Version 1: groups without an origin.
	_write(name, JSON.stringify({"version": 1, "groups": [{"origin": ORIGIN_A, "events": [{"event": "v1", "timestamp": 1800000000000, "data": {"rs_event_id": "x1"}}]}]}))
	var v1 := started_with_origin(ORIGIN_B)
	var batch: Array = v1.events_in(v1.unanswered()[0])
	eq(batch.map(func(e): return e["event"]), ["game_started", "v1"], "a version 1 event is read")
	eq(batch[1].has("origin"), false, "with no origin, so it joins this session")
	v1._persist_queue()
	eq(_queue_doc(v1)["version"], 2.0, "the next write is version 2")

func test_queue_age_and_cap() -> void:
	var probe := make()
	var name := "ravensight/queue-%s.json" % Fake.fnv1a64_hex(probe.ingest_key)
	var now_ms: int = probe._unix_now_ms()
	probe.free()
	var events: Array = []
	for i in 3:
		events.append({"event": "ancient%d" % i, "timestamp": now_ms - 90 * 86400 * 1000, "data": {}})
	# A seconds timestamp from an older SDK, 100 days old.
	events.append({"event": "old_seconds", "timestamp": (now_ms - 100 * 86400 * 1000) / 1000, "data": {}})
	for i in 600:
		events.append({"event": "e%d" % i, "timestamp": now_ms - 1000 + i, "data": {}})
	_write(name, JSON.stringify({"version": 2, "groups": [{"origin": ORIGIN_A, "events": events}]}))
	var sdk := start()
	eq(sdk.pending_events.size(), 500, "capped at 500 across groups")
	eq(sdk.pending_events[0]["event"], "game_started", "this run's game_started is kept")
	eq(sdk.pending_events[1]["event"], "e101", "the oldest went first")
	eq(sdk.get_delivery_stats()["dropped_too_old"], 4, "older than 89 days dropped and counted")
	eq(sdk.get_delivery_stats()["dropped_overflow"], 101, "past the cap dropped and counted")
	var doc = _queue_doc(sdk)
	var total := 0
	for g in doc["groups"]:
		total += g["events"].size()
	eq(total, 500, "the trimmed queue is saved")

func test_queue_forgotten_on_optout_and_reset_kept_on_403() -> void:
	var sdk := started_with_origin(ORIGIN_A)
	sdk.track_event("a")
	sdk._persist_queue()
	check(_queue_doc(sdk) != null, "queued")
	sdk.set_tracking_enabled(false)
	eq(_queue_doc(sdk), null, "the player's opt-out deletes the queue")
	sdk.set_tracking_enabled(true)
	sdk.track_event("b")
	sdk._persist_queue()
	sdk.reset_device_id()
	eq(_queue_doc(sdk), null, "a reset identity deletes the queue")
	_clean_storage()
	var refused := started_with_origin(ORIGIN_A)
	refused.track_event("c")
	# Answered before the end of the frame, so the deferred write has not run.
	refused.answer(403, {"error": "public_key_inactive"})
	var doc = _queue_doc(refused)
	check(doc != null and doc["groups"][0]["events"].map(func(e): return e["event"]).has("c"), "a 403 keeps the events for the next launch")
	eq(refused.get_status_reason(), "invalid_key", "and stops sending this run")

func test_400_with_index_drops_that_event() -> void:
	var sdk := started_with_session()
	for i in 3:
		sdk.track_event("e%d" % i)
	sdk.flush()
	sdk.answer(400, {"error": "reserved_key", "index": 1})
	eq(sdk.event_names(sdk.unanswered()[0]), ["e0", "e2"], "the named event is dropped, the rest resent at once")
	sdk.answer(202, {})
	eq(sdk.get_delivery_stats()["dropped_refused"], 1, "counted")
	check(signal_args("flush_failed").has("reserved_key"), "reported")

func test_400_batch_too_large_halves_other_400_drops() -> void:
	var sdk := started_with_session()
	for i in 4:
		sdk.track_event("e%d" % i)
	sdk.flush()
	sdk.answer(400, {"error": "batch_too_large"})
	eq(sdk.event_names(sdk.unanswered()[0]), ["e0", "e1"], "halved")
	sdk.answer(202, {})
	sdk.answer(202, {})
	eq(sdk.pending_events.size(), 0, "both halves delivered")
	sdk.track_event("x")
	sdk.track_event("y")
	sdk.flush()
	sdk.answer(400, {"error": "invalid_json"})
	eq(sdk.pending_events.size(), 0, "another 400 drops the request's events")
	eq(sdk.get_delivery_stats()["dropped_refused"], 2, "counted")

func test_415_resends_uncompressed_once_then_drops() -> void:
	var sdk := started_with_session()
	sdk.track_event("big", {"blob": "y".repeat(2000)})
	sdk.flush()
	var first: Dictionary = sdk.unanswered()[0]
	eq(sdk.header(first, "Content-Encoding"), "gzip", "sent compressed")
	sdk.answer(415, {"error": "unsupported_encoding"})
	var second: Dictionary = sdk.unanswered()[0]
	eq(sdk.header(second, "Content-Encoding"), "", "resent uncompressed once")
	check(second["body"] is String, "as text")
	sdk.answer(415, {"error": "unsupported_encoding"})
	eq(sdk.pending_events.size(), 0, "then dropped")
	eq(sdk.get_delivery_stats()["dropped_refused"], 1, "and counted")
	sdk.track_event("next", {"blob": "z".repeat(2000)})
	sdk.flush()
	eq(sdk.header(sdk.unanswered()[0], "Content-Encoding"), "gzip", "later batches compress again")

func test_413_splits_the_batch() -> void:
	var sdk := started_with_session()
	for i in 4:
		sdk.track_event("e%d" % i)
	sdk.flush()
	sdk.answer(413, {"error": "payload_too_large"})
	eq(sdk.event_names(sdk.unanswered()[0]).size(), 2, "a 413 halves the batch")

func test_gzip_from_1024_bytes() -> void:
	var sdk := started_with_session()
	sdk.track_event("small")
	sdk.flush()
	var small: Dictionary = sdk.unanswered()[0]
	check(small["body"] is String, "a small body is plain")
	eq(sdk.header(small, "Content-Encoding"), "", "no encoding header")
	sdk.answer(202, {})
	for i in 30:
		sdk.track_event("bulk%d" % i, {"pad": "p".repeat(20)})
	sdk.flush()
	var big: Dictionary = sdk.unanswered()[0]
	check(big["body"] is PackedByteArray, "a body of 1,024 bytes or more is compressed")
	eq(sdk.header(big, "Content-Encoding"), "gzip", "with Content-Encoding: gzip")
	eq(big["body"].slice(0, 2).hex_encode(), "1f8b", "as a gzip stream")
	check(sdk.body_text(big).to_utf8_buffer().size() >= 1024, "the threshold is on the uncompressed size")
	eq(sdk.events_in(big).size(), 30, "and decodes to the batch")

func test_signing_vectors() -> void:
	var v: Dictionary = _vectors()["signing"]
	var sdk := make()
	for case in v["header"]:
		eq("v1=" + sdk._sign(v["secret"], int(case["timestamp"]), case["body"]), case["header"], "header vector: %s" % case["name"])
	for case in v["beacon"]:
		eq(sdk._sign(v["secret"], int(case["t"]), case["inner"]), case["envelope"]["signed"]["sig"], "beacon vector: %s" % case["name"])
		eq(case["envelope"]["signed"]["body"], case["inner"], "the beacon signs the inner body text")
	sdk.free()

func test_signed_batch_uses_server_clock() -> void:
	var secret := "dGVzdC1zZWNyZXQtZm9yLWRlbGl2ZXJ5LWNvbnRyYWN0"
	var sdk := started_with_origin(ORIGIN_A, {"signing": {"algorithm": "HMAC-SHA256", "version": 1, "secret": secret, "serverTime": 1800000100}})
	var req: Dictionary = sdk.unanswered()[0]
	eq(sdk.header(req, "X-Ravensight-Timestamp"), "1800000100", "device clock corrected by serverTime")
	eq(sdk.header(req, "X-Ravensight-Signature"), "v1=" + sdk._sign(secret, 1800000100, sdk.body_text(req)), "signed over the exact body")
	sdk.answer(202, {})
	sdk.answer(304, "")
	for i in 30:
		sdk.track_event("bulk%d" % i, {"pad": "p".repeat(20)})
	sdk.flush()
	var big: Dictionary = sdk.unanswered()[0]
	eq(sdk.header(big, "X-Ravensight-Signature"), "v1=" + sdk._sign(secret, 1800000100, sdk.body_text(big)), "a compressed body is signed over its uncompressed bytes")
	# A 401 for the signature opens a new session (and secret) once.
	sdk.answer(401, {"error": "signature_expired"})
	eq(sdk.unanswered()[0]["path"], "/session", "a new session")
	sdk.answer(201, {"token": "t2", "expiresIn": 86400, "origin": ORIGIN_B})
	var resent: Dictionary = sdk.unanswered()[0]
	eq(resent["path"], "/track/batch", "the batch is resent")
	eq(sdk.header(resent, "X-Ravensight-Signature"), "", "a session with no signing sends no signature")
	_clean_storage()
	var live := started_with_session()
	live.track_event("x")
	live.flush()
	eq(live.header(live.unanswered()[0], "X-Ravensight-Signature"), "", "a live key's session is not signed")

func test_event_size_vectors() -> void:
	var sdk := make()
	for case in _vectors()["anyKeyEventSize"]["cases"]:
		var data: Dictionary = _expand(case["data"])
		eq(sdk._event_bytes(data) > Fake.MAX_EVENT_BYTES, case["expect"] == "event_too_large", "local size check agrees: %s" % case["name"])
	sdk.free()

func test_full_queue_evicts_automatic_errors_first() -> void:
	var sdk := start({"max_queue_size": 4})
	# The settings check is never answered, so nothing is sent.
	var crash := {"rs_kind": "error", "rs_severity": "error", "rs_message": "x", "rs_source": "uncaught"}
	sdk.track_event("a")
	sdk.track_event("crash", crash)
	sdk.track_event("b")
	eq(queued_names(sdk), ["game_started", "a", "b", "crash"], "gameplay goes ahead of a queued automatic error")
	sdk.track_event("c")
	eq(queued_names(sdk), ["game_started", "a", "b", "c"], "full: the automatic error is evicted, not the oldest")
	sdk.track_event("crash2", crash)
	eq(queued_names(sdk), ["game_started", "a", "b", "c"], "an automatic error never evicts gameplay")
	sdk.track_event("manual", {"rs_kind": "error", "rs_severity": "error", "rs_message": "y", "rs_source": "manual"})
	eq(queued_names(sdk), ["game_started", "b", "c", "manual"], "a manual error is gameplay; the oldest goes, game_started kept")
	eq(sdk.get_delivery_stats()["dropped_overflow"], 3, "counted")

func test_json_escapes_control_characters() -> void:
	var sdk := started_with_session()
	sdk.track_event("ctl", {"note": "a\u0001b"})
	sdk.flush()
	var text := sdk.body_text(sdk.unanswered()[0])
	check(text.contains("a\\u0001b"), "a control character is escaped in the body")
	eq(sdk.events_in(sdk.unanswered()[0])[0]["data"]["note"], "a\u0001b", "and decodes to the same text")

func test_device_fields_on_session() -> void:
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	var body = JSON.parse_string(sdk.requests[1]["body"])
	eq(body["device"], {"model": "Test Model", "osVersion": "14.2", "gpu": "Test GPU"}, "model, OS version and GPU")
	_clean_storage()
	var other := make()
	other.device_raw = {"model": "  Pixel\u0007 7  ", "osVersion": "", "gpu": "G".repeat(200)}
	root.add_child(other)
	other.answer(200, {"trackingEnabled": true})
	var b2 = JSON.parse_string(other.requests[1]["body"])
	eq(b2["device"], {"model": "Pixel 7", "gpu": "G".repeat(128)}, "trimmed, printable, at most 128, empty left out")
	_clean_storage()
	var none := make()
	none.device_raw = {}
	root.add_child(none)
	none.answer(200, {"trackingEnabled": true})
	check(not JSON.parse_string(none.requests[1]["body"]).has("device"), "nothing known: no device object")

func test_background_marker_replays_through_queue_with_origin() -> void:
	var one := started_with_origin(ORIGIN_A, {}, {"mobile": true})
	one.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	one.answer_all_ok()
	var marker = JSON.parse_string(_read("ravensight_bg.save"))
	eq(marker["origin"], ORIGIN_A, "the marker keeps the session's origin")
	root.remove_child(one)
	one.free()
	var two := started_with_origin(ORIGIN_B, {}, {"mobile": true})
	var batch: Array = two.events_in(two.unanswered()[0])
	var exits := batch.filter(func(e): return e["event"] == "game_exited")
	eq(exits.size(), 1, "the killed run's game_exited is queued")
	eq(exits[0].get("origin"), ORIGIN_A, "under the killed run's origin")

# --- ads and attribution ------------------------------------------------------------

func test_ad_revenue_conformance() -> void:
	var sdk := started_with_session()
	check(sdk.track_ad_revenue("admob", "rewarded", "level_end", "1500", "USD"), "queued")
	var e: Dictionary = sdk.pending_events.back()
	eq(e["event"], "rs_ad", "the recommended name")
	var data: Dictionary = e["data"].duplicate()
	data.erase("rs_event_id")
	eq(data, {"rs_kind": "ad", "rs_ad_network": "admob", "rs_ad_format": "rewarded", "rs_ad_placement": "level_end", "rs_ad_result": "shown", "rs_revenue_micros": "1500", "rs_currency": "USD"}, "exactly the seven keys, micros as a digit string")
	check(sdk.track_ad("applovin", "interstitial", "clicked"), "a click without revenue")
	eq(sdk.pending_events.back()["data"].has("rs_revenue_micros"), false, "no revenue on a click")
	check(sdk.track_ad("unity", "banner", "shown", {"revenue_micros": 2500, "currency": "eur"}), "an int of micros")
	eq(sdk.pending_events.back()["data"]["rs_revenue_micros"], "2500", "is sent as a digit string")
	eq(sdk.pending_events.back()["data"]["rs_currency"], "EUR", "currency upper case")
	var before := sdk.pending_events.size()
	eq(sdk.track_ad("admob", "rewarded", "shown", {"revenue_micros": "1500"}), false, "revenue without a currency is refused locally")
	eq(sdk.track_ad("admob", "rewarded", "shown", {"revenue_micros": 0.0015, "currency": "USD"}), false, "a float is refused")
	eq(sdk.track_ad("admob", "rewarded", "shown", {"revenue_micros": "0.0015", "currency": "USD"}), false, "decimal text is refused")
	eq(sdk.track_ad("admob", "rewarded", "clicked", {"revenue_micros": "10", "currency": "USD"}), false, "revenue on a click is refused")
	eq(sdk.track_ad("admob", "video", "shown"), false, "an unknown format is refused")
	eq(sdk.track_ad("", "banner", "shown"), false, "an empty network is refused")
	eq(sdk.track_ad("admob", "banner", "shown", {"placement": "p".repeat(101)}), false, "a long placement is refused")
	eq(sdk.pending_events.size(), before, "nothing refused was queued")
	sdk.track_ad("admob", "banner", "failed", {"placement": ""})
	eq(sdk.pending_events.back()["data"].has("rs_ad_placement"), false, "an empty placement is left out")

func test_micros_without_float_multiply() -> void:
	eq(Fake.micros_from_decimal_string("0.0015"), "1500", "0.0015 is 1500")
	eq(Fake.micros_from_decimal_string("1.23456789"), "1234568", "half up at the seventh decimal")
	eq(Fake.micros_from_decimal_string("1.2345675"), "1234568", "a 5 rounds up")
	eq(Fake.micros_from_decimal_string("1.2345674"), "1234567", "a 4 rounds down")
	eq(Fake.micros_from_decimal_string("1.9999995"), "2000000", "the carry runs through")
	eq(Fake.micros_from_decimal_string("9.9999999"), "10000000", "and adds a digit")
	eq(Fake.micros_from_decimal_string("0.0000005"), "1", "half a micro rounds up")
	eq(Fake.micros_from_decimal_string("12"), "12000000", "a whole number")
	eq(Fake.micros_from_decimal_string(".5"), "500000", "no leading digit")
	eq(Fake.micros_from_decimal_string("0"), "0", "zero")
	for bad in ["", "abc", "-1", "1e5", "1.2.3", " ", "999999999999.9999999"]:
		eq(Fake.micros_from_decimal_string(bad), "", "refused: '%s'" % bad)
	eq(Fake.micros_from_revenue(0.0015), "1500", "a mediation double of 0.0015")
	eq(Fake.micros_from_revenue(1.23456789), "1234568", "a mediation double of 1.23456789")
	eq(Fake.micros_from_revenue(-1.0), "", "negative refused")
	eq(Fake.micros_from_revenue(INF), "", "infinity refused")

func test_attribution_once_per_install() -> void:
	var sdk := started_with_session()
	check(sdk.set_attribution({"source": "store_referrer", "network": "newsletter", "campaign": "spring", "adset": "", "touch_time": 1767225600000}), "sent")
	var data: Dictionary = sdk.pending_events.back()["data"].duplicate()
	data.erase("rs_event_id")
	eq(sdk.pending_events.back()["event"], "rs_attribution", "the recommended name")
	eq(data, {"rs_kind": "attribution", "rs_attr_source": "store_referrer", "rs_attr_network": "newsletter", "rs_campaign": "spring", "rs_touch_time": 1767225600000}, "empty fields left out")
	eq(sdk.set_attribution({"source": "organic"}), false, "a second call in the run sends nothing")
	root.remove_child(sdk)
	sdk.free()
	var relaunch := started_with_session()
	eq(relaunch.set_attribution({"source": "organic"}), false, "nor after a restart")
	eq(relaunch.get_device_id(), relaunch.device_id, "get_device_id() for partner SDKs")
	relaunch.reset_device_id()
	check(relaunch.set_attribution({"source": "organic"}), "a reset identity is a new install")
	eq(relaunch.set_attribution({"source": ""}), false, "a source is required")

# --- exposure contract -----------------------------------------------------------

func _with_config(props: Dictionary = {}) -> Fake:
	var sdk := started_with_session(props)
	sdk.fetch_config()
	sdk.answer(200, _config_doc())
	return sdk

func test_exposure_fetch_alone_tags_nothing() -> void:
	var sdk := _with_config()
	sdk.track_event("before_read")
	eq(sdk.pending_events.back()["data"].has("rs_exp_difficulty"), false, "a fetch with no typed read sends no tag")
	eq(queued_names(sdk).has("rs_exposure"), false, "and no rs_exposure")

func test_exposure_first_read_tags_later_events() -> void:
	var sdk := _with_config()
	sdk.track_event("before_read")
	sdk.get_config("speed", 0)
	sdk.get_config("hints", true)
	sdk.track_event("after_read")
	eq(queued_names(sdk), ["before_read", "rs_exposure", "after_read"], "one rs_exposure at the first read")
	eq(sdk.pending_events[0]["data"].has("rs_exp_difficulty"), false, "earlier events stay untagged")
	eq(sdk.pending_events[1]["data"]["rs_exp_difficulty"], "easy", "rs_exposure carries the tags")
	eq(sdk.pending_events[2]["data"]["rs_exp_difficulty"], "easy", "later events carry the tag")

func test_exposure_new_session_starts_untagged() -> void:
	var sdk := _with_config({"mobile": true, "session_timeout": 60.0})
	sdk.get_config("speed", 0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.answer_all_ok()
	sdk.advance(100.0)
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.answer_all_ok()
	sdk.answer(200, _config_doc())
	sdk.track_event("new_session")
	eq(sdk.pending_events.back()["data"].has("rs_exp_difficulty"), false, "a second session starts untagged")
	sdk.get_config("speed", 0)
	sdk.track_event("after")
	eq(sdk.pending_events.back()["data"].get("rs_exp_difficulty"), "easy", "until its own first read")

func test_exposure_stopped_experiment_untagged() -> void:
	var sdk := _with_config()
	sdk.get_config("speed", 0)
	var stopped := _config_doc()
	stopped["experiments"] = []
	stopped["etag"] = '"' + "b".repeat(64) + '"'
	sdk.fetch_config()
	sdk.answer(200, stopped)
	sdk.track_event("after_stop")
	eq(sdk.pending_events.back()["data"].has("rs_exp_difficulty"), false, "a stopped experiment is not tagged after the next fetch")

func test_exposure_offline_event_keeps_tag() -> void:
	var one := _with_config()
	one.get_config("speed", 0)
	one.track_event("offline_play")
	one._persist_queue()
	root.remove_child(one)
	one.free()
	var two := started_with_origin(ORIGIN_B)
	var batch: Array = two.events_in(two.unanswered()[0])
	var played := batch.filter(func(e): return e["event"] == "offline_play")
	eq(played.size(), 1, "the queued event is sent on the next launch")
	eq(played[0]["data"].get("rs_exp_difficulty"), "easy", "with the tag it was queued with")

# --- error queue rules (all SDKs, 2026-11-06) -----------------------------------

const CAPTURE := {"rs_kind": "error", "rs_severity": "error", "rs_message": "boom", "rs_source": "uncaught"}

func test_error_rule_1_gameplay_before_captures() -> void:
	var sdk := start()
	sdk.track_event("a")
	sdk.track_event("capture", CAPTURE)
	sdk.track_event("b")
	sdk.track_event("own_error", {"rs_kind": "error", "rs_severity": "error", "rs_message": "game", "rs_source": "manual"})
	eq(queued_names(sdk), ["game_started", "a", "b", "own_error", "capture"], "gameplay, the game's own errors included, before captures")
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(201, {"token": "t", "expiresIn": 86400})
	eq(sdk.event_names(sdk.unanswered()[0]), ["game_started", "a", "b", "own_error", "capture"], "and so within the flush")
	# A queue read from disk is ordered the same way.
	_clean_storage()
	var name := "ravensight/queue-%s.json" % Fake.fnv1a64_hex("gt_live_test")
	_write(name, JSON.stringify({"version": 2, "groups": [{"events": [
		{"event": "old_capture", "timestamp": 1800000000000, "data": CAPTURE},
		{"event": "old_play", "timestamp": 1800000000001, "data": {}}]}]}))
	var two := start()
	eq(queued_names(two), ["game_started", "old_play", "old_capture"], "gameplay before captures after a load")

func test_error_rule_2_full_queue() -> void:
	var sdk := start({"max_queue_size": 4})
	sdk.track_event("a")
	sdk.track_event("c1", CAPTURE)
	sdk.track_event("c2", CAPTURE)
	eq(queued_names(sdk), ["game_started", "a", "c1", "c2"], "full")
	sdk.track_event("c3", CAPTURE)
	eq(queued_names(sdk), ["game_started", "a", "c2", "c3"], "an incoming capture evicts the oldest capture")
	sdk.track_event("b")
	sdk.track_event("c")
	eq(queued_names(sdk), ["game_started", "a", "b", "c"], "gameplay behaves as before: captures go first")
	sdk.track_event("c4", CAPTURE)
	eq(queued_names(sdk), ["game_started", "a", "b", "c"], "with no capture queued, an incoming capture is dropped, never a gameplay event")

func test_error_rule_3_trail_never_on_disk_and_optout_deletes() -> void:
	var sdk := started_with_session()
	var with_trail := CAPTURE.duplicate()
	with_trail["rs_trail"] = "+0 info player entered cave"
	sdk.track_event("capture", with_trail)
	sdk._persist_queue()
	var text := _read(_queue_file(sdk))
	check(text.contains("capture"), "the capture is persisted")
	check(not text.contains("rs_trail") and not text.contains("entered cave"), "its trail is not")
	eq(sdk.pending_events.back()["data"].get("rs_trail"), "+0 info player entered cave", "the trail stays in memory for this run")
	sdk.set_tracking_enabled(false)
	eq(_read(_queue_file(sdk)), "", "opt-out deletes persisted captures")
	sdk.set_tracking_enabled(true)
	sdk.track_event("capture", CAPTURE)
	sdk._persist_queue()
	check(_read(_queue_file(sdk)).contains("capture"), "persisted again")
	sdk.reset_device_id()
	eq(_read(_queue_file(sdk)), "", "a device id reset deletes persisted captures")

func test_error_rule_inflight_never_evicted() -> void:
	var sdk := started_with_session({"max_queue_size": 4})
	sdk.track_event("c1", CAPTURE)
	sdk.track_event("a")
	sdk.flush()
	var batch: Dictionary = sdk.unanswered()[0]
	eq(sdk.event_names(batch), ["a", "c1"], "a batch with a capture in flight")
	sdk.track_event("b")
	sdk.track_event("c2", CAPTURE)
	sdk.track_event("c3", CAPTURE)
	eq(queued_names(sdk), ["a", "c1", "b", "c3"], "the capture outside the flight went, not the one in it")
	sdk.track_event("c4", CAPTURE)
	eq(queued_names(sdk), ["a", "c1", "b", "c4"], "again the capture outside the flight")
	sdk.track_event("c")
	eq(queued_names(sdk), ["a", "c1", "b", "c"], "gameplay evicts the capture outside the flight, not the one in it")
	sdk.answer(202, {})
	eq(queued_names(sdk), ["b", "c"], "the answer removes exactly the batch it sent")
	# Everything queued is in flight: the incoming event is dropped.
	var full := started_with_session({"max_queue_size": 2})
	full.track_event("x", CAPTURE)
	full.track_event("y")
	full.flush()
	full.track_event("z")
	full.track_event("w", CAPTURE)
	eq(queued_names(full), ["y", "x"], "nothing in flight is evicted, the incoming events are dropped")

func test_queue_temp_file_never_left_behind() -> void:
	var sdk := started_with_session()
	var name := _queue_file(sdk)
	sdk.track_event("a")
	sdk._persist_queue()
	# A write that died between the temporary file and the rename.
	_write(name + ".tmp", "{\"partial")
	sdk.set_tracking_enabled(false)
	eq(_read(name), "", "opt-out deletes the queue file")
	eq(_read(name + ".tmp"), "", "and the leftover temporary file")
	sdk.set_tracking_enabled(true)
	sdk.track_event("b")
	sdk._persist_queue()
	_write(name + ".tmp", "{\"partial")
	sdk.reset_device_id()
	eq(_read(name + ".tmp"), "", "a device id reset deletes it too")
	sdk.track_event("c")
	sdk._persist_queue()
	_write(name + ".tmp", "{\"partial")
	sdk.flush()
	sdk.answer_all_ok()
	eq(_read(name), "", "an emptied queue deletes the file")
	eq(_read(name + ".tmp"), "", "and the leftover temporary file")
	# A rename that fails (a folder sits where the file goes) deletes its
	# temporary file.
	DirAccess.make_dir_recursive_absolute(_file(name))
	sdk.track_event("d")
	sdk._persist_queue()
	check(not FileAccess.file_exists(_file(name + ".tmp")), "a failed rename leaves no temporary file")
	DirAccess.remove_absolute(_file(name))

# --- identify (docs/identify/CONTRACT.md, vectors version 2) -----------------

const IDENTITY_FILE := "ravensight_identity.save"

var _id_vectors: Dictionary = {}
var _id_sessions: int = 0
## The salt every session answer carries, "" for none (an older server).
var _id_salt: String = ""

func _identify_vectors() -> Dictionary:
	if _id_vectors.is_empty():
		_id_vectors = JSON.parse_string(FileAccess.get_file_as_string("res://tests/identify-vectors.json"))
	return _id_vectors

## Answers every open request: sessions get the tokens S1, S2, ... in order
## across clients and carry _id_salt; /identify answers come from `answers`
## ([code, body] pairs), then 200.
func _id_serve(sdk: Fake, answers: Array = []) -> void:
	for i in 100:
		var open := sdk.unanswered()
		if open.is_empty():
			return
		match str(open[0]["path"]).split("?")[0]:
			"/settings":
				sdk.answer(200, {"trackingEnabled": true})
			"/session":
				_id_sessions += 1
				var created := {"token": "S%d" % _id_sessions, "expiresIn": 86400}
				if not _id_salt.is_empty():
					created["identify"] = {"salt": _id_salt}
				sdk.answer(201, created)
			"/identify":
				if answers.is_empty():
					sdk.answer(200, {"playerId": "px_test", "linked": true, "verified": false, "repeat": false})
				else:
					var a: Array = answers.pop_front()
					sdk.answer(a[0], a[1])
			"/track/batch":
				sdk.answer(202, {"accepted": true})
			_:
				sdk.answer(304, "")

func _id_sends(sdk: Fake, from: int = 0) -> Array:
	var out: Array = []
	for r in sdk.requests.filter(func(q): return q["path"] == "/identify").slice(from):
		var parsed = JSON.parse_string(sdk.body_text(r))
		out.append({"session": sdk.header(r, "X-Session-Token"), "accountHash": parsed.get("accountHash") if parsed is Dictionary else null})
	return out

func _id_count(sdk: Fake) -> int:
	return sdk.paths().count("/identify")

func _id_stored() -> Variant:
	var text := _read(IDENTITY_FILE)
	if text.is_empty():
		return null
	return JSON.parse_string(text)

func _id_free(sdk: Fake) -> void:
	root.remove_child(sdk)
	sdk.free()

## A new session for the same client: the old one expires.
func _id_next_session(sdk: Fake, answers: Array = []) -> void:
	sdk.advance(90000.0)
	sdk.track_event("tick")
	sdk.flush()
	_id_serve(sdk, answers)

func test_identify_accept_vectors() -> void:
	var v := _identify_vectors()
	check(v.get("version") == 2.0, "vectors version 2")
	_id_salt = v["salt"]
	for c in v["accept"]:
		_clean_storage()
		var sdk := start()
		_id_serve(sdk)
		eq(sdk.identify(c["accountId"]), true, "accepted: %s" % c["note"])
		_id_serve(sdk)
		var sends := _id_sends(sdk)
		eq(sends.size(), 1, "one send: %s" % c["note"])
		if sends.size() == 1:
			eq(sends[0]["accountHash"], c["wire"], "wire: %s" % c["note"])
		eq(_id_stored(), {"salt": v["salt"], "accountHash": c["wire"]}, "stored: %s" % c["note"])
		eq(sdk.is_identified(), true, "is_identified: %s" % c["note"])
		_id_free(sdk)
	# A GDScript int is a whole number too.
	_clean_storage()
	var n := start()
	_id_serve(n)
	n.identify(12345)
	_id_serve(n)
	eq(_id_sends(n)[0]["accountHash"], v["accept"][0]["wire"], "the int 12345 hashes as its digits")
	_id_salt = ""

func test_identify_salts_differ() -> void:
	var d: Dictionary = _identify_vectors()["salts_differ"]
	var sdk := make()
	eq(sdk._identify_hash(d["salt_a"], d["accountId"]), d["wire_a"], "salt a")
	eq(sdk._identify_hash(d["salt_b"], d["accountId"]), d["wire_b"], "salt b")
	check(d["wire_a"] != d["wire_b"], "two salts give two wires")
	sdk.free()

func test_identify_refuse_vectors() -> void:
	var v := _identify_vectors()
	_id_salt = v["salt"]
	for c in v["refuse"]:
		for before_session in [false, true]:
			_clean_storage()
			var sdk := start()
			if not before_session:
				_id_serve(sdk)
			var device := sdk.device_id
			eq(sdk._identify_refusal(c["accountId"]), c["reason"], "reason: %s" % c["note"])
			eq(sdk.identify(c["accountId"]), false, "refused: %s" % c["note"])
			_id_serve(sdk)
			eq(_id_count(sdk), 0, "nothing sent: %s" % c["note"])
			eq(_id_stored(), null, "nothing stored: %s" % c["note"])
			eq(sdk.device_id, device, "device kept: %s" % c["note"])
			eq(sdk.is_identified(), false, "not identified: %s" % c["note"])
			_id_free(sdk)
	# While identified, a refusal keeps everything.
	_clean_storage()
	var sdk2 := start()
	_id_serve(sdk2)
	sdk2.identify("u1")
	_id_serve(sdk2)
	var stored = _id_stored()
	var device2 := sdk2.device_id
	for c in v["refuse"]:
		sdk2.identify(c["accountId"])
	_id_serve(sdk2)
	eq(_id_count(sdk2), 1, "no send for a refusal")
	eq(_id_stored(), stored, "stored identity kept")
	eq(sdk2.device_id, device2, "device kept")
	_id_salt = ""

func test_identify_other_values_not_text() -> void:
	var sdk := make()
	for value in [[], {}, true, Vector2(1, 2), NAN, INF, 1e300, 0.5, Object.new()]:
		eq(sdk._identify_refusal(value), "not_text", "not_text: %s" % str(value))
	eq(sdk._identify_refusal(-7), "", "a negative whole number is accepted")
	eq(sdk._identify_text(12345.0), "12345", "a whole float is its digits")
	eq(sdk._identify_text(&"name"), "name", "a StringName is text")
	sdk.free()

func test_identify_sequence() -> void:
	var v := _identify_vectors()
	var seq: Array = v["sequence"]
	_id_salt = v["salt"]
	var from := 0
	var device := ""

	# 0: key and consent; identify("u1") before any session opens.
	var sdk := start()
	device = sdk.device_id
	eq(sdk.identify("u1"), true, seq[0]["step"])
	eq(_id_sends(sdk), seq[0]["expect"]["sends"], seq[0]["step"])
	eq(_id_stored(), seq[0]["expect"]["stored"], seq[0]["step"])
	eq(sdk.is_identified(), seq[0]["expect"]["held_in_memory"], "held in memory")
	for f in _storage_files():
		check(_read(f).find("u1") < 0, "the raw id is in no file: " + f)

	# 1: S1 opens with the salt.
	_id_serve(sdk)
	eq(_id_sends(sdk), seq[1]["expect"]["sends"], seq[1]["step"])
	eq(_id_stored(), seq[1]["expect"]["stored"], seq[1]["step"])

	# 2: the same account again in S1.
	from = _id_count(sdk)
	device = sdk.device_id
	sdk.identify("u1")
	_id_serve(sdk)
	eq(_id_sends(sdk, from), seq[2]["expect"]["sends"], seq[2]["step"])
	eq(sdk.device_id != device, seq[2]["expect"]["device_changed"], seq[2]["step"])
	_id_free(sdk)

	# 3: relaunch, S2 opens with the same salt.
	sdk = start()
	eq(sdk.is_identified(), true, "the stored identity is read back")
	_id_serve(sdk)
	eq(_id_sends(sdk), seq[3]["expect"]["sends"], seq[3]["step"])

	# 4: an email is refused.
	from = _id_count(sdk)
	device = sdk.device_id
	eq(sdk.identify("player@example.com"), false, seq[4]["step"])
	eq(sdk._identify_refusal("player@example.com"), seq[4]["expect"]["refused"], seq[4]["step"])
	_id_serve(sdk)
	eq(_id_sends(sdk, from), seq[4]["expect"]["sends"], seq[4]["step"])
	eq(_id_stored(), seq[4]["expect"]["stored"], seq[4]["step"])
	eq(sdk.device_id != device, seq[4]["expect"]["device_changed"], seq[4]["step"])

	# 5: another account: a fresh device and session S3.
	from = _id_count(sdk)
	device = sdk.device_id
	sdk.identify("u2")
	_id_serve(sdk)
	eq(_id_sends(sdk, from), seq[5]["expect"]["sends"], seq[5]["step"])
	eq(_id_stored(), seq[5]["expect"]["stored"], seq[5]["step"])
	eq(sdk.device_id != device, seq[5]["expect"]["device_changed"], seq[5]["step"])
	eq(sdk.session_token, seq[5]["expect"]["new_session"], seq[5]["step"])
	eq(_read("device_id.save"), sdk.device_id, "the new device id is saved")

	# 6: resetIdentity(): a fresh device, nothing sent; its session is S4.
	from = _id_count(sdk)
	device = sdk.device_id
	sdk.reset_identity()
	sdk.track_event("after_reset")
	sdk.flush()
	_id_serve(sdk)
	eq(_id_sends(sdk, from), seq[6]["expect"]["sends"], seq[6]["step"])
	eq(_id_stored(), seq[6]["expect"]["stored"], seq[6]["step"])
	eq(sdk.device_id != device, seq[6]["expect"]["device_changed"], seq[6]["step"])
	eq(sdk.session_token, seq[6]["expect"]["new_session"], seq[6]["step"])
	eq(sdk.is_identified(), false, seq[6]["step"])

	# 7: reset again with nothing stored.
	from = _id_count(sdk)
	device = sdk.device_id
	sdk.reset_identity()
	_id_serve(sdk)
	eq(_id_sends(sdk, from), seq[7]["expect"]["sends"], seq[7]["step"])
	eq(_id_stored(), seq[7]["expect"]["stored"], seq[7]["step"])
	eq(sdk.device_id != device, seq[7]["expect"]["device_changed"], seq[7]["step"])

	# 8: identify("u3"), answered needs_funds: kept, no loop.
	from = _id_count(sdk)
	sdk.identify("u3")
	_id_serve(sdk, [[429, {"error": "quota_exceeded", "reason": "needs_funds"}]])
	eq(_id_sends(sdk, from), seq[8]["expect"]["sends"], seq[8]["step"])
	eq(_id_stored(), seq[8]["expect"]["stored"], seq[8]["step"])
	sdk.identify("u3")
	_id_serve(sdk)
	eq(_id_count(sdk), from + 1, "never in a loop")
	_id_free(sdk)

	# 9: relaunch; S5 answers a different salt: deleted, never sent.
	_id_salt = v["salts_differ"]["salt_b"]
	sdk = start()
	_id_serve(sdk)
	eq(sdk.session_token, "S5", "session S5")
	eq(_id_sends(sdk), seq[9]["expect"]["sends"], seq[9]["step"])
	eq(_id_stored(), seq[9]["expect"]["stored"], seq[9]["step"])
	eq(sdk.is_identified(), false, seq[9]["step"])
	_id_free(sdk)

	# 10: identify("u4"); the session answer has no salt.
	_id_salt = ""
	sdk = start()
	sdk.identify("u4")
	_id_serve(sdk)
	eq(_id_sends(sdk), seq[10]["expect"]["sends"], seq[10]["step"])
	eq(_id_stored(), seq[10]["expect"]["stored"], seq[10]["step"])
	eq(sdk.is_identified(), false, "the held id is dropped")
	eq(sdk.identify("u4"), true, "still a valid id")
	_id_serve(sdk)
	eq(_id_count(sdk), 0, "unavailable for the rest of the launch")

	# 11: opt out.
	sdk.set_tracking_enabled(false)
	_id_serve(sdk)
	eq(_id_sends(sdk), seq[11]["expect"]["sends"], seq[11]["step"])
	eq(_id_stored(), seq[11]["expect"]["stored"], seq[11]["step"])

func test_identify_retry_answers() -> void:
	_id_salt = _identify_vectors()["salt"]
	var answers := [
		[429, {"error": "quota_exceeded", "reason": "needs_funds"}],
		[429, {"error": "identify_limited"}],
		[429, {"error": "rate_limited"}],
		[409, {"error": "session_taken"}],
		[409, {"error": "synthetic_session"}],
		[503, {}],
		[500, {"error": "internal"}],
		[0, ""],
	]
	for a in answers:
		_clean_storage()
		var sdk := start()
		_id_serve(sdk)
		sdk.identify("u1")
		_id_serve(sdk, [a])
		sdk.identify("u1")
		_id_serve(sdk)
		eq(_id_count(sdk), 1, "no retry in the same session: %s" % str(a))
		check(_id_stored() != null, "the identity is kept: %s" % str(a))
		_id_next_session(sdk)
		eq(_id_count(sdk), 2, "tried again at the next session: %s" % str(a))
		eq(_id_sends(sdk)[1]["session"], sdk.session_token, "on the new session: %s" % str(a))
		_id_free(sdk)
	_id_salt = ""

func test_identify_404_and_invalid_hash_stop_the_launch() -> void:
	_id_salt = _identify_vectors()["salt"]
	for a in [[404, {"error": "not_found"}], [400, {"error": "invalid_account_hash"}]]:
		_clean_storage()
		var sdk := start()
		_id_serve(sdk)
		sdk.identify("u1")
		_id_serve(sdk, [a])
		_id_next_session(sdk)
		sdk.reset_device_id()
		sdk.track_event("b")
		sdk.flush()
		_id_serve(sdk)
		eq(_id_count(sdk), 1, "not retried this launch: %s" % str(a))
		check(_id_stored() != null, "kept: %s" % str(a))
		_id_free(sdk)
		var next := start()
		_id_serve(next)
		eq(_id_count(next), 1, "the next launch tries again: %s" % str(a))
		_id_free(next)
	_id_salt = ""

func test_identify_no_session_once() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	_id_serve(sdk, [[400, {"error": "no_session"}]])
	eq(_id_count(sdk), 1, "one send")
	_id_next_session(sdk, [[400, {"error": "no_session"}]])
	eq(_id_count(sdk), 2, "again once the next session opens")
	_id_next_session(sdk)
	eq(_id_count(sdk), 2, "a second no_session in a row stops it")
	_id_salt = ""

## The contract: a second no_session in a row stops identify until
## reset_identity(), not for the rest of the launch. A 404 or
## invalid_account_hash still stops the launch.
func test_identify_no_session_twice_until_reset() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	_id_serve(sdk, [[400, {"error": "no_session"}]])
	_id_next_session(sdk, [[400, {"error": "no_session"}]])
	_id_next_session(sdk)
	eq(_id_count(sdk), 2, "stopped after the second no_session")
	sdk.reset_identity()
	eq(sdk.identify("u2"), true, "a new account after the sign-out")
	_id_serve(sdk)
	eq(_id_count(sdk), 3, "reset_identity() ends the stop")
	_id_free(sdk)
	_clean_storage()
	var stopped := start()
	_id_serve(stopped)
	stopped.identify("u1")
	_id_serve(stopped, [[404, {"error": "not_found"}]])
	stopped.reset_identity()
	stopped.identify("u2")
	_id_serve(stopped)
	eq(_id_count(stopped), 1, "a 404 still stops the launch, reset or not")
	_id_salt = ""

## A driver that calls set_playtest_context() itself, after the player's
## saved identity was read: the playtest session never carries it.
func test_identify_playtest_context_sends_nothing() -> void:
	var saved := JSON.stringify(_identify_vectors()["sequence"][1]["expect"]["stored"])
	_write(IDENTITY_FILE, saved)
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	sdk.set_playtest_context({"token": "tok", "run_id": "run1"})
	sdk.track_event("p")
	sdk.flush()
	_id_serve(sdk)
	check(sdk.paths().has("/session"), "the playtest session opened")
	eq(_id_count(sdk), 0, "no identify request in a playtest run")
	eq(_read(IDENTITY_FILE), saved, "the saved identity is left alone")
	_id_salt = ""

func test_identify_reset_device_id_keeps_it() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	_id_serve(sdk)
	var stored = _id_stored()
	sdk.reset_device_id()
	eq(_id_stored(), stored, "kept")
	eq(sdk.is_identified(), true, "still identified")
	sdk.track_event("a")
	sdk.flush()
	_id_serve(sdk)
	eq(_id_count(sdk), 2, "the next session identifies again")
	_id_salt = ""

func test_identify_different_account_before_salt() -> void:
	var v := _identify_vectors()
	_id_salt = v["salt"]
	var first := start()
	_id_serve(first)
	first.identify("u1")
	_id_serve(first)
	_id_free(first)
	var sdk := start()
	var device := sdk.device_id
	sdk.identify("u1")
	eq(sdk.device_id, device, "the same account keeps the device")
	sdk.identify("u2")
	check(sdk.device_id != device, "another account switches the device")
	eq(_id_stored(), null, "the old identity is gone")
	# The reset dropped the queue; the next event opens the new session.
	sdk.track_event("signed_in")
	sdk.flush()
	_id_serve(sdk)
	eq(_id_sends(sdk), [{"session": sdk.session_token, "accountHash": v["sequence"][5]["expect"]["stored"]["accountHash"]}], "u2 sent on the new device's session")
	_id_salt = ""

func test_identify_request_shape() -> void:
	var v := _identify_vectors()
	_id_salt = v["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("12345")
	var req: Dictionary = sdk.requests.filter(func(r): return r["path"] == "/identify")[0]
	eq(req["method"], "POST", "POST")
	eq(sdk.header(req, "X-API-Key"), "gt_live_test", "the key")
	eq(sdk.header(req, "X-Session-Token"), sdk.session_token, "the session token")
	eq(sdk.body_text(req), "{\"accountHash\":\"%s\"}" % v["accept"][0]["wire"], "exactly { accountHash }")
	check(sdk.body_text(req).find(sdk.device_id) < 0, "no device id")
	_id_salt = ""

func test_identify_never_queued() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	eq(sdk.pending_events.size(), 0, "nothing queued")
	sdk.track_event("a")
	sdk.flush()
	var batch := sdk.unanswered().filter(func(r): return r["path"] == "/track/batch")
	eq(batch.size(), 1, "the event goes out while identify is unanswered")
	sdk._persist_queue(true)
	var hash: String = _id_stored()["accountHash"]
	for f in _storage_files():
		if f != IDENTITY_FILE:
			check(_read(f).find(hash) < 0, "not in " + f)
	var dir := DirAccess.open(Fake.TEST_STORAGE_DIR + "ravensight/")
	for f in (Array(dir.get_files()) if dir else []):
		check(FileAccess.get_file_as_string(Fake.TEST_STORAGE_DIR + "ravensight/" + f).find(hash) < 0, "not in the queue file " + f)
	_id_salt = ""

func test_identify_no_key_inert() -> void:
	var sdk := make({"ingest_key": ""})
	eq(sdk.identify("u1"), true, "valid")
	root.add_child(sdk)
	eq(sdk.identify("a@b"), false, "still validated")
	eq(sdk.is_identified(), true, "held in memory")
	sdk.flush()
	sdk.advance(3600.0)
	eq(sdk.requests.size(), 0, "no request")
	eq(_storage_files(), [], "no file")
	sdk.reset_identity()
	eq(sdk.is_identified(), false, "reset drops it")

func test_identify_opt_in_holds_until_yes() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start({"consent": "opt_in"})
	sdk.identify("u1")
	_id_serve(sdk)
	eq(sdk.requests.size(), 0, "nothing before the yes")
	eq(_id_stored(), null, "nothing stored before the yes")
	sdk.set_tracking_enabled(true)
	_id_serve(sdk)
	eq(_id_count(sdk), 1, "sent after the yes")
	eq(_id_stored(), _identify_vectors()["sequence"][1]["expect"]["stored"], "stored after the yes")
	sdk.set_tracking_enabled(false)
	eq(_id_stored(), null, "consent withdrawn deletes it")
	eq(sdk.is_identified(), false, "and forgets it")
	_id_free(sdk)
	# A stored identity is never read before the yes.
	_write(IDENTITY_FILE, JSON.stringify(_identify_vectors()["sequence"][1]["expect"]["stored"]))
	var later := start({"consent": "opt_in"})
	eq(later.is_identified(), false, "not read before the yes")
	_id_salt = ""

func test_identify_optout_deletes() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	_id_serve(sdk)
	check(_id_stored() != null, "stored")
	sdk.set_tracking_enabled(false)
	eq(_id_stored(), null, "opt-out deletes it")
	eq(sdk.is_identified(), false, "and forgets it")
	_id_free(sdk)
	# A held id is dropped by the opt-out too.
	_clean_storage()
	var held := start()
	held.identify("u1")
	held.set_tracking_enabled(false)
	held.set_tracking_enabled(true)
	_id_serve(held)
	eq(_id_count(held), 0, "the dropped id is never sent")
	_id_salt = ""

func test_identify_late_200_after_reset() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.identify("u1")
	var late: Dictionary = sdk.requests.filter(func(r): return r["path"] == "/identify")[0]
	sdk.reset_identity()
	sdk.track_event("a")
	sdk.flush()
	# Serve the new session and batch, leaving the old identify unanswered.
	for i in 10:
		var open := sdk.unanswered().filter(func(r): return r["path"] != "/identify")
		if open.is_empty():
			break
		var r: Dictionary = open[0]
		r["answered"] = true
		if r["path"] == "/session":
			_id_sessions += 1
			r["callback"].call(201, PackedStringArray(), JSON.stringify({"token": "S%d" % _id_sessions, "expiresIn": 86400, "identify": {"salt": _id_salt}}).to_utf8_buffer())
		else:
			r["callback"].call(202, PackedStringArray(), "{}".to_utf8_buffer())
	late["answered"] = true
	late["callback"].call(200, PackedStringArray(), "{\"playerId\":\"px_x\"}".to_utf8_buffer())
	eq(sdk.is_identified(), false, "a late 200 identifies nothing")
	eq(_id_stored(), null, "and stores nothing")
	sdk.identify("u1")
	_id_serve(sdk)
	eq(_id_count(sdk), 2, "the same account on the new session is sent")
	eq(_id_sends(sdk)[1]["session"], sdk.session_token, "on the new session")
	_id_salt = ""

func test_identify_malformed_stored_ignored() -> void:
	_id_salt = _identify_vectors()["salt"]
	for bad in ["not json", "{\"salt\":\"x\",\"accountHash\":\"y\"}", "[1,2]"]:
		_clean_storage()
		_write(IDENTITY_FILE, bad)
		var sdk := start()
		eq(sdk.is_identified(), false, "ignored: " + bad)
		_id_serve(sdk)
		eq(_id_count(sdk), 0, "nothing sent: " + bad)
		_id_free(sdk)
	_id_salt = ""

func test_identify_review_f2_new_salt_rehashes() -> void:
	var d: Dictionary = _identify_vectors()["salts_differ"]
	_id_salt = d["salt_a"]
	var first := start()
	_id_serve(first)
	first.identify(d["accountId"])
	_id_serve(first)
	eq(_id_sends(first)[0]["accountHash"], d["wire_a"], "salt a")
	_id_free(first)
	_id_salt = d["salt_b"]
	var sdk := start()
	sdk.identify(d["accountId"])
	_id_serve(sdk)
	var sends := _id_sends(sdk)
	eq(sends.size(), 1, "the same account is not lost when the salt changes")
	if sends.size() == 1:
		eq(sends[0]["accountHash"], d["wire_b"], "hashed under the new salt")
	eq(_id_stored(), {"salt": d["salt_b"], "accountHash": d["wire_b"]}, "stored under the new salt")

func test_identify_review_f3_enable_in_open_session() -> void:
	_id_salt = _identify_vectors()["salt"]
	var sdk := start()
	_id_serve(sdk)
	sdk.set_enabled(false)
	sdk.identify("u1")
	_id_serve(sdk)
	eq(_id_count(sdk), 0, "nothing while switched off")
	sdk.set_enabled(true)
	_id_serve(sdk)
	eq(_id_count(sdk), 1, "switching back on sends it on the open session")

func test_identify_review_f4_on_disk_before_yes() -> void:
	var saved := JSON.stringify(_identify_vectors()["sequence"][1]["expect"]["stored"])
	var old_id := "0123456789abcdef0123456789abcdef-macos"
	_write(IDENTITY_FILE, saved)
	var declined := start({"consent": "opt_in"})
	declined.set_tracking_enabled(false)
	eq(_id_stored(), null, "a decline deletes an identity on disk")
	_id_free(declined)
	_clean_storage()
	_write(IDENTITY_FILE, saved)
	_write("device_id.save", old_id)
	var sdk := start({"consent": "opt_in"})
	sdk.reset_identity()
	eq(_id_stored(), null, "a sign-out before the yes deletes it")
	sdk.set_tracking_enabled(true)
	check(sdk.device_id != old_id and not sdk.device_id.is_empty(), "and the device is rotated")
	_id_salt = _identify_vectors()["salt"]
	_id_serve(sdk)
	eq(_id_count(sdk), 0, "the signed-out hash is never sent")

func test_identify_review_playtest_leaves_storage() -> void:
	var saved := JSON.stringify(_identify_vectors()["sequence"][1]["expect"]["stored"])
	_write(IDENTITY_FILE, saved)
	OS.set_environment("RAVENSIGHT_PLAYTEST_TOKEN", "pt_tok")
	OS.set_environment("RAVENSIGHT_PLAYTEST_RUN_ID", "run42")
	var sdk := start()
	sdk.identify("u1")
	sdk.identify("u2")
	sdk.reset_identity()
	eq(_read(IDENTITY_FILE), saved, "a playtest run never touches the player's saved identity")

func test_identify_review_f7_clock_ahead() -> void:
	# A device clock days ahead of the server: the answer's absolute expiresAt
	# is already past by the device clock, but expiry is measured from
	# expiresIn on the device clock, so the new session is identified.
	var salt: String = _identify_vectors()["salt"]
	var sdk := start()
	sdk.identify("u1")
	for i in 20:
		var open := sdk.unanswered()
		if open.is_empty():
			break
		match str(open[0]["path"]).split("?")[0]:
			"/settings":
				sdk.answer(200, {"trackingEnabled": true})
			"/session":
				sdk.answer(201, {"token": "S1", "expiresIn": 86400, "expiresAt": sdk.fake_unix - 3 * 86400, "identify": {"salt": salt}})
			"/identify":
				sdk.answer(200, {"playerId": "px_test"})
			"/track/batch":
				sdk.answer(202, {"accepted": true})
			_:
				sdk.answer(304, "")
	eq(_id_count(sdk), 1, "identified on the session that just opened")

# --- Campaign links ------------------------------------------------------------------

const LINK_ID := "64b0000000000000000000a1"
const LINK_ID_2 := "64b0000000000000000000b2"

## The bodies of every POST /session sent so far, parsed, in order.
func _session_bodies(sdk: Fake) -> Array:
	return sdk.requests.filter(func(r): return r["path"] == "/session").map(func(r): return JSON.parse_string(sdk.body_text(r)))

## The campaignLink of each session sent so far, "-" for none.
func _session_links(sdk: Fake) -> Array:
	return _session_bodies(sdk).map(func(b): return b.get("campaignLink", "-"))

## Opens the next session of a started client: the open one expires, an
## event is tracked and flushed, and every request is answered.
func _next_session(sdk: Fake) -> void:
	sdk.advance(90000.0)
	sdk.track_event("later")
	sdk.flush()
	sdk.answer_all_ok()

## True when no file the SDK saved holds `text`.
func _nothing_saved_holds(text: String) -> bool:
	for folder in [Fake.TEST_STORAGE_DIR, Fake.TEST_STORAGE_DIR + "ravensight/"]:
		var dir := DirAccess.open(folder)
		if dir == null:
			continue
		for f in dir.get_files():
			if FileAccess.get_file_as_string(folder + f).to_lower().contains(text.to_lower()):
				return false
	return true

func test_campaign_link_setter_sent_lowercased_once() -> void:
	var sdk := make()
	eq(sdk.set_campaign_link(LINK_ID.to_upper()), true, "a link id in upper case is accepted")
	root.add_child(sdk)
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID], "sent lowercased as campaignLink on the first POST /session")
	eq(sdk.session_token.is_empty(), false, "the session opened")
	_next_session(sdk)
	eq(_session_links(sdk), [LINK_ID, "-"], "the next session of the same client carries none")
	check(_nothing_saved_holds(LINK_ID), "the link is never written to disk")
	# Set again after the first session: it goes with the next one, once.
	eq(sdk.set_campaign_link(LINK_ID_2), true, "a later call is accepted")
	_next_session(sdk)
	_next_session(sdk)
	eq(_session_links(sdk), [LINK_ID, "-", LINK_ID_2, "-"], "a later call goes with the next session only")
	# A second client in the same process carries none unless set again.
	var other := started_with_session()
	eq(_session_links(other), ["-"], "a new client starts with no link")

func test_campaign_link_invalid_inputs() -> void:
	var bad: Array = ["", "abc", LINK_ID.left(23), LINK_ID + "0", "g".repeat(24), " " + LINK_ID, LINK_ID + " ", LINK_ID + "\n", "\n" + LINK_ID, LINK_ID.left(22) + "-1", null, 12345, 6.4e23, ["x"], {"id": LINK_ID}]
	for value in bad:
		_clean_storage()
		var sdk := make()
		eq(sdk.set_campaign_link(value), false, "refused: %s" % str(value).c_escape())
		root.add_child(sdk)
		sdk.answer_all_ok()
		eq(_session_links(sdk), ["-"], "nothing sent for %s" % str(value).c_escape())
	var sdk := make()
	eq(sdk.set_campaign_link(StringName(LINK_ID)), true, "a StringName link id is accepted")
	eq(sdk.set_campaign_link("zz"), false, "an invalid call is refused")
	eq(sdk.set_campaign_link(null), false, "null is refused")
	root.add_child(sdk)
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID], "an invalid call keeps the earlier valid link")

func test_campaign_link_failed_session_keeps_it() -> void:
	var sdk := make()
	sdk.set_campaign_link(LINK_ID)
	root.add_child(sdk)
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(500, {"error": "internal_error"})
	sdk.advance(10.0)
	sdk.answer(0, "")
	sdk.advance(20.0)
	sdk.answer(429, {"error": "rate_limited"}, ["Retry-After: 5"])
	sdk.advance(5.0)
	sdk.answer(201, {"expiresIn": 86400})
	eq(_session_links(sdk), [LINK_ID, LINK_ID, LINK_ID, LINK_ID], "a 500, offline, 429 and a 201 without a token keep it")
	sdk.flush()
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID, LINK_ID, LINK_ID, LINK_ID, LINK_ID], "the next attempt carries it")
	check(not sdk.session_token.is_empty(), "and opens the session")
	_next_session(sdk)
	eq(_session_links(sdk).back(), "-", "cleared once a session answered 201 with a token")

func test_campaign_link_set_while_in_flight_goes_next() -> void:
	var sdk := make()
	sdk.set_campaign_link(LINK_ID)
	root.add_child(sdk)
	sdk.answer(200, {"trackingEnabled": true})
	eq(_session_links(sdk), [LINK_ID], "the first session carries the first link")
	sdk.set_campaign_link(LINK_ID_2)
	sdk.answer_all_ok()
	_next_session(sdk)
	_next_session(sdk)
	eq(_session_links(sdk), [LINK_ID, LINK_ID_2, "-"], "a link set while a session was opening goes with the next one")

func test_campaign_link_stale_201_still_clears() -> void:
	# The session opened with the link on the server even when the SDK has
	# moved on (a reset dropped it while in flight): it is not sent twice.
	var sdk := make()
	sdk.set_campaign_link(LINK_ID)
	root.add_child(sdk)
	sdk.answer(200, {"trackingEnabled": true})
	sdk.reset_device_id()
	sdk.answer(201, {"token": "old", "expiresIn": 86400})
	eq(sdk.session_token, "", "the stale answer is ignored")
	sdk.track_event("x")
	sdk.flush()
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID, "-"], "the next session carries none")

func test_campaign_link_consent_and_gates() -> void:
	# opt_in: nothing before the yes; the link goes with the first session after it.
	var sdk := make({"consent": "opt_in"})
	eq(sdk.set_campaign_link(LINK_ID), true, "accepted before the yes")
	root.add_child(sdk)
	sdk.flush()
	sdk.advance(3600.0)
	eq(sdk.requests.size(), 0, "no request before the yes")
	sdk.set_tracking_enabled(true)
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID], "goes with the first session after the yes")
	# Opted out: nothing is sent.
	_clean_storage()
	_write("ravensight_optout.save", "1")
	var out := make()
	out.set_campaign_link(LINK_ID)
	root.add_child(out)
	out.flush()
	out.advance(3600.0)
	eq(out.requests.size(), 0, "an opted out player sends nothing")
	# The game's own switch off: nothing is sent.
	_clean_storage()
	var off := make({"enabled": false})
	off.set_campaign_link(LINK_ID)
	root.add_child(off)
	off.flush()
	off.advance(3600.0)
	eq(off.requests.size(), 0, "enabled = false sends nothing")
	# No key: inert, and a web build does not even read the page.
	_clean_storage()
	var keyless := make({"ingest_key": "", "web": true, "fake_search": "?rs_link=" + LINK_ID})
	keyless.set_campaign_link(LINK_ID)
	root.add_child(keyless)
	keyless.flush()
	keyless.advance(3600.0)
	eq(keyless.requests.size(), 0, "no key sends nothing")
	eq(keyless.page_search_reads, 0, "and reads no page address")

func test_campaign_link_playtest_never_attached() -> void:
	OS.set_environment("RAVENSIGHT_PLAYTEST_TOKEN", "pt_tok")
	OS.set_environment("RAVENSIGHT_PLAYTEST_RUN_ID", "run42")
	var sdk := make()
	eq(sdk.set_campaign_link(LINK_ID), true, "accepted")
	root.add_child(sdk)
	sdk.answer_all_ok()
	eq(_session_links(sdk), ["-"], "a playtest session never carries the link")
	eq(sdk._campaign_link, LINK_ID, "and does not clear it")

func test_campaign_link_from_search_vectors() -> void:
	var sdk := make()
	var vectors := {
		"?lang=en&rs_link=%s&utm_source=x" % LINK_ID.to_upper(): LINK_ID,
		"?rs_link=abc": "",
		"?rs_link=" + "g".repeat(24): "",
		"?ref=x": "",
		"": "",
		"?": "",
		"?rs_link=%s&rs_link=%s" % [LINK_ID, LINK_ID_2]: LINK_ID,
		"?rs_link=abc&rs_link=%s" % LINK_ID: "",
		"?a=1&rs_link=%s#frag" % LINK_ID: LINK_ID,
		"?a=1#rs_link=%s" % LINK_ID: "",
		"?rs_link=%36%34b0000000000000000000a1": LINK_ID,
		"?rs_link=%36%34B0000000000000000000A1": LINK_ID,
		"?rs%5Flink=" + LINK_ID: LINK_ID,
		"rs_link=" + LINK_ID: LINK_ID,
		"??rs_link=" + LINK_ID: "",
		"?RS_LINK=" + LINK_ID: "",
		"?rs_link": "",
		"?rs_link=": "",
		"?rs_link=+" + LINK_ID: "",
		"?rs_link=%20" + LINK_ID: "",
		"?rs_link=" + LINK_ID + "%0A": "",
		"?rs_link=" + LINK_ID + "=": "",
		"?&&rs_link=" + LINK_ID + "&&": LINK_ID,
		"?x=%zz&rs_link=" + LINK_ID: LINK_ID,
	}
	for search in vectors:
		eq(sdk._campaign_link_from_search(search), vectors[search], "rs_link from %s" % search)
	# The form decoding is the browser's: "+" is a space, %XX in either case,
	# a broken escape stays as it is.
	eq(sdk._form_decode("a+b%4a%4A%4"), "a bJJ%4", "form decoding")
	eq(sdk._form_decode("%E2%9C%93%zz%"), "✓%zz%", "UTF-8 escapes and broken escapes")

class FakeLocation:
	extends RefCounted
	var search: Variant = ""

func test_campaign_link_page_search_without_eval() -> void:
	# The page's search is read as a property of its location object, so a
	# page whose content policy forbids eval still gives the campaign link.
	var plain: Node = load("res://Ravensight.gd").new()
	var location := FakeLocation.new()
	location.search = "?rs_link=" + LINK_ID
	eq(plain._location_search(location), "?rs_link=" + LINK_ID, "the location's search as text")
	eq(plain._campaign_link_from_search(plain._location_search(location)), LINK_ID, "and the link read from it")
	location.search = 42
	eq(plain._location_search(location), "", "an answer that is not text is nothing")
	eq(plain._location_search(null), "", "no location object is nothing")
	eq(plain._page_search(), "", "no bridge outside a web build is nothing")
	plain.free()
	# No SDK file evaluates JavaScript from text.
	for name in ["Ravensight.gd", "RavensightPlaytestControl.gd", "RavensightReports.gd", "RavensightReportOverlay.gd"]:
		var source := FileAccess.get_file_as_string("res://" + name)
		check(not source.is_empty(), name + " was read")
		check(not source.contains(".eval("), name + " calls no JavaScriptBridge eval")

func test_campaign_link_web_reads_page_once() -> void:
	var sdk := make({"web": true, "fake_search": "?lang=en&rs_link=%s&utm_source=x" % LINK_ID.to_upper()})
	root.add_child(sdk)
	sdk.answer_all_ok()
	eq(_session_links(sdk), [LINK_ID], "a web build sends rs_link from the page address")
	eq(sdk.page_search_reads, 1, "read once, at start")
	_next_session(sdk)
	eq(_session_links(sdk), [LINK_ID, "-"], "and only with the first session")
	eq(sdk.page_search_reads, 1, "never read again")
	check(_nothing_saved_holds(LINK_ID), "never written to disk")
	# A call before start wins over the address; one after start replaces it.
	_clean_storage()
	var early := make({"web": true, "fake_search": "?rs_link=" + LINK_ID})
	early.set_campaign_link(LINK_ID_2)
	root.add_child(early)
	early.answer_all_ok()
	eq(_session_links(early), [LINK_ID_2], "a call before start wins")
	_clean_storage()
	var late := make({"web": true, "fake_search": "?rs_link=" + LINK_ID})
	root.add_child(late)
	late.set_campaign_link(LINK_ID_2)
	late.answer_all_ok()
	eq(_session_links(late), [LINK_ID_2], "a call after start replaces the address's link")
	# No rs_link, or one that is not a link id: nothing.
	for search in ["?ref=x", "?rs_link=abc", "?rs_link=" + "g".repeat(24), ""]:
		_clean_storage()
		var none := make({"web": true, "fake_search": search})
		root.add_child(none)
		none.answer_all_ok()
		eq(_session_links(none), ["-"], "no campaignLink for %s" % search)

func test_campaign_link_native_never_reads_page() -> void:
	var sdk := make({"fake_search": "?rs_link=" + LINK_ID})
	root.add_child(sdk)
	sdk.answer_all_ok()
	eq(_session_links(sdk), ["-"], "a native build never reads a page address")
	eq(sdk.page_search_reads, 0, "and never asks for one")


# --- sampled positions ------------------------------------------------------------

## A getter whose object can be freed, for the GDScript stand-in of a throw.
class Spot extends Object:
	func where() -> Dictionary:
		return {"x": 1.0, "y": 2.0, "level": "yard"}

## Started with the settings answer giving `seconds` (or no field when
## `seconds` is null), a session open and game_started delivered.
func sampling_session(seconds: Variant, props: Dictionary = {}, session_extra: Dictionary = {}) -> Fake:
	var sdk := start(props)
	var settings := {"trackingEnabled": true}
	if seconds != null:
		settings["positionSampling"] = {"intervalSeconds": seconds}
	sdk.answer(200, settings)
	var session := {"token": "tok_first", "expiresIn": 86400}
	if seconds != null:
		session["positionSampling"] = {"intervalSeconds": seconds}
	session.merge(session_extra, true)
	sdk.answer(201, session)
	sdk.answer_all_ok()
	return sdk

## Position samples queued or sent so far (answers every open request first,
## so nothing is counted twice).
func positions(sdk: Fake) -> int:
	sdk.answer_all_ok()
	return sent_count(sdk, "rs_position") + queued_names(sdk).count("rs_position")

func _here() -> Variant:
	return {"x": 3.5, "y": -2.0, "level": "cave_2"}

func test_positions_off_by_default() -> void:
	var sdk := started_with_session()
	check(sdk.sample_positions(_here), "the getter is accepted")
	eq(sdk.get_position_sample_seconds(), 0, "no interval without the answer")
	check(not sdk.is_sampling_positions(), "not sampling")
	for i in 30:
		sdk.advance(2.0)
	eq(positions(sdk), 0, "no samples while the game's settings say nothing")
	eq(Fake.POSITION_SAMPLE_SECONDS, [2, 5, 10, 30, 60], "the allowed intervals")
	eq(Fake.MAX_POSITION_SAMPLES, 3600, "the per session cap")

func test_positions_on_from_session_answer() -> void:
	# The settings answer says nothing; the session answer turns it on.
	var sdk := start()
	sdk.answer(200, {"trackingEnabled": true})
	sdk.answer(201, {"token": "t1", "expiresIn": 86400, "positionSampling": {"intervalSeconds": 5}})
	sdk.answer_all_ok()
	eq(sdk.get_position_sample_seconds(), 5, "interval read from the session answer")
	sdk.sample_positions(_here)
	check(sdk.is_sampling_positions(), "sampling")
	sdk.advance(4.0)
	eq(positions(sdk), 0, "nothing before the first interval")
	sdk.advance(1.0)
	eq(positions(sdk), 1, "one sample at 5 seconds")
	sdk.advance(5.0)
	sdk.advance(5.0)
	eq(positions(sdk), 3, "one per interval")
	sdk.advance(60.0)
	eq(positions(sdk), 4, "a long frame sends one sample, never a burst")

func test_positions_event_name_and_data() -> void:
	var sdk := sampling_session(2, {"flush_interval": 100000.0})
	sdk.sample_positions(_here)
	sdk.advance(2.0)
	eq(last_name(sdk), "rs_position", "event name")
	eq(last_data(sdk), {"rs_kind": "position", "rs_x": 3.5, "rs_y": -2.0, "level": "cave_2"}, "event data exactly")
	sdk.sample_positions(func(): return {"position": Vector2(7, 8), "level": &"yard"})
	sdk.advance(2.0)
	eq(last_data(sdk), {"rs_kind": "position", "rs_x": 7.0, "rs_y": 8.0, "level": "yard"}, "a Vector2 position and a StringName level")
	eq(typeof(last_data(sdk)["rs_x"]), TYPE_FLOAT, "rs_x is a float")
	sdk.sample_positions(func(): return {"x": 4, "y": 0, "level": "pit"})
	sdk.advance(2.0)
	eq(last_data(sdk), {"rs_kind": "position", "rs_x": 4.0, "rs_y": 0.0, "level": "pit"}, "whole numbers are sent as floats")
	sdk.flush()
	var sent: Dictionary = {}
	for r in sdk.requests:
		if r["path"] == "/track/batch":
			for e in sdk.events_in(r):
				if e["event"] == "rs_position":
					sent = e["data"]
	eq(sent.get("rs_kind"), "position", "rs_kind on the wire")
	eq(float(sent.get("rs_x")), 4.0, "rs_x on the wire")
	check(sent.has("rs_event_id"), "an event id like every other event")

func test_positions_settings_change_restarts_and_zero_stops() -> void:
	var sdk := sampling_session(10)
	sdk.sample_positions(_here)
	sdk.advance(8.0)
	# A later settings answer (a re-check) changes the interval: the timer restarts.
	sdk._on_settings_response(200, PackedStringArray(), JSON.stringify({"trackingEnabled": true, "positionSampling": {"intervalSeconds": 5}}).to_utf8_buffer())
	eq(sdk.get_position_sample_seconds(), 5, "new interval")
	sdk.advance(4.0)
	eq(positions(sdk), 0, "restarted: the old 10 second tick does not fire at 10")
	sdk.advance(1.0)
	eq(positions(sdk), 1, "first sample 5 seconds after the change")
	# The same interval again keeps the schedule.
	sdk.advance(3.0)
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 5}})
	sdk.advance(2.0)
	eq(positions(sdk), 2, "an unchanged interval does not restart")
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 0}})
	check(not sdk.is_sampling_positions(), "0 stops")
	for i in 10:
		sdk.advance(5.0)
	eq(positions(sdk), 2, "nothing after 0")
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 2}})
	sdk.advance(2.0)
	eq(positions(sdk), 3, "on again without calling sample_positions again")
	sdk._apply_position_sampling({})
	check(not sdk.is_sampling_positions(), "an answer without the field is off")

func test_positions_bad_intervals_are_off() -> void:
	var sdk := started_with_session()
	sdk.sample_positions(_here)
	for bad in [1, 0, 3, 5.5, -5, 120, "5", null, true]:
		sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": bad}})
		eq(sdk.get_position_sample_seconds(), 0, "interval %s is off" % str(bad))
	sdk._apply_position_sampling({"positionSampling": 5})
	eq(sdk.get_position_sample_seconds(), 0, "a bare number is off")
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 30.0}})
	eq(sdk.get_position_sample_seconds(), 30, "a whole number parsed as a float is on")
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 1}})
	for i in 10:
		sdk.advance(1.0)
	eq(positions(sdk), 0, "1 second is off: no samples")

func test_positions_cap_and_reset_on_new_session() -> void:
	var sdk := sampling_session(2, {"mobile": true})
	sdk.sample_positions(_here)
	for i in Fake.MAX_POSITION_SAMPLES + 20:
		sdk.advance(2.0)
		if i % 50 == 0:
			sdk.answer_all_ok()
	eq(positions(sdk), Fake.MAX_POSITION_SAMPLES, "at most 3,600 samples in one session")
	# A new session opens (back from the background past the timeout).
	sdk.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	sdk.fake_unix += 1800
	sdk.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.answer(202, {})
	eq(sdk.unanswered()[0]["path"], "/session", "a new session opens")
	sdk.answer(201, {"token": "tok_second", "expiresIn": 86400, "positionSampling": {"intervalSeconds": 2}})
	var before := positions(sdk)
	sdk.advance(2.0)
	sdk.advance(2.0)
	eq(positions(sdk) - before, 2, "the count starts over in the new session")
	# A session answer without the field turns sampling off.
	sdk._drop_session()
	sdk.flush()
	eq(sdk.unanswered()[0]["path"], "/session", "a third session opens")
	sdk.answer(201, {"token": "tok_third", "expiresIn": 86400})
	check(not sdk.is_sampling_positions(), "a session answer without positionSampling is off")

func test_positions_need_consent() -> void:
	var sdk := start({"consent": "opt_in"})
	sdk.sample_positions(_here)
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 2}})
	check(not sdk.is_sampling_positions(), "not sampling before the yes")
	for i in 10:
		sdk.advance(2.0)
	eq(sdk.pending_events.size(), 0, "nothing queued without consent")
	eq(sdk.requests.size(), 0, "nothing sent without consent")
	# Opting out stops a running sampler.
	var on := sampling_session(2)
	on.sample_positions(_here)
	on.advance(2.0)
	eq(positions(on), 1, "sampling before the opt-out")
	on.set_tracking_enabled(false)
	check(not on.is_sampling_positions(), "the opt-out stops sampling")
	for i in 5:
		on.advance(2.0)
	eq(on.pending_events.size(), 0, "nothing after the opt-out")

func test_positions_need_a_key() -> void:
	var sdk := start({"ingest_key": "", "optional": true})
	sdk.sample_positions(_here)
	sdk._apply_position_sampling({"positionSampling": {"intervalSeconds": 2}})
	for i in 10:
		sdk.advance(2.0)
	check(not sdk.is_sampling_positions(), "never sampling without a key")
	eq(sdk.pending_events.size(), 0, "nothing queued")
	eq(sdk.requests.size(), 0, "nothing sent")

func test_positions_stop_while_inactive() -> void:
	var sdk := sampling_session(2)
	sdk.sample_positions(_here)
	sdk.set_enabled(false)
	check(not sdk.is_sampling_positions(), "set_enabled(false) stops sampling")
	for i in 5:
		sdk.advance(2.0)
	eq(positions(sdk), 0, "nothing while disabled")
	sdk.set_enabled(true)
	sdk.answer_all_ok()
	sdk.advance(2.0)
	eq(positions(sdk), 1, "back on with the game")
	sdk._on_server_tracking_disabled()
	check(not sdk.is_sampling_positions(), "the kill switch stops sampling")

func test_positions_stop_while_backgrounded_or_hidden() -> void:
	var phone := sampling_session(2, {"mobile": true})
	phone.sample_positions(_here)
	phone.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	for i in 5:
		phone.advance(2.0)
	eq(positions(phone), 0, "nothing while in the background")
	phone.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	phone.advance(2.0)
	eq(positions(phone), 1, "sampling again once back")
	var page := sampling_session(2, {"web": true})
	page.sample_positions(_here)
	page.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	for i in 5:
		page.advance(2.0)
	eq(positions(page), 0, "nothing while the page is hidden")
	page.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	page.advance(2.0)
	eq(positions(page), 1, "sampling again when shown")
	var desk := sampling_session(2)
	desk.sample_positions(_here)
	desk.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	desk.advance(2.0)
	eq(positions(desk), 1, "focus loss on desktop is not a pause")

func test_positions_null_getter_sends_nothing() -> void:
	var sdk := sampling_session(2)
	check(not sdk.sample_positions(Callable()), "an empty Callable is refused")
	check(not sdk.is_sampling_positions(), "and nothing starts")
	sdk.sample_positions(func(): return null)
	for i in 5:
		sdk.advance(2.0)
	eq(positions(sdk), 0, "a null position sends nothing")
	check(not sdk._position_shape_warned, "null is not a bad shape")

func test_positions_freed_getter_warns_once() -> void:
	# GDScript has no exceptions: a getter whose object is gone is the stand-in.
	var sdk := sampling_session(2)
	var spot := Spot.new()
	check(sdk.sample_positions(Callable(spot, "where")), "accepted while valid")
	sdk.advance(2.0)
	eq(positions(sdk), 1, "sampled while the object lives")
	spot.free()
	for i in 5:
		sdk.advance(2.0)
	eq(positions(sdk), 1, "nothing once the object is freed")
	check(sdk._position_freed_warned, "warned once")
	check(sdk.is_sampling_positions(), "the game keeps running and the timer stays")

func test_positions_bad_shape_warns_once() -> void:
	var sdk := sampling_session(2)
	var bad: Array = [
		Vector2(1, 2),
		"cave",
		{"x": 1.0, "y": 2.0},
		{"x": 1.0, "y": 2.0, "level": ""},
		{"x": 1.0, "y": 2.0, "level": 7},
		{"x": NAN, "y": 2.0, "level": "a"},
		{"x": 1.0, "y": INF, "level": "a"},
		{"x": "1", "y": 2.0, "level": "a"},
		{"position": Vector2(NAN, 0), "level": "a"},
	]
	for value in bad:
		var v = value
		sdk.sample_positions(func(): return v)
		sdk.advance(2.0)
	eq(positions(sdk), 0, "no sample for any bad shape")
	check(sdk._position_shape_warned, "warned")
	sdk.sample_positions(_here)
	sdk.advance(2.0)
	eq(positions(sdk), 1, "a good position afterwards is sent")

func test_positions_stop_and_exit_tree() -> void:
	var sdk := sampling_session(2)
	sdk.sample_positions(_here)
	sdk.advance(2.0)
	sdk.stop_sampling_positions()
	check(not sdk.is_sampling_positions(), "stopped")
	for i in 5:
		sdk.advance(2.0)
	eq(positions(sdk), 1, "nothing after stop")
	sdk.sample_positions(_here)
	check(sdk.is_sampling_positions(), "started again")
	root.remove_child(sdk)
	check(not sdk.is_sampling_positions(), "leaving the tree stops sampling")
	sdk.advance(2.0)
	eq(queued_names(sdk).count("rs_position"), 0, "nothing after leaving the tree")
	sdk.free()
