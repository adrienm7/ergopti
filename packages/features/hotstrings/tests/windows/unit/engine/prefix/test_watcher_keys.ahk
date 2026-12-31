; tests/unit/hotstrings/engine/prefix/test_watcher_keys.ahk

; ==============================================================================
; MODULE: What One Key Going Down Does
; DESCRIPTION:
; Arrows, Enter, Tab, Escape, Backspace and shortcuts change the word without
; typing anything. Each scenario presses one key and reads what it did, then the
; Enter and Tab keys that complete a hotstring before the application sees them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Any key down =======
; ===============================
; ===============================

/**
 * Presses VK and says what it did.
 * @param {Integer} VK
 * @param {Object} Given What the keyboard and the settings answer.
 * @param {Map} State Global name to its value.
 * @returns {String} The steps after the common ones, which are checked here.
 */
_HKD_Press(VK, Given := {}, State := Map()) {
	Key := { Shortcut: false, Chord: false, Deletes: false, Terminal: false, Applies: true, Arrow: true, Undo: false, Tab: false, Shift: "", Debug: false, Breaks: "" }
	for Name, Value in Given.OwnProps()
		Key.DefineProp(Name, { Value: Value })
	Calls := []
	Step(Name, Result := "") => (Values*) => (Calls.Push(Name . ":" . _HUI_Join(Values)), Key.Breaks == Name ? _HWX_Break() : 0, Result)
	Defaults := Map("HSE_Buffer", "un ct", "_PrefixModifierIsDown", (Name) => Name == Key.Shift)
	for Name, Value in State
		Defaults[Name] := Value
	Claim := 0
	Body() {
		global _PrefixEndKeyClaim
		_OnPrefixKeyDown(0, VK, 30)
		Claim := _PrefixEndKeyClaim
	}
	_HWX_Scene([[KS_RecordPhysicalKeyDown, Step("record")], [UserHotstringsObserveInput, Step("observe")], [LLM_Bridge_OnKeyActivity, Step("activity")],
		[DictionaryLayer_ClaimTabKeyDown, Step("completion", Key.Tab)], [_PrefixTakeUndoOnKeyDown, Step("undo", Key.Undo)], [HotstringReminder_OnKeyDown, Step("reminder")],
		[_PrefixApplyIdleReset, (Tick) => Calls.Push("idle:" . (Tick is Integer))], [KS_IsDown, (Name) => (Calls.Push("down:" . Name), Name == "SC138" ? 2 : Name == "RAlt" ? 1 : 0)],
		[_PrefixAltGrMasksCtrl, Step("altgr", 5)], [_PrefixHandleCtrlContextChord, Step("chord", Key.Chord)], [_PrefixShortcutModifierHeld, () => Key.Shortcut],
		[_PrefixWordDeleteChordHeld, () => Key.Deletes], [_PrefixRevokeIncompleteFragments, Step("revoke")], [_PrefixInvalidateInputContext, Step("context")],
		[LLM_Bridge_OnUnknownEdit, Step("unknown")], [_PrefixTerminalHostFocused, () => Key.Terminal], [HS_ShortcutWordResetKey, () => "its setting"],
		[HS_ApplyEventWordReset, Step("apply", Key.Applies)], [_PrefixFeedBackspace, Step("backspace")], [LLM_Bridge_FeedKeyDownIfActive, Step("feed")],
		[_ResetPrefixBuffer, Step("word")], [TypographyLayer_Hold, Step("hold")], [HSE_WordResetFlagCurrent, Step("flag", Key.Arrow)],
		[HotstringReminder_CaretMoved, Step("caret")], [TypographyLayer_Forget, Step("forget")], [LoggerIsDebugEnabled, () => Key.Debug], [LoggerDebug, _HWX_Log(Calls, "debug")], [LoggerError, _HWX_Log(Calls, "error")]], Body, Defaults)
	Text := _HUI_Join(Calls, " "), Common := "record:" . VK . "|30|prefix observe: activity:" . VK
	AssertTrue(InStr(Text, Common) == 1, "a key is recorded and stops the prediction first: " . Text)
	Rest := StrReplace(SubStr(Text, StrLen(Common) + 2), "undo:" . VK . " reminder:" . VK . " idle:1", "usual")
	return Rest . (Claim ? " claimed " . Claim : "")
}

