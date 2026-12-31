; tests/unit/keyboard/engine/tap_hold/test_menu_taphold_reset.ahk

; ==============================================================================
; MODULE: Reset to the shipped tap-holds, and the live follow-up (Windows)
; DESCRIPTION:
; The reset deletes the user's file: each reason not to is told by its own line,
; and nothing is deleted or followed after it. The follow-up of every change
; keeps the tray, the Win broker and the category switch in step, and reloads
; only when the broker cannot follow.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ What stops it =======
; ================================
; ================================

; Runs a reset whose steps are recorded, and pins the steps, the answer and the
; error it logs ("" for none).
_THME_AssertReset(Lines, Delete, Authorize, Reload, Answer, Steps, Error_) {
	Calls := []
	Lines.Length := 0
	Ports := []
	for Port in [["delete", Delete], ["authorize", Authorize], ["reload", Reload]]
		Ports.Push(_THME_Noted.Bind(Calls, Port[1], Port[2]))
	AssertEqual(Answer, _TH_ResetTapHoldConfig(Ports*), Error_)
	AssertEqual(Steps, _THME_Joined(Calls), Error_)
	Said := ""
	for Line in Lines
		if (InStr(Line, "ERROR|TapHoldMenu|") == 1)
			Said .= SubStr(Line, StrLen("ERROR|TapHoldMenu|") + 1)
	AssertEqual(Error_, Said)
}

_THME_ResetStepsBody(Seams, Lines, TargetPath) {
	Ask := "authorize() while critical", Ask_Delete := Ask . "; delete(" . TargetPath . ")"
	All := Ask_Delete . "; reload(reset_defaults, )"
	Boom := Error("boom")
	_THME_AssertReset(Lines, 1, 1, 1, 1, All, "")
	_THMG_AssertLogged(Lines, "INFO|TapHoldMenu|Resetting all tap-hold overrides from defaults (script='" . A_ScriptName
		. "', pid=" . DriverPid . ").")
	AssertEqual(0, _THME_Unsaved.Length)
	for Row in [
		[1, 0, 1, Ask, "Authorization before deleting '" . TargetPath . "' was refused. Reset was not applied."],
		[1, Boom, 1, Ask, "Authorization before deleting '" . TargetPath . "' failed: boom. Reset was not applied."],
		[0, 1, 1, Ask_Delete, "Could not delete '" . TargetPath . "': the delete adapter refused it. Reload was not requested."],
		[Boom, 1, 1, Ask_Delete, "Could not delete '" . TargetPath . "': boom. Reload was not requested."],
		[1, 1, 0, All, "Tap-hold defaults were reset, but Reload was refused."],
		[1, 1, "1", All, "Tap-hold defaults were reset, but Reload was refused."],
		[1, 1, Boom, All, "Tap-hold defaults were reset, but Reload failed: boom."],
	] {
		_THME_AssertReset(Lines, Row[1], Row[2], Row[3], false, Row[4], Row[5])
		AssertEqual(0, _ConfigWriteLeaseCurrent(TargetPath) is Object ? 1 : 0, "the file is free again")
	}
	AssertEqual(4, _THME_Unsaved.Length, "a file left as it was is told; a done reset is not said unsaved")
}
Test("tap-hold reset: each step that fails stops it and is told", () => _THME_In(_THME_ResetStepsBody))

_THME_ResetAdmissionBody(Seams, Lines, TargetPath) {
	global TapHold, _ConfigDir
	Refuse(Message, Answer := false) {
		_THME_AssertReset(Lines, 1, 1, 1, Answer, "", Message)
	}
	Kept := TapHold
	TapHold := 0
	Refuse("Cannot reset tap-holds before live state is initialized.")
	TapHold := Kept
	for Path in [false, ""] {
		Seams.Stub(_TH_TapHoldConfigPath, _THME_Answer.Bind(Path))
		Refuse("Cannot reset tap-holds before the target path is initialized.")
	}
	Seams.Stub(_TH_TapHoldConfigPath, _THME_Answer.Bind(TargetPath))
	Owner := _ConfigWriteLeaseTryAcquire(TargetPath, "thme-other")
	try Refuse("Cannot reset tap-holds: another configuration transaction is in progress.")
	finally _ConfigWriteLeaseRelease(Owner)
}
_THME_Answer(Value, *) => Value
Test("tap-hold reset: refused without a live state, a path or the file", () => _THME_In(_THME_ResetAdmissionBody))

