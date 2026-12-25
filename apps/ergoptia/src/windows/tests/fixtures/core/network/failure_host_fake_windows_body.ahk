; tests/fixtures/core/network/failure_host_fake_windows_body.ahk

; ==============================================================================
; MODULE: Failure Host Over A Fake Windows
; DESCRIPTION:
; The production ports of the network failure host over a stand-in of the programs
; it opens, the registry, the file attributes and the dialogs: nothing opens, and
; what would is recorded. The shared failure policy is the real one. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off

class FailOs {
	static Trace := "", Attributes := Map(), Protocol := ""
	static Note(Text) => this.Trace .= " " . StrReplace(Text, A_WinDir, "windows")
	static Reset() {
		this.Trace := "", this.Protocol := ""
		this.Attributes := Map("C:\today.log", "A", "C:\out", "D", A_WinDir . "\System32\notepad.exe", "A", A_WinDir . "\explorer.exe", "A")
	}
}
Run(Target) {
	FailOs.Note("run " . Target)
	if InStr(Target, "broken")
		throw Error("nothing opens it")
}
RegRead(Key, Name) {
	FailOs.Note("registry " . Key . " " . Name)
	if FailOs.Protocol == "absent"
		throw OSError(2)
	return FailOs.Protocol
}
FileGetAttrib(Path) {
	FailOs.Note("attributes " . Path)
	if !FailOs.Attributes.Has(Path)
		throw OSError(2)
	return FailOs.Attributes[Path]
}
Ui_MsgBox(Text, Title, Options) => FailOs.Note("dialog <" . Text . "> <" . Title . "> <" . Options . ">")
t(Key) => Key
LoggerWarn(Source, Text) => FailOs.Note("warning [" . Source . "] " . Text)
LoggerError(Source, Text) => FailOs.Note("error [" . Source . "] " . Text)
LoggerTodayLogPath() => "C:\today.log"
I18nFillProductNames(Text) => Text
class CurlAsyncRequest {
}

#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\..\_shared\core\network\data\failure.ahk
#Include ..\..\..\..\core\network\adapters\failure_host.ahk
#Include ..\..\..\..\core\network\engine\external_url_policy.ahk

global _SharedDir := A_ScriptDir . "\..\..\..\..\..\_shared"

FHW_Tell(Label, Work) {
	try Answer := "<" . Work.Call() . ">"
	catch as Err
		Answer := Type(Err) . ": " . Err.Message
	FileAppend(Label . ": " . Answer . RegExReplace(FailOs.Trace, "^(?=.)", " |") . "`n", A_Args[1], "UTF-8-RAW")
	FailOs.Reset()
}
FHW_Live(*) => true
FHW_Ids(Actions) {
	Text := ""
	for Action in Actions
		Text .= (Text == "" ? "" : ",") . Action["id"]
	return Text
}
FHW_Offered(Folder := 0) => FHW_Ids(ManagedNetworkFailureWindows_CurrentActions("disk", FHW_Live, 0, Folder)) . "+"
	. FHW_Ids(ManagedNetworkFailureWindows_CurrentActions("proxy", FHW_Live, 0, Folder))
FHW_Paused(Work) {
	Suspend(true)
	try return Work.Call()
	finally Suspend(false)
}
FHW_With(Changes, Work) {
	for Name, Value in Changes
		FailOs.%Name% := Value
	return Work.Call()
}
FHW_Attributes(Value, Work) {
	FailOs.Attributes["C:\x"] := Value
	return Work.Call("C:\x")
}
FailOs.Reset()

; ---- Initialization ----
FHW_Tell("before", ManagedNetworkFailureWindows_Contract)
FHW_Tell("clock before", ManagedNetworkFailureWindows_Now)
FHW_Tell("actions before", FHW_Offered)
FHW_Tell("policy without a limit", () => ManagedNetworkFailureWindows_Init(Map()))
FHW_Tell("port missing", () => ManagedNetworkFailureWindows_Init(, Map("pause_admitted", FHW_Live, "proxy_available", 5)))
FHW_Meanwhile() {
	global _ManagedNetworkWindowsInitializing := true
	try return ManagedNetworkFailureWindows_Init()
	finally _ManagedNetworkWindowsInitializing := false
}
FHW_Tell("meanwhile", FHW_Meanwhile)
FHW_Tell("production", () => ManagedNetworkFailureWindows_Init())
FHW_Tell("twice", () => ManagedNetworkFailureWindows_Init())
FHW_Tell("limit", ManagedNetworkFailureWindows_RenderAckTimeout)

; ---- What it offers and opens ----
FHW_Tell("offered", () => FHW_Offered(() => "C:\out"))
FHW_Tell("offered while paused", () => FHW_Paused(() => FHW_Offered(() => "C:\out")))
FHW_Tell("offered without settings", () => FHW_With(Map("Protocol", "absent"), () => FHW_Offered()))
FHW_Tell("offered without a log", () => FHW_With(Map("Attributes", Map()), () => FHW_Offered(() => "C:\out")))
FHW_Tell("settings opened", () => ManagedNetworkFailureWindows_PerformAction("proxy", "proxy_settings", FHW_Live))
FHW_Tell("log opened", () => ManagedNetworkFailureWindows_PerformAction("disk", "diagnostics", FHW_Live))
FHW_Tell("folder opened", () => ManagedNetworkFailureWindows_PerformAction("disk", "download_folder", FHW_Live, 0, () => "C:\out"))
FHW_Tell("notice", () => ManagedNetworkFailureWindows_ShowNotice("network.failure.proxy", FHW_Live))

; ---- An address of a page ----
FHW_Tell("address opened", () => ExternalUrl_OpenHttp("https://h/a"))
FHW_Tell("address nothing opens", () => ExternalUrl_OpenHttp("https://broken/"))
FHW_Tell("address refused", () => ExternalUrl_OpenHttp("file:///c"))

; ---- Files and folders ----
for Value in ["A", "", "D", "L", "AL", "DL"]
	FHW_Tell("attributes <" . Value . ">", ((Given) => FHW_Attributes(Given, _ManagedNetworkWindows_RegularFile) . FHW_Attributes(Given, _ManagedNetworkWindows_RegularFolder)).Bind(Value))
FHW_Tell("absent", () => _ManagedNetworkWindows_RegularFile("C:\y") . _ManagedNetworkWindows_RegularFolder("C:\y"))
FHW_Tell("relative", () => _ManagedNetworkWindows_RegularFile("y") . _ManagedNetworkWindows_RegularFolder("y"))
ExitApp(0)
