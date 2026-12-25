; tests/unit/core/ui/tooltip/test_prediction_render_admission.ahk

; ==============================================================================
; MODULE: Prediction Render Admission Tests
; DESCRIPTION:
; From a payload to a drawn panel: which slots are kept, when the waiting panel
; stands in, what a render reserves before it builds, how the previous offer
; keeps its deadline meanwhile, which hotstring rows head the panel, and every
; piece of text the panel draws, with its place, colour and style.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ What is shown =======
; ================================
; ================================

; Runs Body(Built) with the builder and the waiting panel recorded instead of drawn.
_TLAC_With(Body, Answer := true) {
	return () => _TLAC_Run(Body, Answer, [], { Color: "", HasOverride: false, Delay: 9 })
}

_TLAC_Run(Body, Answer, Built, Resolved) {
	return _TTK_WithScreen((Timers) => _TTK_WithHooks(Map(
		_TooltipBuildGuiLlm, (Slots, Active, Generation, Meta, Serial) => (Built.Push({ Slots: Slots, Active: Active,
			Generation: Generation, Meta: Meta, Serial: Serial }), HasMethod(Answer, "Call") ? Answer.Call() : Answer),
		LLM_TooltipShowLoading, (Meta := 0) => (Built.Push({ Loading: true, Meta: Meta }), true),
		LLM_TooltipRefreshChainTiming, () => Built.Push({ Timing: true }),
		HotstringsResolve, (*) => Resolved), () => Body.Call(Built, Resolved, Timers)),
		Map("UI_LLM_TIMEOUT_SEC", 5, "UI_TIMEOUT_DECREMENT_SEC", 0.2, "UI_TIMEOUT_FLOOR_SEC", 0.05,
			"UI_LLM_SLOT_PLACEHOLDER", "..."))
}

_TLAC_Payload(Built, Resolved, Timers) {
	for Payload in ["", 5, Map(), 0]
		AssertTrue(!LLM_TooltipShow(Payload), "no slot in it")
	AssertTrue(!_TTK_WhileSuspended(() => LLM_TooltipShow("one")), "nothing is drawn while paused")
	AssertEqual(0, Built.Length)
	Given := Map("offer_id", 5)
	AssertEqual(101, LLM_TooltipShow("one", 1, false, Given), "the answer is the render's generation")
	AssertTrue(Built[1].Timing == true, "the chain is timed before the build")
	Render := Built[2]
	AssertEqual("one,1,101,51", _TTK_Join([_TTK_Join(Render.Slots, "+"), Render.Active, Render.Generation, Render.Serial]))
	AssertEqual("5,0,4800", _TTK_Join([Render.Meta["offer_id"], Render.Meta["is_final"], Render.Meta["timeout_ms"]]))
	AssertEqual(1, Given.Count, "the caller's own map is not changed")

	Built.Length := 0
	Slots := ["", "one", { Text: "..." }, "two", " "]
	LLM_TooltipShow(Slots, 9, true)
	AssertEqual("one+two,2,1", _TTK_Join([_TTK_Join(Built[2].Slots, "+"), Built[2].Active, Built[2].Meta["is_final"]]),
		"a finished render drops the slots that never came")
	AssertEqual(5, Slots.Length)
	Built.Length := 0
	LLM_TooltipShow(["", "one"], 0)
	AssertEqual("2,1", Built[2].Slots.Length . "," . Built[2].Active, "a streaming one keeps their place")

	Built.Length := 0, Resolved.HasOverride := true
	LLM_TooltipShow("one")
	AssertEqual(8800, Built[2].Meta["timeout_ms"], "the user's own lifetime")
	Built.Length := 0
	LLM_TooltipShow("one", 1, false, Map("timeout_ms", 77))
	AssertEqual(77, Built[2].Meta["timeout_ms"], "a repaint keeps the one it has")
}
Test("prediction render: a payload becomes slots, a line and a lifetime", _TLAC_With(_TLAC_Payload))

