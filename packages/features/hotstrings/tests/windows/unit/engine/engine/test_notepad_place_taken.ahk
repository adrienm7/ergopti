; tests/unit/hotstrings/engine/engine/test_notepad_place_taken.ahk

; ==============================================================================
; MODULE: Notepad's Place Taken In One Step
; DESCRIPTION:
; Whether another output is under way is asked, and the place taken, with no other
; thread in between: two expansions can never both find it free.
; ==============================================================================

#Requires AutoHotkey v2.0

_NPT_OneStep() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		Asked := [], Owner := _HNO_Owner(Desk)
		Free(*) => (Asked.Push(A_IsCritical ? "held" : "free"), false)
		Before := Critical("Off")
		try {
			Begun := _HUI_With([[HSE_TerminalTransactionPending, Free]],
				() => _HSE_BeginOwnedNotepadTransaction(Owner, (*) => 0))
			After := A_IsCritical
		} finally Critical(Before)
		AssertTrue(Begun == Owner, "the place was free")
		AssertExact("held", _HUI_Join(Asked), "no other thread runs between the question and the claim")
		AssertExact(0, After, "and the threads run again afterwards")
		_HSE_CompleteNotepadOwner(Owner, false)
	}
}
Test("notepad output: the place is asked and taken in one step (notepad-place-taken)", _NPT_OneStep)

_NPT_RefusedInOneStep() {
	Desk := _HTO_Desk()
	_HNO_With(Desk, Body)
	Body() {
		Noted := [], Owner := _HNO_Owner(Desk), Desk.Hold := false
		Put(This, Value, Name) {
			if Name == "Pending" || Name == "CompletionClaimed"
				Noted.Push(Name . (A_IsCritical ? " held" : " free"))
			This.Set(Name, Value)
		}
		Owner.DefineProp("__Item", { Get: (This, Name) => This.Get(Name), Set: Put })
		Before := Critical("Off")
		try {
			Begun := _HSE_BeginOwnedNotepadTransaction(Owner, (*) => 0)
			After := A_IsCritical
		} finally Critical(Before)
		AssertExact(0, Begun, "the keys typed meanwhile cannot be held")
		AssertExact("Pending held|CompletionClaimed held", _HUI_Join(Noted), "no other thread sees an output half given up")
		AssertExact(0, After, "and the threads run again afterwards")
	}
}
Test("notepad output: an output refused its keys is given up in one step (notepad-place-taken)", _NPT_RefusedInOneStep)
