# The fake SDK with the playtest runner's variables and platform under the
# test's control, for the pause hook tests in tests/playtest_control.gd.
extends "res://tests/fake_ravensight.gd"

var fake_env: Dictionary = {}
var fake_platform: String = "desktop"

func _playtest_control_env() -> Dictionary:
	return fake_env

func _playtest_platform() -> String:
	return fake_platform

# The web page (contract section 10): whether it is marked, and every text
# the SDK published behind window.__ravensightView3d.
var fake_web_marked: bool = false
var web_published: Array = []

func _web_page_marked() -> bool:
	return fake_web_marked

func _web_publish_view3d(text: String) -> bool:
	web_published.append(text)
	return true
