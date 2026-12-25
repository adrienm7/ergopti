; tests/fixtures/core/ui/prediction_lines_body.ahk

; ==============================================================================
; MODULE: Lines Of The Prediction Bubble
; DESCRIPTION:
; Cuts, colours, measures, places and draws the lines and the footer of the
; predictions one step at a time, over the stand-ins of their bubble. Argument:
; the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\bubble_doors.ahk

for Name in ["MarginX", "MarginY"]
	Window.Prototype.DefineProp(Name, {set: ((Kind, Self, Value) => Story.Say(Kind . "(" . Value . ")")).Bind(Name)})
Tell(Label, Work, Said := 0) => Story.One(Label, () => Told(Work()), Said)

; Before any setting.
Tell("footer before any setting", _LLM_TooltipFooterTexts), Tell("shortest display", () => _LLM_TOOLTIP_MIN_DISPLAY_MS)

; The mark of the chosen line, and what keeps the others under it.
for Indent in [-5, -4, -3, -2, -1, 0, 1, 2]
	for Count in [1, 2, 3]
		Tell("prefixes " . Indent . " for " . Count, _LLM_LinePrefixes.Bind(Indent, Count, ">", "~"))
Indented(Indent, Count) => (LLM_TooltipSetDisplayOpts(Map("pred_indent", Indent)), "<" . _LLM_GetActivePrefix(Count) . "><" . _LLM_GetInactivePrefix(Count) . ">")
for Indent in ["2", 0, -2]
	Tell("prefixes set to " . Indent, Indented.Bind(Indent, 2)), Tell("prefixes set to " . Indent . " alone", Indented.Bind(Indent, 1))
for Count in [-1, 0, 1, 3]
	Tell("repeat " . Count, _LLM_RepeatChar.Bind("ab", Count))

; What a slot reads, and in which role.
Equal(Text) => {type: "equal", text: Text}
Insert(Text) => {type: "insert", text: Text}
Slots := Map("a text", "  a text", "spaces", "  ", "nothing", "", "a number", 5, "an object of a text", {Text: " t"}, "an object of nothing", {}, "typed and to come", {Text: "w", Chunks: [Equal(" He")], NextWords: "world"}, "typed, a space, to come", {Text: "w", Chunks: [Equal("He ")], NextWords: "world"}, "typed, to come after a space", {Text: "w", Chunks: [Equal("He")], NextWords: " world"},
	"corrected", {Text: "w", Chunks: [Equal("He"), Insert("llo")], NextWords: "world", HasCorrections: true}, "corrected without emphasis", {Text: "w", Chunks: [Equal("He"), Insert("llo")], NextWords: "world", HasCorrections: true, DisableBold: true}, "corrected with it kept", {Text: "w", Chunks: [Equal("He"), Insert("llo")], NextWords: "world", HasCorrections: true, DisableBold: false}, "corrected, unsaid", {Text: "w", Chunks: [Equal("He"), Insert("llo")], HasCorrections: 2}, "corrected and nothing typed", {Text: "w", Chunks: [Equal(" "), Insert("llo")], HasCorrections: true},
	"spaces first", {Text: "w", Chunks: [Equal("  "), Equal("`t a"), Equal(" b")]}, "a kind unknown", {Text: "w", Chunks: [{type: "drop", text: "x"}, {text: "y"}, {type: "equal"}, Equal("a")]}, "words to come only", {Text: "w", NextWords: " `n next"}, "chunks of nothing", {Text: " whole", Chunks: []})
for Name, Slot in Slots {
	Tell("pieces of " . Name, _LLM_SlotSegments.Bind(Slot)), Tell("pieces unchosen of " . Name, _LLM_SlotSegments.Bind(Slot, false)), Tell("body of " . Name, _LLM_SlotBodyText.Bind(Slot))
	Tell("measured " . Name, _LLM_TooltipMeasureSlotBody.Bind(Slot)), Tell("row of " . Name, _LLM_TooltipMeasurePredictionRow.Bind(Slot, {W: 7, H: 5}, {W: 9, H: 60}, 3))
}
for Name, Slot in Map("nothing", "", "spaces", " `t", "dots", "...", "an ellipsis", "…", "a word", "a", "the mark", "wait", "an object", {Text: ""}, "a number", 5)
	Tell("awaited, " . Name, _LLM_SlotIsPlaceholder.Bind(Slot))
