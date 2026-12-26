; tests/fixtures/core/lifecycle/former_name_body.ahk

; ==============================================================================
; MODULE: Moves From The Former Name
; DESCRIPTION:
; Moves a copy that runs under the former executable name to the current one, and
; removes the former file, over stand-ins of the files, of the shortcuts and of
; the system, with each call answering 0, or raising, in turn. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

class Identifiers {
	class App {
		static EXE := "App.exe"
	}
}
; What this run cannot know in advance.
Tidy(Text) => StrReplace(StrReplace(StrReplace(StrReplace(Text, A_ScriptDir, "HERE"), A_ScriptName, "FORMER"), "." . ProcessExist() . ".", ".PID."), A_AppData, "ROAMING")
; The shortcuts of each folder: target, folder, arguments, text, icon and its number.
class Links {
	static All := Map()
	static Reset() => this.All := Map("Startup\Former.lnk", ["FORMER"], "Startup\mine.lnk", ["FORMER"], "Startup\other.lnk", ["other.exe"], "Startup\args.lnk", ["FORMER", "", "-x"], "Startup\note.txt", ["FORMER"],
		"SendTo\a.lnk", ["FORMER", "D:\", "--app a", "A", "FORMER", 3], "SendTo\b.lnk", ["FORMER", "D:\", "--app b", "B"], "SendTo\c.lnk", ["other.exe"], "SendTo\d.lnk", ["FORMER", "", "", "", "d.ico", 1])
	static Shown(Path) => InStr(Path, "SendTo") ? RegExReplace(Path, "^.*SendTo", "SendTo") : RegExReplace(Path, "^.*\\(?=[^\\]*$)", "Startup\")
}
FSListDirectoryStrict(Folder) {
	Found := [], Kind := InStr(Folder, "SendTo") ? "SendTo\" : "Startup\", Story.Ask("list", 1, Tidy(Folder == A_Startup ? "STARTUP" : Folder))
	for Path in Links.All.Clone()
		if InStr(Path, Kind) == 1
			Found.Push(Folder . "\" . SubStr(Path, StrLen(Kind) + 1))
	return Found
}
FileGetShortcut(Path, &Target := "", &Dir := "", &Arguments := "", &Text := "", &Icon := "", &Number := "") {
	Row := Links.All[Links.Shown(Path)], Field(Rank) => Row.Length >= Rank ? Row[Rank] : ""
	Target := Field(1), Dir := Field(2), Arguments := Field(3), Text := Field(4), Icon := Field(5), Number := Field(6)
}
FileCreateShortcut(Target, Path, Dir := "", Arguments := "", Text := "", Icon := "none", Key := "", Number := "none") {
	Story.Ask("shortcut", 1, Tidy(Links.Shown(Path) . "=" . Target . "," . Dir . "," . Arguments . "," . Text . "," . Icon . "," . Number))
	if !Story.Said.Has("lost")
		Links.All[Links.Shown(Path)] := [Target, Dir, Arguments]
}
_StartupExecutablePath(Path) => Path == A_ScriptFullPath ? "FORMER" : Path
_StartupShortcutTargetMatches(Target, Expected) => Target == Expected
StartupShortcutDescription() => "DESCRIPTION"
StartupShortcutOwned(Path, Target, Arguments, Dir) => Story.Ask("owned", 1, Tidy(Links.Shown(Path) . "," . Target . "," . Arguments . "," . Dir))
SetStartupShortcut(Enabled, Path, Target, Arguments, Dir) => Story.Ask("login", 1, Tidy(Enabled . "," . Links.Shown(Path) . "," . Target . "," . Arguments . "," . Dir))
StartupLinkName() => "App.lnk"
_StartupReadApproval(Name) => Story.Ask("approval", "0300", Name)
StartupApprovalEnabled(State) => Story.Ask("known", 1, State)
RegWrite(Value, Type, Key, Name) => Story.Ask("write", 1, Value . "," . Type . "," . Key . "," . Name)
RegDelete(Key, Name) => Story.Ask("unwrite", 1, Key . "," . Name)
DirExist(Path) => Story.Ask("folder", 1, Tidy(Path)) ? "D" : ""
FileExist(Path) => Story.Ask("exists", 0, Tidy(Path)) ? "A" : ""
FileGetVersion(Path) => Story.Ask("version", "2.0", Tidy(Path))
FSSameBytes(A, B) => Story.Ask("same", 0)
FSDelete(Path) => Story.Ask("delete", 1, InStr(Path, ".lnk") ? Links.Shown(Path) : Tidy(Path))
FSCopyCreateVerified(Source, Target) => Story.Ask("copy", 1, Tidy(Source . "," . Target))
FSAtomicMoveReplace(Source, Target, &Code := 0) => (Code := 5, Story.Ask("move", 1, Tidy(Source . "," . Target)))
ReloadSuccessorLaunch(Command, Dir) => Story.Ask("launch", 7, Tidy(Command . "," . Dir . ",") . Tidy(EnvGet("RETIRE")) . "," . (EnvGet("PARENT") == String(ProcessExist())))
ReloadSuccessorClose(Successor) => Story.Ask("close", 1, Successor)
LifecycleNoteExitRequester(Who) => Story.Ask("note", 1, Who)
ExitApp(Code := 0) => Story.Ask("exit", 0, Code)
TimerArmOneShotMs(Work, Delay) => Story.Ask("arm", 1, (Work is BoundFunc ? "again" : Work.Name) . "," . Delay)
PLC_OpenProcessHandle(Pid, Access) => Story.Ask("process", 21, Pid . "," . Format("{:X}", Access))
PLC_WaitHandle(Handle, Delay) => Story.Ask("wait", 0, Handle . "," . Delay)
PLC_CloseNativeHandle(Handle) => Story.Ask("closed", 1, Handle)
#Include ..\..\..\..\core\lifecycle\engine\legacy_exe_rename.ahk

FileAppend("attempts at first: " . _LegacyRenameRetireAttempts . "`n", A_Args[1], "UTF-8-RAW")
; This script plays the executable under its former name.
LEGACY_EXE_NAME := A_ScriptName, LEGACY_RENAME_RETIRE_ENV := "RETIRE", LEGACY_RENAME_PARENT_ENV := "PARENT"
LEGACY_RENAME_HANDOFF_DELAY_MS := 5000, LEGACY_RENAME_PARENT_WAIT_MS := 700, LEGACY_RENAME_DELETE_ATTEMPTS := 3, LEGACY_RENAME_DELETE_RETRY_MS := 40
; The shortcut the former releases made has a name of its own.
LegacyRename_StartupLinkName.DefineProp("Call", {call: (*) => "Former.lnk"})
Story.Tidy := Tidy
Tick() {
	Links.Reset(), LegacyRename_HandoffTick()
	return "done"
}
Story.Each("move", Tick, , "^(version\d|list\d|exists\d|same1|close1|note1|exit1|known1)$")
Story.One("move over the same", Tick, Map("exists1", 1, "same1", 1), "I<'"), Story.One("move over a newer", Tick, Map("exists1", 1, "version2", "2.1"), "I<'"), Story.One("move over an older", Tick, Map("exists1", 1, "version2", "1.9"), "version")
Story.One("move over an unreadable one", Tick, Map("exists1", 1, "version2", Error("no version")), "version"), Story.One("move with a stale stage", Tick, Map("exists2", 1), "delete"), Story.One("move with a stage kept", Tick, Map("exists2", 1, "delete1", 0), "delete")
Story.One("move without an approval", Tick, Map("approval1", ""), "approval"), Story.One("move with a handle kept", Tick, Map("close1", 0), "launch"), Story.One("move with a shortcut kept", Tick, Map("lost", 1), "folder")
Suspend(true), Story.One("move while paused", Tick), Suspend(false)
_UpdaterDownloadInProgress := true, Story.One("move while downloading", Tick), _UpdaterDownloadInProgress := false
FileAppend("inherited after the launch: <" . EnvGet("RETIRE") . EnvGet("PARENT") . ">`n", A_Args[1], "UTF-8-RAW")

Take(Path, Pid) {
	EnvSet("RETIRE", Path), EnvSet("PARENT", Pid), Found := LegacyRename_TakeInheritedRetire(&Outcome)
	return Tidy(Found) . " <" . Tidy(Outcome) . "> left <" . EnvGet("RETIRE") . EnvGet("PARENT") . ">"
}
Story.One("take from this name", () => Take(A_ScriptFullPath, "12")), Story.One("take nothing", () => Take("", ""))
Identifiers.App.EXE := A_ScriptName, LEGACY_EXE_NAME := "Old.exe", Old := A_ScriptDir . "\Old.exe"
Story.Each("take", () => Take(Old, "12")), Story.One("take, still running", () => Take(Old, "12"), Map("wait1", 0x102)), Story.One("take another folder", () => Take("C:\Old.exe", "12"))
for Pid in ["", "0", "x", "12345678901", "1234567890"]
	Story.One("take process " . Pid, Take.Bind(Old, Pid))
Poll(Before) {
	global _LegacyRenameRetireAttempts := Before
	_LegacyRenameRetirePoll("C:\Old.exe")
	return _LegacyRenameRetireAttempts
}
Story.One("removed", () => Poll(0)), Story.One("locked", () => Poll(0), Map("delete1", 0)), Story.One("locked again", () => Poll(1), Map("exists1", 1)), Story.One("locked for good", () => Poll(2), Map("delete1", 0))
Arm(Path, Outcome) => (LegacyRename_ArmAfterReady(Path, Outcome), "ready")
Story.One("ready", () => Arm("", "")), Story.One("ready to remove", () => Arm("C:\Old.exe", "the former copy exited")), Story.One("ready, refused", () => Arm("", "refused: why"))
LEGACY_EXE_NAME := A_ScriptName, Story.One("ready under the former name", () => Arm("", ""))
for Path in ["", 5, "C:\" . A_ScriptName, "C:\x.exe", StrUpper(A_ScriptName)]
	FileAppend("former " . A_Index . ": " . LegacyRename_IsLegacyExe(Path) . "`n", A_Args[1], "UTF-8-RAW")
Story.One("move of another", () => LegacyRename_Handoff({Exe: "C:\x.exe"}))
