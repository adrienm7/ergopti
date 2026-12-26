; tests/unit/ai/servers/test_local_server_sweep_setup.ahk

; ==============================================================================
; MODULE: Local Server Sweep Setup Tests
; DESCRIPTION:
; Checks what a rescan probes and what stops it before a probe: a refusing port, a
; state that changes at the last check, a newer rescan or a failing port.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Sweep Admission =======
; ==================================
; ==================================

_LSWC_SweepProbes(World) {
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", "http://127.0.0.1:7777/v1")
	Heard := []
	AssertEqual(true, World.Call("Rescan", (Changed) => Heard.Push(Changed)))
	Probes := World.Transport.Probes
	AssertEqual(2, Probes.Length, "each server is probed once, in catalogue order")
	AssertEqual("alpha", Probes[1]["id"])
	AssertEqual("beta", Probes[2]["id"])
	AssertEqual("http://127.0.0.1:7777/v1", Probes[1]["target"]["base_url"])
	AssertEqual("k", Probes[1]["target"]["token"], "the private target carries the key")
	AssertEqual(2, World.Timers.Count, "each probe is observed")
	AssertEqual(true, Probes[1]["current"].Call(), "a running request keeps its permission")
	World.Transport.Answer(2, 200, "b")
	AssertEqual(0, World.Published.Length, "one answer is not a sweep")
	World.Transport.Answer(1, 200, "a1", "a2")
	AssertEqual(1, World.Published.Length)
	AssertEqual("a2", World.Published[1]["results"]["alpha"]["models"][2])
	AssertEqual("b", World.Published[1]["results"]["beta"]["models"][1])
	AssertEqual(true, World.Published[1]["changed"])
	AssertEqual(1, Heard.Length, "the observer hears the published sweep")
	AssertEqual(true, Heard[1])
	AssertEqual(0, World.Errors.Length)
	_LSWC_AssertIdle(World)
	World.Published[1]["results"]["alpha"]["models"].Push("x")
	AssertEqual(2, World.Native.Result("alpha")["models"].Length, "an observer's copy is its own")
	World.Sweep("a1", "a2")
	AssertEqual(2, World.Published.Length, "a second sweep publishes under its own generation")
}
Test("local server sweep contract: a sweep probes each target and publishes them together", _LSWC_With.Bind(_LSWC_SweepProbes))

_LSWC_RescanObserver(World) {
	for Bound in [false, true] {
		if Bound {
			World.Native.Options["scan_ports"] := ObjBindMethod(World, "Scan")
			World.Native.Options["discovery"] := Map()
		}
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Rescan", 5))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "completion observer must be callable")
	}
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(0, World.Scans.Length)
}
Test("local server sweep contract: a rescan refuses an observer it cannot call", _LSWC_With.Bind(_LSWC_RescanObserver))

; Port, call number and its answer: each refusal stops the sweep before a probe.
_LSWC_SetupRefused(Port, Nth, Value, Captures, World) {
	World.Answer(Port, Nth, Value)
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(Captures, World.Count("capture"))
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(0, World.Errors.Length, "a refused sweep is no failure")
	_LSWC_AssertIdle(World)
	AssertEqual(true, World.Native.Rescan(), "a refusal does not hold the next rescan")
}
for Row in [["admit", 1, false, 0], ["admit", 1, "1", 0], ["admit", 1, 2, 0], ["admit", 2, false, 0],
	["capture", 1, 0, 1], ["admit", 3, false, 1], ["source", 1, false, 1], ["source", 1, "1", 1]]
	Test("local server sweep contract: a rescan stops when " . Row[1] . " " . Row[2] . " answers " . Type(Row[3]) . " " . Row[3],
		_LSWC_With.Bind(_LSWC_SetupRefused.Bind(Row*)))

; The state changes at the last check before the logical sweep starts.
_LSWC_SetupChanged(Kind, World) {
	World.ArmChange("source", 1, Kind)
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(0, World.Errors.Length, "no probe was even proposed")
	AssertEqual(0, World.Published.Length)
	AssertEqual(false, World.Native.RescanBusy)
	_LSWC_AssertIdle(World)
}
for Kind in ["intent", "configuration", "closed", "paused"]
	Test("local server sweep contract: a sweep overtaken by a " . Kind . " change never starts", _LSWC_With.Bind(_LSWC_SetupChanged.Bind(Kind)))

