; tests/unit/shortcuts/engine/workflows/test_editor_host_answers.ahk

; ==============================================================================
; MODULE: User Workflows Editor, the exact answers (Windows)
; DESCRIPTION:
; What workflows/engine/editor_host.ahk answers where the page or a caller needs
; the exact thing: the end of a test run, a message without an id, a binding
; dropped once, the errors that name their thrower, and an open picker that
; takes only an existing file.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Answers to the page =============
; ============================================
; ============================================

_A5N_TestRunEnds() {
	T := _A5H_Host()
	Json := '{"action":"test_run","id":"wf_1","doc":' . _A5H_Doc('[{"kind":"wait","duration_ms":5}]') . '}'
	_A5H_Send(T, Json)
	AssertEqual(0, _A5H_Pushes(T, "onRunEnd").Length, "a started run has not ended")
	_A5H_Send(T, Json)
	Ends := _A5H_Pushes(T, "onRunEnd")
	AssertEqual(1, Ends.Length)
	AssertEqual("failed", Ends[1]["op"], "a second run is told as a failed one")
	T.Owner.AbortAll()
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"test_run","id":"wf_1","doc":{"workflows":[{"id":"wf_1"}]}}')
	AssertEqual("failed", _A5H_Pushes(T, "onRunEnd")[1]["op"], "so is a run of an invalid workflow")
}
Test("workflows editor: a test run that cannot start ends as failed (a5-answers)", _A5N_TestRunEnds)

; A workflow the page holds without an id yet, tested by a message without one.
_A5N_NoId() {
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"test_run","doc":{"workflows":[{"name":"New"}]}}')
	Refusals := _A5H_Pushes(T, "onSaved")
	AssertEqual(1, Refusals.Length, "the page is told what the workflow lacks")
	_A5H_AssertRefusal(Refusals[1], "missing_field", "/id")
}
Test("workflows editor: testing a workflow without an id names the missing field (a5-answers)", _A5N_NoId)




; ============================================
; ============================================
; ======= 2/ The waiting binding =============
; ============================================
; ============================================

_A5N_DroppedOnce() {
	Slot := _WorkflowEditorCreationSlot()
	Saved := Slot.Pending
	try {
		Slot.Pending := 0
		Log := _A5P_Log(WorkflowEditorForgetCreation)
		AssertFalse(InStr(Log, "request is dropped"), "nothing waited, nothing is dropped")
		WorkflowEditorWatchCreation((*) => 0, { Load: (*) => 0 })
		Log := _A5P_Log(WorkflowEditorForgetCreation)
		AssertContains(Log, "The editor closed: the « New workflow » request is dropped.")
		AssertFalse(IsObject(Slot.Pending))
	} finally Slot.Pending := Saved
}
Test("workflows editor: a dropped binding is reported once, when one waited (a5-answers)", _A5N_DroppedOnce)

; The error a call raises, or 0.
_A5N_Caught(Call) {
	try Call.Call()
	catch Error as Err
		return Err
	return 0
}

_A5N_Errors() {
	Ports := _A5H_Host().Ports.Clone()
	Ports["owner"] := {}
	Err := _A5N_Caught(() => WorkflowEditorHost(Ports))
	AssertTrue(Err is TypeError)
	AssertEqual("A workflow editor host needs the workflow owner.", Err.Message)
	AssertContains(Err.What, "__New", "the error names the constructor that refused")
	Err := _A5N_Caught(() => WorkflowEditorWatchCreation(0, { Load: (*) => 0 }))
	AssertTrue(Err is TypeError)
	AssertEqual("A creation watch needs its callback.", Err.Message)
	AssertEqual("WorkflowEditorWatchCreation", Err.What)
}
Test("workflows editor: a refused construction or watch says who refused and why (a5-answers)", _A5N_Errors)




; ============================================
; ============================================
; ======= 3/ The open picker =================
; ============================================
; ============================================

; Names a file that does not exist and accepts, then dismisses every dialog.
_A5N_Accept(State) {
	Hwnd := WinExist("ahk_class #32770 ahk_pid " . ProcessExist())
	if !Hwnd
		return
	if !State.Typed {
		State.Typed := true
		ControlSetText(State.Name, "Edit1", Hwnd)
		ControlClick("Button1", Hwnd)
		return
	}
	WinClose(Hwnd)
}

_A5N_MissingFile() {
	State := { Typed: false, Name: "a5_no_such_workflows_" . ProcessExist() . ".json" }
	Watch := _A5N_Accept.Bind(State)
	Answer := "unanswered"
	SetTimer(Watch, 200)
	try Answer := _WorkflowEditorPickPath(false, "workflows")
	finally SetTimer(Watch, 0)
	AssertTrue(State.Typed, "the dialog was driven")
	AssertEqual("", Answer, "a file that does not exist cannot be opened")
}
Test("workflows editor: the open picker takes only an existing file (a5-answers)", _A5N_MissingFile)
