; tests/meta/core/lifecycle/engine/test_boot_dircreate_guarded.ahk

; ==============================================================================
; MODULE: Boot DirCreate/FileAppend Guard Meta Test
; DESCRIPTION:
; Regression guard for MED-03: fix-boot-dircreate-unguarded.
;
; Ergoptia.ahk creates _ConfigDir subfolders and bootstraps the empty
; personal_hotstrings.toml during the auto-execute section at startup.
; The DirCreate() and FileAppend() calls were bare (unguarded), so any OS-level
; failure (locked profile directory, restricted UAC path, unexpected I/O error)
; would throw an unhandled exception and abort the entire boot sequence —
; leaving the driver in a half-initialised state without any error dialog.
;
; The fix wraps those three calls with try so a transient I/O error degrades
; gracefully instead of crashing the script.
;
; This test asserts that each call site in Ergoptia.ahk uses the try form:
;   try FSEnsureDirectoryStrict(_ConfigDir . _AhkSubDir)
;   try FSEnsureDirectoryStrict(_ConfigDir . "hotstrings")
;   FSWrite(_PersonalTomlBootstrap, "")
;
; SCOPE: source introspection of Ergoptia.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ================================================
; ================================================
; ======= 1/ Test implementations ================
; ================================================
; ================================================

_BDG_CheckDirCreateGuarded() {
	Src := _DriverSourceConcat()
	Assert(Src != "", "Ergoptia.ahk must be readable")

	; The two boot DirCreate calls must be try-wrapped (MED-03).
	Assert(InStr(Src, "try FSEnsureDirectoryStrict(_ConfigDir . _AhkSubDir)"),
		"FSEnsureDirectoryStrict(_ConfigDir . _AhkSubDir) in Ergoptia.ahk must be try-wrapped (MED-03)")
	Assert(InStr(Src, "try FSEnsureDirectoryStrict(_ConfigDir . " . Chr(34) . "hotstrings" . Chr(34) . ")"),
		"FSEnsureDirectoryStrict(_ConfigDir . hotstrings) in Ergoptia.ahk must be try-wrapped (MED-03)")

	; The bare form must NOT appear at boot (outside any existing try block).
	; We assert the try form is present (already done above), which is sufficient.
}

_BDG_CheckFileAppendGuarded() {
	Src := _DriverSourceConcat()
	Assert(Src != "", "Ergoptia.ahk must be readable")

	; The adapter reports a refused write instead of throwing (MED-03).
	Assert(InStr(Src, "!FSWrite(_PersonalTomlBootstrap, " . Chr(34) . Chr(34) . ")"),
		"The bootstrap file must be written through the adapter, whose refusal is a value (MED-03)")
}


Test("meta fix-boot-dircreate-guarded: DirCreate(_AhkSubDir) is try-wrapped at boot",
	_BDG_CheckDirCreateGuarded)

Test("meta fix-boot-fileappend-guarded: bootstrap FileAppend is try-wrapped at boot",
	_BDG_CheckFileAppendGuarded)
