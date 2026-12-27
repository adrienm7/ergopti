; tests/unit/hotstrings/engine/catalogue/packs/test_extension_switches.ahk

; ==============================================================================
; MODULE: Extension Hotstring Switches
; DESCRIPTION:
; The switches an extension's files and sections get, which sections load with
; them, what one click writes, and how a pack installed or removed while the
; driver runs replaces its switches and no other setting.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The switches of one tree as « group=1 | group.section=0 », in order.
_EXS_SwitchText(Target) {
	Text := ""
	for Category, On in Target["hotstrings"]["groups"]
		Text .= Category . "=" . On . " "
	for Category, Sections in Target["hotstrings"]["modules"] {
		Text .= "| " . Category . " "
		for Name, On in Sections
			Text .= Name . "=" . On . " "
	}
	return RTrim(Text)
}

; Packs « one » (two files) and « two » (one file), with their counts.
_EXS_Packs() {
	return [_EXP_Pack("one", ["words", "near", 2, "far", 5], ["names", "near", 11]), _EXP_Pack("two", ["words", "near", 100])]
}

; A tree whose switches are all on, but those named.
_EXS_Tree(Off*) {
	Target := Map("hotstrings", Map())
	HotstringExtensions_Seed(Target, _EXS_Packs(), (*) => 1)
	for Name in Off {
		Parts := StrSplit(Name, "/")
		if Parts.Length > 1
			Target["hotstrings"]["modules"][Parts[1]][Parts[2]] := 0
		else
			Target["hotstrings"]["groups"][Parts[1]] := 0
	}
	return Target
}





; =====================================
; =====================================
; ======= 2/ Switches and loads =======
; =====================================
; =====================================

_EXS_Seeds() {
	Asked := []
	Default(Path) {
		Asked.Push(Path)
		return 0
	}
	Target := Map("hotstrings", Map("groups", Map("ext:one:words", 1, "personal", 1),
		"modules", Map("ext:one:words", Map("near", 1, "gone", 1))))
	HotstringExtensions_Seed(Target, [_EXS_Packs()[1]], Default)
	AssertEqual("ext:one:names=0 ext:one:words=1 personal=1 | ext:one:names near=0 | ext:one:words far=0 gone=1 near=1",
		_EXS_SwitchText(Target), "a choice already made is kept")
	AssertEqual("hotstrings.modules.ext:one:words.far hotstrings.groups.ext:one:names hotstrings.modules.ext:one:names.near",
		_JoinParts(Asked), "only a missing switch takes its declared value")
	Empty := Map("hotstrings", Map())
	HotstringExtensions_Seed(Empty, [], Default)
	AssertEqual("0 0", Empty["hotstrings"]["groups"].Count . " " . Empty["hotstrings"]["modules"].Count)
}
Test("extension switches: a new pack takes its declared switches, a known one keeps its own (extension-switches)", _EXS_Seeds)

_EXS_PlansAndCounts() {
	Plan(Target, Master := 1) {
		Text := ""
		for Request in HotstringExtensions_RegistrationPlan(Target, _EXS_Packs(), Master)
			Text .= Request.category . "/" . Request.section . "@" . Request.path . " "
		return RTrim(Text)
	}
	AssertEqual("ext:one:words/near@one\words ext:one:words/far@one\words ext:one:names/near@one\names ext:two:words/near@two\words",
		Plan(_EXS_Tree()))
	AssertEqual("ext:one:words/far@one\words ext:two:words/near@two\words", Plan(_EXS_Tree("ext:one:names", "ext:one:words/near")))
	AssertEqual("", Plan(_EXS_Tree(), 0), "nothing loads while Hotstrings is off")
	AssertEqual(118, HotstringExtensions_Count(_EXS_Tree(), _EXS_Packs(), 1))
	AssertEqual(105, HotstringExtensions_Count(_EXS_Tree("ext:one:names", "ext:one:words/near"), _EXS_Packs(), 1))
	AssertEqual(0, HotstringExtensions_Count(_EXS_Tree(), _EXS_Packs(), 0))
	for Wrong in ["1", 2, -1, ""] {
		Target := _EXS_Tree()
		Target["hotstrings"]["groups"]["ext:two:words"] := Wrong
		AssertEqual("ValueError: Extension activation requires a Boolean preference.", _EXP_Answer(Plan.Bind(Target)), "switch " . Wrong)
	}
}
Test("extension switches: only sections that are on load and count (extension-switches)", _EXS_PlansAndCounts)