_THME_ResetReceiptsBody(Seams, Lines, TargetPath) {
	Kinds := []
	Authorize() {
		Kinds.Push(_ConfigWriteLeaseCurrent(TargetPath).kind)
		return 1
	}
	AssertEqual(1, _TH_ResetTapHoldConfig((*) => 1, Authorize, (*) => 1))
	AssertEqual("tap-hold-reset", Kinds[1], "the transaction says whose it is")
	; Only the integer 1 lets the deletion go on, whoever answers.
	for Answer in ["1", 2] {
		Seams.Stub(_TH_AuthorizeTapHoldCommit, _THME_Answer.Bind(Answer))
		Deleted := []
		AssertEqual(false, _TH_ResetTapHoldConfig((Path) => (Deleted.Push(Path), 1), 0, (*) => 1))
		AssertEqual(0, Deleted.Length, "nothing is deleted without a clear permission")
	}
	Seams.Stub(_TH_AuthorizeTapHoldCommit, _THME_Answer.Bind(1))
	for Answer in [0, "1"] {
		Owner := _ConfigWriteLeaseCurrent(TargetPath)
		if (Owner is Object)
			_THME_ReleaseForReal(Owner)
		Seams.Stub(_ConfigWriteLeaseRelease, _THME_Answer.Bind(Answer))
		_THME_AssertReset(Lines, 1, 1, 1, false, "delete(" . TargetPath . ")",
			"The tap-hold reset owner could not be released; Reload was not requested.")
	}
}
; Releases through the driver's own function, then puts the stand-in back.
_THME_ReleaseForReal(Owner) {
	StandIn := _ConfigWriteLeaseRelease.GetOwnPropDesc("Call")
	_ConfigWriteLeaseRelease.DeleteProp("Call")
	try AssertTrue(_ConfigWriteLeaseRelease(Owner), "the file is freed between two cases")
	finally _ConfigWriteLeaseRelease.DefineProp("Call", StandIn)
}
Test("tap-hold reset: only an exact receipt counts", () => _THME_In(_THME_ResetReceiptsBody))

_THME_ResetAdaptersBody(Seams, Lines, TargetPath) {
	Deleted := []
	_THME_Record(Seams, FSDeleteStrict, Deleted, "delete")
	_THME_Record(Seams, _TH_FollowTapHoldReset, Deleted, "follow")
	for Wrong in [1, "", Map()] {
		for Index in [1, 2, 3] {
			Ports := [0, 0, 0]
			Ports[Index] := Wrong
			Lines.Length := 0
			AssertEqual(false, _TH_ResetTapHoldConfig(Ports*))
			AssertEqual("ERROR|TapHoldMenu|Refusing reset with an invalid transaction adapter.", _THME_Joined(Lines))
		}
	}
	AssertEqual(0, Deleted.Length, "nothing is deleted through half a set of adapters")
	AssertEqual(1, _TH_ResetTapHoldConfig())
	AssertEqual("delete(" . TargetPath . "); follow(" . TargetPath . ")", _THME_Joined(Deleted))
}
Test("tap-hold reset: a wrong adapter is refused, none uses the driver's own", () => _THME_In(_THME_ResetAdaptersBody))

_THME_ResetCommandBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, _TH_ResetTapHoldConfig, Calls, "reset", "done")
	AssertEqual("done", _TH_ResetAllToDefaults("name", 1, "menu"))
	AssertEqual("done", _THME_Held(_TH_ResetAllToDefaults))
	AssertEqual("reset(); reset()", _THME_Joined(Calls), "the menu's own arguments are no adapters")
}
Test("tap-hold reset: the command runs it outside Critical", () => _THME_In(_THME_ResetCommandBody))





; =======================================
; =======================================
; ======= 2/ What follows a reset =======
; =======================================
; =======================================

