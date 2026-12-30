; tests/unit/core/ui/windows/test_tooltip_style_values.ahk

; ==============================================================================
; MODULE: Tooltip Style Value Tests
; DESCRIPTION:
; The tooltip style read from a constants file of this test: every key lands in
; its own global with its type, the derived greys and diameter, how the system's
; contrast and text size change it, and the shared window helpers beside it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\timers_due.ahk

; Each global, the section and key it comes from, the text the file holds and
; the value read.
_TSVL_Table() {
	return [
		["UI_FONT_NAME", "typography", "font_main_ahk", '"Probe Sans"', "Probe Sans"],
		["UI_FONT_SIZE_MAIN", "typography", "font_size_main_ahk", "41", 41],
		["UI_FONT_SIZE_HINT", "typography", "font_size_hint_ahk", "42", 42],
		["UI_FONT_SIZE_INFO", "typography", "font_size_info_ahk", "43", 43],
		["UI_PAD_X", "layout", "pad_x", "51", 51],
		["UI_PAD_Y", "layout", "pad_y", "52", 52],
		["UI_LABEL_GAP", "layout", "label_gap", "53", 53],
		["UI_GLYPH_BADGE_PAD_X", "layout", "glyph_badge_pad_x", "54", 54],
		["UI_GLYPH_BADGE_PAD_Y", "layout", "glyph_badge_pad_y", "55", 55],
		["UI_GLYPH_BADGE_GAP", "layout", "glyph_badge_gap", "56", 56],
		["UI_LLM_MAX_CONTENT_WIDTH", "layout", "llm_max_content_width", "57", 57],
		["UI_LINE_SPACING", "layout", "line_spacing", "58", 58],
		["UI_HINT_SPACING", "layout", "hint_spacing", "59", 59],
		["UI_CORNER_RADIUS", "layout", "corner_radius", "13", 26],
		["UI_SCREEN_MARGIN", "layout", "screen_margin", "61", 61],
		["UI_BG_HEX", "colors", "bg_hex", '"#202122"', "202122"],
		["UI_TEXT_HEX", "colors", "text_white", "0.5", "808080"],
		["UI_LABEL_COLOR_HEX", "colors", "label_hex", '"#000001"', "000001"],
		["UI_GLYPH_BADGE_HEX", "colors", "glyph_badge_white", "0.2", "333333"],
		["UI_HINT_COLOR_HEX", "colors", "hint_hex", '"#000002"', "000002"],
		["UI_INFO_COLOR_HEX", "colors", "info_hex", '"#000003"', "000003"],
		["UI_DIM_COLOR_HEX", "colors", "dim_hex", '"#000004"', "000004"],
		["UI_LOADING_TEXT_HEX", "colors", "loading_text_hex", '"000005"', "000005"],
		["UI_BORDER_ALPHA", "colors", "border_alpha_ahk", "0.75", 0.75],
		["UI_SEP_COLOR_HEX", "colors", "sep_alpha_ahk", "0.5", "909090"],
		["UI_TINT_LIGHTNESS", "tint", "lightness", "0.31", 0.31],
		["UI_TINT_SATURATION", "tint", "saturation", "0.32", 0.32],
		["UI_OFFSET_BELOW", "positioning", "caret_offset_y", "71", 71],
		["UI_OFFSET_RIGHT", "positioning", "caret_offset_x", "72", 72],
		["UI_WINDOW_OFFSET_Y", "positioning", "window_offset_y", "73", 73],
		["UI_MAX_CARET_HEIGHT_PX", "positioning", "max_caret_height", "74", 74],
		["UI_WINDOW_BOTTOM_INSET_PX", "positioning", "window_bottom_inset_ahk", "75", 75],
		["UI_HOTSTRING_TIMEOUT_SEC", "timing", "hotstring_timeout_sec", "8.1", 8.1],
		["UI_LLM_TIMEOUT_SEC", "timing", "llm_timeout_sec", "8.2", 8.2],
		["UI_TIMEOUT_DECREMENT_SEC", "timing", "timeout_decrement_sec", "8.3", 8.3],
		["UI_TIMEOUT_FLOOR_SEC", "timing", "timeout_floor_sec", "8.4", 8.4],
		["UI_TOOLTIP_SAFETY_SEC", "timing", "safety_timeout_sec", "8.5", 8.5],
		["UI_LLM_CORR_SEL_HEX", "llm_colors", "corr_sel_hex", '"#000011"', "000011"],
		["UI_LLM_NW_SEL_HEX", "llm_colors", "nw_sel_hex", '"#000012"', "000012"],
		["UI_LLM_UNSEL_GRAY_HEX", "llm_colors", "unsel_gray_hex", '"#000013"', "000013"],
		["UI_LLM_LOADING_HEX", "llm_colors", "loading_hex", '"#000014"', "000014"],
		["UI_LLM_CURSOR_HEX", "llm_colors", "cursor_hex", '"#000015"', "000015"],
		["UI_LLM_CMD_DIM_HEX", "llm_colors", "cmd_dim_hex", '"#000016"', "000016"],
		["UI_AI_LOADING_HEX", "accent_colors", "ai_loading_hex", '"#000017"', "000017"],
		["UI_LLM_ACTIVE_PREFIX", "llm_ui", "active_prefix", '"a1 "', "a1 "],
		["UI_LLM_SLOT_PLACEHOLDER", "llm_ui", "slot_placeholder", '"a2"', "a2"],
		["UI_LLM_INACTIVE_ALIGN_CHAR", "llm_ui", "inactive_align_char", '"a3"', "a3"],
		["UI_LLM_FOOTER_SPACE_DIV", "llm_ui", "footer_space_divider", '"a4"', "a4"],
		["UI_LLM_FOOTER_COMBINED_SEP", "llm_ui", "footer_combined_separator", '"a5"', "a5"],
		["UI_LLM_SHORTCUT_ORDER", "llm_ui", "shortcut_modifier_order", '"a6"', "a6"],
		["UI_LLM_SHORTCUT_JOINER", "llm_ui", "shortcut_joiner_ahk", '"a7"', "a7"],
		["UI_LLM_HINT_ACCEPT_KEY", "llm_ui", "hint_accept_key", '"a8"', "a8"],
		["UI_LLM_HINT_NAV_LEFT_KEYS", "llm_ui", "hint_nav_left_keys", '"a9"', "a9"],
		["UI_LLM_HINT_NAV_RIGHT_KEYS", "llm_ui", "hint_nav_right_keys", '"b1"', "b1"],
		["UI_LLM_HINT_ARROW_LEFT", "llm_ui", "hint_arrow_left", '"b2"', "b2"],
		["UI_LLM_HINT_ARROW_RIGHT", "llm_ui", "hint_arrow_right", '"b3"', "b3"],
		["UI_LLM_HINT_ARROW_SEP_LEFT", "llm_ui", "hint_arrow_sep_left", '"b4"', "b4"],
		["UI_LLM_HINT_ARROW_SEP_RIGHT", "llm_ui", "hint_arrow_sep_right", '"b5"', "b5"]
	]
}

