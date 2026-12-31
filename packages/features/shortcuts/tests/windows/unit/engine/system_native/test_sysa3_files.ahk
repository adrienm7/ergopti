; tests/unit/shortcuts/engine/system_native/test_sysa3_files.ahk

; ==============================================================================
; MODULE: System Actions, Recycle Bin, drives and unblocking (Windows)
; DESCRIPTION:
; What emptying the Recycle Bin, ejecting drives and unblocking a selection
; answer and report, and that each stops when its authority is gone. Nothing is
; deleted or ejected: every native step is a recording double.
; ==============================================================================

#Requires AutoHotkey v2.0

_SysA3_EmptyTrash() {
	Rig := _SysA3Rig().Run(() => GestureSysEmptyTrash())
	AssertEqual(true, Rig.Answer)
	AssertEqual(1, Rig.Calls("SpawnObserved").Length)
	AssertEqual(1, Rig.Logged("INFO", "Emptying the Recycle Bin."))
	OnDone := Rig.Fake.SpawnObservers[1]
	Lines := _SysA3_Logged(() => OnDone.Call(1))
	AssertEqual(1, Lines.Length)
	AssertTrue(RegExMatch(Lines[1], "exited with 1: \s*$") > 0, "no output adds nothing: " . Lines[1])

	Rig := _SysA3Rig()
	Rig.Fake.SpawnStarts := false
	Rig.Run(() => GestureSysEmptyTrash())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("ERROR", "its PowerShell worker did not start."))

	Rig := _SysA3Rig()
	Rig.Overrides["SpawnObserved"] := _SysA3_Throw.Bind("blocked")
	Rig.Run(() => GestureSysEmptyTrash())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("ERROR", "The Recycle Bin could not be emptied: blocked"))
}
Test("system actions: emptying the bin says whether its worker started (sysa3-files)", _SysA3_EmptyTrash)

; A "This PC" whose drives record their verbs; the drive in Broken cannot be
; reached.
_SysA3_Computer(Ejected, Broken := "") {
	Drive(Letter) {
		if (Letter = Broken)
			throw Error("drive busy")
		return { InvokeVerb: (this, Verb) => Ejected.Push(Letter . ">" . Verb) }
	}
	Computer := { ParseName: (this, Name) => Drive(Name) }
	return { Namespace: (this, Id) => Computer }
}

_SysA3_Eject() {
	Ejected := []
	Rig := _SysA3Rig()
	Rig.Fake.Drives := "EFG"
	Rig.Fake.Shell := _SysA3_Computer(Ejected, "F:\")
	Rig.Run(() => GestureSysEjectAllDisks())
	AssertEqual(2, Ejected.Length, "a busy drive does not stop the next")
	AssertEqual(1, Rig.Logged("ERROR", "Drive F: could not be ejected: drive busy"))
	AssertEqual(1, Rig.Logged("INFO", " 2 removable drive(s) ejected."))

	for Trip, Moment in Map("RemovableDrives", "after its drive query", "ShellApplication", "before its next drive") {
		Ejected := []
		Rig := _SysA3Rig()
		Rig.Fake.Drives := "E"
		Rig.Fake.Shell := _SysA3_Computer(Ejected)
		Rig.Hooks[Trip] := _SysA3_Retire
		Rig.Run(() => GestureSysEjectAllDisks())
		AssertEqual(false, Rig.Answer, Trip)
		AssertEqual(0, Ejected.Length, Trip . ": no drive leaves after a reload")
		AssertEqual(1, Rig.Logged("INFO", Moment), Trip)
	}

	Ejected := []
	Rig := _SysA3Rig()
	Rig.Fake.Drives := "E"
	Computer := { ParseName: (this, Name) => (_SysA3_Retire(),
		{ InvokeVerb: (this, Verb) => Ejected.Push(Verb) }) }
	Rig.Fake.Shell := { Namespace: (this, Id) => Computer }
	Rig.Run(() => GestureSysEjectAllDisks())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Ejected.Length)
	AssertEqual(1, Rig.Logged("INFO", "before its drive ejection"))
}
Test("system actions: drives are ejected one by one until the authority goes (sysa3-files)", _SysA3_Eject)

; Runs a notice action, then again with the lifecycle retired right after its log
; line, which is after the check before the notice was built.
_SysA3_Notices(Prepare, Action, Key, Announcement, Dropped) {
	Rig := Prepare.Call()
	Rig.Run(Action)
	Notices := Rig.Calls("Notify")
	AssertEqual(1, Notices.Length)
	AssertEqual(t(Key), Notices[1][2])
	AssertFalse(Notices[1][2] == "" || Notices[1][2] == Key, "the user reads a sentence")
	AssertEqual(1, Rig.Logged("INFO", Announcement))

	Rig := Prepare.Call()
	Lines := []
	Watch(Line) {
		Lines.Push(Line)
		if InStr(Line, Announcement)
			_SysA3_Retire()
	}
	Body() {
		global _LOGGER_INFO_ENABLED
		Prior := _LOGGER_INFO_ENABLED
		_LOGGER_INFO_ENABLED := true
		LoggerSetTestSink(Watch)
		try return Action.Call()
		finally {
			LoggerClearTestSink()
			_LOGGER_INFO_ENABLED := Prior
		}
	}
	global _LifecycleLatestTransition
	Before := _LifecycleLatestTransition
	_SysA3_Logged(() => 0)
	try _SysA3_Unpaused(() => _SysA3_WithNative(Rig.Stubs(), Body))
	finally _LifecycleLatestTransition := Before
	AssertEqual(0, Rig.Calls("Notify").Length, "no notice after a reload: " . Announcement)
	AssertEqual(1, _SysA3_Count(Lines, "INFO", Dropped), "the dropped notice is logged")
}

