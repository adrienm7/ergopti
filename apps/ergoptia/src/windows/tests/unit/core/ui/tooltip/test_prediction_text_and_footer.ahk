; tests/unit/core/ui/tooltip/test_prediction_text_and_footer.ahk

; ==============================================================================
; MODULE: Prediction Tooltip Text and Footer Tests
; DESCRIPTION:
; What the prediction panel writes and where: the timing line, the navigation
; hint, the footer on one row or two, the pieces of a line cut at their limit,
; the display options, and the chain's two timings. Translations are replaced
; by known ones, and text is measured by the known font of the layout plan tests.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Slots and lines =======
; ==================================
; ==================================

_TLTX_Placeholders() {
	global UI_LLM_SLOT_PLACEHOLDER
	for Slot in ["", " `t ", "…", "...", "wait", { Text: "wait" }, { Text: "" }, {}, 5, 0] {
		AssertTrue(_LLM_SlotIsPlaceholder(Slot) == true, "« " . (IsObject(Slot) ? "object" : Slot) . " » holds no text")
		AssertTrue(_LLM_SlotIsEmpty(Slot) == true)
	}
	for Slot in ["a", "....", "wait a", { Text: "0" }] {
		AssertTrue(_LLM_SlotIsPlaceholder(Slot) == false)
		AssertTrue(_LLM_SlotIsEmpty(Slot) == false)
	}
	UI_LLM_SLOT_PLACEHOLDER := ""
	AssertTrue(_LLM_SlotIsPlaceholder("later") == true, "without a shared placeholder the tooltip's own is used")
	AssertTrue(_LLM_SlotIsPlaceholder("wait") == false)
	AssertTrue(_LLM_AllSlotsPlaceholder(["", "…"]) == true)
	AssertTrue(_LLM_AllSlotsPlaceholder(["", "a"]) == false)
	AssertTrue(!_LLM_AllSlotsPlaceholder([]), "no slot is not a waiting panel")
}
Test("prediction text: a slot without words is a placeholder", () => _TTK_WithGlobals(
	Map("UI_LLM_SLOT_PLACEHOLDER", "wait", "LLM_TOOLTIP_PLACEHOLDER", "later"), _TLTX_Placeholders))

_TLTX_SlotText() {
	AssertEqual("abc", _LLM_SlotGetText("abc"))
	AssertEqual("abc", _LLM_SlotGetText({ Text: "abc" }))
	AssertEqual("", _LLM_SlotGetText({}))
	AssertEqual("", _LLM_SlotGetText(12), "a number is no slot")
	AssertEqual("one two three", _LLM_SlotBodyText({ Text: "x", Chunks: [{ type: "equal", text: " one" },
		{ type: "insert", text: " two" }], NextWords: "three" }), "the pieces end to end, one space restored")
	AssertEqual("plain", _LLM_SlotBodyText("  plain"))
	AssertEqual("x a b", _LLM_SlotBodyText({ Chunks: [{ type: "equal", text: "x a" }], NextWords: "b" }),
		"a space inside the word before is not one after it")
	AssertEqual("a  c", _LLM_SlotBodyText({ Chunks: [{ type: "equal", text: "a" }], NextWords: "  c" }),
		"only the line's own leading spaces are dropped")
	AssertEqual("a c", _LLM_SlotBodyText({ Text: "", Chunks: [{ type: "equal", text: "a" }, { text: "?" },
		{ type: "other", text: "?" }, { type: "insert" }], NextWords: " c" }), "a chunk of no known kind is not shown")
	AssertEqual("", _LLM_RepeatChar("ab", 0))
	AssertEqual("", _LLM_RepeatChar("ab", -1))
	AssertEqual("ababab", _LLM_RepeatChar("ab", 3))
}
Test("prediction text: a slot reads as its pieces end to end", _TLTX_SlotText)

