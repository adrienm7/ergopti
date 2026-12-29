; packages/services/ai/tests/windows/unit/servers/test_local_server_discovery_uninterrupted.ahk

; ==============================================================================
; MODULE: Local Server Discovery Uninterrupted Steps Tests
; DESCRIPTION:
; Watches the date of the last sweep while the controller writes and compares it:
; a timer or a menu click must not slip in between, or the results of a withdrawn
; search would be shown, or their age measured against a date just erased.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces the controller's date by one that records, at each reading and at each
; writing, whether a timer could interrupt.
; @returns {Map} "read" and "written": Arrays of A_IsCritical values.
_LSDU_Watch(Controller) {
	Seen := Map("read", [], "written", [])
	Date := Controller.CheckedAt
	Controller.DefineProp("CheckedAt", {
		Get: (*) => (Seen["read"].Push(A_IsCritical), Date),
		Set: (Owner, Value) => (Seen["written"].Push(A_IsCritical), Date := Value)
	})
	return Seen
}

_LSDU_Publication() {
	Fixture := _LSDB_Fixture(["a"])
	Seen := _LSDU_Watch(Fixture.Controller)
	AssertEqual(1, Fixture.Changed(Map("a", _LSDB_Up())), "the sweep publishes a new answer")
	AssertEqual(1, Seen["written"].Length, "one publication dates the results once")
	Assert(Seen["written"][1] > 0, "nothing interrupts the results and their date")
	AssertEqual("up", Fixture.Controller.Result("a")["status"])
}
Test("local discovery: results and their date are published in one uninterrupted step", _LSDU_Publication)

_LSDU_Age() {
	Fixture := _LSDB_Fixture(["a"])
	Fixture.Changed(Map("a", _LSDB_Up()))
	Seen := _LSDU_Watch(Fixture.Controller)
	for Row_ in [[109, false], [110, true]] {
		Fixture.Now := Row_[1]
		AssertEqual(Row_[2], Fixture.Controller.IsStale(), "at " . Row_[1])
	}
	AssertEqual(2, Seen["read"].Length, "each question reads the date once")
	for Critical_ in Seen["read"]
		Assert(Critical_ > 0, "nothing interrupts the comparison with the date")
}
Test("local discovery: the age of the results is compared in one uninterrupted step", _LSDU_Age)
