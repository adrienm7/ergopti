; clipboard/tests/windows/unit/engine/test_history_watcher.ahk

; ==============================================================================
; MODULE: Clipboard Watcher Tests
; DESCRIPTION:
; What the history hears of the clipboard: the copies of the user, never those
; an application excludes, never those of a password manager, of a locked
; session or of the driver itself. The clipboard is the real one; the window in
; front is an answer of the test.
; ==============================================================================

#Requires AutoHotkey v2.0

; Puts formats on the real clipboard: rows of [name or number, Buffer].
_CHW_Put(Rows) {
	deadline := A_TickCount + 2000
	while !DllCall("OpenClipboard", "Ptr", A_ScriptHwnd, "Int") {
		if A_TickCount > deadline
			throw Error("the test's clipboard stayed busy")
		Sleep(10)
	}
	try {
		DllCall("EmptyClipboard")
		for Row in Rows {
			Format := Row[1] is Integer ? Row[1] : DllCall("RegisterClipboardFormatW", "Str", Row[1], "UInt")
			Handle := DllCall("GlobalAlloc", "UInt", 2, "UPtr", Row[2].Size, "Ptr")
			DllCall("RtlMoveMemory", "Ptr", DllCall("GlobalLock", "Ptr", Handle, "Ptr"), "Ptr", Row[2], "UPtr", Row[2].Size)
			DllCall("GlobalUnlock", "Ptr", Handle)
			if !DllCall("SetClipboardData", "UInt", Format, "Ptr", Handle, "Ptr")
				throw OSError()
		}
	} finally DllCall("CloseClipboard")
}

_CHW_Text(Text) {
	Bytes := Buffer(StrPut(Text, "UTF-16")), StrPut(Text, Bytes, "UTF-16")
	return [13, Bytes]
}

_CHW_Dword(Value) {
	Bytes := Buffer(4), NumPut("UInt", Value, Bytes)
	return Bytes
}

; A service that notes what it is given.
_CHW_Service(Kept) {
	Service := { Enabled: true, Generation: 0, History: ClipboardHistory(_CHV_Rules(), _CHV_Settings()) }
	Service.DefineProp("Copied", { Call: (This, Text, Place) => Kept.Push(["text", Text, Place]) })
	Service.DefineProp("CopiedPicture", { Call: (This, Mime, Bytes, Place) => Kept.Push([Mime, Bytes, Place]) })
	return Service
}

/**
 * Runs Body(Watcher, Copy) on a desktop where window 77 of editor.exe is in
 * front. Copy(Rows) puts formats on the clipboard, tells the watcher, runs its
 * timers, and returns what was kept.
 */
_CHW_With(Body, Overrides := 0) {
	Kept := [], Timers := []
	Desk := Map("front", 77, "app", "editor.exe", "owner", 0, "owner_app", "", "title", "Notes", "ours", false,
		"password", false, "locked", false)
	if Overrides is Map
		for Name, Value in Overrides
			Desk[Name] := Value
	SetTimerFake(Fn, Ms) {
		for Index, Row in Timers {
			if Row == Fn {
				Timers.RemoveAt(Index)
				break
			}
		}
		if Ms
			Timers.Push(Fn)
	}
	Service := _CHW_Service(Kept), Watcher := ClipboardWatcher(Service)
	Drain() {
		loop 100 {
			if !Timers.Length
				return
			Timers.RemoveAt(1).Call()
		}
		throw Error("the watcher never stopped trying")
	}
	Copy(Rows) {
		Kept.Length := 0
		_CHW_Put(Rows)
		Watcher.OnChange(1)
		Drain()
		return Kept
	}
	Fakes := [[WIGetForegroundHwnd, () => Desk["front"]], [CB_OwnerWindow, () => Desk["owner"]],
		[WIGetProcessName, (Hwnd) => Hwnd == 77 ? Desk["app"] : Desk["owner_app"]],
		[WMGetTitle, (Hwnd) => Desk["title"]], [WMHandleOwnedByThisProcess, (Hwnd) => Desk["ours"]],
		[SFD_WithholdsExpansion, () => Desk["password"]], [SFD_IsInputDesktopLocked, () => Desk["locked"]],
		[SFD_IsSecureApp, (App) => App = "vault.exe"], [ClipboardWatch_Label, (Hwnd, App) => "Editor"],
		[TimerSetCallback, SetTimerFake], [LoggerWarn, (*) => 0]]
	Saved := ClipboardAll()
	try {
		; The test tells the changes itself: Windows' own notifications would tell them again.
		CB_OpenOwnedObserver(ClipboardWatcher.Observer)
		_HUI_With(Fakes, () => Body.Call(Watcher, Copy, Desk, Kept, Drain))
	} finally {
		CB_CloseOwnedObserver(ClipboardWatcher.Observer)
		A_Clipboard := Saved
	}
}

