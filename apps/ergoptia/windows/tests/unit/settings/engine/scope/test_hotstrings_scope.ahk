; tests/unit/settings/engine/scope/test_hotstrings_scope.ahk

; Real files, admitted publication and recovery; only replacement launch is a port.
_HotstringsScopeFixture(PersonalCount := 1, InitialSuffix := "") {
	Assert(InitialSuffix is String, "the scope cohort's extra current-schema preferences precede genuine native boot")
	Source := '[category_enabled]`nhotstrings = true`n[hotstrings]`npreview_ai_enabled = true`n[hotstrings.personal.words]`nenabled = true`ntime_activation_seconds = 4`n[private]`ncredential = "keep"`n'
	Fixture := _ScopeOwnerFixture(Source . InitialSuffix)
	Fixture.overrides := Fixture.directory . "\hotstrings_config.toml"
	Fixture.overrideSource := '[autocorrection]`ndelay_offset = 2.75`nunknown = "keep"`n[autocorrection.words]`npriority = 5`n[foreign]`ndelay = 9`n'
	Fixture.personalSource := '[_meta]`ndelay = 2.5`ndescription = "Keep corpus"`nunknown = "keep"`n[_meta.sections.words]`nshow_tooltip = false`nunknown = "keep"`n[[words]]`n"abc" = "replacement"`n'
	Fixture.catalogue := [{ Key: "autocorrection", Path: "", IsPersonal: false, IsExtension: false }]
	Fixture.personal := []
	Loop PersonalCount {
		Path := Fixture.directory . "\personal" . A_Index . ".toml"
		Assert(FSWriteDurable(Path, Fixture.personalSource))
		Fixture.personal.Push(Path)
		Fixture.catalogue.Push({ Key: "personal:personal" . A_Index, Path: Path, IsPersonal: true, IsExtension: false })
	}
	Assert(FSWriteDurable(Fixture.overrides, Fixture.overrideSource))
	Assert(FSWriteDurable(Fixture.path, Fixture.source))
	Fixture.options["override_path"] := Fixture.overrides
	Fixture.options["personal_path"] := Fixture.personal[1]
	Fixture.options["catalogue"] := (*) => Fixture.catalogue
	Fixture.options["sections"] := (*) => [{ Name: "words" }]
	Fixture.options["category_gate_paths"] := (*) => []
	; The cohort, refusal and rollback cases below exercise the journal every
	; reloading scope shares; _HotstringsScopeAppliesLive takes the live path.
	Fixture.options["live"] := 0
	return Fixture
}

