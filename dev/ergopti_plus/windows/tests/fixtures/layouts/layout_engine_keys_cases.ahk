; tests/fixtures/layouts/layout_engine_keys_cases.ahk

; ==============================================================================
; MODULE: Layout Engine Key Cases
; DESCRIPTION:
; Remapped keys, their registration, dead keys and the AltGr rolls.
; ==============================================================================





; ============================
; ============================
; ======= 1/ KEY CASES =======
; ============================
; ============================

_LE_emit() {
	global _Claims, _SihoActive, _HookA, _HookB, _Held
	Critical("Off")
	_RemapEmit("{Blind}a", "a")
	Eq("{Blind}a", Join(_Sends, "text"), "the string is sent")
	Eq(true, _Sends[1].critical > 0, "the emit is serialized")
	Eq("a", Join(_Pushed), "the character is recorded")
	Eq("a", Logged("touch:"), "its timestamp too")
	Eq("RemapEmit:77", Logged("hot:"), "the emit is timed")
	Reset(), _Claims := true
	_RemapEmit("^x", "x")
	Eq("", Join(_Sends, "text"), "a claimed chord is not sent")
	Eq("", Join(_Pushed), "nor recorded")
	Eq("^x", Logged("claims:"), "the claim sees the send string")
	_Claims := false
	for Which in ["siho", "a", "b"] {
		Reset()
		_SihoActive := Which == "siho", _HookA := Which == "a" ? "armed" : "", _HookB := Which == "b" ? "armed" : ""
		Eq(false, _EmitReachedScreen(), "a suppressing hook swallows the emit: " . Which)
		_RemapEmit("b", "b")
		Eq("b", Join(_Sends, "text"), "still sent: " . Which)
		Eq("", Join(_Pushed), "not recorded: " . Which)
	}
	_SihoActive := false, _HookA := "", _HookB := ""
global _HookUnset
	Eq(true, _EmitReachedScreen(), "empty and unset hooks let the emit through")
}

_LE_held_and_chord() {
	global _Held, _ChordTaken
	Critical("Off")
	_RemapHeldEmit("SC010", "{Blind}a", "a")
	Eq("SC010:a", SubStr(Logged("hold:"), 1, 7), "the physical key and character are offered")
	Eq("{Blind}a", Join(_Sends, "text"), "a character the system cannot hold is emitted")
	Reset(), _Held := true
	_RemapHeldEmit("SC010", "{Blind}a", "a")
	Eq("", Join(_Sends, "text"), "a held key is not emitted a second time")
	Reset(), _ChordTaken := true
	_RemapChordEmit("^SC010", "^a", "a")
	Eq("^SC010", Logged("chord:"), "the variant identifies the slot")
	Eq("", Join(_Sends, "text"), "a keyboard slot replaces the layout chord")
	Reset(), _ChordTaken := false
	_RemapChordEmit("^SC010", "^a", "a")
	Eq("^a", Join(_Sends, "text"), "an unassigned chord types the layout's")
	Eq("a", Join(_Pushed), "and records its letter")
}

_LE_letters() {
	global _Letters, _Held
	_Letters["e_acute"] := "z"
	_RemapHeldLetterEmit("SC012", "e_acute", "w")
	Eq("{Blind}z", Join(_Sends, "text"), "the picked letter, read at the press")
	Eq("z", Join(_Pushed), "recorded letter")
	Reset()
	_RemapChordLetterEmit("^SC012", "^", "e_acute", "w")
	Eq("^z", Join(_Sends, "text"), "chord sends the picked letter")
	Eq("z", Join(_Pushed), "chord records it")
	Reset()
	_RemapLetterEmit("#", "e_acute", "w")
	Eq("#z", Join(_Sends, "text"), "win fallback sends the picked letter")
	Eq("z", Join(_Pushed), "win fallback records it")
	Reset(), _Letters.Delete("e_acute")
	_RemapHeldLetterEmit("SC012", "e_acute", "w")
	Eq("{Blind}w", Join(_Sends, "text"), "without a pick the layout letter")
}

