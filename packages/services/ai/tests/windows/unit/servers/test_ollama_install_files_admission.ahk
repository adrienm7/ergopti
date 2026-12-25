; tests/unit/ai/servers/test_ollama_install_files_admission.ahk

; ==============================================================================
; MODULE: Ollama File Port Admission Tests
; DESCRIPTION:
; Proves what the managed Ollama file port admits: construction options, actions,
; the captured authority asked again at each step, a pause, and the one task its
; spawner may publish. Holds the rig the other file port tests share.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Shared rig =======
; =============================
; =============================

/** One file port with recorded effects; no process exists behind its tasks. */
class _NFP_Rig {
	__New(Overrides := Map()) {
		this.Events := []
		this.Errors := []
		this.Evidence := []
		this.Results := []
		this.Currents := []
		this.Authorized := []
		this.CurrentAnswers := []
		this.AuthorizeAnswer := true
		this.StartAnswer := true
		this.StopAnswer := false
		this.Acknowledge := true
		this.Arguments := 0
		this.Done := 0
		this.Adopt := 0
		this.Task := 0
		Options := Map("helper", "C:\owned\files.ps1", "download_helper", "C:\owned\download.ps1",
			"powershell", "C:\owned\powershell.exe", "capture_bytes", 4096,
			"spawn", ObjBindMethod(this, "Spawn"), "on_physical", ObjBindMethod(this, "Physical"),
			"on_error", ObjBindMethod(this, "Error"))
		for Name, Value in Overrides
			Options[Name] := Value
		this.Port := OllamaInstallFilesPort(Options)
		this.Authority := Map("authorize", ObjBindMethod(this, "Authorize"), "is_current", ObjBindMethod(this, "Current"))
	}
	Run(Action := "prepare", Request := 0) {
		return this.Port.Run(Action, Request is Map ? Request : Map("TicketId", "captured"),
			this.Authority, ObjBindMethod(this, "Result"))
	}
	Current(Action, Request) {
		this.Currents.Push(Map("action", Action, "request", Request, "critical", A_IsCritical))
		if this.HasOwnProp("OnCurrent")
			this.OnCurrent.Call(this.Currents.Length)
		return this.CurrentAnswers.Length >= this.Currents.Length ? this.CurrentAnswers[this.Currents.Length] : true
	}
	Authorize(Action, Request) {
		this.Events.Push("authorize")
		this.Authorized.Push(Map("action", Action, "request", Request.Clone()))
		if this.HasOwnProp("OnAuthorize")
			this.OnAuthorize.Call(Request)
		return this.AuthorizeAnswer
	}
	Spawn(Executable, Arguments, Done, Adopt, Capture) {
		this.Events.Push("spawn")
		this.Executable := Executable, this.Arguments := Arguments, this.Capture := Capture
		this.Done := Done, this.Adopt := Adopt, this.SpawnCritical := A_IsCritical
		this.Task := {start: ObjBindMethod(this, "Start"), requestTerminate: ObjBindMethod(this, "Terminate")}
		if this.HasOwnProp("OnSpawn")
			return this.OnSpawn.Call(Adopt)
		this.Adopted := Adopt.Call(this.Task)
		return this.Task
	}
	Start(*) {
		this.Events.Push("start")
		if this.HasOwnProp("OnStart")
			this.OnStart.Call()
		return this.StartAnswer
	}
	Terminate(*) {
		this.Events.Push("terminate")
		this.TerminateCritical := A_IsCritical
		if this.HasOwnProp("OnTerminate")
			this.OnTerminate.Call()
		return this.StopAnswer
	}
	Physical(Action, Request, Terminal) {
		this.Events.Push("physical")
		this.Evidence.Push(Map("action", Action, "request", Request, "terminal", Terminal, "critical", A_IsCritical))
		if this.HasOwnProp("OnPhysical")
			this.OnPhysical.Call(this.Evidence.Length)
		return this.Acknowledge
	}
	Error(Phase, Err) {
		this.Errors.Push(Map("phase", Phase, "error", Err))
	}
	Result(Terminal) {
		this.Events.Push("result")
		this.Results.Push(Terminal)
	}
	Order() {
		Text := ""
		for Name in this.Events
			Text .= (Text == "" ? "" : " ") . Name
		return Text
	}
}

