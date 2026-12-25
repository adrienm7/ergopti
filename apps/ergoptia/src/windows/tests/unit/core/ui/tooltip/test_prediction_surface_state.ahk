; tests/unit/core/ui/tooltip/test_prediction_surface_state.ahk

; ==============================================================================
; MODULE: Prediction Surface State Tests
; DESCRIPTION:
; A prediction lives in the surface that shows it. These tests commit records to
; surfaces that have no window, and check what each reader answers, which render
; is refused and what the refusal leaves unchanged, who may accept or withdraw
; an offer, and the metrics queued once for each outcome. No timer runs: each
; one the code arms is recorded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(Timers) over an empty screen. Timers collects { Fn, Ms, Priority } of each
; SetTimer call; none of them runs.
_TTK_WithScreen(Body, More := Map()) {
	Timers := []
	Values := Map("_TooltipActiveSurface", 0, "_TooltipGeneration", 100, "_TooltipTimerGeneration", 100,
		"_TooltipPendingRequest", 0, "_TooltipRequestSerial", 50, "_TooltipDequeueItems", 0,
		"_TooltipDequeueActive", false, "_TooltipDequeueDeadlineTimer", 0, "_TooltipPositionRefinement", 0,
		"_LLM_TooltipMetricQueue", [], "_LLM_NavEventOwnerRecords", Map(), "_PrefixVisibleFireDecisions", [],
		"_KLLastShownSuggestion", "", "_TooltipParkedSurface", 0, "_TooltipPositionCache", false)
	for Name, Value in More
		Values[Name] := Value
	return _TTK_WithHooks(Map(SetTimer, (Fn := 0, Ms := 250, Priority := 0) => Timers.Push({ Fn: Fn, Ms: Ms, Priority: Priority })),
		() => _TTK_WithGlobals(Values, () => Body.Call(Timers)))
}

; The periods of the recorded timers armed for one named function.
_TTK_Periods(Timers, Fn) {
	Periods := []
	for Timer in Timers
		if (Timer.Fn == Fn)
			Periods.Push(Timer.Ms)
	return _TTK_Join(Periods)
}

; A surface without a window, drawn by the current render.
_TLSC_Surface() {
	global _TooltipGeneration
	return { Gui: 0, Rows: [], Border: 0, ContentHwnds: [], BorderHwnds: [], Generation: _TooltipGeneration,
		LlmPresented: 0, DecisionItems: [] }
}

; Commits a prediction and puts it on screen, as the presenter does.
_TLSC_Show(Slots := ["one", "two"], Active := 1, Meta := Map()) {
	global _TooltipActiveSurface, _TooltipGeneration
	Surface := _TLSC_Surface()
	_LLM_TooltipCommitSurfaceState(Slots, Active, _TooltipGeneration, Meta, Surface, 0)
	_TooltipActiveSurface := Surface
	return Surface
}

_TLSC_ShowLoading(Meta := 0) {
	global _TooltipActiveSurface
	Surface := _TLSC_Surface()
	AssertTrue(_LLM_TooltipCommitLoadingState(Meta, Surface, 0) == true)
	_TooltipActiveSurface := Surface
	return Surface
}

; What Body throws: its class, or "none".
_TTK_Thrown(Body) {
	try Body.Call()
	catch Any as Err
		return Type(Err)
	return "none"
}

_TTK_WhileSuspended(Body) {
	Suspend(1)
	try return Body.Call()
	finally Suspend(0)
}

; The metric queue as "kind app count" lines.
_TLSC_Metrics() {
	global _LLM_TooltipMetricQueue
	Lines := []
	for Event in _LLM_TooltipMetricQueue
		Lines.Push(Event.Kind . " " . Event.AppName . " " . Event.Count . "/" . _TTK_Join(Event.Slots, "+"))
	return _TTK_Join(Lines)
}





; =============================
; =============================
; ======= 2/ Committing =======
; =============================
; =============================

_TLSC_RecordFields(Timers) {
	Source := Map("hwnd", 7, "control", 8, "request_id", 9, "extra", 1)
	Slots := ["one", "two", "three"]
	Before := A_TickCount
	Surface := _TLSC_Show(Slots, 2, Map("offer_id", 5, "accept_source", Source, "app_name", "a.exe", "is_final", true,
		"timeout_ms", 60000.4, "nav_owner_exact_index", true))
	Record := Surface.LlmPresented, Life := Record.Lifecycle
	AssertEqual("prediction,2,1,1,100", _TTK_Join([Record.Kind, Record.ActiveIdx, Record.IsFinal,
		Record.NavOwnerRequireExactIndex, Record.Generation]))
	AssertEqual("one+two+three", _TTK_Join(Record.Slots, "+"))
	AssertEqual(2, Surface.RenderedActiveIdx)
	AssertEqual("5,a.exe,0,,60000", _TTK_Join([Life.OfferId, Life.AppName, Life.Suggested, Life.Outcome,
		Life.TimeoutDurationMs]))
	AssertEqual("7,8,9,3", _TTK_Join([Life.AcceptSource["hwnd"], Life.AcceptSource["control"],
		Life.AcceptSource["request_id"], Life.AcceptSource.Count]), "only the identity of the field is kept")
	Assert(Life.TimeoutOrigin >= Before && Life.TimeoutOrigin <= A_TickCount)
	AssertEqual(Life.TimeoutOrigin, Record.ShownAt)
	Assert(Record.TimeoutRemainingMs > 50000 && Record.TimeoutRemainingMs <= 60000)
	Slots.Push("later")
	AssertEqual("3,3", Record.Slots.Length . "," . Life.Slots.Length, "the caller's list is not shared")
	Assert(Record.Slots != Life.Slots)

	Partial := _TLSC_Show(["only"], 1, Map("accept_source", Map())).LlmPresented.Lifecycle.AcceptSource
	AssertEqual("0,0,0", _TTK_Join([Partial["hwnd"], Partial["control"], Partial["request_id"]]))
	Attached := []
	Surface := _TLSC_Surface()
	_TTK_WithHooks(Map(LLM_NavEventOwner_AttachRecord, (R, S) => Attached.Push(R == S.LlmPresented && S == Surface)),
		() => AssertTrue(_LLM_TooltipCommitSurfaceState(["one"], 1, 100, 0, Surface, 0) == true))
	AssertEqual("1", _TTK_Join(Attached), "the navigation owner learns the record")

	Bare := _TLSC_Show(["only"], 1, 0).LlmPresented
	AssertEqual("0,0,0,0,0", _TTK_Join([Bare.IsFinal, Bare.NavOwnerRequireExactIndex, Bare.ShownAt,
		Bare.TimeoutRemainingMs, Bare.Lifecycle.OfferId]))
	AssertEqual(",0,0,0", _TTK_Join([Bare.Lifecycle.AppName, Bare.Lifecycle.AcceptSource["hwnd"],
		Bare.Lifecycle.AcceptSource["control"], Bare.Lifecycle.AcceptSource["request_id"]]))
}
Test("prediction state: a commit records the offer it shows", () => _TTK_WithScreen(_TLSC_RecordFields))

