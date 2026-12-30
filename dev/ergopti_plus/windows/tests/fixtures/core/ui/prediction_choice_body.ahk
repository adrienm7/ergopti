; tests/fixtures/core/ui/prediction_choice_body.ahk

; ==============================================================================
; MODULE: Prediction Choice
; DESCRIPTION:
; Moves between the predictions on the screen, accepts one, withdraws and hides
; them, over the stand-ins of bubble_doors.ahk, and writes the texts of the
; bubble. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\bubble_doors.ahk

; Two predictions on the screen, told no more, then Work.
On(Work, Final := true, Said := 0) {
	Before() {
		Fresh(), LLM_TooltipShow(["one", {Text: "two"}], 1, Final, Meta("timeout_ms", 5000)), _LLM_TooltipDrainMetricQueue(), Story.Reset(Said, Story.Fault, Story.Kind)
		return Told(Work(_LLM_TooltipGetCurrentRecord(), _TooltipActiveSurface)) . Seen()
	}
	return Before
}
Play(Label, Work, Said := 0, Final := true, From := "") => Story.One(Label, On(Work, Final, Said), 0, From)
Off(Label, Work) => Story.One(Label, () => (Fresh(), Told(Work()) . Seen()))
; The record on the screen in a state it should not have.
Odd(Record, Surface, Change) {
	switch Change {
		case "claimed", "accepted", "dismissed": Record.Lifecycle.Outcome := Change
		case "withdrawn": Record.WithdrawalPending := true
		case "loading": Record.Kind := "loading"
		case "painted elsewhere": Surface.RenderedActiveIdx := 2
		case "never painted": Surface.DeleteProp("RenderedActiveIdx")
		case "painted as a text": Surface.RenderedActiveIdx := "1"
		case "before the first": Record.ActiveIdx := 0, Surface.RenderedActiveIdx := 0
		case "after the last": Record.ActiveIdx := 3, Surface.RenderedActiveIdx := 3
		case "of another generation": Record.Generation := 99
		case "without slots": Record.Slots := 5
		case "of one slot": Record.Slots := ["one"]
		case "without a life": Record.Lifecycle := 0
		case "of an empty slot": Record.Slots := ["", "x"]
		case "never shown": Record.ShownAt := 0
		case "shown long ago": Record.ShownAt := A_TickCount - 700
	}
}
Changes := ["as it is", "claimed", "withdrawn", "loading", "painted elsewhere", "never painted", "painted as a text", "before the first", "after the last", "of another generation", "of one slot", "of an empty slot", "never shown", "shown long ago"]
Asked(Change, Record, Surface) => (Odd(Record, Surface, Change), Told(LLM_TooltipGetText()) . "," . (Snapshot := LLM_TooltipGetAcceptSnapshot(), IsObject(Snapshot) ? Snapshot.Text . Snapshot.ActiveIdx . Snapshot.Slots.Length . Told(Snapshot.AcceptSource) . Snapshot.AppName . (Snapshot.Surface == Surface) . (Snapshot.Record == Record) : Snapshot) . "," . LLM_TooltipGetSlots().Length . "," . LLM_TooltipGetActiveIdx() . "," . LLM_TooltipIsVisible() . LLM_TooltipOwnsSurface() . LLM_TooltipIsLoading() . LLM_TooltipInGracePeriod() . LLM_TooltipNavCycleIsOwned())
for Change in Changes
	Play("ask " . Change, Asked.Bind(Change))
Off("ask nothing", () => Told(LLM_TooltipGetText()) . LLM_TooltipGetAcceptSnapshot() . LLM_TooltipGetSlots().Length . LLM_TooltipGetActiveIdx() . LLM_TooltipIsVisible() . LLM_TooltipOwnsSurface() . LLM_TooltipIsLoading() . LLM_TooltipInGracePeriod() . LLM_TooltipNavCycleIsOwned() . Told(LLM_TooltipGetPresentedToken()))
Play("ask out of step", Asked.Bind("as it is"), Map("sync1", 0, "sync2", 0)), Play("ask of no route", Asked.Bind("as it is"), Map("routes1", 0))

