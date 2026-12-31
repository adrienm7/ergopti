; tests/unit/shortcuts/engine/system_native/test_sysa3_state.ahk

; ==============================================================================
; MODULE: System Actions, state toggles (Windows)
; DESCRIPTION:
; What the display, theme, hidden files, microphone, clipboard and pointer
; actions do and report when run with no adapter passed in: refusals, failures
; and cancellations. Also holds the harness of the other system action tests:
; every native method of SystemControl is answered by the recording double of
; test_system_actions.ahk, so nothing reaches Windows.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared Harness =======
; =================================
; =================================

; A recording double plus the two ways a test bends it: Overrides replace a
; method's answer, Hooks run after it answered (to move the world meanwhile).
class _SysA3Rig {
	__New() {
		this.Fake := _SysActionsFake()
		this.Overrides := Map()
		this.Hooks := Map()
		this.LineHooks := Map()
		this.Answer := ""
		this.Lines := []
	}
	Stubs() {
		Stubs := Map()
		for Name in ["Launch", "SpawnObserved", "PostBroadcast", "PostClose", "BroadcastSettingChange", "ReadDword",
			"WriteDword", "CaptureMuted", "SetCaptureMuted", "AcquireProcessTarget", "ProcessTargetIsLive",
			"TerminateProcessTarget", "ReleaseProcessTarget", "OwnPid", "ShellPid", "FramedAppPid", "ActiveWindow",
			"WindowSnapshot", "Activate", "WindowsOfProcess", "ShellApplication", "ActiveExplorerTab", "ExplorerTabOf",
			"RemovableDrives", "DeleteZoneIdentifier", "CreateNewFile", "IsDirectory", "IsExistingFile",
			"EnumerateUnblockFiles", "WindowsTerminalPath", "MousePosition", "Monitors", "MoveMouse", "ClearClipboard",
			"Defer", "Notify", "Ask"] {
			if !SystemControl.Prototype.HasOwnProp(Name)
				throw Error("The system action harness would leave a native method live: " . Name)
			Stubs[Name] := ObjBindMethod(this, "Answered", Name)
		}
		return Stubs
	}
	Answered(Name, Args*) {
		Value := this.Overrides.Has(Name) ? this.Overrides[Name].Call(Args*) : this.Fake.%Name%(Args*)
		if this.Hooks.Has(Name)
			this.Hooks[Name].Call()
		return Value
	}
	; Calls Action under the doubles, unpaused, keeping its answer and its log.
	Run(Action) {
		global _LifecycleLatestTransition
		Prior := _LifecycleLatestTransition
		Body() {
			this.Lines := _SysA3_Logged(() => this.Answer := Action.Call())
		}
		try _SysA3_Unpaused(() => _SysA3_WithNative(this.Stubs(), Body))
		finally _LifecycleLatestTransition := Prior
		return this
	}
	Calls(Name) => _SysActions_CallsNamed(this.Fake, Name)
	Logged(Level, Text) => _SysA3_Count(this.Lines, Level, Text)
}

; What a reload or a resume does to an action still under way.
_SysA3_Retire() {
	global _LifecycleLatestTransition
	_LifecycleLatestTransition := { Sysa3: "newer transition" }
}

_SysA3_Throw(Text, *) {
	throw Error(Text)
}





; ================================
; ================================
; ======= 2/ State Toggles =======
; ================================
; ================================

_SysA3_Displays() {
	Rig := _SysA3Rig().Run(() => GestureSysSleepDisplays())
	AssertEqual(1000, Rig.Fake.DeferDelays[1], "one second to release the keys")
	Rig.Run(Rig.Fake.Deferred[1])
	AssertEqual(1, Rig.Calls("PostBroadcast").Length)
	AssertEqual(1, Rig.Logged("INFO", "Displays put to sleep."))

	Rig.Overrides["PostBroadcast"] := (*) => false
	Rig.Run(Rig.Fake.Deferred[1])
	AssertEqual(1, Rig.Logged("ERROR", "could not be put to sleep (PostMessage refused)"))

	Rig.Run(() => (_SysA3_Retire(), Rig.Fake.Deferred[1].Call()))
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("INFO", "Display sleep was canceled"))
}
Test("system actions: display sleep reports what happened (sysa3-state)", _SysA3_Displays)

