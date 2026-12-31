; tests/unit/ai/servers/test_local_server_write_contract.ahk

; ==============================================================================
; MODULE: Local Server Write Contract Tests
; DESCRIPTION:
; Checks how LocalServersOwner changes an address, a key or a model: which
; fields it refuses, what stays unsaved until the entry exists, what it hands to
; the private publisher, and the permission the publisher asks for before and
; after its file is durable. test_local_server_write_admission.ahk checks the
; same permission over the real curl owner.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Refused Changes =======
; ==================================
; ==================================

_LSKC_Fields(World) {
	World.Servers["beta"]["auth"] := "required"
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	Refused := [0, Map(), Map("name", "x"), Map("token", "x", "extra", "y"), Map(1, "x"), Map("token", 5), Map("base_url", 5),
		Map("token", "a`nb"), Map("model", ""), Map("model", "m3"), Map("base_url", ""), Map("base_url", "ftp://127.0.0.1/v1"),
		Map("base_url", "http://127.0.0.1/a b")]
	for Index, Fields in Refused
		AssertEqual(false, World.Native.Apply(Receipt, Fields), "refused fields " . Index)
	AssertEqual(false, World.Native.Apply({}, Map("token", "x")), "a made-up row changes nothing")
	AssertEqual(false, World.Native.Apply(World.Native.Capture("beta"), Map("token", "")), "a server that needs a key keeps one")
	AssertEqual(0, World.Applied.Length)
	AssertEqual(0, World.Native.Pending.Count)
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m1"), "a refused change retires nothing")
	AssertEqual(false, World.Native.Writing)
}
Test("local server write contract: an unusable field changes nothing", _LSWC_With.Bind(_LSKC_Fields))

; A generic entry may drop its key only while its address is this machine.
_LSKC_KeylessGeneric(World) {
	World.Entries["alpha"] := _LSWC_Entry("Provider", "openai")
	Receipt := World.Native.Capture("alpha")
	AssertEqual(false, World.Native.Apply(Receipt, Map("token", "", "base_url", "https://example.com/v1")))
	AssertEqual(0, World.Applied.Length)
	World.ApplyVerdict := false
	World.Native.Apply(Receipt, Map("token", ""))
	AssertEqual(1, World.Applied.Length, "the entry's own loopback address counts")
	World.Native.Apply(Receipt, Map("token", "k2", "base_url", "https://example.com/v1"))
	AssertEqual(2, World.Applied.Length, "a key travels anywhere the user says")
}
Test("local server write contract: a generic entry goes keyless on loopback only", _LSWC_With.Bind(_LSKC_KeylessGeneric))





; =================================
; =================================
; ======= 2/ Unsaved Fields =======
; =================================
; =================================

_LSKC_Pending(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Native.Rescan()
	Result := World.Call("Apply", Receipt, Map("base_url", "HTTP://127.0.0.1:7777/v1"))
	AssertEqual(2, Result.Count)
	AssertEqual(false, Result["saved"])
	AssertEqual(true, Result["pending"])
	AssertEqual(0, World.Applied.Length, "an address without an entry is not saved")
	AssertEqual("HTTP://127.0.0.1:7777/v1", World.Native.Target("alpha")["base_url"])
	AssertEqual(false, World.Native.Controller.IsSweeping(), "the running search is over")
	AssertEqual(true, World.Native.IsStale())
	AssertEqual(false, World.Native.IsCurrent(Receipt), "the row was captured with the older address")
	AssertEqual(false, World.Native.IsCurrent(Receipt, "m1"))
	World.Native.Apply(World.Native.Capture("alpha"), Map("token", "typed"))
	Target := World.Native.Target("alpha")
	AssertEqual("typed", Target["token"], "a second field joins the first")
	AssertEqual("HTTP://127.0.0.1:7777/v1", Target["base_url"])
	AssertEqual("http://127.0.0.1:9002/v1", World.Native.Target("beta")["base_url"], "another row is untouched")
	World.Native.Cancel()
	; Choosing a model creates the entry with what was typed.
	World.Transport.Probes := []
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	AssertTrue(World.Native.Apply(Receipt, Map("model", "m2")) == World.ApplyVerdict, "the publisher's receipt is returned")
	Applied := World.Applied[1]
	AssertEqual("alpha", Applied["id"])
	AssertEqual(3, Applied["fields"].Count)
	AssertEqual("HTTP://127.0.0.1:7777/v1", Applied["fields"]["base_url"])
	AssertEqual("typed", Applied["fields"]["token"])
	AssertEqual("m2", Applied["fields"]["model"])
	AssertEqual(true, Applied["select"])
	AssertEqual(0, World.Native.Pending.Count, "saved fields are no longer pending")
	AssertEqual("http://127.0.0.1:9001/v1", World.Native.Target("alpha")["base_url"])
}
Test("local server write contract: fields wait for the entry a chosen model creates", _LSWC_With.Bind(_LSKC_Pending))

