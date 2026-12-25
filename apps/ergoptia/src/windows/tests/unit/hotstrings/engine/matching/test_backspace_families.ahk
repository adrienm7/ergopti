; tests/unit/hotstrings/engine/matching/test_backspace_families.ahk

; ==============================================================================
; MODULE: What One Backspace Erases
; DESCRIPTION:
; The kind of text box decides how many characters, or how much of an emoji, one
; Backspace erases.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Kind of text box =======
; ===================================
; ===================================

_BSF_Families() {
	for Row in [["Edit", "", "edit"], ["edit", "", "edit"], ["WindowsForms10.EDIT.app.0.1", "", "edit"], ["EditX", "", "other"], ["XEdit", "", "other"],
		["RichEdit20W", "", "richedit"], ["WindowsForms10.RichEdit20W.app", "", "richedit"],
		["Chrome_RenderWidgetHostHWND", "", "chromium"], ["Chrome_WidgetWin_1", "", "chromium"], ["", "Chrome_WidgetWin_12", "chromium"],
		["Edit", "Chrome_WidgetWin_1", "edit"], ["Chrome_WidgetWin_", "Chrome_WidgetWin_x", "other"], ["", "", "other"], ["Scintilla", "Notepad", "other"]]
		AssertExact(Row[3], HSE_BackspaceHostFamily(Row[1], Row[2]), Row[1] . "/" . Row[2])
	for Wrong in [[0, "a"], ["a", 0]]
		AssertExact("TypeError: HSE_BackspaceHostFamily expects two class-name strings.", _EXP_Answer(HSE_BackspaceHostFamily.Bind(Wrong*)))
}
Test("backspace: the text box is known by its class (backspace-families)", _BSF_Families)

_BSF_Focus() {
	Asked := []
	try {
		HSE_BackspaceStepsConfigure((Hwnd) => (Asked.Push(Hwnd), "RichEdit"))
		AssertExact("richedit", HSE_BackspaceFamilyOfFocus(42, "x"))
		AssertExact("42", _JoinParts(Asked))
		HSE_BackspaceStepsConfigure((Hwnd) => false)
		AssertExact("chromium", HSE_BackspaceFamilyOfFocus(42, "Chrome_WidgetWin_1"), "unreadable, the window decides")
		AssertExact("TypeError: HSE_BackspaceStepsConfigure expects a callable probe or 0.", _EXP_Answer(HSE_BackspaceStepsConfigure.Bind("x")))
		AssertExact("chromium", HSE_BackspaceFamilyOfFocus(42, "Chrome_WidgetWin_1"), "a refused reader changes nothing")
	} finally HSE_BackspaceStepsConfigure(0)
	Window := Gui()
	AssertExact("edit", HSE_BackspaceFamilyOfFocus(Window.Add("Edit").Hwnd, "x"), "without a reader, the system is asked")
	Window.Destroy()
}
Test("backspace: the text box under the caret (backspace-families)", _BSF_Focus)





; =========================
; =========================
; ======= 2/ Emojis =======
; =========================
; =========================

; What the successive Backspaces erase: the segments, split by a bar.
_BSF_Steps(Family, Codes*) {
	Text := ""
	for Code in Codes
		Text .= Chr(Code)
	Out := ""
	for Segment in HSE_BackspaceSegments(Text, Family)
		Out .= (A_Index > 1 ? "|" : "") . StrLen(Segment)
	AssertEqual(StrSplit(Out, "|").Length, HSE_BackspaceSteps(Text, Family), "the count follows")
	return Out
}

_BSF_Joined() {
	for Family in ["richedit", "chromium"] {
		for Mark in [0xFE00, 0xFE0F]
			AssertExact("2|1", _BSF_Steps(Family, 0x41, Mark, 0x42), Family . ": a variant goes with its character")
		for Tone in [0x1F3FB, 0x1F3FF]
			AssertExact("4|1", _BSF_Steps(Family, 0x1F44B, Tone, 0x42), Family . ": a skin tone goes with its hand")
		for Other in [0xFDFF, 0xFE10]
			AssertExact("1|1", _BSF_Steps(Family, 0x41, Other), Family)
		for Other in [0x1F3FA, 0x1F400]
			AssertExact("2|2", _BSF_Steps(Family, 0x1F44B, Other), Family)
		AssertExact("5|1", _BSF_Steps(Family, 0x1F468, 0x200D, 0x1F469, 0x42), Family . ": a joined emoji is one")
		for Mark in [0x200D, 0xFE0F]
			AssertExact("1", _BSF_Steps(Family, Mark), Family . ": a mark alone is a character")
		AssertExact("2", _BSF_Steps(Family, 0x1F3FB), Family)
	}
	for Family in ["edit", "other"]
		AssertExact("2|1|2|1|2|2", _BSF_Steps(Family, 0x1F468, 0x200D, 0x1F469, 0xFE0F, 0x1F1EB, 0x1F1F7), Family . ": one character at a time")
	AssertExact("", _BSF_Steps("edit"))
}
Test("backspace: what is drawn as one emoji (backspace-families)", _BSF_Joined)

_BSF_Flags() {
	AssertExact("4|4", _BSF_Steps("chromium", 0x1F1E6, 0x1F1FF, 0x1F1FF, 0x1F1E6), "a flag is two letters")
	AssertExact("4|2", _BSF_Steps("chromium", 0x1F1EB, 0x1F1F7, 0x1F1EB), "the third starts another")
	AssertExact("2|2|2", _BSF_Steps("chromium", 0x1F1E5, 0x1F1E6, 0x1F200), "their neighbours are no flag letters")
	AssertExact("2|2", _BSF_Steps("chromium", 0x1F1E5, 0x1F1E5))
	AssertExact("2|2", _BSF_Steps("chromium", 0x1F200, 0x1F200))
	AssertExact("2|1|2", _BSF_Steps("chromium", 0x1F1EB, 0x41, 0x1F1F7), "a letter between two")
	AssertExact("2|2|2", _BSF_Steps("richedit", 0x1F1EB, 0x1F1F7, 0x1F1EB), "a rich text box takes them one by one")
	AssertExact("7", _BSF_Steps("chromium", 0x1F1EB, 0x1F1F7, 0x200D, 0x1F1EB), "a joined letter")
}
Test("backspace: flags go two letters at a time in a browser (backspace-families)", _BSF_Flags)

_BSF_Refused() {
	AssertExact("TypeError: HSE_BackspaceSegments expects a string, got Integer.", _EXP_Answer(HSE_BackspaceSegments.Bind(5, "edit")))
	AssertExact("ValueError: Unknown Backspace host family: Word", _EXP_Answer(HSE_BackspaceSegments.Bind("a", "Word")))
}
Test("backspace: an unknown text box or a number is refused (backspace-families)", _BSF_Refused)
