; tests/unit/keyboard/engine/tap_hold/test_home_row_settings_read.ahk

; ==============================================================================
; MODULE: The home row settings, read from tap_hold.toml
; DESCRIPTION:
; What a user's [home_row] tables mean over the shared board: each case of
; _shared/tests/corpus/home_row/settings.json, the reason told for each refused
; value, and the tables the decision machine is given.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ The board and the text =======
; =========================================
; =========================================

_THHR_Board() => ParseTomlFile(A_ScriptDir . "\..\..\_shared\tap_hold\data\home_row.toml")

; Reads Text, a tap_hold.toml, as System does. Told receives each refusal, sorted.
_THHR_Read(Text, System, &Told) {
	Refusals := ""
	Settings := HomeRowReadSettings(HomeRowSections(TOML_ParseDocument(Text)), _THHR_Board(), System,
		(Path, Detail) => Refusals .= (Refusals == "" ? "" : "`n") . Path . ": " . Detail)
	Told := Sort(Refusals, "C")
	return Settings
}

; A table as text, its keys in their sorted order.
_THHR_TableText(Table) {
	Text := ""
	for Key, Value in Table
		Text .= (Text == "" ? "" : " ") . Key . "=" . Value
	return Text
}

; The paths of the refusals Told, without their reasons.
_THHR_Paths(Told) {
	Paths := ""
	Loop Parse, Told, "`n"
		Paths .= (Paths == "" ? "" : " ") . StrSplit(A_LoopField, ": ")[1]
	return Paths
}





; =================================
; =================================
; ======= 2/ What is stored =======
; =================================
; =================================

; One field a corpus case expects.
_THHR_CheckField(Settings, Name, Wanted, Where) {
	switch Name {
		case "machine":
			Made := HomeRowMachineSettings(Settings, _THHR_Board(), (Code) => Code, 500)
			AssertEqual(Wanted ? "a machine" : "", Made is Map ? "a machine" : Made, Where)
		case "keys":
			AssertEqual(_THHR_TableText(Wanted), _THHR_TableText(Settings["keys"]), Where)
		case "hands":
			for Code, Hand in Wanted
				AssertEqual(Hand, Settings["hands"].Get(Code, ""), Where . "." . Code)
		case "preset":
			AssertEqual(Wanted is String ? Wanted : "", Settings["preset"], Where)
		default:
			AssertEqual(Wanted, Settings[Name], Where)
	}
}

_THHR_SettingsCorpus() {
	Corpus := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\home_row\settings.json", "UTF-8"))
	AssertTrue(Corpus["cases"].Length > 0, "the corpus holds cases")
	for Row in Corpus["cases"] {
		Settings := _THHR_Read(Row["toml"], Row["system"], &Told)
		Refused := ""
		for Path in Row["refused"]
			Refused .= (Refused == "" ? "" : " ") . Path
		AssertEqual(Refused, _THHR_Paths(Told), Row["id"] . ": refused")
		for Name, Wanted in Row["expected"]
			_THHR_CheckField(Settings, Name, Wanted, Row["id"] . ": " . Name)
	}
}
Test("home row settings: every shared case is read as on macOS and Linux (home-row-settings)", _THHR_SettingsCorpus)

; Each line: what the user writes, then every reason they are told.
_THHR_RefusalReasons() {
	Switch_ := ": it must be true or false"
	Rows := [
		["[home_row]`nenabled = 2", "home_row.enabled" . Switch_],
		['[home_row]`nenabled = "1"', "home_row.enabled" . Switch_],
		['[home_row]`nlayer_one_shots = "0"', "home_row.layer_one_shots" . Switch_],
		["[home_row]`nopposite_hand = 1.5", "home_row.opposite_hand" . Switch_],
		["[home_row]`nhold_ms = 99", "home_row.hold_ms: it must be a whole number of ms from 100 to 1000"],
		["[home_row]`nhold_ms = 1001", "home_row.hold_ms: it must be a whole number of ms from 100 to 1000"],
		['[home_row]`nhold_ms = "300"', "home_row.hold_ms: it must be a whole number of ms from 100 to 1000"],
		["[home_row]`nprior_idle_ms = -1", "home_row.prior_idle_ms: it must be a whole number of ms from 0 to 500"],
		["[home_row]`nquick_tap_ms = 90.5", "home_row.quick_tap_ms: it must be a whole number of ms from 0 to 500"],
		['[home_row]`none_shot_hand = "feet"', "home_row.one_shot_hand: it must be left, right or both"],
		["[home_row]`nspeed = 3", "home_row.speed: no home row setting has this name"],
		['[home_row]`npreset = "qwer"', "home_row.preset: no order has this name"],
		['[home_row.hands]`nSpace = "left"', "home_row.hands.Space: a key of the typing block is under left or right"],
		['[home_row.hands]`nKeyB = "both"', "home_row.hands.KeyB: a key of the typing block is under left or right"],
		['[home_row.keys]`nKeyG = "alt"', "home_row.keys.KeyG: it is not a key of the home row"],
		['[home_row.keys]`nKeyD = "hyper"', "home_row.keys.KeyD: it must hold ctrl, shift, alt or super"],
		["home_row = 3", "home_row: it must be a table"],
		['[home_row]`npreset = "gasc"`none_shot_hand = "left"`n[home_row.keys]`nKeyF = ""`n[home_row.hands]`nKeyF = "right"', ""],
	]
	for Row in Rows {
		_THHR_Read(Row[1] . "`n", "windows", &Told)
		AssertEqual(Row[2], Told, Row[1])
	}
}
Test("home row settings: a refused value says which and why (home-row-settings-refusal)", _THHR_RefusalReasons)

