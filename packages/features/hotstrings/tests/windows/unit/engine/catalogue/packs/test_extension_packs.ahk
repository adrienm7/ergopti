; tests/unit/hotstrings/engine/catalogue/packs/test_extension_packs.ahk

; ==============================================================================
; MODULE: Extension Pack Discovery and Switches
; DESCRIPTION:
; What the driver finds in the extension folders, which files supply a built-in
; category, which sections load and how many hotstrings they hold, and what one
; switch writes. A damaged or ambiguous pack is refused with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; What an action answers, or « Type: message » when it refuses.
_EXP_Answer(Action) {
	try return Action.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
}

; Runs Body with some functions answered by ports, then gives them back.
_EXP_WithPorts(Ports, Body) {
	Installed := []
	try {
		for Owner, Port in Ports {
			TestTimersHold(Owner, true)
			Installed.Push(Owner)
			Owner.DefineProp("Call", { Call: Port })
		}
		return Body.Call()
	} finally {
		for Owner in Installed {
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
			TestTimersHold(Owner, false)
		}
	}
}

; A scenario that stands for SetTimer hears its own body alone.
_EXP_OtherTimersWait() {
	Heard := [], Other := {Turns: 0}
	Tick := (*) => (Other.Turns += 1, SetTimer(Tick, -1))
	SetTimer(Tick, -1)
	try {
		_EXP_WithPorts(Map(SetTimer, (_This, Fn, Period) => Heard.Push(Period)), () => Sleep(10))
		AssertEqual(0, Heard.Length, "another timer spoke to the scenario")
		TestTimerTurn()
		AssertTrue(Other.Turns > 0, "it runs again once the scenario is over")
	} finally SetTimer(Tick, 0)
}
Test("extension packs: a scenario of its own timers holds back the others", _EXP_OtherTimersWait)

; Runs Body in a new folder holding Files: relative path → text.
_EXP_WithFiles(Files, Body) {
	Folder := _LCT_TempDir()
	try {
		for Path, Text in Files {
			SplitPath Folder . Path, , &Parent
			DirCreate(Parent)
			FileAppend(Text, Folder . Path, "UTF-8-RAW")
		}
		return Body.Call(Folder)
	} finally DirDelete(Folder, true)
}

