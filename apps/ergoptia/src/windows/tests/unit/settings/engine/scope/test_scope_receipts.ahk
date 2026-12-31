; tests/unit/settings/engine/scope/test_scope_receipts.ahk

; ==============================================================================
; MODULE: Scoped Configuration Receipt Tests
; DESCRIPTION:
; What a scoped configuration change answers: the receipt of a live commit, of a
; rollback that itself fails and of an additional file, the refusals that name
; the offending row or owner, and the readers that forget a rewritten file.
;
; FEATURES & RATIONALE:
; 1. The real journal runs on a private folder per case.
; 2. A collaborator that no disk can make fail is replaced by a seam.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness and world =======
; ====================================
; ====================================

_SCR_Operations() => [{ Section: "layout", Key: "ergopti_base", Delete: true }]

_SCR_Run(Callback) {
	global ConfigurationFile, _ConfigTransitionRetainedBarrier
	Fixture := _ScopeOwnerFixture()
	Saved := ConfigurationFile
	ConfigurationFile := Fixture.path
	Seams := _TXM_Seams(), Held := []
	try Callback.Call(Fixture, Seams, Held)
	finally {
		Seams.Restore()
		for Bundle in Held {
			_ConfigWriteTerminalRelease(Bundle)
			; The barrier a case left retained must not outlive it.
			if ConfigTransitionRetainedBarrier() == Bundle
				_ConfigTransitionRetainedBarrier := 0
		}
		ConfigurationFile := Saved
		_ScopeOwnerCleanup(Fixture)
	}
}

_SCR_Commit(Fixture, FileOwner := 0) {
	return ConfigScopeCommitOperations("sample", "clear", _SCR_Operations, Fixture.options, FileOwner)
}





; ====================================
; ====================================
; ======= 2/ Commit receipts =========
; ====================================
; ====================================

_SCR_Live(Fixture, Seams, Held) {
	Published := []
	Fixture.options["live"] := (Rows, Images) => (*) => Published.Push(Rows.Length)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("committed", Receipt["status"])
	AssertEqual("recovered_new", Receipt["detail"]["kind"], "the receipt carries how the journal settled")
	AssertEqual(1, Published.Length)
	AssertEqual(1, Published[1])
}
Test("scope receipt: a live change is committed once its journal is settled", _SCR_Run.Bind(_SCR_Live))

; The change is built from one image of the file: an edit made meanwhile by
; another program must survive it, and the change must be refused.
_SCR_EditedMeanwhile(Fixture, Seams, Held) {
	Edited := Fixture.source . "`n[mine]`nkept = 1`n"
	Operations() {
		AssertTrue(FSWriteDurable(Fixture.path, Edited) != 0)
		return _SCR_Operations()
	}
	Fixture.options["live"] := (Rows, Images) => (*) => 1
	Receipt := ConfigScopeCommitOperations("sample", "clear", Operations, Fixture.options)
	AssertEqual("refused", Receipt["status"])
	AssertEqual(Edited, FSReadUtf8Exact(Fixture.path), "the edit made meanwhile is still in the file")
}
Test("scope receipt: a file edited while the change is built is kept and the change refused",
	_SCR_Run.Bind(_SCR_EditedMeanwhile))

_SCR_NotCallable(Fixture, Seams, Held) {
	Fixture.options["live"] := "no owner"
	Thrown := ""
	try _SCR_Commit(Fixture)
	catch TypeError as Err
		Thrown := Err.Message
	AssertContains(Thrown, "callable", "a live owner that cannot be called is refused before anything is owned")
	AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
}
Test("scope receipt: a live owner that is not callable is refused", _SCR_Run.Bind(_SCR_NotCallable))

_SCR_RefusingCommit(Held, Locator, Targets, Bundle, *) {
	Held.Push(Bundle)
	return _ConfigTransitionResult("fatal", "write_refused")
}

_SCR_ThrowingRollback(*) {
	throw Error("the journal is unreadable")
}