_SysA3_NoDrive() {
	_SysA3_Notices(() => _SysA3Rig(), () => GestureSysEjectAllDisks(), "system_actions.no_disk_to_eject",
		"eject_all_disks: no removable drive.", "eject_all_disks was cancel")
}
Test("system actions: nothing to eject is said, unless a reload came first (sysa3-files)", _SysA3_NoDrive)

_SysA3_ExplorerRig(Selected, Directory := "") {
	Rig := _SysA3Rig()
	Rig.Fake.Active := { Hwnd: 0x100, Pid: 812, Class: "CabinetWClass" }
	Rig.Fake.Shell := _SysActions_Shell(0x100, "C:\sysa3", Selected)
	if (Directory != "")
		Rig.Fake.Directories[Directory] := ["C:\sysa3\dir\a", "C:\sysa3\dir\b"]
	return Rig
}

_SysA3_UnblockCounts() {
	Rig := _SysA3_ExplorerRig(["C:\sysa3\x", "C:\sysa3\y", "C:\sysa3\z"])
	Results := Map("C:\sysa3\x", "removed", "C:\sysa3\y", "removed", "C:\sysa3\z", "absent")
	Rig.Overrides["DeleteZoneIdentifier"] := (Path) => Results[Path]
	Rig.Run(() => GestureSysUnblockFileSelection())
	AssertEqual(1, Rig.Logged("INFO", "unblock_file_selection: 2 file(s) unblocked."))
	AssertEqual(0, Rig.Logged("ERROR", "could not be processed"))

	Rig := _SysA3_ExplorerRig(["C:\sysa3\x", "C:\sysa3\dir"], "C:\sysa3\dir")
	Rig.Overrides["DeleteZoneIdentifier"] := (Path) => (Path = "C:\sysa3\x" ? "removed" : "failed")
	Rig.Overrides["EnumerateUnblockFiles"] := (Dir) => { Files: ["C:\sysa3\dir\a", "C:\sysa3\dir\b"], Failed: 1 }
	Rig.Run(() => GestureSysUnblockFileSelection())
	AssertEqual(1, Rig.Logged("ERROR",
		"unblock_file_selection: 1 file(s) unblocked, 3 file(s) or folder(s) could not be processed."))
}
Test("system actions: unblocking counts what it removed and what it could not (sysa3-files)", _SysA3_UnblockCounts)

_SysA3_UnblockStops() {
	Rig := _SysA3_ExplorerRig(["C:\sysa3\x", "C:\sysa3\y"])
	Rig.Hooks["DeleteZoneIdentifier"] := _SysA3_Retire
	Rig.Run(() => GestureSysUnblockFileSelection())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Calls("DeleteZoneIdentifier").Length)
	AssertEqual(1, Rig.Logged("INFO", "before file mutation"))

	Rig := _SysA3_ExplorerRig(["C:\sysa3\x"])
	Rig.Hooks["ExplorerTabOf"] := _SysA3_Retire
	Rig.Hooks["ShellApplication"] := _SysA3_Retire
	Rig.Run(() => GestureSysUnblockFileSelection())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("DeleteZoneIdentifier").Length)
	AssertEqual(1, Rig.Logged("INFO", "after selection inspection"))
}
Test("system actions: unblocking stops when its authority goes (sysa3-files)", _SysA3_UnblockStops)

_SysA3_UnblockStaleWindow() {
	Rig := _SysA3_ExplorerRig(["C:\sysa3\x"])
	Target := { Hwnd: 0x100, Pid: 812, Class: "CabinetWClass" }
	Rig.Run(() => GestureSysUnblockFileSelection(0, Target))
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("WARNING", "unblock_file_selection refused: its original window target"))

	Rig.Fake.Snapshots[0x100] := Target.Clone()
	Rig.Hooks["ShellApplication"] := () => Rig.Fake.Snapshots.Clear()
	Rig.Run(() => GestureSysUnblockFileSelection(0, Target))
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("DeleteZoneIdentifier").Length)
	AssertEqual(1, Rig.Logged("WARNING", "unblock_file_selection refused before mutation"))
}
Test("system actions: unblocking needs the approved window before it deletes (sysa3-files)", _SysA3_UnblockStaleWindow)

_SysA3_NothingSelected() {
	_SysA3_Notices(() => _SysA3_ExplorerRig([]), () => GestureSysUnblockFileSelection(),
		"system_actions.no_file_selected", "no file is selected in Explorer.", "before its selection notice")
	Rig := _SysA3_ExplorerRig(["C:\sysa3\x"])
	Rig.Fake.Active := { Hwnd: 0x100, Pid: 812, Class: "Notepad" }
	Rig.Run(() => GestureSysUnblockFileSelection())
	AssertEqual(0, Rig.Calls("DeleteZoneIdentifier").Length, "another application has no selection")
	AssertEqual(1, Rig.Calls("Notify").Length)
}
Test("system actions: nothing selected is said, unless a reload came first (sysa3-files)", _SysA3_NothingSelected)
