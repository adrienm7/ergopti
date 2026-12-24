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
}
Test("local server sweep contract: construction refuses each missing part by name", _LSWC_With.Bind(_LSWC_Construction))





; ==================================
; ==================================
; ======= 3/ Target Of A Row =======
; ==================================
; ==================================

_LSWC_AssertTarget(Target, EntryId, Provider, BaseUrl, Token, Source) {
	AssertEqual(EntryId, Target["entry_id"])
	AssertEqual(Provider, Target["provider"])
	AssertEqual(BaseUrl, Target["base_url"])
	AssertEqual(Token, Target["token"])
	AssertEqual(Source, Target["port_source"])
}

_LSWC_Targets(World) {
	Default := "http://127.0.0.1:9001/v1", Mine := "http://127.0.0.1:7777/v1"
	AssertEqual(false, World.Native.Target("ghost"), "an unknown server has no target")
	AssertEqual(false, World.Native._TargetFromEntry("ghost", 0, 0))
	Target := World.Call("Target", "alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "", "alpha", Default, "", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry()
	Target := World.Native.Target("alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "entry-1", "alpha", Default, "k", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", "")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Default, "k", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", Mine)
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Mine, "k", "user")
	; A scan moves the default address, never the user's own.
	Scanned := "http://127.0.0.1:8181/v1"
	World.Native.PortScans["alpha"] := Map("running", true, "base_url", Scanned, "source", "config")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Mine, "k", "user")
	World.Entries["alpha"] := _LSWC_Entry()
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Scanned, "k", "config")
	World.Entries.Delete("alpha")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Scanned, "", "config")
	World.Native.PortScans["alpha"]["running"] := false
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Default, "", "")
	; Fields typed before the entry exists.
	World.Native.Pending["alpha"] := Map("token", "typed")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Default, "typed", "")
	World.Native.Pending["alpha"] := Map("base_url", Mine)
	Target := World.Native.Target("alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "", "alpha", Mine, "", "user")
	World.Native.Pending["alpha"]["token"] := "typed"
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Mine, "typed", "user")
}
Test("local server sweep contract: a row's target follows its entry, typed fields and scan", _LSWC_With.Bind(_LSWC_Targets))

_LSWC_ForeignEntries(World) {
	for Changes in [["Id", 5], ["Provider", "beta"], ["BaseUrl", 5], ["Token", 5], ["Model", 5]] {
		World.Entries["alpha"] := _LSWC_Entry(Changes*)
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha"))
		AssertEqual("TypeError", Type(Err), Changes[1])
		AssertContains(Err.Message, "must come from the validated native API owner", Changes[1])
	}
}
Test("local server sweep contract: a malformed native entry is refused", _LSWC_With.Bind(_LSWC_ForeignEntries))

; A configured view is bound to one entry, one provider and a loopback address.
_LSWC_ConfiguredView(World) {
	Id := "configured:mine"
	World.Servers[Id] := Map("id", Id, "entry_id", "mine", "provider", "openai", "label", "Mine", "base_url", "http://127.0.0.1:5/v1")
	Valid := ["Id", "mine", "Provider", "openai", "BaseUrl", "http://127.0.0.1:5/other"]
	World.Entries[Id] := _LSWC_Entry(Valid*)
	_LSWC_AssertTarget(World.Native.Target(Id), "mine", "openai", "http://127.0.0.1:5/other", "k", "user")
	for Changes in [["Id", "other"], ["Provider", "openai_compat"], ["BaseUrl", "https://example.com/v1"]] {
		World.Entries[Id] := _LSWC_Entry(Valid*)
		World.Entries[Id].Set(Changes*)
		AssertEqual("TypeError", Type(_LSWC_Refusal(ObjBindMethod(World.Native, "Target", Id))), Changes[1])
	}
}
Test("local server sweep contract: a configured view accepts only its own loopback entry", _LSWC_With.Bind(_LSWC_ConfiguredView))

_LSWC_BoundEntry(World) {
	Seen := []
	Verdict := {Value: 0}
	World.Native.Options["entry_bound"] := (Id, Source) => (Seen.Push(Id, Source), Verdict.Value)
	Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha"))
	AssertEqual("TypeError", Type(Err))
	AssertContains(Err.Message, "requires an originating source")
	Source := {Generation: 1}
	AssertEqual("", World.Native.Target("alpha", Source)["entry_id"], "a typed absence is no entry")
	AssertEqual("alpha", Seen[1])
	AssertTrue(Seen[2] == Source, "the receipt reaches the port")
	Verdict.Value := _LSWC_Entry()
	AssertEqual("entry-1", World.Native.Target("alpha", Source)["entry_id"])
	AssertEqual(0, World.Count("entry"), "the unbound port is not read")
	for Value in [1, "0", "", 0.0] {
		Verdict.Value := Value
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha", Source))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "must be a Map or false")
	}
}
Test("local server sweep contract: a receipt-bound entry needs its source and a typed verdict", _LSWC_With.Bind(_LSWC_BoundEntry))