_TLTX_Emphasis() {
	Bold := (Slot, Selected) => (Out := [], _TLTX_PushBold(_LLM_SlotSegments(Slot, Selected), Out), _TTK_Join(Out))
	Slot := (Changes := Map()) => _TLTX_Slot(Changes)
	AssertEqual("typed0,corrected1,next1", Bold(Slot(), false), "an unselected correction stands out by its weight")
	AssertEqual("typed0,corrected0,next0", Bold(Slot(), true), "a selected one by its colour")
	AssertEqual("typed0,corrected0,next0", Bold(Slot(Map("HasCorrections", false)), false))
	AssertEqual("typed0,corrected0,next0", Bold(Slot(Map("DisableBold", true)), false))
	AssertEqual("corrected0,next0", Bold(Slot(Map("Chunks", [{ type: "equal", text: " " }, { type: "insert", text: "b" }])),
		false), "without typed words there is nothing to stand out from")
	NoFlag := Slot()
	NoFlag.DeleteProp("HasCorrections")
	AssertEqual("typed0,corrected0,next0", Bold(NoFlag, false))
}

_TLTX_Slot(Changes) {
	Slot := { Text: "", Chunks: [{ type: "equal", text: "a" }, { type: "insert", text: "b" }], NextWords: "c",
		HasCorrections: true }
	for Name, Value in Changes
		Slot.%Name% := Value
	return Slot
}

_TLTX_PushBold(Segments, Out) {
	for Segment in Segments
		Out.Push(Segment.Role . Segment.Bold)
}
Test("prediction text: only an unselected correction of typed words is bold", _TLTX_Emphasis)

_TLTX_Prefixes() {
	global _LLM_Tooltip_PredIndent
	Both := (Count) => "[" . _LLM_GetActivePrefix(Count) . "][" . _LLM_GetInactivePrefix(Count) . "]"
	AssertEqual("[  >][.]", Both(2), "a positive indent pushes the selected line")
	AssertEqual("[>][.]", Both(1), "a lone line is never pushed")
	_LLM_Tooltip_PredIndent := 1
	AssertEqual("[ >][.]", Both(2))
	_LLM_Tooltip_PredIndent := "-2"
	AssertEqual("[>][  .]", Both(2))
	_LLM_Tooltip_PredIndent := -4
	AssertEqual("[>][> ]", Both(3))
}
Test("prediction text: the prefixes follow the indentation setting", () => _TTK_WithGlobals(
	Map("_LLM_Tooltip_PredIndent", 2, "UI_LLM_ACTIVE_PREFIX", ">", "UI_LLM_INACTIVE_ALIGN_CHAR", "."), _TLTX_Prefixes))

_TLTX_Refusals() {
	AssertThrows(() => _LLM_SegmentColorHex("typo", true), "an unknown role has no colour")
	for Seconds in ["", "soon", -0.1]
		AssertThrows(_LLM_TooltipLifetimeMs.Bind(Seconds), "« " . Seconds . " » is no lifetime")
	AssertEqual(50, _LLM_TooltipLifetimeMs(0.1), "the floor")
	AssertEqual(300, _LLM_TooltipLifetimeMs(0.5), "less the decrement")
}
Test("prediction text: an unknown role and an impossible lifetime are refused", () => _TTK_WithGlobals(
	Map("UI_TIMEOUT_DECREMENT_SEC", 0.2, "UI_TIMEOUT_FLOOR_SEC", 0.05), _TLTX_Refusals))

_TLTX_WrapSlot() {
	AssertEqual("2,3,1,3,1,1", _TTK_Join([LLM_TooltipWrapSlot(1, 1, 3), LLM_TooltipWrapSlot(2, 1, 3),
		LLM_TooltipWrapSlot(3, 1, 3), LLM_TooltipWrapSlot(1, -1, 3), LLM_TooltipWrapSlot(2, -1, 3),
		LLM_TooltipWrapSlot(1, 1, 1)]))
}
Test("prediction text: the cycle loops at both ends", _TLTX_WrapSlot)





; ===============================
; ===============================
; ======= 2/ Known labels =======
; ===============================
; ===============================

