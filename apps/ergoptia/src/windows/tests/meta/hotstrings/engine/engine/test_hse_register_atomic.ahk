; tests/meta/hotstrings/engine/engine/test_hse_register_atomic.ahk

; ==============================================================================
; MODULE: HSE Register Atomic Meta Test
; DESCRIPTION:
; Static source guard for the hse-register-torn-read-vs-onchar finding.
;
; HSE_Register() must wrap the multiple index mutations in a Critical section
; so that the OnChar reader thread (which runs HSE_FindMatchAtEnd) always sees
; a consistent state. Without this, a star trigger could be partially
; registered (e.g. in the bucket but not the by-trigger map), causing it
; to be invisible to matches until the next registration completes.
;
; The fix adds a Critical("On") / restore block around the live-index updates.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Atomicity assertion ====================
; ===================================================
; ===================================================

_HRA_RegisterIsAtomic() {
	Body := _DriverFuncBody("HSE_Register")
	Assert(Body != "", "HSE_Register must exist in hotstring_engine_main.ahk")
	
	; Critical("On") comes before the one call that makes the spec live, and is
	; released after it.
	CritPos := InStr(Body, 'Critical("On")')
	PushPos := InStr(Body, "_HSE_PutInIndexes(Spec)")
	Assert(InStr(Body, "Critical(_HsCrit)", true, PushPos) > PushPos, "Critical must be held until the spec is in every index")
	
	Assert(CritPos > 0, "HSE_Register must use Critical to ensure atomic index updates")
	Assert(PushPos > 0 && CritPos < PushPos, "Critical must be enabled BEFORE the first index mutation in HSE_Register")
	
	; That call owns every index, the star specs included: none is written outside it.
	Held := []
	_HTT_With(() => _HUI_With([[_HSE_PutInIndexes, (Spec) => Held.Push(A_IsCritical)]], () => (HSE_Register("*", "ab", 0), Held.Push(HSE_Size() + HSE_StarSpecs.Length))))
	Assert(Held.Length == 2 && Held[1] && Held[2] == 0, "Critical must cover the star-spec index updates in HSE_Register")
}
Test("hotstring_engine: HSE_Register uses Critical for atomic index updates (hse-register-torn-read-vs-onchar)", _HRA_RegisterIsAtomic)