; Moves.
Last := "present"
for Delta in [1, -1]
	Play("move by " . Delta, Moved.Bind(Delta), , , Last)
Moved(Delta, *) => LLM_TooltipCycleActiveIdx(Delta)
for Name, Delta in Map("0", 0, "2", 2, "a text", "1", "a half", 1.0)
	Play("move by " . Name, Moved.Bind(Delta))
Play("move by one's own way", (*) => LLM_TooltipCycleActiveIdx(1, (Target) => Target == 2)), Play("move by one's own way, refused", (*) => LLM_TooltipCycleActiveIdx(1, (*) => 0))
for Change in ["claimed", "loading", "of one slot", "without slots", "without a life"]
	Play("move one " . Change, MovedOdd.Bind(Change))
MovedOdd(Change, Record, Surface) => (Odd(Record, Surface, Change), LLM_TooltipCycleActiveIdx(1))
for Index in [0, 2, 9]
	Play("choose " . Index, Chosen.Bind(Index), , false, Last)
Chosen(Index, *) => LLM_TooltipSetActiveIdx(Index)
Off("choose nothing", () => LLM_TooltipSetActiveIdx(1)), Play("choose while loading", (Record, Surface) => (Odd(Record, Surface, "loading"), LLM_TooltipSetActiveIdx(1))), Play("wrap", (*) => LLM_TooltipWrapSlot(1, -1, 4) . LLM_TooltipWrapSlot(4, 1, 4) . LLM_TooltipWrapSlot(2, 1, 4) . LLM_TooltipWrapSlot(2, -1, 4) . LLM_TooltipWrapSlot(3, 1, 4))
Owned(Change, Record, Surface) => (Odd(Record, Surface, Change), _LLM_TooltipRenderOwnedNavigation(Record, Surface))
for Change in ["as it is", "before the first", "after the last", "without slots"]
	Play("draw again " . Change, Owned.Bind(Change), , , "remaining|present")
Play("draw again another record", (Record, Surface) => _LLM_TooltipRenderOwnedNavigation({}, Surface)), Play("draw again another surface", (Record, Surface) => _LLM_TooltipRenderOwnedNavigation(Record, {})), Play("draw again no record", (Record, Surface) => _LLM_TooltipRenderOwnedNavigation(0, Surface)), Play("draw again no surface", (Record, Surface) => _LLM_TooltipRenderOwnedNavigation(Record, 0)), Off("draw again nothing", () => _LLM_TooltipRenderOwnedNavigation({}, {}))

; An acceptance, from its claim to its end.
Claimed(Change, Record, Surface) => (Odd(Record, Surface, Change), Life := LLM_TooltipClaimAcceptance(Record, Surface, 1), IsObject(Life) ? Life.Outcome . (Life == Record.Lifecycle) : Life)
for Change in ["as it is", "claimed", "loading", "painted elsewhere", "never painted", "painted as a text", "without slots"]
	Play("claim one " . Change, Claimed.Bind(Change))
for Index in [0, 2, 3, "1"]
	Play("claim place " . A_Index, ClaimedAt.Bind(Index))
ClaimedAt(Index, Record, Surface) => (Surface.RenderedActiveIdx := Index, Life := LLM_TooltipClaimAcceptance(Record, Surface, Index), IsObject(Life))
Play("claim refused", Claimed.Bind("as it is"), Map("claim1", 0)), Play("claim another record", (Record, Surface) => LLM_TooltipClaimAcceptance({}, Surface, 1)), Play("claim another surface", (Record, Surface) => LLM_TooltipClaimAcceptance(Record, {}, 1)), Play("claim nothing", (Record, Surface) => LLM_TooltipClaimAcceptance(0, Surface, 1) . LLM_TooltipClaimAcceptance(Record) . LLM_TooltipClaimAcceptance(Record, 0, 1)), Off("claim on no screen", () => LLM_TooltipClaimAcceptance({}, {}, 1))
Ended(Accepted, Final, Record, Surface) => (Record.Lifecycle.Suggested := Final, LLM_TooltipClaimAcceptance(Record, Surface, 1), LLM_TooltipFinalizeAcceptance(Record.Lifecycle, Accepted) . LLM_TooltipFinalizeAcceptance(Record.Lifecycle, Accepted))
for Accepted in [true, false]
	Play("end " . Accepted, Ended.Bind(Accepted, true)), Play("end unsaid " . Accepted, Ended.Bind(Accepted, false))
