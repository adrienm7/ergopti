; apps/ergoptia/src/windows/tests/fixtures/framework_residue_fixture.ahk

; ==============================================================================
; MODULE: Framework Residue Fixture
; DESCRIPTION: Run the real test runner over tests that take a process-wide
; owner: one gives it back, one keeps it, one fails while it holds another.
; ==============================================================================

#Requires AutoHotkey v2.0
#Warn All, StdOut
#Warn VarUnset, Off
#Include ../test_framework.ahk

global _FRF_Held := Map("held before every test", true)

_FRF_Take(Name) {
	global _FRF_Held
	_FRF_Held[Name] := true
	AssertTrue(_FRF_Held.Has(Name), "the fixture holds " . Name)
}

_FRF_GivesBack() {
	global _FRF_Held
	_FRF_Take("first owner")
	_FRF_Held.Delete("first owner")
}

_FRF_TakesNothing() {
	global _FRF_Held
	AssertFalse(_FRF_Held.Has("first owner"), "what the first case gave back stays given back")
}

_FRF_FailsHolding() {
	_FRF_Take("third owner")
	throw Error("intentional residue fixture failure`nsaid on a second line")
}

Test("residue fixture gives back", _FRF_GivesBack)
Test("residue fixture keeps", _FRF_Take.Bind("second owner"))
Test("residue fixture fails holding", _FRF_FailsHolding)
Test("residue fixture innocent", _FRF_TakesNothing)
TEST_RESIDUE_PROBE := () => _FRF_Held.Clone()
RunTests()
