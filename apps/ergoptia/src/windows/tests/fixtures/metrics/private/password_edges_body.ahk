; tests/fixtures/metrics/private/password_edges_body.ahk

; ==============================================================================
; MODULE: Password Callback Child
; DESCRIPTION:
; What freeing the focus callback answers when the system refuses it: exactly no,
; and one warning.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include password_doubles.ahk

CallbackFree(Pointer) => Called("free", Pointer)

Case_Free() {
	Same(true, KL_FreePasswordFocusCallback(500))
	Child.answers["free"] := Refuse
	Same(false, KL_FreePasswordFocusCallback(500))
	Same("free 500, free 500 warn Keystats Password focus callback teardown failed: it broke.", Calls() . " " . Logs())
	Same(true, KL_FreePasswordFocusCallback(0), "nothing to free is freed")
}

Child_RunCases(Reset, Case_Free)
