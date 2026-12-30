; tests/unit/tray/test_notify_icon_exports.ahk

; ==============================================================================
; MODULE: Notification Icon Worker Exports
; DESCRIPTION:
; How tray/adapters/notify_icon.ahk finds the worker in the driver's native DLL:
; a missing DLL and a missing entry point are each named, a failure is asked
; again, and entry points once found are never looked up twice.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\support\platform_child.ahk

_NIX_EntryPointsAreResolvedOnce() {
	Load := " | Str V:\vendor\ergopti_nav_owner.dll Ptr"
	Export := (Name) => " | Ptr 77 AStr ErgoptiTrayIcon_" . Name . " Ptr"
	All := Load
	for Name in ["Start", "Show", "Hide", "Reset", "Stop", "GetStats"]
		All .= Export(Name)
	PlatformChildExpect("notify_icon_exports.ahk", "loader",
		"OSError 126 The notification icon worker DLL could not be loaded in _NotifyIcon_WorkerExport" . Load,
		"Error The native DLL lacks ErgoptiTrayIcon_Hide in _NotifyIcon_WorkerExport" . Load . Export("Start")
			. Export("Show") . Export("Hide"),
		"5003" . All,
		"5006")
}
Test("notify icon exports: a missing DLL or entry point is named, found ones are kept",
	_NIX_EntryPointsAreResolvedOnce)
