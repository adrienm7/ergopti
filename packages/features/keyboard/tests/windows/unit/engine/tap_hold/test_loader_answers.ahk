; tests/unit/keyboard/engine/tap_hold/test_loader_answers.ahk

; ==============================================================================
; MODULE: What the tap-hold loader answers (Windows)
; DESCRIPTION:
; The key a hold modifier presses, the notices a user gets once, the quoting rule
; of a hand-written string and the accessors on states the boot can meet: read
; before a table is loaded, a disabled key, a delay out of bounds.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ The hold's modifier =======
; ======================================
; ======================================

_THLO_ModifiersAreParted() {
	for Row in [
		["ctrl", "ctrl:0"], ["Ctrl + Shift", "ctrl:0 shift:0"], ["ctrl shift", "ctrl:0 shift:0"],
		["ctrl++shift", "ctrl:0 shift:0"], ["+ctrl+", "ctrl:0"], ["ctrl+`t+win", "ctrl:0 win:0"],
		["AltGr", "alt_gr:0"], ["LCtrl+alt", "ctrl:1 alt:0"], ["", ""], ["ctrl+foo", "ctrl:0", "foo"],
	] {
		Said := ""
		for Part in _TapHoldHoldModifierParts(Row[1], &Invalid)
			Said .= (Said == "" ? "" : " ") . Part[1] . ":" . Part[2]
		AssertEqual(Row[2], Said, Row[1])
		AssertEqual(Row.Has(3) ? Row[3] . "`n" : "", _THLO_Join(Invalid), Row[1] . ": what names no modifier")
		AssertEqual(Row[2] != "" && !Row.Has(3) ? 1 : 0, _TapHoldHoldModifierIsKnown(Row[1]) ? 1 : 0, Row[1])
	}
}
Test("tap-hold loader: a hold's modifiers are read whatever separates them", _THLO_ModifiersAreParted)

; A hotkey criterion can ask while the boot has not read the spellings yet.
_THLO_ModifierBeforeTheTables() {
	global TAPHOLD_HOLD_MODIFIER_ALIASES
	Kept := TAPHOLD_HOLD_MODIFIER_ALIASES
	Seen := { Parts: 0, Invalid: 0 }
	Ask() {
		Seen.Parts := _TapHoldHoldModifierParts("ctrl", &Invalid)
		Seen.Invalid := Invalid
	}
	try {
		TAPHOLD_HOLD_MODIFIER_ALIASES := unset
		Lines := _THMG_Logged(Ask)
	} finally TAPHOLD_HOLD_MODIFIER_ALIASES := Kept
	AssertEqual("Array", Type(Seen.Parts))
	AssertEqual(0, Seen.Parts.Length)
	AssertEqual("ctrl`n", _THLO_Join(Seen.Invalid), "nothing is held yet")
	_THLO_AssertOnly("ERROR", ["[ERROR] [TapHoldLoader] Hold modifier 'ctrl' read before the hold aliases were loaded."],
		Lines, "it is told")
}
Test("tap-hold loader: a modifier asked before the spellings are read holds nothing", _THLO_ModifierBeforeTheTables)