Off("end nothing", () => LLM_TooltipFinalizeAcceptance(0, 1))

; A withdrawal, and the ways to hide.
Withdrawn(Change, Record, Surface) => (Odd(Record, Surface, Change), Got := LLM_TooltipWithdrawExact(Record, Change == "claimed"), IsObject(Got) ? (Got == Record) . Got.WithdrawalPending : Got)
for Change in ["as it is", "claimed", "withdrawn", "loading", "of another generation"]
	Play("withdraw one " . Change, Withdrawn.Bind(Change))
Play("withdraw one twice", (Record, Surface) => (LLM_TooltipWithdrawExact(Record), LLM_TooltipWithdrawExact(Record).Kind)), Play("withdraw, a swap to try again", Withdrawn.Bind("as it is"), Map("swap1", Map("retry", true))), Play("withdraw, no swap", Withdrawn.Bind("as it is"), Map("swap1", 0)), Play("withdraw another", (*) => LLM_TooltipWithdrawExact({})), Play("withdraw nothing", (*) => LLM_TooltipWithdrawExact(0)), Off("withdraw on no screen", () => LLM_TooltipWithdrawExact({}))
Play("hide", (*) => LLM_TooltipHide()), Play("hide refused", (*) => LLM_TooltipHide(), Map("hide1", 0)), Play("hide accepted", (Record, Surface) => (LLM_TooltipClaimAcceptance(Record, Surface, 1), LLM_TooltipHide(true))), Play("hide of a generation", (*) => LLM_TooltipHide(false, 11)), Play("hide of a request", (*) => LLM_TooltipHide(false, 11, 21)), Play("hide a loading", (Record, Surface) => (Odd(Record, Surface, "loading"), LLM_TooltipHide())), Off("hide nothing", LLM_TooltipHide), Off("hide nothing accepted", () => LLM_TooltipHide(true))
Play("hide this record", (Record, Surface) => LLM_TooltipHide(false, , , Record)), Play("hide this life", (Record, Surface) => LLM_TooltipHide(false, , , {Lifecycle: Record.Lifecycle})), Play("hide another record", (*) => LLM_TooltipHide(false, , , {})), Play("hide another life", (*) => LLM_TooltipHide(false, , , {Lifecycle: {}})), Play("hide a life that is none", (*) => LLM_TooltipHide(false, , , {Lifecycle: 0})), Off("hide a record from no screen", () => LLM_TooltipHide(false, , , {}))

; The end of a bubble's time, and the time a header leaves.
Due(Said, Record, Surface) => (Kept := [], Answer := _LLM_TooltipReservationDeadlineFn(Surface, (Fn, Ms) => Kept.Push(Ms)), Answer . Told(Kept))
Play("time over", Due.Bind(0)), Play("time over, not hidden", Due.Bind(0), Map("hide1", 0)), Play("time over while paused", (Record, Surface) => (Suspend(1), Due(0, Record, Surface))), Play("time over for another", (*) => (Suspend(1), _LLM_TooltipReservationDeadlineFn({}))), Play("time over for nothing", (*) => (Suspend(1), _LLM_TooltipReservationDeadlineFn(0))), Play("time over, tried again", (Record, Surface) => _LLM_TooltipReservationDeadlineFn(Surface), Map("hide1", 0))
Kept(Change, Record, Surface) => (Odd(Record, Surface, Change), _LLM_TooltipPreserveActiveDeadline())
for Change in ["as it is", "loading", "without a life"]
	Play("time kept, " . Change, Kept.Bind(Change))
