; tests/unit/diagnostics/adapters/crash_report/test_crash_mapping_names.ahk

; ==============================================================================
; MODULE: Crash Mapping Name Tests
; DESCRIPTION:
; The name, the size and the smallest payload of a crash snapshot's mapping, the
; call named when Windows refuses one, and a release that is retried.
; ==============================================================================

#Requires AutoHotkey v2.0

_CMN_Create() {
	Before := A_TickCount
	Mapping := _CrashReportWorkerCreateMapping("x", 993)
	try {
		AssertEqual(1, Mapping["bytes"], "one byte is a payload")
		AssertTrue(RegExMatch(Mapping["name"], "^Local\\\w+Crash_(\d+)_(\d+)_(\d+)$", &Part) > 0, Mapping["name"])
		AssertEqual(ProcessExist(), Integer(Part[1]))
		AssertEqual(993, Integer(Part[2]))
		AssertTrue(Integer(Part[3]) >= Before && Integer(Part[3]) <= A_TickCount, "the tick of the crash")
		Handle := DllCall("OpenFileMappingW", "UInt", 4, "Int", 0, "Str", Mapping["name"], "Ptr")
		View := DllCall("MapViewOfFile", "Ptr", Handle, "UInt", 4, "UInt", 0, "UInt", 0, "UPtr", 0, "Ptr")
		try {
			Info := Buffer(48, 0)
			DllCall("VirtualQuery", "Ptr", View, "Ptr", Info, "UPtr", 48, "UPtr")
			AssertEqual(4096, NumGet(Info, 24, "UPtr"), "the mapping is one page, not gigabytes")
		} finally {
			DllCall("UnmapViewOfFile", "Ptr", View)
			DllCall("CloseHandle", "Ptr", Handle)
		}
		AssertFalse(_CrashReportWorkerCloseMapping(Mapping, { CloseHandle: (*) => false }))
		AssertEqual(1, _CrashReportWorkerMappingCleanupDebt.Length, "a snapshot that stays open is a debt")
	} finally AssertTrue(_CrashReportWorkerDrainMappingDebt())
}
Test("crash mapping: a snapshot is named after its process, owner and time (crash-mapping-name)",
	_CRWT_WithMappingDebtIsolated.Bind(_CMN_Create))

_CMN_Refused() {
	try _CrashReportWorkerCreateMapping("{}", "a\b")
	catch OSError as Err {
		AssertEqual("CreateFileMappingW", Err.What)
		return
	}
	throw Error("a name Windows refuses was accepted")
}
Test("crash mapping: a refused mapping names the call (crash-mapping-create)",
	_CRWT_WithMappingDebtIsolated.Bind(_CMN_Refused))

_CMN_Retried() {
	Unmapped := []
	Native := { UnmapView: (Self, View) => (Unmapped.Push(View), true), CloseHandle: (*) => Unmapped.Length > 5 }
	Mapping := Map("view", 1302, "handle", 7, "closed", false, "cleanup_queued", true)
	AssertFalse(_CrashReportWorkerMappingRelease(Mapping, Native))
	AssertEqual(0, Mapping["view"])
	AssertFalse(_CrashReportWorkerMappingRelease(Mapping, Native))
	AssertEqual(1, Unmapped.Length, "a view is unmapped once")
	AssertTrue(_CrashReportWorkerMappingRelease(Mapping, { CloseHandle: (*) => true }))
	AssertEqual(false, Mapping["cleanup_queued"], "a snapshot released is no debt any more")
	AssertEqual(4, Mapping.Count)
}
Test("crash mapping: a release goes on where it stopped (crash-mapping-retried)", _CMN_Retried)
