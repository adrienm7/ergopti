; tests/fixtures/metrics/private/password_tracking_body.ahk

; ==============================================================================
; MODULE: Password Focus Tracking Child
; DESCRIPTION:
; The system event that ends a verdict when the focus moves: taken whole, given
; back whole, and kept while the system may still call it. The native calls are
; recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include password_doubles.ahk

; The native doubles below also take the harness's own timer away
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))

DllCall(Name, Args*) => Called(Name, Args*)
CallbackCreate(Callback, Options := "", Count := 0) => Called("callback", Callback, Options, Count)
CallbackFree(Pointer) => Called("free", Pointer)

; What is held: "active hook callback, focus epoch".
Held() {
	C := KLPasswordCache
	return C.focus_tracking_active . " " . C.focus_hook . " " . C.focus_callback . ", " . C.focus_generation . " " . C.generation
}

Hold(Active, Hook, Callback) {
	KLPasswordCache.focus_tracking_active := Active, KLPasswordCache.focus_hook := Hook, KLPasswordCache.focus_callback := Callback
}

Case_Start() {
	Child.answers["callback"] := 500, Child.answers["SetWinEventHook"] := 600, KLPasswordCache.current_element_id := "name"
	Same(true, KL_PasswordFocusTrackingStart())
	Same("callback KL_PasswordFocusEventCallback F 7, "
		. "SetWinEventHook UInt 32773 UInt 32773 Ptr 0 Ptr 500 UInt 0 UInt 0 UInt 0 Ptr", Calls())
	Same("1 600 500, 8 10 ", Held() . " " . KLPasswordCache.current_element_id)
	Same(true, KL_PasswordFocusTrackingStart())
	Same("", Calls() . Logs())
	Reset()
	KeepsCritical(() => (KL_PasswordFocusTrackingStart(), Hold(false, 0, 0)))
	Hold(false, 0, 0)
	Same(true, InOneStep(KLPasswordCache, "current_element_id", KL_PasswordFocusTrackingStart))
}

Case_StartDebt() {
	for Row in [[600, 0], [0, 500]] {
		Hold(false, Row*)
		Same(false, KL_PasswordFocusTrackingStart())
		Same("error Keystats Password focus tracking cannot restart while teardown ownership is retained.", Logs() . Calls())
	}
}

Case_StartRefused() {
	Child.answers["callback"] := Refuse
	Same(false, KL_PasswordFocusTrackingStart())
	Same("error Keystats Password focus tracking callback creation failed: it broke. 0 0 0, 7 10", Logs() . " " . Held())
	Child.answers["callback"] := 500
	Refused := Map(0, "error Keystats Password focus tracking hook failed; ordinary UIA verdicts will remain fail-closed.",
		Refuse, "error Keystats Password focus tracking hook creation failed: it broke.")
	for Answer, Line in Refused {
		Calls()
		Child.answers["SetWinEventHook"] := Answer, Child.answers["free"] := 1
		Same(false, KL_PasswordFocusTrackingStart())
		Same("0 0 0, 7 10 " . Line, Held() . " " . Logs())
		Same("free 500", SubStr(Calls(), -8))
		Child.answers["free"] := Refuse
		Same(false, KL_PasswordFocusTrackingStart())
		Same("0 0 500, 7 10 warn Keystats Password focus callback teardown failed: it broke., " . Line, Held() . " " . Logs(),
			"a callback that is not freed is still owned")
		Hold(false, 0, 0)
	}
}

Case_Stop() {
	Same(true, KL_PasswordFocusTrackingStop())
	Same("0 0 0, 7 10", Held() . Calls())
	KLPasswordCache.current_element_id := "name"
	Hold(true, 600, 500)
	Same(true, KL_PasswordFocusTrackingStop())
	Same("UnhookWinEvent Ptr 600, free 500 0 0 0, 8 11 ", Calls() . " " . Held() . " " . KLPasswordCache.current_element_id)
	for Row in [[true, 0, 0, ""], [false, 600, 0, "UnhookWinEvent Ptr 600"], [false, 0, 500, "free 500"]] {
		Reset()
		Hold(Row[1], Row[2], Row[3])
		Same(true, KL_PasswordFocusTrackingStop())
		Same(Row[4] . " 0 0 0, 8 11", Calls() . " " . Held())
	}
	Same("", Logs())
	KeepsCritical(() => (Hold(true, 600, 500), KL_PasswordFocusTrackingStop()))
	for Prop in ["current_element_id", "generation"] {
		Hold(true, 600, 500)
		Same(true, InOneStep(KLPasswordCache, Prop, KL_PasswordFocusTrackingStop), Prop)
	}
}

Case_StopRefused() {
	Hold(true, 600, 500)
	Child.answers["UnhookWinEvent"] := 0
	Same(false, KL_PasswordFocusTrackingStop())
	Same("0 600 500, 8 11 UnhookWinEvent Ptr 600 warn Keystats Password focus tracking hook teardown failed.",
		Held() . " " . Calls() . " " . Logs(), "the system may still call it")
	Child.answers["UnhookWinEvent"] := Refuse
	Same(false, KL_PasswordFocusTrackingStop())
	Same("0 600 500, 9 12 warn Keystats Password focus tracking hook teardown failed: it broke.", Held() . " " . Logs())
	Child.answers["UnhookWinEvent"] := 1, Child.answers["free"] := Refuse
	Same(false, KL_PasswordFocusTrackingStop())
	Same("0 0 500, 10 13 warn Keystats Password focus callback teardown failed: it broke.", Held() . " " . Logs())
	Calls()
	Child.answers["free"] := 1
	Same(true, KL_PasswordFocusTrackingStop())
	Same("0 0 0, 11 14 free 500", Held() . " " . Calls())
}

; What another thread took meanwhile is not forgotten.
Case_StopMeanwhile() {
	Hold(true, 600, 500)
	Child.answers["UnhookWinEvent"] := (*) => (KLPasswordCache.focus_hook := 601, 1)
	Child.answers["free"] := (*) => KLPasswordCache.focus_callback := 501
	Same(true, KL_PasswordFocusTrackingStop())
	Same("0 601 501, 8 11", Held())
}

Case_Callback() {
	Same(true, KL_FreePasswordFocusCallback(0))
	KL_RetainPasswordFocusCallback(0)
	Same("0 0 0, 7 10", Calls() . Held())
	Same(true, KL_FreePasswordFocusCallback(500))
	Same("free 500", Calls())
	KL_RetainPasswordFocusCallback(500)
	Same("0 0 500, 7 10", Held())
	KL_RetainPasswordFocusCallback(0)
	Same("0 0 500, 7 10", Held(), "none to keep forgets none")
	KeepsCritical(() => KL_RetainPasswordFocusCallback(500))
	Same(true, InOneStep(KLPasswordCache, "focus_callback", () => KL_RetainPasswordFocusCallback(500)))
}

Child_RunCases(Reset, Case_Start, Case_StartDebt, Case_StartRefused, Case_Stop, Case_StopRefused, Case_StopMeanwhile, Case_Callback)