; Reads (or writes) a style global by its name.
_TSVL_Global(Name, Value := unset) {
	global
	if IsSet(Value)
		%Name% := Value
	return %Name%
}

; Runs Body with every style global and the applied system state restored.
_TSVL_Restoring(Body) {
	global _UiStyleBase, _UiStyleAppliedKey, UI_HIGH_CONTRAST, UI_BORDER_COLOR_HEX
	Saved := Map("_UiStyleBase", _UiStyleBase, "_UiStyleAppliedKey", _UiStyleAppliedKey,
		"UI_HIGH_CONTRAST", UI_HIGH_CONTRAST, "UI_BORDER_COLOR_HEX", UI_BORDER_COLOR_HEX)
	for Row in _TSVL_Table()
		Saved[Row[1]] := _TSVL_Global(Row[1])
	try Body()
	finally {
		for Name, Value in Saved
			_TSVL_Global(Name, Value)
		Tooltip_UpdateStyles()
		if IsSet(Tooltip_LlmUiSyncFromShared)
			Tooltip_LlmUiSyncFromShared()
	}
}

_TSVL_FileReachesEveryGlobal() {
	global _SharedDir, _UiStyleBase
	SavedDir := _SharedDir
	Folder := A_Temp . "\ui_test_tsv_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	DirCreate(Folder . "\core\ui\data\tooltip")
	Sections := Map()
	for Row in _TSVL_Table()
		Sections[Row[2]] := Sections.Get(Row[2], "[" . Row[2] . "]`n") . Row[3] . " = " . Row[4] . "`n"
	Text := ""
	for Name, Lines in Sections
		Text .= Lines
	FileAppend(Text, Folder . "\core\ui\data\tooltip\constants.toml", "UTF-8-RAW")
	State := A11ySystem_State()
	try {
		_SharedDir := Folder
		UiStyle_LoadSharedConst()
		AssertEqual(51, _TOOLTIP_PADDING_X, "the tooltip takes the values just read")
		for Row in _TSVL_Table() {
			Value := _TSVL_Global(Row[1])
			; The machine's own contrast theme and text size apply after the file.
			if State.HighContrast || (State.TextScalePercent != 100 && InStr(Row[1], "UI_FONT_SIZE"))
				Value := _UiStyleBase.Get(Row[1], Value)
			AssertEqual(Row[5], Value, Row[1])
			AssertEqual(Type(Row[5]), Type(Value), Row[1] . " type")
		}
	} finally {
		_SharedDir := SavedDir
		DirDelete(Folder, true)
	}
}
Test("tooltip style: every key of the shared file reaches its global (tooltip-style-values)",
	(*) => _TSVL_Restoring(_TSVL_FileReachesEveryGlobal))

