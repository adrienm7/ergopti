; tests/unit/gestures/engine/test_config_reports.ahk

; ==============================================================================
; MODULE: Gesture Settings Reports And Accepted Values
; DESCRIPTION:
; Which values each parameter kind takes, what a defect says, what the slow-path
; timing and the touchpad restart report, and how a process handle is given back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; @returns {String} The message Fn throws, "" when it returns.
_GCR_Thrown(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return ""
}





; ==================================
; ==================================
; ======= 2/ Accepted values =======
; ==================================
; ==================================

_GCR_Accepted() {
	Vision := LLM_Vision_BackendChoices()[1]["value"]
	Languages := LLM_Translate_IsValid("fr") ? "fr" : "French"
	for Action, Value in Map("llm_prompt_prediction", "custom_prompt", "llm_screen_full", Vision,
			"llm_translate_selection", Languages) {
		ErrorText := ""
		AssertTrue(GestureValidateActionParameter(Action, Value, &ErrorText), Action . " accepts " . Value)
		AssertEqual("", ErrorText, Action)
	}
	ErrorText := ""
	AssertTrue(GestureValidateActionParameter("llm_prompt_prediction",
		"translate" . LLM_PROMPT_ACTION_SEPARATOR . "2" . LLM_PROMPT_ACTION_SEPARATOR . Languages, &ErrorText),
		"a prompt with its translation language")
	AssertFalse(GestureValidateActionParameter("llm_prompt_prediction",
		"translate" . LLM_PROMPT_ACTION_SEPARATOR . "2" . LLM_PROMPT_ACTION_SEPARATOR . " padded ", &ErrorText),
		"a language the translation refuses is refused with the prompt")
	AssertEqual(t("dialog.gestures.param_err_llm_prompt"), ErrorText)
}
Test("parameters: a prompt, a screen model and a language are accepted (gesture-parameter-accepted)",
	_GCR_Accepted)





; ==========================
; ==========================
; ======= 3/ Defects =======
; ==========================
; ==========================

_GCR_Kinds() {
	global GESTURE_ACTION_CATALOGUE
	Actions := GESTURE_ACTION_CATALOGUE.Actions
	Actions["_gcr_future"] := { Parameter: "future_kind", Confirm: false, LabelKey: "sg_actions.copy" }
	try {
		AssertEqual("No validator for parameter kind 'future_kind'.",
			_GCR_Thrown(() => GestureValidateActionParameter("_gcr_future", "Name")))
		AssertEqual("No prompt for the parameter of action '_gcr_future'.",
			_GCR_Thrown(() => GestureActionParameterPrompt("_gcr_future")))
	} finally Actions.Delete("_gcr_future")
}
Test("gestures: an unknown parameter kind is named in the defect (gesture-parameter-refusals)", _GCR_Kinds)

_GCR_Shortcut() {
	Caught := ""
	try GestureShortcutText("F1")
	catch ValueError as Err
		Caught := Err
	AssertEqual("A gesture shortcut names its modifiers and its key.", Caught.Message)
	AssertEqual("F1", Caught.Extra, "the shortcut at fault is given")
	AssertContains(Caught.What, "GestureShortcutText")
}
Test("gestures: a shortcut without a modifier says which one it is (gesture-setup-instructions)",
	_GCR_Shortcut)

_GCR_Scope() {
	AssertEqual("Gesture persistence cannot reset another configuration scope.",
		_GCR_Thrown(() => GestureScopeResetOperations("shortcuts", "clear")))
	Caught := ""
	Refused() {
		Caught := _GCR_Thrown(() => GestureScopeResetOperations("gestures", "clear"))
	}
	UpdaterDoubles_With([[TomlConfigForeignOwner, (*) => "Other"]], Refused)
	AssertEqual("The queued native setup marker has no matching gesture owner.", Caught)
	AssertEqual("Gesture restart reservation requires a starting candidate.",
		_GCR_Thrown(() => _GestureRestartReserve(0)))
}
Test("gestures: a reset or a restart asked wrongly says why (gesture-scope-reset)", _GCR_Scope)