Play("time kept, none left", Kept.Bind("as it is"), Map("remaining1", 0)), Play("time kept, for ever", (Record, Surface) => (Record.Lifecycle.TimeoutDurationMs := 0, _LLM_TooltipPreserveActiveDeadline())), Play("time kept, as a text", (Record, Surface) => (Record.Lifecycle.TimeoutDurationMs := "9", _LLM_TooltipPreserveActiveDeadline())), Play("time kept, unknown", (Record, Surface) => (Record.Lifecycle.DeleteProp("TimeoutDurationMs"), Kept := _LLM_TooltipPreserveActiveDeadline(), Record.Lifecycle.TimeoutDurationMs := 1, Kept)), Play("time kept, since never", (Record, Surface) => (Record.Lifecycle.DeleteProp("TimeoutOrigin"), _LLM_TooltipPreserveActiveDeadline())), Off("time kept, nothing", _LLM_TooltipPreserveActiveDeadline)
Item(Origin, Duration) => {ExpireOriginTick: Origin, ExpireDurationMs: Duration}
Play("header time", (*) => _LLM_TooltipSharedHeaderNextExpiryMs([Item(5, 5), {}, Item(1, 2), Item(9, 0), Item(0, 0)], 0) . "," . _LLM_TooltipSharedHeaderNextExpiryMs([], 0)), Play("header time armed", (*) => _LLM_TooltipArmSharedHeaderExpiry([Item(1, 2)])), Play("header time of none", (*) => _LLM_TooltipArmSharedHeaderExpiry([])), Off("header time on no screen", () => _LLM_TooltipArmSharedHeaderExpiry([Item(1, 2)]))
Play("header over", (Record, Surface) => _LLM_TooltipExpireSharedHeader(Surface), , , "remaining|present"), Play("header over while paused", (Record, Surface) => (Suspend(1), _LLM_TooltipExpireSharedHeader(Surface))), Play("header over for another", (*) => _LLM_TooltipExpireSharedHeader({})), Off("header over on no screen", () => _LLM_TooltipExpireSharedHeader({}))

; The counters told later.
Counted(Events*) {
	global _LLM_TooltipMetricQueue := Events
	return _LLM_TooltipDrainMetricQueue()
}
Off("counters", () => Counted({Kind: "suggested", AppName: "a", Count: 2, Slots: []}, {Kind: "other"}, {Kind: "dismissed", AppName: "b", Slots: [1]})), Story.One("counters that raise", () => (Fresh(), Counted({Kind: "suggested", AppName: "a", Count: 2}, {Kind: "dismissed", AppName: "b", Slots: [1]})), Map("suggested1", Error("no")))
Off("counters of nothing", () => _LLM_TooltipQueueMetricUnsafe("x", 0)), Off("counters of no slots", () => (_LLM_TooltipQueueMetricUnsafe("dismissed", {Slots: 5, AppName: "z"}), _LLM_TooltipMetricQueue.Length))
Source(Value) => Told(_LLM_TooltipCloneAcceptSource(Value))
Off("source", () => Source(5) . Source(Map()) . Source(Map("hwnd", 4, "other", 5)))

; The texts.
for Text in ["", " `t", "…", "...", "…wait", "…WAIT", "a", "...a"]
	Off("awaited " . A_Index, Awaited.Bind(Text))
Awaited(Text) => _LLM_SlotIsPlaceholder(Text) . _LLM_SlotIsEmpty({Text: Text}) . _LLM_AllSlotsPlaceholder([Text, ""]) . _LLM_AllSlotsPlaceholder(["", Text])
Off("awaited of its own", () => (Mine("mine"), Kept := _LLM_SlotIsPlaceholder("mine") . _LLM_SlotIsPlaceholder("…wait"), Mine(""), Kept)), Off("awaited of nothing", () => _LLM_AllSlotsPlaceholder([]) . _LLM_SlotIsPlaceholder(5) . _LLM_SlotIsPlaceholder({}))
Mine(Text) {
	global UI_LLM_SLOT_PLACEHOLDER := Text
}
for Indent in [-5, -4, -3, -2, -1, 0, 1, 3]
	for Count in [1, 2]
		Off("prefix " . Indent . " of " . Count, Prefixed.Bind(Indent, Count))
