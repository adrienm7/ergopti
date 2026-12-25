; tests/unit/metrics/adapters/test_live_restart_native.ahk

; ==============================================================================
; MODULE: Keystats Live Restart Native Test
; DESCRIPTION:
; The metrics master switch drains keystats and opens it again in a running
; driver. A child process runs the real initializer, the boot's capture
; modules and the drain twice over a private store: the drain used to latch
; the process into shutdown and the category store refused a second opening.
; ==============================================================================

; ahk-parallel: session-exclusive the capture modules register the clipboard observer and the session watchers.

#Requires AutoHotkey v2.0

_KLLR_Source(Root) {
	global _DriverDir
	Code := _KLWF_Source(Root)
	Fixture := FSReadStrict(_DriverDir . "\tests\fixtures\worker_live_foreground_body.ahk")
	AssertEqual(Fixture, SubStr(Code, StrLen(Code) - StrLen(Fixture) + 1))
	Code := SubStr(Code, 1, StrLen(Code) - StrLen(Fixture))
	DispatcherOwner := _KFCD_ClassOwner("HookDispatcherConst")
	AssertTrue(DispatcherOwner != "" && _DriverIsProductionSource(DispatcherOwner),
		"The capture modules' shared hook requires its genuine production owner")
	Code .= "#Include " . DispatcherOwner . "`n"
	; The network and clipboard adapters come first: their globals are read when
	; the capture modules' classes are built.
	for Name in ["_NI_QueryWlan", "NI_CollectWifiSnapshot", "CB_SetOwnershipObserverActive", "CB_DiscardOwnedNotifications",
			"KL_CaptureStart", "KL_Hook_Start", "KL_Watchers_Start", "KL_Mouse_Start", "KL_Sensors_Start",
			"KL_Topo_Start", "KL_AV_Start", "KL_Net_Start", "KL_Clip_Start", "KL_Roi_Start"] {
		Owner := _DriverProductionFileForSymbol(Name)
		AssertTrue(Owner != "" && _DriverIsProductionSource(Owner), "The capture graph must exist: " . Name)
		Code .= "#Include " . Owner . "`n"
	}
	return Code . FSReadStrict(_DriverDir . "\tests\fixtures\metrics\live_restart_body.ahk")
}

_KLLR_Case() {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Root := A_Temp . "\ergopti_live_restart_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Created := false, Handle := 0, Primary := 0, Retired := false
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}
	PreviousCritical := Critical("Off")
	try {
		Creation := FSCreateDirectoryExclusiveStrict(Root)
		Created := Creation is Integer && Creation == 1
		AssertTrue(Created, "The private subject directory must be acquired exclusively")
		Script := Root . "\subject.ahk"
		AssertTrue(FSWriteCreateDurable(Script, _KLLR_Source(Root . "\store")))
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut=UTF-8", Script, Root . "\store"], _KLWF_Completed.Bind(State))
		AssertTrue(Handle.start(), "The keystats subject must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed64(Started) < 2 * TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		for Line in StrSplit(StrReplace(State.Output . State.ErrorText, "`r`n", "`n"), "`n")
			if Trim(Line) != ""
				_TestPrint("# live-restart-child " . Line)
		AssertEqual(1, State.Calls, "The subject must settle within its bound")
		AssertEqual(0, State.Code, "Keystats must drain and open again in one process")
		AssertEqual("", State.ErrorText)
		AssertContains(State.Output, "PASS keystats-live-restart")
	} catch as Err {
		Primary := Err
	}
	try Retired := !IsObject(Handle) || ((Receipt := Handle.terminate()) is Integer && Receipt == 1)
	catch as Err {
		if !IsObject(Primary)
			Primary := Err
	}
	try {
		if Retired && Created
			DirDelete(Root, true)
	} finally Critical(PreviousCritical)
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired, "The subject must retire before its root is deleted")
}
Test("metrics-master-live-20261212: keystats drains and opens again in one process",
	_KLLR_Case)
