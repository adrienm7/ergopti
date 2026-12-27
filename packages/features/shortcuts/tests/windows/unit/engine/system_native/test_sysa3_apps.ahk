; tests/unit/shortcuts/engine/system_native/test_sysa3_apps.ahk

; ==============================================================================
; MODULE: System Actions, applications and registrations (Windows)
; DESCRIPTION:
; What opening a stored application reports, and what each registered system
; action does when fired as a shortcut fires it, without any adapter.
; ==============================================================================

#Requires AutoHotkey v2.0

_SysA3_OpenAppIgnored() {
	Rig := _SysA3Rig().Run(() => GestureSysOpenApp())
	AssertEqual(1, Rig.Logged("WARNING", "open_app ignored for binding '': no valid application is stored."))
	AssertEqual(0, Rig.Calls("Launch").Length)
	global GESTURE_ACTIONS
	Rig := _SysA3Rig().Run(() => GESTURE_ACTIONS["open_app"].Fn.Call())
	AssertEqual(1, Rig.Logged("WARNING", "open_app ignored for binding '': "))
	Rig := _SysA3Rig().Run(() => GESTURE_ACTIONS["open_app"].Fn.Call("sysa3__none"))
	AssertEqual(1, Rig.Logged("WARNING", "open_app ignored for binding 'sysa3__none': "))
}
Test("system actions: a binding without an application says so (sysa3-apps)", _SysA3_OpenAppIgnored)

_SysA3_OpenApp() {
	global GestureActionParameters
	Id := "keyboard__primary_k"
	Saved := GestureActionParameters
	try {
		GestureActionParameters := Map(GestureActionParameterKey(Id, "open_app"), "sysa3tool.exe")
		Rig := _SysA3Rig().Run(() => GestureSysOpenApp(Id))
		AssertEqual("sysa3tool.exe", Rig.Calls("Launch")[1][2])
		AssertEqual(1, Rig.Logged("INFO", "Opened the application 'sysa3tool.exe'."))
		Rig := _SysA3Rig()
		Rig.Overrides["Launch"] := _SysA3_Throw.Bind("missing")
		Rig.Run(() => GestureSysOpenApp(Id))
		AssertEqual(1, Rig.Logged("ERROR", "The application 'sysa3tool.exe' could not be opened: missing"))
		Rig := _SysA3Rig()
		Rig.Hooks["IsDirectory"] := () => Suspend(true)
		Rig.Run(() => GestureSysOpenApp(Id))
		AssertEqual(false, Rig.Answer)
		AssertEqual(0, Rig.Calls("Launch").Length)
		AssertEqual(1, Rig.Logged("INFO", "open_app was cancel"))
	} finally GestureActionParameters := Saved
}
Test("system actions: a stored application is opened, or says why not (sysa3-apps)", _SysA3_OpenApp)

; Fires one registered action: once to its effect, once retired before it runs.
_SysA3_RegisteredOne(Id, Step) {
	Rig := _SysA3Rig()
	Seen := []
	Rig.Hooks[Step] := () => Seen.Push(1)
	Rig.Fake.Shell := { Windows: (this) => [] }
	Fire() {
		global GESTURE_ACTIONS
		GESTURE_ACTIONS[Id].Fn.Call()
		Rig.Fake.Deferred.RemoveAt(1).Call()
	}
	Rig.Run(Fire)
	AssertEqual(0, Rig.Logged("ERROR", "'" . Id . "' threw"), Id)
	AssertTrue(Seen.Length >= 1, Id . " reaches its own effect")

	Rig := _SysA3Rig()
	Schedule() {
		global GESTURE_ACTIONS
		GESTURE_ACTIONS[Id].Fn.Call()
	}
	Rig.Run(Schedule)
	Rig.Run(() => (_SysA3_Retire(), Rig.Fake.Deferred[1].Call()))
	AssertEqual(false, Rig.Answer, Id)
	AssertEqual(1, Rig.Logged("INFO", "System action '" . Id . "' was canceled"), Id)
}

_SysA3_Registered() {
	for Id, Step in Map("sleep_displays", "Defer", "toggle_dark_mode", "WriteDword",
		"hidden_files_toggle", "WriteDword", "mic_mute_toggle", "SetCaptureMuted", "clear_clipboard", "ClearClipboard",
		"center_mouse", "MousePosition", "quit_frontmost_app", "ActiveWindow", "force_quit_frontmost", "ActiveWindow",
		"empty_trash", "SpawnObserved", "eject_all_disks", "RemovableDrives",
		"unblock_file_selection", "ActiveWindow", "open_terminal_here", "ActiveWindow",
		"new_text_file_here", "ActiveWindow")
		_SysA3_RegisteredOne(Id, Step)
}
Test("system actions: every registered action runs its own effect, never after a reload (sysa3-apps)",
	_SysA3_Registered)

_SysA3_BrightnessOne(Id, Started) {
	Fire() {
		global GESTURE_ACTIONS
		GESTURE_ACTIONS[Id].Fn.Call()
	}
	_SysA3_Logged(() => _SysA3_Unpaused(Fire))
	AssertEqual(Id, Started[Started.Length])
}

_SysA3_Brightness() {
	Saved := ScreenBrightnessOwner.spawn_fn
	Started := []
	try {
		ScreenBrightnessOwner.spawn_fn := (Executable, Args, *) => (Started.Push(Args[Args.Length]), 0)
		for Id in ["brightness_up", "brightness_down"]
			_SysA3_BrightnessOne(Id, Started)
		AssertEqual(2, Started.Length)
	} finally ScreenBrightnessOwner.spawn_fn := Saved
}
Test("system actions: each brightness action asks for its own direction (sysa3-apps)", _SysA3_Brightness)

_SysA3_ExplorerWithoutTab() {
	Window := { HWND: 9 }
	AssertEqual(Window, GestureSysExplorerWindowFor([{ HWND: 8 }, Window], 9))
}
Test("system actions: a window without tabs is matched by its handle alone (sysa3-apps)", _SysA3_ExplorerWithoutTab)
