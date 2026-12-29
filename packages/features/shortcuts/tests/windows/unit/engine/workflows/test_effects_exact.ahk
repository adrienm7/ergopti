; tests/unit/shortcuts/engine/workflows/test_effects_exact.ahk

; ==============================================================================
; MODULE: User Workflow Effects, the exact answers (Windows)
; DESCRIPTION:
; What workflows/engine/effects.ahk does where the exact thing matters: the
; errors that name their thrower, the capture files of a command, the vision
; service started before a scan, a monitor away from the origin, one click per
; found target, and the ports and deadlines a caller hands the owner.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Stubs ===========================
; ============================================
; ============================================

; Runs Body while calls of Target run Stub; the function is restored after.
_A5X_WithStub(Target, Stub, Body) {
	Object.Prototype.DefineProp.Call(Target, "Call", { Call: Stub })
	try Body.Call()
	finally Object.Prototype.DeleteProp.Call(Target, "Call")
}

_A5X_Caught(Call) {
	try Call.Call()
	catch Error as Err
		return Err
	return 0
}




; ============================================
; ============================================
; ======= 2/ Errors and answers ==============
; ============================================
; ============================================

_A5X_Errors() {
	P := _A5E_Performer()
	Err := _A5X_Caught(() => P.Effects.Perform(Map("op", "teleport"), P.Done))
	AssertEqual("No workflow performer for effect teleport.", Err.Message)
	AssertContains(Err.What, "Perform", "the error names the method that refused")
	Err := _A5X_Caught(() => P.Effects.Perform(Map("op", "probe", "condition", Map("type", "moon")), P.Done))
	AssertEqual("No workflow probe for condition moon.", Err.Message)
	AssertContains(Err.What, "Probe")
	Folder := _A5O_Folder()
	try {
		DirCreate(Folder . "\stage.json.partial")
		DirCreate(Folder . "\replace.json")
		for Name in ["stage.json", "replace.json"] {
			Err := _A5X_Caught(_WorkflowWriteConfigFile.Bind(Folder . "\" . Name, "x"))
			AssertEqual("_WorkflowWriteConfigFile", Err.What, Name)
		}
	} finally DirDelete(Folder, true)
}
Test("workflow effects: a refusal says who refused (a5-exact)", _A5X_Errors)

_A5X_SecondInit() {
	_A5O_WithOwner(Map(), _A5X_SecondInitBody)
}
_A5X_SecondInitBody(*) {
	Err := _A5X_Caught(() => WorkflowsInit(Map()))
	AssertEqual("The workflow owner is already initialized with other ports.", Err.Message)
	AssertEqual("WorkflowsInit", Err.What)
}
Test("workflow owner: a second set of ports is refused by name (a5-exact)", _A5X_SecondInit)

_A5X_NoWorkflow() {
	Screen := _A5E_Screen()
	P := _A5E_Performer(Map("screen", Screen))
	P.Effects.Perform(Map("op", "capture"), P.Done)
	AssertEqual(0, Screen.Calls[1].Workflow, "a step performed outside a run has no workflow")
}
Test("workflow effects: a screen step outside a run carries no workflow (a5-exact)", _A5X_NoWorkflow)

_A5X_StepValues() {
	Seen := []
	Invoke := (Action, Binding) => (Seen.Push(GestureGetActionParameter(Binding, Action)), "")
	AssertTrue(WorkflowStepRunAction("send_text", "mutated", Invoke), "any text is a value")
	AssertEqual("mutated", Seen[1])
}
Test("workflow effects: a text step hands its text to the action (a5-exact)", _A5X_StepValues)

_A5X_FrontPrefix() {
	Window := Gui("+AlwaysOnTop", "a5 workflow prefix")
	Window.Show("w120 h60")
	try {
		WinActivate(Window.Hwnd)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0))
		Prefix := SubStr(WinGetProcessName(Window.Hwnd), 1, 5)
		Front := _A5P_Answers(_WorkflowAppFront, Prefix)
		AssertTrue(Front[1][2], "the start of the process name matches: " . Prefix)
	} finally Window.Destroy()
}
Test("workflow ports: the front application matches the start of its name (a5-exact)", _A5X_FrontPrefix)

