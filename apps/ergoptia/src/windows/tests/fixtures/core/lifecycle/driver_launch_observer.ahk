; tests/fixtures/core/lifecycle/driver_launch_observer.ahk

; ==============================================================================
; MODULE: Driver Launch Observer
; DESCRIPTION:
; Loaded before the shipped entry with AutoHotkey's /include, it lets a test start
; the real driver without starting a driver: the locks keep Windows' own behavior
; under private names, so a driver this user runs is never met, the waits are
; short, the message box is written down instead of shown, and the launch ends
; where the driver would start preparing. There it can first call functions only
; the entry holds, their neighbors in the driver watched in their place.
; ==============================================================================

; The test reads the file meanwhile: FileAppend is refused beside any reader, and refuses them.
_DLO_Say(Text) => FileOpen(EnvGet("ERGOPTI_LAUNCH_TEST_OUT"), "a", "UTF-8-RAW").Write(Text . "`n")

; AutoHotkey's own box would wait for a click until the test gives up, and say nothing to it.
_DLO_Uncaught(Err, *) {
	_DLO_Say("uncaught " . Err.Message)
	ExitApp(1)
}

_DLO_Address(Name) => DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "kernel32", "Ptr"), "AStr", Name, "Ptr")

_DLO_Watch() {
	Create := _DLO_Address("CreateMutexW"), Wait := _DLO_Address("WaitForSingleObject")
	Failing := EnvGet("ERGOPTI_LAUNCH_TEST_FAILS")
	Native(This, Function, Args*) {
		if Function == Create {
			_DLO_Say("lock " . Args[6])
			if Failing == "create"
				return 0
			Args[6] .= EnvGet("ERGOPTI_LAUNCH_TEST_SUFFIX")
		} else if Function == Wait && Failing == "wait"
			return 0xFFFFFFFF
		return Func.Prototype.Call.Call(This, Function, Args*)
	}
	Limit(This, Section, Name) => InStr(Name, "_ms")
		? (Name == "second_launch_poll_ms" ? 50 : 750) : Func.Prototype.Call.Call(This, Section, Name)
	Serving(This, Handles, Ms) {
		static Told := false
		if !Told
			_DLO_Say("waiting suspended=" . A_IsSuspended)
		Told := true
		return Func.Prototype.Call.Call(This, Handles, Ms)
	}
	Box(This, Text, Title, Options) {
		_DLO_Say("box suspended=" . A_IsSuspended . " " . Options . " " . StrReplace(Text, "`n", " "))
		return EnvGet("ERGOPTI_LAUNCH_TEST_ANSWER")
	}
	; The first step of the boot takes the locks; the rest of it is not wanted here.
	Boot(This, Args*) {
		Func.Prototype.Call.Call(This, Args*)
		_DLO_Say("boots suspended=" . A_IsSuspended)
		Story := EnvGet("ERGOPTI_LAUNCH_TEST_STORY")
		if Story != ""
			try _DLO_Stories[Story].Call()
			catch as Err
				_DLO_Say("error " . Err.Message)
		ExitApp(77)
	}
	OnError(_DLO_Uncaught)
	DllCall.DefineProp("Call", { call: Native })
	RegistryEarlyGet.DefineProp("Call", { call: Limit })
	PLC_WaitServing.DefineProp("Call", { call: Serving })
	Ui_MsgBox.DefineProp("Call", { call: Box })
	SecondLaunch_Relaunch.DefineProp("Call", { call: (*) => _DLO_Say("again") })
	ReloadTakeOver.DefineProp("Call", { call: Boot })
}

; Replaces shipped functions; each call is written down with its plain arguments.
_DLO_Neighbors(Answers) {
	for Name, Answer in Answers
		%Name%.DefineProp("Call", { call: Watched.Bind(Name, Answer) })
	Watched(Name, Answer, This, Args*) {
		Line := Name
		for Index, Arg in Args
			if IsSet(Arg)
				Line .= " " . (IsObject(Arg) ? Type(Arg) : Arg)
		_DLO_Say(Line)
		return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
	}
}

_DLO_Crash() {
	throw Error("the planted error")
}

; Called by Windows, where the story's catch does not reach.
_DLO_CrashOutside() => DllCall(CallbackCreate(_DLO_Crash, , 0))

_DLO_LayoutPoll() {
	Port := 0
	_DLO_Neighbors(Map("MF_ShouldFilter", true, "GetForegroundKeyboardLayout", 0x40C, "AltGrFamilyFollow", 0,
		"SIHO_HasActive", false, "LayoutPollTick", (Args*) => Port := Args[8], "ReloadPreservingSuspend", 0,
		"NumberRowLayoutObserved", (Hkl, Rebuild) => Rebuild.Call(), "RebuildTrayMenu", 0))
	CheckKeyboardLayoutChange()
	Port["reload"].Call((*) => 0)
	Port["number_row"].Call(0x40C)
	_DLO_Say("clock " . (Port["now"].Call() <= A_TickCount))
}

_DLO_PersonalFile() {
	Dir := EnvGet("LOCALAPPDATA"), Path := Dir . "\new\deeper\personal.ahk"
	_DLO_Neighbors(Map("LoggerWarn", 0, "LoggerInfo", 0, "LoggerError", 0))
	Seen := []
	; The write stands for a file another program creates in the same moment.
	Other(Stage, Target, *) {
		Seen.Push(A_IsCritical)
		FileAppend("MsgBox('mine')", Target, "UTF-8-RAW")
		return 0
	}
	; The driver's own folder is refused: the stub it keeps there is this machine's.
	Write(Stage, Content) => InStr(Stage, Dir) == 1 ? FSWriteDurable(Stage, Content) : 0
	Critical("On")
	EnsurePersonalShortcutsFile(Path, false, Write, Other)
	_DLO_Say("critical during=" . Seen[1] . " after=" . (A_IsCritical ? 1 : 0))
	Critical("Off")
	_DLO_Say("kept " . FileRead(Path, "UTF-8"))
	_DLO_Say("empty path " . EnsurePersonalShortcutsFile("", false))
}

_DLO_SaveRefused() {
	global CONFIG_FULL_SAVE_BOOT_DELAY_MS := 1
	_DLO_Neighbors(Map("_ConfigWriteTerminalIsActive", false, "ConfigFullStateCanPersist", true, "_ConfigQueueFullSave", false,
		"ConfigReportPersistenceFailure", 0))
	_DriverQueueBootFullSave()
}

_DLO_HookRefused() {
	HookDispatcher.DefineProp("Start", { call: (*) => false })
	_DLO_Neighbors(Map("BootProfile_StageBegin", 0, "BootProfile_StageEnd", 0, "LoggerError", 0))
	_DriverStartKeyboardHook()
	_DLO_Say("the boot went on")
}

; Long enough that its reader comes back many times.
_DLO_Chatter() {
	loop 4000
		_DLO_Say("chatter")
}

global _DLO_Stories := Map("chatter", _DLO_Chatter, "crash", _DLO_CrashOutside, "poll", _DLO_LayoutPoll, "personal", _DLO_PersonalFile, "save", _DLO_SaveRefused, "hook", _DLO_HookRefused)
_DLO_Watch()
