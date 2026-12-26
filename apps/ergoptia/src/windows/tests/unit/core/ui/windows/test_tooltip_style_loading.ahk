; tests/unit/core/ui/windows/test_tooltip_style_loading.ahk

; ==============================================================================
; MODULE: Tooltip Style Before And After Its File
; DESCRIPTION:
; The tooltip constants before their file is read, after it, and once Windows asks
; for a contrast theme or larger text (style_loading_body.ahk). Each key of the
; file has a value of its own, its rank, so a line says which key feeds what.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class StyleLoadingPiece {
	static Fatal := " box(dialog.fatal_error.toml_key_missing"
	static End := "\ndialog.fatal_error.cannot_start,,16) exit"
	static Refused := "Gui_Create: a window is focused, never kept on top at Gui_Create "
}

; The constants, one by one.
_StyleLoading_Constants() {
	return ["before", "FONT_NAME= FONT_SIZE_MAIN=0 FONT_SIZE_HINT=0 FONT_SIZE_INFO=0 PAD_X=0 PAD_Y=0 LABEL_GAP=0 GLYPH_BADGE_PAD_X=0 GLYPH_BADGE_PAD_Y=0 GLYPH_BADGE_GAP=0 LLM_MAX_CONTENT_WIDTH=0 LINE_SPACING=0 HINT_SPACING=0 CORNER_RADIUS=0 BG_HEX= SEP_COLOR_HEX= DIM_COLOR_HEX= BORDER_COLOR_HEX=FFFFFF BORDER_ALPHA=0.25 BORDER_THICKNESS=1 LABEL_COLOR_HEX= GLYPH_BADGE_HEX= HINT_COLOR_HEX= INFO_COLOR_HEX= LOADING_TEXT_HEX= TEXT_HEX= HIGH_CONTRAST=0 TINT_LIGHTNESS=0 TINT_SATURATION=0 OFFSET_BELOW=0 OFFSET_RIGHT=0 WINDOW_OFFSET_Y=0 SCREEN_MARGIN=0 MAX_CARET_HEIGHT_PX=0 WINDOW_BOTTOM_INSET_PX=0 LLM_CORR_SEL_HEX= LLM_NW_SEL_HEX= LLM_UNSEL_GRAY_HEX= LLM_LOADING_HEX= LLM_CURSOR_HEX= LLM_CMD_DIM_HEX= AI_LOADING_HEX= LLM_ACTIVE_PREFIX= LLM_SLOT_PLACEHOLDER= LLM_INACTIVE_ALIGN_CHAR= LLM_FOOTER_SPACE_DIV= LLM_FOOTER_COMBINED_SEP= LLM_SHORTCUT_ORDER= LLM_SHORTCUT_JOINER= LLM_HINT_ACCEPT_KEY= LLM_HINT_NAV_LEFT_KEYS= LLM_HINT_NAV_RIGHT_KEYS= LLM_HINT_ARROW_LEFT= LLM_HINT_ARROW_RIGHT= LLM_HINT_ARROW_SEP_LEFT= LLM_HINT_ARROW_SEP_RIGHT= HOTSTRING_TIMEOUT_SEC=0 LLM_TIMEOUT_SEC=0 TIMEOUT_DECREMENT_SEC=0 TIMEOUT_FLOOR_SEC=0 TOOLTIP_SAFETY_SEC=0 BTN_MIN_W=90 |",
		"base before", "0<>",
		"system before the file", "raised Error UiStyle_ApplySystemAccessibility needs UiStyle_LoadSharedConst first |",
		"loaded", "FONT_NAME=1 FONT_SIZE_MAIN=2 FONT_SIZE_HINT=3 FONT_SIZE_INFO=4 PAD_X=5 PAD_Y=6 LABEL_GAP=7 GLYPH_BADGE_PAD_X=8 GLYPH_BADGE_PAD_Y=9 GLYPH_BADGE_GAP=10 LLM_MAX_CONTENT_WIDTH=11 LINE_SPACING=12 HINT_SPACING=13 CORNER_RADIUS=28 BG_HEX=1F1F1F SEP_COLOR_HEX=555555 DIM_COLOR_HEX=252525 BORDER_COLOR_HEX=FFFFFF BORDER_ALPHA=0.23000000000000001 BORDER_THICKNESS=1 LABEL_COLOR_HEX=212121 GLYPH_BADGE_HEX=2E2E2E HINT_COLOR_HEX=232323 INFO_COLOR_HEX=242424 LOADING_TEXT_HEX=262626 TEXT_HEX=292929 HIGH_CONTRAST=0 TINT_LIGHTNESS=25.0 TINT_SATURATION=26.0 OFFSET_BELOW=27 OFFSET_RIGHT=28 WINDOW_OFFSET_Y=29 SCREEN_MARGIN=30 MAX_CARET_HEIGHT_PX=31 WINDOW_BOTTOM_INSET_PX=32 LLM_CORR_SEL_HEX=363636 LLM_NW_SEL_HEX=373737 LLM_UNSEL_GRAY_HEX=383838 LLM_LOADING_HEX=393939 LLM_CURSOR_HEX=3A3A3A LLM_CMD_DIM_HEX=3B3B3B AI_LOADING_HEX=3C3C3C LLM_ACTIVE_PREFIX=45 LLM_SLOT_PLACEHOLDER=46 LLM_INACTIVE_ALIGN_CHAR=47 LLM_FOOTER_SPACE_DIV=48 LLM_FOOTER_COMBINED_SEP=49 LLM_SHORTCUT_ORDER=50 LLM_SHORTCUT_JOINER=51 LLM_HINT_ACCEPT_KEY=52 LLM_HINT_NAV_LEFT_KEYS=53 LLM_HINT_NAV_RIGHT_KEYS=54 LLM_HINT_ARROW_LEFT=55 LLM_HINT_ARROW_RIGHT=56 LLM_HINT_ARROW_SEP_LEFT=57 LLM_HINT_ARROW_SEP_RIGHT=58 HOTSTRING_TIMEOUT_SEC=33.0 LLM_TIMEOUT_SEC=34.0 TIMEOUT_DECREMENT_SEC=35.0 TIMEOUT_FLOOR_SEC=36.0 TOOLTIP_SAFETY_SEC=37.0 BTN_MIN_W=90 | file(SHARED\core\ui\data\tooltip\constants.toml) typography.font_main_ahk typography.font_size_main_ahk typography.font_size_hint_ahk typography.font_size_info_ahk layout.pad_x layout.pad_y layout.label_gap layout.glyph_badge_pad_x layout.glyph_badge_pad_y layout.glyph_badge_gap layout.llm_max_content_width layout.line_spacing layout.hint_spacing layout.corner_radius colors.bg_hex colors.text_white colors.label_hex colors.glyph_badge_white colors.hint_hex colors.info_hex colors.dim_hex colors.loading_text_hex colors.border_alpha_ahk colors.sep_alpha_ahk tint.lightness tint.saturation positioning.caret_offset_y positioning.caret_offset_x positioning.window_offset_y layout.screen_margin positioning.max_caret_height positioning.window_bottom_inset_ahk timing.hotstring_timeout_sec timing.llm_timeout_sec timing.timeout_decrement_sec timing.timeout_floor_sec timing.safety_timeout_sec llm_colors.corr_sel_hex llm_colors.nw_sel_hex llm_colors.unsel_gray_hex llm_colors.loading_hex llm_colors.cursor_hex llm_colors.cmd_dim_hex accent_colors.ai_loading_hex llm_ui.active_prefix llm_ui.slot_placeholder llm_ui.inactive_align_char llm_ui.footer_space_divider llm_ui.footer_combined_separator llm_ui.shortcut_modifier_order llm_ui.shortcut_joiner_ahk llm_ui.hint_accept_key llm_ui.hint_nav_left_keys llm_ui.hint_nav_right_keys llm_ui.hint_arrow_left llm_ui.hint_arrow_right llm_ui.hint_arrow_sep_left llm_ui.hint_arrow_sep_right done<Shared tooltip constants loaded (pad_x=5 corner_r=28 bg=1F1F1F tmo=33.0s corr=363636 nw=373737).> state I<Tooltip style follows the system: high contrast off, text 100 %.> tooltip predictions",
		"the same system again", "0 |",
		"a contrast theme", "FONT_NAME=1 FONT_SIZE_MAIN=3 FONT_SIZE_HINT=5 FONT_SIZE_INFO=6 PAD_X=5 PAD_Y=6 LABEL_GAP=7 GLYPH_BADGE_PAD_X=8 GLYPH_BADGE_PAD_Y=9 GLYPH_BADGE_GAP=10 LLM_MAX_CONTENT_WIDTH=11 LINE_SPACING=12 HINT_SPACING=13 CORNER_RADIUS=28 BG_HEX=B0B0B0 SEP_COLOR_HEX=A0A0A0 DIM_COLOR_HEX=A0A0A0 BORDER_COLOR_HEX=A0A0A0 BORDER_ALPHA=0.23000000000000001 BORDER_THICKNESS=1 LABEL_COLOR_HEX=A0A0A0 GLYPH_BADGE_HEX=A0A0A0 HINT_COLOR_HEX=A0A0A0 INFO_COLOR_HEX=A0A0A0 LOADING_TEXT_HEX=A0A0A0 TEXT_HEX=A0A0A0 HIGH_CONTRAST=1 TINT_LIGHTNESS=25.0 TINT_SATURATION=26.0 OFFSET_BELOW=27 OFFSET_RIGHT=28 WINDOW_OFFSET_Y=29 SCREEN_MARGIN=30 MAX_CARET_HEIGHT_PX=31 WINDOW_BOTTOM_INSET_PX=32 LLM_CORR_SEL_HEX=A0A0A0 LLM_NW_SEL_HEX=A0A0A0 LLM_UNSEL_GRAY_HEX=A0A0A0 LLM_LOADING_HEX=A0A0A0 LLM_CURSOR_HEX=A0A0A0 LLM_CMD_DIM_HEX=A0A0A0 AI_LOADING_HEX=3C3C3C LLM_ACTIVE_PREFIX=45 LLM_SLOT_PLACEHOLDER=46 LLM_INACTIVE_ALIGN_CHAR=47 LLM_FOOTER_SPACE_DIV=48 LLM_FOOTER_COMBINED_SEP=49 LLM_SHORTCUT_ORDER=50 LLM_SHORTCUT_JOINER=51 LLM_HINT_ACCEPT_KEY=52 LLM_HINT_NAV_LEFT_KEYS=53 LLM_HINT_NAV_RIGHT_KEYS=54 LLM_HINT_ARROW_LEFT=55 LLM_HINT_ARROW_RIGHT=56 LLM_HINT_ARROW_SEP_LEFT=57 LLM_HINT_ARROW_SEP_RIGHT=58 HOTSTRING_TIMEOUT_SEC=33.0 LLM_TIMEOUT_SEC=34.0 TIMEOUT_DECREMENT_SEC=35.0 TIMEOUT_FLOOR_SEC=36.0 TOOLTIP_SAFETY_SEC=37.0 BTN_MIN_W=90 | timer(_UiStyleRefreshFromSystem,-1) state I<Tooltip style follows the system: high contrast on, text 150 %.> tooltip",
		"the theme again", "seen | timer(_UiStyleRefreshFromSystem,-1) state",
		"the system unread", "seen | timer(_UiStyleRefreshFromSystem,-1) state E<The system accessibility settings could not be applied: no state.>",
		"loaded alone", "loaded | done<Shared tooltip constants loaded (pad_x=5 corner_r=28 bg=1F1F1F tmo=33.0s corr=363636 nw=373737).>"]
}