Prefixed(Indent, Count) => (Both := _LLM_LinePrefixes(Indent, Count, ">", "~"), "'" . Both.Selected . "' '" . Both.Unselected . "'")
E(Text) => {type: "equal", text: Text}
N(Text) => {type: "insert", text: Text}
Parts(Slot) => Told(_LLM_SlotSegments(Slot)) . Told(_LLM_SlotSegments(Slot, false)) . "'" . _LLM_SlotBodyText(Slot) . "'"
for Name, Slot in Map("a text", " text", "no chunk", {Text: "t"}, "spaces", {Text: "t", Chunks: [E("  "), N(" a"), E(" b ")], NextWords: " c"}, "words apart", {Chunks: [E("a")], NextWords: "b"}, "words after a space", {Chunks: [E("a ")], NextWords: "b"}, "words before a space", {Chunks: [E("a")], NextWords: " b"}, "words alone", {NextWords: " b"}, "corrections", {Chunks: [E("a"), N("b")], NextWords: "c", HasCorrections: true}, "corrections without a bold", {Chunks: [E("a"), N("b")], HasCorrections: true, DisableBold: true}, "corrections with a bold", {Chunks: [E("a"), N("b")], HasCorrections: true, DisableBold: false}, "corrections of nothing typed", {Chunks: [E(" `n"), N("b")], HasCorrections: true}, "corrections as a text", {Chunks: [E("a"), N("b")], HasCorrections: 2}, "a chunk without a kind", {Text: "t", Chunks: [{text: "a"}, {type: "equal"}]}, "a number", 5)
	Off("pieces of " . Name, Parts.Bind(Slot))
for Role in ["corrected", "next", "typed", "other"]
	Off("color of " . Role, Colored.Bind(Role))
Colored(Role) => _LLM_SegmentColorHex(Role, false) . _LLM_SegmentColorHex(Role, true)
for Mods in ["", "none", "alt", "alt + shift", "+alt+", "SHIFT+ctrl"]
	Off("keys " . Mods, Keyed.Bind(Mods))
Keyed(Mods) => _LLM_FormatValModifiers(Mods) . " " . _LLM_PredictionShortcutLabel(1, Mods) . " " . _LLM_PredictionShortcutLabel(10, Mods)
Off("keys of places", () => _LLM_PredictionShortcutLabel(0, "alt") . _LLM_PredictionShortcutLabel(11, "alt") . _LLM_PredictionShortcutLabel("2", "alt") . _LLM_PredictionShortcutLabel(9, ""))
for Row in [["", "", ""], ["m", "", ""], ["", 1234, ""], ["", "", 2345], ["m", 1234, 2345], ["m", 0, 0], ["m", "x", -1], ["", 1, 1]]
	Off("bar " . A_Index, Barred.Bind(Row))
Barred(Row) => _LLM_FormatInfoLine(Row*) . " / " . _LLM_FormatInfoLine(Row[1], Row[2], Row[3], true)
for Row in [[1, "alt"], [2, ""], [2, "none"], [2, "alt+shift"], [0, ""]]
	Off("hint " . A_Index, _LLM_BuildNavHint.Bind(Row*))
