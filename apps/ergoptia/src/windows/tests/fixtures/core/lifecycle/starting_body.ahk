; tests/fixtures/core/lifecycle/starting_body.ahk

; ==============================================================================
; MODULE: A Driver That Starts
; DESCRIPTION:
; Times the stages of a boot, launches and owns the process that takes over, and
; hands the work over from one driver to the next, over stand-ins of the clocks
; and of the processes. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

class Clocks {
	static Wall := 100.5, Cpu := 10.25, Created := 0
}
PLC_PROCESS_TERMINATE := 1, PLC_SYNCHRONIZE := 1048576, PLC_PROCESS_QUERY_LIMITED_INFORMATION := 4096, PLC_WAIT_OBJECT_0 := 0, PLC_WAIT_TIMEOUT := 258
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
; A time told from the clock of Windows is « now », one of no moment is « never ».
Moment(Tick) => Tick == 0 ? "never" : Abs(A_TickCount - Tick) < 5000 ? "now" : A_TickCount - Tick < 60000 ? "before" : "long ago"
TickElapsed(From, To) => (Story.Say("since(" . Moment(From) . "," . Moment(To) . ")"), 7)
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Name, ".*\\"), Answer := Story.Ask(Name, 1)
	if Name == "GetProcessTimes"
		NumPut("Int64", Clocks.Created, Parts[4])
	if Name == "GetSystemTimeAsFileTime"
		NumPut("Int64", 200000000, Parts[2])
	return Answer
}
Run(Target, Folder, Options, &Id) => Id := Story.Ask("run", 55, Target . "," . Folder . "," . Options)
PLC_OpenProcessHandle(Id, Access) => (A_LastError := 5, Story.Ask("open", "h", Id . "," . Access))
ProcessClose(Id) => Story.Ask("kill", 1, Id)
PLC_WaitHandle(Handle, Delay) => (A_LastError := 6, Story.Ask("wait", 258, Handle . "," . Delay))
PLC_ProcessExitCode(Handle) => Story.Ask("code", 3, Handle)
PLC_TerminateProcessHandle(Handle) => Story.Ask("end", 1, Handle)
PLC_CloseNativeHandle(Handle) => Story.Ask("close", 1, Handle)
TimerArmOneShotMs(Rest*) => 0
#Include ..\..\..\..\core\logger\engine\boot_profiler.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\successor.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\take_over.ahk
Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
Replace(BootClockWallMs, () => Clocks.Wall), Replace(BootClockCpuMs, () => Clocks.Cpu), Replace(PhaseStats_AddMs, (Name, Ms) => Story.Say("phase(" . Name . "," . Round(Ms, 3) . ")"))
; The words Windows gives with an error number depend on its language.
Story.Tidy := (Text) => RegExReplace(Text, "\((\d)\) [^>|]*?\.( at|$)", "($1)$2")

Shown(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . (IsObject(Item) ? HasMethod(Item, "Call") ? Item.Name : Type(Item) : Item)
		return "{" . Text . "}"
	}
	return IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
}
Fresh() {
	_BootProfileResetForTest(), _BootProfileStampStore("drain"), _BootStagesInFlight().Clear(), _BootStageDurations().Length := 0
	Clock := _BootProfileMenuClock(), Clock.Waiting := false, Clock.CompletedMs := 0, Clock.StartedMs := 0
	Clocks.Wall := 100.5, Clocks.Cpu := 10.25, Clocks.Created := 100000000
}
Play(Label, Work, Said := 0, Every := false, Kinds := [0, "raise"]) {
	Before() => (Fresh(), Shown(Work()))
	Every ? Story.Each(Label, Before, Said, , Kinds) : Story.One(Label, Before, Said)
}
; The clocks go on.
Later(Wall, Cpu := 1) => (Clocks.Wall += Wall, Clocks.Cpu := Cpu < 0 ? -1 : Clocks.Cpu + Cpu)
Profile() => Moment(_BOOT_PROFILE_START) . " " . Moment(_BOOT_PROFILE_LAST) . " " . _BOOT_PROFILE_BEGUN