_TLSC_CommitNormalises(Timers) {
	Active := (Index) => _TLSC_Show(["one", "two"], Index).LlmPresented.ActiveIdx
	AssertEqual("1,1,2,2", _TTK_Join([Active(-3), Active(0), Active(2), Active(9)]), "the active line is one that exists")
	Flag := (Value) => (R := _TLSC_Show(["one"], 1, Map("is_final", Value, "nav_owner_exact_index", Value)).LlmPresented,
		R.IsFinal . R.NavOwnerRequireExactIndex)
	AssertEqual("11,00,00,00", _TTK_Join([Flag(1), Flag("1"), Flag(0), Flag(2)]), "only a true integer is a yes")
	Timeout := (Value) => _TLSC_Show(["one"], 1, Map("timeout_ms", Value)).LlmPresented.Lifecycle.TimeoutDurationMs
	AssertEqual("0,0,60001,0", _TTK_Join([Timeout(-5), Timeout("soon"), Timeout(60000.6), Timeout(0)]))
}
Test("prediction state: a commit clamps its line, flags and lifetime", () => _TTK_WithScreen(_TLSC_CommitNormalises))

; The clock is read twice in a commit: here what remains is given.
_TLSC_LastMillisecond(Timers) {
	Commit := (Left, Lifetime) => _TTK_WithHooks(Map(TickRemaining, (Origin, Duration, *) => Left),
		() => _TLSC_Show(["one"], 1, Map("timeout_ms", Lifetime)).LlmPresented.TimeoutRemainingMs)
	AssertEqual("1,1", Commit(1, 1) . "," . Commit(1, 500), "one millisecond is time left")
	AssertEqual("Error", _TTK_Thrown(() => Commit(0, 1)))
	AssertEqual(0, Commit(5, 0), "without a lifetime nothing is left to count")
}
Test("prediction state: an offer lives to its last millisecond", () => _TTK_WithScreen(_TLSC_LastMillisecond))

_TLSC_CommitRefusals(Timers) {
	global _TooltipGeneration
	Commit := (Meta := 0, Retired := 0, Slots := ["one"], Generation := 100, Surface := 0) => (
		Candidate := IsObject(Surface) ? Surface : _TLSC_Surface(),
		Thrown := _TTK_Thrown(() => _LLM_TooltipCommitSurfaceState(Slots, 1, Generation, Meta, Candidate, Retired)),
		AssertEqual(Thrown == "none", IsObject(Candidate.LlmPresented), "a refused render attaches nothing"), Thrown)
	AssertEqual("none", Commit())
	AssertEqual("TypeError", _TTK_Thrown(() => _LLM_TooltipCommitSurfaceState(["one"], 1, 100, 0, 0, 0)))
	AssertEqual("Error", Commit(, , , 99), "a render reserved before the current one")
	Older := _TLSC_Surface()
	Older.Generation := 99
	AssertEqual("Error", Commit(, , , 100, Older), "a surface of another render")
	AssertEqual("ValueError", Commit(, , []))
	AssertEqual("ValueError", Commit(, , "one"))
	AssertEqual("TooltipLlmStaleRenderError", Commit(Map("render_guard", () => false)))
	AssertEqual("none", Commit(Map("render_guard", () => true)))
	AssertEqual("TooltipNavOwnerRetryError", _TTK_WhileSuspended(() => Commit()))
	AssertEqual("TooltipNavOwnerRetryError", _TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true),
		() => Commit()))

	Previous := (Outcome, Kind := "prediction", More := Map()) => (R := { Kind: Kind,
		Lifecycle: { Outcome: Outcome, OfferId: 5 } }, _TLSC_Assign(R, More), { LlmPresented: R })
	AssertEqual("none", Commit(, Previous("")))
	for Outcome in ["claimed", "accepted", "dismissed"]
		AssertEqual("TooltipLlmTerminalOutcomeError", Commit(, Previous(Outcome)), Outcome . " pixels are not replaced")
	AssertEqual("none", Commit(, Previous("dismissed", , Map("WithdrawalPending", true))), "a withdrawn offer is")
	AssertEqual("TooltipLlmTerminalOutcomeError", Commit(, Previous("dismissed", , Map("WithdrawalPending", false))))
	AssertEqual("TooltipLlmTerminalOutcomeError", Commit(, Previous("claimed", , Map("WithdrawalPending", true))))
	AssertEqual("none", Commit(, Previous("dismissed", "loading")), "the waiting panel always is")
	AssertEqual("TypeError", Commit(, { LlmPresented: { Kind: "prediction" } }))
	AssertEqual("TypeError", Commit(, { LlmPresented: { Kind: "prediction", Lifecycle: 0 } }))
	AssertEqual("TypeError", Commit(, { LlmPresented: { Kind: "prediction", Lifecycle: {} } }))
	AssertEqual("TypeError", Commit(Map("lifecycle", {})))
	AssertEqual("TooltipLlmTerminalOutcomeError", Commit(Map("lifecycle", { Outcome: "claimed" })))
}