_LE_Names() {
	Out := ""
	for Key in _Keys
		Out .= (A_Index > 1 ? " " : "") . Key.name . "@" . Key.options
	return Out
}
_LE_register_plain() {
	RemapKey("SC010", "q")
	Eq("*SC010@I2 ^SC010@I2 ^+SC010@I2 !SC010@I3 !+SC010@I3", _LE_Names(), "plain key variants and levels")
	Eq("SC010", RemappedList["q"], "the list maps the character to its key")
	Eq("", Logged("record:"), "no shortcut record for a plain key")
	_Keys[1].callback.Call()
	Eq("{Blind}q", Join(_Sends, "text"), "plain press")
	Expected := ["^q", "^+q", "!q", "!+q"]
	Variants := "^SC010|^+SC010|!SC010|!+SC010"
	for Index, Text in Expected {
		Reset()
		_Keys[Index + 1].callback.Call()
		Eq(Text, Join(_Sends, "text"), "chord send " . Index)
		Eq("q", Join(_Pushed), "chord character " . Index)
		Eq(StrSplit(Variants, "|")[Index], Logged("chord:"), "chord variant " . Index)
	}
	Eq(1, _Fallbacks.Length, "one Win fallback")
	Eq("SC010", _Fallbacks[1].sc, "on the same key")
	Reset()
	_Fallbacks[1].callback.Call()
	Eq("#q", Join(_Sends, "text"), "Win chord")
	Eq("q", Join(_Pushed), "Win chord character")
}

_LE_register_alternative() {
	RemapKey("SC011", "c", "é")
	Eq("*SC011@I2 SC011@I2 ^SC011@I2 ^+SC011@I2 !SC011@I3 !+SC011@I3", _LE_Names(), "the alternative adds a bare variant")
	_Keys[2].callback.Call()
	Eq("{Text}é", Join(_Sends, "text"), "the bare press types the alternative as text")
	Eq("é", Join(_Pushed), "and records it")
	Reset()
	_Keys[1].callback.Call()
	Eq("{Blind}c", Join(_Sends, "text"), "the modified press keeps the character")
}

_LE_register_feature() {
	global _Letters
	RemapKey("SC012", "x", "è", "e_acute")
	Eq("e_acute,SC012,x,w", Logged("record:"), "the record holds the layout letter as fallback")
	_Letters["e_acute"] := "k"
	Reset()
	_Keys[1].callback.Call()
	Eq("{Blind}k", Join(_Sends, "text"), "the wildcard variant reads the pick")
	Reset()
	_Keys[3].callback.Call()
	Eq("^k", Join(_Sends, "text"), "so does the Ctrl chord")
	Eq("^SC012", Logged("chord:"), "under its variant")
	Reset()
	_Fallbacks[1].callback.Call()
	Eq("#k", Join(_Sends, "text"), "and the Win fallback")
	_Letters.Delete("e_acute")
	Reset()
	_Keys[1].callback.Call()
	Eq("{Blind}w", Join(_Sends, "text"), "unpicked: the layout's letter, not the registered one")
}

_LE_register_lock_and_injected() {
	global _Mine := []
	Mine := (Name, Callback, Options) => _Mine.Push(Name)
	RemapKey("SC026", "l", , , Mine)
	Eq(0, _Keys.Length, "the injected registrar owns every variant")
	Eq("*SC026|^SC026|^+SC026|!SC026|!+SC026", Join(_Mine), "registrar names")
	_Fallbacks[1].callback.Call()
	Eq("dll:LockWorkStation", "dll:" . Logged("dll:"), "Win+L locks the workstation")
	Eq("", Join(_Sends, "text"), "and types nothing")
	Eq("", Join(_Pushed), "nor records l")
	Eq("0,1", Logged("reset:"), "the feed reset counts as physical")
}

_LE_lock_prefix() {
	global _Resets
	Critical("Off")
	_LockWorkstationEmit()
	Eq("LockWorkStation", Logged("dll:"), "locks")
	Eq("0,1", Logged("reset:"), "resets the feed")
	Eq("prefix", Logged("buffer:"), "clears the prefix buffer too")
	Eq(true, A_IsCritical > 0, "serialized with the remaps")
}