/** Asserts one exact refusal: its class, its message and what it names. */
_NFP_AssertError(Err, Class, Message, Named := "", Label := "") {
	AssertEqual(Class, Type(Err), Label . " raises its own error class: " . Err.Message)
	AssertEqual(Message, Err.Message, Label . " says why it refused")
	if Named != ""
		AssertEqual(Named, Err.Extra, Label . " names the refused item")
}

_NFP_Caught(Callback, Label) {
	try Callback.Call()
	catch as Err
		return Err
	throw Error(Label . " was accepted")
}

/** Asserts every entry of a map, and that it holds no other. */
_NFP_AssertMap(Expected, Actual, Label) {
	AssertTrue(Actual is Map, Label . " is a map")
	AssertEqual(Expected.Count, Actual.Count, Label . " holds only its own fields")
	for Name, Value in Expected {
		AssertTrue(Actual.Has(Name), Label . " holds " . Name)
		AssertEqual(Value, Actual[Name], Label . " field " . Name)
	}
}

_NFP_AssertList(Expected, Actual, Label) {
	AssertEqual(Expected.Length, Actual.Length, Label . " length")
	for Index, Value in Expected
		AssertEqual(Value, Actual[Index], Label . " item " . Index)
}





; ===============================
; ===============================
; ======= 2/ Construction =======
; ===============================
; ===============================

_NFP_Options() {
	return Map("helper", "C:\owned\files.ps1", "powershell", "c:\owned\powershell.exe", "capture_bytes", 1,
		"spawn", (*) => 0, "on_physical", (*) => true, "on_error", (*) => 0)
}

_NFP_ConstructionRefusals() {
	Paths := "File port requires explicit native paths and captured output policy."
	_NFP_AssertError(_NFP_Caught(() => OllamaInstallFilesPort(0), "a missing option map"), "TypeError", Paths, , "no options")
	for Name in ["helper", "powershell"]
		for Value in ["", "relative.ps1", "\\server\share\a.ps1", "C:/owned/a.ps1", "x C:\a.ps1", "C:\a`n.ps1", "C:\a`r.ps1", 1] {
			Options := _NFP_Options()
			Options[Name] := Value
			_NFP_AssertError(_NFP_Caught(() => OllamaInstallFilesPort(Options), Name . " " . A_Index), "TypeError", Paths, ,
				Name . " " . A_Index)
		}
	for Value in [0, -1, "4096", 1.5] {
		Options := _NFP_Options()
		Options["capture_bytes"] := Value
		_NFP_AssertError(_NFP_Caught(() => OllamaInstallFilesPort(Options), "capture " . Value), "TypeError", Paths, , "capture " . Value)
	}
	Unbounded := _NFP_Options()
	Unbounded.Delete("capture_bytes")
	AssertThrows(() => OllamaInstallFilesPort(Unbounded), "a port without a capture limit is refused")
	for Name in ["helper", "powershell"] {
		Options := _NFP_Options()
		Options.Delete(Name)
		_NFP_AssertError(_NFP_Caught(() => OllamaInstallFilesPort(Options), "absent " . Name), "TypeError", Paths, , "absent " . Name)
	}
	for Name in ["spawn", "on_physical", "on_error"]
		for Value in [unset, 0, "MsgBox"] {
			Options := _NFP_Options()
			if IsSet(Value)
				Options[Name] := Value
			else
				Options.Delete(Name)
			Err := _NFP_Caught(() => OllamaInstallFilesPort(Options), Name . " " . A_Index)
			_NFP_AssertError(Err, "TypeError", "File port requires a callable native owner.", Name, Name . " " . A_Index)
			AssertEqual("OllamaInstallFilesPort.Prototype.__New", Err.What, "the refusal is raised by the constructor")
		}
}
Test("Ollama file port admission: construction names each missing path, limit and callback", _NFP_ConstructionRefusals)