_TLSC_Assign(Target, Values) {
	for Name, Value in Values
		Target.%Name% := Value
	return Target
}
Test("prediction state: a render that lost its turn is refused, and attaches nothing",
	() => _TTK_WithScreen(_TLSC_CommitRefusals))

_TLSC_SameOfferKeepsItsLifecycle(Timers) {
	A := _TLSC_Show(["one"], 1, Map("offer_id", 5, "app_name", "a.exe", "accept_source", Map("hwnd", 7),
		"timeout_ms", 60000))
	Life := A.LlmPresented.Lifecycle
	Life.TimeoutOrigin -= 1000
	Commit := (Meta) => (S := _TLSC_Surface(), _LLM_TooltipCommitSurfaceState(["one", "two"], 1, 100, Meta, S, A),
		S.LlmPresented)
	Origin := Life.TimeoutOrigin
	B := Commit(Map("offer_id", 5, "timeout_ms", 99000))
	Assert(B.Lifecycle == Life, "another line of the same offer")
	AssertEqual("a.exe,7,2," . Origin . ",60000," . Origin, _TTK_Join([Life.AppName, Life.AcceptSource["hwnd"],
		Life.Slots.Length, Life.TimeoutOrigin, Life.TimeoutDurationMs, B.ShownAt]),
		"what the new render does not say is kept, and its lifetime does not restart")
	Assert(B.TimeoutRemainingMs <= 59000)
	Commit(Map("offer_id", 5, "app_name", "b.exe", "accept_source", Map("hwnd", 8)))
	AssertEqual("b.exe,8", Life.AppName . "," . Life.AcceptSource["hwnd"])
	Assert(Commit(Map("offer_id", 6)).Lifecycle != Life, "another offer")
	Life.OfferId := 0
	Assert(Commit(Map()).Lifecycle != Life, "offers without an identity are never the same")
	Assert(Commit(Map("lifecycle", Life)).Lifecycle == Life, "a repaint names its own")
	A.LlmPresented.Kind := "loading", Life.OfferId := 5
	Assert(Commit(Map("offer_id", 5)).Lifecycle != Life, "the waiting panel's is not a prediction's")

	A.LlmPresented.Kind := "prediction"
	Life.TimeoutOrigin := A_TickCount - 60000
	Expired := _TLSC_Surface()
	AssertEqual("Error", _TTK_Thrown(() => _LLM_TooltipCommitSurfaceState(["late"], 1, 100,
		Map("offer_id", 5, "app_name", "late.exe"), Expired, A)))
	AssertEqual("b.exe,2,0", _TTK_Join([Life.AppName, Life.Slots.Length, Expired.LlmPresented]),
		"an expired render does not rewrite the visible offer")
}
Test("prediction state: renders of one offer share its lifecycle", () => _TTK_WithScreen(_TLSC_SameOfferKeepsItsLifecycle))

_TLSC_RenderGuard() {
	Current := (Guard) => _LLM_TooltipRenderGuardIsCurrent(Map("render_guard", Guard))
	AssertTrue(_LLM_TooltipRenderGuardIsCurrent(0) == true, "no guard, no refusal")
	AssertTrue(_LLM_TooltipRenderGuardIsCurrent(Map()) == true)
	AssertTrue(Current(() => true) == true)
	for Answer in [false, "1", 2, "", "yes"]
		AssertTrue(!Current(((Value) => () => Value)(Answer)), "« " . Answer . " » is not a yes")
	AssertTrue(!Current(_TPRB_Throw), "a guard that fails is a no")
	AssertTrue(!Current("guard"), "one that cannot be asked is a no")
	Id := (Value) => LLM_TooltipRenderGenerationIsCurrent(Value)
	AssertTrue(!Id(0) && !Id("7") && !Id(6) && Id(7))
	_TTK_WithGlobals(Map("_TooltipGeneration", 1), () => AssertTrue(Id(1) == true, "the first render is one"))
}
Test("prediction state: a render guard must answer true", () => _TTK_WithGlobals(Map("_TooltipGeneration", 7),
	_TLSC_RenderGuard))

_TLSC_Loading(Timers) {
	Surface := _TLSC_ShowLoading(Map("offer_id", 5, "accept_source", Map("hwnd", 7), "app_name", "a.exe"))
	Record := Surface.LlmPresented, Life := Record.Lifecycle
	AssertEqual("loading,0,0,0,0,100,0", _TTK_Join([Record.Kind, Record.Slots.Length, Record.ActiveIdx, Record.IsFinal,
		Record.ShownAt, Record.Generation, Record.TimeoutRemainingMs]))
	AssertEqual("5,7,a.exe,0,0,,0,0", _TTK_Join([Life.OfferId, Life.AcceptSource["hwnd"], Life.AppName, Life.Slots.Length,
		Life.Suggested, Life.Outcome, Life.TimeoutOrigin, Life.TimeoutDurationMs]))
	Commit := (Meta := 0) => _TTK_Thrown(() => _LLM_TooltipCommitLoadingState(Meta, _TLSC_Surface(), 0))
	AssertEqual(0, _TLSC_ShowLoading().LlmPresented.Lifecycle.OfferId)
	AssertEqual("none", Commit())
	AssertEqual("TooltipLlmStaleRenderError", Commit(Map("render_guard", () => false)))
	AssertEqual("TooltipNavOwnerRetryError", _TTK_WhileSuspended(() => Commit()))
	AssertEqual("TooltipNavOwnerRetryError", _TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true),
		() => Commit()))
	AssertEqual("TypeError", _TTK_Thrown(() => _LLM_TooltipCommitLoadingState(0, 0, 0)))
	AssertEqual("Error", _TTK_Thrown(() => _LLM_TooltipCommitLoadingState(0, { Generation: 99 }, 0)))
}
Test("prediction state: the waiting panel offers nothing", () => _TTK_WithScreen(_TLSC_Loading))





