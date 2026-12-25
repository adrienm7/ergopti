; tests/unit/core/events/test_measurement_clock.ahk

; ==============================================================================
; MODULE: Measurement Clock Tests
; DESCRIPTION:
; Each native figure of core/events/boot_clock.ahk is held between two readings
; of the same Windows counter taken by this file, or moved by a known amount of
; work, so a wrong field, unit or sign cannot pass.
; ==============================================================================

#Requires AutoHotkey v2.0

; Process kernel and user times in ms, read by this file.
_EvCl_CpuTimes() {
	Times := Buffer(32, 0)
	DllCall("GetProcessTimes", "Ptr", -1, "Ptr", Times, "Ptr", Times.Ptr + 8, "Ptr", Times.Ptr + 16, "Ptr", Times.Ptr + 24)
	return { Kernel: NumGet(Times, 16, "Int64") / 10000, User: NumGet(Times, 24, "Int64") / 10000 }
}

_EvCl_WallAndTicks() {
	DllCall("QueryPerformanceFrequency", "Int64*", &Frequency := 0)
	AssertEqual(Frequency, PerfClockFrequency())
	Assert(Frequency > 0)
	DllCall("QueryPerformanceCounter", "Int64*", &First := 0)
	Ticks := PerfClockTicks(), Ms := BootClockWallMs()
	DllCall("QueryPerformanceCounter", "Int64*", &Last := 0)
	Assert(Ticks >= First && Ticks <= Last, "the raw ticks are the performance counter")
	Assert(Ms >= First / Frequency * 1000 - 0.01 && Ms <= Last / Frequency * 1000 + 0.01, "the wall clock is that counter in ms")
	AssertEqual("Float", Type(Ms))
}
Test("measurement clock: the wall clock is the performance counter in milliseconds", _EvCl_WallAndTicks)

_EvCl_Cpu() {
	Before := _EvCl_CpuTimes(), Cpu := BootClockCpuMs(), After := _EvCl_CpuTimes()
	Assert(Cpu >= Before.Kernel + Before.User - 0.001 && Cpu <= After.Kernel + After.User + 0.001,
		"kernel and user time together: " . Cpu)
}
Test("measurement clock: the process CPU is its kernel and user time", _EvCl_Cpu)

_EvCl_Resources() {
	Memory := Buffer(80, 0)
	NumPut("UInt", 80, Memory)
	State := { WorkingSetMb: -1, PeakWorkingSetMb: -1, PrivateMb: -1, Handles: -1, GdiObjects: -1, UserObjects: -1 }
	ProcessResourceState(State)
	AssertTrue(DllCall("psapi\GetProcessMemoryInfo", "Ptr", -1, "Ptr", Memory, "UInt", 80))
	DllCall("GetProcessHandleCount", "Ptr", -1, "UInt*", &Handles := 0)
	; PROCESS_MEMORY_COUNTERS_EX: peak working set, working set, private usage.
	for Row in [["PeakWorkingSetMb", 8], ["WorkingSetMb", 16], ["PrivateMb", 72]] {
		Expected := NumGet(Memory, Row[2], "UPtr") / 1048576
		Assert(Abs(State.%Row[1]% - Expected) < 2, Row[1] . " " . State.%Row[1]% . " for " . Expected)
		AssertTrue(RegExMatch(String(State.%Row[1]%), "^\d+\.\d$"), Row[1] . " has one decimal")
	}
	Assert(Abs(State.Handles - Handles) < 50, "handles " . State.Handles . " for " . Handles)
	AssertEqual(DllCall("GetGuiResources", "Ptr", -1, "UInt", 0, "UInt"), State.GdiObjects)
	AssertEqual(DllCall("GetGuiResources", "Ptr", -1, "UInt", 1, "UInt"), State.UserObjects)
	Objects := ProcessGuiObjects()
	AssertEqual(2, Objects.Length)
	AssertEqual(State.GdiObjects, Objects[1])
	AssertEqual(State.UserObjects, Objects[2])
}
Test("measurement clock: the resource figures are this process's own", _EvCl_Resources)