_TLAC_WaitingPanel(Built, Resolved, Timers) {
	global _TooltipActiveSurface
	Meta := Map("offer_id", 5)
	AssertTrue(!LLM_TooltipShow(["", "..."], 1, false, Meta))
	AssertEqual(1, Built.Length)
	Assert(Built[1].HasOwnProp("Loading") && Built[1].Meta == Meta, "no word yet: the waiting panel stands in")
	Built.Length := 0
	_TLSC_Show(["one"])
	AssertTrue(!LLM_TooltipShow(["", "..."], 1, true))
	AssertEqual("0,0", Built.Length . "," . _TooltipActiveSurface, "a finished answer without words removes the panel")
	_TLSC_Show(["one"])
	AssertTrue(!LLM_TooltipShow([]))
	AssertEqual("0,0", Built.Length . "," . _TooltipActiveSurface)
	AssertTrue(!LLM_TooltipShow("one", 1, false, Map("render_guard", () => false)))
	AssertEqual(0, Built.Length, "a superseded request reserves nothing")
}
Test("prediction render: without a word the waiting panel stands in", _TLAC_With(_TLAC_WaitingPanel))

_TLAC_RefusedBuild(Built, Resolved, Timers) {
	global _TooltipActiveSurface
	Life := _TLSC_Show(["one"]).LlmPresented.Lifecycle
	Life.Outcome := "claimed"
	AssertTrue(!LLM_TooltipShow("two"))
	AssertEqual("0,claimed", _TooltipActiveSurface . "," . Life.Outcome, "a build that lost its turn leaves a clean screen")
}
Test("prediction render: a refused build clears the panel", _TLAC_With(_TLAC_RefusedBuild, false))

_TLAC_FailedBuild(Class, Hides, Drains, Logs) {
	Fail := () => _TLAC_Throw(Class)
	return () => _TUBC_WithLog((Lines) => (
		_TLAC_With((Built, Resolved, Timers) => _TLAC_CheckFailure(Hides, Drains, Timers), Fail).Call(),
		AssertEqual(Logs, _TUBC_CountLines(Lines, "Prediction render failed"), "logged")))
}

_TLAC_Throw(Class, *) {
	throw Class("injected")
}

_TLAC_CheckFailure(Hides, Drains, Timers) {
	global _TooltipActiveSurface
	Surface := _TLSC_Show(["one"])
	Surface.LlmPresented.Lifecycle.Outcome := "claimed"
	AssertTrue(!LLM_TooltipShow("two"))
	AssertEqual("claimed", Surface.LlmPresented.Lifecycle.Outcome, "a failed render accepts nothing")
	AssertEqual(!Hides, _TooltipActiveSurface == Surface, "the visible offer")
	AssertEqual(Drains ? "-1" : "", _TTK_Periods(Timers, _LLM_NavEventOwnerRetryDrain), "the navigation is drained again")
}
Test("prediction render: an unexpected failure is logged and clears the panel", _TLAC_FailedBuild(Error, true, false, 1))
Test("prediction render: an offer already taken keeps its panel",
	_TLAC_FailedBuild(TooltipLlmTerminalOutcomeError, false, false, 0))
Test("prediction render: a superseded render keeps the panel",
	_TLAC_FailedBuild(TooltipLlmStaleRenderError, false, false, 0))
Test("prediction render: a render that met a navigation is retried",
	_TLAC_FailedBuild(TooltipNavOwnerRetryError, false, true, 0))

_TLAC_Loading(Timers) {
	global _TooltipActiveSurface
	Shown := []
	Accept := true
	Hooks := Map(TooltipShow, (Args*) => (Shown.Push(Args), Accept), t, (Key, *) => "<" . Key . ">",
		_TooltipResolveAccent, (Context) => "accent of " . Context)
	_TTK_WithHooks(Hooks, Body)
	Body() {
		AssertTrue(LLM_TooltipShowLoading(Map("offer_id", 5)) == true)
		Item := Shown[1][1][1]
		AssertEqual("1,<llm.generating>,accent of ai_loading,0,0,CCCCCC", _TTK_Join([Shown[1][1].Length, Item.Text,
			Item.ColorHex, Item.IsDimmed, Item.DurationSec, Item.TextColorHex]))
		AssertEqual("0,0", Shown[1][2] . "," . Shown[1][3], "it stays until its prediction comes: no safety deadline")
		Surface := _TLSC_Surface()
		Shown[1][4].Call(Surface, 0)
		AssertEqual("loading,5", Surface.LlmPresented.Kind . "," . Surface.LlmPresented.Lifecycle.OfferId)
		AssertFalse(A_IsCritical)
		Shown.Length := 0
		AssertTrue(!LLM_TooltipShowLoading(Map("render_guard", () => false)))
		AssertTrue(!_TTK_WhileSuspended(() => LLM_TooltipShowLoading()))
		AssertTrue(!_TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true),
			() => LLM_TooltipShowLoading()))
		AssertTrue(!_TTK_WithHooks(Map(_LLM_TooltipSharedHotstringItems, () => [1]), () => LLM_TooltipShowLoading()),
			"hotstring rows shown together with a prediction are not covered")
		_TLSC_Show(["one"])
		AssertTrue(!LLM_TooltipShowLoading(), "a prediction on screen is not covered")
		AssertEqual(0, Shown.Length)
		_TooltipActiveSurface := 0
		Accept := false
		AssertTrue(!LLM_TooltipShowLoading())
		AssertEqual(1, Shown.Length)
	}
}
Test("prediction render: the waiting panel is one row without a deadline", () => _TTK_WithScreen(_TLAC_Loading,
	Map("_TOOLTIP_LOADING_TEXT_HEX", "CCCCCC")))