_EXS_Registers() {
	global _HotstringExtensionPaths
	Saved := _HotstringExtensionPaths, _HotstringExtensionPaths := Map()
	Loads := []
	Load(_This, Path, Category, Section) {
		Loads.Push(Path . ":" . Category . ":" . Section)
		return StrLen(Section)
	}
	try {
		AssertEqual(11, _EXP_WithPorts(Map(LoadExtTomlFile, Load),
			() => HotstringExtensions_Register(_EXS_Tree("ext:two:words"), _EXS_Packs(), 1)), "the loaded entries are added up")
		AssertEqual("one\words:ext:one:words:near one\words:ext:one:words:far one\names:ext:one:names:near", _JoinParts(Loads))
		AssertEqual("ext:one:names one\names ext:one:words one\words", _EXS_PathText(_HotstringExtensionPaths),
			"each loaded category names its file")
	} finally _HotstringExtensionPaths := Saved
}
_EXS_PathText(Paths) {
	Parts := []
	for Category, Path in Paths
		Parts.Push(Category, Path)
	return _JoinParts(Parts)
}
Test("extension switches: the sections that are on register from their files (extension-switches)", _EXS_Registers)

_EXS_Prepares() {
	global _HotstringBoundSources
	Saved := _HotstringBoundSources
	Packs := [_EXP_Bound(_EXS_Packs()[1], ["rolls.toml", "rolls"])], Target := Map("hotstrings", Map())
	try {
		Found := _EXP_WithPorts(Map(HotstringExtensions_Scan, (_This, Roots, *) => Roots == "the roots" ? Packs : []),
			() => HotstringExtensions_Prepare(Target, "the roots"))
		AssertTrue(Found == Packs)
		AssertEqual("rolls.toml", _HotstringBoundSources["rolls"]["path"], "the start routes the bound category")
		AssertEqual("ext:one:names=0 ext:one:words=0 | ext:one:names near=0 | ext:one:words far=0 near=0", _EXS_SwitchText(Target),
			"an extension starts switched off")
	} finally _HotstringBoundSources := Saved
}
Test("extension switches: the start finds the packs and seeds them off (extension-switches)", _EXS_Prepares)





; ============================
; ============================
; ======= 3/ One click =======
; ============================
; ============================

; Runs one switch over the packs given; the journal and the scan are ports.
_EXS_Click(Action, Packs := _EXS_Packs()) {
	Seen := { commits: 0 }
	Commit(_This, Area, Mode, Operations, Options, *) {
		Seen.commits += 1, Seen.scope := Area . "." . Mode, Seen.options := Options
		try Seen.rows := _SCC_RowText(Operations.Call())
		catch as Err
			Seen.rows := Type(Err) . ": " . Err.Message
		return "the receipt"
	}
	Scan(_This, Roots, *) {
		Seen.roots := Roots
		return Packs
	}
	Seen.answer := _EXP_WithPorts(Map(ConfigScopeCommitOperations, Commit, HotstringExtensions_Scan, Scan,
		_HotstringExtensions_CurrentRoots, (*) => "current"), () => _EXP_Answer(Action))
	return Seen
}

_EXS_OnePreference() {
	Set(Path, Value, Options*) => _EXS_Click(HotstringExtensions_SetEnabled.Bind(Path, Value, Options*))
	Group := Set("hotstrings.groups.ext:one:names", 1)
	AssertEqual("the receipt", Group.answer)
	AssertEqual("hotstrings.extension_preference", Group.scope)
	AssertEqual("hotstrings.groups|ext:one:names=1", Group.rows)
	AssertEqual("current", Group.roots, "the folders are read again at the click")
	AssertEqual(0, Group.options.Count)
	Ports := Map("roots", (*) => "given")
	Section := Set("hotstrings.modules.ext:one:words.far", 0, Ports)
	AssertEqual('hotstrings.modules."ext:one:words"|far=-', Section.rows, "off is the default, so nothing is stored")
	AssertEqual("given", Section.roots)
	AssertTrue(Section.options == Ports)
	for Path in ["hotstrings.groups.ext:gone:words", "hotstrings.modules.ext:one:words.gone", "ext:one:names", "hotstrings.groups."]
		AssertEqual("ValueError: The extension no longer owns this preference.", Set(Path, 1).rows, Path)
	for Wrong in ["1", 2] {
		Refused := Set("hotstrings.groups.ext:one:names", Wrong)
		AssertEqual("ValueError: Extension activation requires a Boolean preference.", Refused.answer)
		AssertEqual(0, Refused.commits, "nothing is opened for it")
	}
	Refused := Set("hotstrings.groups.ext:one:names", 1, "options")
	AssertEqual("TypeError: Extension publication requires an options map.", Refused.answer)
	AssertEqual(0, Refused.commits)
}
Test("extension switches: one switch writes one preference the pack still owns (extension-switches)", _EXS_OnePreference)