; Translations by key; a key without one comes back as itself, as t() does.
_TLTX_WithLabels(Labels, Body) {
	Known := Map("key_name.tab", "Tab", "key_name.shift", "Shift", "key_name.ctrl", "Ctrl", "key_name.alt", "Alt",
		"key_name.win", "Win", "llm.tooltip.hint_accept_single", "{1} takes it",
		"llm.tooltip.hint_accept_center", "{1} takes", "llm.tooltip.hint_or", "{1} or {2}")
	for Key, Text in Labels
		Known[Key] := Text
	return _TTK_WithHooks(Map(t, (Key, *) => Known.Get(Key, Key)), () => _TTK_WithGlobals(Map(
		"UI_LLM_FOOTER_SPACE_DIV", " ", "UI_LLM_FOOTER_COMBINED_SEP", "|", "UI_LLM_HINT_ACCEPT_KEY", "tab",
		"UI_LLM_HINT_NAV_LEFT_KEYS", "shift+tab", "UI_LLM_HINT_NAV_RIGHT_KEYS", "ctrl+tab",
		"UI_LLM_HINT_ARROW_LEFT", "L", "UI_LLM_HINT_ARROW_RIGHT", "R", "UI_LLM_HINT_ARROW_SEP_LEFT", "<",
		"UI_LLM_HINT_ARROW_SEP_RIGHT", ">", "UI_LLM_SHORTCUT_ORDER", "ctrl,alt,shift,cmd",
		"UI_LLM_SHORTCUT_JOINER", "+"), Body))
}

_TLTX_NavHint() {
	AssertEqual("Tab takes it", _LLM_BuildNavHint(1, "alt"), "one prediction has nowhere to go")
	AssertEqual("Shift + Tab or L < Tab takes > Ctrl + Tab or R", _LLM_BuildNavHint(2))
	AssertEqual("Shift + Tab or Alt+Shift + L < Tab takes > Ctrl + Tab or Alt+Shift + R",
		_LLM_BuildNavHint(3, "alt+shift"))
	AssertEqual("Shift + Tab < Tab takes > Ctrl + Tab", _LLM_BuildNavHint(3, "none"), "arrows off are not advertised")
}
Test("prediction text: the footer names every chord that navigates", () => _TLTX_WithLabels(Map(), _TLTX_NavHint))
Test("prediction text: an untranslated « or » shows its key", () => _TLTX_WithLabels(
	Map("llm.tooltip.hint_or", "llm.tooltip.hint_or"),
	() => AssertEqual("llm.tooltip.hint_or", _LLM_HintEither("a", "b"))))

_TLTX_ChordLabels() {
	AssertEqual("Alt+Ctrl", _LLM_FormatValModifiers(" alt + ctrl +"), "spaces and empty parts are dropped")
	AssertEqual("", _LLM_FormatValModifiers("none"))
	Label := (Idx, Mods) => _LLM_PredictionShortcutLabel(Idx, Mods)
	AssertEqual("Ctrl+Alt+1", Label(1, "ALT + ctrl"), "in the shared order, whatever the setting's")
	AssertEqual("9", Label(9, ""))
	AssertEqual("0", Label(10, ""), "the tenth row is the zero key")
	for Idx in [0, 11, -1, "1", 1.0]
		AssertEqual("", Label(Idx, "ctrl"), "row " . Idx . " has no chord")
}
Test("prediction text: a row's chord is named in the shared order", () => _TLTX_WithLabels(Map(), _TLTX_ChordLabels))

_TLTX_InfoLine() {
	AssertEqual("m — ⏱ 1.23 s — 5.68 s", _LLM_FormatInfoLine("m", 1234, 5678))
	AssertEqual("⏱ 0.00 s", _LLM_FormatInfoLine("", 1, 0), "one millisecond is a timing")
	AssertEqual("m — ⏱ 2.00 s", _LLM_FormatInfoLine("m", 0, 2000), "the total alone")
	AssertEqual("⏱ 0.00 s", _LLM_FormatInfoLine("", 0, 1))
	AssertEqual("⏱ 5000.00 s", _LLM_FormatInfoLine("", 0, 5000000))
	AssertEqual("m", _LLM_FormatInfoLine("m", "?", -5))
	AssertEqual("", _LLM_FormatInfoLine("", 0, 0))
	AssertEqual("", _LLM_FormatInfoLine(""))
	AssertEqual("m — ⏱ 10.00 s — 10.00 s", _LLM_FormatInfoLine("m", 0, 0, true), "sized for the worst timings")
	AssertEqual("⏱ 0.50 s — 0.75 s", _LLM_FormatInfoLine("", 500, 750, true), "known timings are kept")
}
Test("prediction text: the timing line shows only what is known", _TLTX_InfoLine)