; ==========================
; ==========================
; ======= 3/ Readers =======
; ==========================
; ==========================

; Every reader's answer for what is on screen.
_TLSC_Readers() {
	Slots := LLM_TooltipGetSlots()
	return _TTK_Join([LLM_TooltipIsVisible(), LLM_TooltipOwnsSurface(), LLM_TooltipIsLoading(),
		"« " . LLM_TooltipGetText() . " »", _TTK_Join(Slots, "+"), LLM_TooltipGetActiveIdx(),
		IsObject(LLM_TooltipGetPresentedToken()), IsObject(LLM_TooltipGetAcceptSnapshot())])
}

_TLSC_ReadersFollowTheSurface(Timers) {
	global _TooltipActiveSurface, _TooltipGeneration
	AssertEqual("0,0,0,«  »,,1,0,0", _TLSC_Readers(), "nothing on screen")
	AssertEqual("0,0,0", _TTK_Join([LLM_TooltipGetPresentedToken(), LLM_TooltipGetAcceptSnapshot(),
		_LLM_TooltipGetCurrentPresentation()]))
	AssertEqual(0, LLM_TooltipWithdrawExact({}))
	_TooltipActiveSurface := _TLSC_Surface()
	AssertEqual("0,0,0,«  »,,1,0,0", _TLSC_Readers(), "a hotstring preview is no prediction")
	AssertTrue(TooltipIsVisible() == true)
	_TLSC_ShowLoading()
	AssertEqual("1,0,1,«  »,,0,1,0", _TLSC_Readers())
	AssertTrue(TooltipIsVisible() == false, "a prediction's surface is not a preview")
	Surface := _TLSC_Show(["one", { Text: "two" }], 2)
	AssertEqual("two", LLM_TooltipGetText())
	Assert(LLM_TooltipGetPresentedToken() == Surface.LlmPresented)
	AssertEqual("1,1,0,2,1", _TTK_Join([LLM_TooltipIsVisible(), LLM_TooltipOwnsSurface(), LLM_TooltipIsLoading(),
		LLM_TooltipGetActiveIdx(), IsObject(LLM_TooltipGetAcceptSnapshot())]))
	LLM_TooltipGetSlots().Pop()
	AssertEqual(2, LLM_TooltipGetSlots().Length, "the slots are answered as a copy")
	_TooltipGeneration += 1
	AssertEqual("two", LLM_TooltipGetText(), "a render being built does not take the visible one's place")
	Surface.Generation += 1
	AssertEqual("0,0,0,«  »,,1,0,0", _TLSC_Readers(), "a record of another surface is not shown")
	AssertEqual(0, _LLM_TooltipGetCurrentPresentation())
}
Test("prediction state: the readers answer for the surface on screen", () => _TTK_WithScreen(_TLSC_ReadersFollowTheSurface))

_TLSC_OnlyPaintedTextIsOffered(Timers) {
	Surface := _TLSC_Show(["one", "two"], 1)
	Record := Surface.LlmPresented
	Offered := () => (S := LLM_TooltipGetAcceptSnapshot(), LLM_TooltipGetText() . "," . (IsObject(S) ? 1 : S == 0 ? 0 : "?"))
	Moves := []
	_TTK_WithHooks(Map(LLM_NavEventOwner_SyncRecord, (R, *) => (Moves.Push(R == Record), R.ActiveIdx := 2, true)), () => (
		AssertEqual("two", LLM_TooltipGetSlots()[2]), AssertEqual(1, Moves.Length), Record.ActiveIdx := 1,
		AssertEqual(2, LLM_TooltipGetActiveIdx(), "the navigation owner's own line is read first")))
	AssertEqual("1,1", _TTK_Join(Moves))
	Record.ActiveIdx := 1
	AssertEqual("one,1", Offered())
	Record.ActiveIdx := 2
	AssertEqual(",0", Offered(), "the marker moved but its line is not painted yet")
	Surface.RenderedActiveIdx := 2
	AssertEqual("two,1", Offered())
	for Index in [0, 3] {
		Record.ActiveIdx := Index, Surface.RenderedActiveIdx := Index
		AssertEqual(",0", Offered(), "line " . Index . " does not exist")
	}
	Record.ActiveIdx := 1, Surface.RenderedActiveIdx := "1"
	AssertEqual(",0", Offered())
	Surface.DeleteProp("RenderedActiveIdx")
	AssertEqual(",0", Offered())
	AssertTrue(!_LLM_TooltipPresentationIndexIsPainted(0))
	AssertTrue(!_LLM_TooltipPresentationIndexIsPainted({ Record: 0, Surface: Surface }))
	AssertTrue(!_LLM_TooltipPresentationIndexIsPainted({ Record: Record, Surface: 0 }))
	Surface.RenderedActiveIdx := 1
	_TTK_WithHooks(Map(LLM_NavEventOwner_SyncRecord, (R, *) => R != Record),
		() => AssertEqual(",0", Offered(), "nor text whose native owner is unsure"))
	Record.WithdrawalPending := true
	AssertEqual("", LLM_TooltipGetText(), "nor withdrawn text")
	Record.WithdrawalPending := false
	AssertEqual("one,1", Offered())
	Record.Slots[1] := ""
	AssertEqual(",0", Offered(), "an empty line inserts nothing")
	Record.Slots[1] := "one", Record.Lifecycle.Outcome := "claimed"
	AssertEqual(0, LLM_TooltipGetAcceptSnapshot(), "an offer already taken")
}
Test("prediction state: only the painted line is offered", () => _TTK_WithScreen(_TLSC_OnlyPaintedTextIsOffered))