; ==============================
; ==============================
; ======= 2/ Reservation =======
; ==============================
; ==============================

_TLAC_Reserve(Timers) {
	global _TooltipPendingRequest, _TooltipDequeueItems, _TooltipDequeueActive, _TooltipDequeueDeadlineTimer
	State := () => _TTK_Join([_TooltipGeneration, _TooltipTimerGeneration, _TooltipRequestSerial,
		_TREQ_Held(_TooltipPendingRequest), _TREQ_Held(_TooltipDequeueItems), _TooltipDequeueActive,
		_TREQ_Held(_TooltipDequeueDeadlineTimer)])
	RequestTimer := (*) => 0, ExactTimer := (*) => 0
	Arm := () => (_TooltipPendingRequest := { TimerFn: RequestTimer }, _TooltipDequeueItems := [1],
		_TooltipDequeueActive := true, _TooltipDequeueDeadlineTimer := ExactTimer)
	Arm()
	for Refused in [() => _LLM_TooltipReserveLlmRender(Map("render_guard", () => false)),
			() => _TTK_WhileSuspended(() => _LLM_TooltipReserveLlmRender()),
			() => _TTK_WithHooks(Map(LLM_NavEventOwner_LifecycleBarrierActive, () => true),
				() => _LLM_TooltipReserveLlmRender())]
		AssertEqual(0, Refused())
	AssertEqual("100,100,50,1,1,1,1", State(), "a refused reservation changes nothing")
	AssertEqual(0, Timers.Length)
	Reserved := _LLM_TooltipReserveLlmRender()
	AssertEqual("101,51", Reserved["generation"] . "," . Reserved["request_serial"])
	AssertEqual("101,101,51,0,0,0,0", State(), "the waiting preview and the row deadlines are over")
	AssertEqual("0|0|0", _TTK_Join([_TTK_Periods(Timers, RequestTimer), _TTK_Periods(Timers, ExactTimer),
		_TTK_Periods(Timers, _TooltipTimerFn)], "|"), "and their timers off")
	AssertEqual(3, Timers.Length)
	_TooltipPendingRequest := { Serial: 1 }
	_LLM_TooltipReserveLlmRender()
	AssertEqual("102,102,52,0,0,0,0", State())
	AssertFalse(A_IsCritical)
	_TLSC_Show(["one"], 1, Map("timeout_ms", 60000))
	Timers.Length := 0
	_LLM_TooltipReserveLlmRender()
	Assert(Timers[1].Ms < -50000 && Timers[1].Ms >= -60000, "the visible offer keeps the deadline it had")
}
Test("prediction render: a reservation ends the waiting preview and the row deadlines",
	() => _TTK_WithScreen(_TLAC_Reserve))

_TLAC_VisibleOfferKeepsItsDeadline(Timers) {
	global _TooltipActiveSurface
	AssertTrue(_LLM_TooltipPreserveActiveDeadline() == false)
	Surface := _TLSC_Show(["one"], 1, Map("timeout_ms", 60000))
	Record := Surface.LlmPresented, Life := Record.Lifecycle
	AssertTrue(_LLM_TooltipPreserveActiveDeadline() == true)
	AssertEqual(1, Timers.Length)
	Assert(Timers[1].Ms < -50000 && Timers[1].Ms >= -60000, "what remains of its own lifetime")
	Life.TimeoutOrigin -= 60001
	_LLM_TooltipPreserveActiveDeadline()
	AssertEqual(-1, Timers[2].Ms, "one already over fires at once")
	Life.TimeoutDurationMs := 1
	AssertTrue(_LLM_TooltipPreserveActiveDeadline() == true)
	Timers.Pop()
	Refuse := () => AssertTrue(_LLM_TooltipPreserveActiveDeadline() == false)
	Life.TimeoutDurationMs := 0, Refuse()
	Life.TimeoutDurationMs := -5, Refuse()
	Life.TimeoutDurationMs := "soon", Refuse()
	Life.DeleteProp("TimeoutDurationMs"), Refuse()
	Life.TimeoutDurationMs := 60000, Record.Kind := "loading", Refuse()
	Record.Kind := "prediction", Life.DeleteProp("TimeoutOrigin"), Refuse()
	Record.Lifecycle := 0, Refuse()
	Record.DeleteProp("Lifecycle"), Refuse()
	AssertEqual(2, Timers.Length)

	Surface := _TLSC_Show(["one"], 1, Map("timeout_ms", 60000))
	AssertTrue(Timers[1].Fn.Call() == false, "the deadline of a replaced surface hides nothing")
	Assert(_TooltipActiveSurface == Surface)
	_LLM_TooltipPreserveActiveDeadline()
	AssertTrue(Timers[3].Fn.Call() == true)
	AssertEqual(0, _TooltipActiveSurface, "its own hides it")
}
Test("prediction render: the visible offer keeps its deadline while the next is built",
	() => _TTK_WithScreen(_TLAC_VisibleOfferKeepsItsDeadline))