; =========================
; =========================
; ======= 3/ Footer =======
; =========================
; =========================

_TLTX_FooterTexts() {
	global _LLM_Tooltip_ShowInfoBar, _LLM_Tooltip_Chain
	Texts := _LLM_TooltipFooterTexts()
	AssertEqual("Tab takes it", Texts.Hint)
	AssertEqual("m — ⏱ 1.00 s — 2.00 s", Texts.Info)
	AssertEqual("m — ⏱ 10.00 s — 10.00 s", Texts.InfoSizing)
	_LLM_Tooltip_Chain := { TtftMs: 0, TtltMs: 0 }
	AssertEqual("m", _LLM_TooltipFooterTexts().Info, "timings not known yet are not invented")
	_LLM_Tooltip_ShowInfoBar := false
	Texts := _LLM_TooltipFooterTexts()
	AssertEqual("Tab takes it", Texts.Hint)
	AssertEqual("|", Texts.Info . "|" . Texts.InfoSizing, "the information bar is off")
}
Test("prediction text: the footer's texts follow the display options", () => _TLTX_WithLabels(Map(),
	() => _TTK_WithGlobals(Map("_LLM_Tooltip_ShowInfoBar", true, "_LLM_Tooltip_InfoModel", "m",
		"_LLM_Tooltip_FooterSlots", 1, "_LLM_Tooltip_NavMods", "", "_LLM_Tooltip_Chain",
		{ StartTick: 0, FirstShowTick: 0, LastUpdateTick: 0, TtftMs: 1000, TtltMs: 2000 }), _TLTX_FooterTexts)))

_TLTX_WithFooter(Body) {
	return () => _TTK_WithMeasure(() => _TTK_WithGlobals(Map("UI_LLM_FOOTER_SPACE_DIV", " ",
		"UI_LLM_FOOTER_COMBINED_SEP", "|", "_TOOLTIP_HINT_COLOR_HEX", "999999", "_TOOLTIP_INFO_COLOR_HEX", "8F8F8F"), Body))
}

_TLTX_FooterMeasure() {
	Size := (Part) => IsObject(Part) ? Part.W . "x" . Part.H : Part
	Shown := (Footer) => _TTK_Join([Size(Footer.Hint), Size(Footer.Info), Size(Footer.InfoSizing), Size(Footer.Sep),
		Size(Footer.Combined), Size(Footer.CombinedSizing)], " ")
	; Hint and separator in a 12 pixel font, information in an 8 pixel one.
	AssertEqual("36x16 16x12 32x12 36x16 88x16 104x16",
		Shown(_LLM_TooltipMeasureFooter({ Hint: "abc", Info: "ab", InfoSizing: "abcd" })))
	AssertEqual("36x16 0 0 36x16 0 0", Shown(_LLM_TooltipMeasureFooter({ Hint: "abc", Info: "", InfoSizing: "" })))
	AssertEqual("0 16x12 32x12 36x16 0 0", Shown(_LLM_TooltipMeasureFooter({ Hint: "", Info: "ab", InfoSizing: "abcd" })))
	Tall := _LLM_TooltipJoinFooter({ Hint: { W: 1, H: 2 }, Sep: { W: 10, H: 9 } }, { W: 100, H: 3 })
	AssertEqual("111x9", Size(Tall), "as tall as its tallest part")
	AssertEqual("111x30", Size(_LLM_TooltipJoinFooter({ Hint: { W: 1, H: 2 }, Sep: { W: 10, H: 9 } }, { W: 100, H: 30 })))
}
Test("prediction text: the footer is measured part by part", _TLTX_WithFooter(_TLTX_FooterMeasure))

