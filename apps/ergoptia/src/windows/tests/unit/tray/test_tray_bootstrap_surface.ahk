; tests/unit/tray/test_tray_bootstrap_surface.ahk

; ==============================================================================
; MODULE: Tray Bootstrap Surface Tests
; DESCRIPTION:
; Drives the refusals of tray/bootstrap.ahk on a real native menu: a startup
; root without a command owner, a refused row, a foreign surface or command set,
; and what the menu, the dispatcher and the critical state hold afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Command publication ========
; =======================================
; =======================================

_TBS_ProbeMenu() {
	Probe := Menu()
	Probe.Add("previous row", (*) => 0)
	return Probe
}

_TBS_Commands() {
	Commands := Map()
	for Id in ["suspend", "reload", "quit"]
		Commands[Id] := MenuStartupSafeCommand((*) => 0)
	return Commands
}

_TBS_NoCommandOwnerKeepsTheRoot() {
	Probe := _TBS_ProbeMenu()
	Caught := 0
	try _InstallNativeStartupTray(0, Probe)
	catch TypeError as Err
		Caught := Err
	AssertTrue(Caught is TypeError)
	AssertEqual(1, TrayMenuItemCount(Probe))
	AssertEqual("previous row", TrayMenuItemCaption(Probe, 0))
}
Test("tray bootstrap surface: a root without a command owner is refused untouched",
	_TBS_NoCommandOwnerKeepsTheRoot)

_TBS_RefusedRowNamesItsCommand() {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences
	SavedEpoch := _MenuDispatcherEpoch, SavedSequences := _MenuDispatchClickSequences
	Probe := _TBS_ProbeMenu()
	Previous := Critical("Off")
	Registered := []
	try {
		Caught := 0
		try _InstallNativeStartupTray((*) => 0, Probe,
			(Target, Label, Callback) => (Registered.Push(Label), Registered.Length == 1 ? 1 : 0))
		catch Error as Err
			Caught := Err
		AssertTrue(Caught is Error && InStr(Caught.Message, "reload"), "the refused row is named")
		AssertEqual(2, Registered.Length, "publication stops at the first refusal")
		AssertEqual(0, A_IsCritical, "the caller's critical state is restored after a refusal")
		AssertEqual(0, TrayMenuItemCount(Probe), "the replaced root is not left beside new rows")
		AssertTrue(_MenuDispatcherEpoch != SavedEpoch, "the replacement retires earlier registrations")
	} finally {
		Critical(Previous)
		_MenuDispatcherEpoch := SavedEpoch, _MenuDispatchClickSequences := SavedSequences
	}
}
Test("tray bootstrap surface: a refused command row fails loudly and restores the caller",
	_TBS_RefusedRowNamesItsCommand)

_TBS_DefaultTargetsTheTray() {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences
	SavedEpoch := _MenuDispatcherEpoch, SavedSequences := _MenuDispatchClickSequences
	try {
		A_TrayMenu.Delete()
		AssertTrue(_InstallNativeStartupTray((*) => 0))
		AssertEqual(3, TrayMenuItemCount(A_TrayMenu))
		AssertTrue(_InstallSafeBootstrapTray("inert probe"))
		AssertEqual(1, TrayMenuItemCount(A_TrayMenu))
		AssertEqual("inert probe", TrayMenuItemCaption(A_TrayMenu, 0))
	} finally {
		A_TrayMenu.Delete()
		MenuDispatcher_PruneMenu(A_TrayMenu)
		_MenuDispatcherEpoch := SavedEpoch, _MenuDispatchClickSequences := SavedSequences
	}
}
Test("tray bootstrap surface: without a menu both roots publish to the tray itself",
	_TBS_DefaultTargetsTheTray)





; ================================
; ================================
; ======= 2/ Projection ==========
; ================================
; ================================

_TBS_AssertProjectionRefused(Surface, Commands, Why) {
	Caught := 0
	try _TrayBootstrapProjectedRows(Surface, Commands, "en")
	catch Error as Err
		Caught := Err
	AssertTrue(Caught is Error, Why)
}

_TBS_ForeignSurfacesAreRefused() {
	_TBS_AssertProjectionRefused("locale", Map(), "a metadata field is no surface")
	_TBS_AssertProjectionRefused("locale", Map("a", 1, "b", 2), "a metadata field of the right length is no surface")
	_TBS_AssertProjectionRefused("unknown", Map(), "an undeclared surface is refused")
}
Test("tray bootstrap surface: only the declared startup surfaces are projected",
	_TBS_ForeignSurfacesAreRefused)

_TBS_CommandSetMustMatch() {
	AssertEqual(3, _TrayBootstrapProjectedRows("commands", _TBS_Commands(), "en").Length, "control")
	_TBS_AssertProjectionRefused("commands", Map(), "no owner at all")
	Extra := _TBS_Commands()
	Extra["extra"] := MenuStartupSafeCommand((*) => 0)
	_TBS_AssertProjectionRefused("commands", Extra, "an owner too many")
	Renamed := _TBS_Commands()
	Renamed.Delete("quit")
	Renamed["other"] := MenuStartupSafeCommand((*) => 0)
	_TBS_AssertProjectionRefused("commands", Renamed, "a declared command without its owner")
	Unsafe := _TBS_Commands()
	Unsafe["quit"] := (*) => 0
	_TBS_AssertProjectionRefused("commands", Unsafe, "an uncertified callback cannot own a startup command")
	_TBS_AssertProjectionRefused("commands", ["a", "b", "c"], "owners must be keyed by command")
}
Test("tray bootstrap surface: every startup command needs its own certified owner",
	_TBS_CommandSetMustMatch)

_TBS_PreparedRowsCarryTheirOwners() {
	Commands := _TBS_Commands()
	Rows := _TrayBootstrapProjectedRows("commands", Commands, "en")
	for Index, Id in ["suspend", "reload", "quit"] {
		AssertEqual(Id, Rows[Index].Id)
		AssertTrue(Rows[Index].Callback == Commands[Id], Id . " keeps its own owner")
	}
	Inert := _TrayBootstrapProjectedRows("inert", Map(), "en")
	AssertEqual(1, Inert.Length)
	AssertFalse(Inert[1].HasOwnProp("Callback"), "the inert row has no command authority")
}
Test("tray bootstrap surface: rows are prepared with their own command owner",
	_TBS_PreparedRowsCarryTheirOwners)

_TBS_ActiveLocaleIsTheDefault() {
	global _I18nLocale
	Saved := _I18nLocale
	try {
		_I18nLocale := "fr"
		AssertEqual(TrayBootstrapInertLabel("fr"), _TrayBootstrapProjectedRows("inert", Map())[1].Label)
		AssertTrue(TrayBootstrapInertLabel("fr") != TrayBootstrapInertLabel("en"), "control: the locales differ")
	} finally _I18nLocale := Saved
}
Test("tray bootstrap surface: without a locale the active one is projected", _TBS_ActiveLocaleIsTheDefault)

_TBS_LabelMustBeText() {
	Probe := _TBS_ProbeMenu()
	Caught := 0
	try _InstallSafeBootstrapTray(5, Probe)
	catch ValueError as Err
		Caught := Err
	AssertTrue(Caught is ValueError)
	AssertEqual("previous row", TrayMenuItemCaption(Probe, 0))
}
Test("tray bootstrap surface: a non-text inert label is refused before retirement", _TBS_LabelMustBeText)
