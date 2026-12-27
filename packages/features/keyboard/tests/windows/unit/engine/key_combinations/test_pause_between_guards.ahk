; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_pause_between_guards.ahk

; ==============================================================================
; MODULE: Pause Between Guards
; DESCRIPTION:
; The shared tap-hold code asks twice whether it may go on, because another
; thread can pause the driver between two of its lines. Here the pause lands
; exactly there: at the end of the first question, before the second. What was
; begun before the pause must then say, send and hand back nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

; Stands in for the function Name: answers as it does, then runs Then(Answer).
_PBGD_After(Name, Then) {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call, Asked := %Name%
	return (Args*) => (Answer := Native(Asked, Args*), Then.Call(Answer), Answer)
}

; An AltGr press takes back the LCtrl of a left Ctrl hold. A pause, a resume and
; a new left Ctrl press fit between its first look and the second one.
_PBGD_NewHoldAfterPause() {
	Scene := KTX_Scene({ Down: "SC01D/P" })
	KTX_World(Scene, _PBGD_NewHoldAfterPauseBody.Bind(Scene))
}
_PBGD_NewHoldAfterPauseBody(Scene) {
	global _TH_AltGrLCtrlOwners
	Hold() {
		Owner := TapHoldNewOwner(), Owner.KeyId := "left_ctrl"
		AssertEqual(1, TapHoldSyntheticKeyDown("LShift", Owner), "the left Ctrl press holds Shift")
		return Owner
	}
	Newer := 0
	PausedMeanwhile(*) {
		AssertEqual(1, TapHoldReleaseSyntheticKeys(), "the pause ends every hold")
		Newer := Hold()
		return false
	}
	Scene.Doors["TapDanceLendLCtrlToAltGr"] := PausedMeanwhile
	Told := KTX_Tell(Scene, () => (Hold(), TapHoldAltGrTakesItsLCtrl(true)))
	AssertEqual("1", SubStr(Told, 1, 1), "the press was AltGr's")
	AssertEqual("1 0", Newer.Held . " " . Newer.Retracted, "the press made after the pause keeps its hold")
	AssertEqual("LShift, 0 lent", KTX_Kept() . ", " . _TH_AltGrLCtrlOwners.Count . " lent", "and nothing is pressed for an AltGr of before it")
}
Test("pause between guards: an AltGr of before a pause leaves the next hold alone", _PBGD_NewHoldAfterPause)

; Plays a copy whose check finds Counters and the places Places, the second send
; answering Resent. Name's answers go to Then(Scene, Answer).
_PBGD_Copy(Counters, Places, Resent, Name, Then) {
	Scene := KTX_Scene()
	Scene.Doors[Name] := _PBGD_After(Name, (Answer) => Then.Call(Scene, Answer))
	try return KTX_World(Scene, _PBGD_CopyBody.Bind(Scene, Counters, Places, Resent))
	finally Suspend(false)
}
_PBGD_CopyBody(Scene, Counters, Places, Resent) {
	global TAP_COPY_VERIFY_MS := 40, _TapCopyPending := 0, _TapCopyCounterFn, _TapCopyTimerFn, _TapCopyFocusFn, _TapCopyPhysicalTickFn, _TapCopyWarnFn
	Timers := [], Sent := 0
	_TapCopyCounterFn := () => Counters.RemoveAt(1)
	_TapCopyFocusFn := () => Places.Length ? Places.RemoveAt(1) : 7
	_TapCopyPhysicalTickFn := () => 70
	_TapCopyTimerFn := (Callback, *) => Timers.Push(Callback)
	_TapCopyWarnFn := () => (Scene.Say("warned"), true)
	Send() {
		Sent += 1, Scene.Say("copy")
		return Sent == 1 || Resent
	}
	Work() {
		TapCopySend("caps_lock", Send)
		while Timers.Length
			Timers.RemoveAt(1).Call()
	}
	Told := KTX_Tell(Scene, Work)
	return Trim(StrReplace(Told, "'' |"), " |")
}

_PBGD_RetiredThenPaused() {
	Pause := (Scene, Retired) => Retired ? (Scene.Say("pause"), Suspend(true)) : 0
	for Row in [
		["a clipboard that cannot be read", [5, 0], [], true, "copy pause"],
		["a copy that arrived", [5, 6], [], true, "copy pause"],
		["a copy that arrived when sent again", [5, 5, 6], [], true, "copy copy pause"],
		["a copy that never arrived", [5, 5, 5], [], true, "copy copy pause"],
		["a place that changed", [5, 5], [7, 7, 8], true, "copy pause"],
		["a second copy the sender refused", [5, 5], [], false, "copy copy pause"]]
		AssertEqual(Row[5], _PBGD_Copy(Row[2], Row[3], Row[4], "_TapCopyCheckRetire", Pause), Row[1] . ": a check that ends in a pause says nothing")
}
Test("pause between guards: a copy check that ends as the driver pauses is silent", _PBGD_RetiredThenPaused)

; The check asks whether it is still current at each step: twice as it starts,
; then after the counter, after the focus, and as it counts its second copy.
_PBGD_PausedBeforeSecondCopy() {
	; The last question is asked where nothing can interrupt (« ! »): a pause that
	; waits there runs as soon as it ends, before the copy is sent.
	for Step, Told in Map(3, "copy pause", 4, "copy pause", 5, "copy pause!")
		AssertEqual(Told, _PBGD_Copy([5, 5, 5], [], true, "_TapCopyCheckCurrent", _PBGD_PauseAt(Step)), "no second copy reaches a paused driver, step " . Step)
}
_PBGD_PauseAt(Step) {
	Asked := 0
	Pause(Scene, Current) {
		Asked += 1
		if (Asked == Step)
			AssertEqual(1, Current), Scene.Say("pause"), Suspend(true)
	}
	return Pause
}
Test("pause between guards: a pause just before the second copy stops it", _PBGD_PausedBeforeSecondCopy)
