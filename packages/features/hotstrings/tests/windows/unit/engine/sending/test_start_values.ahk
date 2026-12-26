; tests/unit/hotstrings/engine/sending/test_start_values.ahk

; ==============================================================================
; MODULE: Sending Before The First Key
; DESCRIPTION:
; What the senders hold when the driver starts: no character sent, and the two
; delays that never change. Noted as this file loads, before any test runs.
; ==============================================================================

#Requires AutoHotkey v2.0

global _HSV_Seen := Map("ring", _LSC_RING.Clone(), "poll", SELECTION_CAPTURE_POLL_MS, "backoff", _HSE_INLINE_BACKOFF_MS)





; ========================
; ========================
; ======= 1/ Start =======
; ========================
; ========================

_HSV_Start() {
	global _HSV_Seen, _LSC_CURSOR
	AssertExact("||||", _HUI_Join(_HSV_Seen["ring"]), "no character is remembered")
	AssertEqual(15, _HSV_Seen["poll"], "a copy is looked for every 15 ms")
	AssertEqual(30000, _HSV_Seen["backoff"], "a slow browser is left alone for half a minute")
	try {
		_LSCResetFrom(["a", "b"])
		AssertExact("ab", GetLastSentCharacterAt(-2) . GetLastSentCharacterAt(-1))
		_LSCResetFrom([])
		AssertExact("||||", _HUI_Join(_LSC_RING), "a reset forgets the characters themselves")
		AssertEqual(0, _LSC_CURSOR)
	} finally _LSCResetFrom([])
}
Test("sending start: nothing was sent, and a reset forgets all of it (sending-start)", _HSV_Start)