_NFP_ConstructionCapture() {
	Options := _NFP_Options()
	Port := OllamaInstallFilesPort(Options)
	AssertEqual(false, Port.HasOwner(), "a new port owns nothing")
	AssertEqual(true, Port.Cancel(), "an idle port has nothing left to stop")
	Options["helper"] := "C:\foreign\files.ps1"
	AssertEqual("C:\owned\files.ps1", Port._Arguments("inspect", Map())[7], "a later edit of the caller's options changes nothing")
}
Test("Ollama file port admission: the smallest capture is admitted and options are captured", _NFP_ConstructionCapture)





; ================================
; ================================
; ======= 3/ Run admission =======
; ================================
; ================================

_NFP_RunRefusals() {
	Message := "File operation needs captured source-owned admission."
	Request := Map("TicketId", "captured")
	Yes := (*) => true
	Full := Map("authorize", Yes, "is_current", Yes)
	for Row in [["no request", "prepare", 0, Full, Yes], ["no authority", "prepare", Request, 0, Yes],
			["unknown action", "install", Request, Full, Yes], ["empty action", "", Request, Full, Yes],
			["no result owner", "prepare", Request, Full, 0],
			["no authorizer", "prepare", Request, Map("is_current", Yes), Yes],
			["no currency", "prepare", Request, Map("authorize", Yes), Yes]] {
		Rig := _NFP_Rig(), Tried := Row
		Err := _NFP_Caught(() => Rig.Port.Run(Tried[2], Tried[3], Tried[4], Tried[5]), Row[1])
		_NFP_AssertError(Err, "TypeError", Message, , Row[1])
		AssertEqual(false, Rig.Port.HasOwner(), Row[1] . " claims no owner")
		AssertEqual("", Rig.Order(), Row[1] . " has no effect")
	}
}
Test("Ollama file port admission: an incomplete operation is refused before any effect", _NFP_RunRefusals)

_NFP_EachAction() {
	for Action in ["prepare", "publish", "cleanup", "cleanup_partial", "inspect", "retire_runtime", "retire_versions"] {
		Rig := _NFP_Rig()
		AssertEqual(true, Rig.Run(Action), Action . " is dispatched")
		AssertEqual("authorize spawn start", Rig.Order(), Action . " is authorized, then built, then started")
		AssertEqual(1, Rig.Adopted, "the port acknowledges the adopted task")
		_NFP_AssertList(["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned",
			"-File", "C:\owned\files.ps1", "-Action", Action, "-TicketId", "captured"], Rig.Arguments, Action . " arguments")
		AssertEqual("C:\owned\powershell.exe", Rig.Executable)
		AssertEqual(4096, Rig.Capture, "the port's own capture limit reaches the helper")
		AssertEqual(true, Rig.Port.HasOwner())
		Rig.Done.Call(0, "out", "err")
		AssertEqual("authorize spawn start physical result", Rig.Order(), Action . " publishes after its physical evidence")
		_NFP_AssertMap(Map("exit", 0, "stdout", "out", "stderr", "err", "dispatched", true,
			"exit_observed", true, "output_observed", true), Rig.Results[1], Action . " result")
		AssertEqual(Action, Rig.Evidence[1]["action"], "the evidence names its action")
		AssertEqual("captured", Rig.Evidence[1]["request"]["TicketId"], "the evidence carries its request")
		AssertEqual(false, Rig.Port.HasOwner())
		AssertEqual(0, Rig.Errors.Length)
	}
}
Test("Ollama file port admission: every helper action runs from admission to result", _NFP_EachAction)

