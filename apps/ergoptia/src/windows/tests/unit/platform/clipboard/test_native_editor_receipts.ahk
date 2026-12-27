; tests/unit/platform/clipboard/test_native_editor_receipts.ahk

; ==============================================================================
; MODULE: Native Editor Receipts
; DESCRIPTION:
; What the native editor owner states when a request holds a NUL, when its port
; faults without a reason, when a worker is slow to close, and what it logs.
; The port records calls; only the last cases drive a real window.
; ==============================================================================

#Requires AutoHotkey v2.0

_NER_NulIsRefusedByTheQueue() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		for Sample in [{Text: "a" . Chr(0) . "b", Deleted: ""}, {Text: "a", Deleted: "x" . Chr(0)}] {
			State := _NEA_State()
			if Sample.Deleted != "" {
				State.Opts["deleted_text"] := Sample.Deleted
				State.Opts["erase_before"] := StrLen(Sample.Deleted)
			}
			AssertEqual(0, _NEA_Queue(State, Sample.Text))
			AssertEqual("native editor text cannot contain NUL code units", State.Message)
			AssertEqual(0, State.Scheduled, "a truncated text never reaches a worker")
			AssertFalse(IsObject(_TEXT_NATIVE_OWNER))
		}
	}
}
Test("native editor: the queue itself refuses a NUL (native-editor-receipts)", _NER_NulIsRefusedByTheQueue)

_NER_PortRefusalNamesTheOperation() {
	Broken := _NEA_State().Port.Clone()
	Broken.Delete("poll")
	Thrown := 0
	try _TextSenderNativePort(Map("native_port", Broken))
	catch as Err
		Thrown := Err
	AssertEqual("native editor port is missing poll", Thrown.Message)
}
Test("native editor: a refused port says which operation it lacks (native-editor-receipts)", _NER_PortRefusalNamesTheOperation)

_NER_ScheduleRefusalFreesTheOwner() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.Port["schedule"] := _Refuse
		AssertEqual(0, _NEA_Queue(State))
		AssertEqual("no timer", State.Message)
		AssertEqual(0, _TEXT_NATIVE_OWNER, "the unscheduled request owns nothing")
		AssertEqual(1, _NEA_Queue(_NEA_State()), "the next request is admitted")
		_Refuse(Fn) {
			throw Error("no timer")
		}
	}
}
Test("native editor: an unscheduled request frees its ownership (native-editor-receipts)", _NER_ScheduleRefusalFreesTheOwner)

; A request with a journal and no preparation: nothing prepares, the journal gets 0.
_NER_JournalWithoutPreparation() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		Seen := []
		State.Opts["atomic_journal"] := (Token) => (Seen.Push(Token), true)
		_NEA_Queue(State)
		State.Scheduled.Call()
		State.Phase := 4
		Lines := _DRB_Logged(() => State.Scheduled.Call())
		AssertEqual(1, State.Ok)
		AssertEqual("", State.Message, "a request without preparation succeeds without a remark")
		AssertEqual(1, Seen.Length)
		AssertEqual(0, Seen[1])
		AssertEqual(0, _DRB_Count(Lines, "Native editor output was not committed"))
	}
}
Test("native editor: a verified output without preparation is clean (native-editor-receipts)", _NER_JournalWithoutPreparation)

_NER_CommitFailureNamesTheOutput() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		State.Opts["atomic_commit"] := _Refuse
		_NEA_Queue(State)
		State.Scheduled.Call()
		State.Phase := 4
		Lines := _DRB_Logged(() => State.Scheduled.Call())
		AssertEqual(1, _DRB_Count(Lines, "native editor output state commit failed after output was emitted: no mirror"))
		_Refuse() {
			throw Error("no mirror")
		}
	}
}
Test("native editor: a failed commit is logged as this output's (native-editor-receipts)", _NER_CommitFailureNamesTheOutput)

_NER_RefusalIsLogged() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		for Outcome in ["refused", "unsettled"] {
			State := _NEA_State()
			_NEA_Queue(State)
			State.Scheduled.Call()
			if Outcome == "unsettled"
				_TEXT_NATIVE_OWNER.Opts["commit_failure"] := "not callable"
			State.Phase := Outcome == "unsettled" ? 6 : 5
			Lines := _DRB_Logged(() => State.Scheduled.Call())
			AssertEqual(1, _DRB_Count(Lines, "Native editor output was not committed: " . State.Message . "."), Outcome)
			; The unsettled output is stated twice: the failure, then what was not committed.
			AssertEqual(Outcome == "unsettled" ? 2 : 0, _DRB_Count(Lines,
				"native editor settlement failed: native editor recovery must be callable."), Outcome)
		}
	}
}
Test("native editor: each uncommitted output is logged (native-editor-receipts)", _NER_RefusalIsLogged)

