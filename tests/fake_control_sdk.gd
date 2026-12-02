# The fake SDK with the playtest runner's variables and platform under the
# test's control, for the pause hook tests in tests/playtest_control.gd.
extends "res://tests/fake_ravensight.gd"

var fake_env: Dictionary = {}
var fake_platform: String = "desktop"

func _playtest_control_env() -> Dictionary:
	return fake_env

func _playtest_platform() -> String:
	return fake_platform
