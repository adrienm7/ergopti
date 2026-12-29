; tests/unit/settings/engine/scope/test_scope_outcome_reports.ahk

; ==============================================================================
; MODULE: Scope Outcomes and Messages
; DESCRIPTION:
; What a scoped change reports once it is written (a reload that never starts, a
; journal that never settles), its defaults, and the words of each refusal.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Outcomes =======
; ===========================
; ===========================

_SOR_Raise(Message, *) {
	throw Error(Message)
}

; One notice is expected, worded for a state that did or did not change.
_SOR_Notices(Fixture) {
	Notices := []
	Fixture.options["notify"] := (Message, *) => Notices.Push(Message)
	return Notices
}

_SOR_NoReload(Reload, ReloadError, Fixture, Seams, Held) {
	Lines := [], Notices := _SOR_Notices(Fixture)
	Seams.Logs(Lines)
	Fixture.options["reload"] := Reload
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("refused", Receipt["status"])
	AssertEqual("recovered_old", Receipt["detail"]["kind"])
	AssertEqual(ReloadError, Receipt.Get("reload_error", ""))
	AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path), "the change is taken back")
	AssertContains(_SOR_Text(Lines), "ERROR|Config|Could not persist the scoped configuration reload: "
		. "the replacement driver was not launched.")
	AssertEqual(1, Notices.Length)
	AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices[1], "nothing changed")
	_SOR_AssertFree(Fixture)
}
_SOR_AssertFree(Fixture) {
	Token := _ConfigWriteLeaseTryAcquire(Fixture.path, "after")
	AssertTrue(Token is Object, "the file can be written again")
	_ConfigWriteLeaseRelease(Token)
}
_SOR_Text(Lines) {
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}
Test("scope outcome: a reload that is refused takes the change back",
	_SCR_Run.Bind(_SOR_NoReload.Bind((*) => false, "")))
Test("scope outcome: a reload answering text is not a launch",
	_SCR_Run.Bind(_SOR_NoReload.Bind((*) => "1", "")))
Test("scope outcome: a reload that throws says why",
	_SCR_Run.Bind(_SOR_NoReload.Bind(_SOR_Raise.Bind("no program"), "no program")))

_SOR_NoRollback(Fixture, Seams, Held) {
	Lines := [], Notices := _SOR_Notices(Fixture)
	Seams.Logs(Lines)
	Reload(Success, Bundle, *) {
		Held.Push(Bundle)
		return false
	}
	Fixture.options["reload"] := Reload
	Seams.Stub(ConfigTransitionRollbackOwned, (*) => _ConfigTransitionResult("fatal", "stuck", "held"))
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("recovery_required", Receipt["status"])
	AssertTrue(ConfigTransitionRetainedBarrier() == Held[1], "further writes wait for the recovery")
	AssertContains(_SOR_Text(Lines), "ERROR|ConfigScope|Configuration transition failed (fatal/stuck): held")
	AssertEqual(1, Notices.Length)
	AssertEqual(t("onboarding.error.write_failed"), Notices[1], "the file may have changed")
}
Test("scope outcome: a change that cannot be taken back asks for a recovery",
	_SCR_Run.Bind(_SOR_NoRollback))

; The new driver refuses the handoff after it was launched.
_SOR_LateRefusal(Fixture, Seams, Held) {
	Lines := [], Notices := _SOR_Notices(Fixture), Ports := []
	Seams.Logs(Lines)
	Fixture.options["reload"] := (Success, Bundle, Refused) => (Ports.Push(Success, Refused), true)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("pending", Receipt["status"], "a launch is not yet a success")
	AssertEqual(0, Notices.Length)
	Ports[2].Call()
	AssertEqual("refused", Receipt["status"])
	AssertContains(_SOR_Text(Lines), "Could not persist the scoped configuration reload: "
		. "the replacement driver refused the configuration handoff.")
	AssertEqual(1, Notices.Length)
	AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices[1])
	_SOR_AssertFree(Fixture)
	Ports[1].Call()
	AssertEqual("committed", Receipt["status"], "the success port marks the receipt")
}
Test("scope outcome: a refused handoff is reported once", _SCR_Run.Bind(_SOR_LateRefusal))