; ==================================
; ==================================
; ======= 4/ Sweep Admission =======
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





; ============================
; ============================
; ======= 5/ Port Scan =======
; ============================
; ============================

_LSWC_ScanWorld(World) {
	World.Native.Options["scan_ports"] := ObjBindMethod(World, "Scan")
	World.Native.Options["discovery"] := Map("alpha", Map("process_names", ["alpha"]))
}

_LSWC_Running(Id, Port, Source := "listening") {
	return Map("id", Id, "running", true, "pids", [1], "base_url", "http://127.0.0.1:" . Port . "/v1",
		"port", Port, "source", Source, "detail", "", "needs_listeners", false)
}

_LSWC_Stopped(Id, Port) {
	return Map("id", Id, "running", false, "pids", [], "base_url", "http://127.0.0.1:" . Port . "/v1",
		"port", Port, "source", "", "detail", "no running process", "needs_listeners", false)
}

_LSWC_ScanJoins(World) {
	global LLM_LOCAL_SERVER_SCANS
	_LSWC_ScanWorld(World)
	Heard := []
	AssertEqual(true, World.Call("Rescan", (*) => Heard.Push("first")))
	AssertEqual(true, World.Native.Rescan((*) => Heard.Push("second")))
	AssertEqual(1, World.Scans.Length, "a rescan asked during the scan joins it")
	AssertEqual(0, World.Count("capture"), "no server is probed before the scan answers")
	Entries := World.Scans[1]["entries"]
	AssertEqual(1, Entries.Length, "a server without a descriptor is not looked for")
	AssertEqual("alpha", Entries[1]["id"])
	AssertEqual("alpha", Entries[1]["descriptor"]["process_names"][1])
	AssertEqual("http://127.0.0.1:9001/v1", Entries[1]["base_url"])
	Results := Map("alpha", _LSWC_Running("alpha", 8181))
	World.Scans[1]["done"].Call(Results)
	AssertEqual(2, World.Count("capture"), "each waiting rescan runs, the newest last")
	Last := World.Transport.Probes[World.Transport.Probes.Length]
	AssertEqual("alpha", Last["id"], "a server that cannot be looked for is not probed")
	AssertEqual("http://127.0.0.1:8181/v1", Last["target"]["base_url"])
	World.Transport.Answer(World.Transport.Probes.Length, 200, "m")
	AssertEqual(1, Heard.Length)
	AssertEqual("second", Heard[1], "the newest intent wins")
	Missing := LLM_LOCAL_SERVER_SCANS["beta"]
	AssertEqual("beta", Missing["id"])
	AssertEqual(false, Missing["running"])
	AssertEqual(0, Missing["pids"].Length)
	AssertEqual("http://127.0.0.1:9002/v1", Missing["base_url"])
	AssertEqual(0, Missing["port"])
	AssertEqual("", Missing["source"])
	AssertEqual("no discovery descriptor in local_servers.json", Missing["detail"])
	AssertEqual(false, Missing["needs_listeners"])
	AssertEqual(8181, LLM_LOCAL_SERVER_SCANS["alpha"]["port"], "requests outside the owner follow the scan")
	World.Scans[1]["done"].Call(Results)
	AssertEqual(2, World.Count("capture"), "a repeated answer starts no sweep")
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(2, World.Scans.Length, "the next rescan scans again")
}
Test("local server sweep contract: rescans wait for one scan and follow its addresses", _LSWC_With.Bind(_LSWC_ScanJoins))

_LSWC_ScanRefused(World) {
	_LSWC_ScanWorld(World)
	World.Admitted := false
	AssertEqual(false, World.Native.Rescan())
	World.Admitted := true
	World.Change("paused")
	AssertEqual(false, World.Native.Rescan())
	Suspend(false)
	AssertEqual(0, World.Scans.Length)
	World.Arm("scan", 1, _LSWC_ThrowNow)
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(1, World.Errors.Length)
	AssertEqual("scan", World.Errors[1]["kind"])
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
	AssertEqual(true, World.Native.Rescan(), "a failed scan is not waited for")
	AssertEqual(2, World.Scans.Length)
	World.Change("closed")
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(2, World.Scans.Length)
}
Test("local server sweep contract: a refused or failed scan holds nothing", _LSWC_With.Bind(_LSWC_ScanRefused))

