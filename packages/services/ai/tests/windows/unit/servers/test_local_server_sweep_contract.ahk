; tests/unit/ai/servers/test_local_server_sweep_contract.ahk

; ==============================================================================
; MODULE: Local Server Sweep Contract Tests
; DESCRIPTION:
; Drives LocalServersOwner over a scripted transport and scripted native ports,
; each able to change the owner's state while it runs, and checks what a sweep
; does: which addresses it probes, what it refuses, when a slot is released, and
; that a late or replaced answer publishes nothing.
; The view and write contract tests reuse the ports declared here.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Scripted Ports =======
; =================================
; =================================

; A models owner whose requests end only when the test says so.
class _LSWC_Transport extends LocalServerModelsOwner {
	__New(World) {
		super.__New(Map("servers", Map(), "timeout_ms", 1000, "poll_ms", 20))
		this.World := World
		this.Probes := []
		this.Cancels := []
		this.Verdict := true
		this.Settles := true
		this.Settled := true
	}

	Probe(Target, Settle, Ticket) {
		Record := Map("id", Target["id"], "target", Target, "settle", Settle, "current", Ticket["is_current"])
		this.Probes.Push(Record)
		if this.Verdict
			this.Records[Target["id"]] := Record
		this.World.Reach("probe")
		return this.Verdict
	}

	HasPending(Id) {
		this.World.Reach("pending")
		return super.HasPending(Id)
	}

	RetryPending() {
		for Id, Record in this.Records.Clone()
			if this.Settles && Record.Has("cancelled")
				this.Finish(Record)
		return this.Settled && this.Records.Count == 0
	}

	; As the real owner, it knows nothing of a request it no longer holds.
	_CancelRecord(Record) {
		Held := this.Records.Get(Record["id"], 0)
		if !(Held is Map) || ObjPtr(Held) != ObjPtr(Record)
			return false
		Record["cancelled"] := true
		this.Cancels.Push(Record["id"])
		this.World.Reach("cancel")
		if !this.Settles
			return false
		this.Finish(Record)
		return true
	}

	Finish(Record) {
		Held := this.Records.Get(Record["id"], 0)
		if Held is Map && ObjPtr(Held) == ObjPtr(Record)
			this.Records.Delete(Record["id"])
	}

	; Ends probe Index as the real transport does: slot freed after the delivery.
	Answer(Index, Status, Models*) {
		Record := this.Probes[Index], Rows := ""
		for Model in Models
			Rows .= (Rows == "" ? "" : ",") . '{"id":"' . Model . '"}'
		Settle := Record["settle"]
		Settle.Call(Map("ok", Status == 200, "status", Status, "body", '{"data":[' . Rows . ']}'))
		this.Finish(Record)
	}
}

class _LSWC_World {
	__New(Changes*) {
		this.Hooks := Map()
		this.Overrides := Map()
		this.Calls := Map()
		this.Critical := []
		this.Now := 0
		this.Generation := 1
		this.Admitted := true
		this.TimerVerdict := true
		this.Timers := Map()
		this.TimerCalls := []
		this.Errors := []
		this.Published := []
		this.Applied := []
		this.ApplyVerdict := Map("saved", true)
		this.Scans := []
		this.Order := ["alpha", "beta"]
		this.Servers := Map(
			"alpha", Map("id", "alpha", "label", "Alpha", "auth", "optional", "base_url", "http://127.0.0.1:9001/v1"),
			"beta", Map("id", "beta", "label", "Beta", "auth", "optional", "base_url", "http://127.0.0.1:9002/v1"))
		this.Entries := Map()
		this.Transport := _LSWC_Transport(this)
		this.Native := LocalServersOwner(this.Options(Changes*))
	}