_SOR_NotSettled(Fixture, Seams, Held) {
	Lines := [], Notices := _SOR_Notices(Fixture), Swaps := []
	Seams.Logs(Lines)
	Seams.Stub(ConfigScopeSettleInProcess, (*) => _ConfigTransitionResult("fatal", "stuck", "held"))
	Fixture.options["live"] := (*) => (*) => Swaps.Push(1)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("refused", Receipt["status"])
	AssertEqual(0, Swaps.Length, "the running driver keeps its state")
	AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
	Text := _SOR_Text(Lines)
	AssertContains(Text, "ERROR|ConfigScope|Configuration transition failed (fatal/stuck): held")
	AssertContains(Text, "Could not persist the scoped configuration: "
		. "the journal could not be settled in this process.")
	AssertEqual(1, Notices.Length)
	AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices[1])
	_SOR_AssertFree(Fixture)
}
Test("scope outcome: a live change whose journal stays open is taken back", _SCR_Run.Bind(_SOR_NotSettled))

_SOR_SwapIsUninterrupted(Fixture, Seams, Held) {
	During := []
	Fixture.options["live"] := (*) => (*) => During.Push(A_IsCritical)
	Before := A_IsCritical
	AssertEqual("committed", _SCR_Commit(Fixture)["status"])
	AssertTrue(During[1] > 0, "no key sees half of the new state")
	AssertEqual(Before, A_IsCritical)
	_SOR_AssertFree(Fixture)
}
Test("scope outcome: the new state is swapped in uninterrupted", _SCR_Run.Bind(_SOR_SwapIsUninterrupted))

_SOR_NotAcquired(Fixture, Seams, Held) {
	Lines := []
	Seams.Logs(Lines)
	Seams.Stub(ConfigTransitionAcquireLifecycleBundle,
		(*) => _ConfigTransitionResult("fatal", "busy", "another change"))
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("refused", Receipt["status"])
	AssertEqual("busy", Receipt["detail"]["kind"])
	AssertContains(_SOR_Text(Lines), "ERROR|ConfigScope|Configuration transition failed (fatal/busy): another change")
}
Test("scope outcome: a change during another one is refused", _SCR_Run.Bind(_SOR_NotAcquired))

; Without options, the driver's own configuration and locator are changed.
_SOR_Defaults(Fixture, Seams, Held) {
	global _PathsFile
	Saved := IsSet(_PathsFile) ? _PathsFile : unset
	_PathsFile := Fixture.options["locator"]
	for Name in ["path", "locator", "stamp"]
		Fixture.options.Delete(Name)
	Fixture.options["live"] := (*) => (*) => 0
	try Receipt := _SCR_Commit(Fixture)
	finally _PathsFile := IsSet(Saved) ? Saved : unset
	AssertEqual("committed", Receipt["status"])
	AssertTrue(RegExMatch(Receipt["backup"], "\\config\.backup-\d{8}-\d{6}-\d+\.toml$") > 0, Receipt["backup"])
	AssertEqual(Receipt["backup"], Receipt["backups"][1])
	AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]))
}
Test("scope outcome: the driver's own files and a dated backup are the default", _SCR_Run.Bind(_SOR_Defaults))





; ===============================
; ===============================
; ======= 2/ Live commits =======
; ===============================
; ===============================

_SOR_LiveRefusal(Prepare, Sentence) {
	Check(Fixture, Seams, Held) {
		Lines := []
		Seams.Logs(Lines)
		Prepare.Call(Fixture, Seams)
		Receipt := ConfigScopeCommitLive("sample", "clear", _SCR_Operations, (*) => (*) => 0, Fixture.options)
		AssertEqual("refused", Receipt["status"])
		AssertContains(_SOR_Text(Lines), "Could not persist the scoped configuration 'sample': ")
		AssertContains(_SOR_Text(Lines), Sentence)
	}
	_SCR_Run(Check)
}
; A live change of the driver's own file needs no option at all, and a file
; that is not there yet has an empty backup.
_SOR_LiveDefaults(Fixture, Seams, Held) {
	global ConfigurationFile
	Receipt := ConfigScopeCommitLive("sample", "clear", _SCR_Operations, (*) => (*) => 0)
	AssertEqual("committed", Receipt["status"])
	AssertTrue(RegExMatch(Receipt["backup"], "\\config\.backup-\d{8}-\d{6}-\d+\.toml$") > 0, Receipt["backup"])
	AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]))
	ConfigurationFile := ""
	Fixture.options["path"] := Fixture.directory . "\new.toml"
	Receipt := ConfigScopeCommitLive("sample", "clear",
		() => [{ Section: "layout", Key: "ergopti_base", Value: false }], (*) => (*) => 0, Fixture.options)
	AssertEqual("committed", Receipt["status"])
	AssertEqual("", FSReadUtf8Exact(Receipt["backup"]))
	AssertEqual(0, TOML_Read(Fixture.directory . "\new.toml", "layout", "ergopti_base", "missing"))
}
Test("scope live commit: the driver's own file is the default and a new file is made",
	_SCR_Run.Bind(_SOR_LiveDefaults))

