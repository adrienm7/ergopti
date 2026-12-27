; tests/unit/shortcuts/engine/take_note/test_takenote_final_guards.ahk

; ==============================================================================
; MODULE: TakeNote Final Guard Tests
; DESCRIPTION:
; The note job asks twice whether it may still act right before it maximizes the
; window and right before it types. A suspension that only the second of those
; questions reports must still stop the effect. The OS boundary is the journaled
; fake of the admission tests.
; ==============================================================================

#Requires AutoHotkey v2.0+

_TNFG_Test(Name, Body) {
	Test("take note job: " . Name . " (takenote-final-guards)", _TNW_Isolated.Bind(Body))
}

; A fake that reports a suspension from the second question asked after a chosen
; port call: the first one still answers that the job may go on.
class _TNFG_Ops extends _TNW_Ops {
	__New(After, Ready) {
		super.__New(Map("FindWindow", [0, 4242]))
		this.After := After
		this.Ready := Ready
		this.Asked := -1
		this.Hook := (Self, Index, Name) => this._Arm(Name)
	}
	_Arm(Name) {
		if Name == this.After && this.Asked < 0 && this.Ready.Call(this)
			this.Asked := 0
	}
	IsSuspended() {
		this._Port("IsSuspended", false)
		return this.Asked >= 0 && ++this.Asked >= 2
	}
	Called(Name) {
		for Seen in this.Journal
			if Seen == Name
				return true
		return false
	}
}

_TNFG_Poll(Ops) {
	global _TakeNotePending, _TakeNoteDocumentWindows
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	_TakeNotePoll(Id)
	AssertTrue(Ops.Asked >= 2, "SETUP: the suspension was reported")
	AssertFalse(_TakeNotePending.Has(Id), "a suspended job is dropped")
	AssertEqual(0, _TakeNoteDocumentWindows.Count, "and binds no window")
	AssertFalse(Ops.Called("SendFinal"), "and types nothing")
	AssertEqual(0, Ops.Errors.Length, "a suspension is no failure")
}

_TNFG_BeforeMaximize() {
	Ops := _TNFG_Ops("IsExactWindow", (*) => true)
	_TNFG_Poll(Ops)
	AssertFalse(Ops.Called("Maximize"), "the window is left as it was")
}
_TNFG_Test("a suspension reported just before the maximize stops it", _TNFG_BeforeMaximize)

_TNFG_BeforeInput() {
	Ops := _TNFG_Ops("SelectedTab", (Self) => Self.Called("Maximize"))
	_TNFG_Poll(Ops)
	AssertTrue(Ops.Called("Maximize"), "SETUP: the job had already maximized")
}
_TNFG_Test("a suspension reported just before the input stops it", _TNFG_BeforeInput)