; Another thread opens a new menu between two checks of the same change.
_LSKC_PendingOvertaken(Nth, World) {
	Receipt := World.Native.Capture("alpha")
	_LSWC_Interrupt(World, "_HeldViewCurrent", Nth, ObjBindMethod(World.Native, "BeginView"), _LSWC_BeforeMethod)
	AssertEqual(false, World.Native.Apply(Receipt, Map("token", "typed")))
	AssertEqual(0, World.Native.Pending.Count)
	AssertEqual(false, World.Native.Writing)
	AssertTrue(World.Native.Apply(World.Native.Capture("alpha"), Map("token", "typed")) is Map)
}
for Nth in [2, 3]
	Test("local server write contract: a change overtaken at check " . Nth . " keeps no field", _LSWC_With.Bind(_LSKC_PendingOvertaken.Bind(Nth)))

_LSKC_WriterOvertaken(World) {
	World.Entries["alpha"] := _LSWC_Entry()
	Receipt := World.Native.Capture("alpha")
	_LSWC_Interrupt(World, "_ViewCurrent", 1, () => World.Native.Writing := true)
	AssertEqual(false, World.Native.Apply(Receipt, Map("token", "x")))
	AssertEqual(0, World.Applied.Length)
	AssertEqual(true, World.Native.Writing, "the other writer keeps its turn")
}
Test("local server write contract: a change yields to a writer that came first", _LSWC_With.Bind(_LSKC_WriterOvertaken))





; ================================
; ================================
; ======= 3/ Saved Changes =======
; ================================
; ================================

_LSKC_Saved(World) {
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Native.Rescan()
	Nested := []
	World.Arm("apply", 1, () => Nested.Push(World.Native.Apply(Receipt, Map("token", "nested"))))
	AssertTrue(World.Native.Apply(Receipt, Map("token", "new")) == World.ApplyVerdict)
	AssertEqual(false, Nested[1], "one change is written at a time")
	AssertEqual(1, World.Applied.Length)
	Applied := World.Applied[1]
	AssertEqual("alpha", Applied["id"])
	AssertEqual("http://127.0.0.1:9001/v1", Applied["fields"]["base_url"], "the other fields keep their value")
	AssertEqual("new", Applied["fields"]["token"])
	AssertEqual("saved", Applied["fields"]["model"])
	AssertEqual(false, Applied["select"], "a key does not choose a model")
	AssertEqual(1, Applied["source"].Generation)
	AssertEqual(false, World.Native.IsCurrent(Receipt), "the row was captured before the change")
	AssertEqual(false, World.Native.Controller.IsSweeping())
	AssertEqual(true, World.Native.IsStale())
	AssertEqual(false, World.Native.Writing)
	World.Native.Cancel()
	World.Transport.Probes := []
	World.Sweep()
	AssertTrue(World.Native.Apply(World.Native.Capture("alpha"), Map("base_url", "http://127.0.0.1:7777/v1")) is Map)
	AssertEqual("http://127.0.0.1:7777/v1", World.Applied[2]["fields"]["base_url"])
	AssertEqual("k", World.Applied[2]["fields"]["token"])
	AssertEqual("saved", World.Applied[2]["fields"]["model"])
	World.Transport.Probes := []
	World.Sweep()
	AssertTrue(World.Native.Apply(World.Native.Capture("alpha"), Map("model", "m1")) is Map)
	AssertEqual("m1", World.Applied[3]["fields"]["model"])
	AssertEqual(true, World.Applied[3]["select"])
}
Test("local server write contract: a change reaches the publisher whole and retires its row", _LSWC_With.Bind(_LSKC_Saved))

_LSKC_BoundEntry(World) {
	World.Entries["alpha"] := _LSWC_Entry()
	Sources := []
	World.Native.Options["entry_bound"] := (Id, Source) => (Sources.Push(Source), World.Entry(Id))
	Receipt := World.Native.Capture("alpha")
	AssertTrue(World.Native.Apply(Receipt, Map("token", "new")) is Map)
	for Source in Sources
		AssertTrue(Source == World.Applied[1]["source"], "every read of the change uses the source the row was captured from")
}
Test("local server write contract: a change reads and writes one source", _LSWC_With.Bind(_LSKC_BoundEntry))

