; tests/unit/layouts/engine/emulation/test_emulation_switch.ahk

; ==============================================================================
; MODULE: Emulated Layout Switch Tests (Windows)
; DESCRIPTION:
; Replays the shared cases macOS and Linux replay (emulation_switch_vectors.json)
; through layouts/engine/keylayout/emulation_switch.ahk, then pins what one press
; does: one choice through the menu's route, one notice that names the layout,
; and nothing chosen when there is nowhere to go.
; ==============================================================================

#Requires AutoHotkey v2.0

_ESW_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\emulation_switch_vectors.json", "UTF-8"))
}

_ESW_ReplaysTargets() {
	Vectors := _ESW_Vectors()
	AssertTrue(Vectors["targets"].Length > 0, "the vectors hold cases")
	for Vector in Vectors["targets"] {
		Choice := EmulationSwitch_Target(Vector["request"], Vectors["catalogue"], Vector["current"], Vector["recents"],
			Vector.Get("id", ""), &Refusal)
		AssertEqual(Vector.Get("expected", ""), Choice is Map ? Choice["value"] : "", Vector["name"])
		AssertEqual(Vector.Get("reason", ""), Refusal, Vector["name"])
	}
	AssertThrows(() => EmulationSwitch_Target("sideways", Vectors["catalogue"], "none", []))
}
Test("emulated layout switch: every shared case (emulated-layout-switch)", _ESW_ReplaysTargets)

_ESW_ReplaysRecords() {
	Vectors := _ESW_Vectors()
	AssertTrue(Vectors["replacing"].Length > 0, "the vectors hold cases")
	for Vector in Vectors["replacing"] {
		Joined := ""
		for Id in EmulationRecents_Replacing(Vector["recents"], Vector["current"] == "none" ? "" : Vector["current"],
				Vector["choice"] == "none" ? "" : Vector["choice"])
			Joined .= Id . ","
		Expected := ""
		for Id in Vector["expected"]
			Expected .= Id . ","
		AssertEqual(Expected, Joined, Vector["name"])
	}
}
Test("emulated layout switch: what a change records (emulated-layout-switch)", _ESW_ReplaysRecords)

; Runs one request over the shared catalogue and returns what the driver was asked.
_ESW_Press(Request, Id := "", Current := "bepo", Recents := unset, Accepted := true) {
	if !IsSet(Recents)
		Recents := ["bepo", "ergol"]
	Asked := Map("chosen", [], "notices", [])
	Catalogue := _ESW_Vectors()["catalogue"]
	Ports := Map("catalogue", () => Catalogue, "current", () => Current, "recents", () => Recents,
		"choose", (Choice) => (Asked["chosen"].Push(Choice), Accepted),
		"notify", (Text, Level) => Asked["notices"].Push(Level . ": " . Text))
	Asked["result"] := EmulationSwitch_Run(Request, Id, Ports)
	return Asked
}

_ESW_OnePress() {
	Asked := _ESW_Press("next")
	AssertTrue(Asked["result"])
	AssertEqual("ergol", Asked["chosen"][1])
	AssertEqual(1, Asked["notices"].Length)
	AssertContains(Asked["notices"][1], "Ergo-L")
	Again := _ESW_Press("given", "bepo")
	AssertTrue(Again["result"])
	AssertEqual(0, Again["chosen"].Length, "the layout in force is not chosen again: that would restart the driver")
	AssertContains(Again["notices"][1], "Bépo")
	Alone := _ESW_Press("next", , "none", [])
	AssertFalse(Alone["result"])
	AssertEqual("warning: " . t("notify.emulated_layout_alone"), Alone["notices"][1])
	Absent := _ESW_Press("given", "halmak")
	AssertFalse(Absent["result"])
	AssertEqual("warning: " . t("notify.emulated_layout_absent"), Absent["notices"][1])
	Refused := _ESW_Press("last", , , , false)
	AssertFalse(Refused["result"])
	AssertEqual(0, Refused["notices"].Length, "the menu's route already told its refusal")
}
Test("emulated layout switch: one press chooses once and names the layout (emulated-layout-switch)", _ESW_OnePress)

_ESW_BindingValues() {
	for Value in ["none", "bepo", "ergopti"]
		AssertTrue(GestureValidateActionParameter("emulated_layout_choose", Value), Value)
	for Value in ["", "Bépo", "../x", "1a"] {
		AssertFalse(GestureValidateActionParameter("emulated_layout_choose", Value, &Refusal), Value)
		AssertEqual(t("dialog.gestures.param_err_emulated_layout"), Refusal)
	}
	AssertEqual(t("dialog.gestures.param_emulated_layout"), GestureActionParameterPrompt("emulated_layout_choose"))
}
Test("emulated layout switch: a binding names a layout by its id (emulated-layout-switch)", _ESW_BindingValues)