_A5X_Entry() {
	Ran := []
	Ports := Map("execute", (Action) => (Ran.Push(Action), true), "parameter_spec", (*) => "")
	Log := _A5P_Log(() => AssertTrue(WorkflowsRunEntryAction(Map("action", "select_all"), Ports)))
	AssertFalse(InStr(Log, "did not run"), "an action that ran warns of nothing")
	Ports["parameter_spec"] := (*) => "text"
	AssertFalse(WorkflowsRunEntryAction(Map("action", "select_all"), Ports), "the given specification is asked")
	AssertEqual(1, Ran.Length)
	Log := _A5P_Log(() => AssertFalse(WorkflowsRunBinding()))
	AssertContains(Log, "run_workflow ignored for binding '': no valid workflow is stored.")
}
Test("workflow owner: an entry action obeys the given specification (a5-exact)", _A5X_Entry)




; ============================================
; ============================================
; ======= 3/ Shell ===========================
; ============================================
; ============================================

_A5X_CaptureNames() {
	global USER_COMMAND_OUT_VARIABLE, USER_COMMAND_ERR_VARIABLE
	Run := _A5S_Run("echo %" . USER_COMMAND_OUT_VARIABLE . "%^|%" . USER_COMMAND_ERR_VARIABLE . "%")
	Paths := StrSplit(Run.Value, "|")
	AssertEqual(2, Paths.Length, Run.Value)
	Start := A_Temp . "\ergopti_workflow_shell_" . ProcessExist() . "_"
	AssertEqual(Start, SubStr(Paths[1], 1, StrLen(Start)), "a private capture of this process")
	Number := SubStr(Paths[1], StrLen(Start) + 1, -4)
	AssertTrue(Number is Integer || RegExMatch(Number, "^-?\d+$"), "numbered: " . Paths[1])
	AssertEqual(Start . Number . ".out", Paths[1])
	AssertEqual(Start . Number . ".err", Paths[2], "its errors beside it")
}
Test("workflow shell: the captures are private files of this process (a5-exact)", _A5X_CaptureNames)

_A5X_Unbuildable() {
	Answers := []
	Cancel := 1
	Log := _A5P_Log(() => Cancel := _WorkflowShell("echo x", Map("A=B", "x"), 1000, (Ok, Value) => Answers.Push([Ok, Value])))
	AssertEqual(1, Answers.Length)
	AssertEqual(0, Answers[1][1])
	AssertEqual("step_failed", Answers[1][2])
	AssertContains(Log, "shell step could not start (")
}
Test("workflow shell: a command that cannot be prepared is reported (a5-exact)", _A5X_Unbuildable)

_A5X_LateEnd() {
	State := _A5S_State("o", "e")
	AssertEqual(1, _WorkflowShellDone(State, 1), "a failed child is handled")
	Log := _A5P_Log(() => _WorkflowShellDone(State, 5))
	AssertEqual("", Log, "a late end says nothing")
	Limit := TimingsGet("limits", "user_action_output_bytes")
	Long := ""
	loop Limit + 1
		Long .= "a"
	AssertEqual(1, _WorkflowShellDone(_A5S_State(Long), 0), "an oversized output is handled")
}
Test("workflow shell: every end of a child is handled once (a5-exact)", _A5X_LateEnd)




; ============================================
; ============================================
; ======= 4/ Vision ==========================
; ============================================
; ============================================

; Every scan starts the vision service first.
_A5X_VisionStarted() {
	_A5V_WithService(_A5X_VisionStartedBody)
}
_A5X_VisionStartedBody(Queue) {
	Starts := []
	_A5X_WithStub(AutoClickVision, (*) => (Starts.Push(1), true), () => _A5X_Scans(Queue, Starts))
	AssertEqual(3, Starts.Length, "once for each use")
}
_A5X_Scans(Queue, Starts) {
	Done := (*) => 0
	_WorkflowCapture("full", Done)
	AssertEqual(1, Starts.Length, "before a full capture")
	_WorkflowWindowImage(Done)
	AssertEqual(2, Starts.Length, "before a window capture")
	Bytes := Buffer(16, 0x43)
	NumPut("Int64", A_TickCount, Bytes)
	_WorkflowTemplate(Bytes, "a5", Done)
	AssertEqual(3, Starts.Length, "before a template is written")
}
Test("workflow vision: the service is started before each use (a5-exact)", _A5X_VisionStarted)

_A5X_NoForeground() {
	Answers := []
	_A5X_WithStub(WIGetForegroundHwnd, (*) => 0,
		() => _WorkflowWindowImage((Value, Reason := "") => Answers.Push([Value, Reason])))
	AssertEqual(1, Answers.Length)
	AssertEqual(0, Answers[1][1])
	AssertEqual("no_foreground_window", Answers[1][2])
}
Test("workflow vision: without a front window the capture says so (a5-exact)", _A5X_NoForeground)

