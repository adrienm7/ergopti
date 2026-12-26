; tests/unit/keyboard/engine/tap_hold/test_loader_tables.ahk

; ==============================================================================
; MODULE: The shipped tables the tap-hold loader reads (Windows)
; DESCRIPTION:
; The thumb positions, the modifier spellings, the macOS-only modifiers, the
; tap-dance spec and the one-shot results come from _shared. Each is pinned as
; shipped, then read from an installation that lacks it: the log names what is
; missing and what the user loses, and nothing else stops.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Reads a table from a private shared folder.
; @param Files {Map} File name under tap_hold\data -> its text.
; @returns {Object} Value (what Read gave), Threw, Error (the message it threw), Lines (the log) and Root.
_THLO_ReadFrom(Files, Read) {
	global _SharedDir
	Kept := _SharedDir
	Seen := { Value: 0, Threw: false, Error: "", Lines: [], Root: _THLO_SharedWith("empty.toml", "`n") }
	for Name, Text in Files
		AssertEqual(1, FSWriteDurable(Seen.Root . "\tap_hold\data\" . Name, Text))
	Run() {
		try Seen.Value := Read.Call()
		catch as Err {
			Seen.Threw := true
			Seen.Error := Err.Message
		}
	}
	try {
		_SharedDir := Seen.Root
		Seen.Lines := _THMG_Logged(Run)
	} finally {
		_SharedDir := Kept
		_THLO_DropShared(Seen.Root)
	}
	return Seen
}





; ===========================================
; ===========================================
; ======= 2/ Thumb keys and modifiers =======
; ===========================================
; ===========================================

_THLO_ThumbPositions() {
	Shipped := _TapHoldReadThumbPositions()
	AssertEqual("left_alt", Shipped["left_command"])
	AssertEqual("alt_gr", Shipped["right_command"])
	AssertEqual("right_ctrl", Shipped["right_option"])
	Bare := _THLO_ReadFrom(Map("shared_file.toml", "[other]`na = 1`n"), _TapHoldReadThumbPositions)
	AssertEqual(0, Bare.Value.Count)
	_THLO_AssertOnly("ERROR", ["[ERROR] [TapHoldLoader] 'shared_file.toml' declares no [thumb_positions] — a Mac thumb key is not read."],
		Bare.Lines, "what is missing")
}
Test("tap-hold loader: the Mac thumb positions are read, or their absence is told", _THLO_ThumbPositions)

_THLO_ModifierSpellings() {
	Shipped := _TapHoldReadHoldModifierAliases()
	AssertEqual("alt_gr", Shipped["modifier_aliases"]["altgr"])
	for Alias, Id in Map("lctrl", "ctrl", "lshift", "shift", "lalt", "alt", "lwin", "win")
		AssertEqual(Id, Shipped["left_modifier_aliases"][Alias], Alias)
	Partial := _THLO_ReadFrom(Map("defaults.toml",
		'[tap_hold.hold_picker]' . "`n" . 'modifier_aliases = { AltGr = "alt_gr" }' . "`n"), _TapHoldReadHoldModifierAliases)
	AssertEqual("alt_gr", Partial.Value["modifier_aliases"]["altgr"], "an alias is matched without regard to case")
	AssertEqual(0, Partial.Value["left_modifier_aliases"].Count)
	Missing := "[ERROR] [TapHoldLoader] '" . Partial.Root
		. "\tap_hold\data\defaults.toml' declares no [tap_hold.hold_picker] left_modifier_aliases — those spellings of a hold are refused."
	_THLO_AssertOnly("ERROR", [Missing], Partial.Lines, "only the missing table is told")
	Bare := _THLO_ReadFrom(Map("defaults.toml", "[other]`na = 1`n"), _TapHoldReadHoldModifierAliases)
	AssertEqual(2, _THLO_Of(Bare.Lines, "ERROR").Length, "both tables are told")
	AssertEqual(0, Bare.Value["modifier_aliases"].Count)
}
Test("tap-hold loader: the spellings of a modifier are read, or their absence is told", _THLO_ModifierSpellings)

_THLO_MacOnlyModifiers() {
	Shipped := _TapHoldReadMacOnlyModifiers()
	AssertEqual(2, Shipped.Count, "Cmd and Fn, which no Windows key holds")
	AssertEqual(true, Shipped["cmd"])
	AssertEqual(true, Shipped["fn"])
	Order := "[modifiers]`n" . 'order = ["ctrl", "CMD"]' . "`n"
	Tag := "[ERROR] [TapHoldLoader] "
	NoOrder := Tag . "'shared_file.toml' declares no [modifiers] order — a macOS hold is refused as unknown."
	NoOffer := Tag . "'defaults.toml' declares no [tap_hold.hold_picker] modifiers — a macOS hold is refused as unknown."
	for Row in [
		[Map("shared_file.toml", "[other]`na = 1`n"), [NoOrder]],
		[Map("shared_file.toml", "[modifiers]`na = 1`n"), [NoOrder]],
		[Map("shared_file.toml", Order, "defaults.toml", "[other]`na = 1`n"), [NoOffer]],
		[Map("shared_file.toml", Order, "defaults.toml", "[tap_hold.hold_picker]`na = 1`n"), [NoOffer]],
	] {
		Seen := _THLO_ReadFrom(Row[1], _TapHoldReadMacOnlyModifiers)
		AssertEqual(0, Seen.Value.Count)
		_THLO_AssertOnly("ERROR", Row[2], Seen.Lines, "what is missing")
	}
	Read := _THLO_ReadFrom(Map("shared_file.toml", Order, "defaults.toml",
		"[tap_hold.hold_picker]`n" . 'modifiers = ["ctrl"]' . "`n"), _TapHoldReadMacOnlyModifiers)
	AssertEqual(1, Read.Value.Count, "an offered modifier is no macOS one")
	AssertTrue(Read.Value.Has("cmd"), "the names are compared in lower case")
	_THLO_AssertOnly("ERROR", [], Read.Lines, "nothing is missing")
}
Test("tap-hold loader: the modifiers only a Mac has are those the picker does not offer", _THLO_MacOnlyModifiers)

_THLO_MacOnlyHolds() {
	for Row in [["cmd", 1], ["Fn", 1], ["cmd+ctrl", 1], ["cmd+Maj", 0], ["ctrl", 0], ["", 0]]
		AssertEqual(Row[2], _TapHoldHoldModifierIsMacOnly(Row[1]) ? 1 : 0, Row[1])
	; Asked again without the shared folder: the set was read once, for good.
	Again := _THLO_ReadFrom(Map(), _TapHoldHoldModifierIsMacOnly.Bind("cmd"))
	AssertEqual(1, Again.Value ? 1 : 0)
	_THLO_AssertOnly("ERROR", [], Again.Lines, "no file is read again")
}
Test("tap-hold loader: a hold is a macOS one when each unknown modifier is", _THLO_MacOnlyHolds)





; ================================
; ================================
; ======= 3/ The tap dance =======
; ================================
; ================================

_THLO_DanceSection(Changes := Map()) {
	Section := Map("max_tap_count", 3, "tap_field", "tap_action_{n}", "hold_field", "hold_after_taps_{n}",
		"at_once_keys", ["delete"], "risky_keys", ["tab"], "superseded_by", Map("copy", ["cut", "paste"]))
	for Name, Value in Changes {
		if (Value == "<none>")
			Section.Delete(Name)
		else
			Section[Name] := Value
	}
	return Section
}

_THLO_DanceSpecIsDerived() {
	Spec := TapDanceDeriveSpec(_THLO_DanceSection())
	AssertEqual(3, Spec["max"])
	AssertEqual("tap_action_2`ntap_action_3`n", _THLO_Join(Spec["taps"]), "from the second press")
	AssertEqual("hold_after_taps_1`nhold_after_taps_2`n", _THLO_Join(Spec["holds"]))
	AssertEqual(true, Spec["at_once"]["delete"])
	AssertEqual(true, Spec["risky"]["tab"])
	AssertEqual(1, Spec["risky"].Count)
	AssertEqual(true, Spec["superseded_by"]["copy"]["cut"])
	AssertEqual(2, Spec["superseded_by"]["copy"].Count)
	AssertEqual(1, TapDanceDeriveSpec(_THLO_DanceSection(Map("max_tap_count", 2)))["taps"].Length, "two taps are a dance")
}
Test("tap-hold loader: the dance fields follow the maximum", _THLO_DanceSpecIsDerived)

_THLO_DanceSpecRefusals() {
	Count := "[tap_dance] max_tap_count is a whole number from 2."
	Field := "_field needs a field name ending in {n}."
	for Row in [
		[3, "'shared_file.toml' declares no [tap_dance]."],
		[_THLO_DanceSection(Map("max_tap_count", "<none>")), Count],
		[_THLO_DanceSection(Map("max_tap_count", "3")), Count],
		[_THLO_DanceSection(Map("max_tap_count", 1)), Count],
		[_THLO_DanceSection(Map("at_once_keys", "<none>")), "[tap_dance] at_once_keys is a list of key ids."],
		[_THLO_DanceSection(Map("risky_keys", "tab")), "[tap_dance] risky_keys is a list of key ids."],
		[_THLO_DanceSection(Map("superseded_by", "<none>")), "[tap_dance] superseded_by is a table of actions."],
		[_THLO_DanceSection(Map("superseded_by", Map("copy", "cut"))),
			"[tap_dance.superseded_by] lists the later actions of each."],
		[_THLO_DanceSection(Map("tap_field", "<none>")), "[tap_dance] tap" . Field],
		[_THLO_DanceSection(Map("tap_field", "tap_action")), "[tap_dance] tap" . Field],
		[_THLO_DanceSection(Map("hold_field", 3)), "[tap_dance] hold" . Field],
	] {
		Refused := 0
		try TapDanceDeriveSpec(Row[1])
		catch as Err
			Refused := Err
		Assert(Refused is ValueError, "refused: " . Row[2])
		AssertEqual(Row[2], Refused.Message)
		AssertEqual("TapDanceDeriveSpec", Refused.What, "the report names the reader of the table: " . Row[2])
	}
}
Test("tap-hold loader: an unusable dance table is refused by the field at fault", _THLO_DanceSpecRefusals)

_THLO_DanceSpecOfAFile() {
	Shipped := _TapHoldReadDanceSpec()
	AssertEqual(TapDanceMaxCount(), Shipped["max"])
	AssertTrue(Shipped["superseded_by"]["copy"].Has("cut"))
	Bare := _THLO_ReadFrom(Map("shared_file.toml", "[other]`na = 1`n"), _TapHoldReadDanceSpec)
	AssertTrue(Bare.Threw, "no dance is counted without its table")
	AssertEqual("'shared_file.toml' declares no [tap_dance].", Bare.Error)
	NoTable := _THLO_ReadFrom(Map("shared_file.toml", "[tap_dance]`nmax_tap_count = 3`nat_once_keys = []`nrisky_keys = []`n"),
		_TapHoldReadDanceSpec)
	AssertTrue(NoTable.Threw, "nor without the superseded actions")
	AssertEqual("[tap_dance] superseded_by is a table of actions.", NoTable.Error)
	AssertFalse(ParseTomlFile(_SharedDir . "\tap_hold\data\shared_file.toml")["tap_dance"].Has("superseded_by"),
		"the parsed file other readers share stays as it was read")
}
Test("tap-hold loader: the shipped dance table is read without changing the parsed file", _THLO_DanceSpecOfAFile)

; Copy is superseded by Cut in the shipped table; Paste is by nothing.
_THLO_EarlyTaps() {
	for Row in [
		["Copy then Cut", Map(1, "copy", 2, "cut"), Map(), "1"],
		["Copy twice then Cut", Map(1, "copy", 2, "copy", 3, "cut"), Map(), "2"],
		["Copy, nothing, Cut", Map(1, "copy", 3, "cut"), Map(), ""],
		["Cut then Copy", Map(1, "cut", 2, "copy"), Map(), ""],
		["Copy alone", Map(1, "copy"), Map(), ""],
		["Paste then Cut", Map(1, "paste", 2, "cut"), Map(), ""],
		["the ordinary hold alone", Map(1, "copy", 2, "cut"), Map(1, "ctrl"), "1"],
		["another hold after a tap", Map(1, "copy", 2, "cut"), Map(1, "ctrl", 2, "shift"), ""],
		["a hold after a tap only", Map(1, "copy", 2, "cut"), Map(2, "shift"), ""],
		["the ordinary hold after three", Map(1, "copy", 2, "cut"), Map(1, "ctrl", 3, "ctrl"), ""],
		["no hold after a tap", Map(1, "copy", 2, "cut"), Map(2, ""), "1"],
	] {
		Early := TapDanceEarlyTaps(Row[2], Row[3])
		Counts := ""
		for Count, Runs in Early {
			AssertEqual(true, Runs, Row[1])
			Counts .= Count
		}
		AssertEqual(Row[4], Counts, Row[1])
	}
}
Test("tap-hold loader: a tap runs at once when every later one leaves no trace of it", _THLO_EarlyTaps)





; =====================================
; =====================================
; ======= 4/ The one-shot Shift =======
; =====================================
; =====================================

_THLO_WithOneShotCache(Body) {
	global _TapHoldOneShotCache
	Kept := _TapHoldOneShotCache
	_TapHoldOneShotCache := ""
	try Body.Call()
	finally _TapHoldOneShotCache := Kept
}

_THLO_OneShotResults() {
	AssertEqual("J", TapHoldOneShotResult(",", ","), "the magic key before the character's own result")
	AssertEqual(" `;", TapHoldOneShotResult(",", "★"))
	AssertEqual("", TapHoldOneShotResult("a", "★"), "a letter is only capitalized")
	AssertEqual("", TapHoldOneShotResult("", ""), "no magic key answers no character")
	Keys := TapHoldOneShotEndKeys("★")
	AssertEqual("★", SubStr(Keys, -1))
	AssertEqual(8, StrLen(Keys), "the seven characters that have a result, and the magic key")
	for Char in StrSplit("=%$.,' ")
		AssertContains(Keys, Char)
}
Test("tap-hold loader: the one-shot Shift gives the shipped results", () => _THLO_WithOneShotCache(_THLO_OneShotResults))

_THLO_OneShotWithoutItsFile() {
	global _SharedDir, _TapHoldOneShotCache
	Seen := _THLO_ReadFrom(Map(), TapHoldOneShotResult.Bind("★", "★"))
	AssertFalse(Seen.Threw, "a missing file stops nothing")
	AssertEqual("", Seen.Value, "the magic key has no result either")
	AssertEqual("★", TapHoldOneShotEndKeys("★"))
	Errors := _THLO_Of(Seen.Lines, "ERROR")
	AssertEqual(1, Errors.Length, "told once")
	AssertContains(Errors[1], "[ERROR] [TapHoldLoader] Cannot read the one-shot Shift results from '" . Seen.Root
		. "\tap_hold\data\one_shot_shift.json': ")
	AssertContains(Errors[1], " until the next start.")
	; Before the boot named the shared folder, the path in the log says it had none.
	_TapHoldOneShotCache := ""
	Kept := _SharedDir
	Ask() {
		_SharedDir := unset
		try _TapHoldOneShotTable()
		finally _SharedDir := Kept
	}
	AssertContains(_THLO_Of(_THMG_Logged(Ask), "ERROR")[1], "results from '\tap_hold\data\one_shot_shift.json': ")
}
Test("tap-hold loader: without its file the one-shot Shift only capitalizes, told once",
	() => _THLO_WithOneShotCache(_THLO_OneShotWithoutItsFile))
