; tests/unit/settings/engine/scope/test_scope_obsolete_sources.ahk

; ==============================================================================
; MODULE: Scope Obsolete Source Tests
; DESCRIPTION:
; Which stored values a restore or a clear must leave in config.toml because
; the driver no longer reads them, down to one field of an inline table, and
; what a rollback that itself fails leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Obsolete settings =======
; ====================================
; ====================================

; The obsolete paths of a source, one per line, « * » after a value that no
; table can stand under.
_SOS_Entries(Source) {
	Text := ""
	for Entry in ConfigObsoleteSourceEntries(Source) {
		Path := ""
		for Part in Entry.parts
			Path .= (Path == "" ? "" : "/") . Part
		Text .= Path . (Entry.descendants ? "*" : "") . "`n"
	}
	return Text
}

_SOS_Classes() {
	for Case_ in [
			["[layout]`nergopti_base = true`n", "", "a readable setting"],
			['[layout]`nergopti_base = "yes"`n', "layout/ergopti_base*`n", "a setting of another type"],
			["[hotstrings]`nautocorrection = { names = 1 }`n", "", "an unknown field of a known table"],
			["[hotstrings]`nautocorrection = 5`n", "hotstrings/autocorrection*`n", "a table that became a value"],
			['[category_enabled]`nlayout = "yes"`n', "category_enabled/layout*`n",
				"a setting another module reads, of another type"],
			['[private]`nnote = "x"`n[_draft]`nnote = 1`n[updater]`nother = 1`n', "", "settings of nobody known"],
			["ahk = 1`nupdater = 2`n_note = 3`n", "", "values at the top of the file"],
			['[shortcuts.personal]`n_mine = "yes"`nupdater = "yes"`n',
				"shortcuts/personal/_mine*`nshortcuts/personal/updater*`n",
				"a personal switch is judged by its section, whatever its name"]]
		AssertEqual(Case_[2], _SOS_Entries(Case_[1]), Case_[3])
}
Test("obsolete source: only a setting the driver no longer reads is protected", _SOS_Classes)

; One wrong field does not hide its neighbors, nor protect the valid ones.
_SOS_Fields() {
	Feature := "hotstrings/autocorrection/brands_consumer/"
	for Source in ['[hotstrings.autocorrection]`nbrands_consumer = { enabled = "yes", time_activation_seconds = "no" }`n',
			'[hotstrings.autocorrection.brands_consumer]`nenabled = "yes"`ntime_activation_seconds = "no"`n']
		AssertEqual(Feature . "enabled*`n" . Feature . "time_activation_seconds*`n", _SOS_Entries(Source),
			"source " . A_Index)
	AssertEqual(Feature . "enabled*`n",
		_SOS_Entries("[hotstrings.autocorrection]`nbrands_consumer = { enabled = 5, time_activation_seconds = 1 }`n"))
}
Test("obsolete source: each field of a feature is judged alone", _SOS_Fields)

; A private name, in a table or at the top of the file, belongs to nobody the
; settings know: a restore goes past it without asking who owns it.
_SOS_PrivateNames() {
	Asked := [], Seams := _TXM_Seams()
	Seams.Replaced.Push({ target: TomlConfigUnknownKind, previous: 0 })
	TomlConfigUnknownKind.DefineProp("Call",
		{ Call: (Self, Features, Section, Key, &Owner := "") => (Owner := "", Asked.Push(Section . "." . Key), "leaf") })
	try {
		AssertEqual(0, ConfigObsoleteSourceEntries("[private]`na = 1`n").Length)
		AssertEqual(1, Asked.Length, "the owner of any other setting is looked for")
		for Source in ["[_draft]`na = 1`n", "_note = 3`n"] {
			AssertEqual(0, ConfigObsoleteSourceEntries(Source).Length, Source)
			AssertEqual(1, Asked.Length, "nobody is asked about " . Source)
		}
	} finally Seams.Restore()
}
Test("obsolete source: a private name is passed over without a question", _SOS_PrivateNames)





; ======================================
; ======================================
; ======= 2/ Rollbacks that fail =======
; ======================================
; ======================================

_SOS_RollbackThrows(Fixture, Seams, Held) {
	Lines := []
	Seams.Logs(Lines)
	Seams.Stub(ConfigTransitionCommitOwned, _SCR_RefusingCommit.Bind(Held))
	Seams.Stub(ConfigTransitionRollbackOwned, _SCR_ThrowingRollback)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("fatal", Receipt["detail"]["status"])
	AssertContains(_SOR_Text(Lines), "ERROR|ConfigScope|Configuration transition failed (fatal/rollback_threw): "
		. "the journal is unreadable")
}
Test("scope rollback: one that throws is logged as a failed transition", _SCR_Run.Bind(_SOS_RollbackThrows))

; The new driver refuses the handoff and the change can neither be taken back
; nor fenced: the error goes on, and the settings can still be saved.
_SOS_NoBarrier(Fixture, Seams, Held) {
	Ports := []
	Raise(*) {
		throw Error("no barrier")
	}
	Fixture.options["reload"] := (Success, Bundle, Refused) => (Ports.Push(Refused), true)
	AssertEqual("pending", _SCR_Commit(Fixture)["status"])
	Seams.Stub(ConfigTransitionRollbackOwned, _SCR_ThrowingRollback)
	Seams.Stub(ConfigTransitionRetainBarrier, Raise)
	AssertEqual("Error: no barrier", _SCR_Message(Ports[1]))
	_SOR_AssertFree(Fixture)
}
Test("scope rollback: a change that cannot be fenced keeps no file", _SCR_Run.Bind(_SOS_NoBarrier))