_TLSC_SnapshotIsACopy(Timers) {
	Surface := _TLSC_Show(["one", "two"], 2, Map("accept_source", Map("hwnd", 7, "control", 8, "request_id", 9),
		"app_name", "a.exe"))
	Record := Surface.LlmPresented
	Snapshot := LLM_TooltipGetAcceptSnapshot()
	Assert(Snapshot.Record == Record && Snapshot.Surface == Surface && Snapshot.Lifecycle == Record.Lifecycle)
	AssertEqual("two,2,a.exe,one+two,7,8,9", _TTK_Join([Snapshot.Text, Snapshot.ActiveIdx, Snapshot.AppName,
		_TTK_Join(Snapshot.Slots, "+"), Snapshot.AcceptSource["hwnd"], Snapshot.AcceptSource["control"],
		Snapshot.AcceptSource["request_id"]]))
	Assert(Snapshot.Slots != Record.Slots && Snapshot.AcceptSource != Record.Lifecycle.AcceptSource)
}
Test("prediction state: an acceptance snapshot is a copy of the offer", () => _TTK_WithScreen(_TLSC_SnapshotIsACopy))

_TLSC_Grace(Timers) {
	AssertTrue(!LLM_TooltipInGracePeriod())
	Record := _TLSC_Show(["one"], 1, Map("timeout_ms", 60000)).LlmPresented
	AssertTrue(LLM_TooltipInGracePeriod() == true, "just shown")
	Record.ShownAt := A_TickCount - 600
	AssertTrue(!LLM_TooltipInGracePeriod(), "over at its last millisecond")
	Record.ShownAt := 0
	AssertTrue(!LLM_TooltipInGracePeriod(), "never stamped")
	Record.ShownAt := A_TickCount, Record.Kind := "loading"
	AssertTrue(!LLM_TooltipInGracePeriod(), "the waiting panel has none")
}
Test("prediction state: a prediction is protected for its first moments", () => _TTK_WithScreen(_TLSC_Grace,
	Map("_LLM_TOOLTIP_MIN_DISPLAY_MS", 600)))





; ===========================
; ===========================
; ======= 4/ Outcomes =======
; ===========================
; ===========================

_TLSC_ClaimIsExact(Timers) {
	Surface := _TLSC_Show(["one", "two"], 2)
	Record := Surface.LlmPresented, Life := Record.Lifecycle
	Claim := (R := Record, S := Surface, Index := 2) => LLM_TooltipClaimAcceptance(R, S, Index)
	AssertEqual(0, Claim(0))
	AssertEqual(0, Claim(, 0))
	AssertEqual(0, Claim(, , "2"))
	AssertEqual(0, Claim(Record.Clone()), "an equal record is not that one")
	AssertEqual(0, Claim(, Surface.Clone()))
	AssertEqual(0, Claim(, , 1), "another line than the painted one")
	for Index in [0, 3] {
		Surface.RenderedActiveIdx := Index
		AssertEqual(0, Claim(, , Index))
	}
	Surface.RenderedActiveIdx := "2"
	AssertEqual(0, Claim())
	Surface.DeleteProp("RenderedActiveIdx")
	AssertEqual(0, Claim())
	Surface.RenderedActiveIdx := 2
	Record.Kind := "loading"
	AssertEqual(0, Claim())
	Record.Kind := "prediction"
	_TTK_WithHooks(Map(LLM_NavEventOwner_ClaimAcceptance, (*) => false), () => AssertEqual(0, Claim()))
	AssertEqual("", Life.Outcome, "a refused claim changes nothing")
	Assert(Claim() == Life)
	AssertEqual("claimed", Life.Outcome)
	AssertEqual(0, Claim(), "an offer is taken once")
	Surface.RenderedActiveIdx := 1, Life.Outcome := ""
	Assert(Claim(, , 1) == Life, "the first line too")
	AssertFalse(A_IsCritical)
}
Test("prediction state: only the painted line of the exact offer is claimed", () => _TTK_WithScreen(_TLSC_ClaimIsExact))

_TLSC_FinalizeOnce(Timers) {
	Life := (Outcome, Suggested) => { Outcome: Outcome, Suggested: Suggested, AppName: "a.exe", Slots: ["one", "two"] }
	AssertTrue(LLM_TooltipFinalizeAcceptance(0, true) == false)
	for Outcome in ["", "accepted", "dismissed"] {
		L := Life(Outcome, true)
		AssertTrue(LLM_TooltipFinalizeAcceptance(L, true) == false, "only a claimed offer ends")
		AssertEqual(Outcome, L.Outcome)
	}
	AssertEqual(0, Timers.Length)
	L := Life("claimed", true)
	AssertTrue(LLM_TooltipFinalizeAcceptance(L, true) == true)
	AssertEqual("accepted", L.Outcome)
	AssertEqual("", _TLSC_Metrics(), "an acceptance is not a dismissal")
	AssertEqual("-1", _TTK_Periods(Timers, _LLM_TooltipDrainMetricQueue))
	L := Life("claimed", false)
	LLM_TooltipFinalizeAcceptance(L, false)
	AssertEqual("dismissed", L.Outcome)
	AssertEqual("", _TLSC_Metrics(), "an offer never seen is not counted")
	LLM_TooltipFinalizeAcceptance(Life("claimed", true), false)
	AssertEqual("dismissed a.exe 2/one+two", _TLSC_Metrics())
}
Test("prediction state: a claimed offer ends once, accepted or dismissed", () => _TTK_WithScreen(_TLSC_FinalizeOnce))

