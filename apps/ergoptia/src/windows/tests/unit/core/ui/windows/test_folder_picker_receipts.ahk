; tests/unit/core/ui/windows/test_folder_picker_receipts.ahk

; ==============================================================================
; MODULE: Folder Picker Receipt Tests
; DESCRIPTION:
; The parts of the folder picker around its native dialog: the root and initial
; folder notation, the dialog flags, what the dialog callback may claim, close
; or refuse, how each acquired resource is given back, and the window primitives
; on a real window. No dialog is opened.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\timers_due.ahk

; A native boundary that records every call and answers what a test sets.
class _FPR_Port {
	__New() {
		this.Events := []
		this.ComStatus := 0, this.RootStatus := 0, this.RootPidl := 101
		this.Claims := true, this.Captions := true, this.Closes := true, this.Owns := true
		this.Alive := true, this.Matches := true, this.Selection := 202, this.Path := "C:\picked"
		this.FailFree := 0, this.FailCom := false, this.CloseError := ""
		this.OnBrowse := 0, this.Info := Map()
	}
	Log(Text) => this.Events.Push(Text)
	Text() => ArrayJoin(this.Events, "|")
	ProcessId() => 11
	ThreadId() => 12
	InitCom() => (this.Log("com+"), this.ComStatus)
	ReleaseCom() {
		this.Log("com-")
		if this.FailCom
			throw Error("com refused")
	}
	ExistsWindow(Hwnd) => this.Alive
	MatchesWindow(Hwnd, ProcessId, ThreadId) => this.Matches && ProcessId == 11 && ThreadId == 12
	OwnsWindow(Hwnd, Cookie) => this.Owns
	ClaimWindow(Hwnd, Cookie) => (this.Log("claim " . Hwnd), this.Claims)
	SetCaption(Hwnd, Caption) => (this.Log("caption " . Caption), this.Captions)
	SetInitial(Hwnd, Initial) => this.Log("initial " . Initial)
	Close(Hwnd) {
		this.Log("close " . Hwnd)
		if (this.CloseError != "")
			throw Error(this.CloseError)
		return this.Closes
	}
	ParseRoot(Path, &Pidl) {
		this.Log("root " . Path)
		Pidl := this.RootPidl
		return this.RootStatus
	}
	FreePidl(Pidl) {
		this.Log("free " . Pidl)
		if (this.FailFree == Pidl)
			throw Error("free refused")
	}
	MakeCallback(Function) => (this.Log("callback+"), 303)
	FreeCallback(Address) => this.Log("callback- " . Address)
	Browse(Info) {
		this.Log("browse")
		this.Info := Map("owner", NumGet(Info, 0, "Ptr"), "root", NumGet(Info, A_PtrSize, "Ptr"),
			"display", NumGet(Info, A_PtrSize * 2, "Ptr"), "body", StrGet(NumGet(Info, A_PtrSize * 3, "Ptr"), "UTF-16"),
			"flags", NumGet(Info, A_PtrSize * 4, "UInt"), "callback", NumGet(Info, A_PtrSize * 5, "Ptr"),
			"cookie", NumGet(Info, A_PtrSize * 6, "Ptr"))
		this.Alive := false
		return this.Selection
	}
	PathFromPidl(Pidl) => (this.Log("path " . Pidl), this.Path)
}

_FPR_State(Port) {
	return { Native: Port, Process: 11, Thread: 12, Cookie: Buffer(A_PtrSize, 0), Active: true, Window: 0,
		Failure: 0, Caption: "Caption", Initial: "C:\start", SelectedPidl: 0, RootPidl: 0, Callback: 0,
		CallbackFunction: 0, ComOwned: false }
}

; The message of the error Action throws, "" when it throws none.
_FPR_Refusal(Action) {
	try Action()
	catch as Err
		return Err.Message
	return ""
}

_FPR_PathNotation() {
	for Row in [
		["", "", ""],
		["C:\root", "C:\root", ""],
		["C:\root*C:\start", "C:\root", "C:\start"],
		["C:\root *C:\start", "C:\root", "C:\start"],
		["C:\root`t*C:\start", "C:\root", "C:\start"],
		["C:\root  *C:\start", "C:\root ", "C:\start"],
		["C:\root ", "C:\root ", ""],
		["*C:\start", "", "C:\start"],
		["  *C:\start", "", "C:\start"],
		[" `t ", "", ""],
		["A*B*C", "A", "B*C"]
	] {
		Paths := _Ui_FolderPaths(Row[1])
		AssertEqual(Row[2], Paths.Root, "the root of <" . Row[1] . ">")
		AssertEqual(Row[3], Paths.Initial, "the initial folder of <" . Row[1] . ">")
	}
}
Test("folder picker: the root and the initial folder part at the first asterisk (folder-picker-receipts)", _FPR_PathNotation)

