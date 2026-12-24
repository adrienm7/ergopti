; tests/unit/platform/system/test_native_keyboard_walk.ahk

; ==============================================================================
; MODULE: Native Window Keyboard Walk Tests
; DESCRIPTION:
; The Studio's keyboard walk covered the web pages only (a11y-keyboard-
; 2026-11-18). These tests open the driver's own native windows (settings
; prompts, pickers, editors, help and report windows) through their real
; openers, off screen, and walk each one with Tab and Shift+Tab: every
; control must be reached, no control may keep the focus, and the way back
; must retrace the way in (WCAG 2.1.1, 2.1.2, 2.4.3). The first tests prove
; the walk refuses a trap and a control Tab skips.
;
; The same walk reads each window through a screen reader's eyes
; (tests/support/core/native_a11y_tree.ahk, a11y-tree-2026-12-07): the window's
; name is its title, every control has a name in UI Automation (Narrator) and
; MSAA (NVDA, and JAWS, which no CI runner can run), the name holds the
; visible label (an edit's is its caption), the type and the checked,
; disabled and focused states match the control. Two cases prove it refuses a
; nameless control and a name that is not the label.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ The walk refuses =======
; ===================================
; ===================================

_NKWT_ProblemsMatch(Walk, Pattern) {
	for Problem in Walk["problems"]
		if RegExMatch(Problem, Pattern)
			return true
	return false
}

_NKWT_OnlyWalk(Walks) {
	AssertEqual(1, Walks.Length, "the opener shows exactly one window")
	return Walks[1]
}

; A window of every control kind the driver uses walks clean, radio group
; included, and is closed by the capture.
_NKWT_CleanWindowWalks() {
	NativeA11yReader_With((Reader) => _NKWT_CleanWindowWalksBody(Reader))
}
_NKWT_CleanWindowWalksBody(Reader) {
	Hwnd := 0
	EditHwnd := 0
	Open() {
		G := Gui(, "a11y walk clean")
		G.AddText(, "Label")
		EditHwnd := G.AddEdit("w100").Hwnd
		G.AddRadio("Checked", "One")
		G.AddRadio(, "Two")
		G.AddCheckbox(, "Check")
		G.AddText(, "Choice")
		G.AddDropDownList(, ["a", "b"])
		G.AddText(, "Notes")
		G.AddEdit("r3 Multi ReadOnly", "text")
		G.AddText(, "Items")
		G.AddListView(, ["Column"])
		G.AddButton(, "OK")
		G.OnEvent("Close", (*) => G.Destroy())
		Hwnd := G.Hwnd
		G.Show()
		WinWaitClose("ahk_id " . Hwnd)
	}
	Walk := _NKWT_OnlyWalk(NativeKeyboardWalk_Capture(Open, Reader))
	AssertEqual(0, Walk["problems"].Length, "a clean window has no problem: " . _NKWT_Join(Walk["problems"]))
	AssertEqual(Walk["stops"], Walk["forward"].Length, "Tab meets each stop once, the radio group once")
	Tree := Walk["a11y"]
	AssertEqual(0, Tree["problems"].Length, "a clean window reads clean: " . _NKWT_Join(Tree["problems"]))
	AssertEqual(Tree["controls"], Tree["named"], "every control has a name")
	AssertEqual("Label", Tree["records"][EditHwnd]["uia_name"], "the edit is named by its caption")
	AssertEqual(Walk["forward"].Length, Tree["focus_checks"], "the focus is read at every stop Tab reaches")
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd), "the capture closes the window it walked")
}
Test("a11y keyboard walk: a clean native window walks without a problem (a11y-keyboard-2026-11-18)",
	_NKWT_CleanWindowWalks)

; A WantTab edit keeps every Tab: the walk names the trap and what it hides.
_NKWT_TrapIsRefused() {
	Open() {
		G := Gui(, "a11y walk trap")
		G.AddEdit("w100")
		G.AddEdit("w100 WantTab")
		G.AddButton(, "OK")
		G.Show()
	}
	Walk := _NKWT_OnlyWalk(NativeKeyboardWalk_Capture(Open))
	AssertTrue(_NKWT_ProblemsMatch(Walk, "Tab cannot leave Edit .*keyboard trap"), _NKWT_Join(Walk["problems"]))
	AssertTrue(_NKWT_ProblemsMatch(Walk, "Tab never reaches Button « OK »"), _NKWT_Join(Walk["problems"]))
}
Test("a11y keyboard walk: a control that keeps Tab is refused as a trap (a11y-keyboard-2026-11-18)",
	_NKWT_TrapIsRefused)