_TLSC_SuggestedAndRetired(Timers) {
	Surface := _TLSC_Show(["one", "two"], 1, Map("app_name", "a.exe"))
	Record := Surface.LlmPresented, Life := Record.Lifecycle
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(0) == false)
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(Surface) == false, "a streaming line is not a suggestion yet")
	Record.IsFinal := true
	Record.Kind := "loading"
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(Surface) == false)
	Record.Kind := "prediction", Life.Outcome := "claimed"
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(Surface) == false)
	Life.Outcome := ""
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(Surface) == true)
	AssertTrue(Life.Suggested == true)
	AssertTrue(_LLM_TooltipMarkSurfaceSuggested(Surface) == false, "counted once")
	AssertEqual("suggested a.exe 2/one+two", _TLSC_Metrics())

	Assert(_LLM_TooltipRetireSurfaceRecord(Surface, Life) == Record)
	AssertEqual("", Life.Outcome, "a repaint of the same offer does not end it")
	Assert(_LLM_TooltipRetireSurfaceRecord(Surface, { Outcome: "" }) == Record)
	AssertEqual("dismissed", Life.Outcome)
	AssertEqual("suggested a.exe 2/one+two,dismissed a.exe 2/one+two", _TLSC_Metrics())
	_LLM_TooltipRetireSurfaceRecord(Surface)
	Life.Outcome := "claimed"
	_LLM_TooltipRetireSurfaceRecord(Surface)
	AssertEqual("claimed", Life.Outcome, "a claimed offer belongs to its sender")
	AssertEqual(2, _LLM_TooltipMetricQueue.Length)
	Unseen := _TLSC_Show(["one"])
	_LLM_TooltipRetireSurfaceRecord(Unseen)
	AssertEqual("dismissed", Unseen.LlmPresented.Lifecycle.Outcome)
	AssertEqual(2, _LLM_TooltipMetricQueue.Length)
	AssertEqual(0, _LLM_TooltipRetireSurfaceRecord(0))
	AssertEqual(0, _LLM_TooltipRetireSurfaceRecord({ LlmPresented: { Kind: "prediction" } }))
	AssertEqual(0, _LLM_TooltipPresentedFromSurface({}))
	AssertEqual(0, _LLM_TooltipPresentedFromSurface({ LlmPresented: 5 }))
	AssertTrue(_LLM_TooltipQueueMetricUnsafe("suggested", 0) == false)
	AssertTrue(_LLM_TooltipQueueMetricUnsafe("suggested", Life) == true)
}
Test("prediction state: an offer is suggested once and dismissed once", () => _TTK_WithScreen(_TLSC_SuggestedAndRetired))

; The dismissal sink is not loaded by the suite: a recording one stands for it.
_TLSC_MetricsAreDrained(Lines) {
	global _LLM_TooltipMetricQueue, KL_LogLlmDismissed
	Sent := []
	Queue := []
	for Kind in ["suggested", "dismissed", "other"]
		Queue.Push({ Kind: Kind, AppName: Kind . ".exe", Slots: ["one", "two"], Count: 2 })
	_LLM_TooltipMetricQueue := Queue
	Failing := false
	Suggested := (App, Count) => (Failing ? _TPRB_Throw() : 0, Sent.Push("suggested " . App . " " . Count))
	KL_LogLlmDismissed := (App, Slots) => Sent.Push("dismissed " . App . " " . _TTK_Join(Slots, "+"))
	try _TTK_WithHooks(Map(KL_LogLlmSuggested, Suggested), Drain)
	finally KL_LogLlmDismissed := unset
	Drain() {
		_LLM_TooltipDrainMetricQueue()
		AssertEqual("suggested suggested.exe 2,dismissed dismissed.exe one+two", _TTK_Join(Sent))
		AssertEqual(0, _LLM_TooltipMetricQueue.Length)
		_LLM_TooltipDrainMetricQueue()
		AssertEqual(2, Sent.Length, "nothing is sent twice")
		Failing := true
		_LLM_TooltipMetricQueue := Queue
		_LLM_TooltipDrainMetricQueue()
		AssertEqual(3, Sent.Length, "one that fails does not lose the next")
		_LLM_TooltipMetricQueue := [Queue[2]]
		_LLM_TooltipDrainMetricQueue()
		AssertEqual("4,0", Sent.Length . "," . _LLM_TooltipMetricQueue.Length, "a lone event is sent too")
	}
	AssertEqual(1, _TUBC_CountLines(Lines, "LLM lifecycle metric 'suggested' failed: injected native failure."))
}
Test("prediction state: the queued metrics are sent once", () => _TUBC_WithLog(
	(Lines) => _TTK_WithScreen((Timers) => _TLSC_MetricsAreDrained(Lines))))