_FPR_DialogFlags() {
	for Options, Expected in Map(0, 0x240, 1, 0x40, 2, 0x250, 3, 0x50, 4, 0x200, 5, 0, 6, 0x210, 7, 0x10) {
		Port := _FPR_Port()
		AssertEqual("C:\picked", _Ui_FolderSelect("", Options, "Body", "Caption", 0, Port))
		AssertEqual(Expected, Port.Info["flags"], "the dialog flags of option " . Options)
	}
	Port := _FPR_Port()
	_Ui_FolderSelect("C:\root", 0, "Body", "Caption", 55, Port)
	AssertEqual(55, Port.Info["owner"], "the owner the caller named")
	AssertEqual(101, Port.Info["root"], "the parsed root")
	AssertEqual("Body", Port.Info["body"])
	AssertEqual(303, Port.Info["callback"])
	AssertTrue(Port.Info["display"] != 0 && Port.Info["cookie"] != 0, "the dialog gets a name buffer and its cookie")
	AssertEqual("com+|root C:\root|callback+|browse|path 202|free 202|free 101|callback- 303|com-", Port.Text())
	Port := _FPR_Port()
	_Ui_FolderSelect("", 0, "Body", "Caption", 0, Port)
	AssertEqual(0, Port.Info["root"], "no root is the desktop")
	AssertEqual("com+|callback+|browse|path 202|free 202|callback- 303|com-", Port.Text(), "nothing is parsed for it")
}
Test("folder picker: the options and the owner reach the dialog (folder-picker-receipts)", _FPR_DialogFlags)

_FPR_ArgumentRefusals() {
	Text := "Native folder text must be a string without a NUL"
	Bits := "Native folder options must contain only the three supported bits"
	Owner := "The native folder owner must be an explicit HWND or zero"
	Nul := "a" . Chr(0) . "b"
	for Row in [
		[1, 0, "Body", "Caption", 0, Text], ["", 0, 1, "Caption", 0, Text], ["", 0, "Body", 1, 0, Text],
		["", -1, "Body", "Caption", 0, Bits], ["", 8, "Body", "Caption", 0, Bits], ["", "x", "Body", "Caption", 0, Bits],
		["", 0, "Body", "Caption", -1, Owner], ["", 0, "Body", "Caption", "x", Owner]
	] {
		Port := _FPR_Port()
		AssertEqual(Row[6], _FPR_Refusal(_Ui_FolderSelect.Bind(Row[1], Row[2], Row[3], Row[4], Row[5], Port)))
		AssertEqual("", Port.Text(), "a refused argument acquires nothing")
	}
	for Native in [5, ""]
		AssertEqual("The native folder ABI owner must be an object or default zero",
			_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 0, Native)))
	Port := _FPR_Port()
	Port.Matches := false
	AssertEqual("The native folder owner belongs to another window context",
		_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 9, Port)))
	AssertEqual("", Port.Text())
}
Test("folder picker: invalid arguments are refused before any acquisition (folder-picker-receipts)", _FPR_ArgumentRefusals)

