; tests/unit/platform/focus/test_window_info_answers.ahk

; ==============================================================================
; MODULE: Window information over a described Windows
; DESCRIPTION:
; What is asked to name the window in front, and what is answered when a part of
; it cannot be read, is at a bound, or changes meanwhile: a wrong pair of title
; and process would let a private window pass. The described Windows is the one of
; platform/input/test_key_state_layout_calls.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



; Writes Text in the buffer a function was given; answers its length.
_WIAN_Fill(Target, Text) {
	StrPut(Text, Target, "UTF-16")
	return StrLen(Text)
}

; The answer of a Windows whose front window 700 is « Notes » of editor.exe
; (process 4300); Changed(Name, Args) may answer in its place.
_WIAN_Windows(Changed := 0) {
	Answer(Name, Args) {
		if Changed && (Own := Changed.Call(Name, Args)) != ""
			return Own
		switch Name {
			case "GetForegroundWindow": return 700
			case "GetWindowThreadProcessId":
				%Args[4]% := 4300
				return 9
			case "OpenProcess": return 55
			case "QueryFullProcessImageNameW":
				%Args[8]% := _WIAN_Fill(Args[6], "C:\Apps\editor.exe")
				return 1
			case "WaitForSingleObject": return 0x102
			case "CloseHandle": return 1
			case "GetClassNameW": return _WIAN_Fill(Args[4], "NotesClass")
			case "GetWindowTextW": return _WIAN_Fill(Args[4], "Notes")
			default: return 0
		}
	}
	return Answer
}

; Runs Body over a described Windows with a cache of its own.
_WIAN_Over(Changed, Body) {
	Done := 0
	_WIN_WithCache(() => Done := _KSLC_Over(_WIAN_Windows(Changed), Body))
	return Done
}

_WIAN_Raised(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "nothing raised"
}

_WIAN_OneWindow() {
	Asked := [], Path := "C:\Apps\editor.exe"
	Read(Answer) {
		return (Self, Target) => (Asked.Push(Target), Answer)
	}
	Info := _TSCR_With([[WinGetTitle, Read("Notes")], [WinGetProcessName, Read("editor.exe")],
		[WinGetProcessPath, Read(Path)]], () => _WIInfoFromHwnd(5))
	AssertEqual("Notes", Info["windowTitle"])
	AssertEqual("editor.exe", Info["appId"])
	AssertEqual(Path, Info["executablePath"])
	AssertEqual("ahk_id 5", Asked[1])
	_TSCR_With([[WinGetTitle, Read("Notes")]], () => _WIInfoFromHwnd(0))
	AssertEqual("A", Asked[4], "0 is the window in front")
	Rejected := _WIRejectedFocusSnapshot("why")
	AssertEqual(false, Rejected.ok)
	AssertEqual("0 <> <> <> why 0", Rejected.hwnd . " <" . Rejected.process_name . "> <" . Rejected.title . "> <"
		. Rejected.class . "> " . Rejected.failure_reason . " " . Rejected.timed_out, "a refused snapshot names nothing")
}
Test("window info answers: a window is named by its title, process and path (window-info-answers)", _WIAN_OneWindow)

; Asks who the process 4300 is, its path being Text and Windows saying it has
; Length characters.
_WIAN_Identity(Text, Length := StrLen(Text), Known := 1) {
	Changed(Name, Args) {
		if (Name != "QueryFullProcessImageNameW")
			return ""
		_WIAN_Fill(Args[6], Text), %Args[8]% := Length
		return Known
	}
	return _WIAN_Over(Changed, () => _WIAcquireProcessIdentity(4300))
}

