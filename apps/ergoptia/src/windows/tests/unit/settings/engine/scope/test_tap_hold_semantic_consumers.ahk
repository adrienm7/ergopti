; tests/unit/settings/engine/scope/test_tap_hold_semantic_consumers.ahk

; The source is authored independently of the serializer under test. The same
; file reaches the real runtime loader, onboarding report and detached owners.
_THS_Source(Shape, Recommended := false) {
	; The recommendation ships no delay of its own: the key follows the global one.
	Tap := Recommended ? "enter" : "escape", Seconds := Recommended ? "" : "0.375"
	Fields := 'tap_action = "' . Tap . '"`nhold_modifier = "ctrl"`n' . (Recommended ? "" : 'time_activation_seconds = ' . Seconds . '`n')
	switch Shape {
		case "dotted": Source := "tap_hold.keys.caps_lock." . StrReplace(RTrim(Fields, "`n"), "`n", "`ntap_hold.keys.caps_lock.") . "`n"
		case "quoted": Source := '["tap_hold"."keys"."caps_lock"]`n' . Fields
		case "inline": Source := '[tap_hold]`nkeys = { caps_lock = { tap_action = "' . Tap
			. '", hold_modifier = "ctrl", ' . (Recommended ? "" : 'time_activation_seconds = ' . Seconds . ', ') . 'future_note = "keep" } }`n'
		default: throw ValueError("Unknown tap-hold source shape")
	}
	; A current file: the migration of an older one has its own suite, and every
	; byte the reports and the imports must keep is authored here.
	return "_meta.schema_version = 1`n" . Source . '["tap_hold.keys.caps_lock"]`ntap_action = "literal-dot-owner" # foreign namespace`n'
		. '[Tap_hold.keys.foreign]`ntap_action = "case-owner" # foreign case`n'
		. '[[future.items]]`nname = "first"`n[[future.items]]`nname = "second"`n'
		. '[private]`ntext = "001" # exact foreign data`n'
}

_THS_AssertForeign(Source) {
	AssertContains(Source, '["tap_hold.keys.caps_lock"]`ntap_action = "literal-dot-owner" # foreign namespace')
	AssertContains(Source, '[Tap_hold.keys.foreign]`ntap_action = "case-owner" # foreign case')
	AssertContains(Source, '[[future.items]]`nname = "first"`n[[future.items]]`nname = "second"')
	AssertContains(Source, 'text = "001" # exact foreign data')
}

_THS_Fixture(Source) {
	Fixture := _ScopeOwnerFixture('[category_enabled]`ntap_holds = true`nshortcuts = true`n')
	Fixture.tap := TapHoldConfigPathBeside(Fixture.path)
	Fixture.paths := [Fixture.path, Fixture.tap, Fixture.tap . ".restart"]
	AssertTrue(FSWriteDurable(Fixture.tap, Source))
	return Fixture
}

_THS_Cleanup(Fixture) {
	global _ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache
	for Store in [_ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache] {
		for Path in Fixture.paths {
			if Store.Has(Path)
				Store.Delete(Path)
		}
	}
	_ScopeOwnerCleanup(Fixture)
}