_LSKC_Unsaved(World) {
	World.Entries["alpha"] := _LSWC_Entry()
	Receipt := World.Native.Capture("alpha")
	for Index, Verdict in [0, false, "", Map(), Map("saved", false), Map("saved", "1"), Map("saved", 2), Map("saved", 1.0)] {
		World.ApplyVerdict := Verdict
		AssertEqual(false, World.Native.Apply(Receipt, Map("token", "new")), "unsaved answer " . Index)
		AssertEqual(true, World.Native.IsCurrent(Receipt), "an unsaved change retires nothing")
	}
	World.Arm("apply", 1, _LSWC_ThrowNow)
	AssertEqual("ValueError", Type(_LSWC_Refusal(ObjBindMethod(World.Native, "Apply", Receipt, Map("token", "new")))))
	AssertEqual(false, World.Native.Writing, "a failed writer gives its turn back")
	AssertFalse(World.Native.WriteClaim is Map)
	World.ApplyVerdict := Map("saved", true)
	AssertTrue(World.Native.Apply(Receipt, Map("token", "new")) is Map)
}
Test("local server write contract: only an exact acknowledgment is a saved change", _LSWC_With.Bind(_LSKC_Unsaved))





; =======================================
; =======================================
; ======= 4/ Publisher Permission =======
; =======================================
; =======================================

; Runs Script(World, Admission, Capability, Receipt) inside the publisher.
_LSKC_Publish(Model, Prepare, Script, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	if Prepare
		Prepare.Call(World)
	Receipt := World.Native.Capture("alpha")
	Ran := []
	World.Arm("apply", 1, _LSKC_RunScript.Bind(World, Script, Receipt, Ran))
	AssertEqual(false, World.Native.Apply(Receipt, Model == "" ? Map("token", "new") : Map("model", Model)))
	AssertEqual(1, Ran.Length, "the publisher ran")
}

_LSKC_RunScript(World, Script, Receipt, Ran) {
	World.ApplyVerdict := false
	Script.Call(World, World.Applied[1]["admission"], LLM_Menu_ApiPrivateCandidateReceipt(), Receipt)
	Ran.Push(1)
}

; The final claim, made inside the publisher's Critical region.
_LSKC_Claim(Admission, Capability) {
	Critical("On")
	try return Admission.Call("claim", Capability) ? true : false
	finally Critical("Off")
}

_LSKC_Phases(World, Admission, Capability, Receipt) {
	Other := LLM_Menu_ApiPrivateCandidateReceipt()
	AssertEqual(false, _LSKC_Claim(Admission, Capability), "nothing is claimed before the commit")
	Critical("On")
	Before := Admission.Call()
	Level := A_IsCritical
	Critical("Off")
	AssertEqual(true, Before)
	AssertTrue(Level > 0, "the publisher's Critical is given back")
	AssertEqual(false, Admission.Call("", Capability), "a first check carries no receipt")
	for Phase in ["other", 5, "Committed"]
		AssertEqual(false, Admission.Call(Phase, Capability), "an unknown phase is refused")
	for Receipt in [0, {}, LLM_Menu_ApiPrivateSourceReceipt()]
		AssertEqual(false, Admission.Call("committed", Receipt), "a commit names its candidate")
	AssertEqual(true, Admission.Call("committed", Capability))
	AssertEqual(false, Admission.Call("claim", Capability), "a claim needs the publisher's Critical region")
	AssertEqual(false, _LSKC_Claim(Admission, Other), "another candidate claims nothing")
	AssertEqual(false, _LSKC_Claim(Admission, 0))
	AssertEqual(false, _LSKC_Claim(Admission, {}))
	AssertEqual(true, _LSKC_Claim(Admission, Capability))
	; A failed new commit withdraws the older one.
	World.Native.ViewGeneration += 1
	AssertEqual(false, Admission.Call("committed", Other))
	World.Native.ViewGeneration -= 1
	AssertEqual(false, _LSKC_Claim(Admission, Capability), "the older commit is over")
	AssertEqual(false, _LSKC_Claim(Admission, Other), "and the refused one never began")
}
Test("local server write contract: the publisher claims only its own commit", _LSWC_With.Bind(_LSKC_Publish.Bind("", 0, _LSKC_Phases)))
Test("local server write contract: the publisher claims a model only with its own commit", _LSWC_With.Bind(_LSKC_Publish.Bind("m1", 0, _LSKC_Phases)))

