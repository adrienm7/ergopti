; tests/fixtures/platform_child_notice_labels.ahk

; ==============================================================================
; MODULE: Notice Label And Identity Read-Back Fixture
; DESCRIPTION:
; Loads notifier.ahk over a recorder standing for the logger and the strings,
; and app_identity.ahk over a registry whose values do not stay written.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\notifier.ahk
#Include %A_LineFile%\..\..\..\platform\system\app_identity.ahk

; The values the registry holds, and whether a write is kept.
global Stored := Map(), Keeps := false, Vanishes := false, Attributes := "A"

LoggerInfo(Owner, Text, A*) {
}
LoggerWarn(Owner, Text, A*) {
	Out("warn " . Owner . ": " . Format(Text, A*))
}
t(Key) => Key
TimingsGet(*) => 1000
TickElapsed(*) => 0

RegRead(Key, Name, Default := "") {
	global Stored
	return Stored.Get(Name, Default)
}
RegWrite(Value, Type, Key, Name) {
	global Stored, Keeps, Vanishes
	Out("write " . Type . " " . Name)
	if Vanishes
		return
	Stored[Name] := Keeps ? Value : "lost"
}
FileExist(*) => Attributes

Labels() {
	Refused := (*) => false
	NotifyStartAtLogin(true, Refused)
	NotifyPausedRefusal("Fixture action", Refused)
}

Ask(Call) {
	try Out("-> " . Call.Call())
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
}

Readback() {
	global Keeps, Attributes, Vanishes
	Icon := "C:\fixture\logo.ico"
	Vanishes := true
	Ask(() => AppIdentity_Register("fr.example.app", "Name", Icon, "root"))
	Vanishes := false
	Ask(() => AppIdentity_Register("fr.example.app", "Name", Icon, "root"))
	Keeps := true
	Ask(() => AppIdentity_Register("fr.example.app", "Name", Icon, "root"))
	Ask(() => AppIdentity_Register("fr.example.app", "Name", "logo.ico", "root"))
	Ask(() => AppIdentity_Register("fr.example.app", "Name", "C:\fixture\logo.png", "root"))
	Attributes := ""
	Ask(() => AppIdentity_Register("fr.example.app", "Name", Icon, "root"))
}

ChildMain(Map("labels", Labels, "readback", Readback))
