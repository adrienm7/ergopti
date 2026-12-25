; tests/fixtures/core/events/boot_clock_body.ahk

; ==============================================================================
; MODULE: Measurement Clock Over A Fake Windows
; DESCRIPTION:
; Reads every clock and counter of the measurement clock over stand-ins of the
; native calls that give each number its own value, with each call refused.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\..\..\..\core\events\boot_clock.ahk

class ClockCalls {
	static Fill(Target, Refused, Value) {
		if !Refused
			%Target% := Value
		return !Refused
	}
	static QueryPerformanceFrequency(Items, Refused) => ClockCalls.Fill(Items[1], Refused, 4000)
	static QueryPerformanceCounter(Items, Refused) => ClockCalls.Fill(Items[1], Refused, 9002)
	static QueryThreadCycleTime(Items, Refused) => ClockCalls.Fill(Items[2], Refused, 501)
	static GetProcessHandleCount(Items, Refused) => ClockCalls.Fill(Items[2], Refused, 321)
	static GetCurrentProcess(Items, Refused) => -1
	static GetCurrentThread(Items, Refused) => -2
	; Four times of eight bytes: creation, exit, kernel and user.
	static Times(Items, Refused) {
		loop Refused ? 0 : 4
			NumPut("Int64", [0x100000003, 77, 0x200000005, 0x300000007][A_Index], Items[A_Index + 1])
		return !Refused
	}
	static GetProcessTimes(Items, Refused) => ClockCalls.Times(Items, Refused)
	; The four times share one buffer, each in its own eight bytes.
	static GetThreadTimes(Items, Refused) {
		loop 3
			FakeWindows.Say("+" . (Items[A_Index + 2] - Items[2].Ptr))
		return ClockCalls.Times(Items, Refused)
	}
	static GetSystemTimePreciseAsFileTime(Items, Refused) => NumPut("Int64", 0x100000003 + 10000 * 20000000 + 9999, Items[1])
	; PROCESS_MEMORY_COUNTERS_EX: its own size, the faults, then sizes in bytes at 8, 16 and 72.
	static Memory(Items, Refused) {
		FakeWindows.Say("{cb " . NumGet(Items[2], 0, "UInt") . "}")
		if !Refused
			NumPut("UInt", 0x01020304, "Int64", 1 << 40, "Int64", 1 << 41, Items[2], 4), NumPut("Int64", 3 << 40, Items[2], 72)
		return !Refused
	}
	static GetProcessMemoryInfo(Items, Refused) => ClockCalls.Memory(Items, Refused)
	static K32GetProcessMemoryInfo(Items, Refused) => ClockCalls.Memory(Items, Refused)
	static GetProcessIoCounters(Items, Refused) {
		loop Refused ? 0 : 6
			NumPut("Int64", 0x100000001 * A_Index, Items[2], 8 * (A_Index - 1))
		return !Refused
	}
	static GetGuiResources(Items, Refused) => 40 + Items[2]
	static K32EnumProcessModules(Items, Refused) {
		Needed := Items[4], Count := FakeWindows.Answers.Get("modules", 3), %Needed% := Count * 8
		loop Min(Count, Items[3] // 8)
			NumPut("Ptr", 0x10000 + A_Index, Items[2], 8 * (A_Index - 1))
		return !Refused
	}
	static K32GetModuleBaseNameW(Items, Refused) => Refused ? 0 : StrPut("module.dll", Items[3], "UTF-16")
}
FakeWindowsLearn(ClockCalls)

Told(Label, Work, Refused := "", From := "", Settings*) {
	FakeWindows.Reset(Refused, , Map(Settings*)), FakeWindowsTell(Label, Work, From)
}
Listed(Values) {
	Text := ""
	for Value in Values
		Text .= " " . Value
	return Text
}
State() {
	Found := {Handles: "seeded", WorkingSetMb: "seeded"}, ProcessResourceState(Found), Text := ""
	for Name, Value in Found.OwnProps()
		Text .= " " . Name . "=" . Value
	return Text
}
Modules() {
	Found := ProcessLoadedModules(), Text := Found.Count . ":"
	for Address in Found
		Text := A_Index == 1 || A_Index == Found.Count ? Text . " " . Address : Text
	return Text
}
; The frequency is asked once: its refusal comes first.
Told("no frequency", BootClockWallMs, "QueryPerformanceFrequency1")
Told("wall", BootClockWallMs), Told("wall again", BootClockWallMs), Told("no counter", BootClockWallMs, "QueryPerformanceCounter1")
Told("processor", BootClockCpuMs), Told("no processor", BootClockCpuMs, "GetProcessTimes1")
Told("ticks", PerfClockTicks), Told("no ticks", PerfClockTicks, "QueryPerformanceCounter1")
Told("frequency", PerfClockFrequency), Told("frequency refused", PerfClockFrequency, "QueryPerformanceFrequency1")
Told("resources", State), Told("no memory", State, "GetProcessMemoryInfo1"), Told("no handles", State, "GetProcessHandleCount1")
Told("objects", () => Listed(ProcessGuiObjects()), , "GetGuiResources")
Told("cycles", ProcessThreadCycles), Told("no cycles", ProcessThreadCycles, "QueryThreadCycleTime1")
Probe := () => Listed(ProcessProbeCounters())
Told("probe", Probe), Told("probe again", Probe)
for Step in ["QueryThreadCycleTime1", "GetThreadTimes1", "K32GetProcessMemoryInfo1", "GetProcessIoCounters1"]
	Told("no probe " . Step, Probe, Step)
Told("modules", Modules), Told("no modules", Modules, "K32EnumProcessModules1")
for Count in [512, 513]
	Told("modules " . Count, Modules, , , "modules", Count)
Name := () => ProcessModuleBaseName(0x10001)
Told("name", Name), Told("no name", Name, "K32GetModuleBaseNameW1")
Told("age", ProcessAgeMs), Told("no age", ProcessAgeMs, "GetProcessTimes1")
ExitApp(0)