_TLTX_FooterDraw() {
	Texts := { Hint: "abc", Info: "ab", InfoSizing: "abcd" }
	Footer := _LLM_TooltipMeasureFooter(Texts)
	Draw := (Layout, Footer) => (Canvas := _TTK_Canvas(), _LLM_TooltipDrawFooter(Canvas, Layout, Texts, Footer),
		Canvas.Controls)
	Layout := { Mode: "combined", W: 200, SepY: 50, CombinedY: 58, HintY: 0, InfoY: 0 }
	_TTK_AssertLines([
		"«  » Background545454 x0 y50 w200 h1 / s1",
		"« abc » BackgroundTrans x56 y58 w38 h16 / norm c999999 s9",
		"«  |  » BackgroundTrans x92 y58 w38 h16 / norm c545454 s9",
		"« ab » BackgroundTrans x128 y62 w18 h12 / norm c8F8F8F s6"], Draw(Layout, Footer))
	Layout := { Mode: "stacked", W: 200, SepY: 50, CombinedY: 0, HintY: 58, InfoY: 80 }
	Hint := "« abc » BackgroundTrans x82 y58 w38 h16 / norm c999999 s9"
	Info := "« ab » BackgroundTrans x92 y80 w18 h12 / norm c8F8F8F s6"
	Rule := "«  » Background545454 x0 y50 w200 h1 / s1"
	_TTK_AssertLines([Rule, Hint, Info], Draw(Layout, Footer))
	Footer.Info := 0
	_TTK_AssertLines([Rule, Hint], Draw(Layout, Footer))
	Footer := _LLM_TooltipMeasureFooter(Texts)
	Footer.Hint := 0
	_TTK_AssertLines([Rule, Info], Draw(Layout, Footer))
	Layout.Mode := "none"
	_TTK_AssertLines([], Draw(Layout, Footer))
}
Test("prediction text: the footer is centred, on one row or two", _TLTX_WithFooter(_TLTX_FooterDraw))

_TLTX_PanelLayout() {
	Style := { PadX: 14, PadY: 7, LineSpacing: 8, HintSpacing: 4, ShortcutW: 0, LabelGap: 16, MaxPredsW: 800 }
	Lay := (Row, Footer) => (L := _LLM_TooltipLayout([{ W: Row, H: 20 }], Footer, Style),
		L.Mode . " " . _TTK_Join([L.ContentW, L.H, L.SepY, L.CombinedY, L.HintY, L.InfoY]))
	Footer := (Hint, Info, Sizing) => { Hint: Hint ? { W: Hint, H: 15 } : 0, Info: Info ? { W: Info, H: 13 } : 0,
		InfoSizing: Sizing ? { W: Sizing, H: 13 } : 0, Combined: { W: Hint + 30 + Info, H: 15 },
		CombinedSizing: { W: Hint + 30 + Sizing, H: 15 } }
	AssertEqual("combined 240,65,35,43,0,0", Lay(240, Footer(100, 100, 110)), "a worst case as wide as the lines fits")
	AssertEqual("stacked 239,82,35,0,43,62", Lay(239, Footer(100, 110, 110)), "one unit less wraps, without widening")
	AssertEqual("combined 230,65,35,43,0,0", Lay(230, Footer(100, 100, 200)), "a live footer as wide as the panel fits")
	AssertEqual("stacked 100,65,35,0,43,0", Lay(50, Footer(100, 0, 0)), "a hint alone widens the panel")
	AssertEqual("stacked 110,63,35,0,0,43", Lay(50, Footer(0, 100, 110)), "so does the information, at its worst")
	AssertEqual("none 50,34,0,0,0,0", Lay(50, Footer(0, 0, 0)))
	Empty := _LLM_TooltipLayout([], Footer(0, 0, 0), Style)
	AssertEqual("28,14,0", Empty.W . "," . Empty.H . "," . Empty.RowY.Length)
	Column := _LLM_TooltipShortcutColumn(10, 1, 16, 800)
	AssertEqual("17,27", Column.ZoneW . "," . Column.PredsW, "the narrowest chord still has its column")
}
Test("prediction text: the panel wraps its footer at the exact width", _TLTX_PanelLayout)





; ===================================
; ===================================
; ======= 4/ Pieces of a line =======
; ===================================
; ===================================

