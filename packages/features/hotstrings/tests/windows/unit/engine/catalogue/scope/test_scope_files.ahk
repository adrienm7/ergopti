; tests/unit/hotstrings/engine/catalogue/scope/test_scope_files.ahk

; ==============================================================================
; MODULE: Files a Hotstring Reset Rewrites
; DESCRIPTION:
; What « clear » and « restore the recommended values » plan for the override
; file, the personal files and the delimiters: the files they own, the settings
; they list, the exact rows and bytes, and each refusal before any write.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/scope.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body in a new temporary folder, then deletes it.
_SFI_InFolder(Body) {
	Folder := _LCT_TempDir()
	try return Body.Call(Folder)
	finally DirDelete(Folder, true)
}

; Runs Body with some functions answered by ports, then gives them back.
_SFI_WithPorts(Ports, Body) {
	try {
		for Owner, Port in Ports
			Owner.DefineProp("Call", { Call: Port })
		return Body.Call()
	} finally {
		for Owner in Ports
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
	}
}

; The message an action refuses with, "" when it goes through.
_SFI_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err.Message
	return ""
}

_SFI_Entry(Key, Path := "", IsPersonal := false, ExtId := "") {
	return { Key: Key, Path: Path, IsPersonal: IsPersonal, IsExtension: ExtId != "", ExtId: ExtId }
}

; The options of an owner with the catalogue given and one section per entry.
_SFI_Options(Folder, Entries, SectionNames := ["words"]) {
	Sections := []
	for Name in SectionNames
		Sections.Push({ Name: Name })
	return Map("override_path", Folder . "overrides.toml", "personal_path", Folder . "main.toml",
		"catalogue", (*) => Entries, "sections", (*) => Sections, "category_gate_paths", (*) => ["category_enabled.gate"],
		"inherited_delay", (*) => 2.0)
}

; Rows as « section|key=value », « - » for a deleted one.
_SFI_RowText(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index > 1 ? "`n" : "") . Row.Section . "|" . Row.Key . "="
			. (Row.HasOwnProp("Delete") ? (Row.Delete == 1 ? "-" : "?") : Row.Value)
	return Text
}

; The six leaves of one section, all deleted.
_SFI_Cleared(Section) {
	Text := ""
	for Leaf in ["delay", "delay_offset", "delay_unlimited", "color", "priority", "show_tooltip"]
		Text .= Section . "|" . Leaf . "=-`n"
	return Text
}

; Runs Body with the base expansion delay given.
_SFI_WithBaseDelay(Seconds, Body) {
	global Features
	Saved := Features
	Features := ManifestBuildFeaturesMap()
	Features["hotstrings"]["expansion_delay"] := Seconds
	try return Body.Call()
	finally Features := Saved
}





; =================================
; =================================
; ======= 2/ Owned settings =======
; =================================
; =================================

_SFI_OwnedPaths() {
	global _HotstringsOverridesPath, ScriptInformation
	_SFI_InFolder(Body)
	Body(Folder) {
		global _HotstringsOverridesPath, ScriptInformation
		Entries := [_SFI_Entry("autocorrection", Folder . "bundled.toml"), _SFI_Entry("personal:a", Folder . "a.toml", true),
			_SFI_Entry("personal:A", Folder . "A.TOML", true), _SFI_Entry("personal:o", Folder . "OVERRIDES.toml", true),
			_SFI_Entry("personal:b", Folder . "b.toml", true)]
		Owner := HotstringsScopeFiles(_SFI_Options(Folder, Entries))
		AssertEqual(_JoinParts([Folder . "overrides.toml", Folder . "a.toml", Folder . "b.toml"]), _JoinParts(Owner.paths),
			"the override file and each personal file once, never a shipped one")
		SavedOverrides := _HotstringsOverridesPath, SavedInformation := ScriptInformation
		try {
			_HotstringsOverridesPath := Folder . "current.toml"
			ScriptInformation := Map("PersonalTomlPath", Folder . "mine.toml")
			Owner := HotstringsScopeFiles(Map("catalogue", (*) => []))
			AssertEqual(Folder . "current.toml", Owner.overrides, "without a port, the running override file")
			AssertEqual(Folder . "mine.toml", Owner.personal, "and the running personal file")
			AssertEqual(Folder . "current.toml", _JoinParts(Owner.paths))
		} finally _HotstringsOverridesPath := SavedOverrides, ScriptInformation := SavedInformation
	}
}
Test("scope files: a reset owns the override file and every personal file once (scope-files)", _SFI_OwnedPaths)