; The source may be withdrawn between any two steps: each step asks again, and
; the first refusal decides how far the operation went.
_NFP_CurrencyAtEachStep() {
	for Row in [[[false], "physical", "nothing is authorized once the source is gone"],
			[["1"], "physical", "a string is not an acknowledgement"],
			[[2], "physical", "another number is not an acknowledgement"],
			[[true, false], "authorize physical", "no task is built after a withdrawal"],
			[[true, true, false], "authorize spawn terminate physical", "a built task is stopped before it starts"],
			[[true, true, true, false], "authorize spawn start terminate physical", "a started task is stopped"]] {
		Rig := _NFP_Rig()
		Rig.CurrentAnswers := Row[1]
		Rig.StopAnswer := true
		AssertEqual(false, Rig.Run(), Row[3])
		AssertEqual(Row[2], Rig.Order(), Row[3])
		AssertEqual(Row[1].Length, Rig.Currents.Length, "the withdrawn source is not asked again")
		AssertEqual(false, Rig.Port.HasOwner(), "the refused operation settles")
		AssertEqual(0, Rig.Errors.Length, "a withdrawal is not an error")
	}
	Rig := _NFP_Rig()
	Rig.Run()
	Rig.Done.Call(0, "", "")
	AssertEqual(5, Rig.Currents.Length, "admission, authorization, construction, start and publication each ask")
	for Row in Rig.Currents {
		AssertEqual("prepare", Row["action"])
		AssertEqual("captured", Row["request"]["TicketId"])
		AssertTrue(Row["request"] != Rig.Currents[Mod(A_Index, 5) + 1]["request"], "each question carries its own copy")
	}
}
Test("Ollama file port admission: the source is asked again before each step", _NFP_CurrencyAtEachStep)

_NFP_AuthorizerAnswers() {
	for Answer in [false, "1", 0, "", 2] {
		Rig := _NFP_Rig()
		Rig.AuthorizeAnswer := Answer
		AssertEqual(false, Rig.Run(), "authorization " . A_Index . " is refused")
		AssertEqual("authorize physical", Rig.Order(), "an unauthorized operation builds nothing")
		_NFP_AssertMap(Map("kind", "undispatched", "exit", 0, "stdout", "", "stderr", "", "dispatched", false,
			"exit_observed", false, "output_observed", false), Rig.Evidence[1]["terminal"], "undispatched evidence")
		AssertEqual(false, Rig.Port.HasOwner(), "an acknowledged refusal leaves no owner")
	}
	Rig := _NFP_Rig()
	Rig.OnAuthorize := (Request) => Request["TicketId"] := "replaced"
	AssertEqual(true, Rig.Run())
	AssertEqual("prepare", Rig.Authorized[1]["action"])
	AssertEqual("captured", Rig.Arguments[11], "the authorizer cannot rewrite the captured request")
}
Test("Ollama file port admission: only an exact authorization builds the captured request", _NFP_AuthorizerAnswers)

; Copying the request can pump a timer: whatever that timer claims or closes wins.
class _NFP_PumpingRequest extends Map {
	Clone() {
		if this.HasOwnProp("Pump") {
			Pump := this.Pump
			this.DeleteProp("Pump")
			Pump.Call()
		}
		return super.Clone()
	}
}

_NFP_ClaimRace() {
	Rig := _NFP_Rig()
	Request := _NFP_PumpingRequest("TicketId", "late")
	Request.Pump := () => Rig.Port.RetireCallbacks()
	AssertEqual(false, Rig.Run("prepare", Request), "a port closed during the capture claims nothing")
	AssertEqual("", Rig.Order())
	AssertEqual(false, Rig.Port.HasOwner())

	Rig := _NFP_Rig()
	Request := _NFP_PumpingRequest("TicketId", "late")
	Request.Pump := () => AssertEqual(true, Rig.Run(), "the first claim wins")
	AssertEqual(false, Rig.Run("prepare", Request), "the overtaken operation is refused")
	AssertEqual("authorize spawn start", Rig.Order(), "the overtaken operation has no effect")
	Rig.Done.Call(0, "", "")
	AssertEqual("captured", Rig.Evidence[1]["request"]["TicketId"], "the first claim keeps the port")
}
Test("Ollama file port admission: a claim made during the capture wins", _NFP_ClaimRace)

