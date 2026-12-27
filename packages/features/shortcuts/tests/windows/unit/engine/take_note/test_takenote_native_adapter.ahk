; tests/unit/shortcuts/engine/take_note/test_takenote_native_adapter.ahk

; ==============================================================================
; MODULE: TakeNote Native Adapter Tests
; DESCRIPTION:
; The real OS boundary of the note job, over private files, private windows and
; a private copy of the runtime named notepad.exe. UI Automation is a scripted
; stand-in; no real Notepad is launched and no key is sent.
; ==============================================================================

#Requires AutoHotkey v2.0+

_TNAD_Test(Name, Body) {
	Test("take note native: " . Name . " (takenote-adapter)", Body)
}

_TNAD_Directory() {
	Directory := A_Temp . "\takenote_adapter_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Directory)
	return Directory
}

; A counted string carrying an inner NUL after an existing prefix.
_TNAD_Counted(Prefix) {
	Quoted := JsonStringLiteral(Prefix)
	return JsonParse(SubStr(Quoted, 1, -1) . '\u0000tail"')
}

_TNAD_Files() {
	Directory := _TNAD_Directory()
	try {
		Path := Directory . "\Notes.txt"
		AssertEqual(false, _TakeNoteNative._HasNativeNul(5))
		AssertEqual(false, _TakeNoteNative._HasNativeNul(""))
		AssertEqual(false, _TakeNoteNative._HasNativeNul(Path))
		AssertEqual(true, _TakeNoteNative._HasNativeNul(_TNAD_Counted(Path)))
		AssertEqual(false, _TakeNoteNative.FileExists(Path))
		AssertEqual(true, _TakeNoteNative.CreateEmptyFile(Path))
		AssertEqual(true, _TakeNoteNative.FileExists(Path))
		AssertEqual(0, FileGetSize(Path), "a new note is empty")
		FileAppend("kept", Path)
		Size := FileGetSize(Path)
		_TakeNoteNative.CreateEmptyFile(Path)
		AssertEqual(Size, FileGetSize(Path), "creating never truncates a note")
		AssertEqual(false, _TakeNoteNative.FileExists(_TNAD_Counted(Path)), "a hidden tail is not the existing prefix")
		for Effect in [() => _TakeNoteNative.CreateEmptyFile(_TNAD_Counted(Directory . "\other")),
			() => _TakeNoteNative.Launch(_TNAD_Counted(Path))] {
			Message := ""
			try Effect.Call()
			catch ValueError as Err
				Message := Err.Message
			AssertContains(Message, "NUL code unit")
		}
		AssertEqual(false, _TakeNoteNative.FileExists(Directory . "\other"))
	} finally DirDelete(Directory, true)
}
_TNAD_Test("files are probed and created without truncating or cutting a path", _TNAD_Files)

_TNAD_Clock() {
	Before := A_TickCount
	Now := _TakeNoteNative.NowTick()
	Assert(Now >= Before && Now <= A_TickCount, "the job reads the system tick")
	AssertEqual(false, _TakeNoteNative.IsSuspended())
	Suspend(true)
	Seen := _TakeNoteNative.IsSuspended()
	Suspend(false)
	AssertEqual(true, Seen)
}
_TNAD_Test("clock and suspension are the driver's own", _TNAD_Clock)

_TNAD_Schedule() {
	Fired := [0]
	Callback := () => Fired[1] += 1
	try {
		AssertEqual(true, _TakeNoteNative.Schedule(Callback, 300))
		Sleep(30) ; host-bound: the native one-shot timer must not have fired yet
		AssertEqual(0, Fired[1], "the poll waits for its interval")
		Sleep(600) ; host-bound: a native one-shot timer past its delay, fired once
		AssertEqual(1, Fired[1], "one scheduled poll runs once")
		Fired[1] := 0
		_TakeNoteNative.Schedule(Callback, 0)
		Sleep(150) ; host-bound: a native one-shot timer past its delay, fired once
		AssertEqual(1, Fired[1], "a zero delay still runs once")
	} finally SetTimer(Callback, 0)
}
_TNAD_Test("a poll is scheduled once after its delay", _TNAD_Schedule)

_TNAD_Recorder(Calls, Verdict, Kind, Keys, OnlyText) {
	Calls.Push(Kind . "|" . Keys . "|" . OnlyText)
	return Verdict
}