_THS_ReportAndImport(Shape, Recommended) {
	global _SharedDir, _OnboardingCatalogue
	SavedCatalogue := _OnboardingCatalogue
	Source := _THS_Source(Shape, Recommended), Fixture := _THS_Fixture(Source)
	Defaults := _SharedDir . "\tap_hold\data\defaults.toml"
	try {
		Loaded := LoadTapHoldToml(Fixture.tap, Defaults)
		AssertEqual(Recommended ? "enter" : "escape", TapHoldTapAction(Loaded, "caps_lock"))
		AssertEqual("ctrl", TapHoldHoldModifier(Loaded, "caps_lock"))
		AssertEqual(Recommended ? TAPHOLD_DEFAULT_ACTIVATION_SECONDS : 0.375, TapHoldDuration(Loaded, "caps_lock"),
			"a key follows the global delay until the file gives it one of its own")
		AssertTrue(TapHoldIsActive(Loaded, "caps_lock"), "the independent source is genuinely admitted at runtime")
		Report := TapHoldKeyReport(Fixture.tap, Defaults)
		AssertTrue(Report is Map)
		AssertEqual(1, Report.Count, "foreign namespaces and future arrays cannot invent configured keys")
		AssertEqual(Recommended ? "recommended" : "customised", Report["caps_lock"])
		Values := OnboardingReadCurrentValues(OnboardingCatalogue(), Fixture.path)
		AssertTrue(Values is Map)
		AssertContains(OnboardingValuesJson(Values), Recommended ? '"tap_holds.keys.caps_lock":true'
			: '"tap_holds.keys.caps_lock":"customised"', "the actual wizard shows the active key's choice")
		if Recommended {
			Same := TapHoldImportImage(Fixture.tap, Defaults, ["caps_lock"])
			AssertTrue(Same["preserve_source"], "reimporting the same recommendation is an exact no-op")
			AssertEqual(Source, Same["content"])
		} else {
			Failure := ""
			try TapHoldImportImage(Fixture.tap, Defaults, ["caps_lock"])
			catch as Err
				Failure := Err.Message
			AssertContains(Failure, "holds the user's own setting", "the actual custom-key guard refuses before rendering")
		}
		; The shared writer inserts no new table through an inline owner.
		if Shape == "inline" {
			AssertThrows(TapHoldImportImage.Bind(Fixture.tap, Defaults, ["left_alt"]),
				"an inline keys table takes no new key")
			AssertTrue(FSUtf8ExactMatches(Fixture.tap, Source), "the refusal leaves the file untouched")
			return
		}
		Image := TapHoldImportImage(Fixture.tap, Defaults, ["left_alt"])
		AssertEqual(Source, Image["source_content"])
		_THS_AssertForeign(Image["content"])
		AssertEqual(TapHoldMigrationRegistry()["current"], TOML_ParseDocument(Image["content"])["_meta"]["schema_version"],
			"a tap-hold import keeps the tap-hold version, never config.toml's")
		Backup := TapHoldImportBackup(Fixture.tap, Image)
		AssertTrue(FSUtf8ExactMatches(Backup, Source), "the real import backup retains the complete original image")
		AssertTrue(FSUtf8ExactMatches(Fixture.tap, Source), "report, refusal and detached rendering never publish")
		AssertTrue(FSWriteDurable(Fixture.tap . ".restart", Image["content"]))
		Reloaded := LoadTapHoldToml(Fixture.tap . ".restart", Defaults)
		AssertEqual(Recommended ? "enter" : "escape", TapHoldTapAction(Reloaded, "caps_lock"), "an unchecked key is kept")
		Preset := LoadTapHoldToml(Defaults)
		for Field, Value in Preset["keys"]["left_alt"]
			AssertEqual(Value, Reloaded["keys"]["left_alt"][Field], "the checked key imports its real preset")
	} finally {
		_OnboardingCatalogue := SavedCatalogue
		_THS_Cleanup(Fixture)
	}
}

; The scope applies live (64392c7895): it settles its two-file journal in this
; process and publishes the map it wrote, where it once reloaded the driver.
_THS_Scope(Shape, Mode) {
	global _SharedDir, TapHold, GestureActionParameters, CategoryEnabled
	Source := _THS_Source(Shape), Fixture := _THS_Fixture(Source)
	Saved := IsSet(TapHold) ? TapHold : unset
	OldParameters := GestureActionParameters, OldCategories := CategoryEnabled
	OldGateFeatures := MasterGateState()["features"], OldGateTapHold := MasterGateState()["tap_hold"]
	Bundle := 0, Launches := 0, Follows := []
	Launch(_Success, Borrowed, _Refused) {
		Bundle := Borrowed, Launches += 1
		return true
	}
	Follow(Reason, _KeyId, _RebuildFn) {
		Follows.Push(Reason)
		return 1
	}
	try {
		Defaults := _SharedDir . "\tap_hold\data\defaults.toml"
		TapHold := LoadTapHoldToml(Fixture.tap, Defaults), Before := TapHold
		AssertEqual("escape", TapHoldTapAction(TapHold, "caps_lock"))
		Fixture.options["tap_hold_path"] := Fixture.tap
		Fixture.options["tap_hold_defaults"] := Defaults
		Fixture.options["reload"] := Launch
		Fixture.options["follow"] := Follow
		Commands := _TH_ScopeCommands(Fixture.options)
		Receipt := (Commands[Mode == "clear" ? "scope_clear" : "scope_restore"])()
		; The preset's other keys would be new tables through the inline owner, which
		; the shared writer refuses: the command says so and the file stays.
		if Shape == "inline" && Mode != "clear" {
			AssertEqual("refused", Receipt["status"])
			AssertTrue(FSUtf8ExactMatches(Fixture.tap, Source), "the refusal leaves the file untouched")
			AssertEqual(ObjPtr(Before), ObjPtr(TapHold), "a refusal preserves the running remapping map")
			return
		}
		AssertEqual("committed", Receipt["status"], "the real submenu command settles its two-file scope in this process")
		AssertEqual(0, Launches, "the scope no longer reloads the driver")
		AssertEqual(1, Follows.Length, "the scope is followed like a tap-hold command")
		After := FSReadUtf8Exact(Fixture.tap)
		_THS_AssertForeign(After)
		if Shape == "inline"
			AssertContains(After, 'future_note = "keep"', "scope ownership never removes a future key field")
		AssertTrue(FSWriteDurable(Fixture.tap . ".restart", After))
		Reloaded := LoadTapHoldToml(Fixture.tap . ".restart", Defaults)
		if Mode == "clear" {
			AssertEqual(0, Reloaded["keys"].Count, "clear cannot acknowledge while an admitted alias still remaps keys")
			AssertFalse(TapHoldIsActive(Reloaded, "caps_lock"))
		} else {
			Preset := LoadTapHoldToml(Defaults)
			AssertEqual(Preset["keys"].Count, Reloaded["keys"].Count)
			for KeyId, Entry in Preset["keys"] {
				for Field, Value in Entry
					AssertEqual(Value, Reloaded["keys"][KeyId][Field], KeyId . "." . Field)
			}
		}
		; The running driver now holds what the next boot would read.
		AssertTrue(ObjPtr(Before) != ObjPtr(TapHold), "the scope publishes a new remapping map")
		AssertEqual(Reloaded["keys"].Count, TapHold["keys"].Count, "the live keys are the written ones")
		AssertEqual(TapHoldIsActive(Reloaded, "caps_lock"), TapHoldIsActive(TapHold, "caps_lock"),
			"an alias the file no longer admits stops remapping live")
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		TapHold := IsSet(Saved) ? Saved : unset
		GestureActionParameters := OldParameters, CategoryEnabled := OldCategories
		MasterGateState()["features"] := OldGateFeatures, MasterGateState()["tap_hold"] := OldGateTapHold
		_THS_Cleanup(Fixture)
	}
}