_TLAC_DeadlineIsRetried(Timers) {
	global _TooltipActiveSurface, _TooltipPendingRequest, _TooltipDequeueActive
	_TooltipDequeueActive := true
	Asked := []
	Later := (Fn, Ms) => Asked.Push({ Fn: Fn, Ms: Ms })
	Surface := _TLSC_Show(["one"])
	AssertTrue(_LLM_TooltipScheduleReservationDeadlineRetry(0, Later) == false)
	AssertTrue(_LLM_TooltipScheduleReservationDeadlineRetry(Surface.Clone(), Later) == false)
	_TooltipPendingRequest := { TimerFn: 0 }
	AssertTrue(_LLM_TooltipReservationDeadlineFn(Surface, Later) == true, "refused while a newer request waits")
	AssertEqual("1,-33", Asked.Length . "," . Asked[1].Ms)
	Assert(_TooltipActiveSurface == Surface)
	_LLM_TooltipReservationDeadlineFn(Surface)
	AssertEqual("1,-33", Timers.Length . "," . Timers[1].Ms, "without a scheduler the timer is used")
	_TooltipPendingRequest := 0
	AssertTrue(_TTK_WhileSuspended(() => _LLM_TooltipReservationDeadlineFn(Surface, Later)) == true)
	Assert(_TooltipActiveSurface == Surface)
	AssertEqual(2, Asked.Length)
	AssertTrue(Asked[2].Fn.Call() == true, "the retry hides the exact surface")
	AssertEqual(0, _TooltipActiveSurface)
	AssertTrue(_LLM_TooltipScheduleReservationDeadlineRetry(Surface, Later) == false)
	AssertEqual(2, Asked.Length)
}
Test("prediction render: a deadline that cannot hide yet is retried", () => _TTK_WithScreen(_TLAC_DeadlineIsRetried,
	Map("_TOOLTIP_OWNER_RETRY_MS", 33)))





; =======================================
; =======================================
; ======= 3/ Hotstring rows above =======
; =======================================
; =======================================

_TLAC_SharedRows(Timers) {
	global _TooltipActiveSurface
	Now := A_TickCount
	Rows := [{ Text: "live", FireDecision: 1 }, { Text: "notice" }, "text",
		{ Text: "late", FireDecision: 1, ExpireOriginTick: Now - 100, ExpireDurationMs: 50 },
		{ Text: "timed", FireDecision: 1, ExpireOriginTick: Now, ExpireDurationMs: 60000 }]
	Mode := "both", Live := false, Current := (Items) => true
	Texts := () => (Out := [], _TLPB_PushTexts(_LLM_TooltipSharedHotstringItems(), Out), _TTK_Join(Out))
	_TTK_WithHooks(Map(LLM_Engine_WhileHotstringTooltip, () => Mode, LLM_Engine_LiveIsActive, () => Live,
		HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => Current(Items)), Body)
	Body() {
		AssertEqual("", Texts(), "nothing on screen")
		_TooltipActiveSurface := { DecisionItems: Rows }
		AssertEqual("live,timed", Texts(), "the rows that can still expand")
		Mode := "wait"
		AssertEqual("", Texts())
		Mode := "both", Live := true
		AssertEqual("", Texts(), "a live prediction never shares")
		Live := false, Current := (Items) => false
		AssertEqual("", Texts(), "rows of a word that moved on")
		Current := _TPRB_Throw
		AssertEqual("", Texts(), "rows that cannot be checked")
		Current := (Items) => true
		_TooltipActiveSurface := { DecisionItems: [Rows[2]] }
		AssertEqual("", Texts())
		_TooltipActiveSurface := { DecisionItems: [Rows[1]] }
		AssertEqual("live", Texts(), "one row is enough")
		_TooltipActiveSurface := { DecisionItems: [Rows[4]] }
		AssertEqual("", Texts())
		_TooltipActiveSurface := { DecisionItems: 0 }
		AssertEqual("", Texts())
		_TooltipActiveSurface := {}
		AssertEqual("", Texts())
	}
}
Test("prediction render: only live hotstring rows are shared", () => _TTK_WithScreen(_TLAC_SharedRows))

