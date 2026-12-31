; tests/fixtures/platform_child_notify_icon.ahk

; ==============================================================================
; MODULE: Notification Icon Library Fixture
; DESCRIPTION:
; Loads notify_icon.ahk before any export of the native DLL is known, over a DLL
; that is missing, then incomplete, then whole. The exports are looked up once per
; process, so only a fresh one can miss them.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\tray\adapters\notify_icon.ahk

global _VendorDir := CHILD_OUT . ".absent"

Said() {
	try Out("found " . _NotifyIcon_WorkerExport("Stop"))
	catch Error as Err
		; Windows writes its own errors in the language of the user.
		Out(Type(Err) . " " . (Err is OSError ? Err.Number : Err.Message))
}

Missing() {
	Said()
	Said()
	; A module that lacks one export, then has them all: the fifth of six is « Stop ».
	Lacks := "ErgoptiTrayIcon_Hide", Asked := 0
	Library(This, Name, Args*) {
		Export := ""
		for Arg in Args
			if Arg is String && InStr(Arg, "ErgoptiTrayIcon_")
				Export := Arg
		if Export == ""
			return 1
		return Export == Lacks ? 0 : ++Asked
	}
	DllCall.DefineProp("Call", {Call: Library})
	Said()
	Lacks := "", Asked := 1
	Said()
	; Known from now on: nothing is asked again.
	Asked := 100
	Said()
}

ChildMain(Map("missing", Missing))