_HKD_Letters() {
	AssertExact("usual", _HKD_Press(0x41), "a letter is left to its character")
	AssertExact("undo:8", _HKD_Press(0x08, { Undo: true }), "Backspace right after an expansion undoes it")
	AssertExact("", _HKD_Press(0x0D, {}, Map("_PrefixEndKeyClaim", 0x0D)), "Enter belongs to the expansion it completed, once")
	AssertExact("usual claimed 13", _HKD_Press(0x41, {}, Map("_PrefixEndKeyClaim", 0x0D)))
	AssertExact("completion:", _HKD_Press(0x09, { Tab: true }), "Tab takes the completion on screen")
	AssertExact("completion: usual revoke: context:0|1|0|elsewhere feed:9|1", _HKD_Press(0x09), "else it leaves the field")
	AssertExact("error:PrefixWatcher|65|broken usual", _HKD_Press(0x41, { Breaks: "activity" }), "a prediction that fails stops nothing")
	AssertExact("undo:65 reminder:65 error:PrefixWatcher|65|broken", _HKD_Press(0x41, { Breaks: "reminder" }), "an error is logged")
	Suspend(true)
	try {
		Calls := []
		_HWX_Scene([[KS_RecordPhysicalKeyDown, _HUI_Note(Calls, "record")], [UserHotstringsObserveInput, _HUI_Note(Calls, "observe")],
			[LLM_Bridge_OnKeyActivity, _HUI_Note(Calls, "activity")], [_PrefixTakeUndoOnKeyDown, _HUI_Note(Calls, "undo", true)]], () => _OnPrefixKeyDown(0, 65, 30))
	} finally Suspend(false)
	AssertExact("record:65|30|prefix observe:", _HUI_Join(Calls, " "), "a paused driver does nothing with it")
}
Test("watcher key: a letter changes nothing by itself (watcher-key)", _HKD_Letters)

; Presses VK while the guard holds the script, and says whether the prediction still does.
_HKD_Held(VK) {
	Held := []
	Body() {
		Critical("On")
		try _OnPrefixKeyDown(0, VK, 30)
		finally Critical("Off")
	}
	_HWX_Scene([[KS_RecordPhysicalKeyDown, (*) => 0], [_PrefixShortcutModifierHeld, () => false], [_PrefixInvalidateInputContext, (*) => 0],
		[_PrefixFeedBackspace, () => 0], [HSE_WordResetFlagCurrent, (*) => true], [_PrefixTerminalHostFocused, () => false],
		[LLM_Bridge_OnKeyActivity, (*) => 0], [DictionaryLayer_ClaimTabKeyDown, () => false], [_PrefixModifierIsDown, (*) => false],
		[LLM_Bridge_FeedKeyDownIfActive, (*) => Held.Push(A_IsCritical ? "held" : "free")]], Body)
	return _HUI_Join(Held)
}

_HKD_Yields() {
	AssertExact("free", _HKD_Held(0x09), "a prediction Tab inserts needs its own timers")
	for VK in [0x08, 0x0D, 0x25]
		AssertExact("held", _HKD_Held(VK), "the next key waits for key " . VK)
}
Test("watcher key: Tab gives the script back before a prediction is inserted (watcher-key)", _HKD_Yields)

_HKD_Moves() {
	for VK in [0x25, 0x26, 0x27, 0x28] {
		Moved := "usual revoke: flag:arrow_resets_word context:7|1|0|unsure feed:" . VK . "|1"
		AssertExact(Moved, _HKD_Press(VK), "an arrow leaves the word")
		AssertExact(Moved, _HKD_Press(VK, { Shortcut: true }), "with Ctrl or Alt too")
		AssertExact("usual revoke: flag:arrow_resets_word caret: forget: feed:" . VK . "|1", _HKD_Press(VK, { Arrow: false }), "unless its setting is off")
	}
	AssertExact("usual revoke: flag:arrow_resets_word caret: forget: debug:PrefixWatcher feed:37|1", _HKD_Press(0x25, { Arrow: false, Debug: true }))
	for Row in [[0x24, "context:7|1|0|unsure"], [0x23, "context:7|1|0|unsure"], [0x1B, "context:0|1|0|unsure"], [0x2D, "context:7|0|0|unsure"], [0x2E, "context:7|0|0|unsure"]]
		AssertExact("usual revoke: " . Row[2] . " feed:" . Row[1] . "|1", _HKD_Press(Row[1]), "key " . Row[1])
	AssertExact("usual revoke: word:", _HKD_Press(0x20), "a space only starts a word: its character comes next")
	AssertExact("usual backspace: feed:8|1", _HKD_Press(0x08)), AssertExact("usual", _HKD_Press(0x29)), AssertExact("usual", _HKD_Press(0x10, { Shortcut: true }), "a modifier alone")
}
Test("watcher key: what moves the caret leaves the word, as its setting says (watcher-key)", _HKD_Moves)