_TLAC_HeaderExpiry(Timers) {
	global _TooltipActiveSurface
	Next := (Rows, Now) => (Items := [], _TLAC_PushDeadlines(Rows, Items), _LLM_TooltipSharedHeaderNextExpiryMs(Items, Now))
	AssertEqual("1,0,5,0", _TTK_Join([Next([[1000, 100]], 1099), Next([[1000, 100]], 1100),
		Next([[1000, 300], [1000, 205], [1000, 400]], 1200), Next([], 1200)]))
	Surface := _TLSC_Show(["one"])
	Rows := [{ ExpireOriginTick: A_TickCount, ExpireDurationMs: 60000 }]
	AssertTrue(_LLM_TooltipArmSharedHeaderExpiry([{}]) == false, "a row without a deadline")
	AssertEqual(0, Timers.Length)
	AssertTrue(_LLM_TooltipArmSharedHeaderExpiry(Rows) == true)
	Assert(Timers[1].Ms < -50000 && Timers[1].Ms >= -60001, "just after the row's own deadline")
	Painted := []
	_TTK_WithHooks(Map(_LLM_TooltipRenderOwnedNavigation, (R, S) => (Painted.Push([R, S]), true)), Fire)
	Fire() {
		AssertTrue(!_TTK_WhileSuspended(Timers[1].Fn))
		AssertEqual(0, Painted.Length)
		AssertTrue(Timers[1].Fn.Call() == true)
		Assert(Painted[1][1] == Surface.LlmPresented && Painted[1][2] == Surface)
		AssertTrue(!_LLM_TooltipExpireSharedHeader(Surface.Clone()))
		_TooltipActiveSurface := Bare := _TLSC_Surface()
		AssertTrue(!_LLM_TooltipExpireSharedHeader(Bare), "a surface without a prediction")
		AssertTrue(!Timers[1].Fn.Call(), "a replaced surface")
		_TooltipActiveSurface := 0
		AssertTrue(!Timers[1].Fn.Call())
		AssertEqual(1, Painted.Length)
	}
	; At the exact millisecond the delay is one more: the row is expired by then.
	Exact := [{ ExpireOriginTick: 5, ExpireDurationMs: 7 }]
	_TooltipActiveSurface := Surface
	_TTK_WithHooks(Map(_LLM_TooltipSharedHeaderNextExpiryMs, (*) => 7), () => _LLM_TooltipArmSharedHeaderExpiry(Exact))
	AssertEqual(-8, Timers[2].Ms)
	_TTK_WithHooks(Map(_LLM_TooltipSharedHeaderNextExpiryMs, (*) => 1),
		() => AssertTrue(_LLM_TooltipArmSharedHeaderExpiry(Exact) == true))
	AssertEqual(-2, Timers[3].Ms)
}

_TLAC_PushDeadlines(Rows, Items) {
	for Row in Rows
		Items.Push({ ExpireOriginTick: Row[1], ExpireDurationMs: Row[2] })
}
Test("prediction render: the panel is repainted when its first shared row expires", () => _TTK_WithScreen(_TLAC_HeaderExpiry))





; ==================================
; ==================================
; ======= 4/ The drawn panel =======
; ==================================
; ==================================

