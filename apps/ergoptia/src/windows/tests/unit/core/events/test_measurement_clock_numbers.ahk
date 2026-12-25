; tests/unit/core/events/test_measurement_clock_numbers.ahk

; ==============================================================================
; MODULE: Measurement Clock Numbers
; DESCRIPTION:
; Which field of which Windows structure each clock and counter comes from, over a
; stand-in that gives every number its own value (boot_clock_body.ahk), and what
; each reading answers when Windows refuses it.
; A line is the answer, then the calls after the refused one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; The readings, one by one.
_ClockStep_Readings() {
	return ["no frequency", "OSError (5) at BootClockWallMs [QueryPerformanceFrequency failed] |",
		"wall", "2250.5 | QueryPerformanceFrequency(l&0) QueryPerformanceCounter(l&0)",
		"wall again", "2250.5 | QueryPerformanceCounter(l&0)",
		"no counter", "OSError (5) at BootClockWallMs [QueryPerformanceCounter failed] |",
		"processor", "2147483.6491999999 | GetCurrentProcess():p GetProcessTimes(p-1,p[8],p[8],p[8],p[8])",
		"no processor", "-1 |",
		"ticks", "9002 | GetModuleHandle(s'kernel32'):p GetProcAddress(p68,a'QueryPerformanceCounter'):p QueryPerformanceCounter(l&0)",
		"no ticks", "0 |",
		"frequency", "4000 | QueryPerformanceFrequency(l&0)",
		"frequency refused", "0 |",
		"resources", " GdiObjects=40 Handles=321 PeakWorkingSetMb=1048576.0 PrivateMb=3145728.0 UserObjects=41 WorkingSetMb=2097152.0 | GetCurrentProcess():p GetProcessMemoryInfo(p-1,p[80],u80){cb 80} GetProcessHandleCount(p-1,u&0) GetGuiResources(p-1,u0):u GetGuiResources(p-1,u1):u",
		"no memory", " GdiObjects=40 Handles=321 UserObjects=41 WorkingSetMb=seeded |{cb 80} GetProcessHandleCount(p-1,u&0) GetGuiResources(p-1,u0):u GetGuiResources(p-1,u1):u",
		"no handles", " GdiObjects=40 Handles=seeded PeakWorkingSetMb=1048576.0 PrivateMb=3145728.0 UserObjects=41 WorkingSetMb=2097152.0 | GetGuiResources(p-1,u0):u GetGuiResources(p-1,u1):u",
		"objects", " 40 41 | GetGuiResources(p-1,u0):u GetGuiResources(p-1,u1):u",
		"cycles", "501 | GetCurrentThread():p QueryThreadCycleTime(p-2,l&0)",
		"no cycles", "OSError (5) at ProcessThreadCycles [QueryThreadCycleTime] |",
		"probe", " 501 8589934597 12884901895 16909060 4294967297 17179869188 12884901891 | GetModuleHandle(s'kernel32'):p GetProcAddress(p68,a'QueryThreadCycleTime'):p GetProcAddress(p68,a'GetThreadTimes'):p GetProcAddress(p68,a'K32GetProcessMemoryInfo'):p GetProcAddress(p68,a'GetProcessIoCounters'):p GetCurrentThread():p GetCurrentProcess():p QueryThreadCycleTime(p-2,l&0) GetThreadTimes(p-2,p[32],p*,p*,p*)+8+16+24 K32GetProcessMemoryInfo(p-1,p[80],u80){cb 80} GetProcessIoCounters(p-1,p[48])",
		"probe again", " 501 8589934597 12884901895 16909060 4294967297 17179869188 12884901891 | QueryThreadCycleTime(p-2,l&0) GetThreadTimes(p-2,p[32],p*,p*,p*)+8+16+24 K32GetProcessMemoryInfo(p-1,p[80],u80){cb 80} GetProcessIoCounters(p-1,p[48])",
		"no probe QueryThreadCycleTime1", "OSError (5) at ProcessProbeCounters [QueryThreadCycleTime] |",
		"no probe GetThreadTimes1", "OSError (5) at ProcessProbeCounters [GetThreadTimes] |+8+16+24",
		"no probe K32GetProcessMemoryInfo1", "OSError (5) at ProcessProbeCounters [K32GetProcessMemoryInfo] |{cb 80}",
		"no probe GetProcessIoCounters1", "OSError (5) at ProcessProbeCounters [GetProcessIoCounters] |",
		"modules", "3: 65537 65539 | GetCurrentProcess():p K32EnumProcessModules(p-1,p[4096],u0x1000,u&0)",
		"no modules", "OSError (5) at ProcessLoadedModules [K32EnumProcessModules] |",
		"modules 512", "512: 65537 66048 | GetCurrentProcess():p K32EnumProcessModules(p-1,p[4096],u0x1000,u&0)",
		"modules 513", "513: 65537 66049 | GetCurrentProcess():p K32EnumProcessModules(p-1,p[4096],u0x1000,u&0) K32EnumProcessModules(p-1,p[4104],u0x1008,u&0)",
		"name", "module.dll | GetCurrentProcess():p K32GetModuleBaseNameW(p-1,p0x10001,p[520],u0x104)",
		"no name", "OSError (5) at ProcessModuleBaseName [K32GetModuleBaseNameW] |",
		"age", "20000000 | GetCurrentProcess():p GetProcessTimes(p-1,p[8],p[8],p[8],p[8]) GetSystemTimePreciseAsFileTime(p[8])",
		"no age", "OSError (5) at ProcessAgeMs [GetProcessTimes] |"]
}

_ClockStep_All() {
	Expected := _ClockStep_Readings()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\boot_clock_body.ahk"))
}
Test("measurement clock: each number comes from its own field, and a refusal is told (measurement-clock-numbers)", _ClockStep_All)
