; tests/unit/hotstrings/ui/test_menu_refused_rows.ahk

; ==============================================================================
; MODULE: Hotstring Menu Refused Rows Tests
; DESCRIPTION:
; What the Hotstrings menu does when a part of it is missing: a declaration of
; the shared menu file, the user's own hotstring file, or the files of a folder.
; The part is left out whole, the log names the one cause, and nothing that
; follows from it is drawn, counted or logged as a second fault.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Declarations =======
; ===============================
; ===============================

; Runs Body with some keys of the shared menu declaration replaced, then puts them back.
_HRF_WithDeclarations(Changes, Body) {
	Root := _MR_GetManifestRoot(), Kept := Map()
	for Key in Changes
		Kept[Key] := Root[Key]
	try {
		for Key, Value in Changes
			Root[Key] := Value
		return Body.Call()
	} finally {
		for Key, Value in Kept
			Root[Key] := Value
	}
}

; How many rows Build gives, then each warning and error it logged.
_HRF_Outcome(Changes, Build) {
	Lines := []
	Log := (Tag, Message, Values*) => Lines.Push(Format(Message, Values*))
	Fakes := [[t, (Key, *) => Key], [LoggerError, Log], [LoggerWarn, Log], [HSE_PreviewSwitchCurrent, (*) => true]]
	Rows := _HRF_WithDeclarations(Changes, () => _HUI_With(Fakes, Build))
	AssertTrue(Rows is Array)
	return Rows.Length . " > " . _HUI_Join(Lines, ";")
}

_HRF_Switches() {
	AssertExact("1 > ", _HRF_Outcome(Map(), _HS_PreviewBubbleRows), "whole, the switches are offered")
	; A menu file damaged in two places: the missing switch settles it, so the
	; damaged list after it is never read, where its row without a name would
	; stop the whole menu.
	for Key in ["preview_magic_control", "preview_colored_control", "preview_glyphs_control", "preview_announcements_control"] {
		Changes := Map(Key, [], "preview_presence_controls", [Map()])
		try Outcome := _HRF_Outcome(Changes, _HS_PreviewBubbleRows)
		catch as Raised
			Outcome := "raised " . Type(Raised)
		AssertExact("0 > ", Outcome, "without " . Key)
	}
}
Test("hotstring menu refused rows: one missing preview switch is enough to leave them all out (hotstring-menu-refused-rows)", _HRF_Switches)

_HRF_FirstUnknownSwitch() {
	Unknown := (Id) => Map("type", "check", "id", Id, "i18n", "menu.hotstrings.tooltip_ai")
	Outcome := _HRF_Outcome(Map("preview_presence_controls", [Unknown("first_unknown"), Unknown("second_unknown")]), _HS_PreviewBubbleRows)
	AssertExact("0 > ", SubStr(Outcome, 1, 4))
	AssertContains(Outcome, "first_unknown")
	AssertFalse(InStr(Outcome, "second_unknown"), "the list is given up at the first switch the driver does not know")
}
Test("hotstring menu refused rows: a list of switches stops at the first unknown one (hotstring-menu-refused-rows)", _HRF_FirstUnknownSwitch)

; The submenu is refused with its reason; the row that would have opened it is
; not tried, or the log would blame that sound row too.
_HRF_OneCause() {
	for Frame, Build in Map("hotstrings_delays_frame", () => _HS_DelaysColorsRows(), "hotstrings_preview_frame", () => _HS_PreviewBubbleRows())
		AssertExact("0 > Missing or cyclic child template '" . Frame . "' — provider rows refused.", _HRF_Outcome(Map(Frame, []), Build), Frame)
}
Test("hotstring menu refused rows: a submenu that is refused is logged once (hotstring-menu-refused-rows)", _HRF_OneCause)





; ===================================
; ===================================
; ======= 2/ The user's files =======
; ===================================
; ===================================

; The sections stay switched on in the settings, and the model last read may stay
; in memory, after the file itself is gone.
_HRF_MissingPersonalFile() {
	Body(Folder) {
		global Features, HotstringCategoriesStd, HotstringCategoriesErgopti, ScriptInformation
		HotstringCategoriesStd := ["Rolls"], HotstringCategoriesErgopti := []
		Features := Map("hotstrings", Map("personal", Map("one", Map("enabled", true))))
		Document := Map("sections_order", ["One"], "sections", Map("One", Map("entries", [1, 2, 3, 4, 5, 6])))
		Fakes := _HMF_Fakes(Map())
		Fakes.Push([HotstringsLanguageCategories, () => []], [ReadPersonalToml, () => Document],
			[PersonalFileControls, "ActiveCount", () => 0], [HotstringExtensions_Count, (*) => 0])
		Path := Folder . "\personal.toml"
		Total(Where) {
			ScriptInformation := Map("PersonalTomlPath", Where)
			_HS_InvalidateCaches()
			return _HUI_With(Fakes, _HS_ComputeGrandTotal)
		}
		AssertEqual(3, Total(Path), "the file does not exist")
		AssertEqual(3, Total(""), "no file is set")
		FileAppend("", Path)
		AssertEqual(9, Total(Path), "its six hotstrings count once it is there")
	}
	Folder := RTrim(_LCT_TempDir(), "\")
	try _HMF_WithMenu(() => Body(Folder))
	finally DirDelete(Folder, true)
}
Test("hotstring menu refused rows: hotstrings of a missing file are not counted (hotstring-menu-refused-rows)", _HRF_MissingPersonalFile)

_HRF_FoldersAlone() {
	Node(Folders) => Map("tomls", [], "subfolders", Folders)
	Rows := [], Owned := []
	try {
		AssertTrue(_HS_RenderTree(Map("outer", Node(Map("inner", Node(Map())))), Rows, Owned) == true)
		AssertEqual(1, Rows.Length)
		AssertEqual(1, TrayMenuItemCount(Rows[1]["submenu"]), "the inner folder, with no line under it")
	} finally _HS_PersonalReleaseMenus(Owned)
}
Test("hotstring menu refused rows: a folder without files ends with its last folder (hotstring-menu-refused-rows)", _HRF_FoldersAlone)