_A5X_AwayMonitor() {
	_A5V_WithService(_A5X_AwayMonitorBody)
}
_A5X_AwayMonitorBody(Queue) {
	Bounds := Map("left", 100, "top", 50, "right", 420, "bottom", 290)
	_A5X_WithStub(MCGetMonitorBounds, (*) => Bounds, () => _WorkflowCapture("full", (*) => 0))
	Rect := _A5V_Request(Queue).Body["rect"]
	AssertEqual(100, Rect["x"])
	AssertEqual(50, Rect["y"])
	AssertEqual(320, Rect["width"], "the monitor's width, wherever it starts")
	AssertEqual(240, Rect["height"])
}
Test("workflow vision: a full capture takes the primary monitor's size (a5-exact)", _A5X_AwayMonitor)

_A5X_TemplateRefusal() {
	_A5V_WithService(_A5X_TemplateRefusalBody)
}
_A5X_TemplateRefusalBody(Queue) {
	Answers := []
	Bytes := Buffer(16, 0x44)
	NumPut("Int64", A_TickCount, Bytes)
	ScreenVisionOwner.state := "stopped"
	try _WorkflowTemplate(Bytes, "a5", (Value, Reason := "") => Answers.Push(Value))
	finally ScreenVisionOwner.state := "ready"
	AssertEqual(0, Answers[1], "a refusal carries no template")
}
Test("workflow vision: a refused template carries nothing (a5-exact)", _A5X_TemplateRefusal)

_A5X_OneClick() {
	Saved := MCGetPos()
	Window := Gui("+AlwaysOnTop -Caption -DPIScale", "a5 workflow one click")
	Seen := []
	Note := (wParam, lParam, Msg, Hwnd) => (Hwnd == Window.Hwnd ? Seen.Push(Msg) : 0)
	try {
		Window.Show("x40 y40 w200 h200")
		WinActivate(Window.Hwnd)
		for Msg in [0x201, 0x203, 0x204]
			OnMessage(Msg, Note)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0))
		WinGetClientPos(&X, &Y, , , Window.Hwnd)
		_WorkflowVisionPorts()["click"].Call(X + 40, Y + 40, "left", (*) => 0)
		; Input arrives in order: once the right click is seen, the left ones all are.
		_WorkflowMouseClick(X + 150, Y + 150, "right", 1, (*) => 0)
		AssertTrue(_A5P_Wait(() => Seen.Length >= 2 && Seen[-1] == 0x204))
		AssertEqual(2, Seen.Length, "a found target is clicked once")
	} finally {
		for Msg in [0x201, 0x203, 0x204]
			OnMessage(Msg, Note, 0)
		Window.Destroy()
		MCSetPos(Saved["x"], Saved["y"])
	}
}
Test("workflow vision: a found target is clicked once (a5-exact)", _A5X_OneClick)




; ============================================
; ============================================
; ======= 5/ Given ports =====================
; ============================================
; ============================================

; The deadlines and the screen port a caller hands the owner are the ones used.
_A5X_GivenPorts() {
	WorkflowsStop()
	Delays := []
	Screen := _A5E_Screen()
	Files := _TWFR_Files('[{"kind":"shell","command":"ver"}]', '[{"kind":"ocr","mode":"full","into":"t"}]')
	try {
		Owner := WorkflowsInit(Map(
			"effects", Map("screen", Screen, "after", (Ms, Fn) => (Delays.Push(Ms), () => 0),
				"shell", (*) => 0),
			"store", Map("path", (Name) => "C:\cfg\" . Name, "read", (Path) => Files.Get(Path, 0),
				"write", (Path, Text) => 0),
			"notify", (*) => 0, "watch_escape", (*) => 0,
			"timeouts", Map("step_timeout_ms", 11, "screen_step_timeout_ms", 22, "shell_timeout_ms", 33,
				"wait_max_ms", 600000, "wait_for_poll_ms", 5)))
		Owner.RunAction(Map("id", "wf_1"))
		AssertEqual(33, Delays[1], "the given shell deadline")
		Owner.RunAction(Map("id", "wf_2"))
		AssertEqual(1, Screen.Calls.Length, "the given screen port")
		AssertEqual("ocr", Screen.Calls[1].Name)
	} finally WorkflowsStop()
}
Test("workflow owner: it uses the deadlines and screen port it is given (a5-exact)", _A5X_GivenPorts)