_THS_InheritanceIntent() {
	global _SharedDir
	Fixture := _THS_Fixture(""), Defaults := _SharedDir . "\tap_hold\data\defaults.toml"
	try {
		for Index, Literal in ["true", "false", "1", "0", '"true"', '"1"'] {
			Path := Fixture.directory . "\inherit-" . Index . ".toml"
			Fixture.paths.Push(Path)
			AssertTrue(FSWriteDurable(Path, "tap_hold.inherit_defaults = " . Literal . "`n"))
			Loaded := LoadTapHoldToml(Path, Defaults)
			Report := TapHoldKeyReport(Path, Defaults)
			AssertTrue(Report is Map)
			AssertEqual(Loaded["keys"].Count, Report.Count, "only a genuine true literal inherits recommendations: " . Literal)
			AssertEqual(Literal == "true", Report.Count > 0)
		}
	} finally _THS_Cleanup(Fixture)
}

_THS_InvalidNamespaceRefuses() {
	global _SharedDir
	Fixture := _THS_Fixture(""), Defaults := _SharedDir . "\tap_hold\data\defaults.toml"
	try {
		for Index, Source in ['tap_hold = []`n', '[tap_hold]`nkeys = []`n'] {
			Path := Fixture.directory . "\invalid-" . Index . ".toml"
			Fixture.paths.Push(Path)
			AssertTrue(FSWriteDurable(Path, Source))
			Loaded := LoadTapHoldToml(Path, Defaults)
			AssertEqual(0, Loaded["keys"].Count, "an array cannot lend a scalar key namespace")
			AssertTrue(TapHoldKeyReport(Path, Defaults) is String, "a blocked source is never a neutral import page")
			AssertThrows(() => TapHoldImportImage(Path, Defaults, ["caps_lock"]))
			for Mode in ["clear", "recommended"]
				AssertThrows(ObjBindMethod(TapHoldScopeOwner(Path, Defaults, Mode), "Build"))
			AssertTrue(FSUtf8ExactMatches(Path, Source), "all refused consumers preserve the malformed container")
		}
	} finally _THS_Cleanup(Fixture)
}

for _THS_Shape in ["dotted", "quoted", "inline"] {
	for _THS_Recommended in [false, true]
		Test("tap-hold semantic consumers: " . _THS_Shape . " reports " . (_THS_Recommended ? "recommended" : "customised")
			. " and protects imports (tap-hold-semantic-consumers)", _THS_ReportAndImport.Bind(_THS_Shape, _THS_Recommended))
	for _THS_Mode in ["clear", "recommended"]
		Test("tap-hold semantic consumers: " . _THS_Shape . " " . _THS_Mode . " applies live (tap-hold-semantic-consumers)",
			_THS_Scope.Bind(_THS_Shape, _THS_Mode))
}
Test("tap-hold semantic consumers: inheritance keeps the runtime Boolean contract (tap-hold-semantic-consumers)", _THS_InheritanceIntent)

Test("tap-hold semantic consumers: blocked namespaces refuse without publication (tap-hold-semantic-consumers)", _THS_InvalidNamespaceRefuses)