; One change of the owner, and its undoing.
_LSKC_Alter(World, Receipt, Kind) {
	Native := World.Native, Held := Native.Views[ObjPtr(Receipt)]
	switch Kind {
		case "claim": Native.WriteClaim := Native.WriteClaim.Clone()
		case "no claim": Native.WriteClaim := 0
		case "writer": Native.Writing := false
		case "writer generation": Native.WriteGeneration += 1
		case "row source": Held["source"] := {Generation: 1}
		case "row target": Held["target"]["token"] := "x"
		case "row results": Held["cache"] := Held["cache"].Clone()
		case "typed": Native.Pending["alpha"] := Map("token", "late")
		case "typed gone": Native.Pending.Delete("alpha")
		case "typed copy": Native.Pending["alpha"] := Native.Pending["alpha"].Clone()
		case "typed more": Native.Pending["alpha"]["base_url"] := "http://127.0.0.1:1/v1"
		case "typed value": Native.Pending["alpha"]["token"] := "Typed"
		case "typed key": Native.Pending["alpha"] := (Native.Pending["alpha"].Delete("token"), Native.Pending["alpha"].Set("base_url", "typed"))
		case "results address": Native.Cache["targets"]["alpha"]["token"] := "x"
		case "absent", "status", "address", "longer", "reordered": _LSVC_AlterResult(World, Kind)
		default: World.Change(Kind)
	}
}

_LSKC_LostBeforeCommit(Kind, World, Admission, Capability, Receipt) {
	_LSKC_Alter(World, Receipt, Kind)
	AssertEqual(false, Admission.Call("committed", Capability) ? true : false, "the commit is refused")
}
_LSKC_LostBeforeClaim(Kind, World, Admission, Capability, Receipt) {
	AssertEqual(true, Admission.Call("committed", Capability) ? true : false)
	_LSKC_Alter(World, Receipt, Kind)
	AssertEqual(false, _LSKC_Claim(Admission, Capability), "the claim is refused")
}
_LSKC_LostBeforeWrite(Kind, World, Admission, Capability, Receipt) {
	_LSKC_Alter(World, Receipt, Kind)
	AssertEqual(false, Admission.Call() ? true : false, "the write is refused")
}

_LSKC_Typed(World) {
	World.Native.Pending["alpha"] := Map("token", "typed")
}

for Kind in ["claim", "no claim", "writer", "writer generation", "row source", "row target", "view", "configuration", "models", "closed",
	"intent", "generation", "typed"] {
	Test("local server write contract: a commit is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("", 0, _LSKC_LostBeforeCommit.Bind(Kind))))
	Test("local server write contract: a claim is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("", 0, _LSKC_LostBeforeClaim.Bind(Kind))))
}
for Kind in ["typed gone", "typed copy", "typed more", "typed value", "typed key"]
	Test("local server write contract: a commit is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("", _LSKC_Typed, _LSKC_LostBeforeCommit.Bind(Kind))))
for Kind in ["typed gone", "typed copy"]
	Test("local server write contract: a claim is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("", _LSKC_Typed, _LSKC_LostBeforeClaim.Bind(Kind))))
for Kind in ["cache", "no_cache", "row results", "results address", "absent", "status", "address", "longer", "reordered"]
	Test("local server write contract: a model commit is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("m1", 0, _LSKC_LostBeforeCommit.Bind(Kind))))
for Kind in ["cache", "no_cache", "row results"]
	Test("local server write contract: a model claim is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("m1", 0, _LSKC_LostBeforeClaim.Bind(Kind))))
for Kind in ["source", "view", "typed", "refused"]
	Test("local server write contract: a write is refused after a " . Kind . " change", _LSWC_With.Bind(_LSKC_Publish.Bind("", 0, _LSKC_LostBeforeWrite.Bind(Kind))))
Test("local server write contract: a model write is refused after a cache change", _LSWC_With.Bind(_LSKC_Publish.Bind("m1", 0, _LSKC_LostBeforeWrite.Bind("cache"))))

; A key change does not depend on the accepted results.
_LSKC_ResultsAside(World, Admission, Capability, Receipt) {
	World.Change("no_cache")
	AssertEqual(true, Admission.Call("committed", Capability))
	AssertEqual(true, _LSKC_Claim(Admission, Capability))
}
Test("local server write contract: a key change outlives the accepted results", _LSWC_With.Bind(_LSKC_Publish.Bind("", 0, _LSKC_ResultsAside)))

; After the file is durable the older source is gone: it must not be asked again.
_LSKC_DurableSource(World, Admission, Capability, Receipt) {
	World.Change("source"), World.Change("refused")
	World.Calls := Map()
	AssertEqual(true, Admission.Call("committed", Capability))
	AssertEqual(true, _LSKC_Claim(Admission, Capability))
	AssertEqual(0, World.Calls.Count, "no native port is read after the commit")
}
Test("local server write contract: a commit does not ask the replaced source", _LSWC_With.Bind(_LSKC_Publish.Bind("m2", 0, _LSKC_DurableSource)))
