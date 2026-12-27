; tests/unit/shortcuts/engine/test_shortcut_utils.ahk

; ==============================================================================
; MODULE: Shortcut Registration Utilities
; DESCRIPTION:
; AddShortcut registers a shortcut on the physical key that types a letter, or
; hands a Win shortcut to the ★ key slot broker; a refused registration is
; reported and logged, never thrown (shortcuts/engine/utils.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/../shortcuts/engine/utils.ahk

; Runs a test with its own layout map, restored afterwards.
_SUTIL_WithRemapped(Map_, Body) {
	global RemappedList
	Saved := RemappedList
	try {
		RemappedList := Map_
		Body.Call()
	} finally RemappedList := Saved
}

_SUTIL_Scancode() {
	AssertEqual("SC02F", RetrieveScancode("é"), "an emulated letter is where the layout put it")
	AssertEqual(Format("sc{:x}", 0x1E), RetrieveScancode("a"), "another letter keeps its native key")
}
Test("shortcut utils: a letter resolves to the key that types it",
	() => _SUTIL_WithRemapped(Map("é", "SC02F"), _SUTIL_Scancode))

_SUTIL_Registers() {
	Name := "^!+#SC02F"
	AssertEqual(true, AddShortcut("^!+#", "é", (*) => 0))
	; Hotkey() throws for a name that was never registered.
	Hotkey(Name, "Off")
	AssertThrows(() => Hotkey("^!+#SC030", "Off"), "only the requested key is bound")
}
Test("shortcut utils: a shortcut is bound on the letter's physical key",
	() => _SUTIL_WithRemapped(Map("é", "SC02F"), _SUTIL_Registers))

_SUTIL_Refused() {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertEqual(false, AddShortcut("^", "é", (*) => 0), "an impossible key is reported")
	} finally _LOGGER_TEST_SINK := Saved
	Found := 0
	for Line in Lines
		Found += InStr(Line, "AddShortcut failed for '^é'") ? 1 : 0
	AssertEqual(1, Found, "the refusal names the shortcut")
}
Test("shortcut utils: a refused registration is logged and answers false",
	() => _SUTIL_WithRemapped(Map("é", "no_such_key"), _SUTIL_Refused))

; A Win shortcut joins the ★ broker's priority list instead of registering itself.
_SUTIL_WinSlot() {
	State := StarSlotState(), Saved := State.Clone()
	Callback := (*) => 0
	try {
		State["initialized"] := false, State["legacy"] := Map()
		AssertEqual(true, AddShortcut("#", "é", Callback))
		AssertEqual(1, State["legacy"].Count)
		AssertTrue(State["legacy"]["SC02F"] == Callback)
		AssertThrows(() => Hotkey("#SC02F", "Off"), "the broker registers it later, not this call")
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
	}
}
Test("shortcut utils: a Win shortcut is handed to the slot broker",
	() => _SUTIL_WithRemapped(Map("é", "SC02F"), _SUTIL_WinSlot))
