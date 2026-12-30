; tests/unit/platform/clipboard/test_native_editor_calls.ahk

; ==============================================================================
; MODULE: Native Editor Calls
; DESCRIPTION:
; What the shipped port of adapters/editor_replace.ahk asks of Windows and of the
; editor worker, answered by a stand-in: each call has its declared signature,
; the focused control comes from the thread of the foreground window, and a
; request carries that focus with the exact texts.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with Answers, a map of { Is, Types, Give } by call: Types is the
; signature the call must have, Give(Args) what it answers.
; @returns {Object} { Value, Err, Faults }
_NEC_With(Answers, Body) {
	Outcome := { Value: "", Err: 0, Faults: [] }
	_MSC_Recorded(DllCall, Caught, Answer)
	return Outcome
	Caught() {
		try Outcome.Value := Body()
		catch Any as Raised
			Outcome.Err := Raised
	}
	Answer(Args) {
		for Known in Answers {
			if !_MSC_Is(Args, Known.Is)
				continue
			Given := [], Index := 2
			while Index <= Args.Length
				Given.Push(StrLower(Args[Index])), Index += 2
			if _NIL_Join(Given) != Known.Types
				Outcome.Faults.Push(Known.Is.Name . " was called with " . _NIL_Join(Given))
			Give := Known.Give
			return { Value: Give(Args) }
		}
		return 0
	}
}

; The three questions of a focus, answered from State.
_NEC_Focus(State) {
	Thread(Args) {
		State.Asked := Args[3], Ref := Args[5]
		if State.Pid != "unwritten"
			%Ref% := State.Pid
		return State.Thread
	}
	Info(Args) {
		State.Size := NumGet(Args[5], 0, "UInt"), State.Room := Args[5].Size, State.AskedThread := Args[3]
		State.Clean := NumGet(Args[5], 16, "Ptr") == 0
		NumPut("Ptr", State.Control, Args[5], 16)
		return State.Known
	}
	return _NEC_With([{ Is: _MSC_Target("user32", "GetForegroundWindow"), Types: "ptr", Give: (*) => 0x510 },
		{ Is: _MSC_Target("user32", "GetWindowThreadProcessId"), Types: "ptr,uint*,uint", Give: Thread },
		{ Is: _MSC_Target("user32", "GetGUIThreadInfo"), Types: "uint,ptr,int", Give: Info }], _TextSenderNativeFocus)
}

_NEC_FocusComesFromTheForegroundThread() {
	State := { Thread: 66, Pid: 77, Control: 0x990, Known: 1 }
	Outcome := _NEC_Focus(State)
	AssertEqual("", _NIL_Join(Outcome.Faults))
	AssertEqual(0, Outcome.Err)
	AssertEqual("1296,2448,77", _NIL_Join([Outcome.Value["hwnd"], Outcome.Value["control"], Outcome.Value["pid"]]))
	AssertEqual(0x510, State.Asked, "the foreground window's thread")
	AssertEqual(66, State.AskedThread, "and that thread's focus")
	AssertEqual(72, State.Size, "GUITHREADINFO says its size, which Windows refuses otherwise")
	AssertTrue(State.Room >= 72, "and has the room for it")
	AssertTrue(State.Clean, "no control is assumed before Windows answers")
	for Lost in ["Thread", "Pid", "Known"] {
		State := { Thread: 66, Pid: 77, Control: 0x990, Known: 1 }
		State.%Lost% := 0
		Outcome := _NEC_Focus(State)
		AssertTrue(Outcome.Err is Error, Lost . " 0 is no focus")
		AssertEqual("native editor focus unavailable", Outcome.Err.Message)
	}
	Outcome := _NEC_Focus({ Thread: 66, Pid: "unwritten", Control: 0x990, Known: 1 })
	AssertTrue(Outcome.Err is Error, "a process Windows did not name is none")
	Outcome := _NEC_Focus({ Thread: 66, Pid: 77, Control: 0, Known: 1 })
	AssertEqual("native editor has no focused control", Outcome.Err.Message)
}
Test("native editor calls: the focus is the control of the foreground window's thread (native-editor-calls)",
	_NEC_FocusComesFromTheForegroundThread)