; ==========================
; ==========================
; ======= 4/ Pickers =======
; ==========================
; ==========================

_GCR_NoWorkflow() {
	Boxes := []
	Result := []
	Box(Text, Title, Options) => Boxes.Push(Text)
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[WorkflowsChoices, (*) => []], [Ui_MsgBox, Box]],
		() => Result.Push(_GesturePickWorkflow("gesture__tap_3", "run_workflow", "title", "prompt", ""))))
	AssertFalse(Result[1])
	AssertEqual(t("workflows.none_defined"), Boxes[1])
	AssertContains(Log, "No workflow to assign: the user has none yet.")
}
Test("parameters: with no workflow the user is told and the log says so (gesture-parameter-workflow)",
	_GCR_NoWorkflow)

; A value that is not text is stored nowhere, so nothing is highlighted.
_GCR_NotText() {
	Selected := []
	Pick(Title, Label, Choices, Current) {
		Selected.Push(Current)
		return ""
	}
	Doubles := [[_GestureVisionPickBackend, Pick],
		[WorkflowsChoices, (*) => [Map("value", "one", "label", "One")]],
		[MenuItemRef_TrayChoices, (*) => []]]
	UpdaterDoubles_With(Doubles, () => (
		_GesturePickWorkflow("gesture__tap_3", "run_workflow", "title", "prompt", 0),
		_GesturePickMenuItem("gesture__tap_3", "menu_command", "title", "prompt", 0)))
	AssertEqual("", Selected[1])
	AssertEqual("", Selected[2])
}
Test("parameters: no stored value highlights nothing (gesture-parameter-workflow)", _GCR_NotText)

_GCR_DialogControls() {
	Seen := {}
	Title := "gcr-dialog"
	Look(Window) {
		for _, Control in Window {
			Control.GetPos(&X, &Y, &W, &H)
			if Control.Type == "ListBox"
				Seen.List := { X: X, Y: Y, W: W, H: H }
			else if Control.Type == "Button" && Control.Text == t("button.ok") {
				Seen.Ok := { X: X, Y: Y, W: W }
				Seen.Default := ControlGetStyle(Control.Hwnd) & 0xF
			} else if Control.Type == "Button"
				Seen.Cancel := { X: X, Y: Y }
		}
		Seen.Margin := Window.MarginX
		Seen.Hwnd := Window.Hwnd
		WinClose("ahk_id " . Window.Hwnd)
	}
	State := { Error: 0 }
	Watch := _GPW_OnWindow(Title, Look, State)
	try AssertEqual("", _GestureVisionPickBackend(Title, "Which one?", _GPW_Choices(), ""))
	finally SetTimer(Watch, 0)
	Assert(!State.Error, "the dialog was read")
	AssertEqual(1, Seen.Default, "Enter answers OK")
	AssertEqual(Seen.List.X, Seen.Ok.X, "OK starts under the list")
	Assert(Seen.Ok.Y >= Seen.List.Y + Seen.List.H, "below it")
	AssertEqual(Seen.Ok.Y, Seen.Cancel.Y, "Cancel sits on the same row")
	Assert(Seen.Cancel.X - (Seen.Ok.X + Seen.Ok.W) > 0 && Seen.Cancel.X - (Seen.Ok.X + Seen.Ok.W) <= Seen.Margin,
		"close beside it")
	AssertFalse(IsObject(GuiFromHwnd(Seen.Hwnd)), "a closed list is destroyed")
}
Test("parameters: the pick list keeps its buttons on one row below it (gesture-pick-list)",
	_GCR_DialogControls)





; ================================
; ================================
; ======= 5/ Action timing =======
; ================================
; ================================