Marked(Mark, Slot) {
	global UI_LLM_SLOT_PLACEHOLDER := Mark
	Answer := _LLM_SlotIsPlaceholder(Slot)
	global UI_LLM_SLOT_PLACEHOLDER := ""
	return Answer
}
Tell("awaited by its mark", Marked.Bind("mark", "mark")), Tell("awaited by another mark", Marked.Bind("mark", "…wait")), Tell("awaited by the usual mark", Marked.Bind("", "…wait"))
for Name, List in Map("none", [], "all", ["", " "], "all but one", ["", "a", ""])
	Tell("awaited slots, " . Name, _LLM_AllSlotsPlaceholder.Bind(List))
Colours(Role) => _LLM_SegmentColorHex(Role, 1) . " " . _LLM_SegmentColorHex(Role, 0)
for Role in ["typed", "corrected", "next"]
	Tell("colour " . Role, Colours.Bind(Role))

; Chords, in words.
for Mods in ["", "none", "alt", "ctrl+alt", " shift + CTRL ", "alt++ctrl", "+", "win"]
	Tell("words of <" . Mods . ">", _LLM_FormatValModifiers.Bind(Mods)), Tell("shortcut of <" . Mods . ">", _LLM_PredictionShortcutLabel.Bind(2, Mods)), Tell("hint of <" . Mods . ">", _LLM_BuildNavHint.Bind(2, Mods))
for Index in [0, 1, 9, 10, 11, "1", 1.0]
	Tell("shortcut " . Index . " " . Type(Index), _LLM_PredictionShortcutLabel.Bind(Index, "alt"))
for Count in [0, 1, 2]
	Tell("hint for " . Count, _LLM_BuildNavHint.Bind(Count))
Translated(Template, Work) {
	t.DefineProp("Call", {call: (Self, Key) => Template})
	try return Work()
	finally t.DeleteProp("Call")
}
Tell("either in its language", () => Translated("{1} or {2}", () => _LLM_HintEither("a", "b"))), Tell("either untranslated", () => _LLM_HintEither("a", "b"))

; The settings, one by one.
Set(Options) {
	LLM_TooltipSetDisplayOpts(Map("show_info_bar", 1, "info_model", "old", "slot_count", 4, "nav_modifiers", "win", "pred_indent", 9, "val_modifiers", "win")), LLM_TooltipSetDisplayOpts(Options)
	return _LLM_Tooltip_ShowInfoBar . "," . _LLM_Tooltip_InfoModel . "," . _LLM_Tooltip_FooterSlots . "," . _LLM_Tooltip_NavMods . "," . _LLM_Tooltip_PredIndent . "," . _LLM_Tooltip_ValMods
}
for Name, Options in Map("nothing", Map(), "no map", 0, "a bar", Map("show_info_bar", "x"), "no bar", Map("show_info_bar", 0), "a model", Map("info_model", "m"), "no model", Map("info_model", ""), "slots", Map("slot_count", 1.9), "no slot", Map("slot_count", 0), "one slot", Map("slot_count", 1), "keys", Map("nav_modifiers", "alt"), "no keys", Map("nav_modifiers", ""), "an indent", Map("pred_indent", "-2"), "other keys", Map("val_modifiers", ""))
	Tell("set " . Name, Set.Bind(Options))

; The time of a chain, and the bar that tells it.
Chain() => _LLM_Tooltip_Chain
Timed(Work, Start, First, Last, Ttft, Ttlt) {
	for Name, Value in Map("StartTick", Start, "FirstShowTick", First, "LastUpdateTick", Last, "TtftMs", Ttft, "TtltMs", Ttlt)
		Chain().%Name% := Value
	Work()
	return (Chain().FirstShowTick ? Chain().FirstShowTick == First ? "same" : Chain().FirstShowTick == Chain().LastUpdateTick ? "now" : Chain().FirstShowTick : 0) . " " . (Chain().LastUpdateTick == Last ? "same" : "now") . " " . (Abs(Chain().TtftMs) > 5000 ? "long" : Chain().TtftMs) . " " . Chain().TtltMs
}
Mark := () => LLM_TooltipMarkChainTimingOnly(1000)
for Name, Row in Map("not started", [0, 0, 0, 0, 0], "started", [300, 0, 0, 0, 0], "shown", [300, 500, 0, 200, 0], "updated", [300, 500, 800, 200, 0], "updated, never shown", [300, 0, 800, 0, 0], "shown at once", [300, 500, 0, 0, 0])
	Tell("chain " . Name, Timed.Bind(Mark, Row*)), Tell("chain refreshed " . Name, Timed.Bind(LLM_TooltipRefreshChainTiming, Row*)), Tell("chain reset " . Name, Timed.Bind(_LLM_TooltipResetChain, Row*))