_SOR_StubImage(Answer, Fixture, Seams) => Seams.Stub(TOML_BuildConfigUpdatedContent, (*) => Answer)

_SOR_LiveRefusals() {
	_SOR_LiveRefusal((Fixture, Seams) => Fixture.options["backup"] := (*) => 0,
		"The exclusive scoped backup could not be created and verified.")
	for Answer in [0, Map("status", "error", "kind", "rendered"), Map("status", "ok", "kind", "other")]
		_SOR_LiveRefusal(_SOR_StubImage.Bind(Answer), "The scoped configuration image could not be rendered.")
	_SOR_LiveRefusal(_SOR_UnreadableSource, "The scoped configuration source could not be read.")
}
; Another file than the driver's own: nothing reads it before the scope does.
_SOR_UnreadableSource(Fixture, Seams) {
	global ConfigurationFile
	ConfigurationFile := Fixture.directory . "\other.toml"
	Seams.Stub(FSReadUtf8Exact, (*) => false)
}
Test("scope live commit: each refusal names the scope and its cause", _SOR_LiveRefusals)





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

_SOR_RowMessages() {
	for Case_ in [["nowhere", "x", 1, "names no runtime setting: [nowhere].x"],
			["llm", "unknown", 1, "names no runtime setting: [llm].unknown"],
			["llm.max_tokens", "x", 1, "names no runtime setting: [llm.max_tokens].x"],
			["llm.max_tokens.deep", "x", 1, "names no runtime setting: [llm.max_tokens.deep].x"],
			["llm", "nested", 1, "would change a setting's shape: [llm].nested"]]
		for Reader in [ConfigScopeFeaturePatches, ConfigScopeDesiredStateSwap]
			AssertContains(_SCR_Message(Reader.Bind([_SSP_Row(Case_[1], Case_[2], Case_[3])], _SSP_None)),
				"A scope row " . Case_[4])
	AssertContains(_SCR_Message(ConfigScopeDesiredStateSwap.Bind(
		[_SSP_Row("category_enabled", "nothing", true)], _SSP_None)),
		"A scope row names no category gate: nothing")
	for Reader in [ConfigScopeFeaturePatches, ConfigScopeDesiredStateSwap]
		AssertContains(_SCR_Message(Reader.Bind([_SSP_Row('"a\q"', "x", 1)], _SSP_None)), "invalid escape",
			"a section is read by the strict grammar")
}
Test("scope refusal: each unusable row is named", _SSP_World.Bind(_SOR_RowMessages))

_SOR_MissingRoot() {
	global Features
	Features.Delete("layout")
	AssertContains(_SCR_Message(ConfigScopeDesiredStateSwap.Bind(
		[_SSP_Row("category_enabled", "layout", true)], _SSP_None)),
		"A scope root names no runtime setting: layout")
}
Test("scope refusal: a gate without its settings is named", _SSP_World.Bind(_SOR_MissingRoot))

_SOR_InputMessages() {
	Rows := [], Sparse := []
	Sparse.Length := 1
	for Case_ in [[ConfigScopePreserveObsoleteSource.Bind(1, Rows), "requires an exact image and operation array"],
			[ConfigScopePreserveObsoleteSource.Bind("", 1), "requires an exact image and operation array"],
			[ConfigFullSnapshotPreserveObsoleteSource.Bind(1, Rows), "captured obsolete paths and operation arrays"],
			[ConfigFullSnapshotPreserveObsoleteSource.Bind(Rows, 1), "captured obsolete paths and operation arrays"],
			[ConfigFullSnapshotCaptureObsoleteSource.Bind(1), "requires an exact source image"],
			[ConfigObsoleteSourceOperations.Bind(Sparse), "requires dense operation records"],
			[ConfigObsoleteSourceOperations.Bind(["row"]), "requires dense operation records"],
			[_SOR_Supplement.Bind(0), "must return a dense operation array"],
			[_SOR_Supplement.Bind(Sparse), "contains an invalid operation"],
			[_SOR_Supplement.Bind(["row"]), "contains an invalid operation"]]
		AssertTrue(RegExMatch(_SCR_Message(Case_[1]), "^TypeError: .*\Q" . Case_[2] . "\E") > 0, Case_[2])
}
_SOR_Supplement(Answer) => ConfigScopeManifestOperations("keyboard_layout", "clear", Map(),
	Map("supplement", (*) => Answer))
