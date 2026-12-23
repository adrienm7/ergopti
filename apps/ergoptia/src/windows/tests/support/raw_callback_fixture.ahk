; tests/support/raw_callback_fixture.ahk

; ==============================================================================
; MODULE: Raw Callback Fixture
; DESCRIPTION:
; A raw-callback hotstring of the engine's contract, for the suites that drive its
; preparation, its refusal and its commit: it turns "..." into "…" after a letter
; and declines anywhere else, reading the character before its trigger from the
; last-sent ring. The driver shipped this rule as a callback until 2026-12-22;
; the French catalogue now holds it as data on the three systems, and the driver
; keeps one raw callback, the ê dead key.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param EndChar {String} The end character, unused.
; @param PrepareOnly {Boolean} True returns the plan without sending.
; @returns {Object} { Ok, Bs, Ins }, and Prepared for a plan.
_RCF_DotsAfterALetter(EndChar := "", PrepareOnly := false) {
	if (GetLastSentCharacterAt(-4) ~= "^[A-Za-z]$") {
		if PrepareOnly
			return { Prepared: true, Ok: true, Bs: 3, Ins: "…" }
		if SendNewResult("{BackSpace 3}…", False, True, True)
			return { Ok: true, Bs: 3, Ins: "…" }
		return { Ok: false, Bs: 0, Ins: "" }
	}
	return { Prepared: PrepareOnly, Ok: false, Bs: 0, Ins: "" }
}