; The smallest and the largest value of each time are the user's to choose, and each
; hand may be the one-shots' own.
_THHR_AcceptedValues() {
	Rows := [
		["hold_ms", "100", 100], ["hold_ms", "1000", 1000], ["prior_idle_ms", "0", 0], ["prior_idle_ms", "500", 500],
		["quick_tap_ms", "0", 0], ["quick_tap_ms", "500", 500], ["one_shot_hand", '"left"', "left"],
		["one_shot_hand", '"right"', "right"], ["one_shot_hand", '"both"', "both"],
		["enabled", "true", 1], ["opposite_hand", "false", 0], ["layer_one_shots", "true", 1],
	]
	for Row in Rows {
		Settings := _THHR_Read("[home_row]`n" . Row[1] . " = " . Row[2] . "`n", "windows", &Told)
		AssertEqual("", Told, Row[1] . " = " . Row[2] . " is told nothing")
		AssertEqual(Row[3], Settings[Row[1]], Row[1] . " = " . Row[2])
	}
}
Test("home row settings: the bounds and each choice are kept (home-row-settings-bounds)", _THHR_AcceptedValues)





; ============================================
; ============================================
; ======= 3/ What the machine is given =======
; ============================================
; ============================================

; A small home row: J has no key on this system's keyboards.
_THHR_MachineText(Changes*) {
	Settings := Map("enabled", 1, "layer_one_shots", 1, "one_shot_hand", "both", "opposite_hand", 0,
		"hold_ms", 210, "prior_idle_ms", 110, "quick_tap_ms", 120,
		"keys", Map("D", "ctrl", "F", "shift", "J", "alt", "K", "super"),
		"hands", Map("D", "left", "F", "left", "J", "right", "K", "right", "Tab", "left"))
	Loop Changes.Length // 2
		Settings[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	Board := Map("flow", Map("also", ["Space"], "except", ["Tab"]), "modifier_keys", Map("codes", ["ShiftLeft"]))
	Made := HomeRowMachineSettings(Settings, Board, (Code) => Code == "J" ? "" : "sc" . Code, 500)
	if !(Made is Map)
		return Made
	Text := ""
	for Name, Value in Made
		Text .= (Text == "" ? "" : "`n") . Name . ": " . (Value is Map ? _THHR_TableText(Value) : Value)
	return Text
}

_THHR_MachineTables() {
	Wanted := "
	(LTrim
		escape: scEscape
		flow: scD=1 scF=1 scK=1 scSpace=1
		hands: scD=left scF=left scK=right scTab=left
		hold_ms: 210
		keys: scD=ctrl scF=shift scK=super
		lone_tap_ms: 500
		modifiers: scShiftLeft=1
		one_shot: scD=1 scF=1 scK=1
		opposite_hand: 0
		prior_idle_ms: 110
		quick_tap_ms: 120
		tap_hold: 1
	)"
	AssertEqual(Wanted, _THHR_MachineText())
}
Test("home row settings: the machine is given the keys this keyboard has (home-row-machine-settings)", _THHR_MachineTables)

_THHR_OneShotHands() {
	Rows := [
		["left", 1, "one_shot: scD=1 scF=1"],
		["right", 1, "one_shot: scK=1"],
		["both", 1, "one_shot: scD=1 scF=1 scK=1"],
		["both", 0, "one_shot: "],
	]
	for Row in Rows {
		Text := _THHR_MachineText("one_shot_hand", Row[1], "layer_one_shots", Row[2])
		AssertTrue(InStr(Text . "`n", "`n" . Row[3] . "`n") > 0, Row[3] . " is wanted of " . Row[1] . " in:`n" . Text)
	}
}
Test("home row settings: the one-shots are under the chosen hand (home-row-one-shot-hand)", _THHR_OneShotHands)

_THHR_NothingOnIsNoMachine() {
	AssertEqual("", _THHR_MachineText("enabled", 0, "layer_one_shots", 0), "both switches off")
	AssertEqual("", _THHR_MachineText("keys", Map()), "no key holds a modifier")
	AssertTrue(InStr(_THHR_MachineText("enabled", 0), "tap_hold: 0") > 0, "the layer's one-shots alone need the machine")
	AssertTrue(InStr(_THHR_MachineText("layer_one_shots", 0), "tap_hold: 1") > 0, "and so do the home row modifiers alone")
}
Test("home row settings: nothing on makes no machine (home-row-machine-off)", _THHR_NothingOnIsNoMachine)