_SFI_Inventory() {
	_SFI_InFolder(Body)
	Body(Folder) {
		FileAppend("", Folder . "main.toml", "UTF-8-RAW")
		FileAppend("", Folder . "other.toml", "UTF-8-RAW")
		Entries := [_SFI_Entry("autocorrection"), _SFI_Entry("personal:other", Folder . "other.toml", true),
			_SFI_Entry("personal:main", Folder . ".\main.toml", true), _SFI_Entry("ext:sample:words", "", false, "sample")]
		Owner := HotstringsScopeFiles(_SFI_Options(Folder, Entries, ["words", "names"]))
		AssertEqual("category_enabled.gate "
			. "hotstrings.personal.words.enabled hotstrings.personal.words.time_activation_seconds "
			. "hotstrings.personal.names.enabled hotstrings.personal.names.time_activation_seconds "
			. "hotstrings.groups.ext:sample:words hotstrings.modules.ext:sample:words.words "
			. "hotstrings.modules.ext:sample:words.names", _JoinParts(Owner.Inventory()),
			"only the main personal file and the extensions have switches of their own")
		Entries.Push(_SFI_Entry("personal:late", Folder . "late.toml", true))
		AssertEqual("The personal hotstring catalogue changed before admission.",
			_SFI_Refusal(() => Owner.Inventory()), "a file added after the click is not rewritten unowned")
	}
}
Test("scope files: a reset lists the gates, the main file's sections and the extensions (scope-files)", _SFI_Inventory)

; One file under several spellings has one identity; a missing one keeps its own.
_SFI_SourceIdentity() {
	_SFI_InFolder(Body)
	Body(Folder) {
		FileAppend("x", Folder . "Main.toml", "UTF-8-RAW")
		Key := _HotstringsScopeSourceKey(Folder . "Main.toml")
		AssertTrue(Key == StrLower(Folder . "main.toml"), "a file is known by its full path in lower case")
		AssertTrue(Key == _HotstringsScopeSourceKey(Folder . ".\MAIN.toml"))
		AssertEqual(_ConfigWriteLeaseKey(Folder . "gone.toml"), _HotstringsScopeSourceKey(Folder . "gone.toml"))
		Assert(_HotstringsScopeSourceKey(Folder . "gone.toml") != "")
	}
}
Test("scope files: one file keeps one identity under any spelling (scope-files)", _SFI_SourceIdentity)

; The shipped categories come from the settings window's list, the extensions
; from a fresh scan of the current folders.
_SFI_Catalogue() {
	Published := []
	Build(_This, Publish) {
		Published.Push(Publish)
		return [_SFI_Entry("autocorrection"), _SFI_Entry("ext:old:words", "old.toml", false, "old"),
			_SFI_Entry("personal:main", "main.toml", true)]
	}
	Scan(_This, Roots, *) => Roots == "the roots" ? [{ id: "sample", toml_files: [
		{ category: "ext:sample:words", path: "words.toml" }, { category: "ext:sample:names", path: "names.toml" }] }] : []
	Ports := Map(_HCW_BuildCategoryList, Build, HotstringExtensions_Scan, Scan,
		_HotstringExtensions_CurrentRoots, (*) => "the roots")
	Text := ""
	for Entry in _SFI_WithPorts(Ports, () => _HotstringsScopeCatalogue())
		Text .= Entry.Key . "," . Entry.Path . "," . Entry.IsPersonal . "," . Entry.IsExtension . "," . Entry.ExtId . "`n"
	AssertEqual("autocorrection,,0,0,`npersonal:main,main.toml,1,0,`next:sample:words,words.toml,0,1,sample`n"
		. "ext:sample:names,names.toml,0,1,sample`n", Text)
	AssertEqual("0", _JoinParts(Published), "the open settings window keeps its own list")
}
Test("scope files: the reset's catalogue is read anew (scope-files)", _SFI_Catalogue)

