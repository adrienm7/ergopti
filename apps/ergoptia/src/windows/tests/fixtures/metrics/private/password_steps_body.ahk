; tests/fixtures/metrics/private/password_steps_body.ahk

; ==============================================================================
; MODULE: Password Field Steps Child
; DESCRIPTION:
; Who owns what follows the focused field while it is taken down: no other thread may
; come between the look at a handle and its release.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include password_doubles.ahk

DllCall(Name, Args*) => Name == "UnhookWinEvent" ? 1 : 0
CallbackFree(Pointer) => Called("free", Pointer)

Case_Owner() {
	for Prop in ["focus_hook", "focus_callback"] {
		KLPasswordCache.focus_tracking_active := true, KLPasswordCache.focus_hook := 600, KLPasswordCache.focus_callback := 500
		Same(true, InOneStep(KLPasswordCache, Prop, KL_PasswordFocusTrackingStop), Prop)
		Same(0, KLPasswordCache.%Prop%)
	}
	Same("free 500, free 500", Calls())
}

; The harness's own timer goes through the double above
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
Child_RunCases(Reset, Case_Owner)