_THLO_ModifierKeys() {
	Tag := "[TapHoldLoader] "
	Typo := "[WARNING] " . Tag . "Unrecognized hold_modifier 'ctrl+foo' for tap-hold key 'tab' — check tap_hold.toml for a typo; no modifier will be armed (expected one of ctrl/shift/alt/alt_gr/win)."
	None := "[WARNING] " . Tag . "No recognized hold_modifier in '+' for tap-hold key 'tab'."
	One := "[DEBUG] " . Tag . "Resolved hold_modifier '{1}' for tap-hold key '{2}' as '{3}'."
	for Row in [
		["", "tab", "", ""],
		["ctrl+foo", "tab", "", Typo],
		["+", "tab", "", None],
		["ctrl", "tab", "LCtrl", Format(One, "ctrl", "tab", "LCtrl")],
		["ctrl", "right_ctrl", "RCtrl", Format(One, "ctrl", "right_ctrl", "RCtrl")],
		["lctrl", "right_ctrl", "LCtrl", Format(One, "lctrl", "right_ctrl", "LCtrl")],
		["ctrl+shift+win", "tab", "LCtrl LShift LWin",
			"[DEBUG] " . Tag . "Resolved hold_modifier 'ctrl+shift+win' for tap-hold key 'tab' as [LCtrl,LShift,LWin]."],
	] {
		Seen := { Key: 0 }
		Lines := _THMG_Logged(_THLO_Resolve.Bind(Seen, Row[1], Row[2]))
		Pressed := ""
		for Key in (Seen.Key is Array ? Seen.Key : [Seen.Key])
			Pressed .= (Pressed == "" ? "" : " ") . Key
		AssertEqual(Row[3], Pressed, Row[1] . " on " . Row[2])
		AssertEqual(Row[4] == "" ? "" : Row[4] . "`n", _THLO_Join(Lines), Row[1] . " on " . Row[2])
	}
}
_THLO_Resolve(Seen, Value, KeyId) {
	Seen.Key := ResolveHoldModifierKey(Value, KeyId)
}
Test("tap-hold loader: a hold presses the key of its own side, or none with a reason", _THLO_ModifierKeys)





; ==============================
; ==============================
; ======= 2/ The notices =======
; ==============================
; ==============================

; A name no earlier run used: each notice is given once per process.
_THLO_Fresh() {
	static Sequence := 0
	Sequence += 1
	return "thlo_" . Sequence
}

_THLO_NoticesAreGivenOnce() {
	Hold := _TapHoldReportUnknownHold, Limit := _TapHoldReportDanceLimit
	for Row in [
		[Hold, "notify.tap_hold_unknown_hold_modifier", []],
		[Limit, "notify.tap_dance_too_many_taps", [TapDanceMaxCount()]],
	] {
		Id := _THLO_Fresh()
		Answers := []
		Report := Row[1]
		Told := _THLO_Told(_THLO_GiveNotices.Bind(Report, Id, Answers))
		AssertEqual("1`n0`n1`n1`n", _THLO_Join(Answers), "said once for each key and value")
		AssertEqual(3, Told.Length)
		Text := t(Row[2])
		AssertFalse(Text == Row[2], "the notice has a text")
		AssertEqual(Format(Text, KeyNameLabel("tab"), Id, Row[3]*), Told[1], "it names the key as the menu does")
		AssertEqual(Format(Text, Id . "a", "bc", Row[3]*), Told[2], "a key without a name keeps its id")
		AssertEqual(Format(Text, Id . "ab", "c", Row[3]*), Told[3])
	}
}
_THLO_GiveNotices(Report, Id, Answers) {
	Answers.Push(Report.Call("tab", Id))
	Answers.Push(Report.Call("tab", Id))
	Answers.Push(Report.Call(Id . "a", "bc"))
	Answers.Push(Report.Call(Id . "ab", "c"))
}
Test("tap-hold loader: a refused hold or dance is told once per key and value", _THLO_NoticesAreGivenOnce)

; Name in a spelling no earlier run asked for: the key table ignores the case.
_THLO_FreshSpelling(Name) {
	static Sequence := 0
	Sequence += 1
	Text := ""
	for Index, Letter in StrSplit(Name)
		Text .= (Sequence >> (Index - 1)) & 1 ? StrUpper(Letter) : Letter
	return Text
}