_SFI_GatePaths() {
	Ports := Map(MenuManifest_LoadHotstringGroups, (*) => { standard: ["Rolls", "Common"], ergopti: ["French"] },
		_MG_LoadSubCategories, (*) => Map("Rolls", "rolls", "Common", "common", "French", "french_rolls"),
		ManifestFindEntryByPath, (_This, Path) => Path == "category_enabled.common" ? Map() : 0,
		HotstringsLanguageCategories, (*) => [Map("categories", [Map("v2", "english_words"), Map("v2", "english_names")])])
	AssertEqual("category_enabled.rolls category_enabled.french_rolls category_enabled.english_words "
		. "category_enabled.english_names", _JoinParts(_SFI_WithPorts(Ports, () => _HotstringsScopeCategoryGatePaths())),
		"a category the manifest already declares is not listed twice")
}
Test("scope files: every gate without a declared row is listed (scope-files)", _SFI_GatePaths)

_SFI_SectionsAreReadExactly() {
	Seen := []
	Read(_This, Entry, ReadFn) {
		Seen.Push(Entry, ReadFn)
		return "the sections"
	}
	Entry := _SFI_Entry("personal:main", "main.toml", true)
	AssertEqual("the sections", _SFI_WithPorts(Map(_HCW_GetSections, Read), () => _HotstringsScopeSections(Entry)))
	AssertTrue(Seen[1] == Entry && Seen[2] == FSReadUtf8Exact, "the file is read again, not taken from the preview")
}
Test("scope files: a reset reads the sections from the file itself (scope-files)", _SFI_SectionsAreReadExactly)





; ===================================
; ===================================
; ======= 3/ Inherited delays =======
; ===================================
; ===================================

; The section's own declaration, its file, its category's file, then the base.
_SFI_InheritedDelay() {
	Config := { Delay: "", Sections: Map("caps", { Delay: 0 }, "names", { Delay: "" }) }
	Declared := Map(), Asked := []
	Declare(_This, Category, Section) {
		Asked.Push(Category . "." . Section)
		return Declared.Get(Section, "")
	}
	Ports := Map(HotstringsSectionDeclaredDelay, Declare, ParseTomlGroupConfig, (*) => Config,
		HotstringsBaseDelay, (*) => 0.75)
	_SFI_WithPorts(Ports, Body)
	Body() {
		AssertEqual(0, _HotstringsScopeInheritedDelay("autocorrection", "caps"), "the section's own file line")
		AssertEqual(0.75, _HotstringsScopeInheritedDelay("autocorrection", "names"), "the base delay at last")
		AssertEqual(0.75, _HotstringsScopeInheritedDelay("autocorrection", "other"))
		Config.Delay := 0
		AssertEqual(0, _HotstringsScopeInheritedDelay("autocorrection", "names"), "« no limit » in the file counts")
		AssertEqual(0, _HotstringsScopeInheritedDelay("autocorrection", "other"))
		Config.Delay := 1.5
		AssertEqual(1.5, _HotstringsScopeInheritedDelay("autocorrection", "other"))
		Declared["caps"] := 0.25, Asked := []
		AssertEqual(0.25, _HotstringsScopeInheritedDelay("AutoCorrection", "CAPS"), "the declaration comes first")
		AssertTrue(Asked[1] == "autocorrection.caps", "asked in lower case")
	}
}
Test("scope files: a section without an override waits its declared delay, its file's, then the base (scope-files)",
	_SFI_InheritedDelay)





; =================================
; =================================
; ======= 4/ Rewritten rows =======
; =================================
; =================================

; Builds a reset of Mode and returns the rows of the override file and the
; candidates of every file.
_SFI_Build(Options, Mode, &Rows, Image := 0) {
	Received := []
	Render(_This, Path, Given) {
		Received := Given
		return Image is Map ? Image : Map("status", "ok", "source_present", FSStrictExists(Path),
			"source_content", FSStrictExists(Path) ? FSReadUtf8Exact(Path) : "")
	}
	Owner := Mode == "" ? HotstringsScopeFiles(Options) : HotstringsScopeFiles(Options, Mode)
	Owner.Inventory()
	Candidates := _SFI_WithPorts(Map(TOML_BuildUpdatedContent, Render),
		() => _SFI_WithBaseDelay(0.2, () => Owner.Build()))
	Rows := Received
	return Candidates
}