_LE_criterion() {
	global _Admit
	First := _RemapWinCriterion("SC010"), Again := _RemapWinCriterion("SC010"), Other := _RemapWinCriterion("SC011")
	Eq(true, First == Again, "one identity per scan")
	Eq(false, First == Other, "distinct between scans")
	Eq(true, First.Call(), "on and row emulated")
	Eq("SC010:#SC010", Logged("row:"), "asks the row with the Win chord")
	_Admit["passthrough"] := true
	Eq(false, First.Call(), "a passed-through row stands down")
	_Admit["passthrough"] := false, _Admit["on"] := false
	Eq(false, First.Call(), "emulation off stands down")
}

_LE_record_observed() {
	UpdateLastSentCharacter(".")
	Eq(".", Join(_Pushed), "pushed")
	Eq(".", Logged("touch:"), "stamped")
	Eq(".", Logged("observed:"), "CapsWord sees every emitted character")
}

_LE_caps_condition() {
	global _Caps, LayerEnabled
	for Row in [[false, false, false], [true, false, true], [true, true, false], [false, true, false]] {
		_Caps := Row[1], LayerEnabled := Row[2]
		Eq(Row[3], !!GetCapsLockCondition(), "caps " . Row[1] . " layer " . Row[2])
	}
}

_LE_Dead(Capture, Mapping := Map("a", "ä", " ", "¨")) {
	global _Capture := Capture
	Reset()
	DeadKey(Mapping)
}
_LE_Text(Text) => { Kind: "text", Text: Text, Reason: "" }

_LE_dead_compose() {
	global _Hook, InDeadKeySequence
	Critical("On")
	_LE_Dead(_LE_Text("a"))
	Eq("ä", Join(_News, "text"), "a mapped key composes")
	Eq(0, _Hook.waited, "the wait is not held under Critical")
	Eq(true, _News[1].critical > 0, "the result serializes as the caller asked")
	Eq(true, A_IsCritical > 0, "the caller's Critical is restored")
	Eq(false, InDeadKeySequence, "the sequence flag clears")
	Eq("dead-key:1", Logged("start:"), "exclusive owner")
	Eq("900", Logged("stop:"), "the same owner is stopped")
	Eq("L2 E C T2", _Hook.args[1], "two units, case sensitive, two second expiry")
	Keys := "{F1}{F2}{F3}{F4}{F5}{F6}{F7}{F8}{F9}{F10}{F11}{F12}{Left}{Right}{Up}{Down}{Home}{End}{PgUp}{PgDn}{Insert}{Numlock}{PrintScreen}{Pause}{Enter}{BackSpace}{Delete}"
	Eq("{SCALAR}" . Keys, _Hook.args[2], "end keys")
	Eq(Keys, _Hook.keyopts[1][1], "named keys")
	Eq("S", _Hook.keyopts[1][2], "are suppressed")
	_LE_Dead(_LE_Text("q"))
	Eq("¨|q", Join(_News, "text"), "an unmapped key follows the dead key's own character")
	_LE_Dead(_LE_Text("q"), Map("a", "ä"))
	Eq("q", Join(_News, "text"), "without a space entry only the key")
}

_LE_dead_discard() {
	global _Settled, _SihoStarts, InDeadKeySequence, _WaitAction
	_LE_Dead({ Kind: "invalid", Text: "", Reason: "surrogate" })
	Eq("", Join(_News, "text"), "an invalid capture types nothing")
	Eq("Discarded invalid scalar capture (surrogate).", Logged("warn:"), "and says why")
	_LE_Dead({ Kind: "timeout", Text: "", Reason: "" })
	Eq("", Join(_News, "text"), "an expiry types nothing")
	Eq("", Logged("warn:"), "silently")
	_Settled := false
	_LE_Dead(_LE_Text("a"))
	Eq("", Join(_News, "text"), "an unsettled stop emits nothing")
	_Settled := true, _SihoStarts := false
	_LE_Dead(_LE_Text("a"))
	Eq("", Join(_News, "text"), "a refused owner emits nothing")
	Eq("", Logged("stop:"), "and is not stopped")
	Eq(false, InDeadKeySequence, "the flag clears after a refusal")
	_SihoStarts := true
	_WaitAction := (*) => Suspend(true)
	_LE_Dead(_LE_Text("a"))
	Eq("", Join(_News, "text"), "a pause during the wait emits nothing")
	_WaitAction := 0
	Eq(false, InDeadKeySequence, "flag cleared")
	_LE_Dead(_LE_Text("a"))
	Eq("", Logged("start:"), "a paused driver arms no hook")
	Suspend(false)
}

