; tests/unit/core/fs/edges/test_kept_stage_times.ahk

; ==============================================================================
; MODULE: A Stage That Stays
; DESCRIPTION:
; A stage whose deletion Windows refuses stays on disk, and its dates are what
; tells the next start how old it is: giving it up must not change them.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\scratch_folder.ahk

_TKST_KeepsItsDates(Folder) {
	Path := Folder . "\stage", Written := "20240203040506"
	CoreWriteHex(Path, "61")
	for Which in ["M", "C", "A"]
		FileSetTime(Written, Path, Which)
	; FILE_WRITE_ATTRIBUTES without DELETE: the attribute is cleared, the deletion refused.
	Handle := DllCall("kernel32\CreateFileW", "Str", Path, "UInt", 0x100, "UInt", 7, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
	AssertTrue(Handle != -1)
	try Said := _FSDiscardHeldStage(Handle)
	finally DllCall("kernel32\CloseHandle", "Ptr", Handle)
	AssertContains(Said, "; the stage stayed on disk (error ")
	for Which in ["M", "C", "A"]
		AssertEqual(Written, FileGetTime(Path, Which), "date " . Which)
	AssertEqual("61", CoreFileHex(Path))
}
Test("file system: a stage Windows keeps also keeps its dates (kept-stage-times)", () => CoreScratchFolder(_TKST_KeepsItsDates))