_GCR_Timing() {
	global GESTURE_ACTIONS
	Timed := [], Results := [], Bindings := []
	Note(Segment, Start, Detail := "") => Timed.Push([Segment, Detail])
	Boom(*) {
		throw Error("action broke")
	}
	try {
		GESTURE_ACTIONS["_gcr_probe"] := { Fn: () => "done" }
		UpdaterDoubles_With([[HotPath_LogIfSlow, Note]],
			() => Results.Push(_GestureRunAction("_gcr_probe", "gesture__tap_3")))
		GESTURE_ACTIONS["_gcr_probe"] := { Fn: Boom }
		UpdaterLog_Of(() => UpdaterDoubles_With([[HotPath_LogIfSlow, Note]],
			() => _GestureRunAction("_gcr_probe", "gesture__tap_3")))
		UpdaterDoubles_With([[_GestureRunAction, (Name, Binding, Args*) => Bindings.Push(Binding)]],
			() => GestureInvokeAction("_gcr_probe"))
	} finally GESTURE_ACTIONS.Delete("_gcr_probe")
	AssertEqual("done", Results[1])
	AssertEqual("Gesture.Invoke", Timed[1][1])
	AssertEqual("_gcr_probe", Timed[1][2])
	AssertEqual("Gesture.Invoke", Timed[2][1], "a failing action is timed too")
	AssertEqual("_gcr_probe (threw)", Timed[2][2])
	AssertEqual("", Bindings[1], "an action invoked without a binding gets none")
}
Test("gestures: every action is timed under its name, failing or not (gesture-run)", _GCR_Timing)





; =================================
; =================================
; ======= 6/ Process handle =======
; =================================
; =================================

_GCR_Release() {
	Released := []
	Sys := { ReleaseProcessTarget: (This, Lease) => Released.Push(Lease) }
	Lease := { Pid: 7 }
	Target := { Hwnd: 1, ProcessLease: Lease, ProcessLeaseDeferred: true }
	_GestureReleaseProcessTarget(Target, Sys)
	AssertEqual(1, Released.Length)
	AssertTrue(Released[1] == Lease)
	AssertFalse(Target.HasOwnProp("ProcessLease"), "the handle is no longer the target's")
	AssertFalse(Target.HasOwnProp("ProcessLeaseDeferred"), "nor is it awaited")
	AssertTrue(Target.HasOwnProp("Hwnd"))
	_GestureReleaseProcessTarget(Target, Sys)
	AssertEqual(1, Released.Length, "a handle is closed once")
	Plain := { ProcessLease: Lease }
	_GestureReleaseProcessTarget(Plain, Sys)
	AssertEqual(2, Released.Length, "a handle nothing defers is closed too")
}
Test("gestures: a process handle is given back once, with nothing left on the target (gesture-confirm)",
	_GCR_Release)





; ==================================
; ==================================
; ======= 7/ Restart reports =======
; ==================================
; ==================================

_GCR_Reason(Payload) {
	Result := []
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[FSRead, (Path) => Payload]],
		() => Result.Push(_GestureRestartReadResult("C:\job.result"))))
	AssertFalse(Result[1])
	return Log
}

_GCR_Reasons() {
	AssertContains(_GCR_Reason("1`n`n  Access denied.`r`n"), "Touchpad restart worker failed: Access denied.")
	Log := _GCR_Reason("1`r`n`tNo device found")
	AssertContains(Log, "Touchpad restart worker failed: No device found.")
}
Test("gestures: the restart reason is read without the worker's blank lines (gesture-restart-poll)",
	_GCR_Reasons)

_GCR_Restart(Doubles, Job) {
	global _GestureRestartJob
	Saved := _GestureRestartJob
	Run := { Result: [], Log: "" }
	try {
		_GestureRestartJob := Job
		Run.Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles,
			() => Run.Result.Push(GestureRestartTouchpadDevice())))
	} finally _GestureRestartJob := Saved
	return Run
}

_GCR_Idle() => Map("epoch", 7, "pid", 0, "script", "", "result", "", "done", 0, "starting", false)

