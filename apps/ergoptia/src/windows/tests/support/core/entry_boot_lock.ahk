; tests/support/core/entry_boot_lock.ahk

; ==============================================================================
; MODULE: One Start Of The Entry At A Time
; DESCRIPTION:
; The entry of a checkout loads the forwarding stub of its _generated folder, and
; a boot test puts another text there while it runs. A Windows suite plays several
; test files at once: each test that starts the entry, or reads that stub, holds
; this lock meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0

; A boot that needs longer than this hangs on a window or a loop.
global ENTRY_BOOT_LIMIT_S := 45

TestEntryBootLockPath() => _DriverDir . "\_generated\entry_boot.lock"
TestEntryStubPath() => _DriverDir . "\_generated\personal_shortcuts.ahk"

; @param {Func} Body Runs while no other process starts the entry of this checkout;
;     a body may start it through another call of this function.
; @returns {Any} What Body returned.
TestWithEntryBootLock(Body) {
	static Held := false
	if Held
		return Body.Call()
	_TestEntryBootLockTake()
	Held := true
	try return Body.Call()
	finally {
		Held := false
		DirDelete(TestEntryBootLockPath())
	}
}

; CreateDirectory admits one process.
_TestEntryBootLockTake() {
	Path := TestEntryBootLockPath()
	Loop 2400 {
		if DllCall("CreateDirectoryW", "Str", Path, "Ptr", 0)
			return
		; A boot that was killed leaves its folder behind.
		try if DateDiff(A_Now, FileGetTime(Path, "C"), "Seconds") > 4 * ENTRY_BOOT_LIMIT_S
			DirDelete(Path)
		Sleep(100) ; host-bound: waits for the folder another test process holds during its boot
	}
	throw Error("another boot of this checkout never ended: " . Path)
}
