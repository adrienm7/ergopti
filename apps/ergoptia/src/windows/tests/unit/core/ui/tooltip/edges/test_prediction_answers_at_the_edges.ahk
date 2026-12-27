; tests/unit/core/ui/tooltip/edges/test_prediction_answers_at_the_edges.ahk

; ==============================================================================
; MODULE: Tooltip Prediction Answers at the Edges Tests
; DESCRIPTION:
; What a prediction answers where one input of many shows the rule: the reason
; each commit is refused for, what is assumed of a value left out, a word that
; only looks like an absence, a panel measured at its emptiest.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the panel is before any option, prediction or shared constant was read.
global _TPAE_AtStart := _TTK_Join([_LLM_TOOLTIP_LOADING_FALLBACK, _LLM_Tooltip_ShowInfoBar, _LLM_Tooltip_InfoModel,
	_LLM_Tooltip_FooterSlots, _LLM_Tooltip_NavMods, _LLM_Tooltip_PredIndent, _LLM_Tooltip_ValMods], "|")
global _TPAE_ChainAtStart := _TTK_Join([_LLM_Tooltip_Chain.StartTick, _LLM_Tooltip_Chain.FirstShowTick,
	_LLM_Tooltip_Chain.LastUpdateTick, _LLM_Tooltip_Chain.TtftMs, _LLM_Tooltip_Chain.TtltMs])

_TPAE_ThePanelStartsPlain() {
	AssertEqual("⏳|0||1||0|alt", _TPAE_AtStart, "an hourglass in every language, one line, inserted with Alt")
	AssertEqual("0,0,0,0,0", _TPAE_ChainAtStart, "nothing is being timed")
}
Test("prediction edges: the panel starts plain and times nothing", _TPAE_ThePanelStartsPlain)





; =================================
; =================================
; ======= 1/ Who may commit =======
; =================================
; =================================

; The text of the error a call ends with, or the function it names.
_TPAE_Error(Body, Field := "Message") {
	try Body.Call()
	catch Error as Err
		return Err.%Field%
	return "none"
}

_TPAE_EachRefusalSaysWhy(Timers) {
	Commit := (Meta := Map(), Slots := ["one"], Generation := 100, Surface := _TLSC_Surface(), Retired := 0) =>
		_TPAE_Error(() => _LLM_TooltipCommitSurfaceState(Slots, 1, Generation, Meta, Surface, Retired))
	AssertEqual("LLM state commit requires a detached surface.", Commit(, , , 0))
	AssertEqual("LLM state commit lost its render owner.", Commit(, , 99))
	AssertEqual("LLM prediction state requires at least one slot.", Commit(, []))
	AssertEqual("LLM render request was superseded before pixel publication.", Commit(Map("render_guard", () => false)))
	AssertEqual("LLM state commit crossed the navigation lifecycle fence.", _TTK_WhileSuspended(() => Commit()))
	AssertEqual("LLM lifecycle is missing its terminal outcome.", Commit(Map("lifecycle", {})))
	AssertEqual("LLM lifecycle already reached a terminal outcome.", Commit(Map("lifecycle", { Outcome: "accepted" })))
	Taken := _TLSC_Show(["one"])
	Taken.LlmPresented.Lifecycle.Outcome := "accepted"
	AssertEqual("Visible LLM lifecycle already reached a terminal outcome.", Commit(, , , , Taken))

	Wait := (Meta, Surface) => _TPAE_Error(() => _LLM_TooltipCommitLoadingState(Meta, Surface, 0))
	AssertEqual("LLM loading request was superseded before pixel publication.",
		Wait(Map("render_guard", () => false), _TLSC_Surface()))
	AssertEqual("LLM loading state requires a detached surface.", Wait(Map(), 0))
	AssertEqual("LLM loading state lost its render owner.", Wait(Map(), { Generation: 1 }))
}
Test("prediction edges: each refused commit says why", () => _TTK_WithScreen(_TPAE_EachRefusalSaysWhy))

_TPAE_WhatIsLeftOutIsNotAssumed(Timers) {
	Built := []
	_TTK_WithHooks(Map(_TooltipBuildGuiLlm, (Slots, Active, *) => (Built.Push(Slots.Length . "/" . Active), true)),
		() => LLM_TooltipShow(["one", "two"]))
	AssertEqual("2/1", _TTK_Join(Built), "the first line is the one selected")
	Surface := _TLSC_Show(["one", "two"])
	Record := Surface.LlmPresented
	AssertEqual(0, LLM_TooltipClaimAcceptance(Record, Surface), "a line not named is not claimed")
	Record.Lifecycle.Outcome := "claimed"
	Assert(LLM_TooltipWithdrawExact(Record) == Record)
	AssertEqual("claimed", Record.Lifecycle.Outcome, "taking an offer back does not accept it")
	Surface := _TLSC_Show(["one"])
	Life := Surface.LlmPresented.Lifecycle
	Life.Outcome := "claimed"
	AssertTrue(LLM_TooltipHide() == true)
	AssertEqual("claimed", Life.Outcome, "nor does hiding it")
	Surface := _TLSC_Show(["one"])
	Surface.LlmPresented.ShownAt := 0
	AssertTrue(LLM_TooltipInGracePeriod() == false, "an offer without a lifetime has no protected start")
}
Test("prediction edges: what a caller leaves out is not assumed",
	() => _TTK_WithScreen(_TPAE_WhatIsLeftOutIsNotAssumed, Map("_LLM_TOOLTIP_MIN_DISPLAY_MS", 0x7FFFFFFFFFFF)))

