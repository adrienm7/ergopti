; tests/unit/gestures/engine/test_gesture_chord_sending.ahk

; ==============================================================================
; MODULE: Gesture Shortcut Texts And Terminal Chords (Windows)
; DESCRIPTION:
; What reaches the keyboard when an action sends a shortcut text ("^+{Tab}") or
; Copy, Cut and Paste, and which chord each kind of window is given.
;
; FEATURES & RATIONALE:
; 1. The send primitives are replaced by a recorder, so no key is typed.
; 2. A parsed text is compared with what the adapter sends for the same key and
;    modifiers named one by one.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Recorder =========
; =============================
; =============================

; Runs a send and answers everything that reached the send primitives.
_GCS_Sent(Callback) {
	global _AHK_SendBatch, _AHK_SendEvent
	Batch := _AHK_SendBatch, Event := _AHK_SendEvent
	Sent := []
	_AHK_SendBatch := (Keys) => Sent.Push(Keys)
	_AHK_SendEvent := (Keys) => Sent.Push(Keys)
	try Callback()
	finally {
		_AHK_SendBatch := Batch
		_AHK_SendEvent := Event
	}
	Out := ""
	for _, Keys in Sent
		Out .= (A_Index = 1 ? "" : " | ") . Keys
	return Out
}

_GCS_ParsedAs(Text, Key, Mods) {
	Expected := _GCS_Sent((*) => TextPressKey(Key, Mods))
	AssertTrue(Expected != "", Text . ": the adapter sends something")
	AssertEqual(Expected, _GCS_Sent((*) => _GestureParseAndPressKey(Text)), Text)
}

_GCS_Texts() {
	AssertEqual("^+{Tab}", _GCS_Sent((*) => _GestureParseAndPressKey("^+{Tab}")), "Ctrl+Shift+Tab")
	_GCS_ParsedAs("^{Tab}", "Tab", ["Ctrl"])
	_GCS_ParsedAs("!{Left}", "Left", ["Alt"])
	_GCS_ParsedAs("#d", "d", ["Win"])
	_GCS_ParsedAs("+t", "t", ["Shift"])
	_GCS_ParsedAs("t", "t", [])
	_GCS_ParsedAs("{F5}", "F5", [])
	_GCS_ParsedAs("^!#+{Right}", "Right", ["Ctrl", "Alt", "Win", "Shift"])
	; Braces are stripped only as a pair.
	_GCS_ParsedAs("{Tab", "{Tab", [])
	_GCS_ParsedAs("Tab}", "Tab}", [])
}
Test("gesture keys: a shortcut text is sent with the modifiers it names", _GCS_Texts)

_GCS_SendShortcut() {
	AssertEqual("!{Left}", _GCS_Sent((*) => GestureSendShortcut("!{Left}")),
		"with no carrier modifier held, the shortcut is sent")
}
Test("gesture keys: an action's shortcut reaches the keyboard", _GCS_SendShortcut)

; The logical-only Shift a touchpad shortcut can leave behind is released first.
_GCS_SendShortcutReleasesTheCarrier() {
	Variant := EnvGet("ERGOPTI_PROBE_VARIANT")
	if Variant == "bare" {
		SendEvent("{LShift down}")
		SendEvent("{LShift up}")
		return
	}
	if Variant == "twice" {
		SendEvent("{LShift down}")
		SendEvent("{LShift up}")
		SendEvent("{LShift up}")
		return
	}
	if Variant == "none"
		return
	if Variant == "blind" {
		SendEvent("{LShift down}")
		GestureReleaseOwnedCarrierModifiers()
		return
	}
	SendEvent("{LShift down}")
	try {
		AssertTrue(GetKeyState("LShift") && !GetKeyState("LShift", "P"), "a modifier held by software alone")
		Sent := _GCS_Sent((*) => GestureSendShortcut("!{Left}"))
		AssertEqual("!{Left}", Sent, "the shortcut is still sent")
		AssertFalse(GetKeyState("LShift"), "and the stuck modifier is up")
	} finally SendEvent("{LShift up}")
}
Test("gesture keys: a stuck carrier modifier is released before the shortcut", _GCS_SendShortcutReleasesTheCarrier)





; ===================================
; ===================================
; ======= 2/ Terminal chords ========
; ===================================
; ===================================

_GCS_Host(Exe, Class := "fixture", Valid := true) => Map("Valid", Valid, "Exe", Exe, "Class", Class, "Title", "")

_GCS_Plain() => {Key: "k", Mods: ["Alt"]}

