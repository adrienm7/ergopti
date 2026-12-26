; tests/fixtures/core/ui/style_loading_body.ahk

; ==============================================================================
; MODULE: Tooltip Style Before And After Its File
; DESCRIPTION:
; Tells the tooltip constants before their file is read, then reads a file whose
; every key has a value of its own, and one that lacks what the tooltip needs.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

; The keys in the order they are asked: a colour is « #232323 » for the 35th, a number is 35.
class StyleFile {
	static Rank := 0, Lacks := "", Gives := Map()
	static Get(Section, Key) {
		this.Rank += 1, Story.Say(Section . "." . Key)
		if Key == this.Lacks
			return "_"
		Level := Format("{:02X}", this.Rank + 16)
		return this.Gives.Get(Key, RegExMatch(Key, "_hex$") ? "#" . Level . Level . Level : InStr(Key, "white") || InStr(Key, "alpha") ? this.Rank / 100 : this.Rank)
	}
}
IniCacheGet(Cache, Section, Key) => StyleFile.Get(Section, Key)
ParseTomlFile(Path) => (Story.Say("file(" . Path . ")"), StyleFile.Lacks == "file" ? Map() : Map(1, 1))
LoggerDone(Owner, Text, Values*) => Story.Say("done<" . Format(Text, Values*) . ">")
Ui_MsgBox(Text, Title, Options) => Story.Say("box(" . Text . "," . Title . "," . Options . ")")
WindowTitle(Name) => "title " . Name
ExitApp(Code := 0) {
	Story.Say("exit")
	throw Error("the program ended")
}
global A11ySystem_State := () => Story.Ask("state", Accessible), Tooltip_UpdateStyles := () => Story.Say("tooltip"), Tooltip_LlmUiSyncFromShared := () => Story.Say("predictions")
OnMessage(Message, Fn, Count := 1) => Story.Say("message(" . Format("{:X}", Message) . "," . Fn.Name . "," . Count . ")")
SetTimer(Fn, Delay) => (Story.Say("timer(" . Fn.Name . "," . Delay . ")"), Fn())
#Include ..\..\..\..\core\ui\engine\style.ahk

Accessible := {HighContrast: false, TextScalePercent: 100, InfoBkHex: "B0B0B0", InfoTextHex: "A0A0A0"}, _SharedDir := "SHARED"
Names := "FONT_NAME FONT_SIZE_MAIN FONT_SIZE_HINT FONT_SIZE_INFO PAD_X PAD_Y LABEL_GAP GLYPH_BADGE_PAD_X GLYPH_BADGE_PAD_Y GLYPH_BADGE_GAP LLM_MAX_CONTENT_WIDTH LINE_SPACING HINT_SPACING CORNER_RADIUS BG_HEX SEP_COLOR_HEX DIM_COLOR_HEX BORDER_COLOR_HEX "
	. "BORDER_ALPHA BORDER_THICKNESS LABEL_COLOR_HEX GLYPH_BADGE_HEX HINT_COLOR_HEX INFO_COLOR_HEX LOADING_TEXT_HEX TEXT_HEX HIGH_CONTRAST TINT_LIGHTNESS TINT_SATURATION OFFSET_BELOW OFFSET_RIGHT WINDOW_OFFSET_Y SCREEN_MARGIN MAX_CARET_HEIGHT_PX "
	. "WINDOW_BOTTOM_INSET_PX LLM_CORR_SEL_HEX LLM_NW_SEL_HEX LLM_UNSEL_GRAY_HEX LLM_LOADING_HEX LLM_CURSOR_HEX LLM_CMD_DIM_HEX AI_LOADING_HEX LLM_ACTIVE_PREFIX LLM_SLOT_PLACEHOLDER LLM_INACTIVE_ALIGN_CHAR LLM_FOOTER_SPACE_DIV LLM_FOOTER_COMBINED_SEP "
	. "LLM_SHORTCUT_ORDER LLM_SHORTCUT_JOINER LLM_HINT_ACCEPT_KEY LLM_HINT_NAV_LEFT_KEYS LLM_HINT_NAV_RIGHT_KEYS LLM_HINT_ARROW_LEFT LLM_HINT_ARROW_RIGHT LLM_HINT_ARROW_SEP_LEFT LLM_HINT_ARROW_SEP_RIGHT HOTSTRING_TIMEOUT_SEC LLM_TIMEOUT_SEC "
	. "TIMEOUT_DECREMENT_SEC TIMEOUT_FLOOR_SEC TOOLTIP_SAFETY_SEC BTN_MIN_W"