	; Port options; a value of "absent" leaves the port out.
	Options(Changes*) {
		Options := Map("order", this.Order, "servers", this.Servers, "models_owner", this.Transport, "poll_ms", 20,
			"clock", ObjBindMethod(this, "Clock"), "max_age", (*) => 1000,
			"entry", ObjBindMethod(this, "Entry"), "capture_source", ObjBindMethod(this, "Capture"),
			"source_current", ObjBindMethod(this, "SourceCurrent"), "admit", ObjBindMethod(this, "Admit"),
			"apply", ObjBindMethod(this, "Apply"), "timer", ObjBindMethod(this, "Timer"),
			"on_publish", ObjBindMethod(this, "Publish"), "on_error", ObjBindMethod(this, "Error"))
		loop Changes.Length // 2 {
			Name := Changes[A_Index * 2 - 1], Value := Changes[A_Index * 2]
			if !(Value is String && Value == "absent")
				Options[Name] := Value
			else if Options.Has(Name)
				Options.Delete(Name)
		}
		return Options
	}

	; Runs Action at the Nth call of Port from now, before the port answers.
	Arm(Port, Nth, Action) {
		this.Hooks[Port] := {Left: Nth, Action: Action}
	}

	; Makes the Nth call of Port from now answer Value.
	Answer(Port, Nth, Value) {
		this.Overrides[Port] := {Left: Nth, Value: Value}
	}

	Reach(Port) {
		this.Critical.Push(A_IsCritical)
		this.Calls[Port] := this.Calls.Get(Port, 0) + 1
		if !this.Hooks.Has(Port)
			return
		Hook := this.Hooks[Port]
		Hook.Left -= 1
		if Hook.Left != 0
			return
		this.Hooks.Delete(Port)
		Hook.Action.Call()
	}

	Verdict(Port, Default) {
		this.Reach(Port)
		if !this.Overrides.Has(Port)
			return Default
		Override := this.Overrides[Port]
		Override.Left -= 1
		if Override.Left != 0
			return Default
		this.Overrides.Delete(Port)
		return Override.Value
	}

	Count(Port) {
		return this.Calls.Get(Port, 0)
	}

	Clock() {
		this.Reach("clock")
		return this.Now
	}

	Entry(Id) {
		Entry := this.Entries.Get(Id, 0)
		return this.Verdict("entry", Entry is Map ? Entry.Clone() : 0)
	}

	Capture() {
		return this.Verdict("capture", {Generation: this.Generation})
	}

	SourceCurrent(Source) {
		Verdict := this.Verdict("source", true)
		return Verdict && Source.Generation == this.Generation ? Verdict : false
	}

	Admit() {
		return this.Verdict("admit", this.Admitted)
	}

	; The native batch: one entry verdict per id, all of one source.
	Batch(Ids, Source) {
		Entries := Map()
		for Id in Ids {
			Entry := this.Entries.Get(Id, 0)
			Entries[Id] := Entry is Map ? Entry.Clone() : 0
		}
		this.BatchIds := Ids
		return this.Verdict("batch", Source.Generation == this.Generation ? Map("source", Source, "entries", Entries) : false)
	}

	Timer(Callback, Period) {
		this.TimerCalls.Push(Map("callback", Callback, "period", Period))
		if Period == 0 {
			if this.Timers.Has(ObjPtr(Callback))
				this.Timers.Delete(ObjPtr(Callback))
		} else
			this.Timers[ObjPtr(Callback)] := Callback
		return this.Verdict("timer", this.TimerVerdict)
	}

	Publish(Results, Changed) {
		this.Published.Push(Map("results", Results, "changed", Changed))
		this.Reach("publish")
	}

	Error(Kind, Detail, Id) {
		this.Errors.Push(Map("kind", Kind, "detail", Detail, "id", Id))
		this.Reach("error")
	}

	Apply(Id, Fields, Source, Admission, SelectModel) {
		this.Applied.Push(Map("id", Id, "fields", Fields, "source", Source, "admission", Admission, "select", SelectModel))
		this.Reach("apply")
		return this.ApplyVerdict
	}

	Scan(Entries, OnDone) {
		this.Scans.Push(Map("entries", Entries, "done", OnDone))
		this.Reach("scan")
	}

	; One change of state, as another thread would make it between two steps.
	Change(Kind) {
		Native := this.Native
		switch Kind {
			case "closed": Native.Closed := true
			case "paused": Suspend(true)
			case "view": Native.ViewGeneration += 1
			case "configuration": Native.ConfigurationGeneration += 1
			case "models": Native.ModelGeneration += 1
			case "intent": Native.RescanGeneration += 1
			case "generation": Native.Controller.Generation += 1
			case "active": Native.Controller.Active := !Native.Controller.Active
			case "results": Native.Controller.Results := Map()
			case "cache": Native.Cache := Native.Cache is Map ? Native.Cache.Clone() : Map()
			case "no_cache": Native.Cache := 0
			case "source": this.Generation += 1
			case "refused": this.Admitted := false
			case "slot": Native.Jobs.Delete("alpha")
			case "cancelled": Native.Jobs["alpha"]["phase"] := "cancelled"
			default: throw ValueError("unknown change " . Kind)
		}
	}

	ArmChange(Port, Nth, Kind) {
		this.Arm(Port, Nth, ObjBindMethod(this, "Change", Kind))
	}

	; Calls Name under the caller's Critical, which the owner must give back.
	Call(Name, Arguments*) {
		Critical("On")
		Result := this.Native.%Name%(Arguments*)
		Level := A_IsCritical
		Critical("Off")
		AssertTrue(Level > 0, Name . " gives the caller's Critical back")
		return Result
	}

	Tick(Id) {
		Callback := this.Native.Jobs[Id]["timer"]
		Critical("On")
		Callback.Call()
		Critical("Off")
	}

	; A finished sweep: alpha lists m1 and m2, beta asks for a key.
	Sweep(Models*) {
		AssertEqual(true, this.Call("Rescan"))
		First := this.Transport.Probes.Length - 1
		this.Transport.Answer(First, 200, (Models.Length ? Models : ["m1", "m2"])*)
		this.Transport.Answer(First + 1, 401)
		AssertTrue(this.Native.Cache is Map, "the sweep is published")
		this.Transport.Cancels := []
		this.Calls := Map()
	}
}

