; tests/unit/metrics/ui/test_widget_canon_load.ahk

; ==============================================================================
; MODULE: Widget Canon Load Tests
; DESCRIPTION:
; Every value of the shared widget file reaches the constant that uses it, and one
; missing key keeps the widget off and is named. Each case reads a file of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk





; =============================
; =============================
; ======= 1/ The values =======
; =============================
; =============================

; "constant section key": a number unless the constant is in _KLCL_TEXTS.
global _KLCL_ROWS := "
(
W compact width
H compact height
H_NUMBER compact height_number
H_GAP compact height_gap
H_UNIT compact height_unit
NUMBER_FONT_SIZE compact number_font_size
UNIT_FONT_SIZE compact unit_font_size
UNIT_DARKEN compact unit_strip_darken_factor
CORNER_R compact corner_radius
EDGE_MARGIN compact edge_margin
GRAPH_W graph width
GRAPH_H graph height
GRAPH_CORNER_R graph corner_radius
GRAPH_PAD graph padding
GRAPH_HISTORY graph history_samples
GRAPH_SCALE_MAX graph scale_max
GRAPH_LABEL_PX graph text_size
GRAPH_BG graph background
GRAPH_BG_ALPHA graph background_alpha
GRAPH_BORDER graph border
GRAPH_BORDER_ALPHA graph border_alpha
GRAPH_BORDER_W graph border_width
GRAPH_LINE_W graph line_width
GRAPH_LINE_ALPHA graph line_alpha
GRAPH_FILL_ALPHA graph fill_alpha
GRAPH_TEXT graph text_color
COLOR_BG_MANUAL colors bg_manual
COLOR_BG_AI colors bg_ai
COLOR_BG_IDLE colors bg_idle
COLOR_TXT_ACTIVE colors text_active
COLOR_TXT_IDLE colors text_idle
COLOR_FALLBACK colors fallback_accent
STORE_PAIR position storage_pair
STORE_SCALE position storage_scale
EDIT_MIN_SCALE edit min_scale
EDIT_MAX_SCALE edit max_scale
EDIT_SCALE_STEP edit scale_step
EDIT_BAR_H edit bar_height
EDIT_BAR_MIN_W edit bar_min_width
EDIT_BAR_FONT edit bar_font_size
SIM_CENTER_WPM edit simulation_center_wpm
SIM_SWING_WPM edit simulation_swing_wpm
SIM_PERIOD_S edit simulation_period_s
ALPHA_ACTIVE transparency alpha_active
ALPHA_IDLE transparency alpha_idle
MENUBAR_ALPHA menubar background_alpha
MENUBAR_TEXT menubar text_color
MENUBAR_NEUTRAL_BG menubar neutral_background
ICON_FONT_RATIO menubar icon_font_ratio
ICON_INSET_RATIO menubar icon_inset_ratio
ICON_RADIUS_RATIO menubar icon_radius_ratio
ICON_MIN_WIDTH_SCALE menubar icon_min_width_scale
ICON_DIGIT_GAP_RATIO menubar icon_digit_gap_ratio
)"
global _KLCL_TEXTS := " GRAPH_BG GRAPH_BORDER GRAPH_TEXT COLOR_BG_MANUAL COLOR_BG_AI COLOR_BG_IDLE COLOR_TXT_ACTIVE COLOR_TXT_IDLE"
	. " COLOR_FALLBACK STORE_PAIR STORE_SCALE MENUBAR_TEXT MENUBAR_NEUTRAL_BG "
global _KLCL_FRACTIONS := " UNIT_DARKEN GRAPH_BG_ALPHA GRAPH_BORDER_ALPHA GRAPH_LINE_ALPHA GRAPH_FILL_ALPHA EDIT_MIN_SCALE EDIT_MAX_SCALE"
	. " EDIT_SCALE_STEP SIM_CENTER_WPM SIM_SWING_WPM SIM_PERIOD_S MENUBAR_ALPHA ICON_FONT_RATIO ICON_INSET_RATIO ICON_RADIUS_RATIO"
	. " ICON_MIN_WIDTH_SCALE ICON_DIGIT_GAP_RATIO "

; The value row Index holds in the file of a test: no two rows share one.
_KLCL_Value(Name, Index) {
	if InStr(_KLCL_TEXTS, " " . Name . " ")
		return Format("text{:02}", Index)
	return 100 + Index + (InStr(_KLCL_FRACTIONS, " " . Name . " ") ? 0.5 : 0)
}

; Writes the shared files of a test, without the key Omitted ("section key"), and
; loads them. Neutral is the body of [neutral_sources].
; @returns {Integer} What WPMWidget_LoadSharedConst answered.
_KLCL_Load(Home, Omitted := "", Neutral := "manual = true`nrolls = false") {
	global _SharedDir
	static Sequence := 0
	Sequence += 1
	Real := _SharedDir, Shared := Home.Root . "\shared" . Sequence
	DirCreate(Shared . "\metrics\data\wpm_widget"), DirCreate(Shared . "\layouts\data\keycodes")
	FileCopy(Real . "\layouts\data\keycodes\physical_keys.json", Shared . "\layouts\data\keycodes\physical_keys.json")
	Sections := Map()
	loop parse _KLCL_ROWS, "`n", "`r" {
		Row := StrSplit(A_LoopField, " "), Value := _KLCL_Value(Row[1], A_Index)
		if Omitted == Row[2] . " " . Row[3]
			continue
		; Half of the texts carry the « # » of a color, which the constants drop
		Sections[Row[2]] := Sections.Get(Row[2], "") . Row[3] . " = "
			. (Value is Number ? Value : '"' . (Mod(A_Index, 2) && Row[2] != "position" ? "#" : "") . Value . '"') . "`n"
	}
	Text := ""
	for Section, Lines in Sections
		Text .= "[" . Section . "]`n" . Lines
	Text .= "[neutral_sources]`n" . Neutral . "`n"
	if Omitted != "typing_burst"
		Text .= '[typing_burst]`nending_groups = ["function"]`nmodifier_codes = ["ControlLeft"]`nneutral_codes = ["Tab"]`n'
			. 'level_codes = ["ShiftLeft"]`n'
	FileAppend(Text, Shared . "\metrics\data\wpm_widget\constants.toml", "UTF-8-RAW")
	try {
		_SharedDir := Shared
		return WPMWidget_LoadSharedConst()
	} finally _SharedDir := Real
}