_TLSC_WithdrawRevokesAtOnce(Timers) {
	Surface := _TLSC_Show(["one"], 1)
	Record := Surface.LlmPresented
	AssertEqual(0, LLM_TooltipWithdrawExact(0))
	AssertEqual(0, LLM_TooltipWithdrawExact(Record.Clone()))
	AssertEqual(0, Timers.Length)
	Assert(LLM_TooltipWithdrawExact(Record) == Record)
	AssertEqual("dismissed,1", Record.Lifecycle.Outcome . "," . Record.WithdrawalPending)
	AssertEqual("", LLM_TooltipGetText())
	Assert(_TooltipActiveSurface == Surface, "its pixels stay until their own hide")
	AssertEqual("-1", _TTK_Periods(Timers, _LLM_TooltipDrainMetricQueue))
	Assert(LLM_TooltipWithdrawExact(Record) == Record)
	AssertEqual("-1", _TTK_Periods(Timers, _LLM_TooltipDrainMetricQueue), "withdrawn once")

	Record := _TLSC_Show(["one"], 1).LlmPresented
	Record.Lifecycle.Outcome := "claimed"
	LLM_TooltipWithdrawExact(Record, true)
	AssertEqual("accepted", Record.Lifecycle.Outcome)
	Record := _TLSC_Show(["one"], 1).LlmPresented
	Record.Lifecycle.Outcome := "claimed"
	LLM_TooltipWithdrawExact(Record)
	AssertEqual("claimed", Record.Lifecycle.Outcome, "the sender's transaction is not rewritten")
	Swaps := [], Answer := Map("n", 1)
	Withdraw := () => (Swaps.Length := 0, Shown := _TLSC_Show(["one"], 1), _TTK_WithHooks(Map(
		LLM_NavEventOwner_BeginSurfaceSwap, (Old, New) => (Swaps.Push(Old == Shown, New), Answer),
		LLM_NavEventOwner_CommitSurfaceSwap, (Swap, Keep) => Swaps.Push(Swap == Answer, Keep)),
		() => LLM_TooltipWithdrawExact(Shown.LlmPresented)), _TTK_Join(Swaps))
	AssertEqual("1,0,1,1", Withdraw(), "the navigation owner lets go, and the surface stays")
	Answer := Map("retry", true)
	AssertEqual("1,0", Withdraw())
	Answer := false
	AssertEqual("1,0", Withdraw())
	Loading := _TLSC_ShowLoading().LlmPresented
	Swaps := []
	_TTK_WithHooks(Map(LLM_NavEventOwner_BeginSurfaceSwap, (Args*) => (Swaps.Push(Args), 0)),
		() => LLM_TooltipWithdrawExact(Loading))
	AssertEqual(0, Swaps.Length, "a waiting panel owns no navigation")
	AssertTrue(Loading.WithdrawalPending == true)
}
Test("prediction state: a withdrawal revokes the offer before its pixels go",
	() => _TTK_WithScreen(_TLSC_WithdrawRevokesAtOnce))

; A prediction is hidden even while preview rows leave on their own.
_TLSC_HideNamesItsRecord(Timers) {
	global _TooltipActiveSurface, _LLM_Tooltip_Chain, _TooltipDequeueActive
	_TooltipDequeueActive := true
	Surface := _TLSC_Show(["one"], 1)
	Record := Surface.LlmPresented
	AssertTrue(LLM_TooltipHide(false, unset, unset, { Lifecycle: { Outcome: "" } }) == false, "another offer")
	AssertTrue(LLM_TooltipHide(false, unset, unset, {}) == false)
	AssertTrue(LLM_TooltipHide(false, 99) == false, "an older render")
	AssertTrue(LLM_TooltipHide(false, 100, 49) == false, "an older request")
	Assert(_TooltipActiveSurface == Surface)
	AssertEqual(5, _LLM_Tooltip_Chain.StartTick, "a refused hide keeps the chain's timings")
	AssertTrue(LLM_TooltipHide(false, unset, unset, { Lifecycle: Record.Lifecycle }) == true, "a repaint of the same offer")
	AssertEqual("0,0,dismissed", _TTK_Join([_TooltipActiveSurface, _LLM_Tooltip_Chain.StartTick, Record.Lifecycle.Outcome]))
	AssertTrue(LLM_TooltipHide(false, unset, unset, Record) == false, "already gone")

	Record := _TLSC_Show(["one"], 1).LlmPresented
	AssertTrue(LLM_TooltipHide(false, unset, unset, Record) == true)
	Record := _TLSC_Show(["one"], 1).LlmPresented
	Record.Lifecycle.Outcome := "claimed"
	_TooltipDequeueActive := true
	AssertTrue(LLM_TooltipHide(true) == true)
	AssertEqual("accepted", Record.Lifecycle.Outcome)
	_TLSC_Show(["one"], 1)
	_TooltipDequeueActive := true
	AssertTrue(LLM_TooltipHide(false, _TooltipGeneration) == true)
	_TLSC_Show(["one"], 1)
	_TooltipDequeueActive := true
	AssertTrue(LLM_TooltipHide(false, _TooltipGeneration, _TooltipRequestSerial) == true)
	AssertEqual(0, _TooltipActiveSurface)
}
_TLSC_HideIsTraced(Lines) {
	_TTK_WithScreen((Timers) => (_TLSC_Show(["one"]), LLM_TooltipHide(true), _TLSC_ShowLoading(), LLM_TooltipHide(),
		LLM_TooltipHide()), Map("_LOGGER_DEBUG_ENABLED", true))
	Line := (Accepted, Loading) => _TUBC_CountLines(Lines, "HIDE prediction via LLM_TooltipHide (accepted=" . Accepted
		. ", was visible=true loading=" . Loading . ").")
	AssertEqual("1,1", Line("true", "false") . "," . Line("false", "true"))
	AssertEqual(2, _TUBC_CountLines(Lines, "HIDE prediction via"), "hiding nothing is not worth a line")
}
Test("prediction state: a hide says what it removed", () => _TUBC_WithLog(_TLSC_HideIsTraced))

Test("prediction state: a hide names the offer or render it removes", () => _TTK_WithScreen(_TLSC_HideNamesItsRecord,
	Map("_LLM_Tooltip_Chain", { StartTick: 5, FirstShowTick: 0, LastUpdateTick: 0, TtftMs: 0, TtltMs: 0 })))