; Runs a body with the measure, labels and colours of a known panel.
_TLAC_WithPanel(More, Body) {
	Values := Map("UI_LLM_ACTIVE_PREFIX", ">", "UI_LLM_INACTIVE_ALIGN_CHAR", ".", "_LLM_Tooltip_PredIndent", 0,
		"LLM_TOOLTIP_PLACEHOLDER", "...", "UI_LLM_SLOT_PLACEHOLDER", "...", "_LLM_Tooltip_ValMods", "alt",
		"LLM_TOOLTIP_TAB_SUFFIX", "", "_LLM_Tooltip_ShowInfoBar", false, "_LLM_Tooltip_FooterSlots", 1,
		"_LLM_Tooltip_NavMods", "", "_TOOLTIP_LINE_SPACING", 8, "_TOOLTIP_HINT_SPACING", 4,
		"_TOOLTIP_LOADING_TEXT_HEX", "0000A1", "UI_LLM_LOADING_HEX", "0000A2", "UI_LLM_CURSOR_HEX", "0000A3",
		"UI_LLM_CMD_DIM_HEX", "0000A4", "UI_LLM_NW_SEL_HEX", "0000A5", "UI_LLM_CORR_SEL_HEX", "0000A6",
		"UI_LLM_UNSEL_GRAY_HEX", "0000A7", "_TOOLTIP_HINT_COLOR_HEX", "0000A8", "_TOOLTIP_INFO_COLOR_HEX", "0000A9",
		"UI_LLM_MAX_CONTENT_WIDTH", 800, "UI_AI_LOADING_HEX", "00FF00", "_HSResolveCache",
		Map("llm_prediction|", { gen: _HSResolveGen, val: { Color: "", HasOverride: false, Delay: 1 } }))
	for Name, Value in More
		Values[Name] := Value
	return _TTK_WithMeasure(() => _TLTX_WithLabels(Map("llm.generating", "wait"), () => _TTK_WithGlobals(Values, Body)))
}

; The role of each colour of the known panel, to read the drawn pieces by.
_TLAC_Role(Color) {
	static Roles := Map("0000A1", "loading", "0000A2", "pending", "0000A3", "cursor", "0000A4", "chord",
		"0000A5", "next", "0000A6", "corr", "0000A7", "gray", "0000A8", "hint", "0000A9", "info")
	return Roles[Color]
}

; Builds a panel with the known measure and answers its drawn pieces, one line
; each, then its size and window colour. What the presenter received is in Given.
_TLAC_Draw(Slots, Active, Given := 0, More := Map(), Hooks := Map()) {
	Pieces := []
	Record := (G, X, Y, H, Color, Size, Text, Style := "norm", Measured := 0, ClipW := 0) => (Text == "" ? 0
		: (Pieces.Push("« " . Text . " » " . X . "," . Y . " " . _TLAC_Role(Color) . " s" . Size . " " . Style
			. (ClipW ? " cut " . ClipW : "")), Measured := IsObject(Measured) ? Measured : _TooltipMeasureTextSize(Text, Size),
			ClipW && Measured.W > ClipW ? ClipW : Measured.W))
	Present := _TTK_PresentHook((Args) => (_TLAC_Presented(Args, Given, Pieces), true))
	NoRow := (*) => _TPRB_Throw()
	All := Map(_LLM_TooltipArmSharedHeaderExpiry, NoRow, _LLM_TooltipDrawText, Record, _TooltipPresentStack, Present,
		_TooltipResolvePosition, (*) => { Type: "caret", X: 1, Y: 2, H: 3 })
	for Fn, Replacement in Hooks
		All[Fn] := Replacement
	_TLAC_WithPanel(More, () => _TTK_WithHooks(All,
		() => AssertTrue(_TooltipBuildGuiLlm(Slots, Active, 100, Map("offer_id", 5), 50) == true)))
	return Pieces
}

_TLAC_Presented(Args, Given, Pieces) {
	Row := Args.Row
	Pieces.Push(Row.W . "x" . Row.H . " " . Row.Gui.BackColor)
	AssertEqual("1,0,0", _TTK_Join([Row.ContentPrepared, Row.Gui.MarginX, Row.Gui.MarginY]), "ready while hidden")
	if IsObject(Given) {
		Given.Args := Args
		Surface := _TLSC_Surface()
		Args.CommitFn.Call(Surface, 0)
		Given.Record := Surface.LlmPresented
	}
	Row.Gui.Destroy()
}

_TLAC_OneLine(Timers) {
	Given := {}
	; Mark 16, text 32, gap 16, chord « Alt+1 » 60: 124 wide. The footer « Tab takes it »
	; is 144 wide and wraps the panel to itself.
	_TTK_AssertLines([
		"« > » 14,7 cursor s12 norm",
		"« ab » 30,7 next s12 norm",
		"« Alt+1 » 98,7 chord s9 norm",
		"« Tab takes it » 14,43 hint s9 norm",
		"172x66 242424"], _TLAC_Draw(["ab"], 1, Given))
	AssertEqual("1,2,3,0,0,100,1,50,0", _TTK_Join([Given.Args.Pos.X, Given.Args.Pos.Y, Given.Args.Pos.H,
		Given.Args.ArmSafety, Given.Args.Items.Length, Given.Args.Generation, Given.Args.ClearDequeue, Given.Args.Serial,
		Given.Args.Plan]),
		"presented at the caret, without a safety deadline")
	AssertEqual("prediction,5,1", _TTK_Join([Given.Record.Kind, Given.Record.Lifecycle.OfferId, Given.Record.ActiveIdx]))
}
Test("prediction render: a single line carries its mark, text and chord", () => _TTK_WithScreen(_TLAC_OneLine))

