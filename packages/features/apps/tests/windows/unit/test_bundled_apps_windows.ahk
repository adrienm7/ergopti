; tests/unit/apps/test_bundled_apps_windows.ahk

; ==============================================================================
; MODULE: Bundled App Windows (Windows)
; DESCRIPTION:
; The two real windows of apps/bundled_apps.ahk, read from outside while they
; are open: their caption, their texts and sizes, and what each way of closing
; or using them does.
; ==============================================================================

#Requires AutoHotkey v2.0

_BAW_Strings() {
	global _SharedDir
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
}

; The font size of a control, in points.
_BAW_FontPoints(Hwnd) {
	Font := SendMessage(0x31, 0, 0, , "ahk_id " . Hwnd)
	Logical := Buffer(92, 0)
	DllCall("Gdi32\GetObjectW", "Ptr", Font, "Int", Logical.Size, "Ptr", Logical)
	return Round(-NumGet(Logical, 0, "Int") * 72 / A_ScreenDPI)
}

; What a person sees of an open window: caption, minimize button, then each
; control's text, width at 100 % and font size.
_BAW_Read(Hwnd) {
	Id := "ahk_id " . Hwnd
	Shown := { title: WinGetTitle(Id), minimize: (WinGetStyle(Id) & 0x20000) != 0, texts: [], widths: [], heights: [],
		points: [], styles: [] }
	for Control in WinGetControlsHwnd(Id) {
		ControlGetPos(, , &Width, &Height, Control)
		Shown.texts.Push(ControlGetText(Control))
		Shown.widths.Push(Round(Width * 96 / A_ScreenDPI))
		Shown.heights.Push(Round(Height * 96 / A_ScreenDPI))
		Shown.points.Push(_BAW_FontPoints(Control))
		Shown.styles.Push(ControlGetStyle(Control))
	}
	return Shown
}