_NFP_ClosedPort() {
	Rig := _NFP_Rig()
	AssertEqual(true, Rig.Port.RetireCallbacks(), "an idle port closes")
	AssertEqual(false, Rig.Port.Run("prepare", 0, 0, 0), "a closed port refuses before it reads its arguments")
	AssertEqual(false, Rig.Run())
	AssertEqual("", Rig.Order())
}
Test("Ollama file port admission: a closed port refuses everything", _NFP_ClosedPort)

_NFP_Suspended() {
	Previous := A_IsSuspended
	try {
		for Action in ["prepare", "publish", "inspect", "retire_versions"] {
			Rig := _NFP_Rig()
			Suspend(true)
			AssertEqual(false, Rig.Run(Action), Action . " is refused while paused")
			Suspend(false)
			AssertEqual("", Rig.Order(), Action . " leaves no trace while paused")
			AssertEqual(0, Rig.Currents.Length, "a paused refusal asks nothing")
		}
		for Action in ["cleanup", "cleanup_partial", "retire_runtime"] {
			Rig := _NFP_Rig()
			Suspend(true)
			AssertEqual(true, Rig.Run(Action), Action . " settles its files even while paused")
			Rig.Done.Call(0, "", "")
			Suspend(false)
			AssertEqual("authorize spawn start physical result", Rig.Order(), Action . " completes while paused")
		}
		; Paused in the middle: during the capture's question, then before the end.
		Rig := _NFP_Rig()
		Rig.StopAnswer := true
		Rig.OnCurrent := (Count) => Count == 2 ? Suspend(true) : 0
		AssertEqual(false, Rig.Run(), "a pause during the question withdraws the operation")
		AssertEqual("authorize physical", Rig.Order())
		AssertEqual(2, Rig.Currents.Length)
		Suspend(false)
		Rig := _NFP_Rig()
		AssertEqual(true, Rig.Run())
		Suspend(true)
		Rig.Done.Call(0, "", "")
		AssertEqual("authorize spawn start physical", Rig.Order(), "a paused completion adopts files and publishes nothing")
		AssertEqual(4, Rig.Currents.Length, "a paused completion does not ask its source")
		AssertEqual(false, Rig.Port.HasOwner())
	} finally Suspend(Previous)
}
Test("Ollama file port admission: a pause stops installs and lets cleanups settle", _NFP_Suspended)

_NFP_DispatchCriticality() {
	Rig := _NFP_Rig()
	Previous := Critical("On")
	try {
		AssertEqual(true, Rig.Run())
		AssertTrue(A_IsCritical != 0, "the caller's critical section is restored after the dispatch")
		AssertEqual(0, Rig.SpawnCritical, "native construction runs outside the caller's critical section")
		AssertEqual(0, Rig.Currents[1]["critical"])
		AssertEqual(false, Rig.Port.Cancel())
		AssertTrue(A_IsCritical != 0, "and after the cancellation")
		AssertEqual(0, Rig.TerminateCritical, "native termination runs outside it")
		Rig.Done.Call(0, "", "")
		AssertTrue(A_IsCritical != 0, "and after the completion")
		AssertEqual(0, Rig.Evidence[1]["critical"], "file adoption runs outside it")
	} finally Critical(Previous)
}
Test("Ollama file port admission: native work leaves the caller's critical section", _NFP_DispatchCriticality)





; =======================================
; =======================================
; ======= 4/ Construction receipt =======
; =======================================
; =======================================