_THLO_RiskyNoticeIsGivenOnce() {
	Named := _THLO_FreshSpelling("backspace"), Unnamed := _THLO_Fresh()
	Answers := []
	Give() {
		for KeyId in [Named, Named, Unnamed]
			Answers.Push(_TapHoldReportRiskyDance("C:\tap_hold.toml", KeyId))
	}
	Told := _THLO_Told(Give)
	AssertEqual("1`n0`n1`n", _THLO_Join(Answers))
	AssertEqual(2, Told.Length)
	Text := t("notify.tap_dance_risky_key")
	AssertFalse(Text == "notify.tap_dance_risky_key", "the notice has a text")
	AssertEqual(Format(Text, KeyNameLabel("backspace")), Told[1])
	AssertEqual(Format(Text, Unnamed), Told[2])
}
Test("tap-hold loader: a risky dance is told once per key", _THLO_RiskyNoticeIsGivenOnce)

; A field no earlier run read: the notice of a file is given while it loads.
_THLO_LoadTellsTheDanceLimit() {
	static Sequence := 0
	Sequence += 1
	Field := "tap_action_" . (1000 + Sequence)
	Told := _THLO_Told(_THLO_Load.Bind("[tap_hold.keys.tab]`n" . Field . ' = "enter"' . "`n"))
	AssertEqual(1, Told.Length, "a dance that counts too far is told to the user, not to the log alone")
	AssertEqual(Format(t("notify.tap_dance_too_many_taps"), KeyNameLabel("tab"), Field, TapDanceMaxCount()), Told[1])
}
Test("tap-hold loader: a file with too long a dance is told to the user", _THLO_LoadTellsTheDanceLimit)

_THLO_ThrowNoDesktop(*) {
	throw Error("no desktop")
}
_THLO_NoticeFailuresAreLogged() {
	global _TapHoldUnknownHoldNotify
	Saved := _TapHoldUnknownHoldNotify
	Id := _THLO_Fresh()
	try {
		_TapHoldUnknownHoldNotify := _THLO_ThrowNoDesktop
		for Row in [
			[_TapHoldReportUnknownHold.Bind(Id, "Maj"), "The unknown hold notice"],
			[_TapHoldReportDanceLimit.Bind(Id, "tap_action_9"), "The tap-dance limit notice"],
			[_TapHoldReportRiskyDance.Bind("C:\tap_hold.toml", Id), "The risky tap-dance notice"],
		]
			_THLO_AssertOnly("ERROR", ["[ERROR] [TapHoldLoader] " . Row[2] . " for '" . Id
				. "' could not be shown: no desktop."], _THMG_Logged(Row[1]), Row[2])
	} finally _TapHoldUnknownHoldNotify := Saved
}
Test("tap-hold loader: a notice that cannot be shown is logged", _THLO_NoticeFailuresAreLogged)

_THLO_NoticeIsAWarning() {
	global _NotifierDisplaySink, _TapHoldUnknownHoldNotify
	Kept := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	Shown := []
	Show(Message, Title, Flag) {
		Shown.Push(Message . "|" . (Flag & 0xF))
		return 1
	}
	try {
		_NotifierDisplaySink := Show
		_TapHoldUnknownHoldNotify.Call("text")
	} finally _NotifierDisplaySink := Kept
	AssertEqual("text|2`n", _THLO_Join(Shown), "the warning icon of a tray notice")
}
Test("tap-hold loader: the user's notices are shown as warnings", _THLO_NoticeIsAWarning)





; ================================
; ================================
; ======= 3/ The accessors =======
; ================================
; ================================

_THLO_KnownActions() {
	global GESTURE_ACTIONS
	for Row in [[Map(), 1], [Map("tap_action", 3), 1], [Map("tap_action", "caps_lock"), 1],
			[Map("tap_action", "copy"), 1], [Map("tap_action", "no_such_action"), 0]]
		AssertEqual(Row[2], TapHoldEntryHasKnownAction(Row[1], "caps_lock") ? 1 : 0, _DescribeValue(Row[1]))
	AssertFalse(GESTURE_ACTIONS.Has("thlo_key"), "the control id is no action")
	AssertEqual(1, TapHoldEntryHasKnownAction(Map("tap_action", "thlo_key"), "thlo_key") ? 1 : 0,
		"a key that types itself needs no action of its name")
	Kept := GESTURE_ACTIONS
	try {
		GESTURE_ACTIONS := unset
		Early := TapHoldEntryHasKnownAction(Map("tap_action", "copy"), "caps_lock")
	} finally GESTURE_ACTIONS := Kept
	AssertEqual(0, Early, "an action is unknown until the catalogue is read")
}
Test("tap-hold loader: a key's own name and a catalogue action are known", _THLO_KnownActions)