; The boot timed. The old process is 70 s old: past the age of this machine its tick would
; fall below zero, which the profile reads as now (a host up for 15 minutes, 2026-12-26).
Play("begin", () => (BootProfile_Begin(), Profile()), , true), Play("begin twice", () => (BootProfile_Begin(), BootProfile_Begin())), Play("begin before the process", () => (Clocks.Created := 200000001, BootProfile_Begin(), Profile())), Play("begin at once", () => (Clocks.Created := 200000000, BootProfile_Begin(), Profile()))
Stamped(Cpus, Wall := 2) {
	for Cpu in Cpus
		Clocks.Cpu := Cpu, Clocks.Wall += Wall, BootProfile_Stamp("s" . A_Index)
	BootProfile_Begin()
	return _BootProfileStampStore("drain").Length
}
Play("stamps", () => Stamped([1, 3.5, 4])), Play("stamps without the time of the process", () => Stamped([1, 2]), Map("GetProcessTimes1", 0)), Play("stamps of an old process", () => (Clocks.Created := -500000000, Stamped([1]))), Play("stamps without processor", () => Stamped([-1, -1])), Play("stamps, processor lost", () => Stamped([1, -1])), Play("stamps, processor found", () => Stamped([-1, 1])), Play("stamps at zero", () => Stamped([0, 0])), Play("stamps before a process known at zero", () => (_BootProfileStampStore("push", "s"), _BootProfileReplayStamps(0), "told"))
Play("stamps too many", () => (Many(66), _BootProfileStampStore("drain").Length)), Play("stamps as many as may be", () => (Many(64), _BootProfileStampStore("drain").Length)), Play("stamps none", () => (_BootProfileReplayStamps(5), "told"))
Many(Count) {
	Loop Count
		BootProfile_Stamp("s")
}
Play("mark", () => (BootProfile_Mark("m"), Profile())), Play("mark once begun", () => (BootProfile_Begin(), BootProfile_Mark("m"), Profile())), Play("mark long after", () => (Set("_BOOT_PROFILE_START", A_TickCount - 100000), Set("_BOOT_PROFILE_LAST", A_TickCount - 20000), BootProfile_Mark("m"), Profile()))
Set(Name, Value) {
	global
	%Name% := Value
}

