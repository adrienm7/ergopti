; tests/unit/settings/engine/scope/test_scope_handover.ahk

; ==============================================================================
; MODULE: Scope Handover Tests
; DESCRIPTION:
; What a restore or a clear hands to its collaborators and leaves alone: the
; parameter owner it consults, the tap-holds of the user it does not touch, and
; the exact backup without which nothing of the configuration is rewritten.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Owners =======
; =========================
; =========================

; Each plan of a scope consults the owner of the action parameters: the
; caller's, or the driver's own, so a clear never drops a foreign parameter.
_SHO_ParameterOwner() {
	Plans := [], Seams := _TXM_Seams()
	Seams.Stub(ManifestScopePlan, (Args*) => (Plans.Push(Args[4]), { presets: [], operations: [] }))
	Seams.Stub(ConfigScopeCommitOperations, (Args*) => (Args[3].Call(), "receipt"))
	Owned := Map("action_parameter_domain", (*) => "")
	try {
		AssertEqual("receipt", ConfigScopeApply("keyboard_layout", "clear", Map(), Map("owners", Owned)))
		AssertEqual("receipt", ConfigScopeApply("keyboard_layout", "clear", Map()))
	} finally Seams.Restore()
	AssertEqual(4, Plans.Length, "a scope is planned on entry, then under the lease")
	Loop 2 {
		AssertTrue(Plans[A_Index] == Owned, "the caller's owner decides, plan " . A_Index)
		AssertEqual(1, Plans[A_Index + 2].Count)
		AssertTrue(Plans[A_Index + 2]["action_parameter_domain"] == ConfigScopeActionParameterDomain,
			"the driver's own owner is the default, plan " . A_Index)
	}
}
Test("scope handover: every plan consults the owner of the action parameters", _SHO_ParameterOwner)

; Eighteen characters before a real parameter key are not its section.
_SHO_ForeignParameterPath() {
	Key := "gesture__tap_4__open_url"
	AssertEqual("gesture", ConfigScopeActionParameterDomain("action_parameters." . Key))
	AssertEqual("", ConfigScopeActionParameterDomain("private_settings_." . Key),
		"a setting of another section is no parameter to clear")
}
Test("scope handover: a key of another section is no action parameter", _SHO_ForeignParameterPath)





; =============================
; =============================
; ======= 2/ Live state =======
; =============================
; =============================

_SHO_DeletedLeaf() {
	global Features
	Features["layout"]["ergopti_variant"] := "changed"
	ConfigScopeDesiredStateSwap([_SSP_Delete("layout", "ergopti_variant")], _SSP_None).Call()
	AssertEqual(ManifestDefaultFor("layout.ergopti_variant"),
		MasterGateState()["features"].Get("layout", Features["layout"])["ergopti_variant"],
		"the user's setting is back to its manifest default")
}
Test("scope handover: a cleared setting takes its manifest default live", _SSP_World.Bind(_SHO_DeletedLeaf))

; The tap-holds of the user are not part of a change that names none: neither
; the running keys nor the retained intent is replaced.
_SHO_TapHoldsLeftAlone(Initialized) {
	global TapHold, Features
	State := MasterGateState()
	State["initialized"] := Initialized
	Running := TapHold, Intent := State["tap_hold"]
	ConfigScopeDesiredStateSwap([_SSP_Row("llm", "max_tokens", 7)], _SSP_None).Call()
	AssertEqual(7, Features["llm"]["max_tokens"], "the change itself is published")
	AssertTrue(TapHold == Running, "the running tap-holds are the same object")
	AssertTrue(State["tap_hold"] == Intent, "the retained tap-holds are the same object")
}
Test("scope handover: a change without tap-holds leaves them alone",
	_SSP_World.Bind(_SHO_TapHoldsLeftAlone.Bind(true)))
Test("scope handover: a change before the gates are ready retains no tap-hold intent",
	_SSP_World.Bind(_SHO_TapHoldsLeftAlone.Bind(false)))

; The intent still knows the root, the running driver does not: nothing could
; receive the new settings, so the scope is refused.
_SHO_RootOnlyInIntent() {
	global Features
	MasterGateState()["features"] := Map("layout", Features["layout"])
	Features.Delete("layout")
	AssertContains(_SCR_Message(ConfigScopeDesiredStateSwap.Bind(
		[_SSP_Row("category_enabled", "layout", true)], _SSP_None)),
		"A scope root names no runtime setting: layout")
}
Test("scope handover: a gate whose running settings are missing refuses the scope",
	_SSP_World.Bind(_SHO_RootOnlyInIntent))





; ==========================
; ==========================
; ======= 3/ Backups =======
; ==========================
; ==========================

; Writes the exact backup, then answers something else than success.
_SHO_DoubtfulBackup(Answer, Path, Content) {
	FSWriteCreateDurable(Path, Content)
	return Answer
}

_SHO_Commit(Live, Fixture) => Live
	? ConfigScopeCommitLive("sample", "clear", _SCR_Operations, (*) => (*) => 0, Fixture.options)
	: _SCR_Commit(Fixture)

_SHO_BackupAnswers(Live, Fixture, Seams, Held) {
	for Answer in ["1", 2, 0] {
		Lines := [], Notices := _SOR_Notices(Fixture)
		Fixture.options["stamp"] := "answer-" . A_Index
		Fixture.options["backup"] := _SHO_DoubtfulBackup.Bind(Answer)
		Seams.Logs(Lines)
		Receipt := _SHO_Commit(Live, Fixture)
		AssertEqual("refused", Receipt["status"], "answer " . A_Index)
		AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]), "the backup itself is exact")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path), "the settings of the user are untouched")
		AssertContains(_SOR_Text(Lines), "The exclusive scoped backup could not be created and verified.")
		AssertEqual(1, Notices.Length, "the user is told once")
		AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices[1])
	}
}
Test("scope handover: a reload scope writes nothing without a confirmed backup",
	_SCR_Run.Bind(_SHO_BackupAnswers.Bind(false)))
Test("scope handover: a live scope writes nothing without a confirmed backup",
	_SCR_Run.Bind(_SHO_BackupAnswers.Bind(true)))
