; tests/unit/core/logger/test_boot_profiler_first_moments.ahk

; ==============================================================================
; MODULE: Boot Profiler First Moments
; DESCRIPTION:
; What the boot profiler holds in a process that has done nothing yet, and where
; it places the phases before the logger when Windows gives the age of the
; process, none, or zero (boot_profiler_first_body.ahk). A line is the answer,
; then what was logged.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

_BootFirst_Moments() {
	Early := " [(pre-logger) early: +0 ms (at 0 ms since process start).] [Process CPU at first boot stamp: "
	AssertChildReport([
		"total before the boot", "-1",
		"mark before the boot", " [first: +0 ms (total 0 ms).]",
		"phase of a process without age", "after its origin",
		"age", "20000",
		"no phase to replay", "",
		"phase from the first tick", "from the tick given",
		"age Windows refuses", "-1",
		"phase without the age", " [Boot timing started.]" . Early . "unknown ms.]"
	], TestReportOfChild("fixtures\core\events\boot_profiler_first_body.ahk"))
}
Test("boot profiler: a new process starts its clock once, from the best origin Windows gives (boot-profiler-first-moments)", _BootFirst_Moments)
