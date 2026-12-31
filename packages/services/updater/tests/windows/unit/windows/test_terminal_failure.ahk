; tests/unit/updater/windows/test_terminal_failure.ahk

; ==============================================================================
; MODULE: Terminal Failure Transfer Tests
; DESCRIPTION:
; A check or a test that failed hands its safe report over, so that the user can
; act on it after the request itself is over. These cases say when the transfer
; is taken, who may take it back, and that one scope shows one failure.
;
; FEATURES & RATIONALE:
; 1. Asking whether a request is current runs its own code, which can publish or
;    retire meanwhile: every question is answered that way in a case.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UTF_Test(Name, Body) {
	Test("terminal failure: " . Name, (*) => _UTF_Scope(Body))
}

; Runs one case with no failure transferred yet.
_UTF_Scope(Body) {
	Owners := ManagedNetworkTerminalFailure.Owners
	Intents := ManagedNetworkTerminalFailure.Intents
	ManagedNetworkTerminalFailure.Owners := Map()
	ManagedNetworkTerminalFailure.Intents := Map()
	try _UFW_Scope(Body)
	finally {
		ManagedNetworkTerminalFailure.Owners := Owners
		ManagedNetworkTerminalFailure.Intents := Intents
	}
}

_UTF_Publish(Scope, SourceCurrent := _UFS_Yes, RetryFn := 0, PresentFn := 0, Report := _MTF_Report()) {
	return ManagedNetworkTerminalFailure.Publish(Scope, Report, SourceCurrent, "update_check.window_title", RetryFn, PresentFn)
}

_UTF_Owner(Scope) => ManagedNetworkTerminalFailure.Owners.Get(Scope, 0)

; A presenter that notes what it is given and answers Answer.
_UTF_Presenter(Seen, Answer := true) {
	return (Report, Owner, CurrentFn, RetryFn, ClosedFn) => (Seen.Push({Report: Report, Owner: Owner,
		Current: CurrentFn, Retry: RetryFn, Closed: ClosedFn}), Answer)
}





; ===========================
; ===========================
; ======= 2/ Transfer =======
; ===========================
; ===========================

_UTF_Window(State, Browser) {
	Retries := []
	AssertTrue(_UTF_Publish("check", , () => (Retries.Push(_UTF_Owner("check")), true)))
	Host := ManagedDownloadFailureWindow.Current
	AssertEqual(WindowTitle(t("update_check.window_title")), Host.Gui.Title)
	AssertTrue(Host.Failure.Owner == _UTF_Owner("check"))
	Browser.Page.Loaded()
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(1, Retries.Length, "the retry button starts the request again, once")
	AssertEqual(0, Retries[1], "with the failure already given up")
	_UFW_AssertGone(Host, Browser)
	AssertTrue(_UTF_Publish("check"))
	Host := ManagedDownloadFailureWindow.Current
	AssertEqual(0, InStr(Host.Failure.Json(), '"retry"'), "without a way to start again none is offered")
	Host.Close()
	AssertEqual(0, _UTF_Owner("check"), "closing the window gives the failure up")
}
_UTF_Test("it opens the failure window and gives it up with it", _UTF_Window)

_UTF_Refusals(State, Browser) {
	Seen := []
	Present := _UTF_Presenter(Seen)
	AssertEqual(false, _UTF_Publish("check", (*) => false, , Present), "a request that is over hands nothing over")
	AssertEqual(false, _UTF_Publish("check", 0, , Present), "nor does one that cannot tell")
	Report := _MTF_Report()
	Report["message_key"] := "network.failure.disk"
	AssertEqual(false, _UTF_Publish("check", , , Present, Report), "a report in the wrong words is refused")
	AssertEqual(0, Seen.Length)
	AssertEqual(0, ManagedNetworkTerminalFailure.Intents.Count)
	for Answer in [false, "1", 0] {
		AssertEqual(false, _UTF_Publish("check", , , _UTF_Presenter(Seen, Answer)), "a presenter that refuses")
		AssertEqual(0, _UTF_Owner("check"))
	}
	AssertEqual(false, _UTF_Publish("check", , , _UFW_Refuse), "a presenter that breaks")
	AssertEqual(0, _UTF_Owner("check"))
}
_UTF_Test("only a current request with a safe report is taken", _UTF_Refusals)