_HKD_Enter() {
	AssertExact("usual revoke: hold:un ct context:0|1|0|new_line feed:13|1", _HKD_Press(0x0D), "Enter starts a line of the same text")
	AssertExact("usual revoke: hold:un ct context:0|1|1|elsewhere feed:13|1", _HKD_Press(0x0D, { Terminal: true }), "a terminal sends its line")
	for Shift in ["LShift", "RShift"]
		AssertExact("usual revoke: hold:un ct context:0|1|0|new_line feed:13|1", _HKD_Press(0x0D, { Terminal: true, Shift: Shift }), "not with Shift")
	AssertExact("usual revoke: context:0|1|0|new_line feed:13|1", _HKD_Press(0x0D, {}, Map("HSE_PrivateAncestry", "secret")), "a private text is not handed on")
	AssertExact("usual revoke: context:0|1|0|unsure feed:27|1", _HKD_Press(0x1B, { Terminal: true }), "Escape sends nothing")
}
Test("watcher key: Enter starts a line, or sends it in a terminal (watcher-key)", _HKD_Enter)

_HKD_Shortcuts() {
	AssertExact("usual revoke: apply:its setting|Shortcut|0 unknown:Shortcut", _HKD_Press(0x56, { Shortcut: true }), "a shortcut may leave the word")
	AssertExact("usual revoke: apply:its setting|Shortcut|0", _HKD_Press(0x56, { Shortcut: true, Applies: false }), "or keep it")
	AssertExact("usual revoke: apply:its setting|Shortcut|1 unknown:Shortcut", _HKD_Press(0x41, { Shortcut: true, Deletes: true }), "Ctrl+A selects the whole text")
	for Given in [{ Shortcut: true }, { Shortcut: true, Deletes: true, Terminal: true }]
		AssertExact("usual revoke: apply:its setting|Shortcut|0 unknown:Shortcut", _HKD_Press(0x41, Given), "Alt+A does not, nor does a terminal")
	AssertExact("usual revoke: apply:its setting|Shortcut|0 unknown:Shortcut", _HKD_Press(0x42, { Shortcut: true, Deletes: true }))
	AssertExact("usual revoke: context:7|1|unset|word_deleted unknown:Modified Backspace", _HKD_Press(0x08, { Shortcut: true, Deletes: true }), "Ctrl+Backspace deletes a word")
	AssertExact("usual revoke: context:7|0|unset|gone unknown:Modified Backspace", _HKD_Press(0x08, { Shortcut: true }), "Alt+Backspace something else")
	for VK in [0x2D, 0x2E]
		AssertExact("usual revoke: context:7|0|0|unsure feed:" . VK . "|1", _HKD_Press(VK, { Shortcut: true }), "Insert and Delete keep their own rule")
	for VK in [0x24, 0x29, 0x2F]
		AssertExact("usual revoke: apply:its setting|Shortcut|0 unknown:Shortcut", _HKD_Press(VK, { Shortcut: true }), "key " . VK)
	Asked := "usual down:Control down:RAlt down:SC138 altgr:1|2 chord:"
	AssertExact(Asked . "70|0|5", _HKD_Press(0x46, { Chord: true }), "Ctrl+F leaves the field"), AssertExact(Asked . "76|0|5", _HKD_Press(0x4C), "L alone is a letter")
}
Test("watcher key: a shortcut leaves the word as its setting says (watcher-key)", _HKD_Shortcuts)





; ============================================
; ============================================
; ======= 2/ Enter and Tab as end keys =======
; ============================================
; ============================================