; One discovered pack: Files as [stem, section, count, …].
_EXP_Pack(Id, Files*) {
	Pack := { id: Id, name: StrUpper(Id), toml_files: [] }
	for File in Files {
		Sections := []
		loop (File.Length - 1) // 2
			Sections.Push(Map("name", File[A_Index * 2], "count", File[A_Index * 2 + 1]))
		Pack.toml_files.Push({ category: "ext:" . Id . ":" . File[1], path: Id . "\" . File[1], sections: Sections })
	}
	return Pack
}

; The same pack with files that supply built-in categories: [path, category, sections].
_EXP_Bound(Pack, Files*) {
	Pack.bound_files := []
	for File in Files {
		Binding := Map("category", File[2])
		if File.Length > 2
			Binding["sections"] := File[3]
		Pack.bound_files.Push({ category: "ext:" . Pack.id . ":bound", path: File[1], binding: Binding })
	}
	return Pack
}





; ============================
; ============================
; ======= 2/ Discovery =======
; ============================
; ============================

_EXP_ScanText(Packs) {
	Text := ""
	for Pack in Packs {
		Text .= Pack.id . " « " . Pack.name . " »`n"
		for Kind in ["toml_files", "bound_files"]
			for File in Pack.%Kind% {
				Text .= Kind . " " . File.category . " " . File.stem . " " . File.count
				for Section in File.sections
					Text .= " | " . Section["name"] . ", " . Section["description"] . ", " . Section["count"]
				Text .= File.HasOwnProp("binding") ? " -> " . File.binding["category"] . "`n" : "`n"
			}
	}
	return Text
}

_EXP_Scan() {
	Words := '[_meta]`ndelay = 1`n[_meta.sections.near]`ndescription = "Near words"`n[[near]]`n"a" = "b"`n"c" = "d"`n[[far]]`n"e" = "f"`n'
	Binding := '[extension.hotstring_bindings.rolls]`ncategory = "rolls"`nfeature_section = "hotstrings.rolls"`nsource = "common"`n'
	Files := Map("one\alpha\manifest.toml", '[extension]`nname = "Old"`n', "one\alpha\hotstrings\gone.toml", Words,
		"one\bare\hotstrings\words.TOML", Words, "one\bare\hotstrings\notes.txt", Words,
		"two\alpha\manifest.toml", '[extension]`nname = "Alpha"`n' . Binding, "two\alpha\hotstrings\words.toml", Words,
		"two\alpha\hotstrings\rolls.toml", '[[hc]]`n"x" = "y"`n', "alone\zeta\manifest.toml", "[other]`nname = 1`n",
		"alone\hidden\manifest.toml", '[extension]`nname = 5`n')
	_EXP_WithFiles(Files, Body)
	Body(Folder) {
		Sections := " 3 | far, far, 1 | near, Near words, 2"
		Packs := HotstringExtensions_Scan([Folder . "one", Folder . "missing", Folder . "two", { pack: Folder . "alone\zeta\" }])
		AssertEqual("alpha « Alpha »`ntoml_files ext:alpha:words words" . Sections
			. "`nbound_files ext:alpha:rolls rolls 1 | hc, hc, 1 -> rolls`nbare « bare »`ntoml_files ext:bare:words words"
			. Sections . "`nzeta « zeta »`n", _EXP_ScanText(Packs), "a later folder replaces the pack of an earlier one")
		AssertEqual(Folder . "two\alpha", Packs[1].dir)
		AssertEqual(Folder . "two\alpha\hotstrings\words.toml", Packs[1].toml_files[1].path)
		AssertEqual(Folder . "alone\zeta", Packs[3].dir, "a pack named by itself needs no scan of its neighbors")
		AssertEqual("TypeError: Extension name must be a string.",
			_EXP_Answer(() => HotstringExtensions_Scan([{ pack: Folder . "alone\hidden" }])))
	}
	for Root in [{}, { pack: "" }, { pack: 1 }]
		AssertEqual("ValueError: Invalid extension pack root.", _EXP_Answer(HotstringExtensions_Scan.Bind([Root])))
}
Test("extension packs: the folders give their packs, files and sections (extension-packs)", _EXP_Scan)

; The class of what Work raises, "" when it raises nothing.
_EXP_ErrorType(Work) {
	try Work.Call()
	catch as Err
		return Type(Err)
	return ""
}

_EXP_DamagedPacks() {
	Binding := '[extension.hotstring_bindings.gone]`ncategory = "rolls"`nfeature_section = "hotstrings.rolls"`nsource = "common"`n'
	Files := Map("a\alpha\manifest.toml", "", "a\alpha\hotstrings\words.toml", '[[near]]`n"a" = "b"`n', "b\beta\manifest.toml", Binding,
		"c\gamma\manifest.toml", "extension = 5`n", "d\delta\manifest.toml", Binding . Binding)
	_EXP_WithFiles(Files, Body)
	Body(Folder) {
		Unreadable(Name) => _EXP_Answer(() => _EXP_WithPorts(Map(TOML_UnreadableFile,
			(_This, Path) => InStr(Path, Name) > 0), () => HotstringExtensions_Scan([Folder . "a"])))
		AssertEqual("Error: Extension manifest read did not commit.", Unreadable("manifest.toml"))
		AssertEqual("Error: Extension hotstring read did not commit.", Unreadable("words.toml"))
		AssertEqual("TypeError: Extension metadata must be a table.", _EXP_Answer(() => HotstringExtensions_Scan([Folder . "c"])))
		AssertEqual("ValueError", _EXP_ErrorType(() => HotstringExtensions_Scan([Folder . "d"])),
			"a manifest that cannot be decoded refuses its pack, as on macOS and Linux")
		AssertEqual("Error: Bound extension hotstring file is missing.",
			_EXP_Answer(() => HotstringExtensions_Scan([Folder . "b"])))
		Counts := Map("_meta", 4, "_meta.sections", 5, "_metal", 2, "near", 1)
		Packs := _EXP_WithPorts(Map(_TomlWarmFileCounts, (*) => Counts), () => HotstringExtensions_Scan([Folder . "a"]))
		AssertEqual("alpha « alpha »`ntoml_files ext:alpha:words words 3 | _metal, _metal, 2 | near, near, 1`n",
			_EXP_ScanText(Packs), "a file's settings are not hotstrings")
	}
}
Test("extension packs: an unreadable or incomplete pack is refused (extension-packs)", _EXP_DamagedPacks)

_EXP_Roots() {
	Logged := []
	Roots(Shipped, Installed) => _JoinParts(_EXP_WithPorts(Map(
		LayoutRegistry_LocalDir, (_This, Dir) => "local of " . Dir, LayoutExtension_Roots, Installed,
		LayoutRegistry_BundledDir, (*) => "registry\", HotstringExtensions_ShippedRoot, (_This, Dir) => Shipped == "" ? "" : Dir == "registry\" ? Shipped : "",
		LoggerError, (_This, Tag, Text, Values*) => Logged.Push(Format(Text, Values*))),
		() => _EXP_RootNames(HotstringExtensions_Roots("config\/", "bundled"))))
	Two := (_This, Dir) => [Dir . "1", Dir . "2"]
	AssertEqual("bundled local of config\/1 local of config\/2 pack:shipped config\extensions", Roots({ pack: "shipped" }, Two),
		"the user's own packs come last, so they win")
	AssertEqual("bundled local of config\/1 local of config\/2 config\extensions", Roots("", Two))
	AssertEqual(0, Logged.Length)
	AssertEqual("bundled config\extensions", Roots("", (*) => _EXP_Throw("record cut short")),
		"a damaged record of installed layouts never stops the others")
	AssertEqual(1, Logged.Length)
	AssertContains(Logged[1], "record cut short")
}
_EXP_RootNames(Roots) {
	Names := []
	for Root in Roots
		Names.Push(IsObject(Root) ? "pack:" . Root.pack : Root)
	return Names
}
_EXP_Throw(Message) {
	throw Error(Message)
}
Test("extension packs: folders are read bundled, installed, shipped, then the user's (extension-packs)", _EXP_Roots)

_EXP_ShippedRoot() {
	Family := LayoutRegistry_Settings()["ergopti_family"]
	Warned := []
	_EXP_WithPorts(Map(LoggerWarn, (_This, Tag, Text, Values*) => Warned.Push(Format(Text, Values*))),
		() => _EXP_WithFiles(Map("with\" . Family . "\manifest.toml", "", "without\" . Family . "\other.toml", ""), Body))
	Body(Folder) {
		AssertEqual(Folder . "with\" . Family, HotstringExtensions_ShippedRoot(Folder . "with\").pack)
		AssertEqual(0, Warned.Length)
		AssertEqual("", HotstringExtensions_ShippedRoot(Folder . "without\"))
		AssertEqual(1, Warned.Length, "an incomplete installation is reported")
		AssertContains(Warned[1], Folder . "without\")
		for None in ["", 0, 5]
			AssertTrue(HotstringExtensions_ShippedRoot(None) == "", "no registry folder")
		AssertEqual(1, Warned.Length)
	}
}
Test("extension packs: the shipped extension is the built-in layout's own folder (extension-packs)", _EXP_ShippedRoot)





; ======================================
; ======================================
; ======= 3/ Built-in categories =======
; ======================================
; ======================================

_EXP_Binding(Changes*) {
	Binding := Map("category", "magic_key", "feature_section", "hotstrings.magic_key", "source", "common")
	if Changes.Length
		Binding.Set(Changes*)
	return Binding
}

_EXP_Bindings() {
	Sections := ["near", "far_2"]
	Read(Extension) => _EXP_Answer(() => HotstringExtensions_Bindings(Extension))
	Bound := Read(Map("hotstring_bindings", Map("a", _EXP_Binding(), "b-1_x", _EXP_Binding("category", "rolls"),
		"c", _EXP_Binding("sections", Sections)), "other", Map("d", 1)))
	AssertEqual("a b-1_x c", _JoinParts([Bound*]), "each file has its binding")
	AssertEqual("magic_key hotstrings.magic_key common 3", Bound["a"]["category"] . " " . Bound["a"]["feature_section"]
		. " " . Bound["a"]["source"] . " " . Bound["a"].Count)
	AssertEqual("rolls", Bound["b-1_x"]["category"])
	AssertEqual("near far_2", _JoinParts(Bound["c"]["sections"]))
	AssertTrue(Bound["c"]["sections"] != Sections, "the answer is its own copy")
	AssertEqual(0, Read(Map("name", "x")).Count)
	AssertEqual("ValueError: Invalid extension hotstring bindings.", Read(Map("hotstring_bindings", 5)))
	One(Stem, Binding) => Read(Map("hotstring_bindings", Map(Stem, Binding)))
	for Stem in ["A", "1a", "", "a.b", 5]
		AssertEqual("ValueError: Invalid extension hotstring binding.", One(Stem, _EXP_Binding()), "stem " . Stem)
	AssertEqual("ValueError: Invalid extension hotstring binding.", One("a", 5))
	AssertEqual("ValueError: Unknown extension hotstring binding field.", One("a", _EXP_Binding("enabled", true)))
	for Field, Values in Map("category", ["", "Rolls", "a-b", 5], "source", ["package", "", 5],
			"feature_section", ["llm.a", "hotstrings.", "hotstrings.A", "hotstrings.a.b", 5])
		for Value in Values
			AssertEqual("ValueError: Invalid historical extension hotstring binding.", One("a", _EXP_Binding(Field, Value)), Field . " " . Value)
	for Wrong in ["near", [], ["near", "near"], ["Near"], ["a-b"], [5]]
		AssertEqual("ValueError: Invalid extension section selection.", One("a", _EXP_Binding("sections", Wrong)), "sections " . A_Index)
}
Test("extension packs: a manifest binds a file to a built-in category (extension-packs)", _EXP_Bindings)

_EXP_SourcesAndRoutes() {
	One := _EXP_Bound(_EXP_Pack("one", ["words", "near", 1]), ["rolls.toml", "ro_lls"], ["magic.toml", "magic_key", ["Repeat"]])
	Two := _EXP_Bound(_EXP_Pack("two"), ["symbols.toml", "magic_key", ["symbols"]])
	Packs := [_EXP_Pack("bare", ["words", "near", 1]), One, Two]
	Source(Category, Section := "", From := Packs) => _EXP_Answer(() => HotstringExtensions_Source(From, Category, Section))
	for Row in [["ext:one:words", "", "one\words"], ["ext:bare:words", "near", "bare\words"], ["ext:none:words", "", ""],
		["ro_lls", "", "rolls.toml"], ["ro_lls", "any", "rolls.toml"], ["magic_key", "Repeat", "magic.toml"],
		["magic_key", "symbols", "symbols.toml"], ["magic_key", "", ""], ["magic_key", "other", ""], ["RO_LLS", "", ""],
		["ext:one:bound", "", "rolls.toml"]]
		AssertEqual(Row[3], Source(Row[1], Row[2]), Row[1] . "." . Row[2])
	Twins := [One, _EXP_Bound(_EXP_Pack("three"), ["again.toml", "magic_key", ["Repeat"]], ["whole.toml", "ro_lls"])]
	Shared := "ValueError: Two extensions bind the same historical hotstring source: "
	AssertEqual(Shared . "magic_key.Repeat", Source("magic_key", "Repeat", Twins))
	AssertEqual(Shared . "ro_lls", Source("ro_lls", "", Twins))
	for Wrong in [[Map(), "a", ""], [Packs, "", ""], [Packs, 5, ""], [Packs, "a", 5]]
		AssertEqual("ValueError: Extension source resolution needs packs, a category and a section name.",
			Source(Wrong[2], Wrong[3], Wrong[1]), "wrong request " . A_Index)
	Routes := HotstringExtensions_RouteBound(Packs)
	AssertEqual("magickey rolls", _JoinParts([Routes*]), "a category is found under its folded name")
	AssertEqual("rolls.toml one ONE 0 0", Routes["rolls"]["path"] . " " . Routes["rolls"]["extension"] . " " . Routes["rolls"]["name"]
		. " " . Routes["rolls"]["sections"].Count . " " . Routes["rolls"]["section_extensions"].Count)
	Magic := Routes["magickey"]
	AssertEqual("", Magic["path"] . Magic["extension"] . Magic["name"], "the category itself stays built in")
	AssertEqual("magic.toml one symbols.toml two", Magic["sections"]["repeat"] . " " . Magic["section_extensions"]["repeat"]
		. " " . Magic["sections"]["symbols"] . " " . Magic["section_extensions"]["symbols"])
	AssertEqual(1, InStr(_EXP_Answer(() => HotstringExtensions_RouteBound(Twins)), Shared))
}
Test("extension packs: a bound file supplies its category or sections alone (extension-packs)", _EXP_SourcesAndRoutes)

_EXP_SameRoutes() {
	Same(A, B) => _HotstringExtensions_SameRoutes(HotstringExtensions_RouteBound([A]), HotstringExtensions_RouteBound([B]))
	Make(Id := "one", Path := "a", Category := "rolls", Section := "near") =>
		_EXP_Bound(_EXP_Pack(Id), [Path, Category], ["s" . Path, "magic_key", [Section]])
	AssertEqual(1, Same(Make(), Make()))
	for Other in [Make("two"), Make("one", "b"), Make("one", "a", "sfbs"), Make("one", "a", "rolls", "far"),
		_EXP_Bound(_EXP_Pack("one"), ["a", "rolls"]), _EXP_Pack("one")]
		AssertEqual(0, Same(Make(), Other), "another file or owner needs a restart " . A_Index)
	; The same letters shared out otherwise are other files.
	Route(Path, Extension, Sections := Map()) => Map("path", Path, "extension", Extension, "sections", Sections)
	for Pair in [[Map("ab", Route("c", "")), Map("a", Route("bc", ""))], [Map("a", Route("bc", "d")), Map("a", Route("b", "cd"))],
		[Map("a", Route("p", "x", Map("yz", "q"))), Map("a", Route("p", "xy", Map("z", "q")))],
		[Map("a", Route("p", "x", Map("s", "tq"))), Map("a", Route("p", "x", Map("st", "q")))],
		[Map("a", Route("p", "e"), "b", Route("s=p", "")), Map("a", Route("p", "eb", Map("s", "p`t")))]]
		AssertEqual("1 0", _HotstringExtensions_SameRoutes(Pair[1], Pair[1]) . " " . _HotstringExtensions_SameRoutes(Pair[1], Pair[2]), "routes " . A_Index)
}
Test("extension packs: only the same bound files can follow without a restart (extension-packs)", _EXP_SameRoutes)
