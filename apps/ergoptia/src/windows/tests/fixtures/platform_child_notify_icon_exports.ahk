; tests/fixtures/platform_child_notify_icon_exports.ahk

; ==============================================================================
; MODULE: Notification Icon Worker Exports Child
; DESCRIPTION:
; Resolves the worker's entry points against a stand-in for the Windows loader.
; tray/adapters/notify_icon.ahk resolves them once per process, so the missing
; DLL and the missing export can only be met in a process of their own.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off

global _VendorDir := "V:\vendor"
global Asked := [], Module := 0, Missing := ""

#Include ../../tray/adapters/notify_icon.ahk

; What a call names, whether AutoHotkey kept the text or resolved the address.
Named(Target, Name) {
	static Kernel := DllCall("Kernel32\GetModuleHandleW", "Str", "Kernel32", "Ptr")
	static Native := Map("LoadLibraryW", DllCall("Kernel32\GetProcAddress", "Ptr", Kernel, "AStr", "LoadLibraryW", "Ptr"),
		"GetProcAddress", DllCall("Kernel32\GetProcAddress", "Ptr", Kernel, "AStr", "GetProcAddress", "Ptr"))
	return Target is Integer ? Target == Native[Name] : Target = "Kernel32\" . Name
}

Loader(Self, Args*) {
	global Asked, Module, Missing
	if Named(Args[1], "LoadLibraryW") {
		Asked.Push(Args[2] . " " . Args[3] . " " . Args[4])
		A_LastError := Module ? 0 : 126
		return Module
	}
	if Named(Args[1], "GetProcAddress") {
		Asked.Push(Args[2] . " " . Args[3] . " " . Args[4] . " " . Args[5] . " " . Args[6])
		return Args[5] == Missing ? 0 : 5000 + Asked.Length
	}
	return Func.Prototype.GetOwnPropDesc("Call").Call(Self, Args*)
}

; One line: what resolving Name answered or raised, then what the loader was asked.
Resolve(Name) {
	global Asked := []
	DllCall.DefineProp("Call", { Call: Loader })
	try Answer := _NotifyIcon_WorkerExport(Name)
	catch Any as Err
		Answer := Type(Err) . " " . (Err is OSError ? Err.Number . " " . Err.Extra : Err.Message) . " in " . Err.What
	DllCall.DeleteProp("Call")
	Line := Answer
	for Call in Asked
		Line .= " | " . Call
	return Line . "`n"
}

Main() {
	global Module, Missing
	Named(0, "LoadLibraryW")
	Lines := Resolve("Show")
	Module := 77, Missing := "ErgoptiTrayIcon_Hide"
	Lines .= Resolve("Show")
	Missing := ""
	Lines .= Resolve("Show") . Resolve("Stop")
	FileAppend(Lines . "done`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)
Main()
ExitApp(0)
