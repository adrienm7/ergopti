; tests/unit/shortcuts/engine/take_note/test_pause_during_lookup.ahk

; ==============================================================================
; MODULE: Take-Note Pause During The Window Lookup Tests
; DESCRIPTION:
; Looking for the window of a note lets other work run. A pause that comes then
; must stop the note before its window is brought to the front or typed into.
; ==============================================================================

#Requires AutoHotkey v2.0

class _TNPL_Ops extends _TakeNoteFakeOps {
	static PauseAt := 0
	static Lookups := 0

	; The window is found by the very lookup the pause comes in.
	static FindWindow(FileName, Admits := 0) {
		_TakeNoteFakeOps.calls.Push("find-window")
		if ++_TNPL_Ops.Lookups == _TNPL_Ops.PauseAt
			_TakeNoteFakeOps.suspended := true
		return 4242
	}
}

_TNPL_Case(PauseAt) {
	global _TakeNotePending
	_TNAJ_Reset()
	_TNPL_Ops.PauseAt := PauseAt, _TNPL_Ops.Lookups := 0, _TakeNoteFakeOps.window_exists := true
	try {
		JobId := TakeNoteRequest(false, "C:\Notes", true, _TNPL_Ops)
		_TakeNoteFakeOps.RunNext()
		AssertEqual(PauseAt || 2, _TNPL_Ops.Lookups, "the pause comes in the intended lookup")
		Activated := 0
		for Name in _TakeNoteFakeOps.calls
			Activated += Name == "activate"
		AssertEqual(PauseAt ? 0 : 1, Activated, "only a note that is not paused comes to the front")
		AssertFalse(_TakeNotePending.Has(JobId), "the note is over")
		AssertEqual(PauseAt ? 0 : 1, _TakeNoteFakeOps.maximize_count)
	} finally _TNAJ_Reset()
}
Test("take note: the lookup of a note that is not paused brings its window up (takenote-pause-in-lookup)",
	_TNPL_Case.Bind(0))
Test("take note: a pause during the first lookup stops the note (takenote-pause-in-lookup)",
	_TNPL_Case.Bind(1))
Test("take note: a pause during the last lookup stops the note (takenote-pause-in-lookup)",
	_TNPL_Case.Bind(2))