; A button without a tab stop is skipped by Tab: the walk names it.
_NKWT_SkippedControlIsRefused() {
	Open() {
		G := Gui(, "a11y walk skipped")
		G.AddEdit("w100")
		G.AddButton("-Tabstop", "Skipped")
		G.AddButton(, "OK")
		G.Show()
	}
	Walk := _NKWT_OnlyWalk(NativeKeyboardWalk_Capture(Open))
	AssertTrue(_NKWT_ProblemsMatch(Walk, "Tab never reaches Button « Skipped »"), _NKWT_Join(Walk["problems"]))
}
Test("a11y keyboard walk: a control Tab skips is refused (a11y-keyboard-2026-11-18)", _NKWT_SkippedControlIsRefused)

; A control without a caption and without text of its own has no name: the
; tree check names it.
_NKWT_NamelessIsRefused() {
	NativeA11yReader_With((Reader) => _NKWT_NamelessIsRefusedBody(Reader))
}
_NKWT_NamelessIsRefusedBody(Reader) {
	Open() {
		G := Gui(, "a11y tree nameless")
		G.AddButton(, "OK")
		G.AddEdit("w100")
		G.Show()
	}
	Tree := _NKWT_OnlyWalk(NativeKeyboardWalk_Capture(Open, Reader))["a11y"]
	AssertTrue(_NKWT_ProblemsMatch(Tree, "Edit without a visible label has no accessible name \(UIA\)"),
		_NKWT_Join(Tree["problems"]))
	AssertTrue(_NKWT_ProblemsMatch(Tree, "Edit without a visible label has no accessible name \(MSAA\)"),
		_NKWT_Join(Tree["problems"]))
}
Test("a11y tree: a control without a name is refused (a11y-tree-2026-12-07)", _NKWT_NamelessIsRefused)

; Dynamic Annotation (IAccPropServices) gives a control an accessible name
; that its visible label does not hold, as a stale or wrong name would: the
; tree check refuses the button and the edit alike.
_NKWT_MismatchedNameIsRefused() {
	NativeA11yReader_With((Reader) => _NKWT_MismatchedNameIsRefusedBody(Reader))
}
_NKWT_MismatchedNameIsRefusedBody(Reader) {
	static OBJID_CLIENT := 0xFFFFFFFC, CHILDID_SELF := 0
	Services := ComObject("{B5F8350B-0548-48B1-A6EE-88BD00B4A5E7}", "{6E26E776-04F0-495D-80E4-3330352E3169}")
	NameProp := Buffer(16)
	DllCall("ole32\CLSIDFromString", "WStr", "{608D3DF8-8128-4AA7-A428-F55E49267291}", "Ptr", NameProp, "HRESULT")
	Annotated := []
	Open() {
		G := Gui(, "a11y tree mismatch")
		G.AddText(, "Name:")
		EditCtrl := G.AddEdit("w100")
		ButtonCtrl := G.AddButton(, "OK")
		for Pair in [[EditCtrl.Hwnd, "Password"], [ButtonCtrl.Hwnd, "Cancel"]] {
			ComCall(7, Services, "Ptr", Pair[1], "UInt", OBJID_CLIENT, "UInt", CHILDID_SELF, "Ptr", NameProp,
				"WStr", Pair[2])   ; SetHwndPropStr
			Annotated.Push(Pair[1])
		}
		G.Show()
	}
	try {
		Tree := _NKWT_OnlyWalk(NativeKeyboardWalk_Capture(Open, Reader))["a11y"]
	} finally {
		; The capture closes the window it walked; an annotation lives in its
		; window's properties and goes with it, so only a window still open is
		; cleared.
		for Hwnd in Annotated
			if DllCall("IsWindow", "Ptr", Hwnd)
				ComCall(9, Services, "Ptr", Hwnd, "UInt", OBJID_CLIENT, "UInt", CHILDID_SELF, "Ptr", NameProp,
					"Int", 1)   ; ClearHwndProps
	}
	AssertTrue(_NKWT_ProblemsMatch(Tree, "Edit « Name: » is named « Password » \(MSAA\), not its caption"),
		_NKWT_Join(Tree["problems"]))
	AssertTrue(_NKWT_ProblemsMatch(Tree, "Button « OK » is named « Cancel » \(MSAA\), which does not hold"),
		_NKWT_Join(Tree["problems"]))
}
Test("a11y tree: a name that is not the visible label is refused (a11y-tree-2026-12-07)", _NKWT_MismatchedNameIsRefused)

_NKWT_Join(Problems) {
	Text := ""
	for Problem in Problems
		Text .= (Text == "" ? "" : " | ") . Problem
	return Text
}





; =======================================
; =======================================
; ======= 2/ The driver's windows =======
; =======================================
; =======================================

