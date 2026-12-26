; tests/fixtures/core/events/boot_profiler_first_body.ahk

; ==============================================================================
; MODULE: Boot Profiler In A New Process
; DESCRIPTION:
; The boot profiler in a process that has done nothing yet, over stand-ins of the
; native clocks: what it holds before the boot begins, and where the phases before
; the logger start when Windows gives the age of the process, none, or zero.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\logger\engine\boot_profiler.ahk

class Played {
	static AgeMs := 20000, Unknown := false, Lines := "", OnStart := 0
}
class ProfilerCalls {
	static QueryPerformanceFrequency(Items, Refused) => ProfilerCalls.Fill(Items[1], 1000)
	static QueryPerformanceCounter(Items, Refused) => ProfilerCalls.Fill(Items[1], 5000)
	static Fill(Target, Value) => (%Target% := Value, 1)
	static GetCurrentProcess(Items, Refused) => -1
	; Creation, exit, kernel and user.
	static GetProcessTimes(Items, Refused) {
		loop Played.Unknown ? 0 : 4
			NumPut("Int64", [0x100000003, 77, 20000, 30000][A_Index], Items[A_Index + 1])
		return !Played.Unknown
	}
	static GetSystemTimeAsFileTime(Items, Refused) => NumPut("Int64", 0x100000003 + 10000 * Played.AgeMs, Items[1])
}
FakeWindowsLearn(ProfilerCalls)

; The boot has no stage here: these are only named by the code.
LoggerStart(*) => 0
LoggerSuccess(*) => 0
LoggerWarn(*) => 0
LoggerError(*) => 0
LoggerEvidence(*) => 0
LoggerInfo(Source, Text, Values*) {
	Played.Lines .= " [" . Format(Text, Values*) . "]"
	if Played.OnStart && Text == "Boot timing started."
		Played.OnStart.Call()
}
Told(Label, Work) {
	Played.Lines := ""
	try Answer := Work.Call()
	catch as Err
		Answer := "raised " . Err.Message
	FileAppend(Label . ": " . Answer . Played.Lines . "`n", A_Args[1], "UTF-8-RAW")
}
; How long after its origin the replayed phase is placed, in words no two runs change.
Placed() {
	RegExMatch(Played.Lines, "at (\d+) ms since process start", &Found), Played.Lines := ""
	return Found[1] == 0 ? "at its origin" : Found[1] < 60000 ? "after its origin" : "far from its origin"
}

Told("total before the boot", () => BootProfile_CompletedBootMs())
Told("mark before the boot", () => BootProfile_Mark("first"))
; A process younger than a millisecond counts its phases from the start of the boot.
Played.AgeMs := 0, Played.OnStart := () => (Sleep(60), BootProfile_Stamp("late"))
Told("phase of a process without age", () => (BootProfile_Begin(), Placed()))
Played.OnStart := 0, Played.AgeMs := 20000
Told("age", () => BootProfile_ProcessUptimeMs())
Told("no phase to replay", () => _BootProfileReplayStamps(0))
BootProfile_Stamp("early")
Told("phase from the first tick", () => (_BootProfileReplayStamps(1), Placed() == "at its origin" ? "from the phase itself" : "from the tick given"))
; Without the age, the first phase is the origin.
Played.Unknown := true, _BootProfileResetForTest()
Told("age Windows refuses", () => BootProfile_ProcessUptimeMs())
BootProfile_Stamp("early"), Sleep(60)
Told("phase without the age", () => BootProfile_Begin())
ExitApp(0)
