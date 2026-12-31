; tests/unit/hotstrings/engine/prefix/test_watcher_character.ahk

; ==============================================================================
; MODULE: What One Typed Character Does
; DESCRIPTION:
; A character goes through the pauses, the predictions, the selection wrap, the
; hotstrings and their fallbacks, in that order, and stops at the first that
; answers. Each scenario types one character and reads every step it reached.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ One key =======
; ==========================
; ==========================

; The answers of a quiet evening: nothing refuses the key, nothing matches it.
_HCK_World(Overrides := {}) {
	World := { Playing: true, Recording: false, Replay: false, Scalar: 0, Field: [], Hook: [], Selected: "", Wrapped: false, Gate: true, InGame: true, Debug: false,
		Match: "", Terminal: false, Waiting: false, Expired: false, Combo: "", UserCode: false, Repeat: "", Reminder: false, Dictionary: "", Typography: "",
		Fired: true, Notepad: false, Held: "", Breaks: "", Pauses: false, Guarded: false }
	for Name, Value in Overrides.OwnProps()
		World.DefineProp(Name, { Value: Value })
	return World
}

; The next answer of a list, yes once it is empty.
_HCK_Next(List) => List.Length ? List.RemoveAt(1) : true

/**
 * Types Char and says what it reached.
 * @param {Object} World Overrides of _HCK_World.
 * @param {Map} State Global name to its value.
 * @param {Array} More Rows of _HUI_With that replace those here.
 * @returns {Object} Calls: the steps, Times: the measured stretches.
 */