; What the file may lack, and the windows and buttons that follow the style.
_StyleLoading_Refusals() {
	P := StyleLoadingPiece
	return ["watch", "watched | message(1A,_UiStyleOnSystemChange,1) message(15,_UiStyleOnSystemChange,1) I<Watching the system accessibility settings.>",
		"watch no more", "left | message(1A,_UiStyleOnSystemChange,0) message(15,_UiStyleOnSystemChange,0)",
		"no file", "raised Error the program ended | file(SHARED\core\ui\data\tooltip\constants.toml) E<_shared/core/ui/data/tooltip/constants.toml not found — cannot start.> box(dialog.fatal_error.toml_not_found" . P.End,
		"no first key", "raised Error the program ended | file(SHARED\core\ui\data\tooltip\constants.toml) typography.font_main_ahk E<dialog.fatal_error.toml_key_missing>" . P.Fatal . P.End,
		"no colour", "raised Error the program ended | colors.bg_hex E<dialog.fatal_error.toml_key_missing>" . P.Fatal . P.End,
		"a short colour", "raised Error the program ended | colors.bg_hex E<dialog.fatal_error.toml_key_missing\ninvalid colour: 12345>" . P.Fatal . "\ninvalid colour: 12345" . P.End,
		"a bare colour", "B0B0B0 A0A0A0 |",
		"an unknown name read", "raised ValueError Unknown tooltip style global at _UiStyleRead [UI_X] |",
		"an unknown name written", "raised ValueError Unknown tooltip style global at _UiStyleWrite [UI_X] |",
		"window +AlwaysOnTop", P.Refused . "[+AlwaysOnTop]",
		"window +E8", P.Refused . "[+E8]",
		"window +E0x20 +E0x88", P.Refused . "[+E0x20 +E0x88]",
		"window E0x8", P.Refused . "[E0x8]",
		"window -E8", "title x",
		"window x", "Invalid option. at Gui.Prototype.__New [x]",
		"buttons", "120 | move(,,120) move(,,120) move(,,120)",
		"short buttons", "90 | move(,,90)",
		"buttons with a floor", "30 | move(,,30)",
		"no button", "0 |"]
}

_StyleLoading_All() {
	Expected := _StyleLoading_Constants()
	Expected.Push(_StyleLoading_Refusals()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\style_loading_body.ahk"))
}
Test("tooltip style: every constant comes from its own key, and a missing one ends the boot (tooltip-style-loading)", _StyleLoading_All)