_TPAE_AWrongCallNamesWhatRefusedIt() {
	AssertEqual("LLM_TooltipCycleActiveIdx", _TPAE_Error(() => LLM_TooltipCycleActiveIdx(2), "What"))
	AssertEqual("_LLM_SegmentColorHex", _TPAE_Error(() => _LLM_SegmentColorHex("none", true), "What"))
}
Test("prediction edges: a wrong call names the function that refused it", _TPAE_AWrongCallNamesWhatRefusedIt)





; ============================
; ============================
; ======= 2/ The words =======
; ============================
; ============================

_TPAE_Pieces(Slot, Selected*) {
	Out := []
	for Segment in _LLM_SlotSegments(Slot, Selected*)
		Out.Push(Segment.Text . (Segment.Bold ? "*" : ""))
	return _TTK_Join(Out, "|")
}

; No word stands for an absence: whatever a model, a key or a line is called, it is that word.
_TPAE_AWordIsOnlyItself() {
	global UI_LLM_SLOT_PLACEHOLDER
	Word := "mutated"
	UI_LLM_SLOT_PLACEHOLDER := Word
	AssertTrue(_LLM_SlotIsPlaceholder(Word) == true)
	AssertEqual(Word . "| b", _TPAE_Pieces({ Chunks: [{ type: "equal", text: Word }, { type: "equal", text: " b" }],
		NextWords: "" }), "only the start of the line loses its spacing")
	LLM_TooltipSetDisplayOpts(Map("info_model", Word, ConfigLeaf.NAV_MODIFIERS, Word))
	AssertEqual(Word . "," . Word, _LLM_Tooltip_InfoModel . "," . _LLM_Tooltip_NavMods)
	_TTK_WithHooks(Map(KeyNameLabel, (Name) => "[" . Name . "]"),
		() => AssertEqual("[" . Word . "]", _LLM_FormatValModifiers(Word)))
}
Test("prediction edges: a word is only itself", () => _TTK_WithGlobals(Map("UI_LLM_SLOT_PLACEHOLDER", "",
	"_LLM_Tooltip_ShowInfoBar", false, "_LLM_Tooltip_InfoModel", "", "_LLM_Tooltip_FooterSlots", 1,
	"_LLM_Tooltip_NavMods", ""), _TPAE_AWordIsOnlyItself))

_TPAE_ALineIsReadWithoutOptions() {
	Slot := { Chunks: [{ type: "equal", text: "a" }, { type: "insert", text: "b" }], NextWords: "c d", HasCorrections: true }
	AssertEqual("a|b| c d", _TPAE_Pieces(Slot), "a line is the selected one unless said otherwise, and its words part")
	AssertEqual("a|b*| c d*", _TPAE_Pieces(Slot, false))
	AssertEqual("model", _LLM_FormatInfoLine("model"), "no time is shown that was not measured")
	_TTK_WithHooks(Map(KeyNameLabel, (Name) => Name, KeyNameComboLabel, (Name) => Name, KeyNameFill, (Key, Name) => Key),
		() => AssertEqual(_LLM_BuildNavHint(2, ""), _LLM_BuildNavHint(2), "the arrows are bare unless a key is set"))
}
Test("prediction edges: a line, its times and its chords are read without options", _TPAE_ALineIsReadWithoutOptions)





; ============================
; ============================
; ======= 3/ The panel =======
; ============================
; ============================

_TPAE_ASpanIsDrawnWhole() {
	Canvas := _TTK_Canvas()
	AssertEqual(48, _LLM_TooltipDrawText(Canvas, 5, 6, 20, "0000A5", 12, "abc"))
	AssertEqual(48, _LLM_TooltipDrawSegments(Canvas, 5, 6, 20, [{ Text: "abc", Role: "next", Bold: false }], false))
	_TTK_AssertLines(["« abc » BackgroundTrans x5 y6 w50 h20 / norm c0000A5 s12",
		"« abc » BackgroundTrans x5 y6 w50 h20 / norm c0000A7 s12"], Canvas.Controls)
}
Test("prediction edges: a span without a limit is drawn whole, in the plain font", () => _TLAC_WithPanel(Map(),
	_TPAE_ASpanIsDrawnWhole))

_TPAE_AnEmptyPanelTakesNoRoom(Timers) {
	Size := (Slots, More, Hooks := Map()) => (Lines := _TLAC_Draw(Slots, 1, , More, Hooks), Lines[Lines.Length])
	Waiting := ["...", "..."]
	AssertEqual(Size(Waiting, Map()), Size(Waiting, Map("_TOOLTIP_INFO_FONT_SIZE", 24)),
		"a panel that only waits keeps no room for the times")
	; Mark 16, gap 16, chord 60, paddings 28.
	AssertEqual("120x34 242424", Size([{ Text: "x", Chunks: [], NextWords: " " }], Map(),
		Map(_LLM_TooltipFooterTexts, () => { Hint: "", Info: "", InfoSizing: "" })), "words that are only spacing have no width")
}
Test("prediction edges: what a panel does not show takes no room", () => _TTK_WithScreen(_TPAE_AnEmptyPanelTakesNoRoom))

_TPAE_SharedRowsAreTexts() {
	Items := [{ Text: "abcd", TriggerLabel: "ab", Glyph: "g", ColorHex: "#FF0000" }]
	Window := Gui("-Caption +ToolWindow +E0x20")
	try {
		_TooltipDrawSharedHotstringRows(Window, Items, _LLM_TooltipMeasureHeader(Items), 300)
		Shown := []
		for Control in Window
			Shown.Push(Control.Type . ":" . Control.Text)
		AssertEqual("Text:,Text:g,Text:abcd,Text:ab,Text:", _TTK_Join(Shown),
			"band, chip, text, trigger and rule are texts of the window")
	} finally Window.Destroy()
}
Test("prediction edges: the rows above a prediction are texts of its window",
	() => _TTK_WithMeasure(_TPAE_SharedRowsAreTexts))