_WIAN_ProcessIdentity() {
	Done := _WIAN_Over(0, () => _WIAcquireProcessIdentity(4300))
	AssertEqual("editor.exe 4300 55", Done["answer"].name . " " . Done["answer"].process_id . " " . Done["answer"].process_handle)
	AssertEqual(2, Done["calls"].Length, "the handle stays open")
	AssertEqual("OpenProcess(UInt 1052672 Int 0 UInt 4300 Ptr)", Done["calls"][1])
	AssertEqual("QueryFullProcessImageNameW(Ptr 55 UInt 0 Ptr buf4096 UInt* &2048 Int)", Done["calls"][2])
	Done := _WIAN_Over((Name, Args) => Name == "OpenProcess" ? 0 : "", () => _WIAcquireProcessIdentity(4300))
	AssertEqual(false, Done["answer"])
	AssertEqual(1, Done["calls"].Length, "a process nobody may open is asked nothing")
	AssertEqual("x", _WIAN_Identity("x")["answer"].name, "one character is a path")
	AssertTrue(IsObject(_WIAN_Identity("C:\editor.exe", 2047)["answer"]), "the longest whole path is read")
	; [path, its length, whether Windows knew it]
	for Row in [["C:\editor.exe", 0, 1], ["C:\editor.exe", 2048, 1], ["C:\editor.exe", 13, 0], ["C:\Apps\", 8, 1]] {
		Done := _WIAN_Identity(Row*)
		AssertEqual(false, Done["answer"], "row " . A_Index)
		AssertEqual("CloseHandle(Ptr 55 Int)", Done["calls"][Done["calls"].Length], "its handle is closed, row " . A_Index)
		AssertEqual("", Done["log"], "a handle that closes is no error")
	}
	Refused := (Name, *) => Name == "QueryFullProcessImageNameW" || Name == "CloseHandle" ? 0 : ""
	AssertContains(_WIAN_Over(Refused, () => _WIAcquireProcessIdentity(4300))["log"],
		"[ERROR] [WindowInfo] Could not close a rejected native focus-process handle.")
}
Test("window info answers: a process is named by the end of its path (window-info-answers)", _WIAN_ProcessIdentity)

_WIAN_Handles() {
	Done := _WIAN_Over(0, () => _WIFocusProcessHandleAlive(55))
	AssertEqual(true, Done["answer"])
	AssertEqual("WaitForSingleObject(Ptr 55 UInt 0 UInt)", Done["calls"][1])
	AssertEqual(false, _WIAN_Over((Name, *) => Name == "WaitForSingleObject" ? 0 : "",
		() => _WIFocusProcessHandleAlive(55))["answer"], "a process that ended")
	Done := _WIAN_Over(0, () => _WIFocusProcessHandleAlive(0))
	AssertFalse(Done["answer"])
	AssertEqual(0, Done["calls"].Length, "no handle, no process")
	Done := _WIAN_Over(0, () => _WIFocusCloseProcessHandle(0))
	AssertEqual(true, Done["answer"], "nothing to close is closed")
	AssertEqual(0, Done["calls"].Length)
	AssertEqual(false, _WIAN_Over(_KSLC_Fails, () => _WIFocusCloseProcessHandle(55))["answer"])
}
Test("window info answers: a handle is alive while its process runs (window-info-answers)", _WIAN_Handles)

_WIAN_Debts() {
	Check() {
		Debt := WIFocusProcessCache.cleanup_debt
		AssertEqual(false, _WIFocusQueueProcessCleanupDebt(0), "no handle is no debt")
		AssertEqual(true, _WIFocusQueueProcessCleanupDebt(7))
		AssertEqual(true, _WIFocusQueueProcessCleanupDebt(8))
		AssertEqual(false, _WIFocusQueueProcessCleanupDebt(8), "a debt is owed once")
		AssertEqual(2, Debt.Length)
		AssertEqual(false, _WIFocusRemoveProcessCleanupDebt(9))
		AssertEqual(true, _WIFocusRemoveProcessCleanupDebt(8))
		AssertEqual(1, Debt.Length)
		AssertEqual(7, Debt[1], "only that one is settled")
		WIFocusProcessCache.close_fn := (*) => false
		AssertEqual(true, _WIFocusReleaseProcessHandle(0), "nothing to release waits for no other handle")
		AssertEqual(false, _WIFocusReleaseProcessHandle(8), "a refused close is a debt")
		AssertEqual(2, Debt.Length)
		WIFocusProcessCache.close_fn := (*) => true
		AssertEqual(true, _WIFocusDrainProcessCleanupDebt())
		AssertEqual(0, Debt.Length)
		WIFocusProcessCache.cleanup_draining := true
		AssertEqual(true, _WIFocusDrainProcessCleanupDebt(), "no debt is settled, whoever settles")
	}
	_WIN_WithCache(Check)
}
Test("window info answers: a handle Windows would not close is closed later (window-info-answers)", _WIAN_Debts)

_WIAN_Reset() {
	Check() {
		WIFocusProcessCache.process_id := 4300, WIFocusProcessCache.process_handle := 55
		WIFocusProcessCache.process_name := "editor.exe", WIFocusProcessCache.close_fn := (*) => true
		AssertEqual(true, _WIResetFocusProcessCache())
		AssertEqual("0 0 <>", WIFocusProcessCache.process_id . " " . WIFocusProcessCache.process_handle . " <"
			. WIFocusProcessCache.process_name . ">")
	}
	_WIN_WithCache(Check)
}
Test("window info answers: a reset forgets the process (window-info-answers)", _WIAN_Reset)

; Reads the process 4300 with this cache and these answers.
_WIAN_Read(Cached, Acquired, Alive := (*) => true, Close := (*) => true, ProcessId := 4300) {
	Result := Map("asked", 0, "closed", [], "answer", "unset")
	Acquire(Id) {
		Result["asked"] += 1
		return Acquired
	}
	Run() {
		for Name, Value in Cached
			WIFocusProcessCache.%Name% := Value
		WIFocusProcessCache.acquire_fn := Acquire, WIFocusProcessCache.alive_fn := Alive
		WIFocusProcessCache.close_fn := (Handle) => (Result["closed"].Push(Handle), Close.Call(Handle))
		Result["log"] := _INTS_LogOf(() => Result["answer"] := _WIReadProcessIdentityCached(ProcessId))
	}
	_WIN_WithCache(Run)
	return Result
}

_WIAN_CachedIdentity() {
	Cached := Map("process_id", 4300, "process_name", "cached.exe", "process_handle", 55)
	Fresh := {name: "fresh.exe", process_id: 4300, process_handle: 9}
	Done := _WIAN_Read(Cached, Fresh)
	AssertEqual("cached.exe", Done["answer"].name)
	AssertEqual(0, Done["asked"], "a live process is asked once")
	Unnamed := Cached.Clone(), Unnamed["process_name"] := ""
	AssertEqual("fresh.exe", _WIAN_Read(Unnamed, Fresh)["answer"].name, "a process without a name was not read")
	Done := _WIAN_Read(Cached, {name: "zero.exe", process_id: 0, process_handle: 9}, , , 0)
	AssertEqual(false, Done["answer"], "0 is no process")
	AssertEqual(0, Done["asked"])
	; Another reader changes the cache while Windows says whether the process lives.
	for Name, Value in Map("process_id", 1, "process_name", "other.exe", "process_handle", 77, "cleanup_debt", [88]) {
		Change(Property, New, *) {
			WIFocusProcessCache.%Property% := New
			return true
		}
		AssertEqual(false, _WIAN_Read(Cached, Fresh, Change.Bind(Name, Value))["answer"], "changed: " . Name)
	}
	Owing(*) {
		WIFocusProcessCache.cleanup_debt.Push(88)
		return false
	}
	Done := _WIAN_Read(Cached, Fresh, Owing)
	AssertEqual(false, Done["answer"], "no process is opened while a handle is owed")
	AssertEqual(0, Done["asked"])
}
Test("window info answers: a remembered process answers while nothing changed (window-info-answers)",
	_WIAN_CachedIdentity)

_WIAN_AcquiredIdentity() {
	; What was acquired, and the handle to give back.
	Rows := [[false, ""], [{}, ""], [{name: "a.exe", process_id: 4300}, ""], [{name: "a.exe", process_handle: 9}, 9],
		[{process_id: 4300, process_handle: 9}, 9], [{name: "a.exe", process_id: 1, process_handle: 9}, 9],
		[{name: "", process_id: 4300, process_handle: 9}, 9], [{name: "a.exe", process_id: 4300, process_handle: 0}, ""]]
	for Row in Rows {
		Done := _WIAN_Read(Map(), Row[1])
		AssertEqual(false, Done["answer"], "row " . A_Index)
		AssertEqual(Row[2] == "" ? 0 : 1, Done["closed"].Length, "row " . A_Index)
		AssertEqual("", Done["log"], "row " . A_Index)
	}
	Refuse := (*) => false
	Text := _WIAN_Read(Map(), Rows[7][1], , Refuse)["log"]
	AssertContains(Text, "[ERROR] [WindowInfo] Could not close a rejected focus-process handle.")
	; The window changes while Windows is asked: the answer is for nobody, its handle is closed.
	Late := {name: "late.exe", process_id: 4300, process_handle: 9}
	Late.DefineProp("name", {Get: (*) => (WIFocusProcessCache.generation += 1, "late.exe")})
	Done := _WIAN_Read(Map(), Late, , Refuse)
	AssertEqual(false, Done["answer"], "a superseded process is not the focused one")
	AssertContains(Done["log"], "[ERROR] [WindowInfo] Could not close a superseded focus-process handle.")
	Old := Map("process_id", 1, "process_name", "old.exe", "process_handle", 55)
	Fresh := {name: "fresh.exe", process_id: 4300, process_handle: 9}
	Done := _WIAN_Read(Old, Fresh)
	AssertEqual("fresh.exe", Done["answer"].name)
	AssertEqual(1, Done["closed"].Length)
	AssertEqual(55, Done["closed"][1], "the previous process is let go")
	Done := _WIAN_Read(Old, Fresh, , Refuse)
	AssertEqual(false, Done["answer"])
	AssertContains(Done["log"], "[ERROR] [WindowInfo] Could not close the previous focus-process handle.")
	Old["process_handle"] := 9
	AssertEqual(0, _WIAN_Read(Old, Fresh)["closed"].Length, "a handle given again is still in use")
}
Test("window info answers: an incomplete process is refused and its handle closed (window-info-answers)",
	_WIAN_AcquiredIdentity)

; The remembered process and the owed handles are only touched uninterrupted.
_WIAN_Uninterrupted() {
	Open := []
	Watch(Name) {
		Value := WIFocusProcessCache.%Name%
		Note() {
			if !A_IsCritical
				Open.Push(Name)
		}
		WIFocusProcessCache.DefineProp(Name, {Get: (Self) => (Note(), Value), Set: (Self, New) => (Note(), Value := New)})
	}
	Check() {
		Names := ["process_id", "process_handle", "process_name", "generation", "cleanup_debt", "cleanup_draining"]
		WIFocusProcessCache.acquire_fn := (Id) => {name: "a.exe", process_id: Id, process_handle: Id + 1}
		WIFocusProcessCache.close_fn := (*) => true, WIFocusProcessCache.alive_fn := (*) => true
		try {
			for Name in Names
				Watch(Name)
			for ProcessId in [4300, 4300, 4400]
				AssertEqual("a.exe", _WIReadProcessIdentityCached(ProcessId).name)
			_WIResetFocusProcessCache()
		} finally {
			for Name in Names
				WIFocusProcessCache.DefineProp(Name, {Value: 0})
		}
	}
	_WIN_WithCache(Check)
	AssertEqual(0, Open.Length, "touched interruptibly: " . (Open.Length ? Open[1] : "nothing"))
}
Test("window info answers: the remembered process changes in one step (window-info-answers)", _WIAN_Uninterrupted)

_WIAN_ClassNames() {
	Read(Length) {
		return _WIAN_Over((Name, Args) => Name == "GetClassNameW" ? (_WIAN_Fill(Args[4], "NotesClass"), Length) : "",
			() => _WIReadClassNameLocal(700))
	}
	Done := Read(10)
	AssertEqual("NotesClass", Done["answer"])
	AssertEqual("GetClassNameW(Ptr 700 Ptr buf512 Int 256 Int)", Done["calls"][1])
	AssertEqual("N", Read(1)["answer"])
	Assert(Read(254)["answer"] is String, "the longest whole name is read")
	for Length in [0, 255, 256]
		AssertEqual(false, Read(Length)["answer"], "a class of " . Length . " characters may be cut")
}
Test("window info answers: a class name is read whole or refused (window-info-answers)", _WIAN_ClassNames)

_WIAN_AskedCaption() {
	Read(Timeout, Sent, Length := 5) {
		Changed(Name, Args) {
			if (Name != "SendMessageTimeoutW")
				return ""
			_WIAN_Fill(Args[8], "Notes")
			%Args[14]% := Length
			return Sent
		}
		return _WIAN_Over(Changed, () => _WIReadTitleBounded(700, Timeout))
	}
	Done := Read(50, 1)
	AssertEqual("SetLastError(UInt 0)", Done["calls"][1])
	AssertEqual("SendMessageTimeoutW(Ptr 700 UInt 13 UPtr 4096 Ptr buf8192 UInt 35 UInt 5 UPtr* &0 Ptr)", Done["calls"][2],
		"the wait is bounded whatever the caller asks")
	AssertEqual("1 Notes 0", _WIAN_Caption(Done["answer"]))
	AssertContains(Read(1, 1)["calls"][2], "UInt 35 UInt 1 ", "a shorter wait is kept")
	AssertEqual("0  1", _WIAN_Caption(Read(5, 0)["answer"]), "a window that does not answer has no title")
	AssertEqual("0  0", _WIAN_Caption(Read(5, 1, 4095)["answer"]))
	for Row in [["x", "a positive number"], [0, "a positive number"], [-1, "a positive number"], [0.2, "rounds below one millisecond"]] {
		Prefix := "ValueError: Focus title timeout " . (A_Index == 4 ? "" : "must be ")
		AssertEqual(Prefix . Row[2], _WIAN_Raised(_WIReadTitleBounded.Bind(700, Row[1])))
		AssertEqual(Prefix . Row[2], _WIAN_Raised(WICaptureBoundedFocusSnapshot.Bind(Row[1])))
	}
}
_WIAN_Caption(Read) {
	return Read.ok . " " . Read.title . " " . Read.timed_out
}
Test("window info answers: a caption asked of its window has a deadline (window-info-answers)", _WIAN_AskedCaption)

_WIAN_KeptCaption() {
	Read(Length, Error) {
		return _WIAN_Over((Name, Args) => Name == "GetWindowTextW" ? (_WIAN_Fill(Args[4], "Notes"), Length)
			: Name == "GetLastError" ? Error : "", () => _WIReadForegroundTitleLocal(700))
	}
	Done := Read(5, 0)
	AssertEqual("SetLastError(UInt 0)", Done["calls"][1], "an older error is not this one's")
	AssertEqual("GetWindowTextW(Ptr 700 Ptr buf8192 Int 4096 Int)", Done["calls"][2])
	; [length, Windows error, read, title]
	for Row in [[5, 0, 1, "Notes"], [5, 5, 1, "Notes"], [1, 0, 1, "N"], [1, 5, 1, "N"], [0, 0, 1, ""], [0, 5, 0, ""],
			[0, 1, 0, ""], [-1, 0, 0, ""], [4095, 0, 0, ""]] {
		Answer := Read(Row[1], Row[2])["answer"]
		AssertEqual(Row[3] . " " . Row[4] . " 0", _WIAN_Caption(Answer), "row " . A_Index)
	}
	AssertEqual(true, Read(4094, 0)["answer"].ok)
}
Test("window info answers: a caption Windows keeps is read whole or refused (window-info-answers)", _WIAN_KeptCaption)

; A snapshot of the described window; Changed as for _WIAN_Windows.
_WIAN_Snapshot(Changed := 0) {
	Shot := _WIAN_Over(Changed, () => WICaptureBoundedFocusSnapshot())["answer"]
	return Shot.ok . " " . Shot.hwnd . " " . Shot.process_name . " " . Shot.title . " " . Shot.class . " <"
		. Shot.failure_reason . "> " . Shot.timed_out
}

_WIAN_Snapshots() {
	AssertEqual("1 700 editor.exe Notes NotesClass <> 0", _WIAN_Snapshot())
	; Answers Value to the Turn-th question named Asked.
	Once(Asked, Turn, Value) {
		Count := 0
		return (Name, Args) => Name == Asked && ++Count == Turn ? Value : ""
	}
	; Names Id as the window's process at the Turn-th question, on the thread 9.
	Owner(Turn, Id) {
		Count := 0
		Answer(Name, Args) {
			if (Name != "GetWindowThreadProcessId" || ++Count != Turn)
				return ""
			if Id
				%Args[4]% := Id
			return 9
		}
		return Answer
	}
	; [what is different, the reason given]
	Rows := [[Once("GetForegroundWindow", 1, 0), "no_foreground_window"], [Once("GetWindowThreadProcessId", 1, 0), "window_closed"],
		[Owner(1, 0), "window_closed"], [Once("OpenProcess", 1, 0), "process_unavailable"],
		[Once("GetClassNameW", 1, 0), "class_unavailable"], [Once("GetWindowTextW", 1, -1), "title_unavailable"],
		[Once("GetForegroundWindow", 2, 701), "focus_changed"], [Once("GetWindowThreadProcessId", 2, 0), "focus_changed"],
		[Owner(2, 4301), "focus_changed"], [Owner(2, 0), "focus_changed"],
		[(Name, *) => Name == "GetClassNameW" ? _KSLC_Fails() : "", "native_error"]]
	for Row in Rows
		AssertEqual("0 0    <" . Row[2] . "> 0", _WIAN_Snapshot(Row[1]), "row " . A_Index)
	; The first process has the number 1, and nobody names one at the end.
	Questions := 0
	First(Name, Args) {
		if (Name != "GetWindowThreadProcessId")
			return ""
		if (++Questions == 1)
			%Args[4]% := 1
		return 9
	}
	AssertEqual("0 0    <focus_changed> 0", _WIAN_Snapshot(First))
}
Test("window info answers: a snapshot is whole or says what is missing (window-info-answers)", _WIAN_Snapshots)

_WIAN_InterruptibleSnapshot() {
	Critical_ := []
	Watch(Name, Args) {
		if (Name == "GetWindowTextW")
			Critical_.Push(A_IsCritical ? 1 : 0)
		return ""
	}
	After := []
	Inside() {
		Previous := Critical("On")
		try {
			WICaptureBoundedFocusSnapshot()
			After.Push(A_IsCritical ? 1 : 0)
		} finally Critical(Previous)
	}
	_WIAN_Over(Watch, Inside)
	AssertEqual(0, Critical_[1], "a hook is not kept waiting while a window is read")
	AssertEqual(1, After[1], "the caller gets its own state back")
	_WIAN_Over(Watch, () => (WICaptureBoundedFocusSnapshot(), After.Push(A_IsCritical ? 1 : 0)))
	AssertEqual(0, After[2])
}
Test("window info answers: a snapshot can be interrupted (window-info-answers)", _WIAN_InterruptibleSnapshot)

_WIAN_FocusedControl() {
	Token(Focus, Active, Known := 1) {
		Changed(Name, Args) {
			if (Name != "GetGUIThreadInfo")
				return ""
			NumPut("Ptr", Active, Args[4], 8), NumPut("Ptr", Focus, Args[4], 16)
			return Known
		}
		return _WIAN_Over(Changed, WIGetFocusedControlToken)
	}
	Done := Token(31, 30)
	AssertEqual(31, Done["answer"])
	AssertContains(Done["calls"][1], "GetGUIThreadInfo(UInt 0 Ptr buf72,0=72", "the thread in front is asked")
	AssertEqual(30, Token(0, 30)["answer"], "a window without a focused control answers for it")
	Done := Token(0, 0)
	AssertEqual(700, Done["answer"])
	AssertEqual("GetForegroundWindow(Ptr)", Done["calls"][2])
	AssertEqual(700, Token(31, 30, 0)["answer"])
	AssertEqual(0, _WIAN_Over(_KSLC_Fails, WIGetFocusedControlToken)["answer"], "0 is unknown")
}
Test("window info answers: the focused control is named, else its window (window-info-answers)", _WIAN_FocusedControl)

_WIAN_Refusals() {
	Fails := (*) => _TSAR_Fails("gone")
	Info := _TSCR_With([[_WIInfoFromHwnd, Fails]], WIGetFocused)
	AssertEqual(4, Info.Count, "no window is an empty one")
	AssertEqual("", Info["appId"])
	AssertEqual(700, _WIAN_Over(0, WIGetForegroundHwnd)["answer"])
	AssertEqual(0, _WIAN_Over(_KSLC_Fails, WIGetForegroundHwnd)["answer"])
	AssertEqual("0  0", _WIAN_Caption(_TSCR_With([[_WIReadForegroundTitleLocal, Fails]], () => WIReadWindowTitle(5))))
	AssertEqual("", _TSCR_With([[WinGetProcessName, Fails]], () => WIGetProcessName(5)))
	Done := _WIAN_Over(0, () => WIInstallEventHook(0x800C, 77))
	AssertEqual("SetWinEventHook(UInt 32780 UInt 32780 Ptr 0 Ptr 77 UInt 0 UInt 0 UInt 0 Ptr)", Done["calls"][1],
		"every process and thread is heard, on this one")
}
Test("window info answers: what cannot be read is empty (window-info-answers)", _WIAN_Refusals)

_WIAN_EveryWindow() {
	Describe(Self, Hwnd) {
		if (Hwnd == 2)
			throw TargetError("closed")
		return Map("appId", Hwnd == 3 ? "" : "app" . Hwnd . ".exe")
	}
	Found := []
	Text := _INTS_LogOf(() => _TSCR_With([[WinGetList, (*) => [1, 2, 3, 4]], [_WIInfoFromHwnd, Describe]],
		() => Found := WIGetAll()))
	AssertEqual(2, Found.Length, "a window without a process is no application")
	AssertEqual("app1.exe", Found[1]["appId"])
	AssertEqual("app4.exe", Found[2]["appId"], "a window that closes hides no other")
	AssertContains(Text, "[DEBUG] [WindowInfo] WIGetAll: skipped ahk_id 2: closed.")
	AssertEqual(4, ADAPTER_WINDOW_INFO["getFocused"].Call().Count)
	Assert(ADAPTER_WINDOW_INFO["getAll"].Call() is Array)
}
Test("window info answers: every window with a process is listed (window-info-answers)", _WIAN_EveryWindow)

_WIAN_RefusedIdentity() {
	Throws(*) {
		throw OSError(5)
	}
	_WIN_WithCache(Read)
	Read() {
		WIFocusProcessCache.acquire_fn := Throws
		AssertEqual(false, _WIReadProcessIdentityCached(4300), "a process Windows refuses to open has no name")
		AssertEqual(0, WIFocusProcessCache.process_handle)
	}
	Unnamed := {name: "", process_id: 4300, process_handle: 9}
	Done := _WIAN_Read(Map(), Unnamed)
	AssertEqual(false, Done["answer"])
	AssertEqual("", Done["log"], "control: a rejected handle that closes is no error")
	Done := _WIAN_Read(Map(), Unnamed, , (*) => false)
	AssertEqual(false, Done["answer"])
	AssertContains(Done["log"], "Could not close a rejected focus-process handle.")
}
Test("window info: a process that cannot be named is not cached (window-info-answers)", _WIAN_RefusedIdentity)
