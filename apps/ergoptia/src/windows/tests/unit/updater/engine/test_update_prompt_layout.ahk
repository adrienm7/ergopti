; tests/unit/updater/engine/test_update_prompt_layout.ahk

; ==============================================================================
; MODULE: Update Prompt Layout Tests
; DESCRIPTION:
; What the window that offers a release looks like: read from the real window,
; with its sizes put back to the ones of a screen without zoom.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_update_prompt.ahk

; Opens the offer and gives its controls, in order, as {Type, Text, X, Y, W, H, Font}.
_TUPL_Parts(Release) {
	global _Updater_PromptGui
	Updater_ShowUpdatePrompt(Release, _Updater_NewRequestContext("manual", false))
	Parts := []
	for Hwnd, Control in _Updater_PromptGui {
		Control.GetPos(&X, &Y, &W, &H)
		Parts.Push({Type: Control.Type, Text: Control.Text, X: X, Y: Y, W: W, H: H, Hwnd: Hwnd, Font: _TUPL_Font(Hwnd)})
	}
	return Parts
}

; The font of a control as "weight points".
_TUPL_Font(Hwnd) {
	Handle := SendMessage(0x31, 0, 0, Hwnd), Data := Buffer(92, 0)
	DllCall("Gdi32\GetObjectW", "Ptr", Handle, "Int", Data.Size, "Ptr", Data)
	Points := Round(-NumGet(Data, 0, "Int") * 72 / A_ScreenDPI)
	return NumGet(Data, 16, "Int") . " " . Points
}

_TUPL_Reads() {
	Dressed := [], Surfaces := [], Loaders := []
	_TUPR_With(Check, [[WebView_DressWindow, (Window) => Dressed.Push(Window.Hwnd)],
		[WebView_RequireAvailable, (Surface) => (Surfaces.Push(Surface), true)],
		[WebView_SharedEnvironment, (Loader) => (Loaders.Push(Loader), 0)]])
	Check(Install, Page) {
		global _Updater_PromptGui, _VendorDir
		Parts := _TUPL_Parts(_TUPR_Release())
		AssertEqual(7, Parts.Length)
		Header := Parts[1], Date := Parts[2], Title := Parts[3], Notes := Parts[4], First := Parts[5], Open := Parts[6], Later := Parts[7]
		AssertEqual("700 11", Header.Font, "the version stands out")
		AssertEqual("400 9", Date.Font)
		AssertEqual("400 10", Title.Font)
		AssertEqual("14 12", Header.X . " " . Header.Y)
		for Part in [Header, Date, Title, Notes]
			AssertEqual("14 700", Part.X . " " . Part.W, "line " . A_Index . " takes the width of the window")
		AssertEqual(300, Notes.H, "room for the notes")
		AssertEqual(Page.Host, Notes.Hwnd)
		Gaps := ""
		for Pair in [[Header, Date], [Date, Title], [Title, Notes], [Notes, First]]
			Gaps .= Pair[2].Y - Pair[1].Y - Pair[1].H . " "
		AssertEqual("2 10 4 12 ", Gaps, "the parts are apart")
		AssertEqual(14, First.X)
		for Pair in [[First, Open], [Open, Later]] {
			AssertEqual(Pair[1].Y, Pair[2].Y, "the buttons share a row")
			AssertEqual(8, Pair[2].X - Pair[1].X - Pair[1].W)
		}
		AssertEqual(1, ControlGetStyle(First.Hwnd) & 0xF, "Enter installs")
		AssertEqual(0, ControlGetStyle(Later.Hwnd) & 0xF)
		Window := _Updater_PromptGui
		Window.GetClientPos(, , &Width, &Height)
		AssertEqual(728, Width, "its margins on both sides")
		AssertEqual(First.Y + First.H + 12, Height, "the window ends below its buttons")
		AssertTrue(WinGetStyle(Window.Hwnd) & 0x40000, "it can be made larger")
		AssertEqual(Window.Hwnd, Dressed[1], "it follows the light or dark theme")
		AssertEqual("update prompt", Surfaces[1])
		AssertEqual(_VendorDir . "\64bit\WebView2Loader.dll", Loaders[1])
		Window.Move(, , 100, 100)
		Window.GetClientPos(, , &Width, &Height)
		AssertEqual("720 420", Width . " " . Height, "never too small to read")
	}
}
Test("updater prompt: the offer is laid out to be read", _TUPL_Reads)

_TUPL_Without() {
	Shown := [], Faces := ""
	; A computer without the face falls back on its own, so the asked one is read.
	_TUPR_With(Check, [[WMPresentWindow, (Window) => Shown.Push(Window.Hwnd)],
		[Gui_SetFont, (Window, Options, Face := "") => Faces .= Face . "|"]])
	Check(Install, Page) {
		global _Updater_PromptGui
		for Release in [_TUPR_Release({PublishedAt: ""}), UpdaterInstall_Release()] {
			Faces := ""
			Parts := _TUPL_Parts(Release)
			AssertEqual(6, Parts.Length, "no empty line for an unknown date")
			AssertEqual(14, Parts[1].X, "the margin does not depend on the face")
			AssertEqual("Segoe UI|||", Faces, "one face for the whole window")
			PostMessage(0x100, 0x1B, 0, , _TUPR_Button("updater.update_dialog_later"))
			UpdaterWait_Until(_TUPR_Closed, "Escape closes the offer")
		}
		_TUPL_Parts(_TUPR_Release())
		Window := _Updater_PromptGui.Hwnd
		Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false))
		AssertEqual(Window, Shown[1], "asked again, it comes to the front")
	}
}
Test("updater prompt: the offer closes on Escape and comes back to the front", _TUPL_Without)