; A stopped server keeps the address the user gave it, and only that one is probed.
_LSWC_ScanAndUserAddress(World) {
	World.Native.PortScans := Map("alpha", _LSWC_Stopped("alpha", 9001), "beta", _LSWC_Stopped("beta", 9002))
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", "http://127.0.0.1:7777/v1")
	Lines := _LSSC_Logged(ObjBindMethod(World.Native, "Rescan"))
	AssertEqual(1, World.Transport.Probes.Length)
	AssertEqual("http://127.0.0.1:7777/v1", World.Transport.Probes[1]["target"]["base_url"])
	_LSSC_AssertLogged(Lines, "'alpha' probed at http://127.0.0.1:7777/v1 (address set by the user).")
	_LSSC_AssertLogged(Lines, "'beta' is not probed: no running process.")
	World.Native.PortScans["beta"] := _LSWC_Running("beta", 8182, "cli")
	Lines := _LSSC_Logged(ObjBindMethod(World.Native, "Rescan"))
	_LSSC_AssertLogged(Lines, "'beta' probed at http://127.0.0.1:8182/v1 (port from cli).")
}
Test("local server sweep contract: a stopped server is probed only at the user's address", _LSWC_With.Bind(_LSWC_ScanAndUserAddress))

_LSWC_NothingRunning(World) {
	World.Native.PortScans := Map("alpha", _LSWC_Stopped("alpha", 9001), "beta", _LSWC_Stopped("beta", 9002))
	Heard := []
	loop 2
		AssertEqual(true, World.Native.Rescan((*) => Heard.Push(1)))
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(2, World.Published.Length, "an empty sweep is published at once, each time")
	AssertEqual(2, Heard.Length)
	AssertEqual(false, World.Native.IsStale())
	AssertEqual(0, World.Native.Detected().Length)
	AssertEqual(0, World.Native.Result("alpha"))
}
Test("local server sweep contract: no running server publishes an empty sweep", _LSWC_With.Bind(_LSWC_NothingRunning))





; ==============================
; ==============================
; ======= 6/ Probe Slots =======
; ==============================
; ==============================

; A producer whose logical ticket changes the owner while it is read.
_LSWC_DirectProbe(World, Verdict, Action := 0, SweepGeneration := 0) {
	Native := World.Native
	Target := Native.Target("alpha")
	Sweep := Map("source", {Generation: 1}, "targets", Map("alpha", Target), "configuration", Native.ConfigurationGeneration,
		"intent", Native.RescanGeneration, "generation", SweepGeneration, "accepted", false)
	Ticket := Map("is_current", (*) => (Action ? Action.Call() : 0, Verdict))
	return Native._Probe(Sweep, Map("id", "alpha", "base_url", Target["base_url"]), (*) => 0, Ticket)
}

_LSWC_ProducerRefusals() {
	for Verdict in [false, "1", 2, ""] {
		World := _LSWC_World()
		AssertEqual(true, _LSWC_DirectProbe(World, Verdict), "a retired producer has nothing to report")
		AssertEqual(0, World.Native.Jobs.Count)
	}
	Suspended := A_IsSuspended
	for Kind in ["generation", "intent", "configuration", "closed", "paused"] {
		World := _LSWC_World()
		try AssertEqual(false, _LSWC_DirectProbe(World, true, ObjBindMethod(World, "Change", Kind)), Kind)
		finally Suspend(Suspended)
		AssertEqual(0, World.Native.Jobs.Count, Kind)
	}
	World := _LSWC_World()
	AssertEqual(false, _LSWC_DirectProbe(World, true, 0, 7), "a sweep of another generation owns no slot")
	AssertEqual(0, World.Native.Jobs.Count)
}
Test("local server sweep contract: a producer that lost its sweep takes no slot", _LSWC_ProducerRefusals)

