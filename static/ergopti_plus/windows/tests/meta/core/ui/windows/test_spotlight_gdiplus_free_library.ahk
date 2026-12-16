; tests/meta/core/ui/windows/test_spotlight_gdiplus_free_library.ahk

; ==============================================================================
; MODULE: Spotlight GDI+ FreeLibrary Meta Test
; DESCRIPTION:
; Regression guard ensuring each Spotlight session receipt balances its exact
; gdiplus module handle after every dependent window and token is released.
; The exact-module pairing is driven in
; unit/core/ui/windows/test_spotlight_ownership.ahk; this file keeps the
; native adapter's LoadLibrary and FreeLibrary calls.
;
; SCOPE: source introspection of core/ui/ui/spotlight/init.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Source scan helpers ====================
; ===================================================
; ===================================================

_SGFL_ReadSource(RelDir) {
	; Move-resilient: concat the whole window folder, not a pinned single-file path.
	return _DriverDirConcat(RelDir)
}


; ===================================================
; ===================================================
; ======= 2/ Test implementations ===================
; ===================================================
; ===================================================

_SGFL_CheckFreeLibraryPresent() {
	Src := _SGFL_ReadSource("core/ui/ui/spotlight")
	Assert(Src != "", "core/ui/ui/spotlight/init.ahk must be readable")

	Assert(InStr(Src, "LoadLibrary"),
		"core/ui/ui/spotlight/init.ahk must call LoadLibrary to acquire gdiplus")
	Assert(InStr(Src, "FreeLibrary"),
		"core/ui/ui/spotlight/init.ahk must call FreeLibrary to release gdiplus — LoadLibrary without FreeLibrary leaks the DLL ref-count")
}

Test("meta spotlight: FreeLibrary called to balance LoadLibrary(gdiplus)",
	_SGFL_CheckFreeLibraryPresent)