_GCS_OtherActions() {
	Ordinary := _GCS_Plain()
	Chord := TerminalChordFor("save", Ordinary, _GCS_Host("mintty.exe"))
	AssertEqual("k", Chord.Key, "another action keeps its key in a terminal")
	AssertEqual("Alt", Chord.Mods[1], "and its modifiers")
	AssertFalse(Chord.Terminal)
	AssertFalse(Chord.Own)
	Chord := TerminalChordFor("copy", Ordinary, _GCS_Host("notepad.exe"))
	AssertFalse(Chord.Terminal, "an ordinary window is no terminal")
	AssertFalse(Chord.Own)
	AssertEqual("k", Chord.Key)
	for _, Action in ["cut", "paste"] {
		Chord := TerminalChordFor(Action, Ordinary, _GCS_Host("", "", false))
		AssertEqual("k", Chord.Key, Action . " stays ordinary in an unnamed window")
		AssertEqual("Alt", Chord.Mods[1])
		AssertFalse(Chord.Own, Action)
		AssertFalse(Chord.Terminal, Action)
	}
	Chord := TerminalChordFor("copy", Ordinary, _GCS_Host("", "", false))
	AssertTrue(Chord.Own, "an unnamed window's Copy is pressed alone")
	AssertFalse(Chord.Terminal, "though it is not known to be a terminal")
	Chord := TerminalChordFor("copy", Ordinary, _GCS_Host("  MinTTY.exe "))
	AssertTrue(Chord.Terminal, "the program name is read without case or spaces")
	AssertTrue(Chord.Own)
}
Test("gesture keys: only Copy, Cut and Paste change in a terminal", _GCS_OtherActions)

_GCS_ForegroundHost() {
	Exe := "mintty.exe"
	OutputHostResolverConfigure((*) => Map("Hwnd", 1, "Pid", 2),
		(*) => Map("Exe", Exe, "Class", "fixture"), (*) => "")
	try {
		Chord := TerminalChordFor("copy", _GCS_Plain())
		AssertEqual("Insert", Chord.Key, "the focused window is read when none is given")
		AssertEqual("{Blind+!#}^{Insert}", _GCS_Sent((*) => TerminalChordPress("copy", "c", ["Ctrl"])),
			"a terminal's Copy is Ctrl+Insert, pressed alone")
		Exe := "notepad.exe"
		OutputHostResolverConfigure((*) => Map("Hwnd", 3, "Pid", 4),
			(*) => Map("Exe", Exe, "Class", "fixture"), (*) => _GCS_NoTitle())
		; The title is not needed to choose a chord, so one that cannot be read
		; changes nothing.
		AssertEqual("^{c}", _GCS_Sent((*) => TerminalChordPress("copy", "c", ["Ctrl"])),
			"an ordinary window gets the ordinary chord")
	} finally OutputHostResolverConfigure()
}
Test("gesture keys: the focused window decides the chord sent", _GCS_ForegroundHost)

_GCS_NoTitle() {
	throw Error("the title cannot be read")
}

_GCS_Emit() {
	Calls := []
	Ordinary(Key, Mods) {
		Calls.Push(Key . "+" . Mods.Length)
		return "verdict"
	}
	AssertEqual("verdict", TerminalChordEmit({Key: "x", Mods: ["Ctrl"], Own: false}, Ordinary))
	AssertEqual("x+1", Calls[1], "an ordinary chord goes to the caller's sender")
	AssertEqual("{Blind+!#}^{x}", _GCS_Sent((*) => TerminalChordEmit({Key: "x", Mods: ["Ctrl"], Own: true}, Ordinary)))
	AssertEqual(1, Calls.Length, "an own chord does not go to the caller's sender")
}
Test("gesture keys: an own chord is pressed alone, an ordinary one by the caller", _GCS_Emit)

_GCS_HostKinds() {
	global HSE_TERMINAL_INPUT_EXES
	AssertTrue(TerminalChordHost(_GCS_Host("x.exe", "ConsoleWindowClass")), "a console")
	AssertFalse(TerminalChordHost(_GCS_Host("x.exe", "consolewindowclass")), "the class is matched exactly")
	AssertFalse(TerminalChordHost(_GCS_Host("x.exe")), "nothing")
	for Exe in HSE_TERMINAL_INPUT_EXES
		AssertTrue(TerminalChordHost(_GCS_Host(Exe)), Exe . " is paced as a terminal")
	AssertTrue(TerminalChordHost(_GCS_Host("alacritty.exe")), "one the chords name")
	AssertTrue(TerminalChordHost(_GCS_Host("putty.exe")), "one only the chords name")
}
Test("gesture keys: which windows are terminals", _GCS_HostKinds)