_LE_dead_control() {
	global _WaitAction
	Capture := { Kind: "control", Text: "", Name: "Backspace", Reason: "" }
	_LE_Dead(Capture)
	Eq("¨||{Backspace}", Join(_News, "text"), "base character, the empty text, then the key replayed")
	Eq(false, _News[3].args[1], "replayed without the first option")
	Eq(false, _News[3].args[2], "nor the second")
	_WaitAction := (Hook) => Hook.EndMods := "<#<^<+<!"
	_LE_Dead(Capture)
	Eq("^!+#{Backspace}", _News[3].text, "held modifiers are replayed with it")
	_WaitAction := (Hook) => Hook.EndMods := "<^"
	_LE_Dead(Capture)
	Eq("^{Backspace}", _News[3].text, "only the held ones")
}

_LE_dead_reentry() {
	global _WaitAction, InDeadKeySequence, _Capture
	_WaitAction := (*) => (Note("inner-before:" . InDeadKeySequence), DeadKey(Map()))
	_LE_Dead(_LE_Text("a"))
	Eq("1", Logged("inner-before:"), "the sequence is flagged during the wait")
	Eq("dead-key:1", Logged("start:"), "a nested dead key arms nothing")
	Eq("ä", Join(_News, "text"), "the outer one completes")
	InDeadKeySequence := true
	_WaitAction := 0
	_LE_Dead(_LE_Text("a"))
	Eq("", Logged("start:"), "busy: no new hook")
	Eq(true, InDeadKeySequence, "and the owner's flag is left alone")
}

_LE_dead_dispatch() {
	global InDeadKeySequence, _Capture := _LE_Text("a")
	Critical("Off")
	InDeadKeySequence := true
	_DeadKeyDispatch("^", Map("a", "â"))
	Eq("^", Join(_News, "text"), "a chained dead key types its bare character")
	Eq(true, _News[1].critical > 0, "serialized")
	Eq(0, A_IsCritical, "the caller level is restored")
	Eq("", Logged("start:"), "without a new hook")
	Reset(), InDeadKeySequence := false
	_DeadKeyDispatch("^", Map("a", "â"))
	Eq("â", Join(_News, "text"), "otherwise it starts the composition")
}

_LE_roll_equal() {
	global _Last, _Delay, _Plus, _Shift, Features
	Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED] := false
	for Row in [["<", 499, false, "="], [">", 0, true, "="], ["<", 500, false, "œ"], ["a", 0, false, "œ"],
			["<", 500, true, "%"], ["a", 0, true, "%"], ["<", "", false, "œ"]] {
		_Last := Row[1], _Plus := Row[3]
		Reset()
		AddRollEqual(Row[2])
		Eq(Row[4], Join(_News, "text"), "after " . Row[1] . " at '" . Row[2] . "' ms plus " . Row[3])
	}
	_Shift := true
	for Row in [[true, " %"], [false, "Œ"]] {
		_Plus := Row[1]
		Reset()
		_RollChevronEqualEmit()
		Eq(Row[2], Join(_News, "text"), "shifted, plus " . Row[1])
	}
	; The session's first hotkey has no prior one to be recent.
	_Shift := false, _Plus := false, _Last := "<", _Delay := 0.5
	Reset()
	_RollChevronEqualEmit()
	Eq("œ", Join(_News, "text"), "the first hotkey after a chevron types the unshifted key")
}

