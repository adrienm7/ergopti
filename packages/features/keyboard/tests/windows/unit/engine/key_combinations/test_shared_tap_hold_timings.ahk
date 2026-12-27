; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_shared_tap_hold_timings.ahk

; ==============================================================================
; MODULE: Shared Tap-Hold Timings
; DESCRIPTION:
; The delays every tap-hold reads: loaded from the shared registry at boot, two
; of them set by the user in config.toml. A value that cannot be used is
; reported by its text and the declared one applies, so a typing mistake in the
; file never makes a key wait for ever or fire at once.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/core/report_child.ahk

_STHT_Registry() {
	KTX_World(KTX_Scene(), _STHT_RegistryBody)
}
_STHT_RegistryBody() {
	global TAP_MIN_DURATION_MS := "", KEY_REPEAT_INITIAL_DELAY_MS := "", KEY_REPEAT_INTERVAL_MS := "", ONE_SHOT_SHIFT_TIMEOUT_SEC := ""
	global TAPHOLD_DEFAULT_ACTIVATION_SECONDS := "", TAP_COPY_VERIFY_MS := "", TAPHOLD_MAX_ACTIVATION_SECONDS := ""
	Known := Map("copy_verify_ms", 11, "tap_min_duration_ms", 12, "key_repeat_initial_delay_ms", 13, "key_repeat_interval_ms", 14,
		"one_shot_shift_timeout_ms", 1500, "default_activation_ms", 250, "max_activation_ms", 2500)
	KCX_Watch(Map("TimingsGet", (Section, Key) => Section == "tap_hold" ? Known[Key] : 0,
		"TimingsGetSec", (Section, Key) => Section == "tap_hold" ? Known[Key] / 1000 : 0), (*) => TapHoldsLoadTimings())
	AssertEqual("11 12 12 13 14 1.5 0.25 2.5", TAP_COPY_VERIFY_MS . " " . TAP_MIN_DURATION_MS . " " . TapMinDurationMs() . " " . KEY_REPEAT_INITIAL_DELAY_MS
		. " " . KEY_REPEAT_INTERVAL_MS . " " . ONE_SHOT_SHIFT_TIMEOUT_SEC . " " . TAPHOLD_DEFAULT_ACTIVATION_SECONDS . " " . TAPHOLD_MAX_ACTIVATION_SECONDS,
		"each delay is the registry's, in its own unit")
}
Test("shared tap-hold timings: the delays are those of the shared registry", _STHT_Registry)

; Reads a setting from the cache, and from the typed text of the boot when it is given.
_STHT_Read(Fn, Cache, Typed := "") {
	Boot := Typed == "" ? 0 : ConfigTomlDecodeSnapshot("[tap_holds]`n" . Typed . "`n")
	return KTX_Tell(KTX_Scene({ Doors: Map("ConfigTomlBootSnapshot", Boot, "ManifestDefaultFor", 700,
		"TimingsGet", (Section, Key) => Section . "." . Key == "tap_hold.one_shot_shift_timeout_ms" ? 1500 : 9) }), () => Fn.Call(Cache))
}
_STHT_LoneTapWindow() {
	KTX_World(KTX_Scene(), _STHT_LoneTapWindowBody)
}
_STHT_LoneTapWindowBody() {
	global TAP_HOLD_LONE_TAP_MAX_MS
	Read := (Cache, Typed?) => _STHT_Read(TapHoldLoneTapReadConfig, Cache, Typed?) . "in force " . TAP_HOLD_LONE_TAP_MAX_MS
	Said := (Value) => Map("tap_holds", Map("lone_modifier_tap_max_ms", Value))
	TAP_HOLD_LONE_TAP_MAX_MS := 5
	AssertEqual("'' | I<Lone modifier tap window not set: the default 700 ms applies.> | in force 700", Read(0), "with no configuration, the declared window")
	AssertEqual("'' | I<Lone modifier tap window not set: the default 700 ms applies.> | in force 700", Read(Map("tap_holds", "text")), "or with nothing readable")
	AssertEqual("'' | I<Lone modifier tap window not set: the default 700 ms applies.> | in force 700", Read(Map("tap_holds", Map())), "or with nothing said")
	AssertEqual("'' | I<Lone modifier tap window read: 400 ms.> | in force 400", Read(Said("400")), "the window of the file")
	AssertEqual("'' | I<Lone modifier tap window read: 0 ms.> | in force 0", Read(Said(0)), "0 is the strict tap-hold")
	AssertEqual("'' | I<Lone modifier tap window read: 450 ms.> | in force 450", Read(Said(400), "lone_modifier_tap_max_ms = 450"), "the text of the file wins over the cache")
	AssertEqual("'' | W<[tap_holds] lone_modifier_tap_max_ms = 'soon' is refused (value_check: tap_holds.lone_modifier_tap_max_ms refused (wrong_type): soon): the default 700 ms applies.> | in force 700", Read(Said("soon")), "a word is refused")
	AssertEqual("'' | W<[tap_holds] lone_modifier_tap_max_ms = '-1' is refused (value_check: tap_holds.lone_modifier_tap_max_ms refused (below_minimum): -1): the default 700 ms applies.> | in force 700", Read(Said(-1)), "so is a time before now")
	AssertEqual("'' | W<[tap_holds] lone_modifier_tap_max_ms = 'Map' is refused (value_check: tap_holds.lone_modifier_tap_max_ms refused (wrong_type): Map): the default 700 ms applies.> | in force 700", Read(Said(Map())), "and what is no value at all")
}
Test("shared tap-hold timings: the lone tap window is the file's, or the declared one", _STHT_LoneTapWindow)