_TLAC_OnlyTheLines(Timers) {
	Lines := _TLAC_Draw(["ab"], 1, , , Map(_LLM_TooltipFooterTexts, () => { Hint: "", Info: "", InfoSizing: "" }))
	AssertEqual("152x34 242424", Lines[Lines.Length], "mark, text, gap and chord between the paddings")
	Slot := { Text: "x", Chunks: [], NextWords: "x" }
	Lines := _TLAC_Draw(["Ŧ", Slot], 1, , , Map(_LLM_TooltipFooterTexts, () => { Hint: "", Info: "", InfoSizing: "" }))
	AssertEqual("136x64 242424", Lines[Lines.Length], "a taller line keeps its height")
}
Test("prediction render: without a footer the panel is its lines", () => _TTK_WithScreen(_TLAC_OnlyTheLines))

_TLAC_ThreeLines(Timers) {
	Slot := { Text: "b c", Chunks: [{ type: "equal", text: "a" }, { type: "insert", text: "b" }], NextWords: " c",
		HasCorrections: true }
	; Widths: selected > 16 + 16+16+32 = 80 + suffix 32; unselected . 16 + 16+24+48.
	Pieces := _TLAC_Draw([Slot, "...", Slot], 1, , Map("LLM_TOOLTIP_TAB_SUFFIX", "!!"))
	_TTK_AssertLines([
		"« > » 14,7 cursor s12 norm", "« a » 30,7 gray s12 norm", "« b » 46,7 corr s12 norm", "«  c » 62,7 next s12 norm",
		"« !! » 94,7 next s12 norm", "« Alt+1 » 142,7 chord s9 norm",
		"« ... » 30,27 pending s12 norm italic",
		"« a » 30,47 gray s12 norm", "« b » 46,47 gray s12 bold", "«  c » 70,47 gray s12 bold",
		"« Alt+3 » 142,47 chord s9 norm",
		"« Tab takes it » 36,83 hint s9 norm",
		"216x106 242424"], Pieces)
}
Test("prediction render: the lines stack, each piece in its own colour", () => _TTK_WithScreen(_TLAC_ThreeLines))

_TLAC_LongLineIsCut(Timers) {
	; Content capped at 150: the chord takes 16 + 60, so a line ends at 74.
	Pieces := _TLAC_Draw(["abcdefgh", "ab"], 2, , Map("UI_LLM_MAX_CONTENT_WIDTH", 150))
	_TTK_AssertLines([
		"« abcdefgh » 30,7 gray s12 norm cut 58", "« Alt+1 » 104,7 chord s9 norm",
		"« > » 14,27 cursor s12 norm", "« ab » 30,27 next s12 norm", "« Alt+2 » 104,27 chord s9 norm",
		"« Tab takes it » 17,63 hint s9 norm",
		"178x86 242424"], Pieces)
}
Test("prediction render: a line too long is cut before the chords", () => _TTK_WithScreen(_TLAC_LongLineIsCut))

_TLAC_AllWaiting(Timers) {
	_TTK_AssertLines(["« wait » 14,7 loading s12 norm italic", "108x34 053D05"], _TLAC_Draw(["", "..."], 1))
	_TTK_AssertLines(["« wait » 14,7 loading s12 norm italic", "108x34 053D05"], _TLAC_Draw([""], 1))
}
Test("prediction render: slots all waiting show one tinted label", () => _TTK_WithScreen(_TLAC_AllWaiting))

