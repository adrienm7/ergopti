; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_copy_check_steps.ahk

; ==============================================================================
; MODULE: Copy Check Steps
; DESCRIPTION:
; A tap that copies is proved by the clipboard's own counter: read before, read
; again a moment later, the copy sent once more when nothing moved, and the user
; warned when it still did not. A copy superseded or paused meanwhile must
; neither be sent again nor warn, and one sent again must land where the first
; one was meant to.
; ==============================================================================

#Requires AutoHotkey v2.0

; Plays a copy from Caps Lock and every check its timer asks for. Counters are
; the clipboard's answers in order, Sent the sender's, Places the focus and the
; last physical input at each question. At runs a function at the nth step.
_CCHK_Play(Setup := 0) {
	Usual := { Counters: [5, 6], Sent: [true, true], Places: [], At: 0, During: 0, Shown: true, Checks: 9, Start: 0 }
	if IsObject(Setup)
		for Name, Value in Setup.OwnProps()
			Usual.%Name% := Value
	Scene := KTX_Scene()
	return KTX_World(Scene, _CCHK_PlayBody.Bind(Scene, Usual))
}
_CCHK_PlayBody(Scene, S) {
	global TAP_COPY_VERIFY_MS := 40, _TapCopyPending := 0, _TapCopyCounterFn, _TapCopyTimerFn, _TapCopyFocusFn, _TapCopyPhysicalTickFn, _TapCopyWarnFn
	Timers := [], Count := 0
	Step(Text, Answer) {
		Count += 1, Scene.Say(Text)
		if (Count == S.At)
			S.During.Call()
		if (Answer is Error)
			throw Answer
		return Answer
	}
	Next := (List, Usual) => List.Length ? List.RemoveAt(1) : Usual
	Place := [7, 70]
	_TapCopyCounterFn := () => Step("counter", Next(S.Counters, 5))
	_TapCopyFocusFn := () => (Place := Next(S.Places, Place), Step("focus", Place[1]))
	_TapCopyPhysicalTickFn := () => Place[2]
	_TapCopyTimerFn := (Callback, DelayMs) => (Step("timer " . DelayMs, 0), Timers.Push(Callback))
	_TapCopyWarnFn := () => Step("warned", S.Shown)
	Work() {
		Answer := IsObject(S.Start) ? S.Start.Call() : TapCopySend("caps_lock", () => Step("copy", Next(S.Sent, true)))
		while Timers.Length && A_Index <= S.Checks
			Scene.Say("/"), Timers.RemoveAt(1).Call()
		return Answer
	}
	return RTrim(KTX_Tell(Scene, Work), " |") . (IsObject(_TapCopyPending) ? " PENDING" : "")
}

_CCHK_Verdicts() {
	AssertEqual("1 | counter focus copy focus timer 40 / counter D<Tap-hold copy from caps_lock verified: the clipboard changed within 40 ms.>", _CCHK_Play(), "the counter moved: the copy is there")
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock reached the clipboard only when sent again (80 ms).>", _CCHK_Play({ Counters: [5, 5, 6] }), "it moved after a second copy")
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned", _CCHK_Play({ Counters: [5, 5, 5] }), "it never did: the user is warned")
	for Unread in [0, "", "x"] {
		AssertEqual("1 | counter focus copy focus W<Tap-hold copy from caps_lock could not be checked (counter_unreadable).>", _CCHK_Play({ Counters: [Unread] }), "a counter that cannot be read checks nothing")
		AssertEqual("1 | counter focus copy focus timer 40 / counter W<Tap-hold copy from caps_lock could not be checked (counter_unreadable).>", _CCHK_Play({ Counters: [5, Unread] }), "nor when it cannot be read again")
	}
	AssertEqual("0 | counter focus copy focus timer 40 / counter D<Tap-hold copy from caps_lock verified: the clipboard changed within 40 ms.>", _CCHK_Play({ Sent: [false] }), "the sender's verdict is the tap's")
}
Test("copy check: the clipboard's counter decides, never its content", _CCHK_Verdicts)

