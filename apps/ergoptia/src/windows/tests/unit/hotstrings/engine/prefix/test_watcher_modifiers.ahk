; tests/unit/hotstrings/engine/prefix/test_watcher_modifiers.ahk

; ==============================================================================
; MODULE: Shortcuts Around the Word Being Typed
; DESCRIPTION:
; Which held keys turn a key into a shortcut, what Ctrl+F and Ctrl+L do to the
; word, when the key after an expansion brings the typed text back, how a symbol
; wraps a selection, and which text stays after an expansion.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Question answers for each set of held keys, one digit per set.
_HMD_Held(Question, Sets) {
	Answers := ""
	for Keys in Sets {
		Held := Map()
		for Name in StrSplit(Keys, " ")
			Held[Name] := true
		Answers .= _HWX_Scene([], Question, Map("_PrefixModifierIsDown", _HMD_Down.Bind(Held)))
	}
	return Answers
}

_HMD_Down(Held, Name) => Held.Has(Name)

_HMD_Tables() {
	Sets := ["", "LControl", "RControl", "LAlt", "RAlt", "LWin", "RWin", "LShift", "LControl RAlt", "RControl RAlt", "LControl LAlt", "LControl LWin", "RControl RWin", "LControl LShift", "LAlt RAlt"]
	AltGr() {
		AssertExact("011101100011111", _HMD_Held(_PrefixShortcutModifierHeld, Sets), "AltGr is typing")
		AssertExact("011000000000010", _HMD_Held(_PrefixWordDeleteChordHeld, Sets), "only a real Ctrl, alone or with Shift")
		AssertExact("0111", _PrefixAltGrMasksCtrl(false, false) . _PrefixAltGrMasksCtrl(true, false) . _PrefixAltGrMasksCtrl(false, true) . _PrefixAltGrMasksCtrl(true, true))
	}
	Plain() {
		AssertExact("011111101111111", _HMD_Held(_PrefixShortcutModifierHeld, Sets), "the right Alt is an Alt there")
		AssertExact("011000000000010", _HMD_Held(_PrefixWordDeleteChordHeld, Sets))
		AssertExact("0000", _PrefixAltGrMasksCtrl(false, false) . _PrefixAltGrMasksCtrl(true, false) . _PrefixAltGrMasksCtrl(false, true) . _PrefixAltGrMasksCtrl(true, true))
	}
	_HEWR_WithLayout("altgr", AltGr), _HEWR_WithLayout("qwerty", Plain)
	Found := ""
	loop 0xFF
		if _PrefixIsModifierVK(A_Index)
			Found .= Format("{:X} ", A_Index)
	AssertExact("10 11 12 5B 5C A0 A1 A2 A3 A4 A5 ", Found, "the modifier keys")
	AssertExact("0|1", _HUI_Join([_PrefixIsModifierVK(0x0F), _PrefixIsModifierVK(0x10)]))
	Found := ""
	loop 0xFF
		if _PrefixIsFocusChordVK(A_Index)
			Found .= Format("{:X} ", A_Index)
	AssertExact("46 4C 0", Found . _PrefixIsFocusChordVK(0x47), "F and L")
}
Test("watcher shortcuts: every held key on every layout (watcher-shortcuts)", _HMD_Tables)

_HMD_Keyboard() {
	global _PrefixModifierIsDown
	Physical := false, Logical := false
	State(Name, Mode := "") => Name == "LAlt" && (Mode == "P" ? Physical : Logical)
	Answers := []
	Body() {
		for Row in [[false, false], [true, false], [false, true], [true, true]] {
			Physical := Row[1], Logical := Row[2]
			Answers.Push(_PrefixModifierIsDown.Call("LAlt"))
		}
	}
	_HWX_Scene([[GetKeyState, State]], Body)
	AssertExact("0|1|1|1", _HUI_Join(Answers), "a key held by the driver counts as one held by hand")
}
Test("watcher shortcuts: a modifier the driver holds is held (watcher-shortcuts)", _HMD_Keyboard)

_HMD_Undo() {
	Calls := [], Held := false
	Press(VK, Undo) {
		global HSE_Undoable
		HSE_Undoable := Undo
		return _PrefixTakeUndoOnKeyDown(VK) . " " . IsObject(HSE_Undoable) . " " . _HWX_Take(Calls)
	}
	Body() {
		Undo := { OnUndone: _HUI_Note(Calls, "undone") }
		AssertExact("0 0 ", Press(0x08, ""), "nothing to undo")
		AssertExact("0 1 ", Press(0x10, Undo), "Shift alone keeps it for Shift+Backspace")
		AssertExact("restored 0 restore:1", Press(0x08, Undo), "Backspace gives the typed text back")
		AssertExact("0 0 ", Press(0x41, Undo), "any other key gives it up")
		AssertExact("0 0 ", Press(0x5A, Undo))
		Held := true
		AssertExact("0 0 ", Press(0x08, Undo), "Ctrl+Backspace is the application's")
		AssertExact("0 0 undone:", Press(0x5A, Undo), "Ctrl+Z undoes it there: the text is kept")
		AssertExact("0 0 ", Press(0x41, Undo)), AssertExact("0 0 ", Press(0x5A, {}))
	}
	_HWX_Scene([[_PrefixShortcutModifierHeld, () => Held], [HSE_UndoExpansion, (Undo) => (Calls.Push("restore:" . IsObject(Undo)), "restored")]], Body)
}
Test("watcher shortcuts: only the key right after an expansion can undo it (watcher-shortcuts)", _HMD_Undo)