; =============================
; =============================
; ======= 5/ Navigation =======
; =============================
; =============================

_TLSC_CycleNeedsTwoOpenLines(Timers) {
	global _TooltipActiveSurface
	Moves := []
	Cycle := (Delta, Accept := true) => LLM_TooltipCycleActiveIdx(Delta, (Index) => (Moves.Push(Index), Accept))
	Surface := _TLSC_Show(["one", "two", "three"], 3)
	Record := Surface.LlmPresented
	Unowned := (Why := "") => (AssertTrue(!LLM_TooltipNavCycleIsOwned(), Why), AssertEqual(0, _LLM_TooltipNavCycleRecord(), Why))
	Unowned("the native owner does not route it")
	_TTK_WithHooks(Map(LLM_NavEventOwner_RoutesRecord, (R) => true, LLM_TooltipSetActiveIdx, (Index) => (Moves.Push(Index), true)),
		() => AssertEqual(1, LLM_TooltipCycleActiveIdx(1), "without another mover the panel is repainted"))
	AssertEqual("1", _TTK_Join(Moves))
	Moves.Length := 0
	AssertEqual(0, Cycle(1))
	_TTK_WithHooks(Map(LLM_NavEventOwner_RoutesRecord, (R) => R == Record), Routed)
	Routed() {
		AssertTrue(LLM_TooltipNavCycleIsOwned() == true)
		AssertEqual("1,2,0", _TTK_Join([Cycle(1), Cycle(-1), Cycle(1, false)]), "past the last line comes the first")
		AssertEqual("1,2,1", _TTK_Join(Moves))
		for Delta in [0, 2, -2, "1", 1.0]
			AssertEqual("ValueError", _TTK_Thrown(((D) => () => Cycle(D))(Delta)))
		Record.Lifecycle.Outcome := "claimed"
		Unowned("an offer already taken")
		Record.Lifecycle.Outcome := "", Record.Kind := "loading"
		Unowned()
		Record.Kind := "prediction", Record.Slots := ["one", "two"]
		AssertTrue(LLM_TooltipNavCycleIsOwned() == true, "two lines are enough")
		Record.Slots := ["one"]
		Unowned("one line leaves the key to the application")
		Record.Slots := 0
		Unowned()
		Record.Slots := ["one", "two"], Record.Lifecycle := 0
		Unowned()
		Record.DeleteProp("Lifecycle")
		Unowned()
		_TooltipActiveSurface := 0
		AssertEqual(0, Cycle(1))
	}
	AssertEqual(3, Moves.Length)
}
Test("prediction state: the chord cycles an open offer of two lines or more",
	() => _TTK_WithScreen(_TLSC_CycleNeedsTwoOpenLines))

_TLSC_RepaintKeepsTheOffer(Timers) {
	global _TooltipActiveSurface
	Shown := []
	Show := (Slots, Active, IsFinal, Meta) => (Shown.Push([Slots, Active, IsFinal, Meta]), 777)
	Loading := _TLSC_ShowLoading()
	_TTK_WithHooks(Map(LLM_TooltipShow, Show), Repaint)
	Repaint() {
		AssertTrue(LLM_TooltipSetActiveIdx(1) == false, "a waiting panel has no line")
		Surface := _TLSC_Show(["one", "two"], 1, Map("offer_id", 5, "app_name", "a.exe", "is_final", true,
			"timeout_ms", 60000, "accept_source", Map("hwnd", 7)))
		Record := Surface.LlmPresented, Life := Record.Lifecycle
		AssertEqual(777, LLM_TooltipSetActiveIdx(9))
		LLM_TooltipSetActiveIdx(-1)
		LLM_TooltipSetActiveIdx(2)
		AssertEqual("2,1,2", _TTK_Join([Shown[1][2], Shown[2][2], Shown[3][2]]), "a line that exists")
		AssertEqual(1, Record.ActiveIdx, "the visible line changes with its pixels")
		AssertEqual("one+two,1", _TTK_Join(Shown[1][1], "+") . "," . Shown[1][3])
		Meta := Shown[1][4]
		AssertEqual("5,a.exe,60000,7,0", _TTK_Join([Meta["offer_id"], Meta["app_name"], Meta["timeout_ms"],
			Meta["accept_source"]["hwnd"], Meta.Has("nav_owner_exact_index")]))
		Assert(Meta["lifecycle"] == Life)

		Shown := []
		Record.ActiveIdx := 2
		Paint := (R := Record, S := Surface) => _LLM_TooltipRenderOwnedNavigation(R, S)
		AssertTrue(!Paint(0) && !Paint(, 0) && !Paint(Record.Clone()) && !Paint(, Surface.Clone()))
		Record.ActiveIdx := 3
		AssertTrue(!Paint())
		Record.ActiveIdx := 0
		AssertTrue(!Paint())
		AssertEqual(0, Shown.Length)
		for Index in [1, 2] {
			Record.ActiveIdx := Index
			AssertEqual(777, Paint())
			AssertEqual(Index, Shown[Index][2])
		}
		Meta := Shown[2][4]
		AssertEqual("5,a.exe,60000,7,1,1", _TTK_Join([Meta["offer_id"], Meta["app_name"], Meta["timeout_ms"],
			Meta["accept_source"]["hwnd"], Meta["nav_owner_exact_index"], Shown[2][3]]))
		Assert(Meta["lifecycle"] == Life && Shown[2][1] != Record.Slots)
		Record.Slots := 0
		AssertTrue(!Paint())
		_TooltipActiveSurface := 0
		AssertTrue(!Paint())
	}
}
Test("prediction state: a navigation repaint draws the same offer at another line",
	() => _TTK_WithScreen(_TLSC_RepaintKeepsTheOffer))