_SCR_RollbackThrows(Fixture, Seams, Held) {
	Seams.Stub(ConfigTransitionCommitOwned, _SCR_RefusingCommit.Bind(Held))
	Seams.Stub(ConfigTransitionRollbackOwned, _SCR_ThrowingRollback)
	Receipt := _SCR_Commit(Fixture)
	AssertEqual("recovery_required", Receipt["status"])
	AssertEqual("rollback_threw", Receipt["detail"]["kind"])
	AssertEqual("the journal is unreadable", Receipt["detail"]["detail"])
}
Test("scope receipt: a rollback that throws asks for a recovery and says why",
	_SCR_Run.Bind(_SCR_RollbackThrows))

_SCR_KeepingReload(Held, Success, Bundle, *) {
	Held.Push(Bundle)
	return 1
}

_SCR_Extra(Force, Expected, Fixture, Seams, Held) {
	Path := Fixture.directory . "\extra.toml"
	AssertTrue(FSWriteDurable(Path, "a = 1`n") != 0)
	Content := FSReadUtf8Exact(Path)
	Image := Map("status", "ok", "kind", "rendered", "content", Content,
		"source_content", Content, "source_present", true, "force_target", Force)
	Owner := { paths: [Path], Build: (*) => [{ path: Path, image: Image }] }
	Fixture.options["reload"] := _SCR_KeepingReload.Bind(Held)
	Receipt := _SCR_Commit(Fixture, Owner)
	AssertEqual(Expected, Receipt["status"])
}
Test("scope receipt: an additional file marked unforced is accepted",
	_SCR_Run.Bind(_SCR_Extra.Bind(0, "pending")))
Test("scope receipt: an additional file marked forced is accepted",
	_SCR_Run.Bind(_SCR_Extra.Bind(1, "pending")))
Test("scope receipt: an additional file with a non Boolean mark is refused",
	_SCR_Run.Bind(_SCR_Extra.Bind(2, "refused")))

_SCR_LiveCommitStamp(Fixture, Seams, Held) {
	Fixture.options.Delete("stamp")
	Receipt := ConfigScopeCommitLive("sample", "clear",
		() => [{ Section: "layout", Key: "ergopti_base", Delete: true }],
		(Snapshot, Updates) => (*) => 0, Fixture.options)
	AssertEqual("committed", Receipt["status"])
	AssertTrue(RegExMatch(Receipt["backup"], "\d{8}-\d{6}-\d+"), "the backup is dated: " . Receipt["backup"])
}
Test("scope receipt: a live commit without a stamp dates its backup", _SCR_Run.Bind(_SCR_LiveCommitStamp))