_TNAD_SendGoesThroughTheSender() {
	global _SendHook
	Saved := _SendHook, Calls := []
	try {
		for Verdict in [true, false] {
			_SendHook := _TNAD_Recorder.Bind(Calls, Verdict)
			AssertEqual(Verdict, !!_TakeNoteNative.SendFinal("^{End}{Enter}"), "the sender's verdict is returned")
		}
	} finally _SendHook := Saved
	AssertEqual("SendFinalResult|^{End}{Enter}|0", Calls[1], "the keys are sent as keys, not as text")
}
_TNAD_Test("the final keys go through the driver's sender", _TNAD_SendGoesThroughTheSender)

_TNAD_Diagnostics() {
	global _LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED, _NotifierDisplaySink
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := [_LOGGER_TEST_SINK, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED, _NotifierDisplaySink]
	Lines := [], Notices := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_LOGGER_WARN_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		NotifierSetDisplaySink((Message, Title, Flag) => (Notices.Push(Message . "|" . Flag), true))
		_TakeNoteNative.WarnTimeout("Alpha.txt ahk_exe notepad.exe", "focus")
		_TakeNoteNative.ReportError("private-reason-7")
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_WARN_ENABLED := Saved[2]
		_LOGGER_ERROR_ENABLED := Saved[3], _NotifierDisplaySink := Saved[4]
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	AssertContains(Text, "[TakeNote]")
	AssertContains(Text, "'Alpha.txt ahk_exe notepad.exe'")
	AssertContains(Text, "waiting for focus.")
	AssertContains(Text, "transaction failed: private-reason-7")
	AssertEqual(1, Notices.Length, "the user is told once")
	AssertEqual(t("notify.take_note_failed") . "|19", Notices[1], "as a silent error notice")
}
_TNAD_Test("a missed deadline is logged and a failure is shown", _TNAD_Diagnostics)

_TNAD_OwnWindow() {
	Name := "Adapter" . Random(100000, 999999) . ".txt"
	Window := Gui(, Name . " - Notepad")
	try {
		Window.Show("NA w240 h90")
		Hwnd := Window.Hwnd
		AssertEqual(true, _TakeNoteNative.IsExactWindow(Hwnd, Name))
		AssertEqual(false, _TakeNoteNative.IsExactWindow(Hwnd, "Other" . Name))
		AssertEqual(false, _TakeNoteNative.IsExactWindow(0x7FFFFFF0, Name), "a vanished window is not the note")
		AssertEqual(0, _TakeNoteNative.FindWindow(Name), "another program's window of that title is ignored")
		AssertEqual(true, _TakeNoteNative.Activate(Hwnd))
		AssertTrue(WinWaitActive("ahk_id " . Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000))
		AssertEqual(true, _TakeNoteNative.IsActive(Hwnd))
		AssertEqual(false, _TakeNoteNative.IsActive(0x7FFFFFF0))
		AssertEqual(false, _TakeNoteNative.Activate(0x7FFFFFF0))
		AssertEqual(true, _TakeNoteNative.Maximize(Hwnd))
		AssertEqual(1, WinGetMinMax("ahk_id " . Hwnd))
	} finally Window.Destroy()
}
_TNAD_Test("focus, title and maximize act on the exact window", _TNAD_OwnWindow)

; Starts a private copy of the runtime as Directory\notepad.exe showing Title.
_TNAD_StartNotepad(Directory, Title, &Pid) {
	DirCreate(Directory)
	Exe := Directory . "\notepad.exe", Script := Directory . "\window.ahk", Receipt := Directory . "\hwnd"
	FileCopy(A_AhkPath, Exe, true)
	FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n"
		. 'Window := Gui(, A_Args[1])`nWindow.Show("NA w240 h90")`n'
		. 'FileAppend(Window.Hwnd, A_Args[2] . ".part")`nFileMove(A_Args[2] . ".part", A_Args[2])`n'
		. 'Sleep(60000)`n', Script, "UTF-8")
	Run('"' . Exe . '" /ErrorStdOut "' . Script . '" "' . Title . '" "' . Receipt . '"', Directory, , &Pid)
	Start := A_TickCount
	while !FileExist(Receipt) && A_TickCount - Start < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(20) ; host-bound: polls for the private window receipt
	Assert(FileExist(Receipt), "SETUP: the private window opened")
	return Integer(FileRead(Receipt))
}

_TNAD_Stop(Pid, Directory) {
	if Pid {
		ProcessClose(Pid)
		ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
	}
	loop 50 {
		try {
			DirDelete(Directory, true)
			return
		}
		Sleep(100) ; host-bound: Windows releases the stopped image after its exit
	}
}

