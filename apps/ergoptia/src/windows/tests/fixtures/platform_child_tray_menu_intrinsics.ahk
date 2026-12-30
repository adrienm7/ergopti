; tests/fixtures/platform_child_tray_menu_intrinsics.ahk

; ==============================================================================
; MODULE: Tray Menu Intrinsics Child
; DESCRIPTION:
; Loads tray/adapters/menu.ahk in a process whose DllCall was altered before.
; The adapter keeps the built-in functions while it loads, so only a process of
; its own shows that it refuses to load over altered ones.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)
OnError(Refused)
DllCall.DefineProp("altered", { Value: true })

#Include ../../tray/adapters/menu.ahk

Say("loaded")

Refused(Thrown, *) {
	Say(Type(Thrown) . " " . Thrown.Message)
}

Say(Line) {
	FileAppend(Line . "`ndone`n", A_Args[1], "UTF-8-RAW")
	ExitApp(0)
}
