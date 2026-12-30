; tests/unit/core/process/test_uia_worker_start.ahk

; ==============================================================================
; MODULE: UIA Worker Start Tests
; DESCRIPTION:
; What the probe process is before anybody asked it anything, how it greets its
; driver, and what both ask of Windows on the way. A worker that believes itself
; busy, known or followed from its first moment would stay silent for its life.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\test_uia_probe_requests.ahk

; The worker as it loads, before any test touches it.
global UWS_BOOT := {Busy: UIASWWorkerState.busy, Ready: UIASWWorkerState.ready_acknowledged, Feed: _UWS_Feed()}

_UWS_Feed() => _UPR_Joined([UIASWFollowState.generation, UIASWFollowState.foreground_hook, UIASWFollowState.process_id,
	UIASWFollowState.process_hooks.Length, UIASWFollowState.armed, UIASWFollowState.sent])

; The names of the types of a native call: every other argument, the answer's last.
_UWS_Kinds(Arguments) {
	Text := ""
	for Index, Kind in Arguments
		if Index & 1
			Text .= (Index == 1 ? "" : " ") . Kind
	return Text
}





; =================================
; =================================
; ======= 1/ The new worker =======
; =================================
; =================================

_UWS_Fresh() {
	AssertEqual(false, UWS_BOOT.Busy, "a new worker is free to read the caret")
	AssertEqual(false, UWS_BOOT.Ready, "and its driver does not know it yet")
	UIASW_WorkerStopFollow()
	AssertEqual(_UWS_Feed(), UWS_BOOT.Feed, "it follows nothing, as after a subscription that ended")
}
Test("UIA worker: a new one is free, unknown and follows nothing", _UWS_Fresh)

; Runs the worker's entry for the driver's window 4040 until that window is gone.
; @param Alive {Integer} How many times the window is still there.
; @returns {Object} Code, Ready (how often it said it is ready) and Kinds.
_UWS_Main(Alive) {
	Saved := A_Args.Clone(), Was := UIASWWorkerState.ready_acknowledged
	Seen := {Code: "none", Ready: 0, Kinds: []}
	Leave(Code) {
		Seen.Code := Code
		throw Error("the process ended")
	}
	Exists(Arguments*) {
		Seen.Kinds.Push(_UWS_Kinds(Arguments) . " " . Arguments[2])
		return Alive-- > 0
	}
	A_Args.Length := 0
	A_Args.Push("--uia-selection-worker", "4040", "9")
	; What a former life of the process left behind.
	UIASWWorkerState.ready_acknowledged := true
	try
		NativeCalls_With([["User32\IsWindow", Exists]], () => UpdaterDoubles_With([[ExitApp, Leave], [Sleep, (*) => 0],
			[OnMessage, (*) => 0], [UIASW_WorkerSendReady, (*) => (Seen.Ready += 1, true)]], UIASW_WorkerMain))
	catch Error as Err
		AssertEqual("the process ended", Err.Message)
	finally {
		A_Args.Length := 0
		A_Args.Push(Saved*)
		UIASWWorkerState.ready_acknowledged := Was
	}
	return Seen
}

_UWS_Entry() {
	Seen := _UWS_Main(3)
	AssertEqual("0 1", Seen.Code . " " . Seen.Ready, "a worker that starts always says it is ready, once")
	AssertEqual("Ptr Int 4040|Ptr Int 4040|Ptr Int 4040|Ptr Int 4040", _UPR_Joined(Seen.Kinds), "the driver's window is looked for as a window")
}
Test("UIA worker: it greets its driver whatever was said before", _UWS_Entry)





; ===============================
; ===============================
; ======= 2/ The messages =======
; ===============================
; ===============================