; Two files of one extension share its override table: each row is written once.
; The recommended delay is stored as an offset of the base, in place of the
; deletion of that leaf.
_SFI_OverrideRows() {
	_SFI_InFolder(Body)
	Body(Folder) {
		FileAppend("[a]`n", Folder . "overrides.toml", "UTF-8-RAW")
		Entries := [_SFI_Entry("autocorrection"), _SFI_Entry("ext:sample:words", "", false, "sample"),
			_SFI_Entry("ext:sample:names", "", false, "sample")]
		Options := _SFI_Options(Folder, Entries, ["brands_consumer"])
		Seconds := ManifestValueFor("hotstrings.autocorrection.brands_consumer.time_activation_seconds", "recommended")
		AssertEqual(0.5, Seconds, "the shipped recommendation this test reads")
		Cleared := _SFI_Cleared("autocorrection") . _SFI_Cleared("autocorrection.brands_consumer")
			. _SFI_Cleared("ext.sample") . _SFI_Cleared("ext.sample.brands_consumer")
			. _SFI_Cleared("_global") . _SFI_Cleared("dynamichotstrings")
		for Mode in ["clear", ""] {
			_SFI_Build(Options, Mode, &Rows)
			AssertEqual(RTrim(Cleared, "`n"), _SFI_RowText(Rows), "a clear, the default, deletes every leaf once")
		}
		Candidates := _SFI_Build(Options, "recommended", &Rows)
		Offset := Rows[8]
		AssertTrue(Offset.HasOwnProp("Value") && Offset.Value is Float, "the advised delay is written as a number")
		AssertEqual("autocorrection.brands_consumer|delay_offset", Offset.Section . "|" . Offset.Key)
		AssertTrue(Abs(Offset.Value - 0.3) < 0.000001,
			"half a second stays half a second over a base of 0.2: " . Offset.Value)
		Rows[8] := { Section: Offset.Section, Key: Offset.Key, Delete: 1 }
		AssertEqual(RTrim(Cleared, "`n"), _SFI_RowText(Rows), "every other leaf is deleted as by a clear")
		AssertEqual(1, Candidates.Length)
		AssertEqual(Folder . "overrides.toml", Candidates[1].path)
		AssertEqual("[a]`n", Candidates[1].image["source_content"])
	}
}
Test("scope files: a reset deletes every override leaf and a restore keeps the advised delay (scope-files)",
	_SFI_OverrideRows)

; The user's own files have no advised delay, however many there are.
_SFI_OnlyShippedAdvice() {
	_SFI_InFolder(Body)
	Body(Folder) {
		Asked := []
		Advise(_This, Mode, Features, Groups, Inherited) {
			for Group in Groups
				Asked.Push(Group["id"])
			return []
		}
		Entries := [_SFI_Entry("personal", Folder . "a.toml", true), _SFI_Entry("autocorrection"), _SFI_Entry("personal", Folder . "b.toml", true),
			_SFI_Entry("ext:sample:words", "", false, "sample")]
		_SFI_WithPorts(Map(HotstringsScopeDelayRecommendations, Advise),
			() => _SFI_Build(_SFI_Options(Folder, Entries), "recommended", &Rows))
		AssertEqual("autocorrection", _JoinParts(Asked))
	}
}
Test("scope files: only the shipped categories have an advised delay (scope-files)", _SFI_OnlyShippedAdvice)

_SFI_PersonalImages() {
	Source := '[_meta]`ndelay = 2.5`ndescription = "Mine"`n[_meta.sections.words]`npriority = 3`nunknown = 1`n[[words]]`n"a" = "b"`n'
	_SFI_InFolder(Body)
	Body(Folder) {
		FileAppend(Source, Folder . "main.toml", "UTF-8-RAW")
		Entries := [_SFI_Entry("personal:main", Folder . "main.toml", true),
			_SFI_Entry("personal:twin", Folder . "main.toml", true), _SFI_Entry("personal:gone", Folder . "gone.toml", true)]
		Expected := Map("clear", '[_meta]`ndescription = "Mine"`n[_meta.sections.words]`nunknown = 1`n[[words]]`n"a" = "b"`n',
			"recommended", Source)
		for Mode, Content in Expected {
			Images := Map()
			for Candidate in _SFI_Build(_SFI_Options(Folder, Entries), Mode, &Rows)
				Images[Candidate.path] := Candidate.image
			AssertEqual(3, Images.Count, "the overrides and each personal file")
			Main := Images[Folder . "main.toml"], Gone := Images[Folder . "gone.toml"]
			AssertEqual(Content, Main["content"], Mode . ": the user's tuning goes only on a clear, their text never")
			AssertEqual(Source, Main["source_content"], Mode . ": the bytes the rewrite expects to find")
			AssertEqual("ok rendered 1", Main["status"] . " " . Main["kind"] . " " . Main["source_present"])
			AssertEqual("ok rendered 0", Gone["status"] . " " . Gone["kind"] . " " . Gone["source_present"])
			AssertEqual("", Gone["source_content"])
			AssertEqual("", Gone["content"], "a missing personal file stays empty")
		}
	}
}
Test("scope files: a clear drops a personal file's tuning, a restore leaves it (scope-files)", _SFI_PersonalImages)