; The shipped keys as the loader reads them once the user's file is gone.
_THME_ResetIsLiveBody(Seams, Lines, TargetPath) {
	global TapHold, CategoryEnabled, _SharedDir
	Calls := []
	Load(Path, Defaults) {
		Calls.Push("load " . Path . " over " . Defaults)
		return Map("keys", Map("tab", Map("tap_action", "copy")))
	}
	Seams.Stub(LoadTapHoldToml, Load)
	_THME_Record(Seams, HomeRowLoad, Calls, "home row")
	_THME_Record(Seams, _TH_FollowTapHoldMenu, Calls, "follow", "followed")
	State := MasterGateState()
	Intent := State["tap_hold"], Categories := CategoryEnabled.Clone()
	try {
		for Row in [[false, false, 1, 0], [true, true, 1, 1], [true, false, 0, 1]] {
			State["initialized"] := Row[1], State["tap_hold"] := "untouched"
			CategoryEnabled["TapHolds"] := Row[2]
			Calls.Length := 0
			AssertEqual("followed", _TH_FollowTapHoldReset(TargetPath, 0))
			AssertEqual("load " . TargetPath . " over " . _SharedDir . "\tap_hold\data\defaults.toml; home row("
				. TargetPath . "); follow(reset_defaults, , 0)", _THME_Joined(Calls))
			AssertEqual(Row[3], TapHold["keys"].Count, "no key is live while the tap-holds are off")
			if Row[4]
				AssertEqual("copy", State["tap_hold"]["keys"]["tab"]["tap_action"], "they come back when switched on")
			else
				AssertEqual("untouched", State["tap_hold"], "the switches are not read yet")
		}
	} finally {
		State["initialized"] := false, State["tap_hold"] := Intent
		CategoryEnabled := Categories
	}
}
Test("tap-hold reset: the shipped keys are live at once, unless the tap-holds are off", () => _THME_In(_THME_ResetIsLiveBody))





; =====================================
; =====================================
; ======= 3/ Following a change =======
; =====================================
; =====================================

_THME_FollowBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, KeyboardShortcutsFollowBroker, Calls, "broker", true)
	_THME_Record(Seams, _TH_FollowNavLayer, Calls, "layer")
	_THME_Record(Seams, MenuFollowLiveChange, Calls, "menu")
	_THME_Record(Seams, ReloadPreservingSuspend, Calls, "reload", 1)
	Steps := "broker(); layer(); menu(TapHoldMenu, rebuild)"
	AssertEqual(1, _TH_FollowTapHoldMenu("tap_set", "tab", "rebuild"))
	AssertEqual(Steps, _THME_Joined(Calls))
	Applied := "INFO|TapHoldMenu|Tap-hold change '{1}' on key '{2}' applied live, without a reload (pid=" . DriverPid . ")."
	_THMG_AssertLogged(Lines, Format(Applied, "tap_set", "tab"))
	_TH_FollowTapHoldMenu("disable_all")
	_THMG_AssertLogged(Lines, Format(Applied, "disable_all", ""))
	Calls.Length := 0
	AssertEqual(1, _THME_Held(_TH_FollowTapHoldMenu.Bind("tap_set", "tab", "rebuild")))
	AssertEqual(Steps, _THME_Joined(Calls), "no step runs while critical")
}
Test("tap-hold follow-up: the broker, the layer and the tray follow a change", () => _THME_In(_THME_FollowBody))

_THME_FollowByReloadBody(Seams, Lines, TargetPath) {
	Calls := []
	_THME_Record(Seams, KeyboardShortcutsFollowBroker, Calls, "broker", false)
	_THME_Record(Seams, _TH_FollowNavLayer, Calls, "layer")
	_THME_Record(Seams, MenuFollowLiveChange, Calls, "menu")
	for Row in [[1, 1], [0, 0], ["1", 0], [2, 0], [Error("boom"), 0]] {
		Calls.Length := 0
		_THME_Record(Seams, ReloadPreservingSuspend, Calls, "reload", Row[1])
		AssertEqual(Row[2], _TH_FollowTapHoldMenu("tap_set", "tab"), "whether the reload was launched")
		AssertEqual("broker(); reload()", _THME_Joined(Calls), "the reload reads everything again")
	}
	_THMG_AssertLogged(Lines, "ERROR|TapHoldMenu|Tap-hold change 'tap_set' on key 'tab': the Win broker could not follow it, reloading.")
}
Test("tap-hold follow-up: a broker that cannot follow reloads instead", () => _THME_In(_THME_FollowByReloadBody))
