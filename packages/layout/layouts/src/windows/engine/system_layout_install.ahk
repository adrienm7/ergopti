; layouts/engine/system_layout_install.ahk

; ==============================================================================
; MODULE: Ergopti System Layout Status (Windows)
; DESCRIPTION:
; Says whether the Ergopti keyboard layout is installed as a Windows system
; layout: the DLL windows_system_layout.json names (dll_name, in
; common/layouts/data) in System32 and a registered KLID naming it. The game
; keys read it (layouts/engine/keylayout/game_keys.ahk) to switch to that layout.
;
; FEATURES & RATIONALE:
; 1. Read only: the layout manager's « Install for all users » installs it
;    (layouts/ui/layout_manager/init.ahk, through the composer's elevated
;    registration); the stand-alone package the release publishes
;    (release_asset, {tools.build}/windows/build_windows_keyboard_layout.ps1) installs the
;    same DLL, and either install reads as installed here.
; 2. Fail fast: an unreadable or malformed description throws, and the caller
;    logs it.
; ==============================================================================

#Requires AutoHotkey v2.0

; The generated menu-command constants; #Include skips a file the entry script
; already loaded.
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
; KLS_LAYOUTS_KEY: the registry root of installed layouts, owned by the adapter
; the entry script loads before its boot. This file is included after the boot
; tail, so a global initialized here would still be unset for a boot menu read.
#Include %A_LineFile%\..\..\adapters\keyboard_layout_switch.ahk

/**
 * The shared description of the layout Windows installs.
 * @param {Func} ReadFn Optional port: ReadFn(Path) returns the text or false.
 * @returns {Map} windows_system_layout.json.
 */
SystemLayout_Spec(ReadFn := 0) {
	global _SharedDir
	if !HasMethod(ReadFn, "Call")
		ReadFn := FSRead
	Path := _SharedDir . "\layouts\data\windows_system_layout.json"
	Text := ReadFn.Call(Path)
	if !(Text is String)
		throw Error("the Windows system layout description is unreadable: " . Path)
	Spec := JsonParse(Text)
	if !(Spec is Map)
		throw Error("the Windows system layout description is not an object")
	if !Spec.Has("dll_name") || !(Spec["dll_name"] is String) || Spec["dll_name"] == ""
		throw Error("the Windows system layout description has no dll_name")
	return Spec
}

; System32 as this process reaches it: a 32-bit AutoHotkey reads SysWOW64 there.
_SystemLayout_System32() => A_WinDir . ((A_Is64bitOS && A_PtrSize == 4) ? "\Sysnative" : "\System32")

; The KLID whose Layout File is DllFile, "" when none.
_SystemLayout_RegistryKlid(DllFile) {
	global KLS_LAYOUTS_KEY
	Loop Reg, KLS_LAYOUTS_KEY, "K" {
		; Not every layout key names a file (an IME may not): absence is ordinary.
		LayoutFile := RegRead(A_LoopRegKey . "\" . A_LoopRegName, "Layout File", "")
		if (StrLower(LayoutFile) == StrLower(DllFile))
			return StrUpper(A_LoopRegName)
	}
	return ""
}

/**
 * Where the Ergopti system layout stands.
 * @param {Map} Spec SystemLayout_Spec().
 * @param {Map} Ports Optional "exists" and "klid" ports (tests); the live
 *   system when omitted.
 * @returns {Map} "status": "not_installed" or "installed"; "klid" when
 *   registered.
 */
SystemLayout_Status(Spec, Ports := 0) {
	if !(Ports is Map)
		Ports := Map()
	ExistsFn := Ports.Get("exists", (Path) => FileExist(Path) != "")
	KlidFn := Ports.Get("klid", _SystemLayout_RegistryKlid)
	DllFile := Spec["dll_name"] . ".dll"
	Klid := KlidFn.Call(DllFile)
	if (Klid == "") || !ExistsFn.Call(_SystemLayout_System32() . "\" . DllFile)
		return Map("status", "not_installed", "klid", Klid)
	return Map("status", "installed", "klid", Klid)
}
