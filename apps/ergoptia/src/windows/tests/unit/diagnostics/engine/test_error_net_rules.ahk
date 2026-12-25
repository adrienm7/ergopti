; tests/unit/diagnostics/engine/test_error_net_rules.ahk

; ==============================================================================
; MODULE: Error Net Rules Tests (Windows)
; DESCRIPTION:
; The fatal input cleanup's seams, the one benign error, what a thrown value is
; described as and the machine facts of the cheap snapshot.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Cleanup =======
; ==========================
; ==========================

_ENRU_Record(Calls, Name, *) {
	Calls.Push(Name)
	return true
}

_ENRU_CleanupSeams() {
	global CapsWordEnabled, LayerEnabled
	HadCaps := IsSet(CapsWordEnabled), SavedCaps := HadCaps ? CapsWordEnabled : false
	HadLayer := IsSet(LayerEnabled), SavedLayer := HadLayer ? LayerEnabled : false
	Calls := []
	try {
		Result := _ErgoptiFatalInputCleanup(_ENRU_Record.Bind(Calls, "release"), _ENRU_Record.Bind(Calls, "led"))
		AssertEqual(2, Calls.Length)
		AssertEqual("release", Calls[1], "the given release is the one used")
		AssertEqual("led", Calls[2])
		AssertEqual(true, Result["synthetic_released"])
		AssertEqual(true, Result["caps_led_synced"])
	} finally {
		CapsWordEnabled := HadCaps ? SavedCaps : unset
		LayerEnabled := HadLayer ? SavedLayer : unset
	}
}
Test("error net: the fatal cleanup runs the release it is given (error-net-cleanup-seams)", _ENRU_CleanupSeams)





; ================================
; ================================
; ======= 2/ Thrown Values =======
; ================================
; ================================

_ENRU_Benign() {
	Release := "UIA.IUIAutomationBase.Prototype.Release"
	AssertTrue(_IsBenignUiaOrphanedPatternError(PropertyError("m", Release, "ptr")))
	AssertFalse(_IsBenignUiaOrphanedPatternError(PropertyError("m", "Other.Release", "ptr")))
	AssertFalse(_IsBenignUiaOrphanedPatternError(PropertyError("m", Release, "size")))
	AssertFalse(_IsBenignUiaOrphanedPatternError(ValueError("m", Release, "ptr")))
}
Test("error net: only the orphaned UIA pattern release is benign (error-net-benign)", _ENRU_Benign)

_ENRU_Unprintable() {
	Err := ValueError("enru-marker")
	Err.Extra := Map()
	AssertContains(ErrorNet_Describe(Err), "enru-marker at ")
	AssertFalse(InStr(ErrorNet_Describe(Err), "("), "an extra that is no text is left out")
	Err.File := Map()
	AssertEqual("enru-marker", ErrorNet_Describe(Err), "a site that is no text is left out")
}
Test("error net: parts of an error that are no text are left out (error-net-describe)", _ENRU_Unprintable)

_ENRU_Snapshot() {
	Err := ValueError("enru-snapshot", "Site")
	Snapshot := _CrashReport_CheapSnapshot(Err)
	AssertEqual(Err.File, Snapshot["error_file"])
	AssertEqual(String(Err.Line), Snapshot["error_line"])
	AssertEqual(A_PtrSize = 8 ? "64-bit" : "32-bit", Snapshot["ahk_bitness"])
	AssertEqual(String(Round(A_ScreenDPI / 96 * 100)), Snapshot["dpi_scale"])
	AssertEqual("none", Snapshot["stuck_modifiers"], "no key is held during the suite")
}
Test("error net: the cheap snapshot names the error's site and the machine (error-net-snapshot-facts)", _ENRU_Snapshot)