_SCR_SettleForgets(Fixture, Seams, Held) {
	global _ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache, _TomlFileSectionCounts
	Seams.Stub(ConfigTransitionRecoverOwned, (*) => _ConfigTransitionResult("ok", "recovered_new"))
	Caches := [_ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache, _TomlFileSectionCounts]
	; Windows reads one file under each of these spellings.
	for Spelling in [Fixture.path, StrUpper(Fixture.path), StrReplace(Fixture.path, "\", "/")] {
		for Cache in Caches
			Cache[Spelling] := "stale"
		ConfigScopeSettleInProcess("", 0, 0, [Fixture.path])
		Kept := ""
		for Cache in Caches
			if Cache.Has(Spelling)
				Cache.Delete(Spelling), Kept .= " " . A_Index
		AssertEqual("", Kept, "a settled file is read again, never answered from a cache: " . Spelling)
	}
}
Test("scope receipt: a settled journal drops the cached source of its files",
	_SCR_Run.Bind(_SCR_SettleForgets))





; ====================================
; ====================================
; ======= 3/ Refusals ================
; ====================================
; ====================================

_SCR_Message(Callback) {
	try Callback.Call()
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_SCR_Owners() {
	AssertContains(_SCR_Message(() => ConfigScopeApply("sample", "clear", Map(), "options")),
		"TypeError: Scoped configuration requires explicit owner maps.")
	AssertContains(_SCR_Message(() => ConfigScopeApply("sample", "clear", "providers", Map())),
		"TypeError: Scoped configuration requires explicit owner maps.")
}
Test("scope refusal: options and providers must both be maps", _SCR_Owners)

_SCR_Preset() {
	Message := _SCR_Message(() => ConfigScopeApply("keyboard_layout", "clear", Map(),
		Map("preset_owner", "owner")))
	AssertContains(Message, "separate-file preset", "the refusal says which owner is unwanted")
}
Test("scope refusal: a preset owner is refused for a scope without one", _SCR_Preset)

_SCR_PatchRow(Section, Key, Value) {
	Message := _SCR_Message(() => ConfigScopeFeaturePatches([{ Section: Section, Key: Key, Value: Value }],
		(*) => false))
	AssertContains(Message, "[" . Section . "]." . Key, "the refusal names the row")
}
Test("scope refusal: a patch in an unknown section names its row",
	_SSP_World.Bind(_SCR_PatchRow.Bind("nowhere.at_all", "switch", true)))

_SCR_SwapRow(Section, Key, Value) {
	Message := _SCR_Message(() => ConfigScopeDesiredStateSwap([{ Section: Section, Key: Key, Value: Value }],
		(*) => false))
	AssertContains(Message, "[" . Section . "]." . Key, "the refusal names the row")
}
Test("scope refusal: a swap in an unknown section names its row",
	_SSP_World.Bind(_SCR_SwapRow.Bind("nowhere.at_all", "switch", true)))
Test("scope refusal: a swap that changes a setting's shape names its row",
	_SSP_World.Bind(_SCR_SwapRow.Bind("layout", "ergopti_variant", Map())))

_SCR_Unstamped() {
	Entries := ConfigFullSnapshotCaptureObsoleteSource("[_meta]`nnote = 1`n[layout]`nergopti_base = true`n")
	AssertTrue(Entries is Array, "a table of metadata without a stamp keeps its first-save contract")
}
Test("scope receipt: metadata without a schema stamp is admitted to a full save", _SCR_Unstamped)





; ====================================
; ====================================
; ======= 4/ Global scope ============
; ====================================
; ====================================

_SCR_BadPlan(*) => { presets: [{ scope: ConfigLeaf.TAP_HOLDS, preset: "other", mode: "clear" }] }

_SCR_UnsupportedPreset(Fixture, Seams, Held) {
	Seams.Stub(ManifestScopePlan, _SCR_BadPlan)
	AssertContains(_SCR_Message(() => ConfigGlobalScopeApply("clear", Map())), "unsupported separate-file owner")
}
Test("global scope: an unknown separate-file preset is refused", _SCR_Run.Bind(_SCR_UnsupportedPreset))

_SCR_StopAtFiles(Seen, Self, Path, *) {
	Seen.Push(Path)
	throw Error("stop before any write")
}

_SCR_GlobalPath(Fixture, Seams, Held) {
	Seen := []
	Seams.Replaced.Push({ target: GlobalScopeFiles, previous: 0 })
	GlobalScopeFiles.DefineProp("Call", { Call: (Class, Args*) => _SCR_StopAtFiles(Seen, Class, Args*) })
	Fixture.options["tap_hold_path"] := Fixture.directory . "\tap_hold.toml"
	Fixture.options["tap_hold_defaults"] := _SharedDir . "\tap_hold\data\defaults.toml"
	Fixture.options["override_path"] := Fixture.directory . "\overrides.toml"
	Named := Fixture.directory . "\named.toml"
	Fixture.options["path"] := Named
	_SCR_Message(() => ConfigGlobalScopeApply("recommended", Fixture.options))
	AssertEqual(1, Seen.Length)
	AssertEqual(Named, Seen[1], "the global change writes the file the caller names")
}
Test("global scope: the caller's configuration file is the one changed", _SCR_Run.Bind(_SCR_GlobalPath))

_SCR_NoFiles(*) => { paths: [] }

_SCR_Touchpad(Mode, Fixture, Seams, Held) {
	Seams.Stub(TouchpadRegistryClearFromScope, (*) => "factory_defaults")
	Seams.Stub(ConfigScopeCommitOperations, (*) => Map("status", "pending"))
	Seams.Replaced.Push({ target: GlobalScopeFiles, previous: 0 })
	GlobalScopeFiles.DefineProp("Call", { Call: _SCR_NoFiles })
	Fixture.options["tap_hold_path"] := Fixture.directory . "\tap_hold.toml"
	Fixture.options["tap_hold_defaults"] := _SharedDir . "\tap_hold\data\defaults.toml"
	Fixture.options["override_path"] := Fixture.directory . "\overrides.toml"
	Receipt := ConfigGlobalScopeApply(Mode, Fixture.options)
	if Mode == "clear"
		AssertEqual("factory_defaults", Receipt["touchpad"], "a clear reports what it did to the touchpad")
	else
		AssertFalse(Receipt.Has("touchpad"), "a restore leaves the touchpad alone and says nothing of it")
}
Test("global scope: a clear reports the touchpad it restored", _SCR_Run.Bind(_SCR_Touchpad.Bind("clear")))
Test("global scope: a restore reports no touchpad change",
	_SCR_Run.Bind(_SCR_Touchpad.Bind("recommended")))

_SCR_Unadmitted(Fixture, Seams, Held) {
	Stray := Fixture.directory . "\stray.toml"
	Owner := { paths: [Fixture.directory . "\owned.toml"], Build: (*) => [{ path: Stray }] }
	Files := GlobalScopeFiles(Fixture.path, [Owner])
	AssertContains(_SCR_Message(() => Files.Build()), "no unique admitted owner")
}
Test("global scope: a candidate outside the admitted files is refused", _SCR_Run.Bind(_SCR_Unadmitted))

_SCR_GlobalInputs(Fixture, Seams, Held) {
	Seams.Stub(ConfigScopeCommitOperations, (*) => Map("status", "pending", "critical", A_IsCritical))
	Seams.Stub(TouchpadRegistryClearFromScope, (*) => "")
	Fixture.options["tap_hold_path"] := Fixture.directory . "\tap_hold.toml"
	Fixture.options["override_path"] := Fixture.directory . "\overrides.toml"
	AssertContains(_SCR_Message(() => ConfigGlobalScopeApply("clear", "everything")), "must be an owner map")
	Before := Critical("On")
	try {
		Receipt := ConfigGlobalScopeApply("clear", Fixture.options)
		AssertTrue(A_IsCritical > 0, "the caller keeps its own protection")
	} finally Critical(Before)
	AssertEqual(0, Receipt["critical"], "the keyboard is not held while the files are prepared")
}
Test("global scope: a reset asked by a protected caller does not hold the keyboard", _SCR_Run.Bind(_SCR_GlobalInputs))

_SCR_GlobalOverlap(Fixture, Seams, Held) {
	Row := { Section: "zz.section", Key: "zz", Delete: true }
	Seams.Stub(TouchpadRegistryClearFromScope, (*) => "")
	Seams.Stub(PersonalShortcutScopePaths, (*) => [])
	Seams.Stub(ConfigIOShortcutScopeOperations, (*) => [Row, Row])
	Seams.Stub(ConfigScopeCommitOperations, (Scope, Mode, Operations, *) => Operations.Call())
	Fixture.options["tap_hold_path"] := Fixture.directory . "\tap_hold.toml"
	Fixture.options["override_path"] := Fixture.directory . "\overrides.toml"
	AssertContains(_SCR_Message(() => ConfigGlobalScopeApply("clear", Fixture.options)), "overlapping configuration owners")
}
Test("global scope: one setting reset by two owners is refused", _SCR_Run.Bind(_SCR_GlobalOverlap))

_SCR_GlobalMissing(Fixture, Seams, Held) {
	Files := GlobalScopeFiles(Fixture.path, [{ paths: [Fixture.directory . "\owned.toml"], Build: (*) => [] }])
	AssertContains(_SCR_Message(() => Files.Build()), "complete detached inventory", "a file left out would keep its old settings")
}
Test("global scope: an owner that leaves a file out is refused", _SCR_Run.Bind(_SCR_GlobalMissing))
