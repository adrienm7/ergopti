; tests/unit/shortcuts/engine/system_native/test_sysa3_edges.ahk

; ==============================================================================
; MODULE: System Actions, narrow moments (Windows)
; DESCRIPTION:
; A reload between an announcement and the step it announces, a path Windows
; spells in another case, and an approval that holds no process.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Action and retires the lifecycle as soon as it logs Announcement.
_SysA3_RetiredAfter(Rig, Action, Announcement) {
	global _LifecycleLatestTransition
	Before := _LifecycleLatestTransition
	Answer := ""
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
		try Answer := Action.Call()
		finally {
			LoggerClearTestSink()
			_LOGGER_INFO_ENABLED := Prior
		}
	}
	_SysA3_Logged(() => 0)
	try _SysA3_Unpaused(() => _SysA3_WithNative(Rig.Stubs(), Body))
	finally _LifecycleLatestTransition := Before
	return { Answer: Answer, Lines: Lines }
}

_SysA3_ReloadBeforeRename() {
	State := _SysA3_State()
	Rig := _SysA3_FolderRig(State)
	Result := _SysA3_RetiredAfter(Rig, () => GestureSysNewTextFileHere(), "Created the text file")
	AssertEqual(false, Result.Answer)
	AssertEqual(1, _SysA3_Count(Result.Lines, "INFO", "before preparing its rename"))
	AssertEqual(0, State.Selected.Length, "no rename starts in Explorer after a reload")
}
Test("system actions: a reload after the file was created starts no rename (sysa3-edges)", _SysA3_ReloadBeforeRename)

_SysA3_ReloadBeforeSelectionNotice() {
	Rig := _SysA3_ExplorerRig([])
	Result := _SysA3_RetiredAfter(Rig, () => GestureSysUnblockFileSelection(), "no file is selected in Explorer.")
	AssertEqual(false, Result.Answer)
	AssertEqual(0, Rig.Calls("Notify").Length)
}
Test("system actions: a dropped selection notice answers that nothing was done (sysa3-edges)",
	_SysA3_ReloadBeforeSelectionNotice)

; Windows paths ignore case: the same folder and file spelled otherwise by
; Explorer are still the ones to select.
_SysA3_OtherCase() {
	State := _SysA3_State()
	State.Found := "c:\SYSA3\" . t("system_actions.new_text_file_name") . ".TXT"
	Rig := _SysA3_NewFile(State, (Rig) =>
		Rig.Hooks["CreateNewFile"] := () => Rig.Fake.Shell.Windows()[1].Document.Folder.Self.Path := "c:\SYSA3")
	AssertEqual(1, State.Selected.Length)
}
Test("system actions: the created file is found whatever case Explorer spells it (sysa3-edges)", _SysA3_OtherCase)

_SysA3_ApprovalWithoutProcess() {
	Rig := _SysA3Rig()
	Target := { Hwnd: 0x100, Pid: 812, Class: "CabinetWClass" }
	Rig.Run(() => _GestureScheduleConfirmedSystemAction("probe", (*) => 0, Target, SystemControl()))
	AssertEqual(true, Rig.Answer)
	AssertFalse(Target.HasOwnProp("ProcessLeaseDeferred"), "a window approval owes no process release")
	Rig.Run(() => _GestureScheduleConfirmedSystemAction("probe", (*) => 0, 0, SystemControl()))
	AssertEqual(true, Rig.Answer)
}
Test("system actions: a window approval carries no process debt (sysa3-edges)", _SysA3_ApprovalWithoutProcess)