; Sends one text while Windows only writes down how it is asked.
; @param Send {Func} Sends to window 900.
; @returns {Object} Result, and Asked: what Windows received.
_UWS_Sending(Send) {
	Asked := ""
	Take(Arguments*) {
		Block := Arguments[8]
		Length := NumGet(Block, A_PtrSize, "UInt")
		; The hole Windows leaves before the address holds nothing of this process.
		Hole := A_PtrSize == 8 ? NumGet(Block, 12, "UInt") : 0
		Asked := _UPR_Joined([_UWS_Kinds(Arguments), Arguments[2], Format("{:X}", Arguments[4]), Arguments[6] == A_ScriptHwnd,
			Arguments[10], Arguments[12], %Arguments[14]%, NumGet(Block, "UPtr"), Length, Hole,
			StrGet(NumGet(Block, 2 * A_PtrSize, "Ptr"), Length // 2, "UTF-16")])
		; Windows says the message went, and writes no answer of the driver.
		return 1
	}
	Result := NativeCalls_With([["User32\SendMessageTimeoutW", Take]], Send)
	return {Result: Result, Asked: Asked}
}

_UWS_Messages() {
	Kinds := "Ptr UInt UPtr Ptr UInt UInt UPtr* Ptr|900|4A|1|3|25|0|"
	Sent := _UWS_Sending(() => UIASW_WorkerSendReady(900, 77))
	AssertEqual(Kinds . "0|6|0|77", Sent.Asked, "a greeting gives up at once on a driver that hangs")
	AssertEqual(false, Sent.Result, "a greeting nobody answered is made again")
	Sent := _UWS_Sending(() => UIASW_WorkerSendText(900, 5, "abc"))
	AssertEqual(Kinds . "5|8|0|abc", Sent.Asked)
	AssertEqual(0, Sent.Result, "a text the driver did not take is not read as taken")
}
Test("UIA worker: what the driver did not answer is no answer", _UWS_Messages)

_UWS_BadCode() {
	Answer := ""
	Sent := _UPR_Received(() => Answer := UIASW_WorkerHandleRequest(A_ScriptHwnd, 91, "a word", 0, 0))
	AssertEqual(1, Sent.Length, "the driver is not left waiting")
	AssertEqual("91|failed`n0`n0`nInvalid request code.", Sent[1].Tag . "|" . Sent[1].Text)
	AssertEqual(0, Answer, "the message is dealt with, and goes no further")
	AssertEqual(false, UIASWWorkerState.busy)
}
Test("UIA worker: a question that is no number is refused by name", _UWS_BadCode)

_UWS_Pixels() {
	Asked := ""
	NativeCalls_With([["User32\SetThreadDpiAwarenessContext", (Arguments*) => Asked := _UPR_Joined(Arguments)]], UIASW_WorkerUsePhysicalPixels)
	AssertEqual("Ptr|-3|Ptr", Asked)
}
Test("UIA worker: positions are read in the pixels of the screen", _UWS_Pixels)





; ==============================
; ==============================
; ======= 3/ The process =======
; ==============================
; ==============================

_UWS_Unasked() {
	Asked := [], Opened := 0
	; A window without a process: Windows writes nothing.
	Owner(Arguments*) {
		Asked.Push(Arguments[2] . " " . %Arguments[4]%)
		return 0
	}
	Open(Hwnd, Pid) => NativeCalls_With([["User32\GetWindowThreadProcessId", Owner], ["Kernel32\OpenProcess", (*) => (Opened += 1, 0)]],
		() => UIAW_OpenVerifiedWorkerProcess(Hwnd, Pid, (*) => 0))
	AssertEqual(0, Open(0, 1), "no window")
	AssertEqual(0, Open(900, 0), "no process")
	AssertEqual(0, Asked.Length, "Windows is not asked about nothing")
	AssertEqual(0, Open(900, 1), "a window that is gone belongs to nobody")
	AssertEqual("900 0", _UPR_Joined(Asked))
	AssertEqual(0, Opened, "and no process is opened for it")
}
Test("UIA worker: a window that is gone opens no process", _UWS_Unasked)

_UWS_Parent() {
	Asked := ""
	Tell(Arguments*) {
		Asked := _UPR_Joined([_UWS_Kinds(Arguments), Arguments[2], Arguments[4], Arguments[8], %Arguments[10]%])
		return 0
	}
	AssertEqual(0, NativeCalls_With([["Ntdll\NtQueryInformationProcess", Tell]], () => UIAW_WorkerParentPid(5)),
		"a parent Windows did not write is no parent")
	AssertEqual("Ptr UInt Ptr UInt UInt* Int|5|0|" . 6 * A_PtrSize . "|0", Asked)
}
Test("UIA worker: a parent Windows does not name is none", _UWS_Parent)