_HCK_Type(World := {}, State := Map(), Char := "a", IH := 0, Args*) {
	World := _HCK_World(World)
	Calls := [], Times := [], Clock := 0
	Step(Name, Result := "") => (Values*) => (Calls.Push(Name . ":" . _HUI_Join(Values)), World.Breaks == Name ? _HWX_Break() : 0, Result is Func ? Result.Call() : Result)
	Feed(Fed, Physical) {
		global HSE_Buffer
		Step("feed").Call(Fed, Physical)
		HSE_Buffer .= Fed
		return World.Match
	}
	Select() {
		Calls.Push("selection:" . (A_IsCritical > 0))
		if World.Pauses
			Suspend(true)
		return World.Breaks == "selection" ? _HWX_Break() : World.Selected
	}
	Dispatch(This, Spec, EndChar, &Effect, More*) {
		Calls.Push("send:" . Spec.Trigger . "|" . EndChar . "|" . (A_IsCritical > 0))
		Effect := "effect"
		return World.Fired
	}
	Now() => ++Clock
	Slow(Name, Start, Detail*) => Times.Push(Name . ":" . Start . (Detail.Length ? "|" . Detail[1] : ""))
	Expired(Spec, Buffer, EndChar, Stripped) => (Calls.Push("gate:" . _HUI_Join([Spec.Trigger, Buffer, EndChar, Stripped])), World.Expired)
	Scalar(Given, Field?, Hook?) => (Calls.Push("scalar:" . _HUI_Join([Given, IsSet(Field), IsSet(Hook) && IsObject(Hook)])), World.Scalar)
	Defaults := Map("Features", Map("shortcuts", Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, true)), "_WS_ACTIVE_PAIRS", Map(), "HSE_Buffer", "un ct", "_PrefixBuffer", "ct",
		"ScriptInformation", Map("MagicKey", "★"), "HSE_LastEndChar", "e", "HSE_TypoNbspStripped", 1)
	for Name, Value in State
		Defaults[Name] := Value
	Fakes := [[GameChatMode_TypingOn, () => World.Playing], [RecordingFieldHeld, () => World.Recording], [_PrefixRevokeIncompleteFragments, Step("revoke")],
		[_PrefixRecordMagicOutcome, (Given, Outcome) => Calls.Push("outcome:" . Outcome . "|" . Given)], [_HSE_RetainTerminalReplayChar, Step("replay", World.Replay)],
		[_PrefixPrepareScalarContext, Scalar], [HotPath_Now, Now], [HotPath_LogIfSlow, Slow], [LLM_Bridge_FeedCharForPrefix, Step("mirror")],
		[_PrefixApplyIdleReset, (Tick) => Calls.Push("idle:" . (Tick is Integer))], [_PrefixEnsureInputContext, Step("field", () => _HCK_Next(World.Field))],
		[_PrefixHookStillCurrent, (Given) => (Calls.Push("hook:" . (Given == IH)), _HCK_Next(World.Hook))],
		[WrapSymbols_GetActivePairs, Step("pairs", Map("(", "round"))], [GetUIASelection, Select], [_PrefixTryWrapSelection, Step("wrap", World.Wrapped)],
		[IsCategoryGated, (Category) => (World.Held := A_IsCritical > 0, Category == "Hotstrings" && World.Gate)], [GameChatMode_HotstringsOn, () => World.InGame],
		[LoggerIsDebugEnabled, () => World.Debug], [LoggerDebug, _HWX_Log(Calls, "debug")], [LoggerError, _HWX_Log(Calls, "error")],
		[_PrefixStampCompletedInput, (Given) => Calls.Push("stamp:" . Given . "|" . (A_IsCritical > 0))], [HSE_FeedChar, Feed], [HotstringReminder_Typed, Step("typed")],
		[HSE_TerminalTransactionPending, () => World.Terminal], [_PrefixAppendTypedChar, Step("append")], [HSE_LongerIsWaiting, () => World.Waiting],
		[HSE_TimeGateExpired, Expired], [HSE_TryPersonalInfoCombo, Step("combo", World.Combo)], [UserHotstringsOnChar, Step("code", World.UserCode)],
		[_PrefixCancelRender, Step("cancel")], [HSE_TryRepeatKey, Step("repeat", World.Repeat)], [HotstringReminder_OnChar, Step("reminder", World.Reminder)],
		[DictionaryLayer_CorrectionSpec, Step("dictionary", World.Dictionary)], [TypographyLayer_Spec, Step("typography", World.Typography)],
		[HotPath_SpanTrace, Step("span")], [HotPath_SpanDone, Step("done")], [HotstringDispatchOutcome, (Fired) => "verdict " . (IsObject(Fired) ? "map" : Fired)],
		[_HSE_RetainNotepadPrefixChar, Step("notepad", World.Notepad)], [PersonalInfoRedactForLog, (Text) => "hidden"], [_ResolveFireHType, (Spec) => "type " . Spec.Trigger],
		[_ResolveFireCategory, (Spec) => "category " . Spec.Trigger], [_HSE_QueueFireLog, Step("journal")], [_PrefixCommitPostFireEffect, Step("after")]]
	Body() {
		HSE_DispatchMatch.DefineProp("Call", { Call: Dispatch })
		try {
			if World.Guarded
				_OnPrefixCharGuarded(IH, Char)
			else
				_OnPrefixChar(IH, Char, Args*)
		} finally HSE_DispatchMatch.DeleteProp("Call")
	}
	Result := { World: World }
	Kept() {
		Body()
		Result.Residue := _HWX_Get("_PrefixPrivateResidue").Value, Result.EndChar := _HWX_Get("HSE_LastEndChar").Value
		Result.Stripped := _HWX_Get("HSE_TypoNbspStripped").Value, Result.Cache := _HWX_Get("_UIA_SelectionCache").Value
	}
	_HWX_Scene(Fakes, Kept, Defaults)
	Result.Calls := _HUI_Join(Calls, " "), Result.Times := _HUI_Join(Times, " ")
	return Result
}

; The steps of every key that reaches the hotstrings, up to the engine's answer.
_HCK_Start(Char := "a") => "replay:" . Char . " scalar:" . Char . "|0|0 mirror:" . Char . " idle:1 field: pairs: stamp:" . Char . "|1 feed:" . Char . "|1 typed:un ct|" . Char

