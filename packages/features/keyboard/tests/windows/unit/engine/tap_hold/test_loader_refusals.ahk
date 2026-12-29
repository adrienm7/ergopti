; tests/unit/keyboard/engine/tap_hold/test_loader_refusals.ahk

; ==============================================================================
; MODULE: What the tap-hold loader drops, and what it says (Windows)
; DESCRIPTION:
; A hand-edited tap_hold.toml with one wrong field keeps everything else, and the
; log names the field, the key and what happens instead. Each case gives the file
; and the whole line, so a user who reads the log finds the row to correct.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Path) on a file no earlier run named, since a warning about a file is
; given once per path, then forgets the file and the caches that hold it.
; @param Text {String} Initial bytes; "" leaves the file absent.
_THLO_WithFile(Text, Body) {
	global _TomlFileCache, _TomlUnreadableFiles
	static Sequence := 0
	Sequence += 1
	Path := A_Temp . "\ergopti_thlo_" . DllCall("GetCurrentProcessId", "UInt") . "_" . Sequence . ".toml"
	if (Text != "")
		AssertEqual(1, FSWriteDurable(Path, Text))
	try return Body.Call(Path)
	finally {
		_TOML_InvalidateParseCache(Path)
		for Cache in [_TomlFileCache, _TomlUnreadableFiles]
			if Cache.Has(Path)
				Cache.Delete(Path)
		if FileExist(Path)
			FileDelete(Path)
	}
}

; Loads a file holding Text and hands back what it gave.
; @returns {Object} Map (what the loader returned), Lines (its log) and Path.
_THLO_Load(Text, Defaults := "") => _THLO_WithFile(Text, _THLO_LoadBody.Bind(, Defaults))
_THLO_LoadBody(Path, Defaults) {
	Seen := { Map: 0, Lines: [], Path: Path }
	Run() {
		Seen.Map := LoadTapHoldToml(Path, Defaults)
	}
	Seen.Lines := _THMG_Logged(Run)
	return Seen
}

; The logged lines of a level, from the loader alone.
_THLO_Of(Lines, Level) {
	Kept := []
	for Line in Lines
		if InStr(Line, "[" . Level . "] ", true) == 1
			Kept.Push(Line)
	return Kept
}