_UTF_SafeReport(State, Browser) {
	Seen := []
	Report := _MTF_Report()
	Report["private_url"] := "https://user:secret@example.invalid/"
	AssertTrue(_UTF_Publish("check", , , _UTF_Presenter(Seen), Report))
	AssertEqual("proxy", Seen[1].Report["cause"])
	AssertEqual(false, Seen[1].Report.Has("private_url"), "the window never gets the request's own details")
	AssertEqual(0, Seen[1].Retry)
	AssertTrue(Seen[1].Owner == _UTF_Owner("check"))
	AssertTrue(Seen[1].Current.Call())
	AssertEqual(0, Browser.Asked.Length, "a presenter of the caller's own opens no window")
}
_UTF_Test("the window gets the safe report alone", _UTF_SafeReport)

_UTF_Reentrancy(State, Browser) {
	; The request is asked twice before its failure is taken; each answer can
	; publish a newer failure, or retire the scope.
	for At in [1, 2]
		for Kind, Act in Map("published", () => _UTF_Publish("check", , , _UTF_Presenter([])),
			"retired", () => ManagedNetworkTerminalFailure.Retire("check"))
			_UTF_ReentrancyAt(At, Kind, Act)
	Former := {CurrentFn: _UFS_Yes}
	Asked := []
	AssertTrue(_UTF_Publish("check", (*) => (Asked.Push(ManagedNetworkTerminalFailure.Retire("check", Former)), true), , _UTF_Presenter([])),
		"retiring a former failure does not stop the next one")
	AssertTrue(Asked.Length > 1)
	; The presenter can do the same.
	Newer := []
	AssertEqual(false, _UTF_Publish("check", , , (*) => _UTF_Publish("check", , , _UTF_Presenter(Newer))))
	AssertTrue(_UTF_Owner("check") == Newer[1].Owner, "the failure published last keeps the scope")
	AssertEqual(false, _UTF_Publish("check", , , (*) => (ManagedNetworkTerminalFailure.Retire("check"), true)))
	AssertEqual(0, _UTF_Owner("check"))
}
_UTF_ReentrancyAt(At, Kind, Act) {
	Label := Kind . " at question " . At
	ManagedNetworkTerminalFailure.Owners := Map()
	Asked := [], Seen := [], Held := []
	Current(*) {
		Asked.Push(1)
		if Asked.Length == At {
			Act.Call()
			Held.Push(_UTF_Owner("check"))
		}
		return true
	}
	Answer := _UTF_Publish("check", Current, , _UTF_Presenter(Seen))
	if At == 1 {
		AssertTrue(Answer, Label . ": the failure was not taken yet, so it comes last")
		AssertTrue(_UTF_Owner("check") == Seen[1].Owner, Label)
	} else {
		AssertEqual(false, Answer, Label)
		AssertEqual(0, Seen.Length, Label . ": the older failure is never shown")
		AssertTrue(_UTF_Owner("check") == Held[1], Label)
	}
}
_UTF_Test("the last failure published wins", _UTF_Reentrancy)

_UTF_EndsBeforeShown(State, Browser) {
	Asked := [], Seen := []
	AssertEqual(false, _UTF_Publish("check", (*) => (Asked.Push(1), Asked.Length < 2), , _UTF_Presenter(Seen)),
		"a request that ends while the former failure goes is not shown")
	AssertEqual(0, Seen.Length)
	AssertEqual(0, _UTF_Owner("check"))
}
_UTF_Test("a request that ends meanwhile is dropped", _UTF_EndsBeforeShown)





; =============================
; =============================
; ======= 3/ Retirement =======
; =============================
; =============================

