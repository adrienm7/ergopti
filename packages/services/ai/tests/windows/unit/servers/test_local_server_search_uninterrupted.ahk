; packages/services/ai/tests/windows/unit/servers/test_local_server_search_uninterrupted.ahk

; ==============================================================================
; MODULE: Local Server Search Uninterrupted Steps Tests
; DESCRIPTION:
; Watches the owner of a search at the two moments nothing may slip in: the last
; look before a request leaves, and the recording of the results it brought.
;
; ROOT CAUSE ENCODED:
; A click between the look and the request asks a server the user just withdrew;
; one between two parts of the results keeps answers of another configuration.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces a property by one that records, at each reading and each writing,
; whether a timer or a click could interrupt.
_LSSU_Watch(Owner, Name) {
	Seen := {Read: [], Written: []}, Held := Owner.%Name%
	Owner.DefineProp(Name, {
		Get: (*) => (Seen.Read.Push(A_IsCritical), Held),
		Set: (Self, Value) => (Seen.Written.Push(A_IsCritical), Held := Value)
	})
	return Seen
}

_LSSU_Departure(World) {
	Seen := _LSSU_Watch(World.Native, "Closed"), Levels := []
	World.Arm("probe", 1, () => Levels.Push(Seen.Read[Seen.Read.Length]))
	World.Sweep()
	AssertEqual(1, Levels.Length, "a request left")
	Assert(Levels[1] > 0, "nothing interrupts the last look at the owner before it")
}
Test("local server search: the last look before a request cannot be interrupted", _LSWC_With.Bind(_LSSU_Departure))

_LSSU_Results(World) {
	Seen := _LSSU_Watch(World.Native, "Cache")
	World.Sweep()
	AssertEqual(1, World.Published.Length, "the search published its results")
	Assert(Seen.Written.Length >= 1, "which the owner keeps")
	Assert(Seen.Written[Seen.Written.Length] > 0, "in a step nothing interrupts")
}
Test("local server search: its results are kept in one uninterrupted step", _LSWC_With.Bind(_LSSU_Results))
