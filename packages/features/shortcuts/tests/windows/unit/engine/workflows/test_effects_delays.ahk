; tests/unit/shortcuts/engine/workflows/test_effects_delays.ahk

; ==============================================================================
; MODULE: User Workflow Effects, delays, numbering and release (Windows)
; DESCRIPTION:
; What workflows/engine/effects.ahk hands to the functions it calls: the delay
; of a timer, the level of a notice, the numbers of its private files, a
; refusal without a reason, and what a stopped owner gives back.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Delays and notices ==============
; ============================================
; ============================================

; The delays of the one-shot timers Body arms, none of which is started.
_A5D_Delays(Body) {
	Delays := []
	_A5X_WithStub(TimerArmOneShotMs, (Self, Callback, Delay) => Delays.Push(Delay), Body)
	return Delays
}

_A5D_TimerDelays() {
	Delays := _A5D_Delays(() => _WorkflowAfter(0, (*) => 0))
	AssertEqual(1, Delays[1], "a wait of no duration lasts the shortest timer")
	Delays := _A5D_Delays(() => _WorkflowAfter(70, (*) => 0))
	AssertEqual(70, Delays[1])
	Saved := WorkflowsModule.Owner
	try {
		WorkflowsModule.Owner := { IsRunning: (*) => true, AbortAll: (*) => 0 }
		Delays := _A5D_Delays(() => _WorkflowOnKeyDown(0, 0x1B, 1))
		AssertEqual(1, Delays.Length, "Escape stops the runs after the key event")
		AssertEqual(1, Delays[1], "at once")
		AssertFalse(WorkflowsOnEscape(), "a run that ended meanwhile is not reported as stopped")
	} finally WorkflowsModule.Owner := Saved
}
Test("workflow effects: waits and Escape arm the shortest timers (a5-delays)", _A5D_TimerDelays)

_A5D_BindingDelay() {
	global GestureActionParameters
	Key := GestureActionParameterKey("a5_delay", "run_workflow")
	try {
		GestureActionParameters[Key] := "wf_1"
		Delays := _A5D_Delays(() => WorkflowsRunBinding("a5_delay"))
		AssertEqual(1, Delays.Length)
		AssertEqual(1, Delays[1], "a binding's workflow runs on the next timer turn")
	} finally GestureActionParameters.Delete(Key)
}
Test("workflow owner: a binding's run is deferred by the shortest timer (a5-delays)", _A5D_BindingDelay)

_A5D_NoticeLevel() {
	Sent := []
	_A5X_WithStub(NotifierSend, (Self, Message, Opts, *) => (Sent.Push(Opts), true),
		() => _A5P_Ok(_WorkflowNotify, "a5"))
	AssertEqual("info", Sent[1]["level"], "a workflow's notice is an information")
}
Test("workflow ports: a notify step asks for an information notice (a5-delays)", _A5D_NoticeLevel)




; ============================================
; ============================================
; ======= 2/ Private files ===================
; ============================================
; ============================================

_A5D_CaptureNumber() {
	global USER_COMMAND_OUT_VARIABLE
	Path := _A5S_Run("echo %" . USER_COMMAND_OUT_VARIABLE . "%").Value
	AssertTrue(RegExMatch(Path, "_(-?\d+)\.out$", &Found), "a numbered capture: " . Path)
	return Integer(Found[1])
}
_A5D_CapturesInTurn() {
	First := _A5D_CaptureNumber()
	AssertEqual(First + 1, _A5D_CaptureNumber(), "each command takes the next number")
}
Test("workflow shell: captures are numbered in turn (a5-delays)", _A5D_CapturesInTurn)

_A5D_TemplateNumbers() {
	_A5V_WithService(_A5D_TemplateNumbersBody)
}
_A5D_TemplateNumbersBody(Queue) {
	Numbers := []
	Done := (Value, *) => Numbers.Push(Integer(RegExReplace(Value["path"], ".*workflow_template_(-?\d+)\.png$", "$1")))
	loop 2 {
		Bytes := Buffer(16, 0x50 + A_Index)
		NumPut("Int64", A_TickCount, Bytes)
		_WorkflowTemplate(Bytes, "a5", Done)
	}
	AssertEqual(Numbers[1] + 1, Numbers[2], "each new image takes the next number")
}
Test("workflow vision: template files are numbered in turn (a5-delays)", _A5D_TemplateNumbers)

_A5D_RefusalWithoutReason() {
	_A5V_WithService(_A5D_RefusalBody)
}
_A5D_RefusalBody(Queue) {
	Answers := []
	_A5X_WithStub(ScreenVisionCaptureRegion, (Self, Rect, Callback) => Callback.Call(0),
		() => _WorkflowCapture("full", (Value, Reason := "unset") => Answers.Push([Value, Reason])))
	AssertEqual(1, Answers.Length)
	AssertEqual(0, Answers[1][1])
	AssertEqual("", Answers[1][2], "a refusal that names no reason gives none")
}
Test("workflow vision: a capture refused without a reason says none (a5-delays)", _A5D_RefusalWithoutReason)

; An unread front process holds no application name.
_A5D_UnreadFront() {
	Answers := []
	_A5X_WithStub(WMGetFocused, (*) => Map("hwnd", 0, "title", "", "process", ""),
		() => _WorkflowAppFront("code", (Ok, Front) => Answers.Push(Front)))
	AssertEqual(0, Answers[1] ? 1 : 0)
}
Test("workflow ports: an unread front window matches no application (a5-delays)", _A5D_UnreadFront)




; ============================================
; ============================================
; ======= 3/ Release =========================
; ============================================
; ============================================

_A5D_Released() {
	_A5O_WithOwner(Map(), (*) => 0)
	AssertEqual(0, WorkflowsModule.Owner, "a stopped module holds no owner")
	AssertEqual(0, WorkflowsModule.Given, "nor the ports it was given")
	try {
		WorkflowsInit()
		AssertEqual(0, WorkflowsModule.Given, "the Windows ports are no given ports")
	} finally {
		WorkflowsStop()
		HookDispatcher.Unregister(HookDispatcherConst.EVT_KB_DOWN, _WorkflowOnKeyDown)
	}
}
Test("workflow owner: stopping releases the owner and its ports (a5-delays)", _A5D_Released)