_GCR_CannotReserve() {
	Fail(*) {
		throw Error("no timer left")
	}
	Skip := [TouchpadRegistrySkipsDeviceRestart, (*) => false]
	Written := []
	Write := [FSWrite, (Path, Text) => Written.Push(Path)]
	Run := _GCR_Restart([Skip, Write, [_GestureRestartReserve, Fail]], _GCR_Idle())
	AssertFalse(Run.Result[1])
	AssertContains(Run.Log, "Could not arm touchpad restart completion: no timer left.")
	Run := _GCR_Restart([Skip, Write, [_GestureRestartReserve, (*) => false]], _GCR_Idle())
	AssertFalse(Run.Result[1])
	AssertContains(Run.Log, "Touchpad restart launch is already pending.")
	AssertEqual(0, Written.Length, "no worker is written without its reservation")
}
Test("gestures: a restart that cannot be reserved says why and writes nothing (gesture-restart-launch)",
	_GCR_CannotReserve)

; A finished worker whose process id is still alive (recycled) is read, not
; reported as running.
_GCR_RecycledPid() {
	Job := _GCR_Idle(), Job["pid"] := 99, Job["result"] := "C:\job.result"
	Polled := []
	Settle(Epoch) {
		Polled.Push(Epoch)
		Job["pid"] := 0
	}
	Run := _GCR_Restart([[TouchpadRegistrySkipsDeviceRestart, (*) => false], [FileExist, (Path) => "A"],
		[ProcessExist, (Pid) => 99], [_GestureRestartPoll, Settle], [_GestureRestartReserve, (*) => false]], Job)
	AssertEqual(1, Polled.Length)
	AssertFalse(InStr(Run.Log, "already running"))
}
Test("gestures: a written result wins over a live process id at the next restart (gesture-restart-launch)",
	_GCR_RecycledPid)

_GCR_PollWhileStarting() {
	global _GestureRestartJob
	Saved := _GestureRestartJob
	Timers := []
	Arm(Action, Period := "") => Timers.Push([Action, Period])
	try {
		_GestureRestartJob := _GCR_Idle()
		_GestureRestartJob["starting"] := true
		UpdaterDoubles_With([[SetTimer, Arm]], () => _GestureRestartPoll(7))
	} finally _GestureRestartJob := Saved
	AssertEqual(1, Timers.Length, "the launch is still under its UAC prompt")
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), Timers[1][2])
}
Test("gestures: a launch still starting is looked at again (gesture-restart-poll)", _GCR_PollWhileStarting)

_GCR_Reservation() {
	global _GestureRestartJob
	Saved := _GestureRestartJob
	Held := []
	try {
		_GestureRestartJob := _GCR_Idle()
		Candidate := _GCR_Idle(), Candidate["starting"] := true
		AssertTrue(_GestureRestartReserve(Candidate, (*) => Held.Push(A_IsCritical)))
	} finally _GestureRestartJob := Saved
	Assert(Held[1], "no other thread can reserve between the watch and the reservation")
}
Test("gestures: the restart reservation cannot be interrupted (gesture-restart-launch)", _GCR_Reservation)

_GCR_SetupStarts() {
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[TouchpadRegistryApply, (*) => false],
		[GestureSystemRequestRefresh, (*) => 0]], () => GestureAutoConfigureRegistry()))
	AssertContains(Log, "Auto-configuring touchpad gestures via registry")
}
Test("gestures: the automatic setup says it started (gesture-auto-configure)", _GCR_SetupStarts)





; =============================
; =============================
; ======= 8/ Reading ==========
; =============================
; =============================

; "_" is the file's "not set" mark: the slot keeps what it has, without a warning.
_GCR_Unset() {
	global GestureAssignments, GestureActionParameters, _IniCache
	Saved := [GestureAssignments, GestureActionParameters, _IniCache]
	Slot := GestureSlotIds()[1]
	try {
		GestureAssignments := Map(Slot, "copy")
		_IniCache := Map("gestures", Map(Slot, "_"))
		Log := UpdaterLog_Of(GesturesReadConfig)
		AssertEqual("copy", GestureAssignments[Slot])
		AssertFalse(InStr(Log, "unknown action"))
	} finally {
		GestureAssignments := Saved[1], GestureActionParameters := Saved[2], _IniCache := Saved[3]
	}
}
Test("gestures: an unset slot keeps its assignment silently (gesture-read)", _GCR_Unset)