_HKD_Completes() {
	Calls := [], World := {}
	Ask(Given := {}, Char := "`n") {
		World := { Gate: true, Game: true, Recording: false, Decision: { EndChar: Char }, Withheld: false, Valid: true, Paste: false, Shown: "" }
		for Name, Value in Given.OwnProps()
			World.DefineProp(Name, { Value: Value })
		return HotstringEndKeyCompletes(Char) . " " . _HWX_Take(Calls)
	}
	Body() {
		global HSE_Buffer
		AssertExact("0 ", Ask(), "no word"), HSE_Buffer := "ct"
		AssertExact("1 decide:ct|`n", Ask()), AssertExact("1 decide:ct|`t", Ask({}, "`t"), "the key fires the hotstring")
		AssertExact("0 decide:ct|`t", Ask({ Shown: "a prediction" }, "`t"), "Tab takes the prediction instead"), AssertExact("1 decide:ct|`n", Ask({ Shown: "a prediction" }), "Enter does not")
		for Row in [[{ Gate: false }, ""], [{ Game: false }, ""], [{ Recording: true }, ""], [{ Decision: "" }, "decide:ct|`n"], [{ Decision: { EndChar: "" } }, "decide:ct|`n"],
				[{ Withheld: true }, "decide:ct|`n"], [{ Valid: false }, "decide:ct|`n"], [{ Paste: true }, "decide:ct|`n"]]
			AssertExact("0 " . Row[2], Ask(Row[1]), "the key stays the application's, row " . A_Index)
		Suspend(true)
		AssertExact("0 ", Ask())
	}
	_HWX_Scene([[IsCategoryGated, (Category) => Category == "Hotstrings" && World.Gate], [GameChatMode_HotstringsOn, () => World.Game], [RecordingFieldHeld, () => World.Recording],
		[HSE_PreviewNextDecision, (Args*) => (Calls.Push("decide:" . _HUI_Join(Args)), World.Decision)], [HSE_ExpansionWithheld, () => World.Withheld],
		[OutputHostResolve, (Title) => (AssertTrue(Title == _HSE_OutputHostNeedsTitle), Map("Valid", World.Valid))], [OutputHostTakesTextByPaste, (Host) => World.Paste],
		[LLM_Tooltip_GetText, () => World.Shown]], Body)
}
Test("watcher key: Enter and Tab complete a hotstring only where it can be sent (watcher-end-key)", _HKD_Completes)

_HKD_Claims() {
	Completes := 1
	Body() {
		global _PrefixEndKeyClaim, _PrefixEndKeyProbe
		AssertExact("1|13", _PrefixClaimEndKey(0x0D, "`n") . "|" . _PrefixEndKeyClaim, "the key is the expansion's")
		Completes := 0
		AssertExact("0|0", _PrefixClaimEndKey(0x0D, "`n") . "|" . _PrefixEndKeyClaim)
		_PrefixEndKeyProbe := (VK, Char) => VK . Char
		AssertExact("9x", HotstringEndKeyClaim(9, "x"))
		_HWX_Set("_PrefixEndKeyProbe")
		AssertExact(0, HotstringEndKeyClaim(9, "x"), "nothing is taken before the driver is ready")
	}
	_HWX_Scene([[HotstringEndKeyCompletes, (Char) => Char == "`n" && Completes]], Body)
}
Test("watcher key: an end key belongs to the hotstring it completes (watcher-end-key)", _HKD_Claims)

_HKD_ClaimsSendChord() {
	Asked := "", Corrects := true
	Body() {
		global _PrefixEndKeyClaim, _PrefixSendChordProbe
		_PrefixEndKeyClaim := 0, _PrefixSendChordProbe := _PrefixClaimSendChord
		AssertExact("1|13", HotstringSendChordClaim() . "|" . _PrefixEndKeyClaim, "the press waits for the correction")
		AssertExact("`n", Asked, "the shortcut ends the word as Enter does")
		_PrefixEndKeyClaim := 0, Corrects := false
		AssertExact("0|0", HotstringSendChordClaim() . "|" . _PrefixEndKeyClaim, "nothing to correct")
		Corrects := true
		_HWX_Set("_PrefixSendChordProbe")
		AssertExact("0|0", HotstringSendChordClaim() . "|" . _PrefixEndKeyClaim, "nothing is taken before the driver is ready")
	}
	_HWX_Scene([[DictionaryLayer_HoldsEndKey, (Char) => (Asked := Char, Corrects)]], Body)
}
Test("watcher key: a shortcut that sends waits for the correction of the last word (watcher-end-key)", _HKD_ClaimsSendChord)