_TLTX_DrawText() {
	Draw := (Args*) => (Canvas := _TTK_Canvas(), W := _LLM_TooltipDrawText(Canvas, Args*),
		W . ": " . (Canvas.Controls.Length ? Canvas.Controls[1] : "nothing"))
	AssertEqual("48: « abc » BackgroundTrans x5 y15 w50 h20 / norm c112233 s12", Draw(5, 10, 25, "112233", 12, "abc"),
		"measured when no size is given, on the row's bottom")
	AssertEqual("72: « abc » BackgroundTrans x5 y10 w74 h20 / italic bold c112233 s12",
		Draw(5, 10, 20, "112233", 12, "abc", "italic bold"), "a bold piece is measured in bold")
	AssertEqual("48: « abc » BackgroundTrans x5 y10 w50 h20 / bolder c112233 s12",
		Draw(5, 10, 3, "112233", 12, "abc", "bolder"), "a piece taller than its row starts with it")
	AssertEqual("0: nothing", Draw(5, 10, 20, "112233", 12, ""))
	Size := { W: 40, H: 20 }
	AssertEqual("40: « abc » BackgroundTrans x5 y10 w42 h20 / norm c112233 s12",
		Draw(5, 10, 20, "112233", 12, "abc", "norm", Size, 40), "a piece as wide as its limit is whole")
	AssertEqual("1: « abc » BackgroundTrans 0x4000 x5 y10 w1 h20 / norm c112233 s12",
		Draw(5, 10, 20, "112233", 12, "abc", "norm", Size, 1))
	AssertEqual("39: « abc » BackgroundTrans 0x4000 x5 y10 w39 h20 / norm c112233 s12",
		Draw(5, 10, 20, "112233", 12, "abc", "norm", Size, 39), "one unit more ends in an ellipsis")
}
Test("prediction text: a piece is drawn on the row's bottom and cut at its limit", () => _TTK_WithMeasure(_TLTX_DrawText))

_TLTX_DrawSegments() {
	Segments := [{ Text: "ab", Role: "typed", Bold: false }, { Text: "cd", Role: "corrected", Bold: true },
		{ Text: "ef", Role: "next", Bold: false }]
	Draw := (Selected, Limit) => (Canvas := _TTK_Canvas(),
		W := _LLM_TooltipDrawSegments(Canvas, 10, 0, 20, Segments, Selected, 0, Limit), [W, Canvas.Controls])
	Result := Draw(true, 0)
	AssertEqual(112, Result[1], "32 + 48 in bold + 32")
	_TTK_AssertLines(["« ab » BackgroundTrans x10 y0 w34 h20 / norm c808080 s12",
		"« cd » BackgroundTrans x42 y0 w50 h20 / bold c40E666 s12",
		"« ef » BackgroundTrans x90 y0 w34 h20 / norm cFF9E1A s12"], Result[2])
	Result := Draw(false, 50)
	AssertEqual(50, Result[1])
	_TTK_AssertLines(["« ab » BackgroundTrans x10 y0 w34 h20 / norm c808080 s12",
		"« cd » BackgroundTrans 0x4000 x42 y0 w18 h20 / bold c808080 s12"], Result[2])
	Result := Draw(false, 32)
	AssertEqual("32,1", Result[1] . "," . Result[2].Length, "nothing is drawn past a line that ends at its limit")
	Result := Draw(false, 33)
	AssertEqual("33,2", Result[1] . "," . Result[2].Length, "one unit left is still drawn in")
	Result := Draw(false, 1)
	AssertEqual("1,1", Result[1] . "," . Result[2].Length)
	Size := _LLM_TooltipMeasureSegments([])
	AssertEqual("0x0", Size.W . "x" . Size.H)
	Size := _LLM_TooltipMeasureSegments(Segments)
	AssertEqual("112x20,3,48", Size.W . "x" . Size.H . "," . Size.Pieces.Length . "," . Size.Pieces[2].W)
	Size := _LLM_TooltipMeasureSegments([{ Text: "a", Bold: 0 }, { Text: "b", Bold: 1 }, { Text: "c", Bold: 0 }],
		(Text, Bold) => { W: 5, H: Bold ? 30 : 10 })
	AssertEqual("15x30", Size.W . "x" . Size.H, "as tall as its tallest piece")
}
Test("prediction text: the pieces follow each other up to the limit", () => _TTK_WithMeasure(
	() => _TTK_WithGlobals(Map("UI_LLM_CORR_SEL_HEX", "40E666", "UI_LLM_NW_SEL_HEX", "FF9E1A",
		"UI_LLM_UNSEL_GRAY_HEX", "808080"), _TLTX_DrawSegments)))