; An unsettled request keeps its slot; the newest sweep waits behind it.
_LSWC_SlotSuccession(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(2, World.Transport.Probes.Length, "no request is sent behind an unsettled one")
	AssertEqual(0, World.Errors.Length)
	AssertEqual(2, World.Timers.Count, "the retained jobs keep their retry")
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Probes.Length)
	AssertTrue(World.Native.Controller.IsSweeping(), "a retained job leaves the newest search alone")
	World.Transport.Settles := true
	World.Tick("alpha"), World.Tick("beta")
	AssertEqual(4, World.Transport.Probes.Length, "each slot goes to its newest successor alone")
	World.Transport.Answer(1, 200, "old"), World.Transport.Answer(2, 200, "old")
	AssertEqual(0, World.Published.Length, "an older answer has no say")
	World.Transport.Answer(3, 200, "new"), World.Transport.Answer(4, 200)
	AssertEqual(1, World.Published.Length)
	AssertEqual("new", World.Native.Result("alpha")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a slot passes to its newest successor once settled", _LSWC_With.Bind(_LSWC_SlotSuccession))

; A foreign request in the slot is stopped, waited for, then replaced.
_LSWC_ForeignRequest(World) {
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.Transport.Settles := false
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Transport.Probes.Length, "only the free slot is used")
	AssertEqual("alpha", World.Transport.Cancels[1])
	AssertEqual(2, World.Timers.Count, "a waiting job keeps its retry")
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Cancels.Length, "each retry asks again")
	World.Transport.Settles := true
	World.Tick("alpha")
	AssertEqual(2, World.Transport.Probes.Length)
	AssertEqual("alpha", World.Transport.Probes[2]["id"])
}
Test("local server sweep contract: a job waits for a foreign request to stop", _LSWC_With.Bind(_LSWC_ForeignRequest))

; The world changes while the foreign request is being stopped.
_LSWC_ChangedWhileStopping(World) {
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.ArmChange("cancel", 1, "source")
	World.Native.Rescan()
	AssertEqual(0, World.Transport.Probes.Length, "a replaced source is not probed")
}
Test("local server sweep contract: a source replaced while a request stops is not probed", _LSWC_With.Bind(_LSWC_ChangedWhileStopping))

; The last step before the request is sent.
_LSWC_ChangedAtDispatch(Kind, World) {
	World.ArmChange("pending", 1, Kind)
	World.Native.Rescan()
	Sent := 0
	for Record in World.Transport.Probes
		Sent += Record["id"] == "alpha"
	AssertEqual(0, Sent, "nothing is sent for a slot lost at the last step")
}
for Kind in ["closed", "paused", "slot", "cancelled"]
	Test("local server sweep contract: a " . Kind . " slot sends nothing", _LSWC_With.Bind(_LSWC_ChangedAtDispatch.Bind(Kind)))

; What the transport answers to the request itself.
_LSWC_DispatchVerdict(Verdict, World) {
	World.Transport.Verdict := Verdict
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Published.Length, "a refused request is a verdict")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	AssertEqual(0, World.Errors.Length)
	AssertEqual(0, World.Native.Jobs.Count)
	AssertEqual(0, World.Timers.Count)
}
for Verdict in [false, "1", 2]
	Test("local server sweep contract: a request answered by " . Type(Verdict) . " " . Verdict . " is down",
		_LSWC_With.Bind(_LSWC_DispatchVerdict.Bind(Verdict)))