_HKD_Sends() {
	Calls := [], World := {}
	Send(This, Spec, EndChar, &Effect, Args*) {
		Calls.Push("send:" . Spec.Trigger . "|" . EndChar . "|" . _HUI_Join(Args) . "|" . (A_IsCritical > 0))
		if World.Effect
			Effect := World.Effect
		return World.Fired
	}
	Ask(Given := {}, Args*) {
		global _PrefixPrivateResidue
		World := { Completes: true, Field: true, Fired: 1, Effect: "effect", Match: { Trigger: "ct", Replacement: "c'est", Category: "rolls", Section: "near" } }
		for Name, Value in Given.OwnProps()
			World.DefineProp(Name, { Value: Value })
		_PrefixPrivateResidue := false
		Answer := HotstringCompleteEndKey("`n", Args*)
		return Answer . " " . _HWX_Take(Calls) . (_PrefixPrivateResidue ? " private" : "")
	}
	Body() {
		HSE_DispatchMatch.DefineProp("Call", { Call: Send })
		try {
			Start := "cancel: feed:`n|1", Sent := Start . " span:hotstring.expand send:ct|x|0|unset|0|0|1 done:hotstring.expand|77|verdict 1"
			AssertExact("1 " . Sent . " after:effect journal:ct|c'est|endchar|rolls|near|0", Ask(), "the hotstring is sent, then the key")
			AssertExact("1 " . StrReplace(Sent, "unset|0|", "unset|55|") . " after:0 journal:ct|c'est|endchar|||1 private", Ask({ Effect: 0, Match: { Trigger: "ct", Replacement: "c'est", IsPrivate: true } }, 55))
			AssertExact("1 " . Sent . " after:effect journal:ct|c'est|endchar|||0", Ask({ Match: { Trigger: "ct", Replacement: "c'est", IsPrivate: false } }))
			AssertExact("1 " . Sent . " after:effect journal:ab|Zc|endchar|repeat_key||0", Ask({ Match: { Trigger: "ct", Waited: { Trigger: "ab" }, Replacement: "Zc", Category: "rolls", IsRepeat: true } }), "a hotstring that waited is logged by its own trigger")
			AssertExact("0 ", Ask({ Completes: false })), AssertExact("0 ", Ask({ Field: false }), "another field")
			AssertExact("0 " . Start, Ask({ Match: "" }), "no hotstring after all")
			AssertExact("0 " . StrReplace(Sent, "verdict 1", "verdict 0"), Ask({ Fired: 0 }), "refused: the key goes on")
			AssertExact("1 " . StrReplace(Sent, "verdict 1", "verdict map"), Ask({ Fired: Map("Pending", 1) }), "sent later")
			AssertExact("1 " . StrReplace(Sent, "verdict 1", "verdict map") . " after:effect journal:ct|c'est|endchar|rolls|near|0", Ask({ Fired: Map() }))
		} finally HSE_DispatchMatch.DeleteProp("Call")
	}
	_HWX_Scene([[HotstringEndKeyCompletes, (Char) => Char == "`n" && World.Completes], [_PrefixEnsureInputContext, () => World.Field], [_PrefixCancelRender, _HUI_Note(Calls, "cancel")],
		[HSE_FeedChar, (Args*) => (Calls.Push("feed:" . _HUI_Join(Args)), World.Match)], [HotPath_SpanTrace, _HUI_Note(Calls, "span", 77)], [HotPath_SpanDone, _HUI_Note(Calls, "done")],
		[HotstringDispatchOutcome, (Fired) => "verdict " . (IsObject(Fired) ? "map" : Fired)], [_PrefixCommitPostFireEffect, _HUI_Note(Calls, "after")],
		[_HSE_QueueFireLog, _HUI_Note(Calls, "journal")]], Body, Map("HSE_LastEndChar", "x"))
}
Test("watcher key: the end key is sent after the hotstring it completes (watcher-end-key)", _HKD_Sends)