Values() {
	Text := ""
	for Name in StrSplit(Names, " ")
		Text .= (A_Index == 1 ? "" : " ") . Name . "=" . UI_%Name%
	return Text
}
Load(Lacks := "", Gives := 0) {
	StyleFile.Rank := 0, StyleFile.Lacks := Lacks, StyleFile.Gives := Gives is Map ? Gives : Map(), UiStyle_LoadSharedConst()
	return Values()
}
Story.One("before", Values), FileAppend("base before: " . _UiStyleBase . "<" . _UiStyleAppliedKey . ">`n", A_Args[1], "UTF-8-RAW")
Story.One("system before the file", () => UiStyle_ApplySystemAccessibility(Accessible))
Story.One("loaded", Load), Story.One("the same system again", () => UiStyle_ApplySystemAccessibility(Accessible))
Accessible.HighContrast := true, Accessible.TextScalePercent := 150
Story.One("a contrast theme", () => (_UiStyleOnSystemChange(), Values())), Story.One("the theme again", () => (_UiStyleOnSystemChange(), "seen")), Story.One("the system unread", () => (_UiStyleOnSystemChange(), "seen"), Map("state1", Error("no state")))
Story.One("watch", () => (UiStyle_WatchSystemAccessibility(), "watched")), Story.One("watch no more", () => (UiStyle_StopWatchingSystemAccessibility(), "left"))
Story.One("no file", () => Load("file")), Story.One("no first key", () => Load("font_main_ahk")), Story.One("no colour", () => Load("bg_hex"), , "colors"), Story.One("a short colour", () => Load(, Map("bg_hex", "12345")), , "colors"), Story.One("a bare colour", () => (Load(, Map("bg_hex", "123456")), UI_BG_HEX . " " . UI_SEP_COLOR_HEX), , "timer")
Story.One("an unknown name read", () => _UiStyleRead("UI_X")), Story.One("an unknown name written", () => _UiStyleWrite("UI_X", 1))
for Options in ["+AlwaysOnTop", "+E8", "+E0x20 +E0x88", "E0x8", "-E8", "x"] {
	try Answer := Gui_Create(Options, "x").Title
	catch as Err
		Answer := Err.Message . " at " . Err.What . " [" . Err.Extra . "]"
	FileAppend("window " . Options . ": " . Answer . "`n", A_Args[1], "UTF-8-RAW")
}
class Button {
	__New(W) => this.W := W
	GetPos(&X?, &Y?, &W?, &H?) => W := this.W
	Move(X?, Y?, W?) => Story.Say("move(" . (IsSet(X) ? X : "") . "," . (IsSet(Y) ? Y : "") . "," . W . ")")
}
Story.One("buttons", () => Gui_HarmoniseButtonWidths([Button(95), Button(120), Button(100)])), Story.One("short buttons", () => Gui_HarmoniseButtonWidths([Button(10)])), Story.One("buttons with a floor", () => Gui_HarmoniseButtonWidths([Button(10)], 30)), Story.One("no button", () => Gui_HarmoniseButtonWidths([]))

; Where neither the system's settings nor the tooltips are loaded.
Alone() {
	global A11ySystem_State := unset, Tooltip_UpdateStyles := unset, Tooltip_LlmUiSyncFromShared := unset
	Load()
	return "loaded"
}
Story.One("loaded alone", Alone, , "done")