_LSWC_DispatchThrows(World) {
	World.Arm("probe", 1, _LSWC_ThrowNow)
	AssertEqual(true, World.Native.Rescan())
	AssertEqual("probe", World.Errors[1]["kind"])
	AssertEqual("alpha", World.Errors[1]["id"])
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
	World.Transport.Answer(2, 200, "b")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	AssertEqual("up", World.Native.Result("beta")["status"])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a request that throws is reported and down", _LSWC_With.Bind(_LSWC_DispatchThrows))

_LSWC_ImmediateAnswer(World) {
	World.Arm("probe", 1, () => World.Transport.Answer(1, 200, "fast"))
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Native.Jobs.Count, "an answer given during the send frees its slot")
	AssertEqual(1, World.Timers.Count)
	World.Transport.Answer(2, 200)
	AssertEqual("fast", World.Native.Result("alpha")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: an answer during the send is kept", _LSWC_With.Bind(_LSWC_ImmediateAnswer))

; The transport can drop a request without an answer.
_LSWC_SilentTransport(World) {
	World.Native.Rescan()
	World.Transport.Records.Delete("alpha")
	World.Tick("alpha")
	AssertEqual(1, World.Native.Jobs.Count, "a dropped request frees its slot")
	World.Transport.Answer(2, 200, "b")
	AssertEqual("down", World.Native.Result("alpha")["status"])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a request dropped in silence is down", _LSWC_With.Bind(_LSWC_SilentTransport))

_LSWC_RunningTick(World) {
	World.Native.Rescan()
	Job := World.Native.Jobs["alpha"], Ticket := Job["ticket"]
	Asked := World.Count("source")
	World.Tick("alpha")
	AssertEqual(Asked, World.Count("source"), "a running request is not checked twice")
	AssertEqual(2, World.Timers.Count)
	; A ticket read as lost once, then as held, retires nothing.
	Answers := [false]
	Job["ticket"] := (*) => Answers.Length ? Answers.Pop() : Ticket.Call()
	World.Tick("alpha")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(0, World.Published.Length)
	Suspend(true)
	World.Tick("alpha"), World.Tick("beta")
	AssertEqual(2, World.Native.Jobs.Count, "a pause keeps the running requests")
	AssertEqual(0, World.Transport.Cancels.Length)
	Suspend(false)
	for Verdict in ["1", 2] {
		Job["ticket"] := _LSMC_Constant.Bind(Verdict)
		AssertEqual(false, World.Transport.Probes[1]["current"].Call())
		AssertEqual(false, World.Native._PendingJobCurrent(Job) ? true : false, "a ticket answers an exact true")
	}
	World.Tick("alpha")
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length, "one lost ticket retires the whole sweep")
	AssertEqual(0, World.Published.Length)
}
Test("local server sweep contract: a running request is watched without a second check", _LSWC_With.Bind(_LSWC_RunningTick))

_LSWC_CancelledDuringPause(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(false, World.Call("Cancel"))
	Suspend(true)
	World.Transport.Settles := true
	World.Tick("alpha"), World.Tick("beta")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a pause does not keep a cancelled request", _LSWC_With.Bind(_LSWC_CancelledDuringPause))

; A nested poll must leave the job to the one already running.
_LSWC_NestedTick(World) {
	Seen := []
	World.Arm("source", 2, () => (World.Tick("alpha"), Seen.Push(World.Transport.Probes.Length)))
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(0, Seen[1], "the nested poll sends nothing")
	AssertEqual(2, World.Transport.Probes.Length)
}
Test("local server sweep contract: a nested poll sends nothing twice", _LSWC_With.Bind(_LSWC_NestedTick))

; Alpha answered but its request is not settled; its retries spare the search.
_LSWC_AnsweredDebt(World) {
	World.Native.Rescan()
	Probe := World.Transport.Probes[1]
	World.Transport.Settles := false
	Probe["settle"].Call(Map("ok", true, "status", 200, "body", '{"data":[{"id":"a"}]}'))
	AssertTrue(World.Native.Jobs.Has("alpha"))
	Asked := World.Count("source")
	Probe["settle"].Call(0)
	AssertEqual(Asked, World.Count("source"), "a second answer is not looked at")
	World.Tick("alpha")
	AssertTrue(World.Native.Controller.IsSweeping(), "the other server is still searched")
	World.Transport.Settles := true
	World.Tick("alpha")
	AssertFalse(World.Native.Jobs.Has("alpha"))
	Late := World.TimerCalls.Length
	Probe["settle"].Call(0)
	AssertTrue(World.Native.Controller.IsSweeping(), "an answer after the end cannot stop the search")
	World.Transport.Answer(2, 200, "b")
	AssertEqual("a", World.Native.Result("alpha")["models"][1])
	AssertEqual("b", World.Native.Result("beta")["models"][1])
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a late or repeated answer cannot stop the search", _LSWC_With.Bind(_LSWC_AnsweredDebt))

_LSWC_StaleAnswer(World) {
	World.Native.Rescan()
	World.Change("source")
	World.Transport.Answer(1, 200, "a")
	AssertEqual(0, World.Published.Length)
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length, "the whole sweep of a replaced source is stopped")
}
Test("local server sweep contract: an answer under a replaced source ends its sweep", _LSWC_With.Bind(_LSWC_StaleAnswer))

; Alpha's poll is running when beta's answer finds the source replaced.
_LSWC_BusyJobStopped(World) {
	Seen := []
	World.Native.Rescan()
	World.Transport.Records.Delete("alpha")
	World.Transport.Records["alpha"] := Map("id", "alpha")
	World.Native.Jobs["alpha"]["phase"] := "waiting"
	World.Arm("source", 1, () => (World.Change("source"), World.Transport.Answer(2, 200, "b"),
		Seen.Push(World.Transport.Records.Has("alpha"), World.Native.Jobs.Has("beta"))))
	World.Tick("alpha")
	AssertEqual(false, Seen[1], "alpha's request is stopped without waiting for its poll")
	AssertEqual(false, Seen[2], "beta's slot is freed at once")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a replaced source stops a busy job's request at once", _LSWC_With.Bind(_LSWC_BusyJobStopped))

; Beta's older job is polled while the new sweep sends alpha's request.
_LSWC_OlderSweepRetired(World) {
	World.Native.Rescan()
	World.Arm("probe", 1, ObjBindMethod(World, "Tick", "beta"))
	AssertEqual(true, World.Native.Rescan())
	AssertTrue(World.Native.Controller.IsSweeping(), "the older sweep's end is not the newer one's")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(4, World.Transport.Probes.Length)
	World.Transport.Answer(3, 200, "a"), World.Transport.Answer(4, 200, "b")
	AssertEqual("a", World.Native.Result("alpha")["models"][1])
	AssertEqual(0, World.Errors.Length)
}
Test("local server sweep contract: retiring an older sweep spares the newer one", _LSWC_With.Bind(_LSWC_OlderSweepRetired))





; =====================================
; =====================================
; ======= 7/ Request Permission =======
; =====================================
; =====================================

; The permission the transport asks for before it sends or delivers.
_LSWC_Permission(World) {
	World.Native.Rescan()
	World.Calls := Map()
	return World.Transport.Probes[1]["current"]
}

; Port, call number, answer, and how often the source and entry were then read.
_LSWC_PermissionRefused(Port, Nth, Value, Sources, Entries, World) {
	Current := _LSWC_Permission(World)
	World.Answer(Port, Nth, Value)
	AssertEqual(false, Current.Call())
	AssertEqual(Sources, World.Count("source"), "a refused step is the last one")
	AssertEqual(Entries, World.Count("entry"))
	AssertEqual(true, Current.Call())
}
for Row in [["admit", 1, false, 0, 0], ["source", 1, false, 1, 0], ["source", 1, "1", 1, 0], ["admit", 2, false, 1, 1],
	["source", 2, false, 2, 1], ["entry", 1, 0, 1, 1]]
	Test("local server sweep contract: a request loses its permission when " . Row[1] . " " . Row[2] . " answers " . Type(Row[3]) . " " . Row[3],
		_LSWC_With.Bind(_LSWC_PermissionRefusedWithEntry.Bind(Row*)))

_LSWC_PermissionRefusedWithEntry(Port, Nth, Value, Sources, Entries, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	_LSWC_PermissionRefused(Port, Nth, Value, Sources, Entries, World)
}

_LSWC_PermissionTicket(World) {
	Current := _LSWC_Permission(World)
	Job := World.Native.Jobs["alpha"], Ticket := Job["ticket"]
	for Nth in [1, 2] {
		State := {Left: Nth}
		Job["ticket"] := (*) => (State.Left -= 1, State.Left == 0 ? false : Ticket.Call())
		World.Calls := Map()
		AssertEqual(false, Current.Call())
		AssertEqual(Nth - 1, World.Count("source"), "a lost ticket is the last step")
	}
	Job["ticket"] := Ticket
	AssertEqual(true, Current.Call())
}
Test("local server sweep contract: a request asks its ticket before and after its target", _LSWC_With.Bind(_LSWC_PermissionTicket))

; The state changes at the very last source check.
_LSWC_PermissionChanged(Kind, World) {
	Current := _LSWC_Permission(World)
	World.ArmChange("source", 2, Kind)
	AssertEqual(false, Current.Call() ? true : false)
	AssertEqual(2, World.Count("source"))
}
for Kind in ["slot", "cancelled", "closed", "paused", "configuration", "intent", "generation"]
	Test("local server sweep contract: a " . Kind . " change at the last check withdraws a request", _LSWC_With.Bind(_LSWC_PermissionChanged.Bind(Kind)))

; An older job of the same slot, a cancelled job and a closed owner ask nothing.
_LSWC_PermissionLost(Kind, World) {
	Current := _LSWC_Permission(World)
	if Kind == "replaced" {
		World.Native.Rescan()
		World.Calls := Map()
	} else
		World.Change(Kind)
	AssertEqual(false, Current.Call())
	AssertEqual(0, World.Count("admit"))
	AssertEqual(0, World.Count("source"))
}
for Kind in ["replaced", "cancelled", "closed", "slot"]
	Test("local server sweep contract: a " . Kind . " job asks for no permission", _LSWC_With.Bind(_LSWC_PermissionLost.Bind(Kind)))

_LSWC_PermissionBatch(World) {
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
	Current := _LSWC_Permission(World)
	AssertEqual(true, Current.Call())
	AssertEqual(1, World.BatchIds.Length)
	AssertEqual("alpha", World.BatchIds[1], "only the job's own entry is read")
	AssertEqual(1, World.Count("source"), "the batch already checked its source once")
	Source := World.Native.Jobs["alpha"]["source"]
	Refused := [0, Map(), Map("source", {}, "entries", Map("alpha", 0)), Map("source", Source), Map("source", Source, "entries", [0]),
		Map("source", Source, "entries", Map()), Map("source", Source, "entries", Map("beta", 0)),
		Map("source", Source, "entries", Map("alpha", 0, "beta", 0)), Map("source", Source, "entries", Map("alpha", _LSWC_Entry()))]
	for Index, Batch in Refused {
		World.Answer("batch", 1, Batch)
		AssertEqual(false, Current.Call(), "refused batch " . Index)
	}
	AssertEqual(true, Current.Call())
}
Test("local server sweep contract: a batched target must hold the job's entry alone", _LSWC_With.Bind(_LSWC_PermissionBatch))





; =========================================
; =========================================
; ======= 8/ Cancellation And Pause =======
; =========================================
; =========================================

_LSWC_Cancel(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Native.Rescan()
	World.Call("Cancel")
	_LSWC_AssertIdle(World)
	AssertEqual(true, World.Native.Cancel(), "nothing is owed any more")
	AssertEqual(2, World.Transport.Cancels.Length)
	AssertEqual(false, World.Native.IsCurrent(Receipt), "a cancellation retires the captured rows")
	AssertEqual(false, World.Native.Closed)
	AssertEqual(1, World.Published.Length)
	AssertEqual(true, World.Native.Rescan(), "a cancelled owner searches again")
	World.Native.Cancel(true)
	AssertEqual(true, World.Native.Closed)
	AssertEqual(false, World.Native.Rescan(), "a closed owner does not")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation stops the search and its rows", _LSWC_With.Bind(_LSWC_Cancel))

_LSWC_CancelDebts(World) {
	World.Transport.Records["other"] := Map("id", "other")
	World.Transport.Settles := false
	AssertEqual(false, World.Native.Cancel(), "a request without a job is still owed")
	World.Transport.Settles := true
	AssertEqual(true, World.Native.Cancel())
	World.Native.Rescan()
	World.Transport.Settles := false
	AssertEqual(false, World.Native.Cancel())
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual(false, World.Call("RetryPending"))
	World.Transport.Settles := true
	World.Transport.Settled := false
	AssertEqual(false, World.Native.RetryPending(), "the transport can still owe something")
	_LSWC_AssertIdle(World)
	World.Transport.Settled := true
	AssertEqual(true, World.Native.RetryPending())
}
Test("local server sweep contract: a cancellation tells what is still owed", _LSWC_With.Bind(_LSWC_CancelDebts))

; The request settles only at the second question, so its job is still held.
_LSWC_CancelHeldJob(World) {
	World.Native.Rescan()
	World.Transport.Answer(2, 200)
	World.Transport.Settles := false
	World.Arm("cancel", 2, () => World.Transport.Settles := true)
	AssertEqual(false, World.Native.Cancel(), "a held job is a debt")
	AssertEqual(1, World.Native.Jobs.Count)
	AssertEqual(0, World.Transport.Records.Count)
	AssertEqual(true, World.Native.Cancel())
}
Test("local server sweep contract: a held job is owed after its request", _LSWC_With.Bind(_LSWC_CancelHeldJob))

_LSWC_CancelTimerRefused(Verdict, World) {
	World.Native.Rescan()
	World.TimerVerdict := Verdict
	AssertEqual(false, World.Native.Cancel(), "a poll that is not stopped keeps its job")
	AssertEqual(2, World.Native.Jobs.Count)
	AssertEqual("timer", World.Errors[1]["kind"])
	AssertEqual("Local server queue timer was refused.", World.Errors[1]["detail"].Message)
	AssertEqual("", World.Errors[1]["id"])
	World.TimerVerdict := true
	AssertEqual(true, World.Native.RetryPending())
}
for Verdict in [false, "1", 2]
	Test("local server sweep contract: a poll stopped with " . Type(Verdict) . " " . Verdict . " is still owed",
		_LSWC_With.Bind(_LSWC_CancelTimerRefused.Bind(Verdict)))

_LSWC_CancelWhileSending(World) {
	Seen := []
	World.Arm("probe", 1, () => Seen.Push(World.Native.Cancel()))
	World.Native.Rescan()
	AssertEqual(false, Seen[1], "a job being sent is not settled yet")
	AssertEqual(1, World.Transport.Probes.Length, "the cancelled sweep goes no further")
	AssertEqual(0, World.Published.Length)
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation during the send stops the sweep", _LSWC_With.Bind(_LSWC_CancelWhileSending))

_LSWC_CancelDropsSuccessor(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	World.Native.Rescan()
	AssertEqual(false, World.Native.Cancel())
	World.Transport.Settles := true
	AssertEqual(true, World.Native.RetryPending())
	AssertEqual(2, World.Transport.Probes.Length, "the waiting sweep is cancelled with the running one")
	_LSWC_AssertIdle(World)
}
Test("local server sweep contract: a cancellation also drops the waiting sweep", _LSWC_With.Bind(_LSWC_CancelDropsSuccessor))

_LSWC_ClosedDropsSuccessor(World) {
	World.Native.Rescan()
	World.Transport.Settles := false
	World.Native.Rescan()
	World.Change("closed")
	World.Transport.Settles := true
	World.Native.RetryPending()
	AssertEqual(0, World.Native.Jobs.Count, "a closed owner promotes no successor")
	AssertEqual(2, World.Transport.Probes.Length)
}
Test("local server sweep contract: a closed owner sends no waiting request", _LSWC_With.Bind(_LSWC_ClosedDropsSuccessor))

; Stopping a poll lets the slot change hands before it is released.
_LSWC_ReleaseOvertaken(World) {
	World.Native.PortScans := Map("beta", _LSWC_Stopped("beta", 9002))
	World.Native.Rescan()
	World.Arm("timer", 1, () => (World.Native.Cancel(), World.Native.Rescan()))
	AssertEqual(false, World.Native.Cancel(), "the slot now belongs to a newer job")
	AssertEqual(1, World.Native.Jobs.Count, "an older release cannot free it")
	AssertEqual("active", World.Native.Jobs["alpha"]["phase"])
	AssertEqual(1, World.Timers.Count)
}
Test("local server sweep contract: a release overtaken by a newer job spares it", _LSWC_With.Bind(_LSWC_ReleaseOvertaken))

_LSWC_PauseIdle(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	AssertEqual(true, World.Native.Pause())
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m1"), "an idle pause keeps the rows and their models")
	AssertEqual(false, World.Native.IsStale())
}
Test("local server sweep contract: pausing an idle owner keeps its rows", _LSWC_With.Bind(_LSWC_PauseIdle))

_LSWC_PauseBusy(Kind, World) {
	World.Sweep()
	Native := World.Native
	Receipt := Native.Capture("alpha")
	switch Kind {
		case "job": Native.Jobs["alpha"] := Map("id", "alpha", "phase", "active", "busy", false, "timer", (*) => 0, "successor", 0, "settle", 0)
		case "request": World.Transport.Records["alpha"] := Map("id", "alpha")
		case "search": Native.Controller.Active := true
		case "setup": Native.RescanBusy := true
		case "queued": Native.QueuedRescan := Map()
		case "scan": Native.ScanWaiters := []
		case "closed": Native.Closed := true
	}
	AssertEqual(true, Native.Pause())
	AssertEqual(0, Native.Views.Count, "work in flight is cancelled with its rows")
	AssertEqual(false, Native.Controller.IsSweeping())
	AssertEqual(Kind == "closed", Native.Closed)
	AssertEqual(0, World.Transport.Records.Count)
}
for Kind in ["job", "request", "search", "setup", "queued", "scan", "closed"]
	Test("local server sweep contract: pausing with a " . Kind . " in flight cancels it", _LSWC_With.Bind(_LSWC_PauseBusy.Bind(Kind)))

_LSWC_PauseTwoJobs(World) {
	World.Native.Rescan()
	World.Native.Pause()
	_LSWC_AssertIdle(World)
	AssertEqual(2, World.Transport.Cancels.Length)
}
Test("local server sweep contract: pausing a sweep stops every request", _LSWC_With.Bind(_LSWC_PauseTwoJobs))

_LSWC_JobMemory(World) {
	Counter := {Freed: 0}
	World.Native.Rescan()
	World.Native.Jobs["alpha"]["witness"] := _LSMC_Witness(Counter)
	World.Native.Cancel()
	World.Transport.Probes := [], World.TimerCalls := []
	AssertEqual(1, Counter.Freed, "a released job is freed with its poll")
}
Test("local server sweep contract: a released job is not kept alive by its poll", _LSWC_With.Bind(_LSWC_JobMemory))





; ================================
; ================================
; ======= 9/ Default Ports =======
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
