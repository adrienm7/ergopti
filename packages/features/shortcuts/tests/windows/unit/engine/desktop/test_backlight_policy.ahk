; tests/unit/shortcuts/engine/desktop/test_backlight_policy.ahk

; ==============================================================================
; MODULE: Backlight Readback Policy
; DESCRIPTION:
; What the driver accepts as a screen having reached the requested brightness
; (catalog/platforms/windows/brightness.ahk): the target of one step, clamped to
; 0..100, and a receipt accepted only when it is complete, of this action and
; every display reads back its target.
; ==============================================================================

#Requires AutoHotkey v2.0




_TBLP_Data() {
	return Map("version", 1, "step_percent", 5, "max_displays", 3,
		"actions", Map("brightness_up", Map("direction", 1), "brightness_down", Map("direction", -1)))
}

_TBLP_Target() {
	Data := _TBLP_Data()
	for Row in [["brightness_up", 0, 5], ["brightness_up", 98, 100], ["brightness_up", 100, 100],
			["brightness_down", 100, 95], ["brightness_down", 3, 0], ["brightness_down", 0, 0],
			["brightness_up", 40, 45], ["brightness_down", 40, 35]]
		AssertEqual(Row[3], BrightnessTarget(Data, Row[1], Row[2]), Row[1] . " from " . Row[2])
	for Before in [-1, 101, 40.0, "40"] {
		Message := ""
		try BrightnessTarget(Data, "brightness_up", Before)
		catch ValueError as Err
			Message := Err.Message
		AssertEqual("Invalid native screen brightness percentage.", Message, "refused: " . Before)
	}
}
Test("backlight policy: one step from an admitted reading, clamped (backlight-policy)", _TBLP_Target)

_TBLP_Row(Before := 40, Target := 45, After := 45) {
	return Map("before", Before, "target", Target, "after", After)
}

_TBLP_Receipt(Changes*) {
	Receipt := Map("version", 1, "action", "brightness_up", "status", "applied", "displays", [_TBLP_Row()])
	loop Changes.Length // 2
		Receipt[Changes[2 * A_Index - 1]] := Changes[2 * A_Index]
	return Receipt
}

_TBLP_Accepts(Receipt) {
	return BrightnessAcknowledged(_TBLP_Data(), "brightness_up", Receipt)
}

_TBLP_Accepted() {
	AssertEqual(true, _TBLP_Accepts(_TBLP_Receipt()), "a complete receipt")
	AssertEqual(true, _TBLP_Accepts(_TBLP_Receipt("displays", [_TBLP_Row(), _TBLP_Row(0, 5, 5),
		_TBLP_Row(100, 100, 100)])), "as many displays as admitted, at both ends of the range")
}
Test("backlight policy: a complete receipt of every display is accepted (backlight-policy)", _TBLP_Accepted)

_TBLP_RefusedEnvelope() {
	AssertEqual(false, _TBLP_Accepts(0), "no receipt")
	AssertEqual(false, _TBLP_Accepts([1]), "a list is no receipt")
	AssertEqual(false, _TBLP_Accepts(Map()), "an empty receipt")
	for Change in [["version", 2], ["version", "1"], ["version", 1.0], ["action", 1],
			["action", "brightness_down"], ["action", "Brightness_Up"], ["status", 1], ["status", "refused"],
			["status", "Applied"], ["displays", 0], ["displays", Map()], ["displays", []],
			["displays", [_TBLP_Row(), _TBLP_Row(), _TBLP_Row(), _TBLP_Row()]]]
		AssertEqual(false, _TBLP_Accepts(_TBLP_Receipt(Change[1], Change[2])),
			Change[1] . " = " . (IsObject(Change[2]) ? Type(Change[2]) : Change[2]))
}
Test("backlight policy: a foreign or partial receipt is refused (backlight-policy)", _TBLP_RefusedEnvelope)

_TBLP_RefusedRows() {
	Rows := Map("not a map", 0, "no reading", Map("target", 45, "after", 45), "a text reading", _TBLP_Row("40"),
		"below the range", _TBLP_Row(-1, 4, 4), "above the range", _TBLP_Row(101, 100, 100),
		"a fractional target", _TBLP_Row(40, 45.0, 45), "a fractional readback", _TBLP_Row(40, 45, 45.0),
		"no target", Map("before", 40, "after", 45), "no readback", Map("before", 40, "target", 45),
		"another target", _TBLP_Row(40, 50, 45), "an unchanged display", _TBLP_Row(40, 45, 40))
	for Name, Row in Rows
		AssertEqual(false, _TBLP_Accepts(_TBLP_Receipt("displays", [_TBLP_Row(), Row])), Name)
}
Test("backlight policy: one display that does not read back its target refuses all (backlight-policy)",
	_TBLP_RefusedRows)





; =====================================
; =====================================
; ======= 1/ Shared policy file =======
; =====================================
; =====================================

; Reads Text as the shared policy file of a folder of its own.
_TBLP_Policy(Text) {
	global _SharedDir
	Root := A_Temp . "\ergopti_tblo_" . A_TickCount
	DirCreate(Root . "\shortcuts\data\actions")
	File := Root . "\shortcuts\data\actions\brightness.json"
	SavedDir := _SharedDir
	try {
		FileAppend(Text, File, "UTF-8-RAW")
		_SharedDir := Root
		ScreenBrightnessOwner.data := 0
		First := ScreenBrightnessData()
		FileDelete(File)
		AssertTrue(ScreenBrightnessData() == First, "the policy is read once")
		return First
	} finally {
		_SharedDir := SavedDir
		DirDelete(Root, true)
	}
}

; Keeps the policy the suite had.
_TBLP_PolicyRead() {
	Saved := ScreenBrightnessOwner.data
	try _TBLP_PolicyCases()
	finally ScreenBrightnessOwner.data := Saved
}

_TBLP_PolicyCases() {
	Data := _TBLP_Policy('{"version":1,"actions":{},"label":"é"}')
	AssertEqual("é", Data["label"], "the file is read as UTF-8")
	for Text in ['[1]', '{"actions":{}}', '{"version":2,"actions":{}}', '{"version":1}', '{"version":1,"actions":[]}'] {
		Message := ""
		try _TBLP_Policy(Text)
		catch ValueError as Err
			Message := Err.Message
		AssertEqual("Invalid shared screen brightness policy.", Message, Text)
		AssertFalse(IsObject(ScreenBrightnessOwner.data), "an invalid policy is not kept")
	}
}
Test("backlight policy: the shared file is checked and read once (backlight-policy)", _TBLP_PolicyRead)
