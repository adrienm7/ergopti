; tests/meta/suite/test_driver_pid_single_source.ahk

; ==============================================================================
; MODULE: DriverPid single-source guard
; DESCRIPTION:
; A_Pid is NOT an AHK v2 built-in variable; reading it throws UnsetError. The
; boot code logged an "A_Pid was not set" fallback warning on every single boot
; (23 in 4 days) and GestureRestartTouchpadDevice read it raw, throwing an
; UnsetError that killed touchpad auto-configuration (and, on the tray path,
; reached the error net). The fix routes every PID read through the DriverPid
; global (GetCurrentProcessId), assigned once in the boot pre-pump block. This
; guard asserts that single source exists and that no driver CODE reads A_Pid
; again -- comments are stripped so the explanatory note does not trip it.
; (F08 + F15, audit 2026-07-20.)
; ==============================================================================

#Requires AutoHotkey v2.0

_DPSS_SingleSourceNoUnsetBuiltin() {
	Src := _DriverSourceNoComments()
	Assert(InStr(Src, "global DriverPid :=") > 0,
		"ErgoptiPlus must assign the DriverPid single-source global (GetCurrentProcessId)")
	Assert(InStr(Src, "A_Pid") = 0,
		"no driver code may read A_Pid -- it is not an AHK v2 built-in and throws UnsetError; use DriverPid")
}
Test("boot: DriverPid is the single PID source, A_Pid is never read", _DPSS_SingleSourceNoUnsetBuiltin)

_DPSS_TextOf(Source) {
	try return FileRead(Source, "UTF-8")
	catch as Err {
		; Another desktop of the same run lists its batch here and removes it: one gone
		; since the listing is no test. Any other refusal is one.
		if FileExist(Source)
			throw Err
		return ""
	}
}

_DPSS_AFileGoneSinceTheListing() {
	AssertEqual("", _DPSS_TextOf(A_ScriptDir . "\gone_since_the_listing.ahk"))
	AssertContains(_DPSS_TextOf(A_LineFile), "A_Pid")
	AssertThrows(() => _DPSS_TextOf(A_ScriptDir), "a source that is there and cannot be read")
}
Test("tests: a file gone since the listing is no reader of A_Pid", _DPSS_AFileGoneSinceTheListing)

; Tests read it too: the personal editor modal fixture used A_Pid in its dialog
; pump, so its first tick threw UnsetError and the whole hotstrings group died
; at startup on CI. This file names the token in its own assertions.
_DPSS_TestsNeverReadUnsetBuiltin() {
	Readers := []
	Sources := ModuleTestFiles("windows", "ahk")
	Loop Files, A_ScriptDir . "\*.ahk", "FR" {
		if A_LoopFileName != "test_driver_pid_single_source.ahk"
			Sources.Push(A_LoopFileFullPath)
	}
	for Source in Sources {
		if InStr(_StripFullLineComments(_DPSS_TextOf(Source)), "A_Pid")
			Readers.Push(Source)
	}
	Assert(Readers.Length = 0,
		"no test may read A_Pid -- use DriverPid; readers: " . (Readers.Length ? Readers[1] : ""))
}
Test("tests: A_Pid is never read, DriverPid is", _DPSS_TestsNeverReadUnsetBuiltin)