_FPR_AcquisitionRefusals() {
	Port := _FPR_Port()
	Port.ComStatus := 1
	AssertEqual("C:\picked", _Ui_FolderSelect("", 0, "Body", "Caption", 0, Port), "an apartment already entered is usable")
	AssertTrue(InStr(Port.Text(), "|com-") > 0, "and is left once")
	Port := _FPR_Port()
	Port.ComStatus := -5
	AssertEqual("The native folder picker could not acquire its COM apartment: -5",
		_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 0, Port)))
	AssertEqual("com+", Port.Text(), "a refused apartment is never left")
	for Row in [[7, 101, "com+|root C:\r|free 101|com-"], [0, 0, "com+|root C:\r|com-"]] {
		Port := _FPR_Port()
		Port.RootStatus := Row[1], Port.RootPidl := Row[2]
		AssertEqual("The native folder navigation root could not be resolved: " . Row[1],
			_FPR_Refusal(_Ui_FolderSelect.Bind("C:\r", 0, "Body", "Caption", 0, Port)))
		AssertEqual(Row[3], Port.Text(), "only what was acquired is given back")
	}
	Port := _FPR_Port()
	Port.Path := 5
	AssertEqual("The native folder picker returned a non-string filesystem path",
		_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 0, Port)))
	Port := _FPR_Port()
	Port.FailCom := true
	AssertEqual("Native folder ownership settlement failed: COM: com refused",
		_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 0, Port)), "a refused release is reported")
	Port := _FPR_Port()
	Port.Path := 5, Port.FailFree := 202
	AssertEqual("The native folder picker returned a non-string filesystem path | settlement SelectedPidl: free refused",
		_FPR_Refusal(_Ui_FolderSelect.Bind("", 0, "Body", "Caption", 0, Port)), "both failures are told")
	Port := _FPR_Port()
	Port.Selection := 0
	AssertEqual("", _Ui_FolderSelect("", 0, "Body", "Caption", 0, Port), "a cancelled dialog selects nothing")
	AssertFalse(InStr(Port.Text(), "path"), "and no path is asked")
}
Test("folder picker: each refusal gives back what was acquired (folder-picker-receipts)", _FPR_AcquisitionRefusals)

_FPR_CallbackInitialises() {
	Port := _FPR_Port(), State := _FPR_State(Port)
	AssertEqual(0, _Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr))
	AssertEqual("claim 77|caption Caption|initial C:\start", Port.Text())
	AssertEqual(77, State.Window)
	AssertEqual(1, _Ui_FolderCallback(State, 77, 4, 0, State.Cookie.Ptr), "an invalid typed path keeps the dialog open")
	AssertEqual(0, _Ui_FolderCallback(State, 77, 2, 0, State.Cookie.Ptr), "a selection change needs no answer")
	AssertEqual(0, State.Failure)
	AssertEqual(0, _Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr))
	AssertEqual("The native folder window was initialized twice", State.Failure.Message)
	Port := _FPR_Port(), State := _FPR_State(Port)
	State.Initial := ""
	_Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr)
	AssertEqual("claim 77|caption Caption", Port.Text(), "no initial folder, no selection")
	Port := _FPR_Port(), State := _FPR_State(Port)
	State.Active := false
	AssertEqual(0, _Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr))
	AssertEqual("", Port.Text(), "a retired invocation claims nothing")
	State.Active := true, State.Failure := Error("earlier")
	_Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr)
	AssertEqual("", Port.Text(), "nor does a failed one")
}
Test("folder picker: the dialog is claimed and titled once (folder-picker-receipts)", _FPR_CallbackInitialises)

_FPR_CallbackBeforeTheDialog() {
	Port := _FPR_Port()
	Answers := []
	; A foreign receipt: an open invocation would refuse it and fail the choice.
	MakeEarly(This, Function) {
		Answers.Push(Function.Call(77, 1, 0, 0))
		return 303
	}
	Port.DefineProp("MakeCallback", { Call: MakeEarly })
	AssertEqual("C:\picked", _Ui_FolderSelect("", 0, "Body", "Caption", 0, Port), "the choice still succeeds")
	AssertEqual("0", ArrayJoin(Answers, ","), "the early message was sent and got no answer")
	AssertEqual("com+|browse|path 202|free 202|callback- 303|com-", Port.Text(), "and claimed no window")
}
Test("folder picker: a message before the dialog opens is ignored (folder-picker-receipts)", _FPR_CallbackBeforeTheDialog)

; One refusal of the callback: the state changes Prepare makes, the message sent,
; the failure kept and what the boundary was asked.
_FPR_CallbackRefusal(Prepare, Message, Expected, Events) {
	Port := _FPR_Port(), State := _FPR_State(Port)
	Prepare(Port, State)
	AssertEqual(0, _Ui_FolderCallback(State, 77, Message, 0, State.Cookie.Ptr))
	AssertEqual(Expected, State.Failure.Message)
	AssertEqual(Events, Port.Text())
}