Off("either", () => _LLM_HintEither("a", "b")), Off("either translated", () => (t.DefineProp("Call", {call: (Self, Key) => "{1} or {2}"}), Text := _LLM_HintEither("a", "b"), t.DeleteProp("Call"), Text))
Options(Rest*) => (LLM_TooltipSetDisplayOpts(Map(Rest*)), _LLM_Tooltip_ShowInfoBar . "," . _LLM_Tooltip_InfoModel . "," . _LLM_Tooltip_FooterSlots . "," . _LLM_Tooltip_NavMods . "," . _LLM_Tooltip_PredIndent . "," . _LLM_Tooltip_ValMods)
Off("options", () => Options("show_info_bar", 5, "info_model", "m", "slot_count", 4.0, "nav_modifiers", "ctrl", "pred_indent", "-2", "val_modifiers", "")), Off("options of nothing", () => Options()), Off("options that are none", () => Options("show_info_bar", 0, "info_model", "", "slot_count", 0, "nav_modifiers", "")), Off("options without a map", () => (LLM_TooltipSetDisplayOpts(5), Options()))
for Seconds in [0, "0", 0.2, 1.5, 1.6, 10, "3", -1, "x"]
	Off("life of " . Seconds . (Seconds is String ? " as a text" : ""), _LLM_TooltipLifetimeMs.Bind(Seconds))
Off("generation", () => LLM_TooltipRenderGenerationIsCurrent(10) . LLM_TooltipRenderGenerationIsCurrent(9) . LLM_TooltipRenderGenerationIsCurrent("10") . (Zeroed(), LLM_TooltipRenderGenerationIsCurrent(0)))
Zeroed() {
	global _TooltipGeneration := 0
}

; The sizes.
Size(W, H := 10) => {W: W, H: H}
Style := {PadX: 6, PadY: 4, LineSpacing: 3, HintSpacing: 2, ShortcutW: 7, LabelGap: 5, MaxPredsW: 60}
Foot(Hint, Info, Wide := 0, Combined := 0) => {Hint: Hint, Info: Info, InfoSizing: Info, Combined: Combined, CombinedSizing: Wide}
for Name, Footer in Map("nothing", Foot(0, 0), "a hint", Foot(Size(20), 0), "an information", Foot(0, Size(80)), "both on one line", Foot(Size(20), Size(15), Size(40), Size(40, 12)), "both just on one line", Foot(Size(20), Size(15), Size(42), Size(42)), "both too wide", Foot(Size(20), Size(50, 11), Size(75), Size(75)))
	Off("layout of " . Name, Laid.Bind(Footer))
Laid(Footer) => Told(_LLM_TooltipLayout([Size(30, 20), Size(10, 15)], Footer, Style))
Off("columns", () => Told(_LLM_TooltipShortcutColumn(30, 0, 5, 99)) . Told(_LLM_TooltipShortcutColumn(30, 9, 5, 40)) . Told(_LLM_TooltipColumnPlacement(50, 10, 8, 40)) . Told(_LLM_TooltipColumnPlacement(50, 10, 8, 41)))
Off("header sizes", () => Told(_LLM_TooltipHeaderLayout([Size(30), Size(20)], [Size(0), Size(9)], {PadX: 6, PadY: 4, LabelGap: 5}))), Off("header sizes without a label", () => Told(_LLM_TooltipHeaderLayout([Size(30)], [Size(0)], {PadX: 6, PadY: 4, LabelGap: 5}))), Off("header sizes of nothing", () => Told(_LLM_TooltipHeaderLayout([], [], {PadX: 6, PadY: 4, LabelGap: 5}))), Off("layout moved", () => Told(_LLM_TooltipShiftLayout(_LLM_TooltipLayout([Size(30, 20)], Foot(Size(20), 0), Style), 100, 200)))
Off("drawn", () => (G := Window(""), _LLM_TooltipDrawText(G, 1, 2, 30, "C", 9, "") . "," . _LLM_TooltipDrawText(G, 1, 2, 30, "C", 9, "abc", "bold") . "," . _LLM_TooltipDrawText(G, 1, 2, 5, "C", 9, "abc", , Size(40, 9), 40) . "," . _LLM_TooltipDrawText(G, 1, 2, 5, "C", 9, "abc", , Size(41, 9), 40) . "," . _LLM_TooltipDrawText(G, 1, 2, 30, "C", 9, "abc", "norm italic")))