; The same, when no hotstring answered and the magic key is set.
_HCK_Asked(Char := "a") => _HCK_Start(Char) . " combo:★ code:un ct" . Char . " repeat:★ reminder:" . Char . " dictionary:" . Char . " typography:" . Char

_HCK_Plain() {
	Key := _HCK_Type()
	AssertExact(_HCK_Asked() . " outcome:no_match|a append:a", Key.Calls, "every answer is asked for, in order")
	AssertExact("Prefix.Gates:1 LLM.PrefixMirror:2 Prefix.FocusAdmission:3 Prefix.SelectionWrap:4 Prefix.HotstringGate:5 Prefix.StampInput:6 HSE.FeedChar:7 "
		. "Prefix.Fallbacks:8 Prefix.Dictionary:9 Prefix.AppendChar:10", Key.Times, "each stretch is timed from its own start")
	AssertExact("0|e|1", _HUI_Join([Key.Residue, Key.EndChar, Key.Stripped]))
	Key := _HCK_Type({ Debug: true }, Map("_PrefixWatcherSuppressed", 2, "HSE_Suppressed", 3))
	AssertTrue(InStr(Key.Calls, " pairs: debug:PrefixWatcher|1|2|5|2|3 stamp:") > 0, "the details name lengths, never the text: " . Key.Calls)
	AssertExact(_HCK_Asked("") . " outcome:no_match| append:", _HCK_Type({}, Map(), "").Calls, "an empty event")
	AssertExact(StrReplace(_HCK_Asked(""), "un ct", "") . " outcome:no_match| append:", _HCK_Type({}, Map("HSE_Buffer", ""), "").Calls)
}
Test("watcher character: a plain letter is offered to every answer in turn (watcher-character)", _HCK_Plain)





; ====================================
; ====================================
; ======= 2/ Before the engine =======
; ====================================
; ====================================

_HCK_Refused() {
	for Row in [["Playing", false, "revoke: outcome:game_mode|a"], ["Recording", true, "revoke: outcome:recording_field|a"], ["Replay", true, "replay:a outcome:terminal_replay|a"],
			["Scalar", -1, "replay:a scalar:a|0|0"]] {
		Key := _HCK_Type({ %Row[1]%: Row[2] })
		AssertExact(Row[3] . " / Prefix.Gates:1", Key.Calls . " / " . Key.Times, Row[1])
	}
	Suspend(true)
	try Key := _HCK_Type()
	finally Suspend(false)
	AssertExact("revoke: outcome:paused|a / Prefix.Gates:1", Key.Calls . " / " . Key.Times, "nothing while the driver is paused")
}
Test("watcher character: a pause, a game or a recorded shortcut takes the raw key (watcher-character)", _HCK_Refused)

_HCK_Admitted() {
	Seen := "replay:a scalar:a|0|0 mirror:a idle:1 field:"
	Key := _HCK_Type({ Field: [false] })
	AssertExact(Seen . " outcome:focus_refused|a / Prefix.Gates:1 LLM.PrefixMirror:2 Prefix.FocusAdmission:3", Key.Calls . " / " . Key.Times, "another field")
	AssertExact(Seen . " error:PrefixWatcher|broken", _HCK_Type({ Breaks: "field" }).Calls, "a field that cannot be read is logged")
	AssertExact(StrReplace(_HCK_Asked(), " field:", "") . " outcome:no_match|a append:a", _HCK_Type({ Scalar: 1 }).Calls, "the field is not read twice")
	Hook := {}
	AssertExact(StrReplace(Seen, "|0|0", "|0|1") . " hook:1 outcome:focus_refused|a", _HCK_Type({ Hook: [false] }, , , Hook).Calls, "a key of a replaced hook")
	AssertExact(StrReplace(Seen, "|0|0", "|0|1") . " hook:1 pairs: hook:1", _HCK_Type({ Hook: [true, false] }, , , Hook).Calls, "or replaced since")
	AssertTrue(InStr(_HCK_Type({}, , , Hook).Calls, "hook:1 pairs: hook:1 stamp:a|1 feed:a|1") > 0)
	Notes := []
	_HCK_Type({}, , , , _HUI_Note(Notes, "own mirror"), _HUI_Note(Notes, "own field", false))
	AssertExact("own mirror:a own field:", _HUI_Join(Notes, " "))
	AssertTrue(InStr(_HCK_Type({}, , , , (Char) => 0, () => true).Calls, "scalar:a|1|0 idle:1 pairs: stamp") > 0, "a caller may name its own mirror and field")
}
Test("watcher character: a character only counts in the field of its word (watcher-character)", _HCK_Admitted)