_TSVL_GreysAndHex() {
	AssertEqual("000000", UiStyle_GreyHex(0))
	AssertEqual("FFFFFF", UiStyle_GreyHex("1.0"))
	AssertEqual("0A0A0A", UiStyle_GreyHex(0.04), "two digits each")
	Values := Map("colors", Map("sharp", "#ABCDEF", "bare", "abcdef"))
	AssertEqual("ABCDEF", _UiStyleRequireHex(Values, "colors", "sharp"))
	AssertEqual("abcdef", _UiStyleRequireHex(Values, "colors", "bare"))
}
Test("tooltip style: a level is a grey and a colour loses its sign (tooltip-style-values)", _TSVL_GreysAndHex)

_TSVL_State(HighContrast, Percent, Back := "101112", Ink := "F0F1F2") =>
	{ HighContrast: HighContrast, TextScalePercent: Percent, InfoBkHex: Back, InfoTextHex: Ink }

_TSVL_SystemChanges() {
	global _UiStyleBase, _UiStyleAppliedKey
	Names := ["UI_TEXT_HEX", "UI_LABEL_COLOR_HEX", "UI_GLYPH_BADGE_HEX", "UI_HINT_COLOR_HEX", "UI_INFO_COLOR_HEX",
		"UI_DIM_COLOR_HEX", "UI_LOADING_TEXT_HEX", "UI_SEP_COLOR_HEX", "UI_BORDER_COLOR_HEX", "UI_LLM_CORR_SEL_HEX",
		"UI_LLM_NW_SEL_HEX", "UI_LLM_UNSEL_GRAY_HEX", "UI_LLM_LOADING_HEX", "UI_LLM_CURSOR_HEX", "UI_LLM_CMD_DIM_HEX"]
	for Index, Name in Names
		_UiStyleWrite(Name, Format("0000{1:02X}", Index))
	_UiStyleWrite("UI_BG_HEX", "242424")
	_UiStyleWrite("UI_FONT_SIZE_MAIN", 10), _UiStyleWrite("UI_FONT_SIZE_HINT", 11), _UiStyleWrite("UI_FONT_SIZE_INFO", 12)
	Snapshot := _UiStyleSnapshot()
	AssertEqual(19, Snapshot.Count, "every adjusted value is kept")
	_UiStyleBase := 0, _UiStyleAppliedKey := ""
	AssertThrows(() => UiStyle_ApplySystemAccessibility(_TSVL_State(false, 100)), "the style is loaded first")
	_UiStyleBase := Snapshot
	AssertTrue(UiStyle_ApplySystemAccessibility(_TSVL_State(true, 150)) == true)
	for Name in Names
		AssertEqual("F0F1F2", _TSVL_Global(Name), Name)
	AssertEqual("101112", _TSVL_Global("UI_BG_HEX"))
	AssertEqual("15,17,18", _TSVL_Global("UI_FONT_SIZE_MAIN") . "," . _TSVL_Global("UI_FONT_SIZE_HINT") . ","
		. _TSVL_Global("UI_FONT_SIZE_INFO"))
	AssertTrue(_TSVL_Global("UI_HIGH_CONTRAST") == true && _UiStyleRead("UI_HIGH_CONTRAST") == true)
	AssertTrue(UiStyle_ApplySystemAccessibility(_TSVL_State(true, 150)) == false, "the same settings change nothing")
	for State in [_TSVL_State(true, 150, "101113"), _TSVL_State(true, 150, "101113", "F0F1F3"),
			_TSVL_State(true, 151, "101113", "F0F1F3"), _TSVL_State(false, 151, "101113", "F0F1F3")]
		AssertTrue(UiStyle_ApplySystemAccessibility(State), "each setting counts")
	UiStyle_ApplySystemAccessibility(_TSVL_State(false, 100))
	for Index, Name in Names {
		AssertEqual(Format("0000{1:02X}", Index), _TSVL_Global(Name), Name . " comes back")
		AssertEqual(Format("0000{1:02X}", Index), _UiStyleRead(Name))
	}
	AssertEqual("242424", _UiStyleRead("UI_BG_HEX"))
	AssertEqual("10,11,12", _UiStyleRead("UI_FONT_SIZE_MAIN") . "," . _UiStyleRead("UI_FONT_SIZE_HINT") . ","
		. _UiStyleRead("UI_FONT_SIZE_INFO"), "each size starts again from its own")
	AssertFalse(_UiStyleRead("UI_HIGH_CONTRAST"))
	for Call in [_UiStyleRead.Bind("UI_PAD_X"), _UiStyleWrite.Bind("UI_PAD_X", 1)] {
		Told := ""
		try Call()
		catch ValueError as Err
			Told := Err.Extra
		AssertEqual("UI_PAD_X", Told, "a value the system never adjusts is refused by name")
	}
}
Test("tooltip style: the contrast theme and the text size apply and leave (tooltip-style-values)",
	(*) => _TSVL_Restoring(_TSVL_SystemChanges))