_SysA3_DarkModeValues() {
	for Row in [{ Read: "", Written: 0 }, { Read: 0, Written: 1 }, { Read: 1, Written: 0 }] {
		Rig := _SysA3Rig()
		Rig.Overrides["ReadDword"] := ((Value, *) => Value).Bind(Row.Read)
		Rig.Run(() => GestureSysToggleDarkMode())
		AssertEqual(Row.Written, Rig.Calls("WriteDword")[1][4], "theme read as '" . Row.Read . "'")
		AssertEqual(1, Rig.Logged("INFO", "Theme switched to " . (Row.Written ? "light" : "dark") . "."))
		AssertEqual(0, Rig.Logged("WARNING", "not all told"))
	}
}
Test("system actions: the theme flips from whatever Windows holds (sysa3-state)", _SysA3_DarkModeValues)

_SysA3_DarkModeFailures() {
	Rig := _SysA3Rig()
	Rig.Overrides["BroadcastSettingChange"] := (*) => false
	Rig.Run(() => GestureSysToggleDarkMode())
	AssertEqual(1, Rig.Logged("WARNING", "The theme changed but the open windows were not all told."))

	Rig := _SysA3Rig()
	Rig.Overrides["WriteDword"] := _SysA3_Throw.Bind("access denied")
	Rig.Run(() => GestureSysToggleDarkMode())
	AssertEqual(1, Rig.Logged("ERROR", "The theme could not be switched: access denied"))

	Rig := _SysA3Rig()
	Rig.Hooks["ReadDword"] := _SysA3_Retire
	Rig.Run(() => GestureSysToggleDarkMode())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("WriteDword").Length)
	AssertEqual(1, Rig.Logged("INFO", "toggle_dark_mode was cancel"))
}
Test("system actions: a theme that cannot be switched is reported (sysa3-state)", _SysA3_DarkModeFailures)

_SysA3_HiddenFiles() {
	Key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
	for Row in [{ Read: 1, Written: 2, Text: "Hidden files are hidden." },
		{ Read: 2, Written: 1, Text: "Hidden files are shown." },
		{ Read: "", Written: 1, Text: "Hidden files are shown." }] {
		Rig := _SysA3Rig()
		Rig.Fake.Registry["Hidden"] := Row.Read
		Refreshed := []
		Rig.Fake.Shell := { Windows: (this) => [
			{ Refresh: (this) => _SysA3_Throw("window gone") },
			{ Refresh: (this) => Refreshed.Push(1) }] }
		Rig.Run(() => GestureSysToggleHiddenFiles())
		Write := Rig.Calls("WriteDword")[1]
		AssertEqual(Key, Write[2])
		AssertEqual("Hidden", Write[3])
		AssertEqual(Row.Written, Write[4])
		AssertEqual("ShellState", Rig.Calls("BroadcastSettingChange")[1][2])
		AssertEqual(1, Rig.Logged("INFO", Row.Text))
		AssertEqual(0, Rig.Logged("WARNING", "not all told"))
		AssertEqual(1, Refreshed.Length, "a window that closed does not stop the next")
		AssertEqual(1, Rig.Logged("WARNING", "one Explorer window was not refreshed: window gone"))
		AssertEqual(true, Rig.Answer)
	}
}
Test("system actions: hidden files are shown, hidden again and every window refreshed (sysa3-state)",
	_SysA3_HiddenFiles)

