; tests/meta/keyboard/altgr/test_callbacks_serialized.ahk

; ==============================================================================
; MODULE: Regression — every AltGr callback emits under the same serialization
;         contract (altgr-callbacks-serialized)
; DESCRIPTION:
; Every remapped key re-sends its character through SendNewResult, a SendEvent
; at the hotkey's level 2 because it stands in for the key the user struck (the
; prefix watcher must see it), which makes the emit NON-atomic and
; interruptible. Two fast keys can therefore start overlapping remap
; threads whose injections interleave in the single OS input queue and come out
; reordered — "comme" typed, "cmooe" produced. Critical("On") around each emit
; is what prevents it.
;
; ROOT CAUSE ENCODED: AltGrShiftDispatch applies that Critical to every base-row
; AltGr callback, but the two roll handlers are registered STRAIGHT onto
; Hotkey() by _RegisterRollsAltGrHotkeys and never pass through the dispatcher.
; So the very same callbacks — WrapTextIfSelected, SendNewResult — ran
; serialized when reached from a base row and bare when reached from a roll. One
; function, two concurrency contracts, decided by which key the user pressed.
;
; This is the only confirmed race in the driver: everywhere else the
; single-threaded argument holds, and here it does not, because AHK's
; A_MaxThreads permits the overlap and #MaxThreadsPerHotkey only blocks re-entry
; of the SAME key.
;
; The guard is written over the registration table rather than over the two
; handlers that were found, so a third directly-registered AltGr hotkey cannot
; inherit the bare contract by default.
;
; SCOPE: the registration scan only. What the dispatcher, both roll handlers and
; their emit do is run by the layout tests.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================================
; ==================================================================
; ======= 1/ Every directly-registered AltGr hotkey ================
; ==================================================================
; ==================================================================

; Callback names bound by _RegisterRollsAltGrHotkeys — the registrations that
; bypass AltGrShiftDispatch entirely. Read from source so a third one added
; later is covered without touching this test.
_ACS_DirectlyRegisteredCallbacks() {
	Body := _DriverFuncBody("_RegisterRollsAltGrHotkeys")
	Names := []
	if (Body == "")
		return Names
	Pos := 1
	while (F := RegExMatch(Body, 'Hotkey\(\s*"[^"]*"\s*,\s*([A-Za-z_]\w*)', &M, Pos)) {
		Pos := F + M.Len
		Names.Push(M[1])
	}
	return Names
}

_ACS_DirectRegistrationsSerializeToo() {
	Names := _ACS_DirectlyRegisteredCallbacks()
	; Non-vacuity floor: the chevron/equal and hashtag/quote rolls are both
	; registered here. A scan that matched nothing would pass silently.
	Assert(Names.Length >= 2,
		"the scan must reach the directly-registered AltGr hotkeys (found only " . Names.Length . ") — a scan that matches nothing cannot fail")

	for Name in Names {
		Body := _DriverFuncBody(Name)
		Assert(Body != "", Name . "() must exist in the driver source")
		Assert(InStr(Body, 'Critical("On")') > 0,
			Name . " is registered directly with Hotkey() and so never passes through AltGrShiftDispatch, which is where every other AltGr callback gets its Critical. Without its own, the emit primitives it shares with the base rows run serialized on one registration and bare on this one, and the bare SendEvent can interleave with a neighbouring remapped key and reorder the output")
		Assert(InStr(Body, "finally") > 0,
			Name . " must restore the previous Critical state in a finally, matching the dispatcher — an early return or a throw would otherwise leave the message pump uninterruptible")
	}
}

Test("meta altgr-callbacks-serialized: directly-registered AltGr hotkeys serialize too",
	_ACS_DirectRegistrationsSerializeToo)