_EXS_OneCategory() {
	Set(Category, Value, Options*) => _EXS_Click(HotstringExtensions_SetCategoryEnabled.Bind(Category, Value, Options*))
	On := Set("ext:one:words", 1)
	AssertEqual("the receipt", On.answer)
	AssertEqual("hotstrings.extension_category_preference", On.scope)
	AssertEqual('hotstrings.groups|ext:one:words=1`nhotstrings.modules."ext:one:words"|near=1`n'
		. 'hotstrings.modules."ext:one:words"|far=1', On.rows, "the file and all its sections, none of another file")
	AssertEqual("current", On.roots)
	AssertEqual(0, On.options.Count)
	Ports := Map("roots", (*) => "given")
	Off := Set("ext:two:words", 0, Ports)
	AssertEqual('hotstrings.groups|ext:two:words=-`nhotstrings.modules."ext:two:words"|near=-', Off.rows)
	AssertEqual("given", Off.roots)
	AssertTrue(Off.options == Ports)
	AssertEqual("ValueError: Extension category selection refused: unknown-category", Set("ext:gone:words", 1).rows)
	Twins := [_EXS_Packs()[1], _EXS_Packs()[1]]
	AssertEqual("ValueError: Extension category ownership is ambiguous.",
		_EXS_Click(HotstringExtensions_SetCategoryEnabled.Bind("ext:one:words", 1), Twins).rows)
	AssertEqual("ValueError: Extension activation requires a Boolean preference.", Set("ext:one:words", 2).answer)
	AssertEqual("TypeError: Extension publication requires an options map.", Set("ext:one:words", 1, 5).answer)
}
Test("extension switches: a file's switch writes it with all its sections (extension-switches)", _EXS_OneCategory)

_EXS_CurrentRoots() {
	global _ConfigDir, _ExtensionsDir
	Saved := [_ConfigDir, _ExtensionsDir]
	try {
		_ConfigDir := "config", _ExtensionsDir := "bundled"
		AssertEqual("config after bundled", _EXP_WithPorts(Map(HotstringExtensions_Roots,
			(_This, Config, Bundled) => Config . " after " . Bundled), () => _HotstringExtensions_CurrentRoots()))
	} finally _ConfigDir := Saved[1], _ExtensionsDir := Saved[2]
}
Test("extension switches: a click reads the running folders (extension-switches)", _EXS_CurrentRoots)





; ================================
; ================================
; ======= 4/ While it runs =======
; ================================
; ================================

; Applies Packs live over a running and a desired tree. Rebuild answers Result.
_EXS_Live(Running, Desired, Master, Result := 1, Routed := Map(), Packs := _EXS_Packs()) {
	global _HotstringExtensionPacks, _HotstringExtensionPaths, _HotstringBoundSources, _HSResolveGen
	Saved := [_HotstringExtensionPacks, _HotstringExtensionPaths, _HotstringBoundSources]
	Seen := { rebuilds: 0, stored: 0 }
	Rebuild() {
		Seen.rebuilds += 1, Seen.critical := A_IsCritical
		return Result
	}
	Stored(Given) {
		Seen.stored := Given
		return _EXS_Tree("ext:one:words/far")
	}
	try {
		_HotstringExtensionPacks := "old packs", _HotstringExtensionPaths := Map("old", "path"), _HotstringBoundSources := Routed
		Before := _HSResolveGen
		Seen.result := HotstringExtensions_ApplyLive(Packs, Rebuild,
			Map("features", Running, "desired", Desired, "master", () => Master, "stored", Stored))
		Seen.packs := _HotstringExtensionPacks, Seen.paths := _HotstringExtensionPaths, Seen.renewed := _HSResolveGen - Before
		return Seen
	} finally _HotstringExtensionPacks := Saved[1], _HotstringExtensionPaths := Saved[2], _HotstringBoundSources := Saved[3]
}

