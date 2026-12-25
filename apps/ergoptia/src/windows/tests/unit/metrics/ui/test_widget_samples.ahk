; tests/unit/metrics/ui/test_widget_samples.ahk

; ==============================================================================
; MODULE: Widget Samples and Category Colour Tests
; DESCRIPTION:
; Which samples of the live speed's ring a producer takes back, and which colour
; the file of a category gives when the resolver has none: each form of a line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../support/metrics/widget_home.ahk





; =======================
; =======================
; ======= 1/ Ring =======
; =======================
; =======================

; A ring of these ticks, and which of them are marked after a retraction: "0110".
_KLSM_Retract(Ticks, Head, Cap, Count, Now, Expected, Marked, Before := "") {
	Ring := []
	for Tick in Ticks {
		Ring.Push(Map("t", Tick))
		if SubStr(Before, A_Index, 1) == "1"
			Ring[A_Index]["retracted"] := true
	}
	Case_ := "head " . Head . ", count " . Count . ", now " . Now
	AssertEqual(Expected, WPMRing_Retract(Ring, Head, Cap, Count, Now), Case_)
	Text := ""
	for Sample in Ring {
		Text .= Sample.Has("retracted") ? "1" : "0"
		if Sample.Has("retracted")
			AssertEqual(true, Sample["retracted"])
	}
	AssertEqual(Marked, Text, Case_)
}

_KLSM_RingWalk() {
	_KLSM_Retract([10, 20, 30, 40], 0, 4, 1, 99, 1, "0001")
	_KLSM_Retract([10, 20, 30, 40], 0, 4, 3, 99, 3, "0111")
	_KLSM_Retract([10, 20, 30, 40], 0, 4, 9, 99, 4, "1111")
	_KLSM_Retract([50, 20, 30, 40], 1, 4, 2, 99, 2, "1001")
	_KLSM_Retract([50, 60, 70, 40], 3, 4, 3, 99, 3, "1110")
	_KLSM_Retract([10, 20], 2, 4, 1, 99, 1, "01")
	_KLSM_Retract([10, 20], 1, 4, 5, 99, 1, "10")
	_KLSM_Retract([10, 20, 30], 3, 4, 1, 30, 1, "001")
	_KLSM_Retract([10, 20, 30], 3, 4, 1, 29, 1, "010")
	_KLSM_Retract([10, 20, 30], 3, 4, 2, 9, 0, "000")
	_KLSM_Retract([10, 20, 30], 3, 4, 1, 99, 1, "011", "001")
	_KLSM_Retract([10, "20", 30.0], 3, 4, 2, 99, 1, "100")
	_KLSM_Retract([], 0, 4, 1, 99, 0, "")
	_KLSM_Retract([10], 0, 1, 1, 99, 1, "1")
}
Test("Widget samples: the newest ones before the producer leave first (widget-ring)", _KLSM_RingWalk)

_KLSM_RingRefused() {
	for Count in [0, -1, "1", 1.0, ""]
		_KLSM_Retract([10, 20], 2, 0, Count, "x", 0, "00")
	for Row in [[0, 5], [-1, 5], ["4", 5], [4, "5"], [4, 5.0]] {
		Ring := [Map("t", 1)], Message := ""
		try WPMRing_Retract(Ring, 1, Row[1], 1, Row[2])
		catch ValueError as Err
			Message := Err.Message
		AssertEqual("WPMRing_Retract needs a positive capacity and an integer tick", Message, "case " . A_Index)
		AssertFalse(Ring[1].Has("retracted"))
	}
}
Test("Widget samples: nothing to take back asks nothing of the ring (widget-ring)", _KLSM_RingRefused)





; =========================
; =========================
; ======= 2/ Colour =======
; =========================
; =========================