_CHW_Hears() {
	Told := [], Saved := ClipboardAll(), Watcher := ClipboardWatcher(_CHW_Service([]))
	Watcher.Change := (Kind) => Told.Push(Kind)
	Hear(Change) {
		Before := Told.Length
		_CHW_Put([_CHW_Text(Change)])
		Ending := A_TickCount + 1000
		while Told.Length == Before && A_TickCount < Ending
			Sleep(10)
		return Told.Length > Before
	}
	try {
		Watcher.Start()
		AssertTrue(Hear("one"), "a change of the clipboard is heard")
		Watcher.Stop()
		AssertFalse(Hear("two"), "and no longer once stopped")
		Watcher.Start(), Watcher.Stop()
	} finally A_Clipboard := Saved
}
Test("clipboard watcher: hears Windows' notifications between its start and its stop (clipboard-history)", _CHW_Hears)

_CHW_Keeps() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		Got := Copy([_CHW_Text("a copied text")])
		AssertEqual(1, Got.Length, "a copy is kept once")
		AssertEqual("text|a copied text|editor.exe|Editor", Got[1][1] . "|" . Got[1][2] . "|" . Got[1][3]["app"] . "|" . Got[1][3]["label"])
		AssertFalse(Got[1][3]["password"] || Got[1][3]["private"])
		AssertEqual(0, Copy([_CHW_Text(" `t`r`n ")]).Length, "blanks are no copy")
		Desk["password"] := true
		AssertTrue(Copy([_CHW_Text("hunter2")])[1][3]["password"], "a password field is told")
		Desk["password"] := false, Desk["title"] := "Tab - Mozilla Firefox Private Browsing"
		AssertTrue(Copy([_CHW_Text("private")])[1][3]["private"], "a private window is told")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a copy is kept with the place it was made in (clipboard-history)", _CHW_Keeps)

_CHW_Marks() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		Text := _CHW_Text("hunter2")
		for Row in [["ExcludeClipboardContentFromMonitorProcessing", _CHW_Dword(0), 0],
				["ExcludeClipboardContentFromMonitorProcessing", _CHW_Dword(1), 0],
				["Clipboard Viewer Ignore", _CHW_Dword(1), 0],
				["CanIncludeInClipboardHistory", _CHW_Dword(0), 0],
				["CanIncludeInClipboardHistory", Buffer(1, 1), 0],
				["CanIncludeInClipboardHistory", _CHW_Dword(1), 1],
				["CanUploadToCloudClipboard", _CHW_Dword(0), 1]]
			AssertEqual(Row[3], Copy([Text, [Row[1], Row[2]]]).Length, Row[1])
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a copy its application excludes is never kept (clipboard-history)", _CHW_Marks)

_CHW_Places() {
	Rows := [["a password manager in front", Map("app", "vault.exe")],
		["a password manager owns the copy", Map("owner", 5, "owner_app", "vault.exe")],
		["a window of the driver in front", Map("ours", true)], ["a locked session", Map("locked", true)]]
	for Row in Rows {
		Name := Row[1]
		_CHW_With((Watcher, Copy, *) => AssertEqual(0, Copy([_CHW_Text("hunter2")]).Length, Name), Row[2])
	}
}
Test("clipboard watcher: nothing is kept from a password manager, the driver or a locked session (clipboard-history)", _CHW_Places)

_CHW_Own() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		; The driver's own write is met by its record.
		AssertTrue(CB_Write("typed by the driver"))
		Watcher.OnChange(1), Drain()
		AssertEqual(0, Kept.Length, "the driver's own write is not a copy")
		AssertEqual(1, Copy([_CHW_Text("the user's")]).Length, "the next copy is the user's again")
		; A borrowed clipboard is the driver's until it is given back, whatever the records say.
		Token := CB_TryBeginOwnedTransaction("clipboard_history_test")
		AssertTrue(Token, "the clipboard is borrowed")
		_CHW_Put([_CHW_Text("borrowed")])
		Watcher.OnChange(1), Drain()
		AssertEqual(1, Kept.Length, "nothing is kept while the clipboard is borrowed")
		CB_EndOwnedTransaction(Token)
	}
	_CHW_With(Check)
	; Without the answer of the test, the owner of the clipboard is this process.
	Saved := ClipboardAll()
	try {
		_CHW_Put([_CHW_Text("ours")])
		AssertTrue(CB_IsOwnContent(), "what this process put there is its own")
	} finally A_Clipboard := Saved
}
Test("clipboard watcher: the driver's own use of the clipboard is never kept (clipboard-history)", _CHW_Own)

