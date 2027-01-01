; tests/unit/tray/test_tray_bootstrap_answers.ahk

; ==============================================================================
; MODULE: Tray Bootstrap Answers
; DESCRIPTION:
; What tray/bootstrap.ahk answers at its edges: the refusal of a missing command
; owner names it, only the dispatcher's own registration prunes the stale rows it
; tracked, a surface the authority does not declare as one is refused, and a
; command row without its command never borrows a capability.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Publication =======
; ==============================
; ==============================

_TBA_MissingOwnerIsNamed() {
	Err := _MWT_Thrown(() => _InstallNativeStartupTray(0, Menu()))
	AssertTrue(Err is TypeError)
	AssertEqual("Native startup tray requires a command owner", Err.Message)
}
Test("tray bootstrap answers: a missing command owner is named", _TBA_MissingOwnerIsNamed)

; Runs Install(Target) while the dispatcher prune is recorded, and returns the
; menus it was asked to prune. The dispatcher state is restored afterwards.
_TBA_PrunedBy(Install) {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences
	SavedEpoch := _MenuDispatcherEpoch, SavedSequences := _MenuDispatchClickSequences
	Target := Menu()
	Pruned := []
	try _MWT_Override(MenuDispatcher_PruneMenu, (Fn, MenuObj) => Pruned.Push(MenuObj), () => Install(Target))
	finally {
		Target.Delete()
		MenuDispatcher_PruneMenu(Target)
		_MenuDispatcherEpoch := SavedEpoch, _MenuDispatchClickSequences := SavedSequences
	}
	return { Pruned: Pruned, Target: Target }
}

_TBA_OnlyTheDispatcherRegistrationPrunes() {
	Result := _TBA_PrunedBy((Target) => AssertTrue(_InstallNativeStartupTray((*) => 0, Target)))
	AssertEqual(1, Result.Pruned.Length, "the dispatcher's own rows are pruned once they are replaced")
	AssertTrue(Result.Pruned[1] == Result.Target, "the published menu is the one pruned")
	Result := _TBA_PrunedBy((Target) => AssertTrue(_InstallNativeStartupTray((*) => 0, Target, (*) => 1)))
	AssertEqual(0, Result.Pruned.Length, "a registration port owns its own bookkeeping")
}
Test("tray bootstrap answers: only the dispatcher's own registration prunes the menu",
	_TBA_OnlyTheDispatcherRegistrationPrunes)





; =============================
; =============================
; ======= 2/ Projection =======
; =============================
; =============================

_TBA_UndeclaredSurfaceIsRefused() {
	Authority := _MWB_Authority()
	Authority["other"] := Authority["inert"]
	Authority.Delete("inert")
	AssertEqual("The complete shared startup surface is unavailable", _MWB_Project(Authority, "other").Message,
		"a fifth field shaped like a surface is still no surface")
	Authority := _MWB_Authority()
	Authority["inert"] := Map("label", "status label")
	AssertEqual("The complete shared startup surface is unavailable", _MWB_Project(Authority, "inert").Message,
		"a surface must be a list of rows")
}
Test("tray bootstrap answers: only a declared list of rows is a surface", _TBA_UndeclaredSurfaceIsRefused)

; A row of six fields whose command field is absent, beside owners whose names
; cover every other spelling: the row borrows none of them.
_TBA_RowWithoutCommandBorrowsNothing() {
	Authority := _MWB_Authority()
	Row := Authority["commands"][3]
	Row.Delete("command")
	Row["note"] := "no command"
	Commands := Map("suspend", MenuStartupSafeCommand((*) => 0), "reload", MenuStartupSafeCommand((*) => 0),
		"mutated", MenuStartupSafeCommand((*) => 0))
	Result := { Rows: 0, Message: "" }
	Call() {
		try Result.Rows := _TrayBootstrapProjectedRows("commands", Commands, "en")
		catch Error as Err
			Result.Message := Err.Message
	}
	_MWT_Override(SharedStartupTrayProjection, (Self, Locale) => Authority, Call)
	AssertEqual("Shared startup command has no unique native capability owner", Result.Message)
}
Test("tray bootstrap answers: a command row without its command borrows no owner",
	_TBA_RowWithoutCommandBorrowsNothing)

_TBA_UnknownLocale() {
	AssertEqual("en", SharedStartupTrayProjection("xx")["locale"], "a language the menu does not have starts in English")
	AssertThrows(() => SharedStartupTrayProjection(3), "a language is a name")
}
Test("tray bootstrap: a language without a menu starts in English (tray-bootstrap)", _TBA_UnknownLocale)