_SFI_BuildRefusals() {
	_SFI_InFolder(Body)
	Body(Folder) {
		Changed := "The admitted hotstring override source changed during planning."
		Path := Folder . "overrides.toml", Options := _SFI_Options(Folder, [_SFI_Entry("autocorrection")])
		Attempt(Status, Present, Content, Mode := "clear") => _SFI_Refusal(() => _SFI_Build(Options, Mode, &Rows,
			Map("status", Status, "source_present", Present, "source_content", Content)))
		AssertEqual("", Attempt("ok", 0, ""), "no override file yet")
		AssertEqual(Changed, Attempt("ok", 1, ""), "a file created meanwhile")
		FileAppend("[a]`n", Path, "UTF-8-RAW")
		AssertEqual("", Attempt("ok", 1, "[a]`n"))
		AssertEqual(Changed, Attempt("ok", 1, "[A]`n"), "one letter changed")
		AssertEqual(Changed, Attempt("ok", 0, "[a]`n"))
		AssertEqual("", Attempt("error", 1, "[A]`n"), "a refused rewrite keeps its own reason")
		Calls := 0
		Options["sections"] := (*) => ++Calls > 1 ? [{ Name: "brands_consumer" }] : []
		AssertEqual("A recommended hotstring delay has no owned reset row.",
			Attempt("ok", 1, "[a]`n", "recommended"), "a section that appears between two reads")
		Raw := FileOpen(Path, "w"), Raw.RawWrite(Buffer(3, 0xFF)), Raw.Close()
		AssertEqual("The admitted hotstring override source is unreadable.", Attempt("ok", 1, ""))
	}
}
Test("scope files: a file changed while it is planned refuses the reset (scope-files)", _SFI_BuildRefusals)





; =============================
; =============================
; ======= 5/ Delimiters =======
; =============================
; =============================

; Only the shipped delimiters go back to their catalogue values: the user's own,
; an unknown key and another spelling stay.
_SFI_DelimiterRows() {
	global HSE_Terminators
	Saved := HSE_Terminators
	HSE_Terminators := { all: (*) => [Map("key", "space"), Map("type", "separator", "key", "line"),
		Map("type", "separator"), Map("chars", ["x"]), Map("type", "char", "key", "comma"), Map("key", "enter")] }
	try _SFI_InFolder(Body)
	finally HSE_Terminators := Saved
	Body(Folder) {
		Path := Folder . "config.toml"
		Read(Source) {
			if FileExist(Path)
				FileDelete(Path)
			FileAppend(Source, Path, "UTF-8-RAW")
			return _SFI_RowText(_HotstringsScopeDelimiterRows(Path))
		}
		AssertEqual(0, _HotstringsScopeDelimiterRows(Path).Length, "no configuration, nothing to delete")
		AssertEqual("", Read('[layout]`na = true`n'))
		AssertEqual("", Read('hotstrings = 5`n'))
		AssertEqual("hotstrings.terminator_states|comma=-`nhotstrings.terminator_states|space=-`n"
			. "hotstrings.terminator_consume|enter=-", Read('[hotstrings.terminator_states]`nspace = false`ncomma = true`n'
			. 'Space = true`nline = true`nmine = false`n[hotstrings.terminator_consume]`nother = true`nenter = false`n'))
		AssertEqual("hotstrings.terminator_consume|space=-",
			Read('[hotstrings]`nterminator_states = 5`n[hotstrings.terminator_consume]`nspace = true`n'))
		Raw := FileOpen(Path, "w"), Raw.RawWrite(Buffer(3, 0xFF)), Raw.Close()
		AssertEqual("The admitted configuration source is unreadable.",
			_SFI_Refusal(() => _HotstringsScopeDelimiterRows(Path)))
	}
}
Test("scope files: a reset returns the shipped delimiters and keeps the user's own (scope-files)", _SFI_DelimiterRows)
