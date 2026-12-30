; tests/fixtures/core/lifecycle/reload_handover_body.ahk

; ==============================================================================
; MODULE: Prepared Reload Stories
; DESCRIPTION:
; Offers the keys, releases them, asks for them and falls back to an ordinary
; reload, over stand-ins of the system and of the owners of the keyboard, with
; each call answering 0, or raising, in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\stories.ahk

class Identifiers {
	class App {
		static NAME := "App"
	}
}
class ConfigLeaf {
	static PREPARED_RELOAD := "prepared_reload"
}
Features := Map("script", Map("prepared_reload", false))
_ConfigFullSaveSettleTerminal(Bundle) => Story.Ask("settle", 1, Bundle)
PLC_WAIT_OBJECT_0 := 0, PLC_SYNCHRONIZE := 0x100000, DRIVER_TAKEOVER_WAIT_MS := 200
PLC_CreateNamedManualResetEvent(Name) => Story.Ask("event", 11, RegExReplace(Name, "^(.*-)" . ProcessExist() . "-\d+$", "$1PID-TICK"))
PLC_CloseNativeHandle(Handle) => Story.Ask("close", 1, Handle)
PLC_SetEventHandle(Handle) => Story.Ask("signal", 1, Handle)
PLC_OpenProcessHandle(Pid, Access) => Story.Ask("process", 21, Pid . "," . Format("{:X}", Access))
PLC_OpenNamedEvent(Name) => Story.Ask("open", 12, Name)
PLC_AskReloadClose(Window) => Story.Ask("ask", 1, Window)
PLC_WaitHandle(Handle, Delay) => Story.Ask("wait", 0x102, Handle . "," . Delay)
PLC_WaitServing(Handles, Delay) {
	Text := ""
	for Handle in Handles
		Text .= Handle . ","
	DllCall("Sleep", "UInt", 30)
	return Story.Ask("serve", 1, Text . Delay)
}
PLC_CurrentProcessIdentity() => Map("created_filetime", 555)
KeyboardHookGuard_Stop() => Story.Ask("guard-stop", 1)
KeyboardHookGuard_AnswerNow() => Story.Ask("answer", 1)
KeyboardHookGuard_KeepHook() => Story.Ask("keep", 1)
KeyboardHookGuard_RemoveHooks() => Story.Ask("remove", 1)
HotstringPrefixWatcherStop() => Story.Ask("watcher-stop", 1)
class HookDispatcher {
	static Stop() => Story.Ask("dispatcher-stop", 1)
}
LLM_NavEventOwner_Stop(Restore, Final) => Story.Ask("navigation-stop", 1, Restore . "," . Final)
BootHotkeyWindowOpen() => Story.Ask("window", 1)
Sleep(Delay) => Story.Ask("sleep", 0, Delay)
AppFoldersRoot() => "ROOT\"
KL_MetricsDirFor(Dir) => Dir . "metrics"
ReloadTakeOver(Reason) => Story.Ask("take-over", 1, Reason)
; The files this boot read: what it was told to keep and what changed since.
class ReloadPreparedFiles {
	Refusal := Story.Said.Get("refusal", "")
	AddFile(Path) => Story.Ask("file", 1, Path)
	AddParsed(Path, Since) => Story.Ask("parsed", 1, StrReplace(Path, A_ScriptDir, "SCRIPT") . "," . Since)
	AddFolder(Path, Except) => Story.Ask("folder", 1, Path . " but " . Except[1] . "," . Except[2])
	Change() => Story.Ask("change", "")
}
ReloadSuccessorCommand(Compiled, Interpreter, Script, Ordinary) => Compiled . "," . (Interpreter == A_AhkPath) . "," . (Script == A_ScriptFullPath) . "," . Ordinary
ReloadSuccessorLaunch(Command, Dir) => Story.Ask("launch", 1, Command . "," . (Dir == A_InitialWorkingDir) . "," . EnvGet("ERGOPTI_RELOAD_FALLBACK"))
ReloadTimingLaunchStamped(Launch, Tick) => (Story.Ask("stamp", 1, Tick), Launch())
ExitApp(Code := 0) {
	Story.Ask("exit", 0, Code)
	throw Error("the program ended")
}
#Include ..\..\..\..\core\lifecycle\engine\reload\handover.ahk

_ReloadInheritedLaunchTick := 4000, _ReloadSuccessorStartTick := 0
Hide(Text) => RegExReplace(StrReplace(StrReplace(Text, ProcessExist() . "|" . A_ScriptHwnd, "ME"), ProcessExist() . "-", "PID-"), "-\d{4,}", "-TICK")
Offer(Held := 0, Settings*) => (ReloadHandoverOffered.Event := Held, Hide(ReloadHandover_Offer("B", Settings*)) . " holds " . ReloadHandoverOffered.Event)
Story.Each("offer", () => Offer(0, true, false), , "^close"), Story.One("offer again", () => Offer(9, true, false)), Story.One("offer again refused", () => Offer(9, true, false), Map("event1", Error("no room")))
Story.One("offer while paused", () => Offer(0, true, true)), Story.One("offer not set", () => Offer()), Story.One("offer unsettled", () => Offer(0, true, false), Map("settle1", "1")), Story.One("offer half settled", () => Offer(0, true, false), Map("settle1", 2))
Features["script"]["prepared_reload"] := true, Story.One("offer by the setting", () => Offer())
Release(Event) => (ReloadHandoverOffered.Event := Event, ReloadHandover_ReleaseKeys())
Story.One("release", () => Release(11)), Story.One("release of nothing", () => Release(0)), Story.One("release with a hook left", () => Release(11), Map("remove1", 0)), Story.One("release not signaled", () => Release(11), Map("signal1", 0))

