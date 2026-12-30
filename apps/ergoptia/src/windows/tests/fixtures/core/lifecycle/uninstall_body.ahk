; tests/fixtures/core/lifecycle/uninstall_body.ahk

; ==============================================================================
; MODULE: Removal Stories
; DESCRIPTION:
; Asks for the removal of the application, authorizes it and gives it up, over
; stand-ins of the system and of the dialogs, with each call answering 0, or
; raising, in turn. Nothing is removed. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

; Handles of their own: 11 is the readiness event, 12 the authorization, 13 this process, 21 the worker, 22 its thread.
PLC_CreateNamedManualResetEvent(Name) => Story.Ask("event", InStr(Name, "Ready") ? 11 : 12, Name)
PLC_OpenCurrentProcessHandle(Access) => Story.Ask("parent", 13, Format("{:X}", Access))
PLC_CloseNativeHandle(Handle) => Story.Ask("close", 1, Handle)
PLC_TerminateProcessHandle(Handle) => Story.Ask("terminate", 1, Handle)
PLC_WaitHandle(Handle, Delay) => Story.Ask("wait", Handle == 11 ? 0 : Handle ? 0x102 : 0xFFFFFFFF, Handle . "," . Delay)
PLC_SetEventHandle(Handle) => Story.Ask("signal", 1, Handle)
PLC_ResumeThreadHandle(Handle) => Map("Value", Story.Ask("resume", 1, Handle))
PLC_CreateProcessWithInheritedHandles(Program, Command, Flags, Startup, Info) {
	Zeros := 0
	loop Startup.Size - 4
		Zeros += NumGet(Startup, A_Index + 3, "UChar")
	Story.Ask("create", 1, Program . ",<" . StrGet(Command, "UTF-16") . ">," . Format("{:X}", Flags) . "," . Startup.Size . "/" . NumGet(Startup, 0, "UInt") . "/" . Zeros . "," . Info.Size . "/" . NumGet(Info, 0, "Int64") . "/" . NumGet(Info, 8, "Int64"))
	NumPut("Ptr", 21, "Ptr", 22, Info)
}
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Types := ""
	loop Parts.Length
		Types .= Mod(A_Index, 2) ? Parts[A_Index] . " " : (Parts[A_Index] is Buffer ? "[" . Parts[A_Index].Size . "]" : Parts[A_Index]) . " "
	Status := Story.Ask("random", 0, Target . " " . Trim(Types) . " " . Phase())
	loop 16
		NumPut("UChar", 0x0A + A_Index, Parts[4], A_Index - 1)
	return Status
}
FSExists(Path) => Story.Ask("exists", 1, Path)
FSReadBytesStrict(Path) => Story.Ask("read", 1, Path == A_ScriptFullPath ? "itself" : Path)
CryptoSha256Bytes(Bytes) => Story.Ask("digest", Format("{:064}", 9))
AppFoldersRoot() => Story.Ask("root", "C:\App\")
LoggerLogsDir() => Story.Ask("logs", "D:/logs/")
AppDirsFolderName() => "App"
AppDirsMigrationFormerFolderNames() => ["Old", "Older"]
Updater_IsLocalSource() => Story.Ask("source", 0)
_Updater_PowerShellPath() => "ps.exe"
_Updater_QuoteCreateProcessArg(Text) => StrReplace(Text, A_ScriptFullPath, "ITSELF")
ShellRunner_WinPsArgv(First, Rest*) => (First.Push(Rest*), First)
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", InStr(Text, "erase_question") ? "No" : "Yes", Text . "," . Title . "," . Options . "," . Phase())
Phase() => UninstallState().Has("Owner") ? "phase " . UninstallState()["Owner"]["Phase"] : "no owner"
LifecycleNoteExitRequester(Who) => Story.Ask("note", 1, Who)
ExitApp(Code := 0) => Story.Ask("exit", 0, "phase " . UninstallState()["Owner"]["Phase"])
Sleep(Delay) => Story.Ask("sleep", 0, Delay)
#Include ..\..\..\..\core\lifecycle\engine\shutdown\uninstall.ahk

_VendorDir := "V:\vendor", _ConfigDir := "C:\App\config"
; What the pending removal still holds.
Left() {
	State := UninstallState()
	if !State.Has("Owner")
		return "nothing pending"
	Text := "pending"
	for Name, Value in State["Owner"]
		Text .= "," . Name . "=" . (Value is Buffer ? NumGet(Value, 0, "Ptr") . "/" . NumGet(Value, 8, "Ptr") : Value)
	return Text
}
Asked(Pending := 0) => (UninstallState().Clear(), Pending ? UninstallState()["Owner"] := Pending : 0, Answer := ShowUninstallErgopti(), Answer . ", " . Left())
Holder(Phase := "Ready", Process := 21) {
	Info := Buffer(24, 0), NumPut("Ptr", Process, "Ptr", 22, Info)
	return Map("Phase", Phase, "ProcessInfo", Info, "Parent", 13, "Ready", 11, "Commit", 12)
}
Commit(Owner, Reason := "Exit") {
	UninstallState().Clear()
	if Owner
		UninstallState()["Owner"] := Owner
	Answer := UninstallCommit(Reason), Rest := Owner is Map ? " owner " . Owner["Parent"] . Owner["Ready"] . Owner["Commit"] . " " . NumGet(Owner["ProcessInfo"], 0, "Ptr") . "/" . NumGet(Owner["ProcessInfo"], 8, "Ptr") : ""
	return Answer . ", " . Left() . Rest
}
Story.Each("kept", Asked, , "^(source1|read1|root1|logs1|note1|event\d|random1|create1|resume1|wait1|close\d|box3)$")
Story.One("erased", Asked, Map("box2", "Yes"), "I|create"), Story.One("cancelled", Asked, Map("box2", "Cancel"), "close"), Story.One("asked twice", Asked.Bind(Map("Phase", "Confirming")))
; A question that fails, then a second click, which the user answers « No ».
Story.One("asked again after a question that failed", () => (Asked(), ShowUninstallErgopti() . ", " . Left()), Map("box1", Error("no dialog"), "box3", "No"), "box")
Story.One("no random number", Asked, Map("random1", 1), "close"), Story.One("a longer digest", Asked, Map("digest1", Format("{:065}", 9)), "close"), Story.One("no root", Asked, Map("root1", "\"), "close"), Story.One("no logs", Asked, Map("logs1", "/"), "close")
Story.One("the worker is not resumed", Asked, Map("resume1", 0xFFFFFFFF), "resume"), Story.One("the worker ends early", Asked, Map("wait1", 0x102, "wait2", 0), "resume"), Story.One("the worker is slow", Asked, Map("wait1", 0x102), "resume")
; Another part of the program revokes the removal while it is prepared.
Revoked(Call) {
	Previous := Story.Ask, Seen := false
	Story.DefineProp("Ask", {call: (Self, Name, Rest*) => (Value := Previous(Self, Name, Rest*), Name == Call && !Seen ? (Seen := true, UninstallCancel()) : 0, Value)})
	try return Asked()
	finally Story.DefineProp("Ask", {call: Previous})
}
for Call in ["root", "box", "create", "resume", "exit"]
	Story.One("revoked at " . Call, Revoked.Bind(Call), , "I|resume|note")

; Another removal takes the place of this one during a call, which answers Answer or raises it.
Taken(Answer) => (UninstallState()["Owner"] := Map("Phase", "another"), Answer is Error ? Raised(Answer) : Answer)
Raised(Err) {
	throw Err
}
for Name, Answer in Map("read1", Error("held"), "root1", "\", "box1 ", Error("held"), "box1", "No", "box2", "Cancel", "box2 ", "No")
	Story.One("taken over at " . Name . (Answer is Error ? "" : " <" . Answer . ">"), Asked, Map(Trim(Name), Taken.Bind(Answer)))
Story.One("a local version", Asked, Map("source1", 1))
Story.Each("commit", () => Commit(Holder()), , "^close\d$")
Story.One("commit of nothing", () => Commit(0)), Story.One("commit for a reload", () => Commit(Holder(), "Reload")), Story.One("commit too soon", () => Commit(Holder("Preparing"))), Story.One("commit without a phase", () => Commit((Owner := Holder(), Owner.Delete("Phase"), Owner)))
Story.One("commit after the worker ended", () => Commit(Holder()), Map("wait1", 0))
Cancel(Owner) => (UninstallState().Clear(), Owner ? UninstallState()["Owner"] := Owner : 0, UninstallCancel(), Left())
Story.Each("cancel", () => Cancel(Holder()), , "^close\d$"), Story.One("cancel of nothing", () => Cancel(0)), Story.One("cancel before the worker", () => Cancel(Map("Phase", "Confirming"))), Story.One("cancel without a process", () => Cancel(Holder("Ready", 0)))
for Row in [["C:\App", "C:\App\config", "D:\logs"], ["C:\App\", "D:/Config/", "d:\config"], ["C:\App", "C:\Apple", "c:\app"], ["C:\App", "C:\APP\x", "E:\l"]] {
	Found := UninstallDataLocations(Row*), Text := Found["Config"] . "," . Found["Logs"] . "," . Found["Internal"] . ":"
	for Folder in Found["Folders"]
		Text .= " " . Folder
	FileAppend("folders " . A_Index . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
}
; Ten seconds, looked at every 20 ms; a readiness revoked while it is waited for is no readiness.
Await(Times, Waits, Owner := Map("Ready", 11)) {
	Story.Reset(), Clock := () => Times.Length > 1 ? Times.RemoveAt(1) : Times[1], Info := Buffer(24, 0), NumPut("Ptr", 21, Info)
	Wait := (Handle, Delay) => (Story.Say("wait " . Handle . "," . Delay), Answer := Waits.RemoveAt(1), Answer == "revoked" ? (Owner["Ready"] := 0, 0) : Answer)
	return _UninstallAwaitReady(Owner, Info, Clock, Wait, (Delay) => Story.Say("nap " . Delay))
}
Story.One("await", () => Await([0], [0])), Story.One("await twice", () => Await([5, 10005], [0x102, 0x102, 0])), Story.One("await too long", () => Await([5, 10006], [0x102, 0x102]))
Story.One("await an ended worker", () => Await([5], [0x102, 0])), Story.One("await a revoked readiness", () => Await([5], ["revoked"])), Story.One("await no readiness", () => Await([5], [0], Map()))