; Ports run outside Critical, and timers only ever stop or arm one live callback.
_LSWC_With(Body, Changes*) {
	global LLM_LOCAL_SERVER_SCANS
	Suspended := A_IsSuspended, Scans := LLM_LOCAL_SERVER_SCANS
	PreviousCritical := Critical("Off")
	try {
		Suspend(false)
		World := _LSWC_World(Changes*)
		Body.Call(World)
		for Level in World.Critical
			AssertEqual(0, Level, "a port runs outside Critical")
		for Call in World.TimerCalls {
			AssertTrue(HasMethod(Call["callback"], "Call"), "a timer operation names a live callback")
			AssertTrue(Call["period"] == 0 || Call["period"] == -20, "a timer is a one-shot at the polling cadence or a stop")
		}
	} finally {
		Suspend(Suspended)
		LLM_LOCAL_SERVER_SCANS := Scans
		Critical(PreviousCritical)
	}
}

_LSWC_Entry(Changes*) {
	Entry := Map("Id", "entry-1", "Provider", "alpha", "BaseUrl", "http://127.0.0.1:9001/v1", "Token", "k", "Model", "saved")
	Entry.Set(Changes*)
	return Entry
}

_LSWC_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err
	throw Error("the call was accepted")
}

; No probe is running or owed, and no poll is armed.
_LSWC_AssertIdle(World) {
	AssertEqual(0, World.Native.Jobs.Count, "no job is left")
	AssertEqual(0, World.Timers.Count, "no poll is left")
	AssertEqual(false, World.Native.Controller.IsSweeping(), "no search is left")
}





; ===============================
; ===============================
; ======= 2/ Construction =======
; ===============================
; ===============================