Test("scope refusal: each malformed input is named", _SOR_InputMessages)

_SOR_SchemaMessages() {
	Capture := ConfigFullSnapshotCaptureObsoleteSource
	AssertContains(_SCR_Message(Capture.Bind("_meta = 1`n")), "schema metadata is not a table")
	Current := ConfigMigrateCurrentVersion()
	for Version in [Current - 1, Current + 1]
		AssertContains(_SCR_Message(Capture.Bind("[_meta]`nschema_version = " . Version . "`n")),
			"The full configuration schema stamp is not current: ")
	AssertEqual(0, Capture.Call("[_meta]`nschema_version = " . Current . "`n").Length)
}
Test("scope refusal: a whole save needs the current schema", _SOR_SchemaMessages)

_SOR_PresetMessages() {
	Folder := TestLongTemp()
	Owner := TapHoldScopeOwner(Folder . "\tap_hold.toml", Folder . "\defaults.toml", "clear")
	for Case_ in [["tap_holds", "recommended", Owner], ["global", "clear", Owner], ["tap_holds", "clear", 0]] {
		Message := _SCR_Message(ConfigScopeApply.Bind(Case_[1], Case_[2], Map(), Map("preset_owner", Case_[3])))
		AssertContains(Message, "ValueError: This scope requires its matching separate-file preset owner.")
	}
}
Test("scope refusal: a separate file needs its own owner in the same mode", _SOR_PresetMessages)

_SOR_MenuCommands() {
	Calls := [], Seams := _TXM_Seams(), Providers := Map(), Options := Map("k", 1)
	Seams.Stub(ConfigScopeApply, (Args*) => (Calls.Push(Args), Calls.Length))
	try {
		Commands := ConfigScopeMenuCommands("sample", Providers, Options)
		AssertEqual(2, Commands.Count)
		AssertEqual(1, Commands[MenuCommand.SCOPE_RESTORE].Call("row", 3, "menu"))
		AssertEqual(2, Commands[MenuCommand.SCOPE_CLEAR].Call())
		ConfigScopeMenuCommands("sample", Providers)[MenuCommand.SCOPE_CLEAR].Call()
	} finally Seams.Restore()
	for Index, Mode in ["recommended", "clear"] {
		AssertEqual("sample", Calls[Index][1])
		AssertEqual(Mode, Calls[Index][2])
		AssertTrue(Calls[Index][3] == Providers && Calls[Index][4] == Options)
	}
	AssertEqual(0, Calls[3][4].Count, "no option is a complete set")
}
Test("scope menu: the two rows restore and clear their scope", _SOR_MenuCommands)





; ========================
; ========================
; ======= 4/ Ports =======
; ========================
; ========================

; What a scope hands to the transaction it opens.
_SOR_EntryArguments() {
	Calls := [], Seams := _TXM_Seams(), Folder := TestLongTemp()
	Owner := TapHoldScopeOwner(Folder . "\tap_hold.toml", Folder . "\defaults.toml", "clear")
	Options := Map("preset_owner", Owner)
	Seams.Stub(ConfigScopeCommitOperations, (Args*) => (Calls.Push(Args), "receipt"))
	try {
		AssertEqual("receipt", ConfigScopeApply("keyboard_layout", "clear", Map()))
		AssertEqual("receipt", ConfigScopeApply("tap_holds", "clear", Map(), Options))
	} finally Seams.Restore()
	AssertEqual("keyboard_layout", Calls[1][1])
	AssertEqual("clear", Calls[1][2])
	AssertEqual(0, Calls[1][4].Count, "no option is a complete set")
	AssertEqual(0, Calls[1][5], "no separate file")
	AssertTrue(Calls[1][3].Call().Length > 0, "the scope's own rows")
	AssertTrue(Calls[2][4] == Options)
	AssertTrue(Calls[2][5] == Owner)
}
Test("scope ports: a scope opens its transaction with its own file owner", _SOR_EntryArguments)

_SOR_UnwantedOwner() {
	for Owner in ["0", 1, 0.0]
		AssertContains(_SCR_Message(ConfigScopeApply.Bind("keyboard_layout", "clear", Map(), Map("preset_owner", Owner))),
			"ValueError: This scope does not declare a separate-file preset.")
}
Test("scope ports: only a missing owner fits a scope without a file", _SOR_UnwantedOwner)