_NFP_AssertDispatchError(Rig, Class, Message, Named := "", Label := "") {
	AssertEqual(1, Rig.Errors.Length, Label . " is reported once")
	AssertEqual("dispatch", Rig.Errors[1]["phase"], Label . " is a dispatch failure")
	_NFP_AssertError(Rig.Errors[1]["error"], Class, Message, Named, Label)
}

_NFP_AdoptionRefusals() {
	Message := "Construction receipt must identify one exact retained task."
	Runnable := (*) => true
	for Row in [["a task that cannot stop", {start: Runnable}], ["a task that cannot start", {requestTerminate: Runnable}],
			["no task", 0]] {
		Rig := _NFP_Rig(), Offered := Row[2]
		Rig.OnSpawn := (Adopt) => Adopt.Call(Offered)
		AssertEqual(false, Rig.Run(), Row[1] . " is refused")
		_NFP_AssertDispatchError(Rig, "TypeError", Message, , Row[1])
		AssertEqual("authorize spawn physical", Rig.Order(), Row[1] . " is never started")
	}
	; A second task would orphan the first.
	Rig := _NFP_Rig()
	Rig.StopAnswer := true
	Second := {start: Runnable, requestTerminate: Runnable}
	Rig.OnSpawn := (Adopt) => (Adopt.Call(Rig.Task), Adopt.Call(Second))
	AssertEqual(false, Rig.Run())
	_NFP_AssertDispatchError(Rig, "TypeError", Message, , "a second adoption")
	AssertEqual("authorize spawn terminate physical", Rig.Order(), "the first adopted task is the one stopped")
	; An adoption receipt of a settled operation cannot reach its successor.
	Rig := _NFP_Rig()
	Rig.Run()
	Stale := Rig.Adopt
	Rig.Done.Call(0, "", "")
	_NFP_AssertError(_NFP_Caught(() => Stale.Call(Second), "a stale adoption"), "TypeError", Message, , "a stale adoption")
	AssertEqual(false, Rig.Port.HasOwner())
}
Test("Ollama file port admission: only one complete task of the live operation is adopted", _NFP_AdoptionRefusals)

_NFP_SpawnReturn() {
	Message := "Spawn must return the exact previously adopted construction task."
	for Row in [["an unadopted nothing", (Rig, Adopt) => 0, "authorize spawn physical"],
			["an adopted task it does not return", (Rig, Adopt) => (Adopt.Call(Rig.Task), 0), "authorize spawn terminate physical"],
			["another task", (Rig, Adopt) => (Adopt.Call(Rig.Task), {start: (*) => true}), "authorize spawn terminate physical"],
			["a task it never adopted", (Rig, Adopt) => Rig.Task, "authorize spawn physical"]] {
		Rig := _NFP_Rig()
		Rig.StopAnswer := true
		Rig.OnSpawn := Row[2].Bind(Rig)
		AssertEqual(false, Rig.Run(), Row[1])
		_NFP_AssertDispatchError(Rig, "TypeError", Message, , Row[1])
		AssertEqual(Row[3], Rig.Order(), Row[1] . " is never started")
		Rig.OnSpawn := 0
	}
}
Test("Ollama file port admission: the spawner returns the task it published", _NFP_SpawnReturn)

_NFP_StartAnswers() {
	for Answer in [false, "1", 2, ""] {
		Rig := _NFP_Rig()
		Rig.StartAnswer := Answer
		Rig.StopAnswer := true
		AssertEqual(false, Rig.Run(), "start answer " . A_Index . " is refused")
		AssertEqual("authorize spawn start terminate physical", Rig.Order())
		_NFP_AssertMap(Map("kind", "native_quiescence", "dispatched", false, "exit_observed", false, "output_observed", false),
			Rig.Evidence[1]["terminal"], "a stopped task proves its quiescence alone")
	}
}
Test("Ollama file port admission: a start that is not exact is stopped", _NFP_StartAnswers)