; Its stages.
Staged(Work := () => 0, Rest*) => (BootProfile_StageBegin("st"), Work(), BootProfile_StageEnd("st", Rest*), BootProfile_StageSummary() . " open '" . BootProfile_OpenStageNames() . "'")
Play("stage", () => Staged(() => Later(5.25))), Play("stage told", () => Staged(, "3 files")), Play("stage never open", () => BootProfile_StageEnd("st")), Play("stage without processor", () => Staged(() => Later(5, -1))), Play("stage whose processor is found", () => (Clocks.Cpu := -1, Staged(() => (Clocks.Wall += 5, Clocks.Cpu := 3)))), Play("stage at zero", () => (Clocks.Cpu := 0, Staged()))
Menued(Wait) => (BootProfile_MenuNavigation(true), Later(Wait), BootProfile_MenuNavigation(false))
Play("stage beside a menu", () => Staged(() => (Later(1), Menued(3.5), Later(2)))), Play("stage after a menu", () => (Menued(9), Staged(() => Later(2)))), Play("stage in a menu", () => (BootProfile_MenuNavigation(true), Later(4), Staged(() => Later(2)))), Play("stage shorter than its menu", () => Staged(() => (Later(1), _BootProfileMenuClock().CompletedMs += 50))), Play("stage whose menu is gone", () => (Menued(9), Staged(() => _BootProfileMenuClock().CompletedMs := 0)))
Step(Name := "a", Stage := "st") => BootProfile_Step(Stage, Name)
Play("steps", () => Staged(() => (Later(1), Step(), Later(2, 2), Step("b")))), Play("steps of a stage never open", Step), Play("steps without processor", () => Staged(() => (Later(1, -1), Step(), Later(1, -1), Step("b")))), Play("steps, processor found", () => Staged(() => (Later(1, -1), Step(), Clocks.Cpu := 2, Step("b")))), Play("steps at zero", () => (Clocks.Cpu := 0, Staged(Step))), Play("steps of a stage begun again", () => (Staged(() => (Later(1), Step())), Later(4), Staged(() => (Later(1), Step()))))
Play("stages", () => (Staged(), BootProfile_StageBegin("b b"), BootProfile_StageBegin("c"), Text := BootProfile_OpenStageNames(), BootProfile_StageEnd("b b"), Text . " then " . BootProfile_OpenStageNames() . " summary " . BootProfile_StageSummary())), Play("stages of a menu", () => (Row("menu row x"), Row("menu rowx"), Row("Menu row x"), Row("menu row "), BootProfile_StageSummary())), Play("no stage", () => BootProfile_StageSummary() . BootProfile_OpenStageNames())
Row(Name) => (BootProfile_StageBegin(Name), BootProfile_StageEnd(Name))
Play("stage given up", () => (BootProfile_StageBegin("st"), BootProfile_StageAbort("st", "why"), BootProfile_OpenStageNames())), Play("stage given up, never open", () => (BootProfile_StageAbort("st", "why"), "told"))
Play("boot time", BootProfile_TotalBootMs, , true), Play("boot time of a process to come", () => (Clocks.Created := 200010000, BootProfile_TotalBootMs())), Play("boot time at once", () => (Clocks.Created := 200000000, BootProfile_TotalBootMs()))
Play("completed", () => BootProfile_CompletedBootMs() . " " . BootProfile_CompletedBootMs(5) . " " . BootProfile_CompletedBootMs()), Play("completed at once", () => BootProfile_CompletedBootMs(0) . " " . BootProfile_CompletedBootMs()), Play("completed twice", () => (BootProfile_CompletedBootMs(0), BootProfile_CompletedBootMs(5))), Play("completed, forgotten", () => (BootProfile_CompletedBootMs(5), _BootProfileResetForTest(), BootProfile_CompletedBootMs()))
Play("menu", () => (Menued(3), Menued(4), BootProfile_MenuWaitMs())), Play("menu open", () => (Menued(3), BootProfile_MenuNavigation(true), Later(5), BootProfile_MenuWaitMs())), Play("menu twice", () => (BootProfile_MenuNavigation(true), BootProfile_MenuNavigation(true))), Play("menu never open", () => BootProfile_MenuNavigation(false)), Play("menu clock", () => (Clock := BootMenuWaitClock(), Clock.Waiting . Clock.StartedMs . Clock.CompletedMs . Clock.Elapsed(9)))

; The process that takes over.
for Name, Given in Map("source", [false, "a.exe", "s.ahk"], "compiled", [true, "a.exe", "s.exe"], "source beside", [false, "a.exe", "s.ahk", true], "compiled beside", [true, "a.exe", "s.exe", true])
	Play("command, " . Name, ReloadSuccessorCommand.Bind(Given*))
Play("launch", () => ReloadSuccessorLaunch("t", "d", "o"), , true), Play("launch plain", () => ReloadSuccessorLaunch("t", "d")), Play("launch of a word", () => ReloadSuccessorLaunch("t", "d"), Map("run1", "55")), Play("launch of one", () => ReloadSuccessorLaunch("t", "d"), Map("run1", 1)), Play("launch below nothing", () => ReloadSuccessorLaunch("t", "d"), Map("run1", -1))
Play("port", ReloadSuccessorPort), Play("clock", () => Moment(_ReloadSuccessorNow()))
Heir(Given*) => Map("handle", "h", Given*)
Play("alive", () => ReloadSuccessorAlive(Heir()), , true), Play("alive, wait broken", () => ReloadSuccessorAlive(Heir()), Map("wait1", 128)), Play("alive no more", () => (Kept := Heir(), ReloadSuccessorAlive(Kept) . Shown(Kept) . ReloadSuccessorAlive(Kept)), Map("wait1", 0, "wait2", 0)), Play("alive once closed", () => ReloadSuccessorAlive(Heir("close_attempted", true, "close_acknowledged", true))), Play("alive once badly closed", () => ReloadSuccessorAlive(Heir("close_attempted", true))), Play("alive once closed, refused", () => ReloadSuccessorAlive(Heir("close_attempted", true, "close_acknowledged", false)))
Play("end", () => ReloadSuccessorTerminate(Heir()), , true), Play("end once closed", () => ReloadSuccessorTerminate(Heir("close_attempted", true)))
Closed(Given*) => (Kept := Heir(Given*), ReloadSuccessorClose(Kept) . " " . Shown(Kept))
Play("close", Closed, , true, [0, "raise", 2, "1"]), Play("close twice", () => (Kept := Heir(), ReloadSuccessorClose(Kept) . ReloadSuccessorClose(Kept))), Play("close again, refused", () => Closed("close_attempted", true)), Play("close again, granted", () => Closed("close_attempted", true, "close_acknowledged", true))