_CHW_Queues() {
	Saved := ClipboardAll()
	CB_OpenOwnedObserver("test_a"), CB_OpenOwnedObserver("test_b")
	try {
		AssertThrows(() => CB_OpenOwnedObserver("test_a"), "an observer opens once")
		CB_Write("one")
		AssertTrue(CB_ConsumeOwnedChangeFor("test_a"))
		AssertFalse(CB_ConsumeOwnedChangeFor("test_a"), "each change is met once")
		AssertTrue(CB_ConsumeOwnedChangeFor("test_b"), "one observer takes nothing from another")
	} finally {
		CB_CloseOwnedObserver("test_a"), CB_CloseOwnedObserver("test_b")
		A_Clipboard := Saved
	}
	AssertFalse(CB_ConsumeOwnedChangeFor("test_a"), "a closed observer has nothing due")
}
Test("clipboard adapter: every observer meets each own change once (clipboard-history)", _CHW_Queues)

_CHW_Moved() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		_CHW_Put([_CHW_Text("first")])
		Watcher.OnChange(1)
		; The clipboard changes before the read, by a password manager this time.
		_CHW_Put([_CHW_Text("hunter2")])
		Desk["app"] := "vault.exe"
		Watcher.OnChange(1), Drain()
		AssertEqual(0, Kept.Length, "the later copy is not taken for the first")
		Desk["app"] := "editor.exe"
		_CHW_Put([_CHW_Text("before")])
		Watcher.OnChange(1)
		Watcher.Service.Generation += 1
		Drain()
		AssertEqual(0, Kept.Length, "what was copied before everything was forgotten is not kept after it")
		_CHW_Put([_CHW_Text("paused")])
		Suspend(true)
		try Watcher.OnChange(1), Drain()
		finally Suspend(false)
		AssertEqual(0, Kept.Length, "nothing is recorded while the driver is paused")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a copy never takes the place of another (clipboard-history)", _CHW_Moved)

; A CF_DIB of 24-bit pixels, each of its own color.
_CHW_Dib(Width, Height) {
	Stride := (Width * 3 + 3) & ~3, Dib := Buffer(40 + Stride * Height, 0)
	NumPut("UInt", 40, "Int", Width, "Int", Height, "UShort", 1, "UShort", 24, "UInt", 0, "UInt", Stride * Height, Dib)
	loop Height {
		Row := A_Index - 1
		loop Width * 3
			NumPut("UChar", Mod(Row * 31 + A_Index * 7, 256), Dib, 40 + Row * Stride + A_Index - 1)
	}
	return Dib
}

_CHW_Pictures() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		Dib := _CHW_Dib(37, 21)
		Got := Copy([[8, Dib]])
		AssertEqual(1, Got.Length, "a bitmap is kept")
		AssertEqual("image/png", Got[1][1])
		Png := Got[1][2]
		AssertEqual(0x474E5089, NumGet(Png, 0, "UInt"), "as a PNG")
		AssertTrue(_CHC_Same(Dib, ClipboardCodec_Dib(Png)), "every pixel is the copied one")
		; The PNG an application offers is kept as it is.
		Got := Copy([["PNG", Png], [8, Dib]])
		AssertTrue(Got.Length == 1 && _CHC_Same(Png, Got[1][2]), "a PNG is kept untouched")
		AssertEqual("text", Copy([_CHW_Text("cells"), [8, Dib]])[1][1], "a text beside its picture is the copy")
		AssertEqual(0, Copy([[8, Buffer(60, 0)]]).Length, "what is no bitmap is left")
		Watcher.Service.History.Configure(Map("pictures", false))
		AssertEqual(0, Copy([[8, Dib]]).Length, "no picture is read when they are off")
		; Given back to an application: both formats, and the write is the driver's.
		AssertTrue(CB_WritePicture(Png, Dib))
		Watcher.Service.History.Configure(Map("pictures", true))
		Kept.Length := 0, Watcher.OnChange(1), Drain()
		AssertEqual(0, Kept.Length, "a pasted picture is not copied again")
		Taken := CB_TakeCopied(1000, 1000000)
		AssertTrue(Taken["kind"] == "png" && _CHC_Same(Png, Taken["bytes"]), "the application finds the PNG")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a copied picture is kept as a PNG, pixel for pixel (clipboard-history)", _CHW_Pictures)

_CHW_Bands() {
	Dib := _CHW_Dib(900, 1700), File := Buffer(14 + Dib.Size)
	DllCall("RtlMoveMemory", "Ptr", File.Ptr + 14, "Ptr", Dib, "UPtr", Dib.Size)
	Encoder := ClipboardPngEncoder(File), Turns := 1
	while !(Png := Encoder.Next())
		Turns += 1
	AssertEqual(4, Turns, "a large picture takes several turns")
	AssertTrue(_CHC_Same(Dib, ClipboardCodec_Dib(Png)), "and is whole")
}
Test("clipboard codec: a large bitmap is encoded band by band (clipboard-history)", _CHW_Bands)
