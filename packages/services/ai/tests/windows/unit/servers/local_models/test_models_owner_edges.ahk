; tests/unit/ai/servers/local_models/test_models_owner_edges.ahk

; ==============================================================================
; MODULE: Local Models Owner Edges (Windows)
; DESCRIPTION:
; What the owner of a local server's model request keeps once the request is
; cancelled, answered or released, and which request it may still touch. The
; fixtures are those of test_local_server_models_contract.ahk.
;
; ROOT CAUSE ENCODED:
; A record that keeps its observer after its end holds the closed panel it
; belonged to, and a cancel sent twice stops the request that took its place.
; ==============================================================================

#Requires AutoHotkey v2.0

; An answer leaves nothing of its request behind.
_LMOE_Released() {
	_LSMC_With(_Body)
	_Body(World) {
		AssertTrue(World.Probe(), "a request in flight")
		Record := World.Owner.Records["alpha"]
		World.Requests[1].Answer(200, '{"data":[]}')
		World.Armed.Call()
		AssertEqual(1, World.Results.Length, "the observer hears its answer")
		AssertEqual("0 0 0", Record["settle"] . " " . Record["timer"] . " " . Record["request"], "the record holds nobody any more")
		_LSMC_AssertFree(World)
	}
}
Test("local models edge: an answered request holds no observer", _LMOE_Released)

; A cancel that cannot settle keeps the slot, and is tried again.
_LMOE_CancelWaits() {
	_LSMC_With(_Body)
	_Body(World) {
		World.Probe()
		Record := World.Owner.Records["alpha"], Http := World.Requests[1]
		Http.AbortSettles := false
		World.Armed := 0
		AssertEqual(false, World.Owner.Cancel("alpha"), "a request still running is not settled")
		AssertEqual(0, Record["settle"], "but its observer is let go")
		AssertTrue(IsObject(World.Armed), "and it is looked at again")
		Http.Completed := true
		Http.CleanupPending := true, Http.CleanupWorks := false
		AssertEqual(false, World.Owner.Cancel("alpha"), "nor is one whose files stay")
		AssertTrue(World.Owner.HasPending("alpha"))
		Http.CleanupWorks := true
		AssertEqual(true, World.Owner.Cancel("alpha"))
		_LSMC_AssertFree(World)
	}
}
Test("local models edge: a cancel that cannot settle is tried again", _LMOE_CancelWaits)

; A record that left its slot is nobody's to cancel.
_LMOE_Stranger() {
	_LSMC_With(_Body)
	_Body(World) {
		World.Probe()
		Record := World.Owner.Records.Delete("alpha")
		AssertEqual(false, World.Owner._CancelRecord(Record))
		AssertEqual(false, Record["cancelled"], "left as it is")
		AssertFalse(InStr(World.Requests[1].Log, "abort"), "and its request with it")
		World.Owner.Records["alpha"] := Record
		World.Owner.Cancel("alpha")
	}
}
Test("local models edge: a record that left its slot is not cancelled", _LMOE_Stranger)

; A slot, and nothing else: tells whether it was freed while no thread could interrupt.
class _LMOE_Slots extends Map {
	Freed := []
	Delete(Key) {
		this.Freed.Push(A_IsCritical ? "guarded" : "open")
		return super.Delete(Key)
	}
}

_LMOE_Guards() {
	_LSMC_With(_Body)
	_Body(World) {
		World.Owner.Records := _LMOE_Slots()
		World.Probe()
		Critical("On")
		try Settled := World.Owner.RetryPending()
		finally Critical("Off")
		AssertEqual(false, Settled, "a request in flight is still owed")
		World.Requests[1].Answer(200, '{"data":[]}')
		World.Armed.Call()
		AssertEqual("guarded", _LMCT_Joined(World.Owner.Records.Freed), "the slot is freed in one piece")
	}
}
Test("local models edge: requests are asked outside Critical, slots freed inside", _LMOE_Guards)

_LMOE_RetryLevel() {
	_LSMC_With(_Body)
	_Body(World) {
		World.Probe()
		Levels := []
		World.Owner.DefineProp("_Poll", {Call: (*) => Levels.Push(A_IsCritical)})
		Critical("On")
		try World.Owner.RetryPending()
		finally Critical("Off")
		AssertEqual(1, Levels.Length)
		AssertEqual(0, Levels[1], "the walk over the owed requests lets the keyboard through")
	}
}
Test("local models edge: a retry walks its requests outside the caller's Critical", _LMOE_RetryLevel)

_LMOE_Native() {
	World := _LSMC_World()
	AssertTrue(World.Owner._NativeRequest() is CurlAsyncRequest, "without a port, the driver's own request")
}
Test("local models edge: the driver's own request is the default", _LMOE_Native)
