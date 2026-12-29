; tests/unit/tray/test_tray_state_tip_answers.ahk

; ==============================================================================
; MODULE: Tray State Tip Answers
; DESCRIPTION:
; What tray/state_tip.ahk says and draws beyond its happy path: a logo that comes
; back clears its missing state, the paused warning sign is frozen like the paused
; logo, each refusal is logged with the text it concerns, and the refused reveal
; names what is missing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Drawn states =======
; ===============================
; ===============================

_TSA_LogoThatReturnsClearsItsState(State) {
	Path := _TSI_Path("back.ico")
	AssertFalse(TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon, State.Log), "control: the file is missing")
	AssertEqual(t("accessibility.tray_tip_icon_missing"), TrayStateTipText(false))
	State.Present[Path] := true
	AssertTrue(TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon, State.Log))
	AssertEqual(t("accessibility.tray_tip"), TrayStateTipText(false), "a logo that is back is no longer said missing")
	AssertFalse(_TrayMissingStateIcons().Has(0))
}
Test("tray state tip answers: a logo that comes back clears its missing text",
	(*) => _TSI_With(_TSA_LogoThatReturnsClearsItsState))

_TSA_PausedWarningSignIsFrozen(State) {
	Path := _TSI_Path("paused.ico")
	AssertFalse(TrayApplyStateIcon(true, Path, State.Exists, State.SetIcon, State.Log))
	AssertEqual(1, State.Draws.Length)
	Draw := State.Draws[1]
	AssertEqual(3, Draw.Length, "the paused warning sign is drawn frozen")
	AssertEqual("user32.dll", Draw[1])
	AssertEqual(-101, Draw[2], "the warning sign is resource 101, named by its id")
	AssertEqual(true, Draw[3])
	AssertEqual(t("accessibility.tray_tip_paused_icon_missing"), TrayStateTipText(true))
}
Test("tray state tip answers: the paused warning sign is frozen like the paused logo",
	(*) => _TSI_With(_TSA_PausedWarningSignIsFrozen))





; ===============================
; ===============================
; ======= 2/ What is said =======
; ===============================
; ===============================

_TSA_RefusedWarningSignIsLogged(State) {
	Path := _TSI_Path("refused.ico")
	Lines := _MWT_Logged(() => TrayApplyStateIcon(false, Path, State.Exists, (*) => _TSI_Refuse(), State.Log))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "The warning sign for a missing tray icon could not be drawn",
		"injected draw refusal"), "the refused warning sign is logged with Windows' reason")
}
Test("tray state tip answers: a refused warning sign is logged with its reason",
	(*) => _TSI_With(_TSA_RefusedWarningSignIsLogged))

_TSA_DefaultLogNamesTheFile(State) {
	Path := _TSI_Path("default-log.ico")
	Lines := _MWT_Logged(() => TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "Tray icon file '" . Path . "' is missing", "Reinstall"),
		"without a log seam the missing file is logged by name")
	Lines := _MWT_Logged(() => TrayApplyStateIcon(false, Path, State.Exists, State.SetIcon))
	AssertEqual(0, _MWT_Count(Lines, Path), "the same missing file is logged once")
}
Test("tray state tip answers: a missing file is logged once by the default log",
	(*) => _TSI_With(_TSA_DefaultLogNamesTheFile))

_TSA_UnpublishedTextIsLogged() {
	Lines := _MWT_Logged(() => TrayPublishStateTip(true, (T) => false, (T) => false))
	AssertEqual(1, _MWT_Count(Lines, "[WARNING] [TrayMenu]",
		"The tray state text '" . TrayStateTipText(true) . "' was not published."))
	Lines := _MWT_Logged(() => TrayPublishStateTip(true, (T) => true, (T) => false))
	AssertEqual(0, _MWT_Count(Lines, "was not published"), "a published text says nothing")
}
Test("tray state tip answers: a text nobody published is logged with the text", _TSA_UnpublishedTextIsLogged)

_TSA_UnnamedRevealIsLogged() {
	Lines := _MWT_Logged(() => TrayRevealNamed("probe name", () => 0, (T) => false))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "The tray icon is shown without its name 'probe name'."))
	Lines := _MWT_Logged(() => TrayRevealNamed("probe name", () => 0, (T) => true))
	AssertEqual(0, _MWT_Count(Lines, "shown without its name"), "a named icon logs no error")
}
Test("tray state tip answers: only an icon shown unnamed is logged", _TSA_UnnamedRevealIsLogged)

_TSA_RefusedRevealSaysWhy() {
	Err := _MWT_Thrown(() => TrayRevealNamed("", () => 0, (T) => true))
	AssertTrue(Err is ValueError)
	AssertEqual("The tray icon needs its accessible name before it is shown", Err.Message)
	Err := _MWT_Thrown(() => TrayRevealNamed("name", 0, (T) => true))
	AssertTrue(Err is TypeError)
	AssertEqual("Revealing the tray icon requires its reveal owner", Err.Message)
}
Test("tray state tip answers: a refused reveal says what is missing", _TSA_RefusedRevealSaysWhy)