_NER_ReasonlessFailures() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.Port["poll"] := (Token) => Map("phase", 5)
		_NEA_Queue(State)
		State.Scheduled.Call()
		AssertEqual("native editor precondition refused; Win32 0", State.Message,
			"a receipt without an OS error reads as none")

		State := _NEA_State()
		State.Port["begin"] := _Silent
		_NEA_Queue(State)
		State.Scheduled.Call()
		AssertEqual("native editor precondition refused; Win32 0", State.Message,
			"a start that fails without a reason is still a refusal")
		AssertFalse(IsObject(_TEXT_NATIVE_OWNER))

		State := _NEA_State()
		State.Port["poll"] := _Silent
		_NEA_Queue(State)
		State.Scheduled.Call()
		State.Scheduled.Call()
		AssertEqual("recover:|recover:native editor effect is indeterminate; Win32 0",
			_TSCS_Join(_NEA_Recoveries(State)))
		_Silent(*) {
			throw Error("")
		}
	}
}
Test("native editor: a failure without a reason still states one (native-editor-receipts)", _NER_ReasonlessFailures)

_NEA_Recoveries(State) {
	Found := []
	for Entry in State.Trace
		if InStr(Entry, "recover:") == 1
			Found.Push(Entry)
	return Found
}

_NER_FaultIsPresentedOnce() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.Port["poll"] := _Lost
		_NEA_Queue(State)
		Owner := _TEXT_NATIVE_OWNER
		State.Scheduled.Call()
		_TextSenderFaultNative(Owner, "a second fault")
		AssertEqual("receipt lost", Owner.Failure, "the first fault is kept")
		AssertEqual(1, State.Callbacks)
		State.Scheduled.Call()
		AssertEqual("recover:receipt lost|recover:receipt lost", _TSCS_Join(_NEA_Recoveries(State)),
			"the retired worker's late effect is invalidated for the same reason")
		_Lost(Token) {
			throw Error("receipt lost")
		}
	}
}
Test("native editor: a fault is presented once and keeps its reason (native-editor-receipts)", _NER_FaultIsPresentedOnce)

_NER_BusyDebtIsNotAnError() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.CloseStatus := 5
		State.Port["poll"] := _Lost
		_NEA_Queue(State)
		Owner := _TEXT_NATIVE_OWNER
		State.Scheduled.Call()
		Lines := _DRB_Logged(() => State.Scheduled.Call())
		AssertEqual(0, _DRB_Count(Lines, "Native editor cleanup remains pending"),
			"a worker still running is expected")
		AssertEqual(0, Owner.ServiceReported)
		State.CloseStatus := 3
		Lines := _DRB_Logged(() => (State.Scheduled.Call(), State.Scheduled.Call(), State.Scheduled.Call()))
		AssertEqual(1, _DRB_Count(Lines,
			"Native editor cleanup remains pending: native editor debt close failed with status 3."))
		_Lost(Token) {
			throw Error("receipt lost")
		}
	}
}
Test("native editor: only a refused close of a debt is logged, once (native-editor-receipts)", _NER_BusyDebtIsNotAnError)

; The close call may pump messages: the same owner can retire before it answers.
_NER_ReentrantRetirement() {
	_NEA_Isolate(_Body)
	_Body() {
		global _TEXT_NATIVE_OWNER
		State := _NEA_State()
		State.Port["poll"] := _Lost
		_NEA_Queue(State)
		Owner := _TEXT_NATIVE_OWNER
		State.Scheduled.Call()
		State.Port["close"] := (Token) => (_TextSenderFinishNative(Owner, 5, 0), 5)
		State.Scheduled := 0
		_TextSenderPollNative(Owner)
		AssertEqual(1, Owner.Done)
		AssertEqual(0, State.Scheduled, "a retired owner is not polled again")
		_Lost(Token) {
			throw Error("receipt lost")
		}
	}
}
Test("native editor: an owner retired during its close is left alone (native-editor-receipts)", _NER_ReentrantRetirement)

_NER_BusyCloseIsPolledAgain() {
	_NEA_Isolate(_Body)
	_Body() {
		State := _NEA_State()
		State.CloseStatus := 5
		_NEA_Queue(State)
		State.Phase := 4
		State.Scheduled.Call()
		Wake := State.Scheduled
		State.Scheduled := 0
		Wake.Call()
		AssertTrue(IsObject(State.Scheduled), "a busy close asks for another wake")
		AssertEqual(0, State.Callbacks)
		State.CloseStatus := 0
		State.Scheduled.Call()
		AssertEqual(1, State.Ok)
	}
}
Test("native editor: a verified output waits for its worker to close (native-editor-receipts)", _NER_BusyCloseIsPolledAgain)