_LE_roll_hashtag() {
	global _Last, _Delay, _Shift, Features, _Debug
	Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED] := false
	Rolls := Features["hotstrings"]["rolls"]
	for Row in [["(", 499, '"'], ["[", 0, '"'], ["(", 500, "#"], ["a", 0, "#"], ["", 0, "#"], ["(", "", "#"]] {
		_Last := Row[1]
		Reset()
		HashtagOrQuote(Row[2])
		Eq(Row[3], Join(_News, "text"), "after '" . Row[1] . "' at '" . Row[2] . "'")
	}
	for Row in [["(", "paren_quote"], ["[", "bracket_quote"]] {
		_Last := Row[1], Rolls[Row[2]]["enabled"] := false
		Reset()
		HashtagOrQuote(0)
		Eq("#", Join(_News, "text"), Row[2] . " disabled")
		Rolls[Row[2]]["enabled"] := true
		Saved := Rolls.Delete(Row[2])
		Reset()
		HashtagOrQuote(0)
		Eq("#", Join(_News, "text"), Row[2] . " absent")
		Rolls[Row[2]] := Saved
	}
	_Shift := true, _Last := "("
	Reset()
	_RollHashtagQuoteEmit()
	Eq("%", Join(_News, "text"), "shifted types percent")
	_Shift := false
	Reset()
	_RollHashtagQuoteEmit()
	Eq("#", Join(_News, "text"), "the first hotkey after a bracket types the unshifted key")
	Eq("", Logged("debug:"), "no debug line when disabled")
	_Debug := true
	Reset()
	HashtagOrQuote(12)
	Eq(true, InStr(Logged("debug:"), "12 ms after the prior hotkey") > 0
		&& InStr(Logged("debug:"), "section 'paren_quote'") > 0, "debug evidence")
	Eq(0, InStr(Logged("debug:"), "'('"), "the typed character stays out of the log")
}

_LE_roll_handlers() {
	global _Shift := true, _Plus := false
	Critical("Off")
	_RollChevronEqualHandler()
	Eq("Œ", Join(_News, "text"), "SC012 handler")
	Eq(true, _News[1].critical > 0, "serialized")
	Eq(true, Logged("layer-emit:") > 0, "the layer emit runs under Critical")
	Eq(0, A_IsCritical, "restored")
	Reset()
	_RollHashtagQuoteHandler()
	Eq("%", Join(_News, "text"), "SC017 handler")
	Eq(true, Logged("layer-emit:") > 0, "under Critical")
	Eq(0, A_IsCritical, "restored")
	Reset()
	_RollEmitCritical("=")
	Eq(true, _News[1].critical > 0, "roll emit serialized")
	Eq(0, A_IsCritical, "and restored")
}

_LE_roll_register() {
	global _Admit, Features, _HotIfNow
	_RegisterRollsAltGrHotkeys()
	Eq("SC138 & SC012@I2 SC138 & SC017@I2", _LE_Names(), "both rolls")
	Eq(true, _Keys[1].callback == _RollChevronEqualHandler, "SC012 handler")
	Eq(true, _Keys[2].callback == _RollHashtagQuoteHandler, "SC017 handler")
	Eq(0, _HotIfNow, "the context is reset afterwards")
	Rolls := Features["hotstrings"]["rolls"]
	for Index, Name in ["chevron_equal", "hashtag_quote"] {
		Criterion := _Keys[Index].criterion
		Reset()
		Eq(true, !!Criterion.Call("the name"), Name . " live")
		Eq("the name", Logged("emulated:"), "the row check receives the hotkey name")
		Rolls[Name]["enabled"] := false
		Eq(false, !!Criterion.Call("n"), Name . " disabled")
		Eq(true, !!_Keys[3 - Index].criterion.Call("n"), "the other roll is independent")
		Rolls[Name]["enabled"] := true
		for Gate in ["altgr", "row"] {
			_Admit[Gate] := false
			Eq(false, !!Criterion.Call("n"), Name . " needs " . Gate)
			_Admit[Gate] := true
		}
		Features["layout"]["ergopti_alt_gr"] := false
		Eq(false, !!Criterion.Call("n"), Name . " needs the AltGr layer")
		Features["layout"]["ergopti_alt_gr"] := true
	}
}