_EXS_Tuned() => Map("hotstrings", Map("groups", Map("ext:old:words", 1, "personal", 1, "EXT:mine", 1),
	"modules", Map("ext:old:words", Map("near", 1), "personal", Map("a", 1)), "rolls", "kept"))

_EXS_LiveChange() {
	Kept := "EXT:mine=1 ", After := " | personal a=1"
	OnText := Kept . "ext:one:names=1 ext:one:words=1 ext:two:words=1 personal=1 | ext:one:names near=1 "
		. "| ext:one:words far=0 near=1 | ext:two:words near=1" . After
	OffText := StrReplace(StrReplace(OnText, "=1", "=0"), "personal=0", "personal=1")
	OffText := StrReplace(StrReplace(OffText, "personal a=0", "personal a=1"), "EXT:mine=0", "EXT:mine=1")
	Running := _EXS_Tuned(), Desired := _EXS_Tuned(), Packs := _EXS_Packs()
	Seen := _EXS_Live(Running, Desired, 0, 1, Map(), Packs)
	AssertEqual(1, Seen.result)
	AssertEqual(OnText, _EXS_SwitchText(Desired), "the user's choices are the stored ones")
	AssertEqual(OffText, _EXS_SwitchText(Running), "and nothing runs while Hotstrings is off")
	AssertEqual("kept", Running["hotstrings"]["rolls"])
	AssertTrue(Seen.stored == Packs && Seen.packs == Packs)
	AssertEqual("1 0 1 0", Seen.rebuilds . " " . Seen.paths.Count . " " . Seen.renewed . " " . Seen.critical,
		"one rebuild, with keys free, over renewed files and delays")
	Running := _EXS_Tuned(), Desired := _EXS_Tuned()
	_EXS_Live(Running, Desired, 1)
	AssertEqual(OnText, _EXS_SwitchText(Running))
	Single := _EXS_Tuned()
	_EXS_Live(Single, Single, 0)
	AssertEqual(OnText, _EXS_SwitchText(Single), "without a master, the one tree holds the choices")
	AssertEqual(0, _EXS_Live(_EXS_Tuned(), _EXS_Tuned(), 1, 0).result, "a refused rebuild is not done")
}
Test("extension switches: a pack changed live replaces its own switches only (extension-switches)", _EXS_LiveChange)

_EXS_LiveRefusal() {
	Bound := [_EXP_Bound(_EXS_Packs()[1], ["rolls.toml", "rolls"])]
	Running := _EXS_Tuned(), Before := _EXS_SwitchText(Running)
	Seen := _EXS_Live(Running, Running, 1, 1, Map(), Bound)
	AssertEqual("0 0 0 old packs", Seen.result . " " . Seen.rebuilds . " " . Seen.renewed . " " . Seen.packs)
	AssertEqual(Before, _EXS_SwitchText(Running), "a built-in category's file waits for a restart")
	AssertEqual(1, _EXS_Live(Running, Running, 1, 1, HotstringExtensions_RouteBound(Bound), Bound).result,
		"unless this start already uses it")
}
Test("extension switches: a file bound to a built-in category waits for a restart (extension-switches)", _EXS_LiveRefusal)

_EXS_StoredChoices() {
	global ConfigurationFile
	Saved := ConfigurationFile, Fixture := _ScopeOwnerFixture('[hotstrings.groups]`n"ext:one:names" = true`n')
	try {
		ConfigurationFile := Fixture.path
		Stored := _HotstringExtensions_StoredFeatures(_EXS_Packs())["hotstrings"]
		AssertEqual("1 0 0", Stored["groups"]["ext:one:names"] . " " . Stored["groups"]["ext:one:words"] . " "
			. Stored["modules"]["ext:one:words"]["far"], "the stored choices over the declared ones")
		Read(_This, Target, Path) => Path == ConfigurationFile ? -1 : 0
		AssertEqual("Error: The configuration could not be read for the extension packs.",
			_EXP_WithPorts(Map(ApplyConfigToml, Read), () => _EXP_Answer(() => _HotstringExtensions_StoredFeatures([]))))
		_EXP_WithPorts(Map(ApplyConfigToml, (*) => 0),
			() => AssertTrue(_HotstringExtensions_StoredFeatures([]) is Map, "a file without a choice is read all the same"))
	} finally {
		ConfigurationFile := Saved
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("extension switches: a live pack reads its stored choices (extension-switches)", _EXS_StoredChoices)