_CCHK_SecondCopy() {
	Same := [5, 5, 5], Here := [7, 70]
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy W<Tap-hold copy from caps_lock never reached the clipboard (retry_refused after 40 ms: the sender refused the keystroke); the user is warned.> warned", _CCHK_Play({ Counters: Same.Clone(), Sent: [true, false] }), "a second copy the sender refuses")
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy W<Tap-hold copy from caps_lock never reached the clipboard (retry_refused after 40 ms: busy); the user is warned.> warned", _CCHK_Play({ Counters: Same.Clone(), Sent: [true, Error("busy")] }), "or fails")
	for Places in [[Here, [8, 70]], [Here, [7, 71]], [Here, Here, [8, 70]], [Here, Here, [7, 71]], [[0, 70]], [["", 70]], [[7, "x"]], [Here, Here, [0, 70]]]
		AssertEqual(1, InStr(_CCHK_Play({ Counters: Same.Clone(), Places: Places.Clone() }), "1 | counter focus copy focus timer 40 / counter focus W<Tap-hold copy from caps_lock"
			. " could not be retried because its original context is no longer proven.>"), "never sent again elsewhere, or after another key: " . KCX_Told(Places))
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus W<Tap-hold copy from caps_lock could not be retried because its original context is no longer proven.>", _CCHK_Play({ Counters: Same.Clone(), Places: [[Error("no focus"), 70]] }), "a focus that cannot be read proves nothing")
	AssertEqual(1, InStr(_CCHK_Play({ Counters: Same.Clone(), Places: [Here, [8, 70], Here] }), "1 | counter focus copy focus timer 40 / counter focus W<"),
		"nor does a focus that left and came back")
}
Test("copy check: a copy is sent again once, and only where it was meant to land", _CCHK_SecondCopy)

_CCHK_Notice() {
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned E<Copy failure notice was not delivered.>", _CCHK_Play({ Counters: [5, 5, 5], Shown: false }), "a notice that was not shown is logged")
	AssertEqual("1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned E<Copy failure notice was not delivered: no window.>", _CCHK_Play({ Counters: [5, 5, 5], Shown: Error("no window") }), "as is one that failed")
	KTX_World(KTX_Scene(), _CCHK_NoticeBody)
}
_CCHK_NoticeBody() {
	global _TapCopyGeneration
	AssertEqual("'shown' | NotifierSend('" . t("notify.tap_hold.copy_failed") . "', {level: 'warning'})", KCX_Play(Map("NotifierSend", "shown"), _TapCopyWarnFn), "the notice is the user's language")
	AssertEqual("'timer' | TimerAfter(0.5, 'check')", KCX_Play(Map("TimerAfter", "timer"), _TapCopyTimerFn.Bind("check", 500)), "the check is a timer")
	AssertEqual("9 | CB_GetSequenceNumber()", KCX_Play(Map("CB_GetSequenceNumber", 9), _TapCopyCounterFn), "of the clipboard's counter")
	AssertEqual("7 | WIGetFocusedControlToken()", KCX_Play(Map("WIGetFocusedControlToken", 7), _TapCopyFocusFn), "and of the focus")
	AssertEqual("KS_GetPhysicalInputEpoch", _TapCopyPhysicalTickFn.Name, "and of the last physical input")
	AssertEqual("'' | | ", KTX_Tell(KTX_Scene(), _TapCopyWarnUser.Bind(_TapCopyGeneration - 1)), "a copy superseded warns nobody")
}
Test("copy check: the user is warned, or the log says why not", _CCHK_Notice)

; The steps of a copy that never lands, each interrupted in turn.
_CCHK_Interrupted(During) {
	Text := ""
	loop 12 {
		At := A_Index
		try Told := _CCHK_Play({ Counters: [5, 5, 5], At: At, During: During })
		finally Suspend(false)
		Text .= (At > 1 ? " THEN " : "") . At . ":" . Told
	}
	return Text
}
_CCHK_SupersededCopies() {
	AssertEqual("1:0 | counter focus THEN 2:0 | counter focus THEN 3:1 | counter focus copy focus THEN 4:1 | counter focus copy focus THEN 5:1 | counter focus copy focus timer 40 / THEN 6:1 | counter focus copy focus timer 40 / counter THEN 7:1 | counter focus copy focus timer 40 / counter focus THEN 8:1 | counter focus copy focus timer 40 / counter focus copy THEN 9:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / THEN 10:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter THEN 11:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned THEN 12:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned", _CCHK_Interrupted(() => TapCopyCheckStop()), "another copy began: this one stops there")
	AssertEqual("1:0 | counter focus THEN 2:0 | counter focus THEN 3:1 | counter focus copy focus THEN 4:1 | counter focus copy focus THEN 5:1 | counter focus copy focus timer 40 / THEN 6:1 | counter focus copy focus timer 40 / counter THEN 7:1 | counter focus copy focus timer 40 / counter focus PENDING THEN 8:1 | counter focus copy focus timer 40 / counter focus copy PENDING THEN 9:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / THEN 10:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter THEN 11:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned THEN 12:1 | counter focus copy focus timer 40 / counter focus copy timer 40 / counter W<Tap-hold copy from caps_lock never reached the clipboard (not_copied after 80 ms); the user is warned.> warned", _CCHK_Interrupted(() => Suspend(true)), "so it does under a pause")
	AssertEqual("0", _CCHK_WhilePaused(() => _CCHK_Play()), "a paused driver copies nothing")
}
_CCHK_WhilePaused(Work) {
	Suspend(true)
	try return Work.Call()
	finally Suspend(false)
}
Test("copy check: a copy superseded or paused is neither sent again nor warned about", _CCHK_SupersededCopies)