_HotstringsScopeRoundTrip() {
	Fixture := _HotstringsScopeFixture()
	; Injected owners may retain a spelling different from file discovery.
	Fixture.options["personal_path"] := StrReplace(Fixture.personal[1], "\", "/")
	Fixture.catalogue[2].Path := Fixture.options["personal_path"]
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		for Mode in ["clear", "recommended"] {
			Fixture.options["stamp"] := Mode
			Commands := _HS_ScopeCommands(Fixture.options)
			Receipt := (Commands[Mode == "clear" ? "scope_clear" : "scope_restore"])()
			AssertEqual(Receipt["status"], "pending")
			Config := TOML_ParseFreshFile(Fixture.path)
			; A restore leaves the user's own sections as they are; a clear resets them.
			if Mode == "clear"
				Assert(!Config["hotstrings.personal.words"].Has("enabled"))
			else {
				AssertEqual(true, Config["hotstrings.personal.words"]["enabled"], "a restore keeps a personal section on")
				AssertEqual(4, Config["hotstrings.personal.words"]["time_activation_seconds"])
			}
			; The AI preview switch is a hotstrings key on every driver: a restore
			; keeps it (restore_exclude); it is active by default, so a clear
			; writes its off value instead of deleting the row.
			if Mode == "clear"
				AssertEqual(false, Config["hotstrings"]["preview_ai_enabled"], "a clear turns the AI preview switch off")
			else
				AssertEqual(true, Config["hotstrings"]["preview_ai_enabled"], "a restore keeps the AI preview switch")
			AssertEqual(Config["private"]["credential"], "keep")
			Overrides := TOML_ParseFreshFile(Fixture.overrides)
			Assert(!Overrides["autocorrection"].Has("delay_offset"), "a clear or restore drops the stored delay offset")
			Assert(!Overrides["autocorrection"].Has("delay"))
			Assert(!Overrides["autocorrection.words"].Has("priority"))
			Assert(!Overrides.Has("__global__"), "no delimiter string is owned by the override file")
			AssertEqual(Overrides["autocorrection"]["unknown"], "keep")
			AssertEqual(Overrides["foreign"]["delay"], 9)
			Personal := TOML_ParseFreshFile(Fixture.personal[1])
			if Mode == "clear" {
				Assert(!Personal["_meta"].Has("delay"))
				Assert(!Personal["_meta.sections.words"].Has("show_tooltip"))
			} else
				AssertEqual(FSReadUtf8Exact(Fixture.personal[1]), Fixture.personalSource,
					"a restore leaves the personal file's tuning untouched")
			AssertEqual(Personal["_meta"]["description"], "Keep corpus")
			AssertContains(FSReadUtf8Exact(Fixture.personal[1]), '"abc" = "replacement"')
			for Path in [Fixture.path, Fixture.overrides, Fixture.personal[1]]
				Assert(!_ConfigWriteLeaseTryAcquire(Path, "concurrent-editor"))
			Refusal.Call("native refusal")
			AssertEqual(Receipt["status"], "refused")
			AssertEqual(FSReadUtf8Exact(Fixture.path), Fixture.source)
			AssertEqual(FSReadUtf8Exact(Fixture.overrides), Fixture.overrideSource)
			AssertEqual(FSReadUtf8Exact(Fixture.personal[1]), Fixture.personalSource)
		}
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: all stores publish together and restore exact bytes after native refusal", _HotstringsScopeRoundTrip)

; The scope applies live (2026-12-12): it settles its journal in this process,
; publishes the switches, gates and delimiters it leaves, then follows them like
; a hotstring switch, where it reloaded the driver, about ten seconds.
_HotstringsScopeAppliesLive(Mode) {
	global Features, CategoryEnabled, _HotstringsTerminatorRecords, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	Suffix := '[hotstrings.terminator_states]`nspace = false`n'
	Fixture := _HotstringsScopeFixture(1, Suffix)
	Fixture.options.Delete("live")
	Fixture.options["stamp"] := "live-" . Mode
	Saved := { root: Features["hotstrings"], categories: CategoryEnabled,
		gateFeatures: MasterGateState()["features"], gateTapHold: MasterGateState()["tap_hold"],
		records: _HotstringsTerminatorRecords, word: HSE_WORD_TERMINATORS, consumed: HSE_CONSUMED_DELIMITERS }
	; The suite's Features is a stub; the scope's rows name the shipped tree.
	Built := ManifestBuildFeaturesMap()["hotstrings"]
	Features["hotstrings"] := _HSDeepCloneMap(Built)
	MasterGateState()["features"] := Saved.gateFeatures.Clone()
	MasterGateState()["features"]["hotstrings"] := _HSDeepCloneMap(Built)
	; The boot seeds every hotstring category gate the scope can name.
	CategoryEnabled := Saved.categories.Clone()
	HotstringsSeedLanguageCategoryGates(CategoryEnabled)
	Launches := 0, Bundle := 0, Follows := []
	Launch(_Success, Borrowed, _Refused) {
		Launches += 1, Bundle := Borrowed
		return true
	}
	Follow(OverridePath) {
		Follows.Push(OverridePath)
		return true
	}
	Fixture.options["reload"] := Launch
	Fixture.options["follow"] := Follow
	try {
		Receipt := (_HS_ScopeCommands(Fixture.options)[Mode == "clear" ? "scope_clear" : "scope_restore"])()
		AssertEqual("committed", Receipt["status"], "the scope is settled in this process")
		AssertEqual(0, Launches, "the scope no longer reloads the driver")
		AssertEqual(1, Follows.Length, "the scope is followed like a hotstring switch")
		AssertEqual(Fixture.overrides, Follows[1], "the follower reads the rewritten override file")
		Assert(!FileExist(ConfigTransitionWalPath(Fixture.options["locator"])), "the journal is settled")
		for Path in [Fixture.path, Fixture.overrides, Fixture.personal[1]] {
			Probe := _ConfigWriteLeaseTryAcquire(Path, "probe")
			Assert(Probe is Object, "the settled scope releases its files")
			_ConfigWriteLeaseRelease(Probe)
		}
		; The running driver now holds what the next boot would read.
		Config := TOML_ParseFreshFile(Fixture.path)
		AssertEqual(Config["hotstrings"]["preview_ai_enabled"], Features["hotstrings"]["preview_ai_enabled"],
			"the live AI preview switch is the written one")
		AssertEqual(Mode == "clear" ? false : true, Features["hotstrings"]["preview_ai_enabled"])
		Assert(!_HSDP_Has(Config, "hotstrings.terminator_states", "space"), "the shipped delimiter state is deleted")
		Assert(_HotstringsTerminatorRecords.Source == FSReadUtf8Exact(Fixture.path),
			"the delimiter owner holds the rewritten source")
		for Definition in HSE_Terminators.all() {
			if Definition.Get("key", "") == "space"
				AssertEqual(!!Definition["default_enabled"], _HotstringsTerminatorRecords.Builtin["space"].Enabled,
					"the live space delimiter is back on its catalogue default")
		}
	} finally {
		Features["hotstrings"] := Saved.root
		CategoryEnabled := Saved.categories
		MasterGateState()["features"] := Saved.gateFeatures, MasterGateState()["tap_hold"] := Saved.gateTapHold
		_HotstringsTerminatorRecords := Saved.records
		HSE_WORD_TERMINATORS := Saved.word, HSE_CONSUMED_DELIMITERS := Saved.consumed
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: the clear applies live, without a reload", _HotstringsScopeAppliesLive.Bind("clear"))
Test("hotstrings-scope: the restore applies live, without a reload", _HotstringsScopeAppliesLive.Bind("recommended"))

; A second name for the primary file (a hard link beside it) shares the clear's
; lease: the clear neither refuses nor publishes the file twice, and a native
; refusal restores the one physical file through either name.
_HotstringsScopeHardLinkAlias() {
	Fixture := _HotstringsScopeFixture()
	Alias := Fixture.directory . "\alias.toml"
	AssertTrue(DllCall("kernel32\CreateHardLinkW", "Str", Alias, "Str", Fixture.personal[1], "Ptr", 0, "Int"),
		"the real hard-link alias must be created")
	Fixture.catalogue.Push({ Key: "personal:alias", Path: Alias, IsPersonal: true, IsExtension: false })
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	Fixture.options["stamp"] := "clear"
	try {
		Receipt := (_HS_ScopeCommands(Fixture.options)["scope_clear"])()
		AssertEqual(Receipt["status"], "pending", "the alias neither refuses nor duplicates the clear")
		Personal := TOML_ParseFreshFile(Fixture.personal[1])
		Assert(!Personal["_meta"].Has("delay"), "the primary file is cleared")
		AssertEqual(FSReadUtf8Exact(Alias), FSReadUtf8Exact(Fixture.personal[1]), "both names still read one file")
		Refusal.Call("native refusal")
		AssertEqual(FSReadUtf8Exact(Fixture.personal[1]), Fixture.personalSource)
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: a hard-link alias of the primary personal file neither refuses nor duplicates the clear",
	_HotstringsScopeHardLinkAlias)

; Native categories are category_enabled.<group> on Windows; the macOS/Linux
; hotstrings.groups/modules spelling belongs to extension packs only. A restore
; that inventoried native categories there wrote keys the loader then ignored
; and reported as unused on every start.
_HotstringsScopeNativeGroupsStayNative() {
	Fixture := _HotstringsScopeFixture()
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		Owner := HotstringsScopeFiles(Fixture.options, "recommended")
		for Path in Owner.Inventory() {
			AssertFalse(InStr(Path, "hotstrings.groups.") == 1 || InStr(Path, "hotstrings.modules.") == 1,
				"a native category must not be inventoried under the extension namespace: " . Path)
		}
		Fixture.options["stamp"] := "recommended"
		Receipt := (_HS_ScopeCommands(Fixture.options)["scope_restore"])()
		AssertEqual(Receipt["status"], "pending")
		Config := TOML_ParseFreshFile(Fixture.path)
		AssertFalse(Config.Has("hotstrings.groups") && Config["hotstrings.groups"].Has("autocorrection"),
			"the restore must not write [hotstrings.groups] autocorrection")
		AssertFalse(Config.Has("hotstrings.modules.autocorrection"),
			"the restore must not write [hotstrings.modules.autocorrection]")
		Refusal.Call("native refusal")
		AssertEqual(FSReadUtf8Exact(Fixture.path), Fixture.source)
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: a restore keeps native categories out of the extension namespace (native-groups-unused-keys)",
	_HotstringsScopeNativeGroupsStayNative)

; The Hotstrings menu declares both rows and registers them from the same
; provider, so a click reaches the scope owner the round trip above proves.
_HotstringsScopeManifestRows() {
	global _MenuDispatchCallbacks
	Body := _DriverFuncBody("_MI_StageHotstrings")
	Assert(Body != "", "_MI_StageHotstrings must be present in the driver source")
	Assert(InStr(Body, "_HS_ScopeCommands()") > 0,
		"the Hotstrings menu must register its scope rows from the tested provider")
	Fixture := _HotstringsScopeFixture()
	Refusal := 0, Bundle := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		Commands := _HS_ScopeCommands(Fixture.options)
		for Mode in ["clear", "recommended"] {
			Fixture.options["stamp"] := Mode
			Id := Mode == "clear" ? "scope_clear" : "scope_restore"
			Rendered := Menu()
			try {
				AssertEqual(1, MenuRenderer_AppendCommand(Rendered, "hotstrings_menu", Id, Commands),
					"hotstrings_menu must declare " . Id)
				ItemId := DllCall("GetMenuItemID", "ptr", Rendered.Handle, "int", 0, "uint")
				Assert(_MenuDispatchCallbacks.Has(ItemId))
				Receipt := (_MenuDispatchCallbacks[ItemId])()
				AssertEqual(Receipt["status"], "pending")
				Assert(!TOML_ParseFreshFile(Fixture.overrides)["autocorrection"].Has("delay_offset"))
				Refusal.Call("native refusal")
				AssertEqual(Receipt["status"], "refused")
				AssertEqual(FSReadUtf8Exact(Fixture.path), Fixture.source)
				AssertEqual(FSReadUtf8Exact(Fixture.overrides), Fixture.overrideSource)
			} finally Rendered.Delete()
		}
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: the Hotstrings menu draws both scope rows and runs the owner", _RRNC_NoDialog.Bind("Hotstrings", _HotstringsScopeManifestRows))

_HotstringsScopeRefusals() {
	for Scenario in ["backup", "inventory", "external"] {
		Fixture := _HotstringsScopeFixture()
		Backups := 0, Launches := 0
		Backup(SelectedScenario, State, Path, Content) {
			Backups += 1
			if SelectedScenario == "backup" && Backups == 2
				return false
			if SelectedScenario == "external" && Backups == 1
				Assert(FSWriteDurable(State.personal[1], State.personalSource . "# foreign edit`n"))
			return FSWriteCreateDurable(Path, Content)
		}
		Launch(*) {
			Launches += 1
			return false
		}
		Fixture.options["backup"] := Backup.Bind(Scenario, Fixture)
		Fixture.options["reload"] := Launch
		if Scenario == "inventory" {
			; The catalogue changes once admission holds the terminal barrier.
			Settle(*) {
				Fixture.catalogue.Push({ Key: "personal:new", Path: Fixture.directory . "\new.toml", IsPersonal: true, IsExtension: false })
				return true
			}
			Fixture.options["settle"] := Settle
		}
		try {
			Apply := "HotstringsScopeApply"
			Receipt := %Apply%("clear", Fixture.options)
			AssertEqual(Receipt["status"], "refused")
			AssertEqual(Launches, 0)
			if Scenario == "inventory"
				AssertEqual(Backups, 0, "unsupported or changed cohorts refuse before backup effects")
			else
				AssertEqual(Backups, Scenario == "backup" ? 2 : 3, "the intended effect boundary was reached")
			AssertEqual(FSReadUtf8Exact(Fixture.path), Fixture.source)
			AssertEqual(FSReadUtf8Exact(Fixture.overrides), Fixture.overrideSource)
			for Path in Fixture.personal
				AssertEqual(FSReadUtf8Exact(Path), Fixture.personalSource . (Scenario == "external" ? "# foreign edit`n" : ""), Scenario)
		} finally _ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: inventory backup and foreign edits refuse without partial publication", _HotstringsScopeRefusals)

_HotstringsScopeRecoveryDebt() {
	global _ConfigTransitionRetainedBarrier
	PriorRetained := _ConfigTransitionRetainedBarrier
	Fixture := _HotstringsScopeFixture()
	Bundle := 0, Handle := -1
	Port := ConfigTransitionProductionPort()
	AssertTrue(ConfigTransitionProductionPort(Port), "this rollback subject retains the actual native port owner")
	Launch(_Success, Borrowed, _Refused) {
		Bundle := Borrowed
		AssertFalse(FSUtf8ExactMatches(Fixture.path, Fixture.source), "the actual native journal published before physical rollback denial")
		; Share read/write but deny deletion: the real native replacement must fail.
		Handle := DllCall("kernel32\CreateFileW", "Str", Fixture.path,
			"UInt", 0x80000000, "UInt", 3, "Ptr", 0, "UInt", 3,
			"UInt", 0x00000080, "Ptr", 0, "Ptr")
		AssertTrue(Handle != -1, "the real Windows non-delete-sharing handle must be acquired")
		AssertTrue(ConfigTransitionProductionPort(Port), "physical sharing denial does not mutate native callbacks")
		return false
	}
	Fixture.options["port"] := Port
	Fixture.options["reload"] := Launch
	try {
		Receipt := HotstringsScopeApply("clear", Fixture.options)
		AssertEqual(Receipt["status"], "recovery_required")
		for Path in [Fixture.path, Fixture.overrides, Fixture.personal[1]] {
			Assert(_ConfigWriteLeaseSelectOwner(Bundle, Path) is Object)
			Assert(!_ConfigWriteLeaseTryAcquire(Path, "must remain blocked"))
		}
		AssertTrue(DllCall("kernel32\CloseHandle", "Ptr", Handle, "Int"), "the real sharing denial must close before native recovery")
		Handle := -1
		AssertTrue(ConfigTransitionProductionPort(Port), "the same genuine native port admits exact recovery")
		Recovered := ConfigTransitionRollbackOwned(Fixture.options["locator"], Bundle, Port)
		Assert(ConfigTransitionResultIs(Recovered, "recovered_old"))
		AssertEqual(FSReadUtf8Exact(Fixture.path), Fixture.source)
		AssertEqual(FSReadUtf8Exact(Fixture.overrides), Fixture.overrideSource)
		AssertEqual(FSReadUtf8Exact(Fixture.personal[1]), Fixture.personalSource)
	} finally {
		if Handle != -1 {
			AssertTrue(DllCall("kernel32\CloseHandle", "Ptr", Handle, "Int"), "fixture failure must close its genuine native handle")
			Handle := -1
		}
		try {
			if Bundle is Object {
				Resolution := ConfigTransitionRollbackOwned(Fixture.options["locator"], Bundle, Port)
				AssertTrue(ConfigTransitionResultIs(Resolution, "absent") || ConfigTransitionResultIs(Resolution, "recovered_old"),
					"fixture retirement resolves real native WAL debt before releasing its actual owner")
			}
			if Bundle is Object
				_ConfigWriteTerminalRelease(Bundle)
		} finally {
			PreviousCritical := A_IsCritical
			Critical("On")
			try {
				if Bundle is Object && _ConfigTransitionRetainedBarrier == Bundle
					_ConfigTransitionRetainedBarrier := PriorRetained
			} finally Critical(PreviousCritical)
		}
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-scope: failed compensation fences every store until exact recovery", _HotstringsScopeRecoveryDebt)

_HotstringsScopeProductionInventory() {
	_L4R_WithPack(Check)
	Check(Root, SourcePath) {
		global ScriptInformation, _ConfigDir, _ExtensionsDir, _HCW_CATEGORY_LIST
		SavedInformation := ScriptInformation, SavedConfig := _ConfigDir, SavedExtensions := _ExtensionsDir
		SavedList := _HCW_CATEGORY_LIST
		Fixture := _ScopeOwnerFixture()
		DirCreate(Fixture.directory . "\personal")
		Assert(FSWriteDurable(Fixture.directory . "\personal\neighbor.toml", '[[neighbor_only]]`n"other" = "entry"`n'))
		Path := Fixture.directory . "\personal\main.toml"
		Assert(FSWriteDurable(Path, '[[known]]`n"trigger" = "output"`n'))
		try {
			ScriptInformation := SavedInformation.Clone()
			ScriptInformation["PersonalHotstringsDir"] := Fixture.directory . "\personal\"
			; Equivalent spellings must match the canonical discovery identity.
			ScriptInformation["PersonalTomlPath"] := Fixture.directory . "\personal\.\main.toml"
			_ConfigDir := Fixture.directory, _ExtensionsDir := Root
			_HCW_CATEGORY_LIST := [{ Key: "untouched-ui" }]
			Owner := HotstringsScopeFiles(Map("override_path", Fixture.directory . "\overrides.toml"))
			; Populate the ordinary preview cache before the actual source changes.
			Entry := { Path: Path, IsPersonal: true, IsExtension: false }
			_HCW_GetSections(Entry)
			Assert(FSWriteDurable(Path, '[[known]]`n"trigger" = "output"`n[[new_section]]`n"new" = "entry"`n'))
			Found := Map()
			for Item in Owner.Inventory()
				Found[Item] := true
			Assert(Found.Has("hotstrings.groups.ext:sample:words"))
			Assert(Found.Has("hotstrings.modules.ext:sample:words.wanted"))
			Assert(Found.Has("hotstrings.personal.new_section.enabled"), "the scope reads fresh source sections")
			Assert(Found.Has("hotstrings.personal.new_section.time_activation_seconds"))
			Assert(!Found.Has("hotstrings.personal.neighbor_only.enabled"), "another personal file is not the primary source")
			AssertEqual(_HCW_CATEGORY_LIST[1].Key, "untouched-ui")
			Validated := ManifestScopeInventory("hotstrings", Map("catalogue", Owner.Inventory.Bind(Owner)))
			Assert(Validated.Length > 0)
		} finally {
			ScriptInformation := SavedInformation, _ConfigDir := SavedConfig, _ExtensionsDir := SavedExtensions
			_HCW_CATEGORY_LIST := SavedList
			_ScopeOwnerCleanup(Fixture)
		}
	}
}
Test("hotstrings-scope: production discovery inventories fresh personal and canonical extension identities", _HotstringsScopeProductionInventory)

; Measure the genuine captured source predicate separately from native WAL I/O.
; The original full transaction and its deadline remain unchanged below.
_HSC_CapturedRegistryGuardNativeTiming() {
	Fixture := _ScopeOwnerFixture()
	Hits := { count: 0 }, ObserverInstalled := false
	try {
		Registry := ConfigMigrateShippedRegistry()
		Guard := ConfigMigrateBoot(Fixture.path, "capture_noop")
		AssertTrue(HasMethod(Guard, "Call"), "genuine current boot issues the actual source guard")
		Accepted := 0
		Started := _TestClockMs()
		loop 32 {
			if Guard.Call(Fixture.source, 1)
				Accepted += 1
		}
		Elapsed := _TestClockMs() - Started
		_TestPrint("# group1-registry-native-phase: phase=captured_guard;calls=32;accepted=" . Accepted
			. ";duration_ms=" . Format("{:.3f}", Elapsed))
		AssertEqual(32, Accepted, "every invocation retains the actual full registry and current source admission")
		OriginalCount := Registry.Count
		Registry.DefineProp("Count", { Get: (*) => (Hits.count += 1, OriginalCount) })
		ObserverInstalled := true
		AssertFalse(Guard.Call(Fixture.source, 1), "the same genuine guard refuses the altered live registry")
		AssertEqual(0, Hits.count, "registry shape refusal executes no foreign Count observer")
		Registry.DeleteProp("Count")
		ObserverInstalled := false
		AssertTrue(Guard.Call(Fixture.source, 1), "exact native registry repair restores the same captured guard")
		AssertEqual(0, Hits.count)
		AssertTrue(FSUtf8ExactMatches(Fixture.path, Fixture.source), "guard measurement and refusal publish no file effects")
	} finally {
		try {
			if ObserverInstalled
				Registry.DeleteProp("Count")
		} finally _ScopeOwnerCleanup(Fixture)
	}
}
Test("hotstrings-capacity: genuine captured registry guard reports native predicate timing", _HSC_CapturedRegistryGuardNativeTiming)

_HotstringsScopeLargeCatalogue() {
	PhaseStarted := _TestClockMs()
	Fixture := _HotstringsScopeFixture(32)
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		_HSC_TraceNativePhase("fixture", PhaseStarted)
		PhaseStarted := _TestClockMs()
		Receipt := HotstringsScopeApply("clear", Fixture.options)
		_HSC_TraceNativePhase("apply", PhaseStarted)
		AssertEqual("pending", Receipt["status"], "all 34 changed stores fit one transaction")
		PhaseStarted := _TestClockMs()
		Journal := ConfigTransitionInspect(Fixture.options["locator"], ConfigTransitionProductionPort())
		_HSC_TraceNativePhase("inspect", PhaseStarted)
		Assert(ConfigTransitionResultIs(Journal, "ready"))
		AssertEqual(34, Journal["record"]["targets"].Length)
		AssertEqual(34, Receipt["backups"].Length)
		PhaseStarted := _TestClockMs()
		for Path in Fixture.personal {
			Assert(!InStr(FSReadUtf8Exact(Path), "delay = 2.5"))
			AssertContains(FSReadUtf8Exact(Path), '"abc" = "replacement"')
			Assert(!_ConfigWriteLeaseTryAcquire(Path, "concurrent-editor"))
		}
		_HSC_TraceNativePhase("verify_pending", PhaseStarted)
		PhaseStarted := _TestClockMs()
		Refusal.Call("replacement refused")
		_HSC_TraceNativePhase("refusal", PhaseStarted)
		PhaseStarted := _TestClockMs()
		AssertEqual("refused", Receipt["status"])
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		AssertEqual(Fixture.overrideSource, FSReadUtf8Exact(Fixture.overrides))
		for Path in Fixture.personal
			AssertEqual(Fixture.personalSource, FSReadUtf8Exact(Path))
		_HSC_TraceNativePhase("verify_rollback", PhaseStarted)
	} finally {
		try {
			PhaseStarted := _TestClockMs()
		} finally {
			if Bundle is Object
				_ConfigWriteTerminalRelease(Bundle)
			_ScopeOwnerCleanup(Fixture)
		}
		_HSC_TraceNativePhase("cleanup", PhaseStarted)
	}
}
Test("hotstrings-capacity: 32 personal files publish and roll back as one journal", _HotstringsScopeLargeCatalogue)





; =================================================
; =================================================
; ======= 1/ Measured delay recommendations =======
; =================================================
; =================================================

_HotstringsScopeDelayVectorInherited(Vector, *) {
	return Vector["inherited"]
}

_HotstringsScopeDelayVectors() {
	global _SharedDir
	Fixture := JsonParse(FSReadUtf8Exact(_SharedDir .
		"\tests\corpus\hotstrings\scope_override_delay_vectors.json"))
	for Vector in Fixture["vectors"] {
		Rows := HotstringsScopeDelayRecommendations(Vector["mode"], Fixture["features"],
			[Map("id", Vector["id"], "sections", [Vector["section"]],
				"bundled", Vector["bundled"])], _HotstringsScopeDelayVectorInherited.Bind(Vector))
		AssertEqual(Vector.Has("expected") ? 1 : 0, Rows.Length, Vector["name"])
		if Vector.Has("expected") {
			AssertEqual(Vector["id"], Rows[1]["group"], Vector["name"])
			AssertEqual(Vector["section"], Rows[1]["section"], Vector["name"])
			AssertEqual(Vector["expected"], Rows[1]["seconds"], Vector["name"])
			AssertEqual(Vector["inherited"], Rows[1]["inherited"], Vector["name"])
		}
	}
}
Test("hotstrings-scope: independent delay vectors agree with both Lua drivers", _HotstringsScopeDelayVectors)

_HotstringsScopeSectionDefaultDelayVectors() {
	global _SharedDir
	Fixture := JsonParse(FSReadUtf8Exact(_SharedDir .
		"\tests\corpus\hotstrings\section_default_delay_vectors.json"))
	AssertTrue(Fixture["vectors"].Length >= 10, "the corpus must hold its vectors")
	for Vector in Fixture["vectors"]
		AssertEqual(Vector.Has("expected") ? Vector["expected"] : "",
			HotstringsSectionDefaultDelay(Fixture["features"], Vector["group"], Vector["section"]), Vector["name"])
}
Test("hotstrings-scope: declared section delays agree with both Lua drivers", _HotstringsScopeSectionDefaultDelayVectors)

; The user's config.toml leaf of a built-in section comes before its manifest
; default; a section that declares nothing falls through to its file and the base.
_HotstringsScopeDeclaredDelayReadsConfig() {
	global Features, _HotstringsOverrides, _HSResolveCache, _HSResolveGen, HotstringGroupConfig
	Saved := { overrides: _HotstringsOverrides, cache: _HSResolveCache, generation: _HSResolveGen,
		groups: HotstringGroupConfig }
	Node := Features["hotstrings"][ConfigLeaf.DISTANCES_REDUCTION]["qu"]
	Had := Node.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS)
	Previous := Had ? Node[ConfigLeaf.TIME_ACTIVATION_SECONDS] : ""
	try {
		_HotstringsOverrides := Map()
		_HSResolveCache := Map()
		HotstringGroupConfig := Map("distancesreduction", { Delay: 1.25, Color: "", ShowTooltip: "",
			Priority: "", Sections: Map() })
		Node[ConfigLeaf.TIME_ACTIVATION_SECONDS] := 0.5
		HotstringsResolveBumpGen()
		AssertEqual(0.5, HotstringsResolve("distancesreduction", "qu").Delay,
			"the manifest default beats the category file")
		AssertEqual(1.25, HotstringsResolve("distancesreduction", "comma_j").Delay,
			"a section declaring no delay waits its category file")
		AssertEqual(1.25, HotstringsResolve("distancesreduction", "").Delay,
			"the category row reads its file")
		Node[ConfigLeaf.TIME_ACTIVATION_SECONDS] := 0.3
		HotstringsResolveBumpGen()
		AssertEqual(0.3, HotstringsResolve("distancesreduction", "qu").Delay,
			"the user's config.toml leaf beats the manifest default")
		AssertFalse(HotstringsResolve("distancesreduction", "qu").HasOverride,
			"a declared delay is not an override-file value")
	} finally {
		if Had
			Node[ConfigLeaf.TIME_ACTIVATION_SECONDS] := Previous
		else if Node.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS)
			Node.Delete(ConfigLeaf.TIME_ACTIVATION_SECONDS)
		_HotstringsOverrides := Saved.overrides
		_HSResolveCache := Saved.cache
		_HSResolveGen := Saved.generation
		HotstringGroupConfig := Saved.groups
	}
}
Test("hotstrings-scope: a built-in section waits its config.toml leaf, else its manifest default",
	_HotstringsScopeDeclaredDelayReadsConfig)

; The three measured families share one fixture and one transaction per mode: the
; journal is the same whichever sections it carries, and it costs far more than
; the per-family checks. Each family keeps its own assertions.
_HotstringsScopeMeasuredDelayRoundTrip() {
	static Families := ["brands_consumer", "acronyms_tech", "data_science"]
	global _HotstringsOverrides, _HSResolveCache, _HSResolveGen, HotstringGroupConfig
	Saved := { overrides: _HotstringsOverrides, cache: _HSResolveCache, generation: _HSResolveGen,
		groups: HotstringGroupConfig }
	Fixture := _HotstringsScopeFixture()
	FamilySections := []
	for Family in Families
		FamilySections.Push({ Name: Family })
	Fixture.options["sections"] := (Entry) => Entry.IsPersonal ? [{ Name: "words" }] : FamilySections
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		; Other resolver fixtures deliberately seed empty metadata. This real-corpus
		; round trip owns a fresh cache so the actual TOML parser supplies inheritance.
		HotstringGroupConfig := Map()
		; The resolver memoises per generation, and other suites restore the
		; generation counter after bumping it, so a stale entry of an earlier suite
		; can carry the very generation this round trip reaches. Own a fresh memo.
		_HSResolveCache := Map()
		; A built-in section waits the delay its manifest row declares (the
		; maintainer's decision of 3 November 2026), so deletion already inherits
		; the recommendation and neither mode writes a delay.
		for Family in Families {
			AssertEqual(0.5, _HotstringsScopeInheritedDelay("autocorrection", Family),
				"deletion inherits the section's declared 0.5 seconds: " . Family)
			AssertEqual(0.5, ManifestValueFor("hotstrings.autocorrection." . Family . ".time_activation_seconds", "recommended"),
				"the real shared manifest recommends 0.5 seconds: " . Family)
		}
		for Mode in ["recommended", "clear"] {
			Fixture.options["stamp"] := "measured-delay-" . Mode
			Receipt := HotstringsScopeApply(Mode, Fixture.options)
			AssertEqual("pending", Receipt["status"])
			Overrides := TOML_ParseFreshFile(Fixture.overrides)
			for Family in Families {
				OwnedSection := "autocorrection." . Family
				Assert(!Overrides.Has(OwnedSection) || !Overrides[OwnedSection].Has("delay_offset"),
					Mode . " stores no delay: the section inherits its declared one: " . Family)
				Assert(!Overrides.Has(OwnedSection) || !Overrides[OwnedSection].Has("delay"),
					"the absolute spelling of earlier builds is never written back: " . Family)
			}
			_HotstringsOverrides := _ParseOverrides(Fixture.overrides)
			HotstringsOverridesApplyBase()
			HotstringsResolveBumpGen()
			for Family in Families
				AssertEqual(0.5, HotstringsResolve("autocorrection", Family).Delay,
					"the actual native resolver delivers the declared delay: " . Family)
			AssertEqual("keep", Overrides["autocorrection"]["unknown"])
			AssertEqual(9, Overrides["foreign"]["delay"])
			Personal := TOML_ParseFreshFile(Fixture.personal[1])
			AssertEqual("Keep corpus", Personal["_meta"]["description"])
			AssertContains(FSReadUtf8Exact(Fixture.personal[1]), '"abc" = "replacement"')
			for Path in [Fixture.path, Fixture.overrides, Fixture.personal[1]]
				Assert(!_ConfigWriteLeaseTryAcquire(Path, "concurrent-delay-editor"))
			Refusal.Call("native replacement refused measured delay")
			AssertEqual("refused", Receipt["status"])
			AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
			AssertEqual(Fixture.overrideSource, FSReadUtf8Exact(Fixture.overrides))
			AssertEqual(Fixture.personalSource, FSReadUtf8Exact(Fixture.personal[1]))
		}
	} finally {
		_HotstringsOverrides := Saved.overrides
		_HSResolveCache := Saved.cache
		_HSResolveGen := Saved.generation
		HotstringGroupConfig := Saved.groups
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
	Assert(HotstringGroupConfig == Saved.groups, "the original metadata cache identity is restored")
}
Test("hotstrings-scope: recommended and clear both leave every measured family on its declared delay and restore exact stores on refusal",
	_HotstringsScopeMeasuredDelayRoundTrip)

; Every category gate the boot seeds is restored on, the native groups without a
; static row included: « Réduction des distances » of the French plus-layer
; hotstrings kept its gate off, because only the language packs were listed
; (hotstrings-restore-ticks). The shared plan of macOS and Linux names every group.
_HotstringsScopeRestoresEveryCategoryGate() {
	Seeded := Map()
	HotstringsSeedLanguageCategoryGates(Seeded)
	Gates := _HotstringsScopeCategoryGatePaths()
	Inventory := ManifestScopeInventory("hotstrings", Map("catalogue", (*) => Gates))
	Rows := ManifestScopePlan("hotstrings", "recommended", Inventory).operations
	Restored := Map()
	for Row in Rows {
		if Row.Section == ConfigLeaf.CATEGORY_ENABLED && !(Row.HasOwnProp("Delete") && Row.Delete)
			Restored[Row.Key] := Row.Value
	}
	Assert(Seeded.Count >= 10, "the boot seeds the native and language category gates")
	for Category in Seeded {
		Key := _CategoryEnabledKey(Category)
		Assert(Restored.Has(Key), "the restore writes no row for category_enabled." . Key)
		AssertEqual(true, Restored[Key], "category_enabled." . Key . " is restored on")
	}
	Assert(Restored.Has("french_distancesreduction"), "the French distance reduction gate is restored")
}
Test("hotstrings-scope: the restore turns every seeded category gate on (hotstrings-restore-ticks)",
	_HotstringsScopeRestoresEveryCategoryGate)


; Native phase timing for the unchanged capacity subject. The real test clock
; and owned TAP reporter supply observations; no source, path or credentials
; are emitted, and no callback, admission or deadline is replaced.
_HSC_TraceNativePhase(Phase, Started) {
	Elapsed := _TestClockMs() - Started
	_TestPrint("# group1-capacity-native-phase: phase=" . Phase
		. ";duration_ms=" . Format("{:.3f}", Elapsed))
}
