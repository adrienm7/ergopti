; tests/unit/core/lifecycle/engine/reload/test_handover.ahk

; ==============================================================================
; MODULE: Reload Hand-Over Tests
; DESCRIPTION:
; When the running driver may offer its keys, what the next one accepts as an offer,
; and how it waits for them. The two processes together are held by
; test-ahk-reload-prepared.cjs, on the real driver.
; ==============================================================================

#Requires AutoHotkey v2.0

_RHO_EveryDoubtKeepsTheOrdinaryReload() {
	Settled := []
	Settle := (Result, Bundle) => (Settled.Push(Bundle), Result)
	AssertEqual("", ReloadHandover_Offer("bundle", false, false, Settle.Bind(1)), "off, a reload is an ordinary one")
	AssertEqual("", ReloadHandover_Offer("bundle", true, true, Settle.Bind(1)), "a paused driver serves no key")
	AssertEqual(0, Settled.Length, "neither has anything to save early")
	for Refused in [0, false, "", "1"]
		AssertEqual("", ReloadHandover_Offer("bundle", true, false, Settle.Bind(Refused)),
			"a save that is not settled would be read too early")
	AssertEqual("bundle", Settled[1], "the save is settled under the reload's own bundle")
	Assert(!ReloadHandoverOffered.Event, "no refusal may leave an event behind")
	Assert(!ReloadHandover_ReleaseKeys(), "an ordinary reload hands nothing over")
}
Test("reload hand-over: off, paused or unsaved, a reload stays ordinary (reload-handover-refusals)",
	_RHO_EveryDoubtKeepsTheOrdinaryReload)

; Joined first, the native thread waited behind each key for one second an answer: the
; previous driver took 2 to 4 s to release its keys (2026-12-24).
_RHO_NoKeyHoldsTheJoin() {
	Steps := []
	Removed := ReloadHandover_EndHooks(() => (Steps.Push("remove"), false), () => Steps.Push("join"))
	AssertEqual("remove", Steps[1], "AutoHotkey's hooks go before the native one's thread is joined")
	AssertEqual("join", Steps[2])
	AssertFalse(Removed, "a hook that stays is said")
}
Test("reload hand-over: no key holds the end of the native hook (reload-handover-join)", _RHO_NoKeyHoldsTheJoin)

_RHO_TheOfferIsReadBack() {
	Text := ReloadHandover_Offer("bundle", true, false, (*) => 1)
	try {
		Offer := ReloadHandover_Parse(Text)
		Assert(Offer is Map, "the next driver must read what this one writes: " . Text)
		AssertEqual(ProcessExist(), Offer["pid"])
		AssertEqual(A_ScriptHwnd, Offer["hwnd"])
		Released := PLC_OpenNamedEvent(Offer["event"])
		Assert(Released, "the event exists before the next driver starts")
		try {
			AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Released, 0), "nothing is released yet")
			PLC_SetEventHandle(ReloadHandoverOffered.Event)
			AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Released, 0), "the signal reaches the next driver")
		} finally PLC_CloseNativeHandle(Released)
	} finally {
		PLC_CloseNativeHandle(ReloadHandoverOffered.Event)
		ReloadHandoverOffered.Event := 0
	}
	for Broken in ["", "1", "1|2|", "0|2|" . ReloadHandover_EventPrefix() . "1-2", "1|2|Local\Other-1", Text . "|", "x" . Text]
		AssertEqual(0, ReloadHandover_Parse(Broken), "not an offer: " . Broken)
}
Test("reload hand-over: the next driver reads the offer and its signal (reload-handover-offer)",
	_RHO_TheOfferIsReadBack)

_RHO_TheWaitEndsThreeWays() {
	Clock := Map("now", 0)
	Ports(ReleasedAt, EndedAt) => Map("released", () => Clock["now"] >= ReleasedAt,
		"ended", () => Clock["now"] >= EndedAt, "pause", () => Clock["now"] += 10, "now", () => Clock["now"])
	for Expected, Times in Map("released", [30, 30], "ended", [500, 40], "", [500, 500]) {
		Clock["now"] := 0
		AssertEqual(Expected, ReloadHandover_Await(Ports(Times*), 100))
		if Expected == ""
			AssertEqual(100, Clock["now"], "the wait is bounded")
	}
}
Test("reload hand-over: the wait ends on a release, an end or its budget (reload-handover-wait)",
	_RHO_TheWaitEndsThreeWays)

_RHO_OneChildInherits() {
	Name := ReloadHandover_FallbackEnv(), Seen := ""
	ReloadHandover_LaunchWith(Name, "config.toml changed", () => Seen := EnvGet(Name))
	AssertEqual("config.toml changed", Seen, "the child inherits the reason")
	AssertEqual("", EnvGet(Name), "no later child does")
	try ReloadHandover_LaunchWith(Name, "x", _RHO_RefuseLaunch)
	AssertEqual("", EnvGet(Name), "nor after a launch that failed")
}
_RHO_RefuseLaunch() {
	throw Error("refused")
}
Test("reload hand-over: only the launched child inherits (reload-handover-environment)", _RHO_OneChildInherits)

_RHO_AHookThatHoldsOnIsEndedAgain() {
	Clock := Map("now", 0), Installs := 0, Durations := [500, 500, 10]
	Remove := () => Clock["now"] += Durations.RemoveAt(1)
	Assert(KeyboardHookGuard_RemoveHooks(Remove, (*) => Installs += 1, () => Clock["now"], (*) => 0))
	AssertEqual(2, Installs, "a hook AutoHotkey gave up on is replaced before it is removed again")
	Durations := [500, 500, 500], Installs := 0
	Assert(!KeyboardHookGuard_RemoveHooks(Remove, (*) => Installs += 1, () => Clock["now"], (*) => 0), "and that is bounded")
}
Test("reload hand-over: a hook thread that outlives its removal is ended again (reload-handover-hook-thread)",
	_RHO_AHookThatHoldsOnIsEndedAgain)
