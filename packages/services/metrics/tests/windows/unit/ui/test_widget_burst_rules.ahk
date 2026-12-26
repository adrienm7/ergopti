; tests/unit/metrics/ui/test_widget_burst_rules.ahk

; ==============================================================================
; MODULE: Widget Burst Rules Tests
; DESCRIPTION:
; Which keys start, keep and end a typing burst, and when the widget shows: each
; limit on both sides, and each condition alone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk





; =======================
; =======================
; ======= 1/ Keys =======
; =======================
; =======================

; A _shared folder whose registry holds these keys.
_KLBU_Shared(Home) {
	Folder := Home.Root . "\shared\layouts\data\keycodes"
	DirCreate(Folder)
	FileAppend('{"keys":{"F1":{"ahk":"sc03b","group":"function"},"KeyA":{"ahk":"SC01E","group":"letters"},'
		. '"Home":{"ahk":"SC147","group":"navigation"},"Odd":{"ahk":7,"group":"function"},"NoCode":{"group":"function"},'
		. '"NoGroup":{"ahk":"SC099"},"Text":"SC098","Ctrl":{"ahk":"sc01d","group":"modifiers"},'
		. '"Enter":{"ahk":"SC01C","group":"editing"},"Shift":{"ahk":"SC02A","group":"modifiers"}}}', Folder . "\physical_keys.json", "UTF-8-RAW")
	return Home.Root . "\shared"
}

_KLBU_Canon() {
	return Map("typing_burst", Map("ending_groups", ["function", "navigation"], "modifier_codes", ["Ctrl"], "neutral_codes", ["Enter"],
		"level_codes", ["Shift", "Home"]))
}

_KLBU_Index(Home) {
	Shared := _KLBU_Shared(Home), Text := ""
	for Name, Role in WPMWidget_TypingBurstIndex(_KLBU_Canon(), Shared)
		Text .= Name . "=" . Role . " "
	AssertEqual("SC01C=neutral SC01D=modifier SC02A=level SC03B=ends SC147=level ", Text,
		"a key named by itself keeps its own role, and what has no code has none")
	Refused(Canon, Expected) {
		Failure := _KLBU_Thrown(() => WPMWidget_TypingBurstIndex(Canon, Shared))
		AssertTrue(Failure is ValueError, Expected)
		AssertContains(Failure.Message, Expected)
	}
	Refused(Map(), "[typing_burst] is missing")
	Refused(Map("typing_burst", "text"), "[typing_burst] is missing")
	for Key in ["ending_groups", "modifier_codes", "neutral_codes", "level_codes"] {
		for Value in ["text", [], 0] {
			Canon := _KLBU_Canon()
			Canon["typing_burst"][Key] := Value
			Refused(Canon, "." . Key . " must be a non-empty list")
		}
		Canon := _KLBU_Canon()
		Canon["typing_burst"].Delete(Key)
		Refused(Canon, "." . Key . " must be a non-empty list")
		if Key == "ending_groups"
			continue
		Canon := _KLBU_Canon()
		Canon["typing_burst"][Key] := ["Nowhere"]
		Refused(Canon, "." . Key . " names an unknown key Nowhere")
	}
}

; What a callback throws, "" when it does not.
_KLBU_Thrown(Callback) {
	try Callback.Call()
	catch as Err
		return Err
	return ""
}
Test("Widget burst: each key has the role the shared lists give it (widget-burst-keys)", WidgetHome_Run.Bind(_KLBU_Index))

_KLBU_Role() {
	Index := Map("SC00E", "neutral", "SC14B", "ends")
	AssertEqual("neutral|ends|", WPMWidget_BurstRole(Index, 0xE) . "|" . WPMWidget_BurstRole(Index, 0x14B) . "|"
		. WPMWidget_BurstRole(Index, 0x1E))
	AssertEqual("", WPMWidget_BurstRole(0, 0xE), "before the lists are read every key is text")
}
Test("Widget burst: a key is found by its scan code (widget-burst-keys)", _KLBU_Role)