_STHT_OneShotTimeout() {
	KTX_World(KTX_Scene(), _STHT_OneShotTimeoutBody)
}
_STHT_OneShotTimeoutBody() {
	global ONE_SHOT_SHIFT_TIMEOUT_SEC
	Read := (Cache, Typed?) => _STHT_Read(TapHoldOneShotTimeoutReadConfig, Cache, Typed?) . "in force " . ONE_SHOT_SHIFT_TIMEOUT_SEC
	Said := (Value) => Map("tap_holds", Map("sticky_timeout_ms", Value))
	AssertEqual("'' | I<One-shot Shift timeout not set: the default 1500 ms applies.> | in force 1.5", Read(0), "with no configuration, the registry's timeout")
	AssertEqual("'' | I<One-shot Shift timeout not set: the default 1500 ms applies.> | in force 1.5", Read(Map("tap_holds", "text")), "or with nothing readable")
	AssertEqual("'' | I<One-shot Shift timeout not set: the default 1500 ms applies.> | in force 1.5", Read(Map("tap_holds", Map())), "or with nothing said")
	AssertEqual("'' | I<One-shot Shift timeout read: 2500 ms.> | in force 2.5", Read(Said("2500")), "the timeout of the file")
	AssertEqual("'' | I<One-shot Shift timeout read: 0 ms.> | in force 0.0", Read(Said(0)), "0 is no time limit")
	AssertEqual("'' | I<One-shot Shift timeout read: 3500 ms.> | in force 3.5", Read(Said(2500), "sticky_timeout_ms = 3500"), "the text of the file wins over the cache")
	AssertEqual("'' | W<[tap_holds] sticky_timeout_ms = 'soon' is refused (tap_holds.sticky_timeout_ms must be 0 (no time limit) or a positive whole number of milliseconds.): the default 1500 ms applies.> | in force 1.5", Read(Said("soon")), "a word is refused")
	AssertEqual("'' | W<[tap_holds] sticky_timeout_ms = 'Map' is refused (tap_holds.sticky_timeout_ms must be 0 (no time limit) or a positive whole number of milliseconds.): the default 1500 ms applies.> | in force 1.5", Read(Said(Map())), "and what is no value at all")
	for Row in [[0, ""], [500, " T0.5"], [2000, " T2.0"]] {
		TapHoldSetOneShotTimeoutMs(Row[1])
		AssertEqual(Row[2] . " " . Row[1], TapHoldOneShotHookTimeoutOption() . " " . TapHoldOneShotTimeoutMs(), "a wait of " . Row[1] . " ms")
	}
	for Bad in [-1, 1.5, "500", Map()]
		AssertEqual("ValueError of TapHoldValidOneShotTimeoutMs: tap_holds.sticky_timeout_ms must be 0 (no time limit) or a positive whole number of milliseconds. ["
			. (IsObject(Bad) ? "Map" : Bad) . "]", KCX_Raised(TapHoldSetOneShotTimeoutMs, Bad), KCX_Told(Bad))
	ONE_SHOT_SHIFT_TIMEOUT_SEC := "soon"
	AssertEqual("TypeError of TapHoldOneShotTimeoutMs: The one-shot timeout in force is not a number. [String]", KCX_Raised(TapHoldOneShotTimeoutMs))
}
Test("shared tap-hold timings: the one-shot Shift timeout is the file's, or the registry's", _STHT_OneShotTimeout)

_STHT_LongestTap() {
	KTX_World(KTX_Scene(), _STHT_LongestTapBody)
}
_STHT_LongestTapBody() {
	global TapHold, TAP_HOLD_LONE_TAP_MAX_MS := 400, TAPHOLD_ROLL_KEYS
	TapHold := Map("keys", Map("left_shift", Map("tap_action", "one_shot_shift"), "caps_lock", Map("tap_action", "copy")), "layers", Map())
	AssertEqual(1, TAPHOLD_ROLL_KEYS.Has("space"), "prerequisite: Space is a typing key")
	for Row in [["caps_lock", 0.2, 400, "a modifier key pressed alone taps up to the window"], ["caps_lock", 0.5, 500, "or to its own threshold when it is longer"],
			["space", 0.2, 200, "a typing key keeps its threshold"], ["left_shift", 0.2, 200, "so does a one-shot Shift"]]
		AssertEqual(Row[3], Round(TapHoldTapMaxMs(Row[1], Row[2])), Row[4])
	TAP_HOLD_LONE_TAP_MAX_MS := ""
	AssertEqual("650 650", KCX_Watch(Map("ManifestDefaultFor", 650), (*) => TapHoldLoneTapMaxMs()).Length ? TapHoldLoneTapMaxMs() . " " . TAP_HOLD_LONE_TAP_MAX_MS : "",
		"a window not read yet is the declared one")
}
Test("shared tap-hold timings: a modifier key pressed alone taps for longer", _STHT_LongestTap)

; What the driver holds before the registry is read: a name declared, no delay
; made up. A child process reads the file alone.
_STHT_BeforeTheRegistry() {
	AssertChildReport(["delays", "0 0 0 0 0 0", "window", "''", "bounds", "5 3", "dispatch", "'' 0 0 0 0 0 ''", "reasons",
		"another key during hold, first key of a key combination, another key in the key history during hold", "copy", "1 0 0", "state", "0 0 0 0 0 0 0 0 0 0 0",
		"press", "done 1", "click", "done other input", "wheel", "done 1", "claim", "done 1", "teardown", "done 1", "keyboard", "LCtrl asked, LCtrl asked for P"],
		TestReportOfChild("fixtures\keyboard\tap_hold_at_load_body.ahk"))
}
Test("shared tap-hold timings: before the registry is read no delay is made up", _STHT_BeforeTheRegistry)
