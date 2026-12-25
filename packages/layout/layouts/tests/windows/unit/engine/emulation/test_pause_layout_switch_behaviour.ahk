; tests/unit/layouts/engine/emulation/test_pause_layout_switch_behaviour.ahk

; ==============================================================================
; MODULE: Pause Layout Switch Behaviour Tests
; DESCRIPTION:
; What layouts/engine/emulation/pause_layout_switch.ahk does when a setting is
; absent, a write is refused, the switch port answers anything but 1, or the
; tray lists a layout that is no longer installed.
; ==============================================================================

#Requires AutoHotkey v2.0





; Runs Body with Features replaced, then restores them and the session's choice.
_PLSB_With(Layout, Body) {
	global Features
	Saved := Features, Applied := PauseLayoutSwitchState.event_applied
	try {
		Features := Map("layout", Layout)
		PauseLayoutSwitchState.event_applied := false
		Body.Call()
	} finally Features := Saved, PauseLayoutSwitchState.event_applied := Applied
}

_PLSB_Settings() {
	Settings := PauseLayoutSwitch_Settings(Map("layout", Map("on_pause", "0000040C")))
	AssertEqual(3, Settings.Count)
	AssertEqual("0000040C", Settings["on_pause"], "a stored layout is read")
	AssertEqual("", Settings["on_resume"], "an absent one changes nothing")
	AssertFalse(Settings["enabled"], "the switch is off by default")
	for Unloaded in [0, Map(), Map("layout", "outdated")]
		AssertThrows(((Value) => PauseLayoutSwitch_Settings(Value)).Bind(Unloaded), "settings not loaded #" . A_Index)
}
Test("pause layout switch behaviour: an absent setting reads as its default", _PLSB_Settings)

; A switch port that answers Value.
_PLSB_Answer(Value, Id) => Value

_PLSB_Verdicts() => _PLSB_With(Map("pause_switch_enabled", true, "on_pause", "0000040C", "on_resume", ""), _PLSB_VerdictsBody)
_PLSB_VerdictsBody() {
	for Answer in ["1", 1.0, 0, 2, ""]
		AssertEqual(0, PauseLayoutSwitch_Apply("pause", _PLSB_Answer.Bind(Answer)), "answer #" . A_Index . " is no switch")
	AssertEqual(1, PauseLayoutSwitch_Apply("pause", (Id) => true))
	AssertTrue(PauseLayoutSwitchState.event_applied, "an event chose the layout")
	; The start leaves an event's choice alone, even one that selects nothing.
	PauseLayoutSwitchState.event_applied := false
	Asked := 0
	AssertEqual(1, PauseLayoutSwitch_Apply("resume", (Id) => Asked += 1))
	AssertEqual(1, PauseLayoutSwitch_ApplyStartup(1, (Id) => Asked += 1))
	AssertEqual(0, Asked, "a resume that keeps the layout is a choice too")
}
Test("pause layout switch behaviour: only an exact 1 is a switched layout", _PLSB_Verdicts)

_PLSB_Persistence() => _PLSB_With(Map(), _PLSB_PersistenceBody)
_PLSB_PersistenceBody() {
	global Features
	Written := [], Redrawn := 0
	Writer := (Verdict) => ((Source, Path, Value) => (Written.Push([Source, Path, Value]), Verdict))
	AssertEqual(1, PauseLayoutSwitch_Set("layout.on_pause", "0000040C", Writer(1), () => Redrawn += 1))
	AssertTrue(Written[1][1] == Features, "the live settings are written")
	AssertEqual("layout.on_pause", Written[1][2]), AssertEqual("0000040C", Written[1][3])
	AssertEqual(1, Redrawn, "the tray shows the saved choice")
	for Refused in [0, "1", 2]
		AssertEqual(0, PauseLayoutSwitch_Set("layout.on_pause", "", Writer(Refused), () => Redrawn += 1), "refusal #" . A_Index)
	AssertEqual(1, Redrawn, "a refused write redraws nothing")
}
Test("pause layout switch behaviour: the tray is redrawn only after a saved setting", _PLSB_Persistence)

_PLSB_Rows() => _PLSB_With(Map("pause_switch_enabled", false, "on_pause", "DEADBEEF", "on_resume", ""), _PLSB_RowsBody)
_PLSB_RowsBody() {
	Writes := []
	Choices := () => [Map("id", "0000040C", "label", "French", "hkl", 1)]
	Rows := PauseLayoutSwitch_MenuRows(Choices, (Path, Value) => Writes.Push(Path . "=" . Value))
	AssertFalse(Rows[1].Get("checked", false), "the switch is off")
	AssertContains(Rows[2]["label"], "DEADBEEF", "a layout no longer installed is named by its identifier")
	Rows[1]["action"].Call()
	AssertEqual("layout.pause_switch_enabled=1", Writes[1], "its row turns it on")
}
Test("pause layout switch behaviour: a layout no longer installed keeps its identifier", _PLSB_Rows)
