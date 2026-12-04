; tests/unit/menu/test_menu_live_apply.ahk

; ==============================================================================
; MODULE: Tray Commands Applied Live
; DESCRIPTION:
; A tray command whose runtime reads its state at press time applies the
; change in place: the durable write publishes the state, the tray is rebuilt
; and no reload runs. A reload took ten to twelve seconds on the maintainer's
; machine, long enough to take the click for a failure (menu-live-apply-2026-12-03).
; The script-management chords are covered by test_script_control_submenu.ahk;
; this file covers the gesture slots.
; ==============================================================================

; How many reloads the stub recorded.
_MLA_ReloadCount() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText {
		if IsObject(Entry) && Entry.HasOwnProp("kind") && Entry.kind == "reload_preserving_suspend"
			Count += 1
	}
	return Count
}

; A gesture slot picked in the menu runs its new action at the next gesture:
; GestureRunSlotAction reads GestureAssignments, which the commit publishes.
_MLA_GestureSlotIsLive() {
	global ConfigurationFile, GestureAssignments
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldAssignments := GestureAssignments.Clone()
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Slot := GestureSlotIds()[1]
	try {
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(SetGestureSlotAction(Slot, "none", CountRebuild), "the gesture slot is cleared")
		AssertEqual("none", GestureAssignments[Slot], "the next gesture reads the new action")
		AssertTrue(SetGestureSlotAction(Slot, "tab_next", CountRebuild), "the gesture slot takes an action")
		AssertEqual("tab_next", GestureAssignments[Slot], "the next gesture runs it")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a gesture slot change never reloads")
		AssertEqual(2, Rebuilds, "each change rebuilds the tray once")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertEqual("tab_next", Parsed["gestures"][Slot], "the change is durable")
	} finally {
		GestureAssignments := OldAssignments
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a gesture slot's new action is live without a reload (menu-live-apply-2026-12-03)",
	_MLA_GestureSlotIsLive)

; The commands converted to live apply carry no reload, so a later edit that
; puts one back is caught even where no behaviour test reaches.
_MLA_ConvertedCommandsDoNotReload() {
	for Name in ["SetScriptShortcutAction", "SetScriptShortcutChordsOn", "ScriptShortcutsApplyScope",
			"_ScriptShortcutScopePlan", "ScriptShortcutsMenuFollow", "SetGestureSlotAction"] {
		Body := _StripFullLineComments(_DriverFuncBody(Name))
		Assert(Body != "", Name . " must exist for this scan to mean anything")
		AssertEqual(0, InStr(Body, "ReloadPreservingSuspend"), Name . " applies live and must not reload")
		AssertEqual(0, InStr(Body, "ConfigScopeCommitOperations"),
			Name . " must not take the terminal scope transaction, which settles through a reload")
	}
}
Test("menu live apply: the converted tray commands never reload (menu-live-apply-2026-12-03)",
	_MLA_ConvertedCommandsDoNotReload)