_CCHK_Records() {
	KTX_World(KTX_Scene(), _CCHK_RecordsBody)
}
_CCHK_RecordsBody() {
	global _TapCopyPending, _TapCopyGeneration, _TapCopyTimerFn := (*) => 0, TAP_COPY_VERIFY_MS := 40
	Before := _TapCopyGeneration
	AssertEqual("1 0", (TapCopyCheckStop() - Before) . " " . _TapCopyPending, "a stop starts a new generation")
	AssertEqual(1, TapCopyCheckStart(5, "tab", "send"), "a check is pending")
	First := _TapCopyPending
	AssertEqual("attempts 1 baseline 5 context 0 generation " . (Before + 2) . " send send source tab", _CCHK_Record(First))
	AssertEqual("0 0", TapCopyCheckStart(5, "tab", "send", Before) . " " . (_TapCopyPending != First), "a copy of an earlier generation starts none")
	AssertEqual("0 0 0", _TapCopyCheckRetire(0) . " " . _TapCopyCheckRetire(Map("generation", _TapCopyGeneration)) . " " . (_TapCopyPending != First), "only the pending one is retired")
	Kept := First["generation"], First["generation"] := Kept - 1
	AssertEqual("0", _TapCopyCheckRetire(First), "and only of this generation")
	First["generation"] := Kept
	AssertEqual("1 0 " . Kept, _TapCopyCheckRetire(First) . " " . _TapCopyPending . " " . _TapCopyGeneration, "retired")
	TapCopyCheckStart(5, "tab", "send")
	AssertEqual("1 " . (Kept + 2), _TapCopyCheckRetire(_TapCopyPending, true) . " " . _TapCopyGeneration, "or revoked with its generation")
	TapCopyCheckStart(5, "tab", "send"), Second := _TapCopyPending
	AssertEqual("'' | | ", KTX_Tell(KTX_Scene(), _TapCopyCheckTick.Bind(Kept)), "a late timer")
	AssertEqual(1, _TapCopyPending == Second, "leaves the newer check alone")
	AssertEqual("0 0 0", _TapCopySameContext(0, 0) . " " . _TapCopySameContext(Map("focus", 1, "tick", 1), 0) . " " . _TapCopySameContext(0, Map("focus", 1, "tick", 1)),
		"nothing known is never the same place")
	_TapCopyPending := First
	AssertEqual("0 0", TapCopyCheckStart(0, "tab", "send") . " " . _TapCopyPending, "a clipboard that cannot be read ends the check before it")
	Timers := 0, _TapCopyTimerFn := (*) => Timers += 1
	Asked := KCX_Play(Map("_TapCopyCheckCurrent", false, "LoggerWarn", 0), () => TapCopyCheckStart(5, "tab", "send"))
	AssertEqual("0 0", SubStr(Asked, 1, 1) . " " . Timers, "a check superseded as it starts asks for no timer")
	AssertEqual("0 1", _CCHK_PausedCheck(true), "a pause before the counter is read ends the check and whatever still holds it")
	AssertEqual("0 1", _CCHK_PausedCheck(false), "so does one while it is read")
	_TapCopyPending := 0
	AssertEqual("'' | | ", KTX_Tell(KTX_Scene(), _TapCopyCheckTick.Bind(_TapCopyGeneration)), "with no check pending there is nothing to look at")
}
; A check whose driver pauses, before its look or during it.
_CCHK_PausedCheck(Early) {
	global _TapCopyPending, _TapCopyGeneration, _TapCopyCounterFn := () => (Suspend(true), 5)
	TapCopyCheckStart(5, "tab", "send"), Before := _TapCopyGeneration
	Suspend(Early)
	try _TapCopyCheckTick(Before)
	finally Suspend(false)
	return _TapCopyPending . " " . (_TapCopyGeneration - Before)
}
_CCHK_Record(Pending) {
	Text := ""
	for Name, Value in Pending
		Text .= " " . Name . " " . Value
	return Trim(Text)
}
Test("copy check: only the copy under way has a check", _CCHK_Records)