_HKD_CorrectsBefore() {
	Calls := [], World := {}
	Send(This, Spec, EndChar, &Effect, Args*) {
		global HSE_Undoable
		Calls.Push("send:" . Spec.Trigger . "|" . EndChar), Effect := "effect"
		if World.Fired
			HSE_Undoable := { Trigger: Spec.Trigger, Restored: "" }
		return World.Fired
	}
	Ask(Char, Typed, Given := {}) {
		global HSE_Undoable, HSE_LastEndChar
		World := { Holds: true, Field: true, Fired: 1, Spec: { Trigger: "sius" } }
		for Name, Value in Given.OwnProps()
			World.DefineProp(Name, { Value: Value })
		HSE_Undoable := "", HSE_LastEndChar := "x"
		Answer := _PrefixCorrectBeforeKey(Char, Typed)
		return Answer . " " . _HWX_Take(Calls) . " end=" . HSE_LastEndChar
			. " back=" . (IsObject(HSE_Undoable) ? HSE_Undoable.Restored : "none")
	}
	Body() {
		HSE_DispatchMatch.DefineProp("Call", { Call: Send })
		try {
			Sent := "1 cancel: feed:`n|1 send:sius|`n", Kept := " journal:0 after:effect"
			AssertExact(Sent . Kept . " end=`n back=sius", Ask("`n", "`n"), "Backspace gives the word back, never Enter again")
			AssertExact("1 cancel: feed:`t|1 send:sius|`t" . Kept . " leaves:0|1|0|elsewhere end=`t back=none", Ask("`t", "`t"), "Tab leaves the field")
			AssertExact("1 cancel: send:sius|" . Kept . " leaves:0|1|0|elsewhere end= back=none", Ask("`n", ""), "a shortcut types no character")
			AssertExact(Sent . " end=`n back=", Ask("`n", "`n", { Fired: Map("Pending", 1) }), "sent later: its owner publishes the effect")
			AssertExact("0" . SubStr(Sent, 2) . " unfeed:1|1 end=`n back=none", Ask("`n", "`n", { Fired: 0 }), "refused: the key goes on, and is typed once")
			AssertExact("0 cancel: send:sius| end= back=none", Ask("`n", "", { Fired: 0 }), "refused before a shortcut: nothing was typed")
			for Given in [{ Holds: false }, { Field: false }, { Spec: "" }]
				AssertExact("0  end=x back=none", Ask("`n", "`n", Given), "nothing to correct, or not here")
		} finally HSE_DispatchMatch.DeleteProp("Call")
	}
	_HWX_Scene([[DictionaryLayer_HoldsEndKey, (Char) => World.Holds], [DictionaryLayer_EndKeySpec, (Char) => World.Spec],
		[_PrefixEnsureInputContext, () => World.Field], [_PrefixCancelRender, _HUI_Note(Calls, "cancel")], [HSE_FeedChar, _HUI_Note(Calls, "feed")],
		[HSE_FeedBackspace, _HUI_Note(Calls, "unfeed")], [_PrefixJournalFire, (Spec, Late) => Calls.Push("journal:" . Late)],
		[_PrefixCommitPostFireEffect, _HUI_Note(Calls, "after")], [_PrefixInvalidateInputContext, _HUI_Note(Calls, "leaves")]], Body)
}
Test("watcher key: the word is corrected before the key that ends it leaves (watcher-end-key)", _HKD_CorrectsBefore)

_HKD_Taps() {
	global GESTURE_ACTIONS
	Saved := GESTURE_ACTIONS, Action := "", Answers := []
	try {
		GESTURE_ACTIONS := Map("tab", {}, "alt_tab", { Mods: ["alt"] })
		for Row in [["", "enter"], ["", "tab"], ["enter", "caps"], ["tab", "enter"], ["escape", "enter"], ["", "caps"]]
			Action := Row[1], Answers.Push(_HWX_Scene([[TapHoldTapAction, (Config, KeyId) => Action]], HotstringEndCharOfTap.Bind(Row[2])))
		for Actions in [Map("enter", { Mods: ["shift"] }), Map("enter", { Mods: [] })]
			GESTURE_ACTIONS := Actions, Action := "enter", Answers.Push(_HWX_Scene([[TapHoldTapAction, (Config, KeyId) => Action]], HotstringEndCharOfTap.Bind("caps")))
	} finally GESTURE_ACTIONS := Saved
	AssertExact("`n|`t|`n|`t||||`n", _HUI_Join(Answers), "only a bare Enter or Tab ends a word")
}
Test("watcher key: a tap that types Enter or Tab ends a word too (watcher-end-key)", _HKD_Taps)