; Reads the colour of a category whose file holds Text ("" for no file) while the
; resolver answers nothing. The name is a new one each time: the read is kept.
; @returns {String} The colour; Name receives the category.
_KLSM_Read(Home, Text, &Name) {
	global _SharedDir, _HotstringsOverrides
	static Serial := 0
	Serial += 1
	Name := "widgetsample" . A_TickCount . "x" . Serial
	Real := _SharedDir, Shared := Home.Root . "\shared", Folder := Shared . "\hotstrings\data\catalogue"
	Policy := _LoggerPrivacyState(), Admitted := [Policy["config"], Policy["root"]]
	DirCreate(Folder), DirCreate(Shared . "\diagnostics\data")
	FileCopy(Real . "\hotstrings\data\catalogue\_index.toml", Folder . "\_index.toml", true)
	FileCopy(Real . "\diagnostics\data\redaction.json", Shared . "\diagnostics\data\redaction.json", true)
	if Text != ""
		FileAppend(Text, Folder . "\" . Name . ".toml", "UTF-8")
	try {
		_SharedDir := Shared, Policy["config"] := 0, Policy["root"] := ""
		; A record the resolver cannot read: it throws, as before it is ready
		Record := {Sections: Map()}
		for Field in ["Delay", "Color"]
			Record.DefineProp(Field, {Get: _KLSM_NotReady})
		_HotstringsOverrides[Name] := Record
		HotstringsResolveBumpGen()
		First := _WPMWidget_ReadTomlColor(Name)
		Lines := Home.Lines.Length
		AssertEqual(First, _WPMWidget_ReadTomlColor(Name), "the second read is kept")
		AssertEqual(Lines, Home.Lines.Length, "and says nothing")
		return First
	} finally {
		_SharedDir := Real, Policy["config"] := Admitted[1], Policy["root"] := Admitted[2]
		_HotstringsOverrides.Delete(Name)
		HotstringsResolveBumpGen()
	}
}

_KLSM_NotReady(*) {
	throw Error("the overrides are not loaded")
}

_KLSM_Forms(Home) {
	global GLOBAL_DEFAULT_COLOR
	for Row in [['[_meta]`ncolor = "#AA0001"`n', "#AA0001"], ['[_meta]`r`n`tcolor="AA0002" # why`r`n', "AA0002"],
		['# note`n`n[_meta]`n# color = "AA0003"`nname = "x"`n  color   =   "AA0004"', "AA0004"],
		['color = "AA0005"`n[_meta]`nname = "x"`n', ""], ['[other]`ncolor = "AA0006"`n', ""],
		['[_meta]`n[other]`ncolor = "AA0007"`n', ""], ['[other]`n[_meta]`ncolor = "AA0008"`n', "AA0008"],
		['[[rows]]`n[_meta]`ncolor = "AA0009"`n', ""], ['[_meta]`nmy_color = "AA0010"`ncolors = "AA0011"`n', ""],
		['[_meta]`ncolor = ""`n', ""], ["[_meta]`ncolor = 'AA0012'`n", ""],
		['[_meta]`ncolor = "' . GLOBAL_DEFAULT_COLOR . '"`n', ""], ['[_meta]`ncolor = "AA0013"`ncolor = "AA0014"`n', "AA0013"]] {
		JournalHome_ForgetLines(Home)
		AssertEqual(Row[2], _KLSM_Read(Home, Row[1], &Name), "file " . A_Index)
		if Row[2] != "" {
			AssertEqual(1, JournalHome_Logged(Home, "' → raw='" . Row[2] . "' default='" . GLOBAL_DEFAULT_COLOR . "'"), "file " . A_Index)
			AssertEqual(0, JournalHome_Logged(Home, "no color key"))
		} else if A_Index != 12
			AssertEqual(1, JournalHome_Logged(Home, "[DEBUG] [WPMWidget] ReadTomlColor: no color key found for '"), "file " . A_Index)
	}
	JournalHome_ForgetLines(Home)
	AssertEqual("", _KLSM_Read(Home, "", &Name))
	AssertEqual(1, JournalHome_Logged(Home, "[DEBUG] [WPMWidget] ReadTomlColor: file not found for '"))
}
Test("Widget colour: only the colour of [_meta] is a category's (widget-category-colour)",
	WidgetHome_Run.Bind(_KLSM_Forms))

_KLSM_Resolved(Home) {
	global _HotstringsOverrides
	Name := "widgetresolved" . A_TickCount
	Entry := _HotstringsNewOverrideEntry()
	Entry.Color := "ABCDEF"
	try {
		_HotstringsOverrides[Name] := Entry
		HotstringsResolveBumpGen()
		AssertEqual("ABCDEF", _WPMWidget_ReadTomlColor(Name), "the user's colour needs no file")
	} finally {
		_HotstringsOverrides.Delete(Name)
		HotstringsResolveBumpGen()
	}
	AssertEqual(0, JournalHome_Logged(Home, "ReadTomlColor"))
}
Test("Widget colour: the user's colour comes before the file (widget-category-colour)",
	WidgetHome_Run.Bind(_KLSM_Resolved))