_SOR_Presets(Presets) => { presets: Presets, operations: [] }
_SOR_PresetShapes() {
	Folder := TestLongTemp(), Seams := _TXM_Seams()
	Owner := TapHoldScopeOwner(Folder . "\tap_hold.toml", Folder . "\defaults.toml", "clear")
	Known := { preset: "tap_hold" }, Other := { preset: "other" }
	for Presets in [[Known, Known], [Other]] {
		Plan := _SOR_Presets(Presets)
		Seams.Stub(ManifestScopePlan, (*) => Plan)
		try Message := _SCR_Message(ConfigScopeApply.Bind("tap_holds", "clear", Map(), Map("preset_owner", Owner)))
		finally Seams.Restore()
		AssertContains(Message, "requires its matching separate-file preset owner.")
	}
}
Test("scope ports: another set of separate files is refused", _SOR_PresetShapes)

_SOR_AcquireArguments(Fixture, Seams, Held) {
	Calls := [], Ports := Map("port", 7, "acquire", "a", "settle", "s")
	Seams.Logs([])
	Seams.Stub(ConfigTransitionAcquireLifecycleBundle,
		(Args*) => (Calls.Push(Args), _ConfigTransitionResult("fatal", "busy")))
	for Name in ["port", "acquire", "settle"]
		if Fixture.options.Has(Name)
			Fixture.options.Delete(Name)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("sample", Receipt["scope"])
	AssertEqual("clear", Receipt["mode"])
	for Name, Value in Ports
		Fixture.options[Name] := Value
	_SCR_Commit(Fixture, { paths: ["one", "two"] })
	for Index, Expected in [[0, 0, 0], [7, "a", "s"]] {
		AssertEqual(Fixture.options["locator"], Calls[Index][1])
		AssertEqual(Fixture.path, Calls[Index][2][1])
		Loop 3
			AssertEqual(Expected[A_Index], Calls[Index][A_Index + 2])
	}
	AssertEqual(1, Calls[1][2].Length)
	AssertEqual("one two", Calls[2][2][2] . " " . Calls[2][2][3], "every rewritten file is owned")
}
Test("scope ports: the transaction owns every file it rewrites", _SCR_Run.Bind(_SOR_AcquireArguments))

_SOR_SettledFiles(Kind, Forgotten, Fixture, Seams, Held) {
	Calls := []
	Seams.Stub(ConfigTransitionRecoverOwned, (Args*) => (Calls.Push(Args), _ConfigTransitionResult("ok", Kind)))
	Seams.Stub(_TOML_InvalidateParseCache, (Path) => Calls.Push("parse " . Path))
	Seams.Stub(_ParseTomlGroupConfig_InvalidatePath, (Path) => Calls.Push("group " . Path))
	AssertEqual(Kind, ConfigScopeSettleInProcess("locator", 1, 2, ["one", "two"])["kind"])
	Text := ""
	for Index, Call_ in Calls
		Text .= (Index == 1) ? Call_[1] . Call_[2] . Call_[3] : "," . Call_
	AssertEqual("locator12" . Forgotten, Text)
}
Test("scope ports: a settled journal is read again by every reader", _SCR_Run.Bind(
	_SOR_SettledFiles.Bind("recovered_new", ",parse one,group one,parse two,group two")))
Test("scope ports: an open journal keeps every reader's source", _SCR_Run.Bind(
	_SOR_SettledFiles.Bind("recovered_old", "")))

_SOR_LiveOwners(Fixture, Seams, Held) {
	for Owner in [5, "0", ""] {
		Fixture.options["live"] := Owner
		AssertContains(_SCR_Message(_SCR_Commit.Bind(Fixture)), "TypeError: A live scope requires a callable state owner.")
	}
}
Test("scope ports: only a missing state owner means a reload", _SCR_Run.Bind(_SOR_LiveOwners))

_SOR_NoInventory() {
	global GestureActionParameters
	Saved := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	try {
		GestureActionParameters := unset
		AssertContains(_SCR_Message(ConfigScopeActionParameterPaths), "Action parameter inventory is unavailable.")
		GestureActionParameters := "none"
		AssertContains(_SCR_Message(ConfigScopeActionParameterPaths), "Action parameter inventory is unavailable.")
	} finally GestureActionParameters := IsSet(Saved) ? Saved : unset
}
Test("scope ports: a missing action parameter inventory is named", _SOR_NoInventory)
