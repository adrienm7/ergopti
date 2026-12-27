; tests/unit/gestures/engine/test_setup_tutorial_window.ahk

; ==============================================================================
; MODULE: Manual Setup Tutorial Window
; DESCRIPTION:
; The tutorial reads as one column in the Windows interface font, with even
; margins and spacing, and closing it or pressing Escape destroys it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_GSW_Open() {
	Title := WindowTitle(t("onboarding.gestures.register_manual"))
	GestureShowManualTutorialDialog()
	Hwnd := WinExist(Title . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
	Assert(Hwnd != 0, "the tutorial opens")
	return GuiFromHwnd(Hwnd)
}

; The face and pixel height of the font a control draws with.
_GSW_Font(Control) {
	Font := Buffer(92, 0)
	Handle := SendMessage(0x31, 0, 0, , "ahk_id " . Control.Hwnd)
	DllCall("GetObjectW", "Ptr", Handle, "Int", Font.Size, "Ptr", Font)
	return { Face: StrGet(Font.Ptr + 28, 32, "UTF-16"), Height: NumGet(Font, 0, "Int") }
}





; =========================
; =========================
; ======= 2/ Layout =======
; =========================
; =========================

_GSW_Layout() {
	Window := _GSW_Open()
	try {
		Boxes := []
		for _, Control in Window {
			Control.GetPos(&X, &Y, &Width, &Height)
			Font := _GSW_Font(Control)
			Boxes.Push({ Type: Control.Type, X: X, Y: Y, W: Width, H: Height, Font: Font })
		}
		AssertEqual(5, Boxes.Length)
		AssertEqual(18, Boxes[1].X, "side margin")
		AssertEqual(14, Boxes[1].Y, "top margin")
		for Index, Box in Boxes {
			AssertEqual(18, Box.X, "one column")
			AssertEqual(480, Box.W, "one width")
			AssertEqual(-Round(9 * A_ScreenDPI / 72), Box.Font.Height, "text at 9 points")
		}
		Gap(Index) => Boxes[Index].Y - (Boxes[Index - 1].Y + Boxes[Index - 1].H)
		AssertEqual(380, Boxes[2].H, "every gesture shows without scrolling")
		AssertEqual(12, Gap(3))
		AssertEqual(10, Gap(4))
		AssertEqual(8, Gap(5))
		Window.GetClientPos(, , &Width, &Height)
		AssertEqual(18 + 480 + 18, Width, "sized to its contents")
		AssertEqual(Boxes[5].Y + Boxes[5].H + 14, Height)
	} finally Window.Destroy()
}
Test("gestures: the tutorial is one evenly spaced column (gesture-setup-tutorial)", _GSW_Layout)





; ==========================
; ==========================
; ======= 3/ Leaving =======
; ==========================
; ==========================

_GSW_Gone(Hwnd) => !IsObject(GuiFromHwnd(Hwnd))

_GSW_Leaving() {
	for Leave in [(Hwnd) => PostMessage(0x10, 0, 0, , "ahk_id " . Hwnd),
			(Hwnd) => PostMessage(0x111, 2, 0, , "ahk_id " . Hwnd)] {
		Window := _GSW_Open()
		Hwnd := Window.Hwnd
		try {
			Leave.Call(Hwnd)
			UpdaterWait_Until(_GSW_Gone.Bind(Hwnd), "the tutorial is destroyed, not only hidden")
		} finally {
			if !_GSW_Gone(Hwnd)
				Window.Destroy()
		}
	}
}
Test("gestures: closing the tutorial or pressing Escape destroys it (gesture-setup-tutorial)", _GSW_Leaving)

; Wine ships no Segoe UI, so the face is read from what the window is asked for.
_GSW_Face() {
	Asked := []
	Note(Target, Options, FontName := "") => Asked.Push(FontName)
	UpdaterDoubles_With([[Gui_SetFont, Note]], () => _GSW_Open().Destroy())
	Found := false
	for Name in Asked
		Found := Found || Name == "Segoe UI"
	Assert(Found, "the tutorial reads in the Windows interface font")
}
Test("gestures: the tutorial uses the Windows interface font (gesture-setup-tutorial)", _GSW_Face)