; The three clocks after one key: "lone break input".
_KLBU_After(Role, IsShortcut, Input := 50, Ended := 0, Now := 100) {
	State := {_lone_modifier: 9, _last_break_ms: Ended, _last_input_ms: Input}
	WPMWidget_BurstObserveKey(State, Role, 29, IsShortcut, Now)
	return State._lone_modifier . " " . State._last_break_ms . " " . State._last_input_ms
}

_KLBU_ObserveKey() {
	AssertEqual("29 0 50", _KLBU_After("modifier", false), "a modifier waits for its release")
	AssertEqual("29 0 50", _KLBU_After("modifier", true))
	AssertEqual("0 0 50", _KLBU_After("level", true), "Shift and AltGr type text")
	AssertEqual("0 100 50", _KLBU_After("ends", false))
	AssertEqual("0 100 50", _KLBU_After("", true), "a shortcut ends the burst")
	AssertEqual("0 100 50", _KLBU_After("neutral", true))
	AssertEqual("0 0 50", _KLBU_After("", false), "a letter is counted elsewhere")
	AssertEqual("0 0 100", _KLBU_After("neutral", false), "a correction keeps a live burst")
	AssertEqual("0 0 150", _KLBU_After("neutral", false, 150), "and never turns its clock back")
	AssertEqual("0 0 0", _KLBU_After("neutral", false, 0), "it starts none")
	AssertEqual("0 50 50", _KLBU_After("neutral", false, 50, 50), "nor one that has ended")
	AssertEqual("0 49 100", _KLBU_After("neutral", false, 50, 49))
}
Test("Widget burst: each kind of key moves the clock it should (widget-burst-observe)", _KLBU_ObserveKey)

_KLBU_ObserveKeyUp() {
	for Row in [[29, 29, "0 100"], [29, 30, "29 0"], [0, 0, "0 0"], [0, 29, "0 0"]] {
		State := {_lone_modifier: Row[1], _last_break_ms: 0}
		WPMWidget_BurstObserveKeyUp(State, Row[2], 100)
		AssertEqual(Row[3], State._lone_modifier . " " . State._last_break_ms, "release " . A_Index)
	}
}
Test("Widget burst: a modifier released alone ends it (widget-burst-observe)", _KLBU_ObserveKeyUp)





; =============================
; =============================
; ======= 2/ Visibility =======
; =============================
; =============================

_KLBU_Ended() {
	for Row in [[0, 0, false], ["", 0, false], [50, 0, false], [50, 49, false], [50, 50, true], [50, 51, true], ["", 50, true], [50, "", false], [0, 1, true]]
		AssertEqual(Row[3], WPMWidget_BurstEnded(Row[1], Row[2]) ? true : false, "clocks " . A_Index)
	for Row in [[4, 5, true], [5, 5, false], [6, 5, false]]
		AssertEqual(Row[3], WPMWidget_PointerEndsBurst(Row[1], Row[2]) ? true : false, "pointer " . A_Index)
}
Test("Widget burst: the last of the text, the end and the pointer decides (widget-burst-visible)", _KLBU_Ended)

_KLBU_ShouldShow(Home) {
	WPMWidgetConst.IDLE_HIDE_MS := 1000
	Shows(Expected, Message, Args*) {
		AssertEqual(Expected, WPMWidget_ShouldShow(Args*) ? true : false, Message)
	}
	Shows(true, "during a burst", false, 1500, 500, 0, false)
	Shows(false, "one millisecond past the delay", false, 1501, 500, 0, false)
	Shows(true, "the very key", false, 500, 500, 499, false)
	Shows(false, "a key of the future", false, 499, 500, 0, false)
	Shows(false, "no key yet", false, 500, 0, 0, false)
	Shows(false, "no clock", false, 500, "", 0, false)
	Shows(false, "the pointer moved", false, 600, 500, 0, true)
	Shows(false, "the burst ended", false, 600, 500, 500, false)
	Shows(true, "a preview is on screen", true, 9999, 0, 0, true)
}
Test("Widget burst: the widget shows during a burst or a preview only (widget-burst-visible)",
	WidgetHome_Run.Bind(_KLBU_ShouldShow))