_HCK_Wrapped() {
	Before := "replay:( scalar:(|0|0 mirror:( idle:1 field: pairs: selection:0", Pairs := Map("_UIA_SelectionCache", { Text: "x" })
	Key := _HCK_Type({ Selected: "mot", Wrapped: true }, Pairs, "(")
	AssertExact(Before . " wrap:mot|round / Prefix.Gates:1 LLM.PrefixMirror:2 Prefix.FocusAdmission:3 Prefix.SelectionWrap:4", Key.Calls . " / " . Key.Times, "the selection is wrapped")
	AssertTrue(IsObject(Key.Cache), "its reading is kept for this symbol")
	Rest := " field: stamp:(|1"
	Key := _HCK_Type({ Selected: "mot" }, , "(")
	AssertTrue(InStr(Key.Calls, Before . " wrap:mot|round" . Rest) == 1, "a refused wrap types the symbol")
	AssertExact(1, Key.World.Held, "and no other key can come before it again")
	AssertTrue(InStr(_HCK_Type({}, , "(").Calls, Before . Rest) == 1, "nothing was selected")
	Hooked := "hook:1 " . StrReplace(Before, "|0|0", "|0|1", , , 1)
	Hooked := StrReplace(Hooked, " field:", " field: hook:1") . " wrap:mot|round"
	AssertTrue(InStr(_HCK_Type({ Guarded: true, Selected: "mot", Wrapped: true }, , "(", {}).Calls, Hooked) == 1,
		"the keyboard hook's guard lets other keys in while the selection is wrapped")
	AssertTrue(InStr(_HCK_Type({ Breaks: "selection" }, , "(").Calls, Before . " error:PrefixWatcher|broken" . Rest) == 1, "what was typed is never logged")
	AssertExact(Before . " field:", _HCK_Type({ Field: [true, false] }, , "(").Calls, "the field changed while it was read")
	AssertExact(Before . " field:", _HCK_Type({ Pauses: true }, , "(").Calls, "or the driver was paused")
	AssertTrue(InStr(_HCK_Type({}, , "(", , (Char) => 0, () => true).Calls, "selection:0 stamp:(|1") > 0)
	AssertExact("0|5", _HCK_Type({}, Pairs).Cache . "|" . _HCK_Type({}, Map("_UIA_SelectionCache", 5)).Cache, "any other key replaced the selection")
	for Features in [Map(), Map("shortcuts", Map()), Map("shortcuts", Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, false))]
		AssertTrue(InStr(_HCK_Type({ Selected: "mot" }, Map("Features", Features), "(").Calls, "field: stamp:(") > 0, "the wrap is off, row " . A_Index)
}
Test("watcher character: a symbol wraps the selected text, else it is typed (watcher-character)", _HCK_Wrapped)

_HCK_Off() {
	for World in [{ Gate: false }, { InGame: false }] {
		Key := _HCK_Type(World)
		AssertExact("replay:a scalar:a|0|0 mirror:a idle:1 field: pairs: outcome:disabled|a", Key.Calls, "hotstrings are off, the wrap is not")
		AssertExact("Prefix.Gates:1 LLM.PrefixMirror:2 Prefix.FocusAdmission:3 Prefix.SelectionWrap:4 Prefix.HotstringGate:5", Key.Times)
	}
}
Test("watcher character: switching hotstrings off leaves the rest on (watcher-character)", _HCK_Off)