_SysA3_HiddenFilesFailures() {
	Rig := _SysA3Rig()
	Rig.Fake.Shell := { Windows: (this) => [] }
	Rig.Overrides["BroadcastSettingChange"] := (*) => false
	Rig.Run(() => GestureSysToggleHiddenFiles())
	AssertEqual(1, Rig.Logged("WARNING", "hidden_files_toggle: the open windows were not all told."))

	Rig := _SysA3Rig()
	Rig.Overrides["ReadDword"] := _SysA3_Throw.Bind("no key")
	Rig.Run(() => GestureSysToggleHiddenFiles())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("WriteDword").Length)
	AssertEqual(1, Rig.Logged("ERROR", "The hidden files could not be shown or hidden: no key"))
}
Test("system actions: hidden files that cannot change are reported (sysa3-state)", _SysA3_HiddenFilesFailures)

_SysA3_Microphone() {
	Rig := _SysA3Rig().Run(() => GestureSysMicMuteToggle())
	AssertEqual(1, Rig.Calls("SetCaptureMuted").Length)
	AssertEqual(1, Rig.Logged("INFO", "Microphone muted."))
	Rig.Run(() => GestureSysMicMuteToggle())
	AssertEqual(1, Rig.Logged("INFO", "Microphone unmuted."))

	Rig := _SysA3Rig()
	Rig.Overrides["CaptureMuted"] := _SysA3_Throw.Bind("no device")
	Rig.Run(() => GestureSysMicMuteToggle())
	AssertEqual(1, Rig.Logged("ERROR", "The microphone could not be toggled (no capture device?): no device"))

	Rig := _SysA3Rig()
	Rig.Hooks["CaptureMuted"] := _SysA3_Retire
	Rig.Run(() => GestureSysMicMuteToggle())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("SetCaptureMuted").Length)
	AssertEqual(1, Rig.Logged("INFO", "mic_mute_toggle was cancel"))
}
Test("system actions: the microphone toggle reports what it did (sysa3-state)", _SysA3_Microphone)

_SysA3_Clipboard() {
	Rig := _SysA3Rig().Run(() => GestureSysClearClipboard())
	AssertEqual(1, Rig.Calls("ClearClipboard").Length)
	AssertEqual(1, Rig.Logged("INFO", "Clipboard cleared."))
}
Test("system actions: a cleared clipboard is reported (sysa3-state)", _SysA3_Clipboard)

_SysA3_MonitorEdges() {
	Monitors := [{ Left: 100, Top: 200, Right: 300, Bottom: 600 }]
	Center := GestureSysMonitorCenter(100, 200, Monitors)
	AssertEqual(200, Center.X, "the left and top edges belong to the monitor")
	AssertEqual(400, Center.Y)
	for Point in [[300, 300], [200, 600], [99, 300], [200, 199]]
		AssertEqual("", GestureSysMonitorCenter(Point[1], Point[2], Monitors), Point[1] . "," . Point[2])
	AssertTrue(IsObject(GestureSysMonitorCenter(299, 599, Monitors)))
}
Test("system actions: a monitor owns its left and top edges only (sysa3-state)", _SysA3_MonitorEdges)

_SysA3_Pointer() {
	Rig := _SysA3Rig()
	Rig.Fake.MonitorList := [{ Left: 0, Top: 0, Right: 800, Bottom: 600 }]
	Rig.Fake.Pointer := { X: 5, Y: 6 }
	Rig.Run(() => GestureSysCenterMouse())
	AssertEqual(1, Rig.Calls("MoveMouse").Length)
	AssertEqual(1, Rig.Logged("INFO", " at 400,300."))

	Rig.Fake.Calls := []
	Rig.Fake.Pointer := { X: 900, Y: 6 }
	Rig.Run(() => GestureSysCenterMouse())
	AssertEqual(0, Rig.Calls("MoveMouse").Length)
	AssertEqual(1, Rig.Logged("ERROR", "center_mouse: no monitor holds the pointer at 900,6."))

	Rig.Hooks["Monitors"] := _SysA3_Retire
	Rig.Run(() => GestureSysCenterMouse())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("INFO", "center_mouse was cancel"))
}
Test("system actions: the pointer is centered only on a monitor that holds it (sysa3-state)", _SysA3_Pointer)
