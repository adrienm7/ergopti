; tests/unit/core/process/test_uia_probe_requests.ahk

; ==============================================================================
; MODULE: UIA Probe Request Tests
; DESCRIPTION:
; What the disposable probe process answers to each question of the driver: the
; selected text, whether the field is a password, the caret's text, the address
; of a browser. A question answered for another field, a selection cut short or a
; provider that fails must never be read as the user's text.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\..\..\..\support\core\uia_element.ahk

; Runs Fn and returns the texts it sent to this window, answering each with Answer.
; @returns {Array} Objects {Tag, Text, Bytes, Sender}.
_UPR_Received(Fn, Answer := 1) {
	Received := []
	Take(Sender, Pointer, *) {
		Bytes := NumGet(Pointer, A_PtrSize, "UInt")
		Received.Push({Tag: NumGet(Pointer, "UPtr"), Bytes: Bytes, Sender: Sender,
			Text: StrGet(NumGet(Pointer, 2 * A_PtrSize, "Ptr"), Bytes // 2, "UTF-16")})
		return Answer
	}
	OnMessage(0x4A, Take, -1)
	try
		Fn.Call()
	finally
		OnMessage(0x4A, Take, 0)
	return Received
}

; Asks one question while the focus stays on control 22 of window 11.
; @param Focus {Object} Windows and Controls: what each reading answers in turn.
; @returns {Array} The four parts of the answer: status, window, control, body.
_UPR_Ask(Code, Focus := {}) {
	Windows := Focus.HasOwnProp("Windows") ? Focus.Windows : [11, 11]
	Controls := Focus.HasOwnProp("Controls") ? Focus.Controls : [22, 22]
	Spaces := []
	Sent := _UPR_Received(() => NativeCalls_With([["User32\GetForegroundWindow", (*) => Windows.RemoveAt(1)],
			["User32\SetThreadDpiAwarenessContext", (Kind, Context, *) => Spaces.Push(Context)]],
		() => UpdaterDoubles_With([[WIGetFocusedControlToken, () => Controls.RemoveAt(1)]],
			() => AssertEqual(0, UIASW_WorkerHandleRequest(A_ScriptHwnd, 91, Code, 0, 0)))))
	AssertEqual(1, Sent.Length, "one question, one answer")
	AssertEqual(91, Sent[1].Tag, "the answer names its question")
	AssertEqual("-3", Spaces[1] . "", "positions are read in physical pixels")
	AssertEqual(false, UIASWWorkerState.busy, "the worker is free again")
	return StrSplit(Sent[1].Text, "`n", , 4)
}

_UPR_Joined(Parts) {
	Text := ""
	for Part in Parts
		Text .= (A_Index == 1 ? "" : "|") . Part
	return Text
}





; ================================
; ================================
; ======= 1/ The transport =======
; ================================
; ================================

_UPR_Names() {
	global UIASW_MAX_TEXT_CHARS, UIASW_PASSWORD_REQUEST_CODE, UIASW_BOUNDS_REQUEST_CODE, UIASW_URL_REQUEST_CODE
	global UIASW_CARET_HINT_BASE, UIASW_CARET_TEXT_REQUEST_BASE
	AssertTrue(UIASW_RequestMessage() >= 0xC000 && UIASW_FollowMessage() >= 0xC000, "Windows knows both messages")
	AssertTrue(UIASW_RequestMessage() != UIASW_FollowMessage())
	AssertEqual(8192, UIASW_MAX_TEXT_CHARS, "the longest selection read")
	Codes := Map()
	for Code in [UIASW_PASSWORD_REQUEST_CODE, UIASW_BOUNDS_REQUEST_CODE, UIASW_URL_REQUEST_CODE] {
		AssertTrue(Code > UIASW_MAX_TEXT_CHARS && Code < UIASW_CARET_HINT_BASE, "no length of a selection asks for something else")
		Codes[Code] := true
	}
	AssertEqual("", UIASW_CaretHintFromCode(UIASW_BoundsRequestCode("")))
	AssertEqual(UIASW_BOUNDS_REQUEST_CODE, UIASW_BoundsRequestCode("element"), "no caret source of that name")
	for Layer in ["msaa_caret", "uia_caret", "uia_selection"] {
		Code := UIASW_BoundsRequestCode(Layer)
		AssertEqual(Layer, UIASW_CaretHintFromCode(Code), "the remembered source survives the transport")
		AssertTrue(Code < UIASW_CARET_TEXT_REQUEST_BASE)
		Codes[Code] := true
	}
	AssertEqual(6, Codes.Count, "each question has a code of its own")
	for Code in [1, UIASW_MAX_TEXT_CHARS, UIASW_PASSWORD_REQUEST_CODE, UIASW_URL_REQUEST_CODE,
			UIASW_CARET_HINT_BASE, UIASW_CARET_HINT_BASE + 4]
		AssertEqual(-1, UIASW_CaretHintFromCode(Code), Code . " asks for no caret")
}
Test("UIA probe: each question has a code of its own", _UPR_Names)

_UPR_Posted() {
	Taken := []
	Take(First, Second, Message, *) => (Taken.Push(Message . " " . First . " " . Second), 0)
	for Message in [UIASW_RequestMessage(), UIASW_FollowMessage()]
		OnMessage(Message, Take, -1)
	try {
		AssertEqual(true, UIAW_PostRequest(A_ScriptHwnd, 5, 40))
		AssertEqual(true, UIAW_PostFollow(A_ScriptHwnd, 6, 16))
		UpdaterWait_Until(() => Taken.Length == 2, "both messages arrive")
	} finally
		for Message in [UIASW_RequestMessage(), UIASW_FollowMessage()]
			OnMessage(Message, Take, 0)
	AssertEqual(UIASW_RequestMessage() . " 5 40|" . UIASW_FollowMessage() . " 6 16", _UPR_Joined(Taken))
	for Post in [UIAW_PostRequest, UIAW_PostFollow] {
		AssertEqual(false, Post(0, 5, 40), "without a worker nothing is posted")
		AssertEqual(false, Post(0x7FFFFFF1, 5, 40), "a worker that is gone receives nothing")
	}
}
Test("UIA probe: a question is posted to the worker, which is never waited for", _UPR_Posted)

_UPR_Sent() {
	Got := _UPR_Received(() => AssertEqual(7, UIASW_WorkerSendText(A_ScriptHwnd, 3, "héllo`n€")), 7)
	AssertEqual("3|héllo`n€|16", Got[1].Tag . "|" . Got[1].Text . "|" . Got[1].Bytes, "the whole text and its end")
	AssertEqual(A_ScriptHwnd, Got[1].Sender)
	AssertEqual(-1, UIASW_WorkerSendText(0x7FFFFFF1, 3, "x"), "nobody answered")
	AssertEqual(false, UIASW_WorkerSendResult(0x7FFFFFF1, 3, "x"))
	_UPR_Received(() => AssertEqual(true, UIASW_WorkerSendResult(A_ScriptHwnd, 3, "x"), "a refused answer was still received"), 0)
	Limits := []
	NativeCalls_With([["User32\SendMessageTimeoutW", (Args*) => (Limits.Push(Args[10] . " " . Args[12]), 0)]],
		() => UIASW_WorkerSendText(A_ScriptHwnd, 3, "x"))
	AssertEqual("3 25", Limits[1], "a driver that hangs is given up after 25 ms, and at once when Windows knows it")
	Ready(Answer) {
		Got := _UPR_Received(() => AssertEqual(Answer == 1, UIASW_WorkerSendReady(A_ScriptHwnd, 77)), Answer)
		AssertEqual("0|77", Got[1].Tag . "|" . Got[1].Text, "the worker names its generation, as no answer to a question")
	}
	for Answer in [0, 1, 2]
		Ready(Answer)
	AssertEqual(false, UIASW_WorkerSendReady(0x7FFFFFF1, 77))
}
Test("UIA probe: an answer reaches the driver whole, or is known lost", _UPR_Sent)





; ==============================
; ==============================
; ======= 2/ The process =======
; ==============================
; ==============================

; Runs Body with a real child process and its hidden window, and ends it.
_UPR_WithChild(Body) {
	SavedDetection := A_DetectHiddenWindows
	DetectHiddenWindows(true)
	Run(TestIdleChildCommand(), , "Hide", &ChildPid)
	try {
		UpdaterWait_Until(() => WinExist("ahk_class AutoHotkey ahk_pid " . ChildPid), "the child has its window")
		Body.Call(ChildPid, WinExist("ahk_class AutoHotkey ahk_pid " . ChildPid))
	} finally {
		DetectHiddenWindows(SavedDetection)
		if ProcessExist(ChildPid) == ChildPid
			ProcessClose(ChildPid)
	}
}

_UPR_Verified(ChildPid, ChildHwnd) {
	Own := DllCall("GetCurrentProcessId", "UInt")
	Rejected := []
	Reject(Handle) {
		Rejected.Push(DllCall("GetProcessId", "Ptr", Handle, "UInt"))
		UIAW_CloseProcessHandle(Handle)
	}
	Open(Hwnd, Pid) => UIAW_OpenVerifiedWorkerProcess(Hwnd, Pid, Reject)
	AssertEqual(0, Open(ChildHwnd, Own), "a window of another process than the one started")
	AssertEqual(0, Open(0, ChildPid), "no window")
	AssertEqual(0, Rejected.Length, "and no handle was taken")
	AssertEqual(0, Open(A_ScriptHwnd, Own), "a process this one did not start")
	AssertEqual(1, Rejected.Length, "its handle is given back")
	AssertEqual(Own, Rejected[1])
	Opened := []
	NativeCalls_With([["Kernel32\OpenProcess", (*) => (Opened.Push(1), 0)]], () => (
		AssertEqual(0, Open(0, 0), "nothing was started"),
		AssertEqual(0, Opened.Length, "so nothing is opened"),
		AssertEqual(0, Open(ChildHwnd, ChildPid), "Windows refuses the process")))
	AssertEqual(1, Opened.Length)
	AssertEqual(1, Rejected.Length)
	AssertEqual("TypeError: RejectedReleaseFn must own rejected process handles.",
		_PLCH_Refusal(() => UIAW_OpenVerifiedWorkerProcess(ChildHwnd, ChildPid, 0)))
	Handle := Open(ChildHwnd, ChildPid)
	AssertTrue(Handle != 0, "the child this process started")
	AssertEqual(1, Rejected.Length)
	AssertEqual(ChildPid, DllCall("GetProcessId", "Ptr", Handle, "UInt"))
	DllCall("GetHandleInformation", "Ptr", Handle, "UInt*", &Flags := 0)
	AssertEqual(0, Flags & 1, "no other child receives the handle")
	AssertEqual(Own, UIAW_WorkerParentPid(Handle))
	AssertEqual(true, UIAW_TerminateProcessHandle(Handle))
	UpdaterWait_Until(() => !ProcessExist(ChildPid), "the worker ends")
	DllCall("GetExitCodeProcess", "Ptr", Handle, "UInt*", &Code := 0)
	AssertEqual(1, Code)
	AssertEqual(true, UIAW_CloseProcessHandle(Handle))
}
Test("UIA probe: only the process this one started is trusted, and it can be ended", () => _UPR_WithChild(_UPR_Verified))

_UPR_NoProcess() {
	AssertEqual(true, UIAW_CloseProcessHandle(0), "nothing to close")
	AssertEqual(false, UIAW_CloseProcessHandle(0x7FFFFFF1), "a refused close is said")
	AssertEqual(false, UIAW_TerminateProcessHandle(0))
	AssertEqual(0, UIAW_WorkerParentPid(0), "no process, no parent")
}
Test("UIA probe: a refusal of Windows is never read as done", _UPR_NoProcess)

; Runs the worker's entry with these arguments; its exit ends the call.
; @param Script {Object} Alive: answers of « does the driver's window exist »; Acknowledged: of the driver.
; @returns {Object} Code (or Returned), Sleeps, Ready and Handlers.
_UPR_Main(Arguments, Script := {Alive: [], Acknowledged: []}) {
	SavedArguments := A_Args.Clone(), SavedReady := UIASWWorkerState.ready_acknowledged
	Seen := {Sleeps: "", Ready: [], Handlers: Map(), Code: "none", Returned: "none"}
	Leave(Code) {
		Seen.Code := Code
		throw Error("the process ended")
	}
	A_Args.Length := 0
	A_Args.Push(Arguments*)
	UIASWWorkerState.ready_acknowledged := false
	try
		NativeCalls_With([["User32\IsWindow", (Kind, Hwnd, *) => Hwnd == 4040 && Script.Alive.Length && Script.Alive.RemoveAt(1)]],
			() => UpdaterDoubles_With([[ExitApp, Leave], [Sleep, (Delay) => Seen.Sleeps .= Delay . " "],
				[OnMessage, (Message, Handler) => Seen.Handlers[Message] := Handler],
				[UIASW_WorkerSendReady, (Hwnd, Generation) => (Seen.Ready.Push(Hwnd . " " . Generation), Script.Acknowledged.RemoveAt(1))]],
				() => Seen.Returned := UIASW_WorkerMain()))
	catch Error as Err
		AssertEqual("the process ended", Err.Message)
	finally {
		A_Args.Length := 0
		A_Args.Push(SavedArguments*)
		UIASWWorkerState.ready_acknowledged := SavedReady
	}
	return Seen
}

_UPR_Entry() {
	AssertEqual(false, UIASW_IsWorkerInvocation(), "these tests are no worker")
	for Arguments in [[], ["--another", "4040", "9"]] {
		Seen := _UPR_Main(Arguments)
		AssertEqual("0 none", Seen.Returned . " " . Seen.Code, "the driver itself goes on")
	}
	Flag := "--uia-selection-worker"
	for Arguments in [[Flag], [Flag, "4040"], [Flag, "window", "9"], [Flag, "4040", "generation"], [Flag, "4040", "9"]] {
		Seen := _UPR_Main(Arguments)
		AssertEqual("2 none 0", Seen.Code . " " . Seen.Returned . " " . Seen.Handlers.Count, "a worker without its driver ends at once")
	}
	Seen := _UPR_Main([Flag, "4040", "9"], {Alive: [1, 1, 1, 1, 1], Acknowledged: [false, true]})
	AssertEqual(0, Seen.Code, "the worker ends with its driver")
	AssertEqual("4040 9|4040 9", _UPR_Joined(Seen.Ready), "it says it is ready until the driver answers, then no more")
	AssertEqual("50 50 250 250 ", Seen.Sleeps)
	AssertEqual(2, Seen.Handlers.Count)
	Sent := []
	UpdaterDoubles_With([[UIASW_WorkerSendResult, (Args*) => Sent.Push(_UPR_Joined(Args))],
		[WIGetFocusedControlToken, () => 0]], () => Seen.Handlers[UIASW_RequestMessage()].Call(8, 1, 0, 0))
	AssertTrue(InStr(Sent[1], "4040|8|stale") == 1, "a question is answered to its driver")
	try {
		Seen.Handlers[UIASW_FollowMessage()].Call(3, 60000, 0, 0)
		AssertEqual("4040 3", UIASWFollowState.parent_hwnd . " " . UIASWFollowState.generation, "and a subscription is taken for it")
	} finally
		UIASW_WorkerStopFollow()
}
Test("UIA probe: the worker answers its driver and ends with it", _UPR_Entry)





; ==============================
; ==============================
; ======= 3/ The answers =======
; ==============================
; ==============================

_UPR_Selection() {
	global UIASW_MAX_TEXT_CHARS, UIASW_CARET_HINT_BASE, UIASW_CARET_TEXT_REQUEST_BASE
	Ask(Field, Code := 5) => _UPR_Joined(ScriptedUia_With(Field, () => _UPR_Ask(Code)))
	AssertEqual("ok|11|22|cde", Ask(ScriptedUiaField("abcdefgh", 2, 5)))
	AssertEqual("ok|11|22|c`nd", Ask(ScriptedUiaField("abc`nde", 2, 5)))
	AssertEqual("empty|11|22|", Ask(ScriptedUiaField("abcdefgh", 2, 7)), "a selection that fills the limit may be longer: it is not given")
	AssertEqual("empty|11|22|", Ask(ScriptedUiaField("abcdefgh", 2)), "nothing is selected")
	for Breaks in ["`n", "`r", "`r`n`n"]
		AssertEqual("empty", StrSplit(Ask(ScriptedUiaField(Breaks, 0, StrLen(Breaks))), "|")[1], "line breaks alone are no selection")
	Field := ScriptedUiaField("abc", 0, 3)
	Field.HasSelection := false
	AssertEqual("empty|11|22|", Ask(Field))
	Field.HasText := false
	AssertEqual("no_text_pattern|11|22|", Ask(Field))
	Field := ScriptedUiaField("abc", 0, 3)
	Ask(Field, 0), Ask(Field, -4), Ask(Field, UIASW_MAX_TEXT_CHARS), Ask(Field, UIASW_CARET_HINT_BASE), Ask(Field, UIASW_CARET_TEXT_REQUEST_BASE)
	AssertEqual("1|1|8192|8192|8192", _UPR_Joined(Field.Limits), "at least one character is asked, at most the limit")
}
Test("UIA probe: a selection is given whole or not at all", _UPR_Selection)

_UPR_Password() {
	global UIASW_PASSWORD_REQUEST_CODE
	Ask(Field) => _UPR_Joined(ScriptedUia_With(Field, () => _UPR_Ask(UIASW_PASSWORD_REQUEST_CODE)))
	Field := ScriptedUiaField()
	AssertEqual("ok|11|22|0`n42.7", Ask(Field))
	Field.IsSecret := true
	AssertEqual("ok|11|22|1`n42.7", Ask(Field))
	for Id in ["", 42] {
		Field.RuntimeId := Id
		AssertEqual("failed|11|22|Focused UIA element has no RuntimeId.", Ask(Field), "a field that cannot be named is not judged")
	}
}
Test("UIA probe: a password field is named with its answer", _UPR_Password)

_UPR_CaretAndText() {
	global UIASW_BOUNDS_REQUEST_CODE, UIASW_CARET_TEXT_REQUEST_BASE
	Field := ScriptedUiaField("ab cd", 2)
	Hints := []
	Bounds(Element, Hwnd, Hint) => (Hints.Push(Hwnd . Hint), AssertTrue(Element == Field), "a place")
	Ask(Code) => _UPR_Joined(ScriptedUia_With(Field, () => UpdaterDoubles_With([[UIASW_WorkerCaretBounds, Bounds]], () => _UPR_Ask(Code))))
	AssertEqual("ok|11|22|a place", Ask(UIASW_BOUNDS_REQUEST_CODE))
	AssertEqual("ok|11|22|a place", Ask(UIASW_BoundsRequestCode("uia_caret")))
	AssertEqual("11|11uia_caret", _UPR_Joined(Hints), "the source remembered is passed on")
	AssertEqual("ok|11|22|caret`n1`n1`n1`nb ", Ask(UIASW_CARET_TEXT_REQUEST_BASE + 1), "one character on each side")
	Field.HasText := false
	AssertEqual("no_text_pattern|11|22|", Ask(UIASW_CARET_TEXT_REQUEST_BASE + 1))
}
Test("UIA probe: the caret's place and text are answered", _UPR_CaretAndText)

_UPR_Address() {
	global UIASW_URL_REQUEST_CODE
	Asked := []
	Ask(Address) => _UPR_Joined(ScriptedUia_With(() => Asked.Push("focus"), () => UpdaterDoubles_With(
		[[UIASW_WorkerBrowserAddress, (Hwnd) => (Asked.Push(Hwnd), Address)]], () => _UPR_Ask(UIASW_URL_REQUEST_CODE))))
	AssertEqual("ok|11|22|https://a.example/x", Ask("https://a.example/x"))
	AssertEqual("no_url|11|22|", Ask(""))
	AssertEqual("denied|11|22|", Ask("denied"))
	AssertEqual("11|11|11", _UPR_Joined(Asked), "the browser window is read, not the field the user types in")
}
Test("UIA probe: an address, no address and a refused window are told apart", _UPR_Address)

_UPR_Failure() {
	Fail() {
		AssertEqual(true, UIASWWorkerState.busy, "a question being answered holds the caret feed back")
		throw Error("one`r`ntwo`nthree")
	}
	AssertEqual("failed|11|22|one  two three", _UPR_Joined(ScriptedUia_With(Fail, () => _UPR_Ask(5))), "the reason stays on one line")
	AssertEqual("failed|11|22|UIA library is unavailable.", _UPR_Joined(_UPR_Ask(5)))
	Broken(*) {
		throw Error("nobody answers")
	}
	AssertThrows(() => UpdaterDoubles_With([[UIASW_WorkerSendResult, Broken]], () => UIASW_WorkerHandleRequest(0, 1, 5, 0, 0)))
	AssertEqual(false, UIASWWorkerState.busy, "a failed answer leaves the worker free")
}
Test("UIA probe: a provider that fails is said, on one line", _UPR_Failure)

_UPR_Stale() {
	Ask(Focus) => _UPR_Joined(ScriptedUia_With(ScriptedUiaField("abcdefgh", 2, 5), () => _UPR_Ask(5, Focus)))
	AssertEqual("stale|11|22|", Ask({Windows: [11, 12]}), "another window has the focus")
	AssertEqual("stale|11|22|", Ask({Controls: [22, 23]}), "another field has it")
	AssertEqual("stale|0|22|", Ask({Windows: [0, 0]}))
	AssertEqual("stale|11|0|", Ask({Controls: [0, 0]}))
}
Test("UIA probe: a text read while the focus moved is not given", _UPR_Stale)