; Fails unless Lines holds exactly these lines of a level.
_THLO_AssertOnly(Level, Expected, Lines, Message) {
	Said := _THLO_Of(Lines, Level)
	AssertEqual(_THLO_Join(Expected), _THLO_Join(Said), Message)
}
_THLO_Join(Lines) {
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

; Runs Body with the user notices recorded instead of shown.
; @returns {Array} The notices.
_THLO_Told(Body) {
	global _TapHoldUnknownHoldNotify
	Saved := _TapHoldUnknownHoldNotify
	Told := []
	_TapHoldUnknownHoldNotify := (Text) => Told.Push(Text)
	try Body.Call()
	finally _TapHoldUnknownHoldNotify := Saved
	return Told
}

; Shipped defaults of the tests: a tap, a layer and a modifier hold.
_THLO_Defaults() {
	return "[tap_hold.keys.tab]`n" . 'tap_action = "tab"' . "`n" . 'hold_layer = "nav"' . "`n"
		. "[tap_hold.keys.caps_lock]`n" . 'tap_action = "enter"' . "`n" . 'hold_modifier = "ctrl"' . "`n"
}





; =========================================
; =========================================
; ======= 2/ A wrong table or field =======
; =========================================
; =========================================

_THLO_WrongRootsAreNamed() {
	Tag := "[ERROR] [TapHoldLoader] "
	Global_ := Tag . "Field '[tap_hold].time_activation_seconds' must be a number above 0 and at most "
		. TAPHOLD_MAX_ACTIVATION_SECONDS . "; the global delay stays " . TAPHOLD_DEFAULT_ACTIVATION_SECONDS . "."
	for Row in [
		["tap_hold = 3`n", Tag . "The tap_hold source namespace must be a table."],
		["[tap_hold]`nkeys = 3`n", Tag . "The tap_hold.keys source namespace must be a table."],
		["[tap_hold]`ntime_activation_seconds = 99`n", Global_],
		["[tap_hold]`ntime_activation_seconds = 0`n", Global_],
		["[tap_hold]`ntime_activation_seconds = " . '"0.3"' . "`n", Global_],
	] {
		Seen := _THLO_Load(Row[1])
		_THLO_AssertOnly("ERROR", [Row[2]], Seen.Lines, Row[1])
		AssertEqual(0, Seen.Map["keys"].Count, Row[1])
		AssertFalse(Seen.Map.Has("time_activation_seconds"), "a refused delay is not kept: " . Row[1])
	}
	Seen := _THLO_Load("[tap_hold]`ntime_activation_seconds = 0.4`n")
	_THLO_AssertOnly("ERROR", [], Seen.Lines, "a usable global delay")
	AssertEqual(0.4, Seen.Map["time_activation_seconds"])
}
Test("tap-hold loader: a wrong root table or global delay is named and dropped", _THLO_WrongRootsAreNamed)

_THLO_MalformedFileIsNamed() {
	Text := "[tap_hold`n"
	Reason := _THMG_Refusal(TOML_ParseDocument.Bind(Text))
	Seen := _THLO_Load(Text)
	_THLO_AssertOnly("ERROR", ["[ERROR] [TapHoldLoader] Cannot read the tap-hold document '" . Seen.Path . "': "
		. Reason . "."], Seen.Lines, "the reason it cannot be read")
	AssertEqual(0, Seen.Map["keys"].Count)
}
Test("tap-hold loader: a malformed file is named with the reason", _THLO_MalformedFileIsNamed)

_THLO_WrongKeysAreNamed() {
	Tag := "[ERROR] [TapHoldLoader] "
	Seen := _THLO_Load("[tap_hold.keys]`ntab = 3`n" . '"bad key" = { tap_action = "copy" }' . "`n"
		. 'caps_lock = { tap_action = "copy", time_activation_seconds = "x" }' . "`n"
		. 'left_ctrl = { tap_action = "enter" }' . "`n")
	_THLO_AssertOnly("ERROR", [
		Tag . "Field '[tap_hold.keys.caps_lock].time_activation_seconds' violates tap-hold schema type 'number'; key disabled.",
		Tag . "Field '[tap_hold.keys.tab]' must be a key table; key disabled."], Seen.Lines, "each wrong key is named")
	Keys := Seen.Map["keys"]
	AssertEqual(3, Keys.Count, "an id no key can have is left out")
	AssertFalse(Keys.Has("bad key"))
	AssertEqual(0, Keys["tab"]["enabled"], "a key that is no table is disabled")
	AssertEqual(0, Keys["caps_lock"]["enabled"], "a key with a wrong field is disabled")
	AssertEqual("copy", Keys["caps_lock"]["tap_action"], "what the user set besides stays readable")
	AssertFalse(Keys["left_ctrl"].Has("enabled"), "the others are untouched")
	AssertEqual("enter", Keys["left_ctrl"]["tap_action"])
}
Test("tap-hold loader: a wrong key is named and disabled, the others stay", _THLO_WrongKeysAreNamed)

_THLO_ReplacedHoldsKeepTheTap() {
	Head := "[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n"
	Tag := "[ERROR] [TapHoldLoader] "
	Layer := Tag . "Unknown hold_layer 'navv' for tap-hold key 'tab' in [tap_hold.keys.tab]; its hold is dropped and its tap kept (expected one of nav)."
	Modifier := Tag . "Unknown hold_modifier 'Maj' for tap-hold key 'tab' in [tap_hold.keys.tab]; its hold is dropped and its tap kept (expected ctrl, shift, alt, alt_gr or win, or an alias of the hold picker)."
	for Row in [
		['hold_layer = "navv"', [Layer]],
		['hold_modifier = "Maj"', [Modifier]],
		['hold_layer = ""', []],
		['hold_modifier = ""', []],
	] {
		Seen := { Map: 0, Lines: [] }
		Load := _THLO_LoadInto.Bind(Seen, Head . Row[1] . "`n")
		_THLO_Told(Load)
		_THLO_AssertOnly("ERROR", Row[2], Seen.Lines, Row[1])
		Entry := Seen.Map["keys"]["tab"]
		AssertEqual("copy", Entry["tap_action"], Row[1])
		AssertEqual("", Entry.Get("hold_modifier", ""), Row[1] . ": holds nothing")
		AssertEqual("", Entry.Get("hold_layer", ""), Row[1])
		AssertEqual(2, Entry.Count, Row[1] . ": its tap and one empty hold")
		AssertTrue(Entry.Has(InStr(Row[1], "layer = " . '"n') ? "hold_modifier" : StrSplit(Row[1], " ")[1]),
			Row[1] . ": the empty hold is the picker's « none », which replaces a shipped one")
	}
}
_THLO_LoadInto(Seen, Text) {
	Got := _THLO_Load(Text)
	Seen.Map := Got.Map, Seen.Lines := Got.Lines
}
Test("tap-hold loader: a hold that names nothing is dropped alone, an empty one is silent", _THLO_ReplacedHoldsKeepTheTap)

; The label that ends the message above, for a picker that has several layers or none.
_THLO_KnownLayersAreListed() {
	global _SharedDir
	Kept := _SharedDir
	try {
		for Row in [['["nav", "digits", "symbols"]', "nav, digits, symbols"], ['["nav"]', "nav"], ["[]", "<none>"]] {
			_SharedDir := _THLO_SharedWith("defaults.toml", "[tap_hold.hold_picker]`nlayers = " . Row[1] . "`n")
			AssertEqual(Row[2], _TapHoldKnownLayersLabel(), Row[1])
			_THLO_DropShared(_SharedDir)
		}
	} finally _SharedDir := Kept
}
Test("tap-hold loader: the layers a hold may name are all listed", _THLO_KnownLayersAreListed)

; A private shared folder whose tap_hold\data holds one file.
_THLO_SharedWith(Name, Text) {
	static Sequence := 0
	Sequence += 1
	Root := A_Temp . "\ergopti_thlo_shared_" . DllCall("GetCurrentProcessId", "UInt") . "_" . Sequence
	DirCreate(Root . "\tap_hold\data")
	AssertEqual(1, FSWriteDurable(Root . "\tap_hold\data\" . Name, Text))
	return Root
}
_THLO_DropShared(Root) {
	Assert(InStr(Root, A_Temp . "\ergopti_thlo_shared_") == 1, "only a private folder is removed")
	DirDelete(Root, true)
}





; ===================================================
; ===================================================
; ======= 3/ Outdated and foreign rows warned =======
; ===================================================
; ===================================================

_THLO_OutdatedRowsAreExplained() {
	Head := "[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n"
	for Row in [
		["retired_field = 1", "retired_field", "no tap-hold key has this field"],
		['hold_action = "hyper"', "hold_action", "a macOS hold action; the key keeps its tap and holds nothing here"],
		["tap_action_2 = 3", "tap_action_2", "it must be a string; this tap-dance slot is ignored"],
		['hold_modifier = "cmd"', "hold_modifier",
			"'cmd' holds a macOS modifier; the key keeps its tap and holds nothing here"],
	] {
		Seen := _THLO_Load(Head . Row[1] . "`n")
		_THLO_AssertOnly("ERROR", [], Seen.Lines, Row[1])
		Warned := _THLO_Of(Seen.Lines, "WARNING")
		AssertEqual(1, Warned.Length, Row[1] . ": warned once")
		AssertContains(Warned[1], "[TapHoldLoader]")
		AssertContains(Warned[1], Seen.Path)
		AssertContains(Warned[1], "tap_hold.keys.tab." . Row[2], "the row to correct")
		AssertContains(Warned[1], Row[3], "why it is not read")
		Entry := Seen.Map["keys"]["tab"]
		AssertEqual("copy", Entry["tap_action"], Row[1] . ": the tap stays")
		AssertFalse(Entry.Has("enabled"), Row[1] . ": the key stays on")
		AssertEqual("", Entry.Get(Row[2], ""), Row[1] . ": the row is not kept")
	}
}
Test("tap-hold loader: an outdated or macOS row is warned with its reason and left out", _THLO_OutdatedRowsAreExplained)

_THLO_ConfigOwnedRowsAreReportedForTheUserFileOnly() {
	Text := "[mod_combos]`nsymmetric = true`n[tap_hold]`nenabled = true`n[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n"
	Why := "kept in config.toml since schema v22; this copy is not read"
	Seen := _THLO_Load(Text, _THM_Defaults())
	Warned := _THLO_Of(Seen.Lines, "WARNING")
	AssertEqual(2, Warned.Length, "the two rows config.toml holds, and no other")
	for Index, Entry in ["mod_combos", "tap_hold.enabled"] {
		AssertContains(Warned[Index], Entry)
		AssertContains(Warned[Index], Why)
	}
	AssertEqual("copy", Seen.Map["keys"]["tab"]["tap_action"])
	; Without the shared defaults the text is not a user file: nothing is judged outdated.
	_THLO_AssertOnly("WARNING", [], _THLO_Load(Text).Lines, "a shipped file")
	Clean := _THLO_Load("[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n", _THM_Defaults())
	_THLO_AssertOnly("WARNING", [], Clean.Lines, "a file without those rows")
	_THLO_AssertOnly("ERROR", [], Clean.Lines, "a file without those rows")
}
Test("tap-hold loader: a row config.toml keeps is reported in the user file only",
	_THLO_ConfigOwnedRowsAreReportedForTheUserFileOnly)

_THLO_DancePastTheLimit() {
	Maximum := TapDanceMaxCount()
	Field := "tap_action_" . (Maximum + 1)
	Seen := { Map: 0, Lines: [] }
	Text := "[tap_hold.keys.tab]`n" . 'tap_action = "copy"' . "`n" . Field . ' = "enter"' . "`n"
	Seen := _THLO_WithFile(Text, _THLO_LoadBody.Bind(, ""))
	Names := ""
	for Kind in ["tap_action_", "hold_after_taps_"]
		Loop Maximum - 1
			Names .= (Names == "" ? "" : ", ") . Kind . (Kind == "tap_action_" ? A_Index + 1 : A_Index)
	_THLO_AssertOnly("ERROR", ["[ERROR] [TapHoldLoader] '" . Seen.Path . "': [tap_hold.keys.tab] " . Field
		. " is refused — a tap dance counts at most " . Maximum . " taps, so this file may name " . Names . "."],
		Seen.Lines, "the fields a file may name")
	_THLO_AssertOnly("WARNING", [], Seen.Lines, "it is refused, not outdated")
	AssertFalse(Seen.Map["keys"]["tab"].Has(Field))
	AssertEqual("copy", Seen.Map["keys"]["tab"]["tap_action"])
}
Test("tap-hold loader: a tap past the longest dance is refused with the fields that exist",
	() => _THLO_Told(_THLO_DancePastTheLimit))

_THLO_FieldFormIsJudged() {
	for Row in [["tap_action_9", 1], ["hold_after_taps_12", 1], ["tap_action_", 0], ["tap_action_x", 0],
			["tap_action_9x", 0], ["my_tap_action_9", 0], ["hold_modifier", 0]]
		AssertEqual(Row[2], TapDanceFieldIsPastLimit(Row[1]) ? 1 : 0, Row[1])
}
Test("tap-hold loader: only a dance field of a number is one past the limit", _THLO_FieldFormIsJudged)

_THLO_RetiredDelayTableIsChecked() {
	None := "' declares no [tap_hold.retired_delays]"
	Wrong := "[tap_hold.retired_delays] tab must be a number of seconds above 0"
	for Row in [
		["[other]`na = 1`n", None], ["tap_hold = 3`n", None], ["[tap_hold]`nretired_delays = 3`n", None],
		["[tap_hold.retired_delays]`n" . 'tab = "0.2"' . "`n", Wrong],
		["[tap_hold.retired_delays]`ntab = 0`n", Wrong],
	]
		_THLO_WithFile(Row[1], _THLO_RetiredRefusal.Bind(, Row))
	_THLO_WithFile("[tap_hold.retired_delays]`ntab = 0.2`n",
		(Path) => AssertEqual(0.2, TapHoldRetiredDelays(Path)["tab"]))
}
_THLO_RetiredRefusal(Path, Row) {
	Expected := (SubStr(Row[2], 1, 1) == "'") ? "'" . Path . Row[2] : Row[2]
	AssertEqual(Expected, _THMG_Refusal(TapHoldRetiredDelays.Bind(Path)), Row[1])
}
Test("tap-hold loader: an unusable table of retired delays is refused by name", _THLO_RetiredDelayTableIsChecked)