_FPR_CallbackRefusals() {
	_FPR_CallbackRefusal((P, S) => P.Matches := false, 1, "The native folder callback does not own this window", "")
	_FPR_CallbackRefusal((P, S) => P.Claims := false, 1,
		"The native folder callback could not claim its exact window", "claim 77")
	_FPR_CallbackRefusal((P, S) => P.Captions := false, 1,
		"The native folder window refused its shared caption", "claim 77|caption Caption|close 77")
	_FPR_CallbackRefusal((P, S) => P.Owns := false, 1,
		"The native folder caption lost its exact window lease", "claim 77|caption Caption")
	_FPR_CallbackRefusal((P, S) => S.Window := 78, 4,
		"Folder validation does not own the initialized window", "close 78")
	_FPR_CallbackRefusal((P, S) => (P.Captions := false, P.Closes := false), 1,
		"The native folder window refused its shared caption | The refused native folder window could not be closed",
		"claim 77|caption Caption|close 77")
	_FPR_CallbackRefusal((P, S) => (P.Captions := false, P.CloseError := "close broke"), 1,
		"The native folder window refused its shared caption | close broke", "claim 77|caption Caption|close 77")
}
Test("folder picker: a refused callback closes only its own window (folder-picker-receipts)", _FPR_CallbackRefusals)

_FPR_SettlesEverything() {
	Port := _FPR_Port(), State := _FPR_State(Port)
	Port.Alive := false
	State.Window := 77, State.SelectedPidl := 202, State.RootPidl := 101, State.Callback := 303
	State.CallbackFunction := (*) => 0, State.ComOwned := true
	Port.FailFree := 202
	Failures := _Ui_FolderSettle(State)
	AssertEqual(1, Failures.Length)
	AssertEqual("SelectedPidl: free refused", Failures[1])
	AssertEqual("free 202|free 101|callback- 303|com-", Port.Text(), "one refusal does not keep the others")
	AssertEqual("202,0,0,0,0,0", State.SelectedPidl . "," . State.RootPidl . "," . State.Callback . ","
		. State.CallbackFunction . "," . State.ComOwned . "," . State.Active, "only the refused resource stays owned")
	Port.FailFree := 0, Port.Events := []
	AssertEqual(0, _Ui_FolderSettle(State).Length)
	AssertEqual("free 202", Port.Text(), "a second settlement gives back only what was kept")
}
Test("folder picker: a refused release keeps only its own resource (folder-picker-receipts)", _FPR_SettlesEverything)

_FPR_LiveDialogKeepsItsMemory() {
	for Row in [
		[(P) => 0, "close 77", 1, ""],
		[(P) => P.Closes := false, "close 77", 2, "the exact unfinished folder modal refused cancellation"],
		[(P) => P.CloseError := "close broke", "close 77", 2, "unfinished cancellation: close broke"],
		[(P) => P.Owns := false, "", 1, ""],
		[(P) => P.Matches := false, "", 1, ""]
	] {
		Port := _FPR_Port(), State := _FPR_State(Port)
		State.Window := 77, State.RootPidl := 101
		Row[1].Call(Port)
		Failures := _Ui_FolderSettle(State)
		AssertEqual(Row[2], Port.Text(), "only the exact window is asked to close")
		AssertEqual(Row[3], Failures.Length)
		if (Row[4] != "")
			AssertEqual(Row[4], Failures[1])
		AssertEqual("the native folder modal did not acknowledge window retirement", Failures[Failures.Length])
		AssertEqual(101, State.RootPidl, "memory a live dialog may read is kept")
		AssertEqual(0, State.Active)
	}
}
Test("folder picker: a dialog still open keeps its memory (folder-picker-receipts)", _FPR_LiveDialogKeepsItsMemory)