_NER_IntegerRecoveryIsRefused() {
	Thrown := 0
	try _TextSenderNativeRecover({Opts: Map("commit_failure", 5)}, "unknown")
	catch as Err
		Thrown := Err
	AssertEqual("native editor recovery must be callable", Thrown.Message,
		"only the integer 0 asks for the default recovery")
}
Test("native editor: a recovery that is a number is refused (native-editor-receipts)", _NER_IntegerRecoveryIsRefused)

_NER_DefaultRecoveryWithoutEngine() {
	_HNP_Run(_Body)
	_Body() {
		global _LLM_Engine, _LLM_Bridge_PrefixObserver
		Saved := {Engine: _LLM_Engine, Observer: _LLM_Bridge_PrefixObserver}
		PreviousCritical := Critical("On")
		try {
			_LLM_Engine := 0
			_LLM_Bridge_PrefixObserver := 0
			Finalizer := _TextSenderNativeDefaultRecovery("unknown")
			Finalizer.Call()
		} finally {
			Critical(PreviousCritical)
			_LLM_Engine := Saved.Engine
			_LLM_Bridge_PrefixObserver := Saved.Observer
		}
	}
}
Test("native editor: recovery without an AI engine reports no failure (native-editor-receipts)", _NER_DefaultRecoveryWithoutEngine)

_NER_WindowWithoutFocus() {
	Saved := _NECP_SavedFocus()
	Window := Gui()
	Field := Window.Add("Edit", "w200")
	PreviousCritical := Critical("Off")
	Thrown := 0
	try {
		Window.Show()
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000))
		Field.Focus()
		DllCall("User32\SetFocus", "Ptr", 0, "Ptr")
		try _TextSenderNativeFocus()
		catch as Err
			Thrown := Err
	} finally {
		Window.Destroy()
		_NECP_RestoreFocus(Saved)
		Critical(PreviousCritical)
	}
	AssertTrue(Thrown is Error, "a window with no focused control names no target")
	AssertEqual("native editor has no focused control", Thrown.Message)
}
Test("native editor: a window without a focused control is refused (native-editor-receipts)", _NER_WindowWithoutFocus)

; An insertion with nothing to erase, through the default port, keeping each receipt.
_NER_PureInsertion() {
	global _TEXT_NATIVE_OWNER, _TextSenderNativeTestPort
	AssertFalse(IsObject(_TEXT_NATIVE_OWNER), "setup: idle native owner")
	SavedPort := _TextSenderNativeTestPort, SavedFocus := _NECP_SavedFocus()
	SavedCritical := Critical("Off"), SavedSuspend := A_IsSuspended
	Stem := A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Peer := {Root: A_Temp . "\native_editor_insert_" . Stem, EventStem: "Local\NativeEditorInsert_" . Stem,
		State: {Calls: 0, Code: -1, Output: "", ErrorText: ""}, Task: 0, Events: []}
	Result := {Calls: 0, Ok: false, Message: ""}
	Receipts := []
	try {
		Suspend(false)
		_TextSenderNativeTestPort := 0
		Port := _TextSenderNativePort(Map())
		Port["poll"] := (Token) => (Receipts.Push(_TextSenderNativePollReceipt(Token)), Receipts[Receipts.Length])
		FSCreateDirectoryExclusiveStrict(Peer.Root)
		for Suffix in ["entered", "release", "stop"]
			Peer.Events.Push(_NECP_Event(Peer.EventStem . "_" . Suffix))
		Control := _NEP_StartReceiver(Peer)
		Before := ControlGetText(Control)
		Inserted := Chr(0xE9)
		TextSend(Inserted, Map("mode", "native", "native_port", Port, "admission", () => true),
			(Ok, Message) => (Result.Calls += 1, Result.Ok := Ok, Result.Message := Message))
		Started := A_TickCount
		while Result.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertTrue(Result.Ok, "an insertion needs no deleted text: " . Result.Message)
		_NECP_AwaitReceipt(Peer.State, Peer.Root . "\settled", "BUSINESS")
		AssertEqual(StrLen(Before) + StrLen(Inserted), StrLen(ControlGetText(Control)), "nothing is erased")
		AssertContains(ControlGetText(Control), Inserted)
		Last := Receipts[Receipts.Length]
		AssertEqual(4, Last["phase"])
		AssertEqual(0, Last["os_error"], "a verified receipt states no OS error")
	} finally {
		try _NEP_StopReceiver(Peer)
		finally {
			for Handle in Peer.Events
				DllCall("Kernel32\CloseHandle", "Ptr", Handle, "Int")
			_TextSenderNativeTestPort := SavedPort
			_NECP_RestoreFocus(SavedFocus)
			Suspend(SavedSuspend)
			Critical(SavedCritical)
		}
	}
	DirDelete(Peer.Root, true)
}
Test("native editor port: the default port inserts without erasing (native-editor-receipts)", _NER_PureInsertion)