; Runs Open(), which waits for its window to close, and calls Act(Hwnd, Seen)
; once the window has been up for several ticks. Seen.shown is what it showed.
_BAW_While(Caption, Open, Act) {
	Seen := { sightings: 0, shown: 0, answer: "", error: 0, hwnd: 0 }
	Tick() {
		Hwnd := WinExist(Caption . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
		if !Hwnd
			return
		Seen.sightings += 1
		if Seen.sightings == 200 {
			; What was done to the window left it open: the opener must not wait for ever.
			Seen.error := Error("the window is still open")
			WinKill("ahk_id " . Hwnd)
		}
		if Seen.sightings != 10
			return
		Seen.hwnd := Hwnd
		try {
			Seen.shown := _BAW_Read(Hwnd)
			Act.Call(Hwnd, Seen)
		} catch as Err {
			; Reported by the caller: an error raised in a timer would only open a dialog.
			Seen.error := Err
			WinClose("ahk_id " . Hwnd)
		}
	}
	PreviousCritical := Critical("Off")
	try {
		SetTimer(Tick, 30)
		Seen.answer := Open.Call()
	} finally {
		SetTimer(Tick, 0)
		Critical(PreviousCritical)
	}
	if Seen.error
		throw Seen.error
	AssertFalse(DllCall("IsWindow", "Ptr", Seen.hwnd), "a window left is destroyed, not hidden")
	return Seen
}





; ===============================
; ===============================
; ======= 1/ The question =======
; ===============================
; ===============================

_BAW_Ask(Act) =>
	_BAW_While(WindowTitle("Baw question"), () => BundledAppUi_Choice("Baw question", "Text", "Yes", "No"), Act)

_BAW_QuestionShows() {
	Seen := _BAW_Ask((Hwnd, *) => WinClose("ahk_id " . Hwnd))
	AssertEqual(false, Seen.answer, "closing the window is no answer")
	Shown := Seen.shown
	AssertEqual(WindowTitle("Baw question"), Shown.title)
	AssertFalse(Shown.minimize, "a question is not put aside")
	for Index, Text in ["Text", "Yes", "No"]
		AssertEqual(Text, Shown.texts[Index])
	AssertEqual(440, Shown.widths[1], "the text wraps in the width of the window")
	AssertEqual(200, Shown.widths[2])
	AssertEqual(200, Shown.widths[3], "both answers have the same size")
	for Points in Shown.points
		AssertEqual(10, Points, "the size of a text to read")
}
Test("bundled app windows: a question is readable and closing it answers no (bundled-apps)", _BAW_QuestionShows)

_BAW_QuestionKeys() {
	Press(Key, Hwnd, Seen) {
		PostMessage(0x100, Key, 0, , "ahk_id " . Hwnd)
	}
	AssertEqual(false, _BAW_Ask(Press.Bind(0x1B)).answer, "Escape answers no")
	AssertEqual(true, _BAW_Ask(Press.Bind(0x0D)).answer, "Enter takes the first answer")
}
Test("bundled app windows: Enter answers the question, Escape leaves it (bundled-apps)", _BAW_QuestionKeys)





; ==================================
; ==================================
; ======= 2/ The drop window =======
; ==================================
; ==================================

; Drops files on a window as Explorer does: a DROPFILES block and its names.
_BAW_Drop(Hwnd, Paths) {
	Names := ""
	for Path in Paths
		Names .= Path . Chr(1)
	Size := 20 + 2 * (StrLen(Names) + 1)
	Block := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", Size, "Ptr")
	Address := DllCall("Kernel32\GlobalLock", "Ptr", Block, "Ptr")
	NumPut("UInt", 20, Address)
	NumPut("Int", 1, Address, 16)
	loop parse Names
		NumPut("UShort", A_LoopField == Chr(1) ? 0 : Ord(A_LoopField), Address, 20 + 2 * (A_Index - 1))
	DllCall("Kernel32\GlobalUnlock", "Ptr", Block)
	PostMessage(0x233, Block, 0, , "ahk_id " . Hwnd)
}

_BAW_DropWindow() {
	_BAW_Strings()
	Processed := []
	Ports := Map("marker", "own")
	Seams := _TXM_Seams()
	Act(Hwnd, Seen) {
		_BAW_Drop(Hwnd, ["C:\a.pdf", "C:\b é.enc"])
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Processed.Length && A_TickCount < Deadline
			Sleep(10) ; host-bound: the drop runs as its own thread
		WinClose("ahk_id " . Hwnd)
	}
	Caption := WindowTitle(AppText("menu.apps.encrypt_desc"))
	try {
		Seams.Stub(Encryptor_ProcessFiles, (Files, Given) => Processed.Push([Files, Given]))
		Seen := _BAW_While(Caption, () => Encryptor_ShowDropWindow(Ports), Act)
	} finally Seams.Restore()
	Shown := Seen.shown
	AssertEqual(Caption, Shown.title)
	AssertEqual(AppText("apps.encryptor.drop_hint"), Shown.texts[1])
	AssertEqual(AppText("apps.cloner.btn_browse"), Shown.texts[2])
	AssertTrue(Shown.widths[1] == 420 && Shown.heights[1] == 140, "the drop area is large")
	AssertEqual(200, Shown.widths[2])
	AssertEqual(0x201, Shown.styles[1] & 0x203, "its hint is centered both ways")
	AssertEqual(11, Shown.points[1])
	AssertEqual(1, Processed.Length, "one drop is one conversion of its files")
	AssertEqual("C:\a.pdf", Processed[1][1][1])
	AssertEqual("C:\b é.enc", Processed[1][1][2])
	AssertEqual(2, Processed[1][1].Length)
	AssertEqual(Ports, Processed[1][2], "with the run's own dialogs")
}
Test("bundled app windows: files dropped on the Encryptor are converted (bundled-apps)", _BAW_DropWindow)

; Hidden only, a closed window would keep a run that detects hidden windows waiting.
_BAW_DropWindowCloses() {
	_BAW_Strings()
	Alive := "unasked"
	Act(Hwnd, Seen) {
		WinClose("ahk_id " . Hwnd)
		; This thread interrupts the opener, which can release nothing meanwhile.
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while DllCall("IsWindowVisible", "Ptr", Hwnd) && A_TickCount < Deadline
			Sleep(10) ; host-bound: the close runs as its own thread
		Alive := DllCall("IsWindow", "Ptr", Hwnd)
	}
	_BAW_While(WindowTitle(AppText("menu.apps.encrypt_desc")), () => Encryptor_ShowDropWindow(Map()), Act)
	AssertEqual(0, Alive)
}
Test("bundled app windows: closing the drop window destroys it at once (bundled-apps)", _BAW_DropWindowCloses)