; The real window primitives, on a hidden window of this test.
_FPR_NativeWindowPrimitives() {
	Native := _Ui_FolderNative
	Window := Gui()
	Hwnd := Window.Hwnd
	try {
		AssertEqual(DllCall("GetCurrentProcessId", "UInt"), Native.ProcessId())
		AssertEqual(DllCall("GetCurrentThreadId", "UInt"), Native.ThreadId())
		AssertTrue(Native.ExistsWindow(Hwnd))
		AssertFalse(Native.ExistsWindow(0))
		AssertTrue(Native.MatchesWindow(Hwnd, Native.ProcessId(), Native.ThreadId()))
		AssertFalse(Native.MatchesWindow(Hwnd, Native.ProcessId() + 1, Native.ThreadId()), "another process")
		AssertFalse(Native.MatchesWindow(Hwnd, Native.ProcessId(), Native.ThreadId() + 1), "another thread")
		AssertFalse(Native.MatchesWindow(0, 0, 0), "no window matches nothing")
		AssertFalse(Native.OwnsWindow(Hwnd, 4242), "a window is owned once claimed")
		AssertTrue(Native.ClaimWindow(Hwnd, 4242))
		AssertTrue(Native.OwnsWindow(Hwnd, 4242))
		AssertFalse(Native.OwnsWindow(Hwnd, 4243))
		AssertFalse(Native.ClaimWindow(Hwnd, 4243), "a claimed window is not claimed again")
		AssertTrue(Native.OwnsWindow(Hwnd, 4242), "and keeps its first owner")
		DllCall("RemovePropW", "Ptr", Hwnd, "Str", "NativeFolderPickerLease", "Ptr")
		AssertTrue(Native.SetCaption(Hwnd, "Pick a folder"))
		AssertEqual("Pick a folder", Window.Title)
		Closed := 0
		Window.OnEvent("Close", (*) => (Closed += 1, true))
		AssertTrue(Native.Close(Hwnd))
		TestTimersDue(30)
		AssertEqual(1, Closed, "the dialog is asked to close, not destroyed")
	} finally Window.Destroy()
	AssertFalse(Native.ExistsWindow(Hwnd))
	AssertFalse(Native.MatchesWindow(Hwnd, Native.ProcessId(), Native.ThreadId()), "a destroyed window matches nothing")
	AssertFalse(Native.SetCaption(Hwnd, "gone"))
	AssertFalse(Native.Close(Hwnd))
}
Test("folder picker: the window primitives act on the exact window (folder-picker-receipts)", _FPR_NativeWindowPrimitives)

_FPR_InitialFolderMessage() {
	Received := []
	Window := Gui()
	Record(wParam, lParam, Msg, Hwnd) {
		Received.Push(wParam, StrGet(lParam, "UTF-16"), Hwnd)
		return 1
	}
	OnMessage(0x467, Record)
	try {
		_Ui_FolderNative.SetInitial(Window.Hwnd, "C:\start folder")
		AssertEqual(3, Received.Length, "one selection message")
		AssertEqual(1, Received[1], "the selection is a path, not an item list")
		AssertEqual("C:\start folder", Received[2])
		AssertEqual(Window.Hwnd, Received[3])
	} finally {
		OnMessage(0x467, Record, 0)
		Window.Destroy()
	}
}
Test("folder picker: the initial folder is selected by its path (folder-picker-receipts)", _FPR_InitialFolderMessage)

_FPR_PathThroughAnItemList() {
	Native := _Ui_FolderNative
	Folder := A_Temp . "\ui_test_fpr_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	DirCreate(Folder)
	; Named in full: the temporary folder of a long user name is a short one (RUNNER~1).
	Loop Files, Folder, "D"
		Folder := A_LoopFileFullPath
	Status := Native.InitCom()
	try {
		AssertTrue(Status == 0 || Status == 1, "the apartment is entered")
		AssertEqual(0, Native.ParseRoot(Folder, &Pidl))
		AssertTrue(Pidl != 0)
		AssertEqual(Folder, Native.PathFromPidl(Pidl), "the item list names the same folder")
		Native.FreePidl(Pidl)
		AssertTrue(Native.ParseRoot(Folder . "\missing\folder", &Missing) != 0, "a missing root is refused")
		AssertEqual(0, Missing, "and gives no item list")
		AssertEqual("", Native.PathFromPidl(0), "no item list, no path")
	} finally {
		if (Status == 0 || Status == 1)
			Native.ReleaseCom()
		DirDelete(Folder)
	}
}
Test("folder picker: a folder keeps its path through its item list (folder-picker-receipts)", _FPR_PathThroughAnItemList)

_FPR_CallbackPointer() {
	Calls := []
	Address := _Ui_FolderNative.MakeCallback((A, B, C, D) => (Calls.Push(A, B, C, D), 9))
	try {
		AssertEqual(9, DllCall(Address, "Ptr", 1, "UInt", 2, "Ptr", 3, "Ptr", 4, "Int"))
		AssertEqual("1,2,3,4", ArrayJoin(Calls, ","), "the four native arguments arrive in order")
	} finally _Ui_FolderNative.FreeCallback(Address)
}
Test("folder picker: the native callback takes its four arguments (folder-picker-receipts)", _FPR_CallbackPointer)