; Sends one broadcast and tells whether the style was read again afterwards.
_TSVL_ReadAgainAfter(Window, Message) {
	global _UiStyleBase, _UiStyleAppliedKey
	_UiStyleBase := _UiStyleSnapshot(), _UiStyleAppliedKey := "stale"
	SendMessage(Message, 0, 0, , Window.Hwnd)
	TestTimersDue(40)
	return _UiStyleAppliedKey != "stale"
}

_TSVL_WatchesTheSystem() {
	global _UiStyleBase, _TOOLTIP_PADDING_X, UI_PAD_X
	Window := Gui()
	try {
		_TOOLTIP_PADDING_X := -1
		UiStyle_WatchSystemAccessibility()
		try {
			AssertTrue(_TSVL_ReadAgainAfter(Window, 0x1A), "a settings broadcast")
			AssertEqual(UI_PAD_X, _TOOLTIP_PADDING_X, "the tooltip follows a changed style")
			AssertTrue(_TSVL_ReadAgainAfter(Window, 0x15), "a colour broadcast")
			AssertFalse(_TSVL_ReadAgainAfter(Window, 0x1B), "no other message")
		} finally UiStyle_StopWatchingSystemAccessibility()
		AssertFalse(_TSVL_ReadAgainAfter(Window, 0x1A), "nothing is read after the stop")
		AssertFalse(_TSVL_ReadAgainAfter(Window, 0x15))
	} finally Window.Destroy()
	_UiStyleBase := 0
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try _UiStyleRefreshFromSystem()
	finally LoggerClearTestSink()
	AssertContains(ArrayJoin(Lines, "`n"), "The system accessibility settings could not be applied: ")
}
Test("tooltip style: it follows the system between start and stop (tooltip-style-values)",
	(*) => _TSVL_Restoring(_TSVL_WatchesTheSystem))