_UTF_OneFailurePerScope(State, Browser) {
	First := [], Second := [], Other := []
	AssertTrue(_UTF_Publish("check", , , _UTF_Presenter(First)))
	AssertTrue(_UTF_Publish("test", , , _UTF_Presenter(Other)))
	AssertTrue(_UTF_Publish("check", , _UFS_Yes, _UTF_Presenter(Second)))
	AssertEqual(false, First[1].Current.Call(), "the replaced failure is over")
	AssertTrue(Second[1].Current.Call())
	AssertTrue(Other[1].Current.Call(), "another scope keeps its own")
	First[1].Closed.Call()
	AssertTrue(Second[1].Current.Call(), "the old window's closure leaves the new failure")
	AssertEqual(false, ManagedNetworkTerminalFailure.Retire("check", First[1].Owner))
	AssertTrue(Second[1].Current.Call(), "and so does its retirement")
	AssertTrue(ManagedNetworkTerminalFailure.Retire("check", Second[1].Owner))
	AssertEqual(false, Second[1].Current.Call())
	AssertEqual(false, Second[1].Retry.Call(), "a failure given up starts nothing again")
	AssertEqual(false, ManagedNetworkTerminalFailure.Retire("check"), "there is nothing left to retire")
	AssertTrue(ManagedNetworkTerminalFailure.Retire("test"))
}
_UTF_Test("one scope holds one failure", _UTF_OneFailurePerScope)

_UTF_RetiresItsWindow(State, Browser) {
	AssertTrue(_UTF_Publish("check"))
	Host := ManagedDownloadFailureWindow.Current
	AssertTrue(_UTF_Publish("test", , , _UTF_Presenter([])))
	AssertTrue(ManagedNetworkTerminalFailure.Retire("test"))
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "another scope's window stays")
	AssertTrue(ManagedNetworkTerminalFailure.Retire("check"))
	_UFW_AssertGone(Host, Browser)
	AssertTrue(_UTF_Publish("check"))
	Host := ManagedDownloadFailureWindow.Current
	AssertTrue(_UTF_Publish("test"), "a failure of another scope takes the open window")
	AssertTrue(ManagedDownloadFailureWindow.Current == Host)
	AssertEqual(0, _UTF_Owner("check"), "whose former failure is over")
}
_UTF_Test("retiring a failure closes its window alone", _UTF_RetiresItsWindow)

_UTF_CurrentAnswers(State, Browser) {
	Seen := []
	Answers := [true]
	AssertTrue(_UTF_Publish("check", (*) => Answers[1], () => Answers[2], _UTF_Presenter(Seen)))
	Current := Seen[1].Current
	for Answer in [false, "1"] {
		Answers[1] := Answer
		AssertEqual(false, Current.Call(), "only a plain yes is current")
	}
	Answers[1] := true
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		AssertEqual(false, Current.Call(), "nothing is current while paused")
	} finally Suspend(WasSuspended)
	AssertTrue(Current.Call())
	for Answer in [false, "1", true] {
		Answers.Length := 1
		Answers.Push(Answer)
		AssertTrue(_UTF_Publish("check", _UFS_Yes, () => Answers[2], _UTF_Presenter(Seen)))
		AssertEqual(A_Index == 3, Seen[Seen.Length].Retry.Call(), "the retry's own answer is passed on")
	}
	ManagedNetworkTerminalFailure.Retire("check")
	AssertEqual(false, _UTF_Publish("check", (*) => _UTF_Held(), , _UTF_Presenter(Seen)),
		"a request that breaks when asked is not current")
	AssertTrue(_UTF_Publish("check", _UFS_Yes, , _UTF_Presenter(Seen)))
	_UTF_Owner("check").CurrentFn := (*) => ManagedNetworkTerminalFailure.Retire("check")
	AssertEqual(false, Seen[Seen.Length].Current.Call(), "retired by its own answer, it is over")
}
; Current until its failure is taken, broken afterwards.
_UTF_Held() {
	if _UTF_Owner("check")
		throw ValueError("The request broke")
	return true
}
_UTF_Test("a failure is current while its request says so", _UTF_CurrentAnswers)