_HMD_FocusChords() {
	Calls := [], Terminal := false
	Say(Args*) => _PrefixHandleCtrlContextChord(Args*) . " " . _HWX_Take(Calls)
	Body() {
		AssertExact("0 |0 |0 ", _HUI_Join([Say(0x46, false, false), Say(0x46, true, true), Say(0x41, true, false)]))
		AssertExact("1 context:0|1|0", Say(0x46, true, false), "Ctrl+F opens another field")
		AssertExact("1 context:0|1|1", Say(0x4C, true, false), "Ctrl+L selects the whole address")
		Terminal := true
		AssertExact("1 context:0|1|0", Say(0x4C, true, false), "a terminal keeps its line")
	}
	_HWX_Scene([[_PrefixInvalidateInputContext, _HUI_Note(Calls, "context")], [_PrefixTerminalHostFocused, () => Terminal]], Body)
	Answers := []
	Hosts() {
		for Row in [[true, "wt.exe"], [true, "editor.exe"], [false, "wt.exe"]] {
			Host := Map("Valid", Row[1], "Exe", Row[2])
			Answers.Push(_HUI_With([[OutputHostResolve, (Title) => (Answers.Push("title " . Title), Host)], [_HSE_IsTerminalInputHost, (Exe) => Exe == "wt.exe"]], _PrefixTerminalHostFocused))
		}
	}
	_HWX_Scene([], Hosts)
	AssertExact("title 0|1|title 0|0|title 0|0", _HUI_Join(Answers))
}
Test("watcher shortcuts: Ctrl+F and Ctrl+L leave the field, a terminal aside (watcher-shortcuts)", _HMD_FocusChords)

_HMD_Wrapped() {
	Calls := [], Sent := true
	Send(Args*) {
		Calls.Push("send:" . _HUI_Join(Args))
		if (Sent == "broken")
			throw Error("no clipboard")
		return Sent
	}
	Body() {
		Pair := Map("left", "« ", "right", " »")
		AssertExact("1 hold:1 send:« mot »|{BackSpace} context:7|1|unset|gone hold:0", _PrefixTryWrapSelection("mot", Pair) . " " . _HWX_Take(Calls))
		Sent := false
		AssertExact("0 hold:1 send:« mot »|{BackSpace} hold:0", _PrefixTryWrapSelection("mot", Pair) . " " . _HWX_Take(Calls), "nothing was sent: the word stays")
		Sent := "broken"
		AssertExact("no clipboard hold:1 send:« mot »|{BackSpace} hold:0", _HWX_Failure(() => _PrefixTryWrapSelection("mot", Pair)) . " " . _HWX_Take(Calls))
	}
	_HWX_Scene([[SendInstant, Send], [PrefixWatcherSuppress, _HUI_Note(Calls, "hold")], [_PrefixInvalidateInputContext, _HUI_Note(Calls, "context")]], Body)
}
Test("watcher shortcuts: a symbol wraps the selection in one send (watcher-shortcuts)", _HMD_Wrapped)

_HMD_AfterExpansion() {
	Decide(Effect, Buffer := "c'est", Longest := 256) {
		Decision := _PrefixPostFireDecision(Effect, Buffer, Longest)
		return _HUI_Join([Decision.Reset, Decision.Buffer, Decision.Schedule])
	}
	Kept := { ClearAll: false, KnownBoundaryAfter: false }
	for Row in [[Kept, "0|c'est|1"], ["", "1||0"], [{ ClearAll: false }, "1||0"], [{ KnownBoundaryAfter: false }, "1||0"],
			[{ ClearAll: true, KnownBoundaryAfter: false }, "1||0"], [{ ClearAll: false, KnownBoundaryAfter: true }, "1||0"]]
		AssertExact(Row[2], Decide(Row[1]), "row " . A_Index)
	AssertExact("0|st|1", Decide(Kept, , 2), "only the end that fits"), AssertExact("1||0", Decide(Kept, ""))
	Calls := []
	Body() {
		global _PrefixBuffer, _PrefixContentGeneration
		AssertExact("1 retire:PostFire render: c'est", _PrefixCommitPostFireEffect(Kept) . " " . _HWX_Take(Calls) . " " . _PrefixBuffer, "the word goes on after its new text")
		AssertExact("0 reset:1 c'est", _PrefixCommitPostFireEffect("") . " " . _HWX_Take(Calls) . " " . _PrefixBuffer, "or a word starts")
	}
	_HWX_Scene([[_ResetPrefixBuffer, _HUI_Note(Calls, "reset")], [_PrefixRetireConsumedSuggestion, _HUI_Note(Calls, "retire")], [_PrefixScheduleRender, _HUI_Note(Calls, "render")]], Body,
		Map("HSE_Buffer", "c'est"))
}
Test("watcher shortcuts: the word continues after an expansion only when nothing ended it (watcher-shortcuts)", _HMD_AfterExpansion)