_NEC_WorkerCallsKeepTheirSignature() {
	Values := []
	Keep(Args) {
		Values := [], Index := 3
		while Index <= Args.Length
			Values.Push(IsObject(Args[Index]) ? "out" : Args[Index]), Index += 2
		return 5
	}
	Owner := { Token: 9, Text: "new", Focus: Map("hwnd", 11, "control", 12, "pid", 13), Opts: Map("deleted_text", "old") }
	Plain := { Token: 9, Text: "new", Focus: Owner.Focus, Opts: Map() }
	for Request in [["Begin", "uint64,uint64,uint64,uint,wstr,wstr,int", () => _TextSenderNativeBegin(Owner), "9,11,12,13,old,new"],
			["Begin", "uint64,uint64,uint64,uint,wstr,wstr,int", () => _TextSenderNativeBegin(Plain), "9,11,12,13,,new"],
			["Decide", "uint64,uint,int", () => _TextSenderNativeDecide(9, 1), "9,1"],
			["Close", "uint64,int", () => _TextSenderNativeClose(9), "9"]] {
		Outcome := _NEC_With([{ Is: _NEP_Export("ErgoptiEditor_" . Request[1]), Types: Request[2], Give: Keep }], Request[3])
		AssertEqual("", _NIL_Join(Outcome.Faults), Request[1])
		AssertEqual(5, Outcome.Value, Request[1] . " answers the worker's status")
		AssertEqual(Request[4], _NIL_Join(Values), Request[1] . " hands its request over")
	}
	Outcome := _NEC_With([{ Is: _NEP_Export("ErgoptiEditor_Poll"), Types: "uint64,uint*,uint*,int", Give: (*) => 0 }],
		() => _TextSenderNativePollReceipt(9))
	AssertEqual("", _NIL_Join(Outcome.Faults), "Poll")
	AssertEqual(0, Outcome.Value["phase"], "a phase the worker did not write is none")
	AssertEqual(0, Outcome.Value["os_error"])
	Outcome := _NEC_With([{ Is: _NEP_Export("ErgoptiEditor_Poll"), Types: "uint64,uint*,uint*,int", Give: (*) => 1 }],
		() => _TextSenderNativePollReceipt(9))
	AssertEqual("native editor poll failed with status 1", Outcome.Err.Message, "any status but 0 is a refusal")
}
Test("native editor calls: each worker call carries its request with its own signature (native-editor-calls)",
	_NEC_WorkerCallsKeepTheirSignature)

_NEC_AnAdmittedOutputIsNotCalledSuspended() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		; A pause that lands during the last admission: the output was admitted before it.
		State.Opts["admission"] := () => (State.Phase == 2 ? Suspend(true) : 0, true)
		_NEA_Queue(State)
		State.Phase := 1
		State.Scheduled.Call()
		State.Phase := 2
		State.Scheduled.Call()
		State.Phase := 5
		State.Scheduled.Call()
		AssertEqual("decide:1", State.Trace[2], "setup: the output was admitted")
		AssertEqual("native editor precondition refused; Win32 1460", State.Message, "its refusal is the editor's own")
	}
}
Test("native editor calls: an admitted output is not blamed on a later pause (native-editor-calls)",
	_NEC_AnAdmittedOutputIsNotCalledSuspended)

; The log itself folds repeated lines: the calls are counted, not the lines.
_NEC_ALastingDebtIsSaidOnce() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State(), Said := []
		State.CloseStatus := 3
		State.Port["poll"] := _CRF_Raise
		_NEA_Queue(State)
		State.Scheduled.Call()
		_MWT_Override(LoggerError, (Self, Area, Text, *) => Said.Push(Text), () => (State.Scheduled.Call(),
			State.Scheduled.Call(), State.Scheduled.Call()))
		AssertEqual("Native editor cleanup remains pending: {1}.", _NIL_Join(Said), "said once, however long it lasts")
	}
}
Test("native editor calls: a worker that does not close is said once (native-editor-calls)", _NEC_ALastingDebtIsSaidOnce)