_TLTX_RowIsAsWideAsItsWidestRendering() {
	Measure := (Text, Bold) => { W: StrLen(Text) * (Bold ? 20 : 10), H: Bold ? 22 : 18 }
	Slot := _TLTX_Slot(Map("NextWords", " c"))
	; Selected 10+10+20 = 40, unselected 10+20+40 = 70.
	Body := _LLM_TooltipMeasureSlotBody(Slot, Measure)
	AssertEqual("70x22 40 70", Body.W . "x" . Body.H . " " . Body.Selected.W . " " . Body.Unselected.W)
	Row := (Active, Inactive, Suffix) => (R := _LLM_TooltipMeasurePredictionRow(Slot, Active, Inactive, Suffix, Measure),
		R.W . "x" . R.H)
	AssertEqual("75x22", Row({ W: 30, H: 18 }, { W: 5, H: 18 }, 4), "the bold rendering is the wider")
	AssertEqual("80x40", Row({ W: 30, H: 40 }, { W: 5, H: 18 }, 10), "mark and suffix belong to the selected one")
	AssertEqual("70x41", Row({ W: 0, H: 40 }, { W: 0, H: 41 }, 10))
}
Test("prediction text: a row is as wide as its widest rendering", _TLTX_RowIsAsWideAsItsWidestRendering)





; =====================================
; =====================================
; ======= 5/ Options and timing =======
; =====================================
; =====================================

_TLTX_Options() {
	global _LLM_Tooltip_ShowInfoBar, _LLM_Tooltip_InfoModel, _LLM_Tooltip_FooterSlots
	global _LLM_Tooltip_NavMods, _LLM_Tooltip_PredIndent, _LLM_Tooltip_ValMods
	State := () => _TTK_Join([_LLM_Tooltip_ShowInfoBar, _LLM_Tooltip_InfoModel, _LLM_Tooltip_FooterSlots,
		_LLM_Tooltip_NavMods, _LLM_Tooltip_PredIndent, _LLM_Tooltip_ValMods], "|")
	LLM_TooltipSetDisplayOpts(0)
	AssertEqual("1|old|7|cmd|5|shift", State(), "no options, no change")
	LLM_TooltipSetDisplayOpts(Map("show_info_bar", 1, "info_model", "m", "slot_count", "3", "nav_modifiers", "alt",
		"pred_indent", "-2", "val_modifiers", "ctrl"))
	AssertEqual("1|m|3|alt|-2|ctrl", State())
	AssertTrue(_LLM_Tooltip_FooterSlots is Integer && _LLM_Tooltip_PredIndent is Integer)
	LLM_TooltipSetDisplayOpts(Map("show_info_bar", 0, "slot_count", 0, "val_modifiers", ""))
	AssertEqual("0||1||-2|", State(), "an absent option is off, but the indent stays and a bare digit is a choice")
	LLM_TooltipSetDisplayOpts(Map())
	AssertEqual("0||1||-2|", State())
}
Test("prediction text: the display options are read as given, or off", () => _TTK_WithGlobals(
	Map("_LLM_Tooltip_ShowInfoBar", true, "_LLM_Tooltip_InfoModel", "old", "_LLM_Tooltip_FooterSlots", 7,
		"_LLM_Tooltip_NavMods", "cmd", "_LLM_Tooltip_PredIndent", 5, "_LLM_Tooltip_ValMods", "shift"), _TLTX_Options))

; Runs Body(Judged) over a chain of its own; Judged collects each judged display.
_TLTX_WithChain(Body) {
	return () => _TLTX_RunChain(Body, [])
}

