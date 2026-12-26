; tests/unit/tray/test_tray_state_icon.ahk

; ==============================================================================
; MODULE: Tray State Icon Tests
; DESCRIPTION:
; Drives tray/state_tip.ahk through its seams and its native defaults: which
; file and freeze flag each pause state draws, what a missing or unusable path
; leaves behind, who receives the tray text, and what is refused before the icon
; is revealed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with recorders for the file check, the icon draw and the missing-file
; log, then forgets every missing state the body left behind.
_TSI_With(Body) {
	State := { Present: Map(), Draws: [], Logs: [], Checks: [] }
	State.Exists := (Path) => (State.Checks.Push(Path), State.Present.Has(Path) ? "A" : "")
	State.SetIcon := (Args*) => State.Draws.Push(Args)
	State.Log := (Path) => State.Logs.Push(Path)
	Saved := _TrayMissingStateIcons().Clone()
	_TrayMissingStateIcons().Clear()
	try Body(State)
	finally {
		_TrayMissingStateIcons().Clear()
		for Key, Value in Saved
			_TrayMissingStateIcons()[Key] := Value
	}
}

; A path no other test has logged, since each missing file is logged once per process.
_TSI_Path(Name) {
	static Serial := 0
	Serial += 1
	return "Z:\tray-state\" . A_TickCount . "-" . Serial . "\" . Name
}





; ===============================
; ===============================
; ======= 2/ Drawn states =======
; ===============================
; ===============================

_TSI_RunningIconIsNotFrozen(State) {
	Path := _TSI_Path("on.ico")
	State.Present[Path] := true
	AssertTrue(TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon, State.Log))
	AssertEqual(1, State.Draws.Length)
	AssertEqual(1, State.Draws[1].Length, "the running icon leaves AutoHotkey free to swap it")
	AssertEqual(Path, State.Draws[1][1])
	AssertEqual(0, State.Logs.Length)
	AssertEqual(0, _TrayMissingStateIcons().Count)
}
Test("tray state icon: the running logo is drawn from its own file, not frozen",
	(*) => _TSI_With(_TSI_RunningIconIsNotFrozen))

_TSI_PausedIconIsFrozen(State) {
	Path := _TSI_Path("off.ico")
	State.Present[Path] := true
	AssertTrue(TrayApplyStateIcon(true, Path, State.Exists, State.SetIcon, State.Log))
	AssertEqual(1, State.Draws.Length)
	AssertEqual(3, State.Draws[1].Length)
	AssertEqual(Path, State.Draws[1][1])
	AssertFalse(State.Draws[1].Has(2), "no icon number is forced on a logo file")
	AssertEqual(true, State.Draws[1][3], "the paused logo is frozen")
}
Test("tray state icon: the paused logo is drawn frozen", (*) => _TSI_With(_TSI_PausedIconIsFrozen))

_TSI_MissingRunningLogo(State) {
	Path := _TSI_Path("on.ico")
	AssertFalse(TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon, State.Log))
	AssertEqual(1, State.Draws.Length)
	AssertEqual(2, State.Draws[1].Length, "the running warning sign is not frozen")
	AssertEqual("user32.dll", State.Draws[1][1])
	AssertEqual(-101, State.Draws[1][2])
	AssertEqual(t("accessibility.tray_tip_icon_missing"), TrayStateTipText(false))
	AssertEqual(t("accessibility.tray_tip_paused"), TrayStateTipText(true), "the paused state is not affected")
	; A second missing file is a second problem: it is logged under its own name.
	Other := _TSI_Path("off.ico")
	TrayApplyStateIcon(true, Other, State.Exists, State.SetIcon, State.Log)
	AssertEqual(2, State.Logs.Length)
	AssertEqual(Path, State.Logs[1])
	AssertEqual(Other, State.Logs[2])
}
Test("tray state icon: a missing running logo draws the warning sign and says so",
	(*) => _TSI_With(_TSI_MissingRunningLogo))

_TSI_UnusablePaths(State) {
	State.Present[""] := true
	State.Present[5] := true
	for Path in ["", 5] {
		AssertFalse(TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon, State.Log),
			"an unusable path is never drawn")
		AssertEqual("user32.dll", State.Draws[State.Draws.Length][1])
	}
	AssertEqual(0, State.Checks.Length, "the file check is not asked about an unusable path")
}
Test("tray state icon: an empty or non-text path draws the warning sign",
	(*) => _TSI_With(_TSI_UnusablePaths))

_TSI_RefusedWarningSign(State) {
	Path := _TSI_Path("off.ico")
	Result := TrayApplyStateIcon(true, Path, State.Exists, (*) => _TSI_Refuse(), State.Log)
	AssertEqual(false, Result, "a refused warning sign is reported, not thrown")
	AssertEqual(t("accessibility.tray_tip_paused_icon_missing"), TrayStateTipText(true))
}
_TSI_Refuse() {
	throw Error("injected draw refusal")
}
Test("tray state icon: a refused warning sign does not escape the pause",
	(*) => _TSI_With(_TSI_RefusedWarningSign))





; ==================================
; ==================================
; ======= 3/ Text and reveal =======
; ==================================
; ==================================

_TSI_PublishReportsTheAnswer() {
	Seen := []
	AssertFalse(TrayPublishStateTip(false, (T) => false, (T) => (Seen.Push(T), false)),
		"a refused text is reported")
	AssertEqual(TrayStateTipText(false), Seen[1], "the layer is offered the state's own text")
	AssertTrue(TrayPublishStateTip(true, (T) => Assert(false, "not written"), (T) => (Seen.Push(T), true)))
	AssertEqual(TrayStateTipText(true), Seen[2])
}
Test("tray state tip: the layer is offered the text and a refused write is reported",
	_TSI_PublishReportsTheAnswer)

_TSI_PublishDefaultsWriteTheIcon() {
	Saved := A_IconTip
	try {
		A_IconTip := "stale"
		AssertTrue(TrayPublishStateTip(true))
		AssertEqual(TrayStateTipText(true), A_IconTip)
		A_IconTip := "stale"
		AssertTrue(TrayRevealNamed("named by default", () => 0))
		AssertEqual("named by default", A_IconTip)
	} finally A_IconTip := Saved
}
Test("tray state tip: without seams the text reaches the real tray icon", _TSI_PublishDefaultsWriteTheIcon)

_TSI_RevealRefusals() {
	Calls := []
	SetFn := (T) => (Calls.Push("set"), true)
	RevealFn := () => Calls.Push("reveal")
	for Name in ["", 7] {
		Caught := 0
		try TrayRevealNamed(Name, RevealFn, SetFn)
		catch ValueError as Err
			Caught := Err
		AssertTrue(Caught is ValueError, "an icon without a textual name is refused")
	}
	Caught := 0
	try TrayRevealNamed("name", 0, SetFn)
	catch TypeError as Err
		Caught := Err
	AssertTrue(Caught is TypeError, "there must be something to reveal with")
	AssertEqual(0, Calls.Length, "a refusal neither names nor shows the icon")
}
Test("tray state tip: an unnamed or unrevealable icon is refused before any write", _TSI_RevealRefusals)

_TSI_UnnamedWhenWriteIsNotTrue() {
	Shown := []
	AssertEqual(false, TrayRevealNamed("name", () => Shown.Push(1), (T) => ""))
	AssertEqual(1, Shown.Length, "the only control surface still appears")
}
Test("tray state tip: a write that does not answer true counts as unnamed", _TSI_UnnamedWhenWriteIsNotTrue)
