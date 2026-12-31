; tests/fixtures/metrics/widget/category_color_body.ahk

; ==============================================================================
; MODULE: Widget Category Colour Child
; DESCRIPTION:
; The colour a category gives the widget when its owner has none to say: which
; lines of its file count, what is remembered, and what is written in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/ui/wpm/category_color.ahk

global _SharedDir := "", GLOBAL_DEFAULT_COLOR := "0000FF"
global TOML := A_Temp . "\ergopti_category_child_" . DllCall("GetCurrentProcessId") . ".toml"

HotstringsBundledTomlPath(Name) => TOML
HotstringCategoryLogName(Name) => "name " . Name
HotstringsResolve(Category, Section) => Called("resolve", Category, Section)

Written(Text) {
	if FileExist(TOML)
		FileDelete(TOML)
	FileAppend(Text, TOML, "UTF-8-RAW")
}

; A category asked for the first time.
Fresh() {
	static Serial := 0
	return "c" . ++Serial
}

Case_Owner() {
	Written('[_meta]`ncolor = "FF0001"`n')
	Name := Fresh()
	for Answer in [{Color: "AA0001"}, {Color: "AA0002"}] {
		Child.answers["resolve"] := Answer
		Same(Answer.Color, _WPMWidget_ReadTomlColor(Name))
		Same("resolve " . Name . " ", Calls(), "the whole category is asked for, not one of its sections")
	}
	for Answer in ["", 0, {}, {Color: ""}] {
		Child.answers["resolve"] := Answer
		Same("FF0001", _WPMWidget_ReadTomlColor(Fresh()), "an owner that has no colour, case " . A_Index)
	}
	Calls()
	Child.answers["resolve"] := {Color: "AA0003"}
	Same("FF0001", _WPMWidget_ReadTomlColor(""), "no category has no owner to ask")
	Same("", Calls())
}

Case_File() {
	Child.answers["resolve"] := ""
	for Text, Expected in Map('[_meta]`n# color = "111111"`n`n  color = "222222"  # note`n', "222222",
		'color = "111111"`n[other]`ncolor = "222222"`n', "", '[_meta]`n[other]`ncolor = "111111"`n[_meta]`ncolor="333333"`r`n', "333333",
		'[_meta]`n[[entry]]`n[_meta]`ncolor = "111111"`n', "", '[_meta]`ncolor = "0000FF"`n', "",
		'[_meta]`nname = "é"`ncolor = "444444"`n', "444444") {
		Written(Text)
		Same(Expected, _WPMWidget_ReadTomlColor(Fresh()), Text)
	}
}

Case_Lines() {
	Child.answers["resolve"] := ""
	Said(Line) => "debug WPMWidget ReadTomlColor: " . Line
	Name := Fresh(), Logs()
	Written('[_meta]`ncolor = "555555"`n')
	loop 2
		_WPMWidget_ReadTomlColor(Name)
	Same(Said("'name " . Name . "' → raw='555555' default='0000FF'"), Logs(), "the file is read once")
	Name := Fresh(), Written("[_meta]`n")
	loop 2
		Same("", _WPMWidget_ReadTomlColor(Name))
	Same(Said("no color key found for 'name " . Name . "'"), Logs(), "nor is one without a color read again")
	FileDelete(TOML), Name := Fresh()
	_WPMWidget_ReadTomlColor(Name)
	Same(Said("file not found for 'name " . Name . "': " . TOML), Logs())
}

OnExit((*) => (FileExist(TOML) ? FileDelete(TOML) : 0, 0))
Child_RunCases(() => 0, Case_Owner, Case_File, Case_Lines)