_TLAC_RowsHeadThePanel(Timers) {
	global _TooltipActiveSurface
	Given := {}, Armed := [], Drawn := []
	Rows := [{ Text: "abcdefghij", FireDecision: 1 }]
	Pieces := _TLAC_Draw(["ab"], 1, Given, , Map(_LLM_TooltipSharedHotstringItems, () => Rows,
		_TooltipDrawSharedHotstringRows, (G, Items, Header, W) => Drawn.Push(Header.H . " " . W . " " . (Items == Rows)),
		_LLM_TooltipArmSharedHeaderExpiry, (Items) => Armed.Push(Items == Rows)))
	_TTK_AssertLines(["« > » 14,42 cursor s12 norm", "« ab » 30,42 next s12 norm", "« Alt+1 » 98,42 chord s9 norm",
		"« Tab takes it » 22,78 hint s9 norm", "188x101 242424"], Pieces)
	AssertEqual("35 188 1", _TTK_Join(Drawn), "the rows span the panel")
	Assert(Given.Args.Items == Rows, "they stay the visible decisions")
	AssertEqual("1", _TTK_Join(Armed), "and leave on their own deadline")
}
Test("prediction render: shared rows head the panel and widen it", () => _TTK_WithScreen(_TLAC_RowsHeadThePanel))

_TLAC_LostBuildIsDisposed(Timers) {
	global _TooltipGeneration
	Presented := 0
	Lose := (*) => (_TooltipGeneration += 1, { Type: "caret", X: 1, Y: 2, H: 3 })
	Build := (Generation) => _TLAC_WithPanel(Map(), () => _TTK_WithHooks(Map(_TooltipPresentStack, _TTK_PresentHook((*) => Presented += 1),
		_TooltipResolvePosition, Lose), () => _TooltipBuildGuiLlm(["ab"], 1, Generation, 0, 50)))
	AssertTrue(!Build(99), "a newer render began during the build")
	AssertEqual(100, _TooltipGeneration)
	AssertEqual("1,-1", Timers.Length . "," . Timers[1].Ms)
	AssertTrue(!Build(100), "or while the place was sought")
	AssertEqual("2,0", Timers.Length . "," . Presented)
	for Timer in Timers
		Timer.Fn.Call()
}
Test("prediction render: a build that lost its turn is disposed", () => _TTK_WithScreen(
	(Timers) => _TTK_WithHooks(Map(_LLM_TooltipFooterTexts, () => { Hint: "", Info: "", InfoSizing: "" }),
		() => _TLAC_LostBuildIsDisposed(Timers))))

_TLAC_PresentationAnswers(Timers) {
	global _TooltipGeneration
	Answer := () => false
	Build := () => _TLAC_WithPanel(Map(), () => _TTK_WithHooks(Map(_TooltipPresentStack, _TTK_PresentHook(
		(Args) => (Args.Row.Gui.Destroy(), Answer.Call())), _TooltipResolvePosition, (*) => { Type: "caret", X: 1, Y: 2, H: 3 }),
		() => _TooltipBuildGuiLlm(["ab"], 1, _TooltipGeneration, 0, 50)))
	AssertTrue(!Build(), "a refused commit")
	Answer := () => true
	AssertTrue(Build() == true)
	Answer := () => (_TooltipGeneration += 1, true)
	AssertTrue(!Build(), "a commit another render has already followed")
}
Test("prediction render: a build answers whether its panel is the one on screen",
	() => _TTK_WithScreen(_TLAC_PresentationAnswers))

_TLAC_FailedBuildIsDisposed(Timers) {
	Failing := (Hooks) => _TTK_Thrown(() => _TLAC_WithPanel(Map(),
		() => _TTK_WithHooks(Hooks, () => _TooltipBuildGuiLlm(["ab"], 1, 100, 0, 50))))
	NoText := () => { Hint: "", Info: "", InfoSizing: "" }
	AssertEqual("Error", Failing(Map(_LLM_TooltipFooterTexts, NoText, _LLM_TooltipDrawFooter, _TPRB_Throw)))
	AssertEqual(1, Timers.Length, "its half-drawn window is destroyed later")
	Timers[1].Fn.Call()
	AssertEqual("Error", Failing(Map(_LLM_TooltipFooterTexts, _TPRB_Throw)))
	AssertEqual(1, Timers.Length, "no window was made yet")
	Kept := []
	AssertEqual("Error", Failing(Map(_LLM_TooltipFooterTexts, NoText,
		_TooltipResolvePosition, (*) => { Type: "caret", X: 1, Y: 2, H: 3 },
		_TooltipPresentStack, _TTK_PresentHook((Args) => (Kept.Push(Args.Row.Gui), _TPRB_Throw())))))
	AssertEqual(1, Timers.Length, "once handed over, the presenter disposes it")
	Kept[1].Destroy()
}
Test("prediction render: a failed build destroys only the window it still owns",
	() => _TTK_WithScreen(_TLAC_FailedBuildIsDisposed))