; The work handed over.
Owner(Name) => () => Story.Ask("start " . Name, 1)
Asked(Reason) => Story.Ask("asked", 1, Reason)
Told(State) => State["stage"] . " '" . State["reason"] . "' owners " . State["owners"].Length . " done " . ReloadTakeOver_IsDone(State) . " keys " . ReloadTakeOver_HasOnlyKeys(State)
Handed(Steps*) {
	State := ReloadTakeOverNew(), Text := ""
	for Step in Steps
		Text .= Shown(Step(State)) . " "
	return Text . Told(State)
}
Prepare(State) => ReloadTakeOver_Prepare(Asked, State)
Work1(State) => ReloadTakeOver_Own(Owner("work"), State)
Keys1(State) => ReloadTakeOver_OwnKeys(Owner("keys"), State)
More(State) => ReloadTakeOver_Own(Owner("more"), State)
Take(State) => ReloadTakeOver("write", State)
TakeKeys(State) => ReloadTakeOver_Keys("typed", State)
Play("hand over nothing", Handed), Play("hand over", () => Handed(Prepare, Work1, Keys1, More, Take), , true), Play("hand over the keys", () => Handed(Prepare, Work1, Keys1, More, TakeKeys), , true), Play("hand over the keys then the rest", () => Handed(Prepare, Work1, Keys1, More, TakeKeys, Take)), Play("hand over twice", () => Handed(Prepare, Work1, Take, Take, TakeKeys)), Play("hand over the keys twice", () => Handed(Prepare, Keys1, TakeKeys, TakeKeys)), Play("hand over unprepared", () => Handed(Work1, Take)), Play("prepare too late", () => Handed(Take, Prepare)), Play("prepare after the keys", () => Handed(TakeKeys, Prepare)), Play("own once done", () => Handed(Take, Work1, Keys1)), Play("own after the keys", () => Handed(TakeKeys, Work1, Keys1)), Play("own while handed over", () => Handed(Prepare, (State) => ReloadTakeOver_Own(() => (Work1(State), Story.Say("nested")), State), Take)), Play("take over while asked", () => Handed((State) => ReloadTakeOver_Prepare((Reason) => (Story.Say("asked"), Story.Say(Take(State) . TakeKeys(State))), State), Take)), Play("take over while the keys are asked", () => Handed((State) => ReloadTakeOver_Prepare((Reason) => (Story.Say("asked"), Story.Say(Take(State) . TakeKeys(State))), State), TakeKeys))
Bound(State, Callback := "cb") => ReloadTakeOver_BindExempt("F1", Callback, "On", "criterion", (Given*) => Story.Ask("hotkey", 1, Listed(Given)), (Given*) => Story.Say("if(" . Listed(Given) . ")"), State)
Listed(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}
Play("bind", () => Handed(Bound), , true), Play("bind, then the keys", () => Handed(Bound, TakeKeys), , true), Play("bind, then all", () => Handed(Bound, Take)), Play("bind once done", () => Handed(Take, Bound)), Play("bind after the keys", () => Handed(TakeKeys, Bound))
Play("this boot", () => (ReloadTakeOver_Prepare(Asked), ReloadTakeOver_Own(Owner("work")), ReloadTakeOver_BeforeWrite("C:\f"), ReloadTakeOver_BeforeWrite("C:\g"), ReloadTakeOver_IsDone() . ReloadTakeOver_HasOnlyKeys()))
ExitApp(0)
