; tests/unit/settings/data/test_pause_switch_targets.ahk

; ==============================================================================
; MODULE: Pause Switch Target Tests
; DESCRIPTION:
; The keyboard layout a pause, a resume, a quit or a start selects. Anything but
; an exact stored "on" leaves the user's layout where it is.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk




_TPST_Settings(Enabled) => Map("enabled", Enabled, "on_pause", "0x40C", "on_resume", "0x409")

_TPST_TargetOfEachEvent() {
	Settings := _TPST_Settings(true)
	AssertEqual("0x40C", PauseSwitchPolicyTarget(Settings, "pause"))
	AssertEqual("0x409", PauseSwitchPolicyTarget(Settings, "resume"))
	AssertEqual("0x40C", PauseSwitchPolicyTarget(Settings, "quit"), "a quit leaves the pause layout")
	for Enabled in [false, "1", 1.0, 2, ""]
		AssertEqual("", PauseSwitchPolicyTarget(_TPST_Settings(Enabled), "pause"), "only an exact true is on")
	AssertEqual("", PauseSwitchPolicyTarget(Map("on_pause", "0x40C"), "pause"), "unset means off")
	AssertEqual("", PauseSwitchPolicyTarget(Map("enabled", true), "resume"), "no target, no change")
	AssertEqual("", PauseSwitchPolicyTarget(Map("enabled", true, "on_pause", 1036), "pause"), "no layout id")
}
Test("pause switch: each event selects its own layout only when switched on", _TPST_TargetOfEachEvent)

_TPST_Refusals() {
	for Event in ["start", "Pause", "", 1]
		AssertRefused("ValueError", "unknown pause switch event: " . Event,
			PauseSwitchPolicyTarget.Bind(_TPST_Settings(true), Event))
	AssertRefused("TypeError", "pause switch settings must be a Map", PauseSwitchPolicyTarget.Bind("settings", "pause"))
}
Test("pause switch: an unknown event or missing settings is refused", _TPST_Refusals)

_TPST_StartupEvent() {
	AssertEqual("pause", PauseSwitchPolicyStartupEvent(true))
	AssertEqual("resume", PauseSwitchPolicyStartupEvent(false))
	for Value in [2, -1, "1", 1.0, "paused"]
		AssertRefused("TypeError", "the startup pause state must be a boolean", PauseSwitchPolicyStartupEvent.Bind(Value))
}
Test("pause switch: a start applies the layout of the state it settled in", _TPST_StartupEvent)

_TPST_TargetValues() {
	AssertTrue(PauseSwitchPolicyValidTarget("0x40C"))
	AssertTrue(PauseSwitchPolicyValidTarget(""), "no change")
	AssertFalse(PauseSwitchPolicyValidTarget(1036))
	AssertEqual("0x40C", PauseSwitchPolicyTargetId("0x40C"))
	AssertEqual("", PauseSwitchPolicyTargetId(1036))
}
Test("pause switch: only text is a layout target", _TPST_TargetValues)