_EvCl_ProbeCounters() {
	; Wine does not count a thread's cycles, which the probe requires.
	if !DllCall("QueryThreadCycleTime", "Ptr", -2, "Int64*", &Unused := 0) && A_LastError == 120
		TestNotExecuted("QueryThreadCycleTime is not implemented on this host; run on Windows.")
	Path := A_Temp . "\measurement_clock_" . DllCall("GetCurrentProcessId", "UInt") . ".bin"
	Times := Buffer(32, 0)
	try {
		FileOpen(Path, "w").RawWrite(Buffer(300000, 1))
		Before := ProcessProbeCounters()
		Size := FileRead(Path, "RAW").Size
		; Work until the thread's own clock moved: it may tick only every 16 ms.
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		loop
			After := ProcessProbeCounters()
		until (After[2] + After[3] > Before[2] + Before[3]) || A_TickCount > Deadline
		DllCall("GetThreadTimes", "Ptr", -2, "Ptr", Times, "Ptr", Times.Ptr + 8, "Ptr", Times.Ptr + 16, "Ptr", Times.Ptr + 24)
	} finally
		FileDelete(Path)
	AssertEqual(300000, Size)
	AssertEqual(7, After.Length)
	Assert(After[1] > Before[1], "cycles")
	Assert(After[2] <= NumGet(Times, 16, "Int64") && After[2] >= Before[2], "kernel time")
	Assert(After[3] <= NumGet(Times, 24, "Int64") && After[3] >= Before[3], "user time")
	Assert(After[2] + After[3] > Before[2] + Before[3], "the work took thread time")
	Assert(After[4] >= Before[4], "page faults")
	Assert(After[5] > Before[5] && After[5] < Before[5] + 10000, "read operations")
	Assert(After[6] >= Before[6] + 300000, "read bytes")
	Assert(After[7] >= Before[7], "other operations")
	Cycles := ProcessThreadCycles()
	Assert(Cycles >= After[1] && Cycles < After[1] * 2 + 10 ** 10, "the same thread's cycles")
}
Test("measurement clock: the probe counters follow this thread's work", _EvCl_ProbeCounters)

_EvCl_Modules() {
	Modules := ProcessLoadedModules()
	SplitPath(A_AhkPath, &Program)
	Found := 0
	for Module, Loaded in Modules {
		AssertEqual(true, Loaded)
		Found += StrLower(ProcessModuleBaseName(Module)) == StrLower(Program) ? 1 : 0
	}
	AssertEqual(1, Found, "the interpreter is one of its own modules")
	for Name in ["ntdll.dll", "user32.dll"] {
		Handle := DllCall("GetModuleHandle", "Str", Name, "Ptr")
		AssertTrue(Modules.Has(Handle), Name)
		AssertEqual(Name, StrLower(ProcessModuleBaseName(Handle)))
	}
	AssertThrows(() => ProcessModuleBaseName(1), "a handle that is no module is refused")
}
Test("measurement clock: the module census holds what this process loaded", _EvCl_Modules)

_EvCl_Age() {
	; Each reading stands between two of the system tick, which moves by 16 ms at most.
	Early := A_TickCount, First := ProcessAgeMs(), Start := A_TickCount
	while A_TickCount - Start < 40
		Sleep(1)
	End := A_TickCount, Grown := ProcessAgeMs() - First, Late := A_TickCount
	AssertEqual("Integer", Type(First))
	Assert(First > 0 && First < 86400000)
	Assert(Grown >= End - Start - 16 && Grown <= Late - Early + 16,
		"the age grows in milliseconds: " . Grown . " between " . (End - Start) . " and " . (Late - Early))
}
Test("measurement clock: the process age counts milliseconds", _EvCl_Age)