Tell("chain started again", () => (Timed(LLM_TooltipSetChainStart, 1, 2, 3, 4, 5), (A_TickCount - Chain().StartTick < 5000) . Chain().FirstShowTick . Chain().LastUpdateTick . Chain().TtftMs . Chain().TtltMs))
for Row in [["", "", ""], ["m", "", ""], ["m", 0, 0], ["m", 1500, 0], ["m", 1500, 2500], ["m", 0, 2500], ["", 1500, 2500], ["", 0, 2500], ["", 1500, 0], ["m", "x", 1], ["m", 1, -1]]
	Tell("bar of <" . Row[1] . "> " . Row[2] . "/" . Row[3], _LLM_FormatInfoLine.Bind(Row*)), Tell("widest bar of <" . Row[1] . "> " . Row[2] . "/" . Row[3], ((Given) => _LLM_FormatInfoLine(Given[1], Given[2], Given[3], true)).Bind(Row))
Texts(Bar, Slots) => (LLM_TooltipSetDisplayOpts(Map("show_info_bar", Bar, "info_model", "m", "slot_count", Slots, "nav_modifiers", "alt")), Timed(() => 0, 1, 2, 3, 4000, 5000), _LLM_TooltipFooterTexts())
Tell("footer without a bar", Texts.Bind(0, 1)), Tell("footer with a bar", Texts.Bind(1, 2))

; Lifetimes, and the first of the rows above to end.
for Seconds in [0, "0", 0.5, 1, 1.5, 1.6, 3, "3", -1, -0.1, "x", ""]
	Tell("lifetime of <" . Round(IsNumber(Seconds) ? Seconds : 9, 1) . "> " . Type(Seconds) . " " . A_Index, _LLM_TooltipLifetimeMs.Bind(Seconds))
Ends(Values*) {
	Items := []
	for Value in Values
		Items.Push(Value == "never" ? {} : {ExpireOriginTick: 0, ExpireDurationMs: Value})
	return _LLM_TooltipSharedHeaderNextExpiryMs(Items, 0)
}
Tell("next end of none", Ends), Tell("next end of one for ever", () => Ends("never")), Tell("next end of several", () => Ends(30, 10, "never", 20, 0)), Tell("next end of one ended", () => Ends(0)), Tell("next end in a moment", () => Ends(1))
Armed(Surface, Items) {
	global _TooltipActiveSurface := Surface
	return _LLM_TooltipArmSharedHeaderExpiry(Items)
}
Tell("armed for a row", () => Armed({}, [{ExpireOriginTick: 0, ExpireDurationMs: 30}])), Tell("armed for a row without a bubble", () => Armed(0, [{ExpireOriginTick: 0, ExpireDurationMs: 30}])), Tell("armed for no row", () => Armed({}, [])), Tell("armed for the shortest", () => Armed({}, [{ExpireOriginTick: 0, ExpireDurationMs: 1}]))

; Sizes and places.
Size(W, H) => {W: W, H: H}
Measured(Hint, Info, Sizing) => _LLM_TooltipMeasureFooter({Hint: Hint, Info: Info, InfoSizing: Sizing})
for Row in [["", "", ""], ["hint", "", ""], ["", "info", "info+"], ["hint", "info", "info+"], ["hint", "", "info+"]]
	Tell("footer measured " . A_Index, Measured.Bind(Row*))
for Row in [[50, 0, 5, 100], [50, 10, 5, 100], [50, 1, 5, 100], [90, 10, 5, 100], [0, 0, 5, 100]]
	Tell("column " . A_Index, _LLM_TooltipShortcutColumn.Bind(Row*))
for Row in [[100, 20, 15, 80], [100, 20, 15, 81], [100, 0, 0, 100], [100, 20, 15, 10]]
	Tell("placement " . A_Index, _LLM_TooltipColumnPlacement.Bind(Row*))
Style := {PadX: 6, PadY: 4, LineSpacing: 3, HintSpacing: 2, ShortcutW: 10, LabelGap: 5, MaxPredsW: 400}
Laid(Rows, Hint, Info, Sizing) => _LLM_TooltipLayout(Rows, Measured(Hint, Info, Sizing), Style)
Two := [Size(100, 20), Size(60, 25)]
for Row in [[Two, "", "", ""], [Two, "hint", "", ""], [Two, "", "info", "info+"], [Two, "a", "b", "b"], [Two, "hint hint", "info", "info+"], [Two, "a very long hint indeed", "info", "info+"], [Two, "a", "info info info info info info", "info"], [[Size(10, 20)], "ab", "c", "cd"], [[], "", "", ""], [Two, "hint", "", "a sizing without its bar"]]
	Tell("layout " . A_Index, Laid.Bind(Row*))