; Each opener is the one its menu row or caller runs; each must show a window
; with something to reach, and every window it shows must walk clean.
; Each window is also read as a screen reader reads it; its counts are noted
; in the results file.
_NKWT_AssertWindowsWalk(Name, Open) {
	AssertTrue(HasMethod(Open), Name . " names the function that opens its window")
	NativeA11yReader_With((Reader) => _NKWT_AssertWindowsWalkWith(Reader, Name, Open))
}
_NKWT_AssertWindowsWalkWith(Reader, Name, Open) {
	Walks := NativeKeyboardWalk_Capture(Open, Reader)
	AssertTrue(Walks.Length > 0, Name . " must open a native window to walk")
	for Walk in Walks {
		AssertTrue(Walk["stops"] > 0, Name . ": " . Walk["title"] . " has a control to reach")
		AssertEqual(0, Walk["problems"].Length, Name . ": " . _NKWT_Join(Walk["problems"]))
		Tree := Walk["a11y"]
		_TestAppendProgress(Format("# a11y tree: {1} « {2} »: {3} controls, {4} named in UIA and MSAA, {5} focus "
			. "checks ({6} in the foreground), {7} problems", Name, Walk["title"], Tree["controls"], Tree["named"],
			Tree["focus_checks"], Tree["focused_checks"], Tree["problems"].Length))
		AssertTrue(Tree["focus_checks"] >= Walk["stops"], Name . ": the focus is read at every stop")
		AssertEqual(0, Tree["problems"].Length, Name . ": " . _NKWT_Join(Tree["problems"]))
	}
}

_NKWT_GestureBackendPicker() {
	Choices := [Map("value", "first", "label", "First"), Map("value", "second", "label", "Second")]
	_NKWT_AssertWindowsWalk("gesture vision backend picker",
		() => _GestureVisionPickBackend("Backend", "Backend", Choices, ""))
}
Test("a11y keyboard walk: the gesture vision backend picker (a11y-keyboard-2026-11-18)", _NKWT_GestureBackendPicker)

_NKWT_GestureTutorial() {
	_NKWT_AssertWindowsWalk("manual gesture tutorial", GestureShowManualTutorialDialog)
}
Test("a11y keyboard walk: the manual gesture setup window (a11y-keyboard-2026-11-18)", _NKWT_GestureTutorial)

; The Gestures « Infos… » dialog: its OK and setup buttons are reached by Tab.
_NKWT_GestureInfo() {
	_NKWT_AssertWindowsWalk("gesture info dialog",
		() => GestureShowRecommendedInfo((*) => 0, (*) => 0, ChoiceQuestion_AskAmong))
}
Test("a11y keyboard walk: the gesture info dialog and its setup buttons", _NKWT_GestureInfo)

_NKWT_ComposerCheck() {
	_NKWT_AssertWindowsWalk("layout composer check report",
		() => _ComposerCheck_ShowWindow(t("menu.debug.composer_check"), "report"))
}
Test("a11y keyboard walk: the layout composer check report (a11y-keyboard-2026-11-18)", _NKWT_ComposerCheck)

_NKWT_GptLinkEditor() {
	_NKWT_AssertWindowsWalk("ChatGPT link editor", GPTLinkEditor)
}
Test("a11y keyboard walk: the ChatGPT link editor (a11y-keyboard-2026-11-18)", _NKWT_GptLinkEditor)

_NKWT_AppPicker() {
	_NKWT_AssertWindowsWalk("application picker",
		() => AppPicker_Show(Map("on_save", (*) => 1, "owner", "a11y-keyboard-walk")))
}
Test("a11y keyboard walk: the application picker (a11y-keyboard-2026-11-18)", _NKWT_AppPicker)

_NKWT_KeyboardSlotPicker() {
	_NKWT_AssertWindowsWalk("keyboard shortcut slot picker", () => ShowKeyboardSlotPicker("primary_"))
}
Test("a11y keyboard walk: the keyboard shortcut slot picker (a11y-keyboard-2026-11-18)", _NKWT_KeyboardSlotPicker)

_NKWT_DelimiterPrompt() {
	_NKWT_AssertWindowsWalk("new hotstring delimiter prompt", _HS_DelimAddCustom)
}
Test("a11y keyboard walk: the new hotstring delimiter prompt (a11y-keyboard-2026-11-18)", _NKWT_DelimiterPrompt)

_NKWT_BundledAppChoice() {
	_NKWT_AssertWindowsWalk("bundled app question", () => BundledAppUi_Choice("Question", "Text", "Yes", "No"))
}
Test("a11y keyboard walk: the bundled apps' two-button question (a11y-keyboard-2026-11-18)", _NKWT_BundledAppChoice)

_NKWT_EncryptorDropWindow() {
	global _SharedDir
	; The bundled apps run as their own process and load their strings first.
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
	_NKWT_AssertWindowsWalk("Encryptor drop window", () => Encryptor_ShowDropWindow(BundledAppUi_Ports()))
}
Test("a11y keyboard walk: the Encryptor drop window (a11y-keyboard-2026-11-18)", _NKWT_EncryptorDropWindow)