; ==============================
; ==============================
; ======= 3/ The answers =======
; ==============================
; ==============================

_HCK_Held() {
	Half := Chr(0xD83D)
	Owner := Map("Pending", true, "TrailingText", "x", "TrailingChars", ["x"])
	AssertExact(_HCK_Start() . " append:a", _HCK_Type({ Terminal: true, Match: { Trigger: "ct" } }, Map("_HSE_TerminalOwner", Owner)).Calls, "typed during a send")
	AssertExact("xa|x a", Owner["TrailingText"] . "|" . _HUI_Join(Owner["TrailingChars"], " "), "it is typed again after it")
	Owner["Pending"] := false
	AssertExact(_HCK_Start() . " append:a", _HCK_Type({ Terminal: true }, Map("_HSE_TerminalOwner", Owner)).Calls . _HCK_Same(Owner["TrailingText"], "xa"))
	AssertExact(_HCK_Start() . " append:a", _HCK_Type({ Terminal: true }, Map("_HSE_TerminalOwner", 0)).Calls)
	AssertExact(_HCK_Start(Half) . " append:" . Half, _HCK_Type({ Match: { Trigger: "ct" } }, , Half).Calls, "half a character answers nothing yet")
	AssertExact(_HCK_Start() . " append:a", _HCK_Type({ Waiting: true }).Calls, "a longer hotstring may still come")
}
Test("watcher character: a key waits for what is not finished yet (watcher-character)", _HCK_Held)

_HCK_Same(Actual, Expected) => Actual == Expected ? "" : " but found " . Actual

; The steps after the engine's answer for a hotstring sent with success.
_HCK_Sent(Trigger, EndChar := "e", Rest := "||0") => " cancel: span:hotstring.expand send:" . Trigger . "|" . EndChar . "|1 done:hotstring.expand|9|verdict 1 journal:"
	. Trigger . "|" . Trigger . "|type " . Trigger . "|category " . Trigger . Rest . " after:effect outcome:sent|a"

_HCK_Matches() {
	Key := _HCK_Type({ Match: { Trigger: "ct" }, Waiting: true })
	AssertExact(_HCK_Start() . " gate:ct|un cta|e|1" . _HCK_Sent("ct"), Key.Calls, "the hotstring is sent, and nothing else is asked")
	AssertTrue(InStr(Key.Times, "Prefix.Fallbacks:8 HSE.Dispatch:9|ct") > 0 && !Key.Residue, Key.Times)
	Key := _HCK_Type({ Match: { Trigger: "ct", Replacement: "c'est", Section: "rolls", IsPrivate: true, Waited: { Trigger: "c" } } }, Map("HSE_LongerWin", { Record: { Raw: "cta" } }))
	AssertExact(_HCK_Start() . " gate:ct|cta|e|1 cancel: span:hotstring.expand send:ct|e|1 done:hotstring.expand|9|verdict 1 journal:c|c'est|type ct|category ct|rolls|1 after:effect outcome:sent|a", Key.Calls)
	AssertTrue(InStr(Key.Times, "HSE.Dispatch:9|hidden") > 0 && Key.Residue == 1, "a private text is never named: " . Key.Times)
	AssertTrue(_HCK_Type({ Match: { Trigger: "ct", IsPrivate: false } }).Residue == 0)
	Refused := _HCK_Type({ Match: { Trigger: "ct", IsPrivate: true }, Fired: false })
	AssertExact(_HCK_Start() . " gate:ct|un cta|e|1 cancel: span:hotstring.expand send:ct|e|1 done:hotstring.expand|9|verdict 0 outcome:dispatch_refused|a append:a|0",
		Refused.Calls . "|" . Refused.Residue, "a refused one is not counted")
	Later := _HCK_Start() . " gate:ct|un cta|e|1 cancel: span:hotstring.expand send:ct|e|1 done:hotstring.expand|9|verdict map outcome:pending|a notepad:<Map>|a"
	AssertExact(Later . " append:a", _HCK_Type({ Match: { Trigger: "ct" }, Fired: Map("Pending", 1) }).Calls, "one sent later is counted later")
	AssertExact(Later, _HCK_Type({ Match: { Trigger: "ct" }, Fired: Map("Pending", 1), Notepad: true }).Calls)
	AssertExact(_HCK_Start() . " gate:ct|un cta|e|1 outcome:expired_winner|a combo:★ code:un cta repeat:★ typography:a outcome:no_match|a append:a",
		_HCK_Type({ Match: { Trigger: "ct" }, Expired: true }).Calls, "typed too slowly, only the magic key and the typography answer")
}
Test("watcher character: a hotstring is sent once and counted only when sent (watcher-character)", _HCK_Matches)