; The combined row, one unit too wide, then just wide enough.
for Width in [87, 88, 89]
	Tell("layout around " . Width, ((W) => _LLM_TooltipLayout([Size(W - 15, 20)], Measured("hint", "info", "info"), Style)).Bind(Width))
Head(Sizes, Labels, Rest*) => _LLM_TooltipHeaderLayout(Sizes, Labels, {PadX: 6, PadY: 4, LabelGap: 5}, Rest*)
Tell("header of none", () => Head([], [])), Tell("header of two", () => Head([Size(10, 20), Size(30, 25)], [Size(0, 0), Size(8, 9)])), Tell("header without labels", () => Head([Size(10, 20)], [Size(0, 0)])), Tell("header of a narrow label", () => Head([Size(10, 20)], [Size(1, 1)]))
Tell("header with signs", () => Head([Size(10, 20), Size(30, 25)], [Size(0, 0), Size(8, 9)], {W: 8, H: 2, Zone: 12}, ["", "G"]))
Tell("header measured", () => _LLM_TooltipMeasureHeader([{Text: "abc", Label: "l", Glyph: ""}, {Text: "de", Label: "", Glyph: "G"}]))
for Least in [50, 500]
	Tell("layout shifted, at least " . Least, ((W) => _LLM_TooltipShiftLayout(Laid(Two, "a", "b", "b"), 30, W)).Bind(Least))

; What is drawn.
Paint := Gui()
for Row in [[""], ["abc"], ["abc", "bold"], ["abc", "norm italic"], ["abc", "norm", Size(7, 9)], ["abc", "norm", Size(7, 90)], ["abc", "norm", Size(7, 9), 6], ["abc", "norm", Size(7, 9), 7], ["abc", "norm", Size(7, 9), 1], ["abc", "norm", Size(7, 9), 8]]
	Tell("text drawn " . A_Index, _LLM_TooltipDrawText.Bind(Paint, 1, 2, 30, "COL", 10, Row*))
Pieces := _LLM_SlotSegments(Slots["corrected"], false)
for Limit in [0, 1, 24, 25, 60, 61, 500]
	Tell("line drawn within " . Limit, _LLM_TooltipDrawSegments.Bind(Paint, 5, 2, 20, Pieces, 1, 0, Limit))
Tell("line drawn without a limit", () => _LLM_TooltipDrawSegments(Paint, 5, 2, 20, Pieces, 0)), Tell("line drawn as measured", () => _LLM_TooltipDrawSegments(Paint, 5, 2, 20, Pieces, 1, [Size(1, 2), Size(3, 4), Size(5, 6)]))
Foot(Hint, Info, Sizing) => (Texts := {Hint: Hint, Info: Info, InfoSizing: Sizing}, Told(_LLM_TooltipDrawFooter(Paint, Laid(Two, Hint, Info, Sizing), Texts, Measured(Hint, Info, Sizing))))
for Row in [["", "", ""], ["hint", "", ""], ["", "info", "info"], ["a", "b", "b"], ["hint hint", "info", "info+"]]
	Tell("footer drawn " . A_Index, Foot.Bind(Row*))
Built(List, Chosen) => (_TooltipBuildGuiLlm(List, Chosen, _TooltipGeneration, Meta("is_final", true, "timeout_ms", 0), 20))
for Name, Row in Map("awaited slots", [["", "...", ""], 1], "a slot awaited between two", [["first", "", "third"], 3], "a wide slot chosen", [["a line much longer than any footer could ever be", "b"], 1], "a wide slot beside the chosen one", [["a line much longer than any footer could ever be", "b"], 2], "a slot wider than the footer", [["twenty-five letters here.", "b"], 1], "a slot wider than the footer, beside", [["twenty-five letters here.", "b"], 2], "eleven slots", [["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k"], 11])
	Run("built of " . Name, Built.Bind(Row*), , , "window")
ClaimedAt(Rest*) => (LLM_TooltipShow(["a", "b"], 1, true, Meta()), Record := _LLM_TooltipGetCurrentRecord(), Told(LLM_TooltipClaimAcceptance(Record, Rest*) is Object))
Run("claimed without its bubble", ClaimedAt, , , "claim"), Run("claimed without its line", () => ClaimedAt(_TooltipActiveSurface), , , "claim")
ExitApp(0)