_TNAD_FindsTheNotepadWindow() {
	global UIA
	Directory := _TNAD_Directory(), Pid := 0, StorePid := 0
	Name := "Lookup" . Random(100000, 999999) . ".txt"
	Had := IsSet(UIA), Saved := Had ? UIA : 0
	try {
		Hwnd := _TNAD_StartNotepad(Directory . "\classic", Name . " - Notepad", &Pid)
		AssertEqual(Hwnd, _TakeNoteNative.FindWindow(Name))
		AssertEqual(Hwnd, _TakeNoteNative.FindWindow(Name, (Candidate) => Candidate == Hwnd))
		AssertEqual(0, _TakeNoteNative.FindWindow(Name, (*) => false), "a refused window is not found")
		AssertEqual(0, _TakeNoteNative.FindWindow("Absent" . Name))
		UIA := _TNAD_Uia(_TNAD_Root([TargetError("none selected"), TargetError("no tab")]))
		AssertEqual("", _TakeNoteNative.SelectedTab(Hwnd), "a window without tabs is a classic Notepad")
		Store := _TNAD_StartNotepad(Directory . "\WindowsApps\store", "Store" . Name, &StorePid)
		UIA := _TNAD_Uia(_TNAD_Root([TargetError("none selected"), TargetError("no tab")]))
		AssertEqual(0, _TakeNoteNative.SelectedTab(Store), "the packaged Notepad's tabs are not built yet")
		UIA := _TNAD_Uia(_TNAD_Root([TargetError("none selected"), TargetError("no tab")]))
		AssertEqual(0, _TakeNoteNative.SelectedTab(0x7FFFFFF0), "a vanished window has no known tab")
	} finally {
		UIA := Had ? Saved : unset
		if StorePid
			ProcessClose(StorePid)
		if StorePid
			ProcessWaitClose(StorePid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
		_TNAD_Stop(Pid, Directory)
	}
}
_TNAD_Test("the note's window is found by program and title", _TNAD_FindsTheNotepadWindow)

; A scripted UI Automation root: FindFirst answers in order, an error is thrown.
_TNAD_Root(Answers, Seen := 0) {
	Find(Self, Condition) {
		if IsObject(Seen)
			Seen.Push(Condition)
		Answer := Answers.RemoveAt(1)
		if Answer is Error
			throw Answer
		return Answer
	}
	return {FindFirst: Find}
}

_TNAD_Uia(Root, Chromium := 0) {
	FromHandle(Self, Hwnd, CacheRequest := 0, ActivateChromium := true) {
		if IsObject(Chromium)
			Chromium.Push(ActivateChromium)
		if Root is Error
			throw Root
		return Root
	}
	return {ElementFromHandle: FromHandle}
}

_TNAD_SelectedTab() {
	global UIA
	Had := IsSet(UIA), Saved := Had ? UIA : 0
	Window := Gui(, "Tabs")
	try {
		Window.Show("NA w240 h90")
		UIA := unset
		AssertEqual("", _TakeNoteNative.SelectedTab(Window.Hwnd), "without the library no tab is read")
		Seen := []
		Activations := []
		UIA := _TNAD_Uia(_TNAD_Root([{RuntimeId: "42.7"}], Seen), Activations)
		AssertEqual("42.7", _TakeNoteNative.SelectedTab(Window.Hwnd))
		AssertEqual("TabItem", Seen[1].Type)
		AssertEqual(true, Seen[1].SelectionItemIsSelected, "the selected tab is asked for")
		AssertEqual(false, Activations[1], "reading a tab wakes no accessibility tree of its own")
		for Vector in [Error("provider gone"), _TNAD_Root([Error("query refused")]),
			_TNAD_Root([TargetError("none"), {RuntimeId: "other"}]),
			_TNAD_Root([TargetError("none"), Error("tree gone")])] {
			UIA := _TNAD_Uia(Vector)
			AssertEqual(0, _TakeNoteNative.SelectedTab(Window.Hwnd), "an unknown tab is not a classic window")
		}
		Seen := []
		UIA := _TNAD_Uia(_TNAD_Root([TargetError("none"), TargetError("no tab")], Seen))
		AssertEqual("", _TakeNoteNative.SelectedTab(Window.Hwnd))
		AssertEqual("TabItem", Seen[2].Type)
		AssertFalse(Seen[2].HasOwnProp("SelectionItemIsSelected"), "any tab proves a tab strip")
	} finally {
		UIA := Had ? Saved : unset
		Window.Destroy()
	}
}
_TNAD_Test("the selected tab is its runtime id, or unknown", _TNAD_SelectedTab)

_TNAD_Tab(Id, Selected) {
	Pattern := {Select: (Self) => Selected.Push(Id)}
	return {RuntimeId: Id, SelectionItemPattern: Pattern}
}

_TNAD_TabList(Tabs, Seen) {
	FindAll(Self, Condition) {
		Seen.Push(Condition.Type)
		if Tabs is Error
			throw Tabs
		return Tabs
	}
	return {FindAll: FindAll}
}

_TNAD_SelectTab() {
	global UIA
	Had := IsSet(UIA), Saved := Had ? UIA : 0
	try {
		UIA := unset
		AssertEqual(false, _TakeNoteNative.SelectTab(1, "a"))
		Selected := [], Seen := []
		Activations := []
		UIA := _TNAD_Uia(_TNAD_TabList([_TNAD_Tab("a", Selected), _TNAD_Tab("b", Selected)], Seen), Activations)
		AssertEqual(false, _TakeNoteNative.SelectTab(1, 5))
		AssertEqual(false, _TakeNoteNative.SelectTab(1, ""))
		AssertEqual(0, Seen.Length, "no tree is walked for no tab")
		AssertEqual(true, _TakeNoteNative.SelectTab(1, "b"))
		AssertEqual(1, Selected.Length)
		AssertEqual("b", Selected[1], "only the wanted tab is selected")
		AssertEqual("TabItem", Seen[1])
		AssertEqual(false, Activations[1])
		AssertEqual(false, _TakeNoteNative.SelectTab(1, "c"), "a closed tab is reported")
		UIA := _TNAD_Uia(_TNAD_TabList(Error("gone"), Seen))
		AssertEqual(false, _TakeNoteNative.SelectTab(1, "a"))
		Broken := {}
		Broken.DefineProp("RuntimeId", {Get: (Self) => _TNAD_Throw()})
		UIA := _TNAD_Uia(_TNAD_TabList([Broken, _TNAD_Tab("a", Selected)], Seen))
		AssertEqual(false, _TakeNoteNative.SelectTab(1, "a"), "an unreadable tab strip selects nothing")
		AssertEqual(1, Selected.Length)
	} finally UIA := Had ? Saved : unset
}
_TNAD_Throw() {
	throw Error("element gone")
}
_TNAD_Test("a tab is selected by its runtime id only", _TNAD_SelectTab)

; Launching is run in a child whose program resolver names a private recorder in
; place of the system Notepad.
_TNAD_Launch() {
	global _DriverDir
	Directory := _TNAD_Directory()
	try {
		Owner := _DriverProductionFileForSymbol("TakeNoteRequest", _DriverDir)
		AssertThrows(() => _TakeNoteNative.Launch(_TNAD_Counted(Directory)), "a cut path starts nothing")
		Recorder := Directory . "\record.ahk", Receipt := Directory . "\receipt"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n"
			. 'FileAppend(A_Args[2] . "|" . A_Args[3], A_Args[1] . ".part", "UTF-8-RAW")`n'
			. 'FileMove(A_Args[1] . ".part", A_Args[1])`n', Recorder, "UTF-8")
		Note := Directory . "\my note.txt", Child := Directory . "\launch.ahk"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
			. "#Include " . Owner . "`n"
			. "ShellRunner_SystemProgramCommand(Program, Arguments) {`n"
			. ' FileAppend(Arguments, A_Args[4], "UTF-8-RAW")`n'
			. " Quote := Chr(34)`n return Quote . A_AhkPath . Quote . ' ' . Quote . A_Args[1] . Quote . ' '`n"
			. " . Quote . A_Args[2] . Quote . ' ' . Program . ' ' . Arguments`n}`n"
			. 'ExitApp(_TakeNoteNative.Launch(A_Args[3]) == true ? 0 : 3)`n', Child, "UTF-8")
		Given := Directory . "\arguments"
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Child . '" "' . Recorder . '" "' . Receipt . '" "' . Note
			. '" "' . Given . '"')
		AssertEqual(0, Code, "the launch reports its start")
		Start := A_TickCount
		while !FileExist(Receipt) && A_TickCount - Start < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(20) ; host-bound: polls for the recorder receipt
		AssertEqual("notepad.exe|" . Note, FileRead(Receipt, "UTF-8"), "Notepad is given the exact note path")
		AssertEqual('"' . Note . '"', FileRead(Given, "UTF-8"), "the path is enclosed in its quotes")
	} finally _TNAD_Stop(0, Directory)
}
_TNAD_Test("the note is launched in the system Notepad by its exact path", _TNAD_Launch)