_THLO_DelaysOutOfBounds() {
	TH := Map("time_activation_seconds", 99, "keys", Map("tab", Map("tap_action", "tab", "time_activation_seconds", 0.3),
		"caps_lock", Map("enabled", 0, "time_activation_seconds", 0.3)))
	Seen := { Seconds: 0 }
	Ask() {
		Seen.Seconds := TapHoldGlobalDuration(TH)
	}
	Lines := _THMG_Logged(Ask)
	AssertEqual(TAPHOLD_DEFAULT_ACTIVATION_SECONDS, Seen.Seconds)
	_THLO_AssertOnly("WARNING", ["[WARNING] [TapHoldLoader] Invalid global time_activation_seconds '99' — falling back to "
		. TAPHOLD_DEFAULT_ACTIVATION_SECONDS . "s."], Lines, "the refused value is told")
	AssertEqual(1, TapHoldHasOwnDuration(TH, "tab") ? 1 : 0)
	AssertEqual(0, TapHoldHasOwnDuration(TH, "caps_lock") ? 1 : 0, "a disabled key follows the global delay")
}
Test("tap-hold loader: a delay out of bounds gives the default and is told", _THLO_DelaysOutOfBounds)





; =================================
; =================================
; ======= 4/ Quoted or bare =======
; =================================
; =================================

; One record of the typed reader, as a hand-written line gives it.
_THLO_Record(Raw, Path := "tap_hold.keys.tab.tap_action") =>
	{ Path: StrSplit(Path, "."), Value: "enter", Raw: Raw }

_THLO_QuotedStrings() {
	Longer := _THLO_Record('"x"', "tap_hold.keys.tab.tap_action.more")
	for Row in [
		[[_THLO_Record('"enter"')], 1], [[_THLO_Record("'enter'")], 1], [[_THLO_Record("enter")], 0],
		[[_THLO_Record('"enter')], 0], [[_THLO_Record('"')], 0], [[_THLO_Record("xenterx")], 0],
		[[_THLO_Record(' "enter" ')], 1], [[_THLO_Record('`t"enter"`t')], 1], [[_THLO_Record('"enter"`r')], 1],
		[[_THLO_Record('`n"enter"')], 1], [[_THLO_Record('"enter"', "tap_hold.keys.tab.other")], 0],
		[[], 0], [0, 0], [[Longer, _THLO_Record('"enter"')], 1],
	]
		AssertEqual(Row[2], _TapHold_FieldStringIsQuoted(Row[1], "tab", "tap_action") ? 1 : 0,
			Row[1] is Array && Row[1].Length ? Row[1][1].Raw : "no record")
}
Test("tap-hold loader: a string is one only between matching quotes", _THLO_QuotedStrings)

_THLO_QuotedInsideInlineTables() {
	Text := 'tap_hold = { keys = { tab = { tap_action = "enter", more = { a = "b" } } } }' . "`n"
	TOML_ParseDocument(Text, &Records)
	for Row in [["tab", "tap_action", 1], ["tab", "more", 0], ["tab", "absent", 0], ["caps_lock", "tap_action", 0]]
		AssertEqual(Row[3], _TapHold_FieldStringIsQuoted(Records, Row[1], Row[2]) ? 1 : 0, Row[1] . "." . Row[2])
}
Test("tap-hold loader: a string inside an inline table keeps its quotes", _THLO_QuotedInsideInlineTables)