_TLTX_RunChain(Body, Judged) {
	return _TTK_WithHooks(Map(_LLM_TooltipJudgeFirstDisplay, (Ms) => Judged.Push(Ms)),
		() => _TTK_WithGlobals(Map("_LLM_Tooltip_Chain", { StartTick: 0, FirstShowTick: 0, LastUpdateTick: 0,
			TtftMs: 0, TtltMs: 0 }), () => Body.Call(Judged)))
}

_TLTX_ChainState() {
	global _LLM_Tooltip_Chain
	C := _LLM_Tooltip_Chain
	return _TTK_Join([C.StartTick, C.FirstShowTick, C.LastUpdateTick, C.TtftMs, C.TtltMs])
}

_TLTX_ChainStreams(Judged) {
	global _LLM_Tooltip_Chain
	Chain := _LLM_Tooltip_Chain
	LLM_TooltipRefreshChainTiming()
	LLM_TooltipMarkChainTimingOnly(500)
	AssertEqual("0,0,0,0,0", _TLTX_ChainState(), "no chain, no timing")
	Before := A_TickCount
	LLM_TooltipSetChainStart()
	Assert(Chain.StartTick >= Before && Chain.StartTick <= A_TickCount)
	Chain.StartTick := A_TickCount - 300
	Before := A_TickCount
	LLM_TooltipRefreshChainTiming()
	First := Chain.TtftMs
	Assert(First >= 300 && First <= 300 + A_TickCount - Before, "the first display is timed from the start")
	AssertEqual(Chain.StartTick + First, Chain.FirstShowTick)
	AssertEqual(Chain.FirstShowTick, Chain.LastUpdateTick)
	AssertEqual(First, _TTK_Join(Judged))
	Chain.StartTick -= 1000
	LLM_TooltipRefreshChainTiming()
	AssertEqual(First, Chain.TtftMs, "a later display is not the first")
	AssertEqual(1, Judged.Length)
	Chain.LastUpdateTick := Chain.StartTick + 2500
	LLM_TooltipMarkChainTimingOnly(Chain.StartTick + 9999)
	AssertEqual(2500, Chain.TtltMs, "the total ends at the last update, not at the call")
	AssertEqual(First, Chain.TtftMs)
	LLM_TooltipSetChainStart()
	AssertEqual("0,0,0,0", _TTK_Join([Chain.FirstShowTick, Chain.LastUpdateTick, Chain.TtftMs, Chain.TtltMs]),
		"a new chain starts from nothing")
	_LLM_TooltipResetChain()
	AssertEqual("0,0,0,0,0", _TLTX_ChainState())
}
Test("prediction text: a streamed chain times its first display and its last update", _TLTX_WithChain(_TLTX_ChainStreams))

_TLTX_ChainBatch(Judged) {
	global _LLM_Tooltip_Chain
	Chain := _LLM_Tooltip_Chain
	Chain.StartTick := 1000
	LLM_TooltipMarkChainTimingOnly(1700)
	AssertEqual("1000,1700,0,700,700", _TLTX_ChainState(), "the only display is the first and the last")
	AssertEqual("700", _TTK_Join(Judged))
	Chain.TtftMs := 0
	Chain.FirstShowTick := 1200
	LLM_TooltipMarkChainTimingOnly(1900)
	AssertEqual("1000,1200,0,900,900", _TLTX_ChainState(), "a display already seen is not judged again")
	AssertEqual(1, Judged.Length)
	Chain.StartTick := 1000, Chain.FirstShowTick := 1, Chain.LastUpdateTick := 1, Chain.TtltMs := 1
	_LLM_TooltipResetChain()
	AssertEqual("0,0,0,0,0", _TLTX_ChainState())
}
Test("prediction text: a batch chain's only display is timed once", _TLTX_WithChain(_TLTX_ChainBatch))

_TLTX_AnUnreadableBudgetIsLogged(Lines) {
	_TTK_WithHooks(Map(TimingsGet, _TPRB_Throw), () => _LLM_TooltipJudgeFirstDisplay(5))
	AssertEqual(1, _TUBC_CountLines(Lines,
		"The first display could not be judged against its budget: injected native failure."))
}
Test("prediction text: an unreadable display budget is logged, not thrown",
	() => _TUBC_WithLog(_TLTX_AnUnreadableBudgetIsLogged))