_KLCL_Values(Home) {
	AssertEqual(true, _KLCL_Load(Home))
	loop parse _KLCL_ROWS, "`n", "`r" {
		Name := StrSplit(A_LoopField, " ")[1]
		AssertEqual(_KLCL_Value(Name, A_Index), WPMWidgetConst.%Name%, Name)
	}
	AssertEqual(WPMWidgetConst.GRAPH_BG . " " . WPMWidgetConst.COLOR_BG_MANUAL . " " . WPMWidgetConst.COLOR_TXT_ACTIVE,
		WPMWidgetConst.EDIT_BAR_BG . " " . WPMWidgetConst.EDIT_BUTTON_BG . " " . WPMWidgetConst.EDIT_TEXT, "the edit bar has no color of its own")
	AssertEqual("1 1", WPMWidgetConst.NEUTRAL.Count . " " . WPMWidgetConst.NEUTRAL.Has("manual"))
	AssertEqual("modifier", WPMWidget_BurstRole(WPMWidgetConst.BURST, 0x1D))
	for Name, Key in Map("IDLE_HIDE_MS", "ui wpm_widget_idle_hide_ms", "COLOR_HOLD_MS", "ui wpm_color_hold_ms", "TICK_MS",
		"ui wpm_widget_update_ms", "MENUBAR_TICK_MS", "ui wpm_menubar_update_ms", "WINDOW_MS", "keystats wpm_window_ms",
		"WPM_MIN_DURATION_MS", "keystats wpm_min_duration_ms", "IDLE_RESET_MS", "keystats wpm_idle_reset_ms")
		AssertEqual(TimingsGet(StrSplit(Key, " ")*), WPMWidgetConst.%Name%, Name)
	AssertEqual(1, JournalHome_Logged(Home, "[DONE] [WPMWidget] Shared constants loaded (W=101 H=102 graph=111x112 tick="
		. WPMWidgetConst.TICK_MS . "ms)."))
}
Test("Widget canon: every shared value reaches its constant (widget-canon-load)", WidgetHome_Run.Bind(_KLCL_Values))





; ==================================
; ==================================
; ======= 2/ What is missing =======
; ==================================
; ==================================

_KLCL_Missing(Home) {
	global _SharedDir
	loop parse _KLCL_ROWS, "`n", "`r" {
		Row := StrSplit(A_LoopField, " ")
		JournalHome_ForgetLines(Home)
		AssertEqual(false, _KLCL_Load(Home, Row[2] . " " . Row[3]), A_LoopField)
		AssertTrue(InStr(Home.Lines[Home.Lines.Length], "[ERROR] [WPMWidget] The WPM canon is missing [" . Row[2] . "] " . Row[3]) > 0,
			Home.Lines[Home.Lines.Length])
	}
	JournalHome_ForgetLines(Home)
	AssertEqual(false, _KLCL_Load(Home, "typing_burst", "rolls = false"))
	AssertEqual(1, JournalHome_Logged(Home, "is missing [neutral_sources], [typing_burst] ([typing_burst] is missing) — the widget stays off."))
	Real := _SharedDir
	try {
		_SharedDir := Home.Root . "\nowhere"
		AssertEqual(false, WPMWidget_LoadSharedConst())
	} finally _SharedDir := Real
	AssertEqual(1, JournalHome_Logged(Home, "wpm_widget/constants.toml not found — the widget stays off."))
}
Test("Widget canon: one missing key keeps the widget off and is named (widget-canon-load)",
	WidgetHome_Run.Bind(_KLCL_Missing))

_KLCL_Need() {
	Missing := []
	Cache := Map("s", Map("zero", 0, "text", "a", "blank", "", "none", "_"))
	AssertEqual("0a", _WPMWidget_Need(Cache, "s", "zero", Missing) . _WPMWidget_Need(Cache, "s", "text", Missing))
	AssertEqual(0, Missing.Length, "zero is a value")
	for Key in ["blank", "none", "absent"]
		AssertEqual(0, _WPMWidget_Need(Cache, "s", Key, Missing))
	AssertEqual("[s] blank|[s] none|[s] absent", Missing[1] . "|" . Missing[2] . "|" . Missing[3])
	Missing := []
	AssertEqual(TimingsGet("ui", "wpm_widget_update_ms"), _WPMWidget_NeedTiming("ui", "wpm_widget_update_ms", Missing))
	AssertEqual(0, Missing.Length)
	AssertEqual(0, _WPMWidget_NeedTiming("ui", "no_such_timing", Missing))
	AssertTrue(InStr(Missing[1], "timings [ui] no_such_timing (") == 1)
}
Test("Widget canon: a missing value is recorded, not guessed (widget-canon-load)", _KLCL_Need)
