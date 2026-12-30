; tests/unit/diagnostics/ui/healthcheck/test_collectors_devices.ahk

; ==============================================================================
; MODULE: Diagnostics Device And Application Facts
; DESCRIPTION:
; What the diagnostics report says about running applications, input devices
; and the free disk and memory of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCDV_Apps() {
	Window := Gui("+ToolWindow", "diagnostics running-apps probe")
	try {
		Window.Show("NoActivate x0 y0 w120 h40")
		SplitPath(A_AhkPath, &Own)
		Listed := _HealthCheck_RunningApps()
		Seen := Map()
		Previous := ""
		for Name in Listed {
			AssertFalse(Seen.Has(Name), "one entry per process: " . Name)
			Seen[Name] := true
			Assert(Previous == "" || StrCompare(Previous, Name, true) < 0, "the names are sorted")
			Previous := Name
		}
		Found := false
		for Name in Listed
			if Name = Own
				Found := true
		AssertTrue(Found, "the process of a titled window is listed: " . Own)
	} finally Window.Destroy()
}
Test("diagnostics report: running applications are named once each (healthcheck-collectors-apps)", _HCDV_Apps)

_HCDV_System() {
	global _LogsDir
	Had := IsSet(_LogsDir), Saved := Had ? _LogsDir : ""
	_LogsDir := A_Temp
	try System := _HealthCheck_System(false, 60)
	finally _LogsDir := Had ? Saved : unset
	Assert(System["disk_free"] is Integer && System["disk_free"] > 0, "the free disk space is reported")
	AssertEqual(0, Mod(System["disk_free"], 1048576), "in bytes, from whole megabytes")
	Assert(System["ram_free"] is Integer && System["ram_free"] > 1048576)
}
Test("diagnostics report: free disk and memory are in bytes (healthcheck-collectors-free)", _HCDV_System)

_HCDV_Devices() {
	Kinds := Map("keyboard", 0, "mouse", 0)
	for Item in _HealthCheck_Peripherals(false)["items"] {
		Assert(Kinds.Has(Item["kind"]), "only keyboards and mice")
		Kinds[Item["kind"]] += 1
		AssertFalse(Item.Has("name"), "names need the details opt-in")
		for Key in ["vendor_id", "product_id"]
			if Item.Has(Key)
				Assert(RegExMatch(Item[Key], "^[0-9a-f]{4}$"), Key . " is lower-case hexadecimal")
	}
	Assert(Kinds["keyboard"] > 0 && Kinds["mouse"] > 0, "the machine's keyboard and mouse are listed")
	; A virtual machine's devices may have no vendor: each is given a USB name here.
	_HealthCheck_RawInputName.DefineProp("Call",
		{Call: (Self, Device) => "\\?\HID#VID_046D&PID_C31C&MI_00#7&1a2b#{884b96c3-56ef-11d1-bc8c-00a0c91405dd}"})
	try Items := _HealthCheck_Peripherals(false)["items"]
	finally _HealthCheck_RawInputName.DeleteProp("Call")
	Assert(Items.Length > 0, "the devices are listed")
	for Item in Items {
		AssertEqual("046d c31c", Item["vendor_id"] . " " . Item["product_id"], "the ids of its name are kept")
		AssertFalse(Item.Has("name"), "and nothing else of it")
	}
}
Test("diagnostics report: input devices are anonymous (healthcheck-collectors-devices)", _HCDV_Devices)