_TSVL_ButtonRow() {
	Window := Gui()
	try {
		Short := Window.Add("Button", "x10 y10 w30", "a"), Long := Window.Add("Button", "x200 y10 w140", "b")
		Widths(Buttons*) {
			Text := ""
			for Button in Buttons {
				Button.GetPos(&X, &Y, &W)
				Text .= X . ":" . W . " "
			}
			return Text
		}
		AssertEqual(0, Gui_HarmoniseButtonWidths([]))
		AssertEqual(90, Gui_HarmoniseButtonWidths([Short]), "a short label keeps the usual width")
		AssertEqual("10:90 200:140 ", Widths(Short, Long))
		AssertEqual(140, Gui_HarmoniseButtonWidths([Short, Long]), "the widest label decides")
		AssertEqual("10:140 200:140 ", Widths(Short, Long), "each button keeps its place")
		AssertEqual(180, Gui_HarmoniseButtonWidths([Short, Long], 180))
		AssertEqual("10:180 200:180 ", Widths(Short, Long))
	} finally Window.Destroy()
}
Test("window helpers: a row of buttons shares its widest width (tooltip-style-values)", _TSVL_ButtonRow)

_TSVL_NeverOnTop() {
	for Options in ["+AlwaysOnTop", "-Caption AlwaysOnTop", "+E0x8", "E8", "+Resize +E0x88", "+E0x80 +E0x8", "+e0X0C"] {
		Told := ""
		try Gui_Create(Options, "Name").Destroy()
		catch ValueError as Err
			Told := Err.Extra
		AssertEqual(Options, Told, "a window kept on top is refused")
	}
	for Options in ["", "+Resize", "+E0x80", "E16"] {
		Window := Gui_Create(Options, "Name")
		try {
			AssertEqual(WindowTitle("Name"), Window.Title)
			AssertEqual(0, WinGetExStyle(Window.Hwnd) & 0x8)
		} finally Window.Destroy()
	}
}
Test("window helpers: no window is created on top (tooltip-style-values)", _TSVL_NeverOnTop)

_TSVL_ExitDestroysWindows() {
	First := Gui(), Second := Gui()
	Owned := Gui("+Owner" . First.Hwnd)
	Handles := [First.Hwnd, Owned.Hwnd, Second.Hwnd]
	AssertEqual(2, Gui_DestroyAll(() => Handles), "an owned window goes with its owner")
	for Hwnd in Handles
		AssertFalse(DllCall("IsWindow", "Ptr", Hwnd, "Int"))
	Hidden := Gui()
	Before := A_DetectHiddenWindows
	Found := false
	for Hwnd in _Gui_ListOwn()
		Found := Found || Hwnd == Hidden.Hwnd
	Hidden.Destroy()
	AssertTrue(Found, "a window never shown is listed")
	AssertEqual(Before, A_DetectHiddenWindows)
}
Test("window helpers: an exit destroys the windows left, hidden ones too (tooltip-style-values)", _TSVL_ExitDestroysWindows)