Take(Text) {
	ReloadHandoverPrepared.Offer := 0, EnvSet("ERGOPTI_RELOAD_OFFER", Text), Taken := ReloadHandover_TakeInherited(), Found := ReloadHandoverPrepared.Offer
	return Taken . " <" . EnvGet("ERGOPTI_RELOAD_OFFER") . "> " . (Found is Map ? Found["pid"] . "," . Found["hwnd"] . "," . Found["event"] : Found)
}
Name := "Local\AppKeysReleased-12-34"
Story.One("take", () => Take("12|34|" . Name)), Story.One("take nothing", () => Take("")), Story.One("take a longest offer", () => Take("1234567890|1234567890123456789|" . Name))
for Text in ["x", "0|34|" . Name, "12|0|" . Name, "12345678901|34|" . Name, "12|34|Local\OtherReleased-12-34", "12|34|local\AppKeysReleased-12-34", "12|34|x" . Name, "12|34|" . Name . "x", "12|34|Local\AppKeysReleased--34"]
	Story.One("take " . A_Index . " unfit", Take.Bind(Text))
Prepare() => (ReloadHandoverPrepared.Offer := Map("pid", 12, "hwnd", 34, "event", Name), ReloadHandoverPrepared.Files := [])
Keep(Work, Offered := true) => (Prepare(), Offered ? 0 : ReloadHandoverPrepared.Offer := 0, Work(), ReloadHandoverPrepared.Files.Length)
Files := () => ReloadHandover_KeepFiles("C:\cfg\", "D:\logs")
Story.One("keep the locator", () => Keep(() => ReloadHandover_KeepLocator("C:\paths.toml"))), Story.One("keep the locator of nothing", () => Keep(() => ReloadHandover_KeepLocator("C:\paths.toml"), false))
Story.One("keep the files", () => Keep(Files)), Story.One("keep the files of nothing", () => Keep(Files, false)), Story.One("keep too many files", () => Keep(Files), Map("refusal", "too many"))

Ask(Count := 2) {
	global _ReloadSuccessorStartTick := 0
	Prepare()
	loop Count
		ReloadHandoverPrepared.Files.Push(ReloadPreparedFiles())
	ReloadHandover_Ask("ready")
	return "asked " . (A_TickCount - _ReloadSuccessorStartTick < 5000)
}
; The wait goes on for at most the time a driver may take to release its keys.
Quiet(Text) => RegExReplace(RegExReplace(Text, "( wait\(12,0\) wait\(21,0\) serve\(12,21,200\)){3,}", " (again and again)"), "after \d{1,5} ms", "after N ms")
class Asked {
	static Tell(Label, Said := 0, Count := 2) {
		Story.Reset(Said)
		try Answer := Ask(Count)
		catch as Err
			Answer := "raised " . Err.Message
		FileAppend(Label . ": " . Answer . " <" . EnvGet("ERGOPTI_RELOAD_FALLBACK") . "> |" . Quiet(Story.Trace) . "`n", A_Args[1], "UTF-8-RAW")
	}
}
Asked.Tell("ask", Map("wait3", 0)), Asked.Tell("ask, ended", Map("wait2", 0)), Asked.Tell("ask, never answered"), Asked.Tell("ask, no process", Map("process1", 0))
Asked.Tell("ask, first file changed", Map("wait1", 0, "change1", "a changed")), Asked.Tell("ask, second file changed", Map("wait1", 0, "change2", "b changed")), Asked.Tell("ask, both changed", Map("wait1", 0, "change1", "a changed", "change2", "b changed"))
Asked.Tell("ask, no file kept", Map("wait1", 0), 0), Asked.Tell("ask, window lost", Map("ask1", Error("no window")))
Await(Released, Ended, Times) {
	Next(List) => List.Length > 1 ? List.RemoveAt(1) : List[1]
	return "<" . ReloadHandover_Await(Map("released", () => Next(Released), "ended", () => Next(Ended), "pause", () => Story.Say("pause"), "now", () => Next(Times)), 100) . ">"
}
Story.One("await the end of the time", () => Await([0], [0], [5, 104, 105])), Story.One("await a release", () => Await([0, 1], [0], [5])), Story.One("await an end", () => Await([0], [0, 1], [5]))
Report(Text) => (EnvSet("ERGOPTI_RELOAD_FALLBACK", Text), ReloadHandover_ReportFallback(), "<" . EnvGet("ERGOPTI_RELOAD_FALLBACK") . ">")
Story.One("report", () => Report("a reason")), Story.One("report nothing", () => Report(""))
Story.One("launch raised", () => ReloadHandover_LaunchWith("ERGOPTI_RELOAD_FALLBACK", "x", () => Story.Ask("launch", 1)), Map("launch1", Error("no launch"))), Story.One("after it", () => "<" . EnvGet("ERGOPTI_RELOAD_FALLBACK") . ">")