_LSWC_AdmissionChanges(World) {
	World.ArmChange("admit", 1, "paused")
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(1, World.Count("admit"))
	AssertEqual(false, World.Native.Rescan(), "a paused driver does not even ask")
	AssertEqual(1, World.Count("admit"))
	Suspend(false)
	World.ArmChange("admit", 2, "paused")
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(0, World.Count("capture"), "a pause during the admission stops the sweep there")
	Suspend(false)
	World.ArmChange("admit", 1, "closed")
	AssertEqual(false, World.Native.Capture("alpha"), "an owner closed while it is admitted captures nothing")
	AssertEqual(0, World.Count("capture"))
	Asked := World.Count("admit")
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(Asked, World.Count("admit"), "a closed owner asks nothing")
}
Test("local server sweep contract: a change during the admission refuses it", _LSWC_With.Bind(_LSWC_AdmissionChanges))

; Another thread runs right after the owner's admission check.
_LSWC_AfterMethod(Original, Name, State, Action, Native, Arguments*) {
	Result := Original.Call(Native, Arguments*)
	State.Left -= 1
	if State.Left == 0 {
		Native.DeleteProp(Name)
		Action.Call()
	}
	return Result
}
_LSWC_BeforeMethod(Original, Name, State, Action, Native, Arguments*) {
	State.Left -= 1
	if State.Left == 0 {
		Native.DeleteProp(Name)
		Action.Call()
	}
	return Original.Call(Native, Arguments*)
}
_LSWC_Interrupt(World, Name, Nth, Action, Hook := _LSWC_AfterMethod) {
	Original := LocalServersOwner.Prototype.GetOwnPropDesc(Name).Call
	World.Native.DefineProp(Name, {Call: Hook.Bind(Original, Name, {Left: Nth}, Action)})
}

_LSWC_InterruptedIntent(Kind, World) {
	AssertEqual(true, World.Native.Rescan())
	Intent := World.Native.RescanGeneration
	_LSWC_Interrupt(World, "_NetworkAdmitted", 1, ObjBindMethod(World, "Change", Kind))
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(Intent, World.Native.RescanGeneration, "a refused rescan does not retire the running sweep")
	AssertEqual(1, World.Count("capture"))
}
Test("local server sweep contract: a pause before the claim keeps the running sweep", _LSWC_With.Bind(_LSWC_InterruptedIntent.Bind("paused")))
Test("local server sweep contract: a shutdown before the claim starts nothing", _LSWC_With.Bind(_LSWC_InterruptedIntent.Bind("closed")))

; A rescan asked while another is being set up runs after it, alone.
_LSWC_NewerIntent(Port, Nth, World) {
	Answers := [], Heard := []
	World.Arm(Port, Nth, () => Answers.Push(World.Native.Rescan((*) => Heard.Push("new"))))
	AssertEqual(true, World.Native.Rescan((*) => Heard.Push("old")))
	AssertEqual(1, Answers.Length)
	AssertEqual(true, Answers[1], "the newer rescan is accepted at once")
	AssertEqual(Port == "admit" ? 1 : 2, World.Count("capture"), "the older one stops where it is overtaken")
	AssertEqual(2, World.Transport.Probes.Length, "only the newest sweep probes")
	AssertEqual(0, World.Errors.Length)
	World.Transport.Answer(1, 200, "a"), World.Transport.Answer(2, 200)
	AssertEqual(1, Heard.Length)
	AssertEqual("new", Heard[1])
	AssertEqual(true, World.Native.Rescan(), "the setup is free again")
}
Test("local server sweep contract: a rescan asked during the admission replaces it", _LSWC_With.Bind(_LSWC_NewerIntent.Bind("admit", 2)))
Test("local server sweep contract: a rescan asked during the last check replaces it", _LSWC_With.Bind(_LSWC_NewerIntent.Bind("source", 1)))

_LSWC_ThrowNow(*) {
	throw ValueError("controlled port failure")
}

_LSWC_SetupThrows(World) {
	World.Arm("capture", 1, _LSWC_ThrowNow)
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(1, World.Errors.Length)
	AssertEqual("rescan", World.Errors[1]["kind"])
	AssertEqual("", World.Errors[1]["id"])
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
	AssertEqual(true, World.Native.Rescan())
	Unlisted := _LSWC_World("order", ["ghost"])
	AssertEqual(false, Unlisted.Native.Rescan())
	AssertEqual("rescan", Unlisted.Errors[1]["kind"])
	AssertContains(Unlisted.Errors[1]["detail"].Message, "catalogue target is unavailable")
	World.Arm("capture", 1, _LSWC_ThrowNow)
	World.Arm("error", 1, _LSWC_ThrowNow)
	AssertEqual("ValueError", Type(_LSWC_Refusal(ObjBindMethod(World.Native, "Rescan"))), "a failing reporter is not hidden")
	AssertEqual(false, World.Native.RescanBusy)
}
Test("local server sweep contract: a failing port is reported and frees the setup", _LSWC_With.Bind(_LSWC_SetupThrows))
