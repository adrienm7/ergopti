; tests/unit/settings/engine/scope/test_scope_commit_live.ahk

; ==============================================================================
; MODULE: Scoped Live Commit Tests
; DESCRIPTION:
; A scope applied without a reload writes config.toml once after an exact backup
; and publishes its state; any refusal leaves the file and the state as they are.
; The parameter inventory and the manifest rows with an owner supplement are
; checked here too.
;
; FEATURES & RATIONALE:
; 1. A private folder per case holds config.toml and its backup.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Live commit =============
; ====================================
; ====================================

_SCL_State(World, Snapshot, Updates) {
	World.StateCalls += 1
	World.Decoded := Snapshot.Document["layout"].Has("ergopti_base")
	World.Rows := Updates.Length
	return (*) => World.Published += 1
}

_SCL_Operations() => [{ Section: "layout", Key: "ergopti_base", Delete: true }]

_SCL_Run(Callback) {
	global ConfigurationFile
	Fixture := _ScopeOwnerFixture()
	; The canonical writer's own form of the schema stamp, as a booted driver stores it.
	Fixture.source := "[_meta]`nschema_version = " . ConfigMigrateCurrentVersion()
		. "`n[layout]`nergopti_base = true`nergopti_altgr = true`n"
	AssertTrue(FSWriteDurable(Fixture.path, Fixture.source) != 0)
	Fixture.source := FSReadUtf8Exact(Fixture.path)
	World := { StateCalls: 0, Published: 0, Decoded: 0, Rows: 0, Notices: 0 }
	Options := Map("path", Fixture.path, "stamp", "live-test", "notify", (*) => World.Notices += 1)
	; The fixture is the configuration file, so it goes through the writer the driver uses for it.
	Saved := ConfigurationFile
	ConfigurationFile := Fixture.path
	try Callback.Call(Fixture, World, Options)
	finally {
		ConfigurationFile := Saved
		_ScopeOwnerCleanup(Fixture)
	}
}

_SCL_Commit(Fixture, World, Options) {
	Receipt := ConfigScopeCommitLive("sample", "clear", _SCL_Operations,
		_SCL_State.Bind(World), Options)
	AssertEqual("committed", Receipt["status"])
	AssertEqual("sample", Receipt["scope"])
	AssertEqual("clear", Receipt["mode"])
	AssertEqual(ConfigUnusedKeysBackupPath(Fixture.path, "live-test"), Receipt["backup"])
	AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]), "the exact source is backed up")
	Parsed := TOML_ParseFreshFile(Fixture.path)
	AssertFalse(Parsed["layout"].Has("ergopti_base"), "the deleted row left the file")
	AssertEqual(true, Parsed["layout"]["ergopti_altgr"], "a row outside the scope stays")
	AssertEqual(1, World.StateCalls)
	AssertEqual(0, World.Decoded, "the state is decoded from the rendered image")
	AssertEqual(1, World.Rows)
	AssertEqual(1, World.Published)
}
Test("scope live commit: the rows are written after a backup and published once",
	_SCL_Run.Bind(_SCL_Commit))

_SCL_BadBackup(Answer, Fixture, World, Options) {
	Options["backup"] := (Path, Content) => Answer
	Receipt := ConfigScopeCommitLive("sample", "clear", _SCL_Operations,
		_SCL_State.Bind(World), Options)
	AssertEqual("refused", Receipt["status"])
	AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path), "nothing is written without a backup")
	AssertEqual(0, World.Published)
}
Test("scope live commit: a failed backup refuses the write", _SCL_Run.Bind(_SCL_BadBackup.Bind(0)))
Test("scope live commit: a backup answering text refuses the write", _SCL_Run.Bind(_SCL_BadBackup.Bind("1")))
Test("scope live commit: a backup that wrote nothing refuses the write", _SCL_Run.Bind(_SCL_BadBackup.Bind(1)))

_SCL_Throw(*) {
	throw Error("no runtime setting")
}
_SCL_StateRefuses(Fixture, World, Options) {
	Receipt := ConfigScopeCommitLive("sample", "clear", _SCL_Operations, _SCL_Throw, Options)
	AssertEqual("refused", Receipt["status"])
	AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
	AssertFalse(FileExist(Receipt["backup"]) != "", "a state the runtime cannot follow leaves no backup")
}
Test("scope live commit: a refusing state owner leaves the file and no backup",
	_SCL_Run.Bind(_SCL_StateRefuses))





; =====================================
; =====================================
; ======= 2/ Inventory and rows =======
; =====================================
; =====================================

_SCL_ParameterPaths() {
	global GestureActionParameters
	Saved := GestureActionParameters ?? unset
	try {
		GestureActionParameters := Map("tap_key__grave__open_url", "u", "unknown_user", "keep",
			"nothing__grave__open_url", "u")
		Paths := ConfigScopeActionParameterPaths()
		AssertEqual(1, Paths.Length, "only keys the binding owner accepts")
		AssertEqual("action_parameters.tap_key__grave__open_url", Paths[1])
		AssertEqual("tap_key", ConfigScopeActionParameterDomain(Paths[1]), "the binding kind")
		AssertEqual("", ConfigScopeActionParameterDomain("action_parameters.unknown_user"))
		AssertEqual("", ConfigScopeActionParameterDomain("shortcuts.tap_key__grave__open_url"))
		GestureActionParameters := unset
		AssertThrows(() => ConfigScopeActionParameterPaths())
		GestureActionParameters := "none"
		AssertThrows(() => ConfigScopeActionParameterPaths())
	} finally GestureActionParameters := IsSet(Saved) ? Saved : unset
}
Test("scope inventory: owned action parameters are listed with their binding", _SCL_ParameterPaths)

_SCL_Supplement() {
	Plain := ConfigScopeManifestOperations("keyboard_layout", "clear", Map(), Map())
	AssertTrue(Plain.Length > 0)
	Seen := []
	Extra := [{ Section: "s", Key: "one", Delete: true }, { Section: "s", Key: "two", Delete: true }]
	Supplement(ScopeId, Mode) {
		Seen.Push(ScopeId . "/" . Mode)
		return Extra
	}
	Rows := ConfigScopeManifestOperations("keyboard_layout", "clear", Map(), Map("supplement", Supplement))
	AssertEqual(Plain.Length + 2, Rows.Length)
	AssertEqual("one", Rows[Rows.Length - 1].Key, "the supplement follows the manifest rows in order")
	AssertEqual("two", Rows[Rows.Length].Key)
	AssertEqual(1, Seen.Length)
	AssertEqual("keyboard_layout/clear", Seen[1])
}
Test("scope rows: an owner supplement follows the manifest rows", _SCL_Supplement)

_SCL_BadSupplement(Answer) {
	AssertThrows(() => ConfigScopeManifestOperations("keyboard_layout", "clear", Map(),
		Map("supplement", (*) => Answer)))
}
_SCL_Sparse() {
	Rows := []
	Rows.Length := 2
	Rows[2] := { Section: "s", Key: "k", Delete: true }
	return Rows
}
Test("scope rows: a supplement that is not an array is refused", _SCL_BadSupplement.Bind(Map()))
Test("scope rows: a sparse supplement is refused", _SCL_BadSupplement.Bind(_SCL_Sparse()))
Test("scope rows: a supplement holding a plain value is refused", _SCL_BadSupplement.Bind(["row"]))