_LSWC_Construction(World) {
	Refused := [["order", "absent"], ["order", Map()], ["order", []], ["servers", "absent"], ["servers", []],
		["models_owner", "absent"], ["models_owner", {}], ["poll_ms", 0], ["poll_ms", -1],
		["poll_ms", "20"], ["poll_ms", 0.5], ["poll_ms", 2147483648]]
	for Index, Changes in Refused {
		Err := _LSWC_Refusal(ObjBindMethod(LocalServersOwner, "Call", World.Options(Changes*)))
		AssertEqual("TypeError", Type(Err), "refused options " . Index)
		AssertContains(Err.Message, "catalogue, curl owner and positive polling cadence", "refused options " . Index)
	}
	Err := _LSWC_Refusal(ObjBindMethod(LocalServersOwner, "Call", 0))
	AssertContains(Err.Message, "catalogue, curl owner and positive polling cadence")
	AssertThrows(ObjBindMethod(LocalServersOwner, "Call", World.Options("poll_ms", "absent")), "a missing cadence is refused")
	for Limit in [1, 2147483647]
		AssertTrue(LocalServersOwner(World.Options("poll_ms", Limit)) is LocalServersOwner)
	for Name in ["entry", "capture_source", "source_current", "admit", "apply", "clock", "max_age"]
		for Value in ["absent", 5] {
			Err := _LSWC_Refusal(ObjBindMethod(LocalServersOwner, "Call", World.Options(Name, Value)))
			AssertEqual("TypeError", Type(Err), Name)
			AssertContains(Err.Message, "native port is unavailable")
			AssertEqual(Name, Err.Extra)
			AssertEqual("LocalServersOwner.Prototype.__New", Err.What)
		}
	for Name in ["timer", "on_publish", "on_error", "entry_bound", "views_bound", "scan_ports"] {
		Err := _LSWC_Refusal(ObjBindMethod(LocalServersOwner, "Call", World.Options(Name, 5)))
		AssertEqual("TypeError", Type(Err), Name)
		AssertContains(Err.Message, "optional port must be callable")
		AssertEqual(Name, Err.Extra)
		AssertEqual("LocalServersOwner.Prototype.__New", Err.What)
	}
	for Discovery in ["absent", []] {
		Err := _LSWC_Refusal(ObjBindMethod(LocalServersOwner, "Call", World.Options("scan_ports", (*) => 0, "discovery", Discovery)))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "requires the catalogue discovery descriptors")
	}
	Scanning := World.Options("scan_ports", (*) => 0, "discovery", Map())
	AssertTrue(LocalServersOwner(Scanning) is LocalServersOwner, "a scan with its descriptors is accepted")
}
Test("local server sweep contract: construction refuses each missing part by name", _LSWC_With.Bind(_LSWC_Construction))





; ================================
; ================================
; ======= 3/ Default Ports =======
; ================================
; ================================

_LSWC_NativeTimerDefault(World) {
	World.Native.DefineProp("_NativeTimer", {Call: (Native, Callback, Period) => World.Timer(Callback, Period)})
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(2, World.Timers.Count, "the native timer is the default")
	AssertEqual(0, World.Errors.Length)
}
Test("local server sweep contract: the native timer observes by default", _LSWC_With.Bind(_LSWC_NativeTimerDefault, "timer", "absent"))

_LSWC_WithoutObservers(World) {
	World.Sweep()
	AssertEqual("up", World.Native.Result("alpha")["status"])
	World.Arm("capture", 1, _LSWC_ThrowNow)
	Lines := _LSSC_Logged(ObjBindMethod(World.Native, "Rescan"))
	_LSSC_AssertLogged(Lines, "Local server rescan was refused for provider .")
	World.Arm("publish", 1, _LSWC_ThrowNow)
}
Test("local server sweep contract: a failure without a reporter is logged",
	_LSWC_With.Bind(_LSWC_WithoutObservers, "on_error", "absent"))

_LSWC_WithoutPublisher(World) {
	World.Sweep()
	AssertEqual(0, World.Errors.Length, "publishing to nobody is no failure")
	AssertEqual("up", World.Native.Result("alpha")["status"])
}
Test("local server sweep contract: a sweep needs no publication observer", _LSWC_With.Bind(_LSWC_WithoutPublisher, "on_publish", "absent"))

_LSWC_PublisherFails(World) {
	World.Arm("publish", 1, _LSWC_ThrowNow)
	World.Sweep()
	AssertEqual(1, World.Errors.Length)
	AssertEqual("publication", World.Errors[1]["kind"], "the shared controller's failures reach the reporter")
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
}
Test("local server sweep contract: a failing publication observer is reported", _LSWC_With.Bind(_LSWC_PublisherFails))