_HCK_Fallbacks() {
	Start := _HCK_Start()
	AssertExact(Start . " combo:★" . _HCK_Sent("@nn"), _HCK_Type({ Combo: { Trigger: "@nn" } }).Calls, "the personal combination first")
	Key := _HCK_Type({ UserCode: true })
	AssertExact(Start . " combo:★ code:un cta cancel: append:a outcome:user_code_pending|a", Key.Calls, "then the user's code")
	AssertExact("8", SubStr(Key.Times, InStr(Key.Times, "Prefix.Fallbacks:") + 17))
	AssertExact(Start . " combo:★ code:un cta repeat:★" . _HCK_Sent("aa"), _HCK_Type({ Repeat: { Trigger: "aa" } }).Calls, "then the doubled letter")
	AssertExact(Start . " combo:★ code:un cta repeat:★ reminder:a outcome:typed_text_erased|a", _HCK_Type({ Reminder: true }).Calls, "then the reminder")
	Key := _HCK_Type({ Dictionary: { Trigger: "teh" } })
	AssertExact(Start . " combo:★ code:un cta repeat:★ reminder:a dictionary:a" . StrReplace(_HCK_Sent("teh", "a"), "|9|", "|10|") . " a", Key.Calls . " " . Key.EndChar, "then the dictionary, ended by this key")
	AssertTrue(InStr(Key.Times, "Prefix.Dictionary:9") > 0)
	Key := _HCK_Type({ Typography: { Trigger: "'" } })
	AssertExact(_HCK_Asked() . StrReplace(_HCK_Sent("'", ""), "|9|", "|10|") . " |0", Key.Calls . " " . Key.EndChar . "|" . Key.Stripped, "typography last, with no end key")
	AssertExact(Start . " reminder:a dictionary:a typography:a outcome:no_match|a append:a", _HCK_Type({}, Map("ScriptInformation", Map())).Calls, "without a magic key there is none of its answers")
	AssertExact(Start . " error:PrefixWatcher|broken", _HCK_Type({ Breaks: "typed" }).Calls, "an error is logged without the character, and the next key still comes")
}
Test("watcher character: the first answer that knows the word wins (watcher-character)", _HCK_Fallbacks)

_HCK_MagicOutcome() {
	Calls := []
	Record() {
		for Char in ["S", "s", "a"]
			_PrefixRecordMagicOutcome(Char, "sent")
	}
	for Row in [[Map("MagicKey", "S"), "HSE.Magic.sent|0|5"], [Map(), ""]]
		_HWX_Scene([[HotPath_RecordLatency, (Args*) => Calls.Push(_HUI_Join(Args))]], Record, Map("ScriptInformation", Row[1])), AssertExact(Row[2], _HWX_Take(Calls), "only the magic key itself is counted")
}
Test("watcher character: what became of the magic key is counted without text (watcher-character)", _HCK_MagicOutcome)
