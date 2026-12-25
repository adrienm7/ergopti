; tests/unit/hotstrings/engine/personal/saving/test_section_settings.ahk

; ==============================================================================
; MODULE: A Section's Name And Its Settings
; DESCRIPTION:
; The delay, the color and the rank of a section count wherever its file has
; them. The reader stopped at the first hotstring, and the editor writes the
; settings after them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Together =======
; ===========================
; ===========================

; The settings of a file count wherever they are written.
_PSS_AnyPlace() {
	Settings := '[_meta]`npriority = 7`n[_meta.sections.a]`ndelay = 0.5`ncolor = "#123456"`n[other]`npriority = 9`n', Rows := "[[a]]`n" . _PSV_Line("x") . "`n[[b]]`npriority = 3`n"
	for Text in [Settings . Rows, Rows . Settings, "[[c]]`n" . Settings . Rows, StrReplace(Rows . Settings, "`n", "`r`n")] {
		Read(Path, Logged) {
			_ParseTomlGroupConfig_InvalidatePath(Path)
			return ParseTomlGroupConfig("__personal__", Path)
		}
		Config := _PRS_WithFile(Text, Read)
		AssertEqual("7 0.5 #123456 1", Config.Priority . " " . Config.Sections["a"].Delay . " " . Config.Sections["a"].Color . " " . Config.Sections.Count, "place " . A_Index)
	}
}
Test("section settings: they count before and after the hotstrings (section-name-and-settings)", _PSS_AnyPlace)
