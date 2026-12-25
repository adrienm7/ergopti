; tests/unit/core/text/toml/read_write_rules/test_hotstring_file_rules.ahk

; ==============================================================================
; MODULE: Hotstring File Reading Rules
; DESCRIPTION:
; What one entry line means, how a file's entries are counted and described, and
; which options each registered hotstring carries. A line that cannot be read is
; never typed, and a superseded read never replaces a newer one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TLEF_ActionFields() {
	Fields(Entry) {
		Result := HS_EntryActionFields(Entry, &Refusal)
		return _TLSB_Show(Result) . " " . Refusal
	}
	_TLSB_Rows(Fields, [["s:i:0 ", Map("output", "x")], ["s:{action=s:select_all|erase_trigger=i:1} ", Map("action", "select_all")], ["s:{action=s:select_all|erase_trigger=i:0} ", Map("action", "select_all", "erase_trigger", 0)],
		["s:{action=s:select_all|erase_trigger=i:1} ", Map("action", "select_all", "erase_trigger", 1)], ["s:{action=s:select_all|erase_trigger=i:0} ", Map("action", "select_all", "erase_trigger", TOML_Bool(0))],
		["s:i:0 bad_erase_trigger", Map("action", "select_all", "erase_trigger", 2)], ["s:i:0 bad_erase_trigger", Map("action", "select_all", "erase_trigger", "yes")], ["s:i:0 bad_erase_trigger", Map("erase_trigger", 5)],
		["s:i:0 workflow_without_action", Map("workflow", "w")], ["s:i:0 workflow_without_action", Map("action", "select_all", "workflow", "w")], ["s:i:0 bad_action", Map("action", 5)]])
	Line(Text) {
		Result := HS_EntryLineAction(Text, &Refusal)
		return _TLSB_Show(Result) . " " . Refusal
	}
	_TLSB_Rows(Line, [['s:i:0 ', 'x = { output = "a" }'], ['s:i:0 ', 'x = { output = "action" }'], ['s:{action=s:select_all|erase_trigger=i:0} ', 'x = { action = "select_all", erase_trigger = false } # c'],
		['s:i:0 ', 'x = { output = "action = b" }'], ['s:i:0 ', 'x = { output = "a", erase_trigger = true }'], ['s:i:0 no_output', 'x = { erase_trigger = true }'], ['s:i:0 workflow_without_action', 'x = { output = "a", workflow = "w" }'],
		["ValueError: A hotstring entry line has no assignment.", '# action = "x"'], ["ValueError: A hotstring entry is not an inline table.", 'x = "action = b"']])
}
Test("hotstring files: an entry's action is read from its table and checked", _TLEF_ActionFields)

_TLEF_LineFlags() {
	_TLSB_Rows(HS_EntryLineTemplate, [["i:0", 'x = { output = "a" }'], ["i:1", 'x = { output = "a", template = true }'], ["i:0", 'x = { output = "a", template = false }'], ["i:1", 'x = { TEMPLATE = true }'], ["i:1", 'x = { template = "yes" }'],
		["i:1", 'x = { output = "a", alternatives = ["b"] }'], ["i:1", 'x = { Pick = "first" }'], ["i:0", 'x = { output = "pick = 1" }'], ["i:1", 'x = "template = 1"'], ["i:1", "# template = 1"], ["i:1", "x = { template = true"], ["i:0", "template"]])
	_TLSB_Rows(HS_EntryLineDisabled, [["i:0", 'x = { output = "a" }'], ["i:1", 'x = { output = "a", enabled = false }'], ["i:0", 'x = { output = "a", enabled = true }'], ["i:1", "x = { ENABLED = false }"], ["i:1", "x = { enabled = 1 }"], ["i:1", 'x = { enabled = "true" }'],
		["i:0", 'x = { output = "enabled = false" }'], ["i:1", 'x = "enabled = 1"'], ["i:1", "# enabled = 1"], ["i:1", "x = { enabled = true"], ["i:0", "enabled"]])
	_TLSB_Rows(HS_EntryLineConflicts, [["s:", 'x = { output = "a" }'], ["s:de,en", 'x = { output = "a", conflicts = ["de", "en"] }'], ["s:", 'x = { output = "conflicts" }'], ["s:", 'x = "conflicts"'], ["s:", "# conflicts = 1"], ["s:", "x = { conflicts = [] }"]])
	Answer := ""
	Read() {
		Answer := HS_EntryLineConflicts('x = { conflicts = ["de", "zz", "yy"] }')
	}
	Lines := _TFRB_Logged("TomlLoader", Read)
	AssertEqual("de", Answer)
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "ignores unknown conflicts languages: zz, yy.")
}
Test("hotstring files: a flag is read from the table, and an unreadable line is never typed", _TLEF_LineFlags)

_TLEF_TemplateAdmission() {
	Admit(Line) {
		Result := HS_EntryLineAdmitTemplate(Line, &Refusal)
		return Result is Map ? "ok" : Refusal["reason"]
	}
	_TLSB_Rows(Admit, [["s:ok", 'x = { output = "{date}", template = true }'], ["s:ok", 'x = { OUTPUT = "a", Template = true }'], ["s:template_not_boolean", 'x = { output = "a", template = 1 }'], ["s:template_with_action", 'x = { output = "a", template = true, action = "select_all" }'],
		["s:template_with_action", 'x = { output = "a", template = true, workflow = "w" }'], ["s:template_not_boolean", "x = { output = 5, template = true }"], ["s:template_not_boolean", "x = { template = true"], ["s:template_not_boolean", "template"], ["s:template_not_boolean", 'x = "template = true"'],
		["s:alternatives_without_template", 'x = { output = "a", alternatives = ["b"] }'], ["s:alternatives_without_template", 'x = { output = "a", template = false, alternatives = ["b"] }'], ["s:ok", 'x = { output = "a", template = true, alternatives = ["b"], pick = "choose" }']])
	Apply(Line) {
		Options := Map(), Accepted := ""
		Run() {
			Accepted := HS_EntryApplyAction(Line, Options, "words")
		}
		Lines := _TFRB_Logged("TomlLoader", Run)
		if Options.Has("Template")
			Options["Template"] := "compiled"
		return Accepted . " " . _TLSB_Show(Options) . " " . (Lines.Length ? SubStr(Lines[1], 1) : "")
	}
	_TLSB_Rows(Apply, [["s:1 {} ", 'x = { output = "a" }'], ["s:1 {FinalResult=i:1|OnlyText=i:1|Template=s:compiled} ", 'x = { output = "{date}", template = true }'],
		["s:1 {Action={action=s:select_all|erase_trigger=i:1}|FinalResult=i:1} ", 'x = { action = "select_all" }'],
		["s:0 {} Section [words]: a template entry is skipped (template_not_boolean at 0, -); it is never typed with its braces.", 'x = { output = "a", template = 1 }'],
		["s:0 {} Section [words]: an entry is skipped, its action fields are refused (no_output).", "x = { erase_trigger = true }"],
		["s:0 {} Section [words]: an entry is skipped, its action fields are refused (A hotstring entry line has no assignment.).", '# action = "x"']])
}
Test("hotstring files: a template or an action sets its options or skips the entry", _TLEF_TemplateAdmission)

_TLEF_Priorities() {
	_TLSB_Rows(_ParseEntryPriority, [["i:30", 'x = { output = "a" }', 30], ["i:5", 'x = { output = "a", priority = 5 }', 30], ["i:5", 'x = { PRIORITY = 5 } # c', 30], ["i:0", "x = { priority = 0 }", 30], ["i:100", "x = { priority = 100 }", 30], ["i:30", "x = { priority = 101 }", 30],
		["i:30", 'x = { priority = "5" }', 30], ["i:30", "x = { priority = -5 }", 30], ["i:30", "x = { priority = 5.0 }", 30], ["i:30", 'x = { output = "priority = 5" }', 30], ["i:30", "# priority = 5", 30], ["i:30", "x = { priority = { a = 1 } }", 30], ["s:", 'x = { output = "a" }', ""]])
}
Test("hotstring files: an entry's own priority wins inside its domain", _TLEF_Priorities)

_TLEF_Counts() {
	_TLSB_Rows(TomlCountSectionEntries, [["{}", ""], ["{a=i:2|b=i:0}", '[[A]] # c`r`n"x" = { output = "a" }`r`ny = "b" # c`r`n[b]`n'], ["{a=i:1}", 'z = "root"`n[a]`n# x = "a"`n`nx = "a"`nx = 5`nx =`n'], ["{a=i:2|b=i:1}", '[a]`nx = "a"`n[b]`nx = "a"`n[ a ]`ny = "a"'],
		["{_meta=i:0|_meta.sections.a=i:0|_metab=i:1|a=i:0}", '[_meta]`ndescription = "x"`n[_meta.sections.a]`ncolor = "x"`n[a]`n[_metab]`nx = "a"'], ["{a=i:1}", '[a]`n  x = { output = "a", is_word = true }  ']])
	AssertEqual("{toml.section_count_scan=i:1}", _TLSB_Show(_TFRB_Counted(() => TomlCountSectionEntries("[a]"))))
}
Test("hotstring files: only the lines that register are counted, by section", _TLEF_Counts)

_TLEF_CategoryCounts(Folder) {
	global _HotstringBoundSources, ScriptInformation, _TomlFileSectionCounts
	Path := Folder . "\a.toml", Bound := Folder . "\bound.toml", Personal := Folder . "\personal.toml", Broken := Folder . "\folder"
	FileAppend('[one]`nx = "a"`ny = "b"`n[two]`nz = "c"', Path, "UTF-8-RAW")
	FileAppend('[linked]`nx = "a"`ny = "b"`nz = "c"`n[other]`nx = "a"', Bound, "UTF-8-RAW")
	FileAppend('[mine]`nx = "a"', Personal, "UTF-8-RAW")
	DirCreate(Broken)
	ScriptInformation["PersonalTomlPath"] := Personal
	_HotstringBoundSources := Map("countrules", Map("path", "", "sections", Map("linked", Bound)))
	_TLSB_Rows(CountTomlSection, [["i:2", "any", "ONE", Path], ["i:1", "any", "two", Path], ["i:0", "any", "zz", Path], ["i:0", "any", "one", Folder . "\none.toml"], ["i:3", "count_rules", "Linked"], ["i:0", "count_rules", "other"], ["i:1", "Personal", "mine"]])
	_TLSB_Rows(CountTomlHotstrings, [["i:3", "any", Path], ["i:0", "any", Folder . "\none.toml"], ["i:3", "count_rules"], ["i:1", "Personal"], ["i:0", "zz_not_shipped"]])
	AssertTrue(_TomlFileSectionCounts.Has(Path) && _TomlFileSectionCounts.Has(Folder . "\none.toml"), "read and absent files are counted once")
	Counts := _TomlFileSectionCounts[Path]
	AssertTrue(_TomlWarmFileCounts(Path) == Counts)
	AssertEqual(0, CountTomlSection("any", "one", Broken))
	AssertFalse(_TomlFileSectionCounts.Has(Broken), "a count from a failed read is not kept")
	AssertFalse(_TomlLoaderCacheReads().Has(_TOML_WriteRefusalKey(Path)), "a finished count keeps no admission")
}
Test("hotstring files: a category is counted in the files that register it", () => _TLEF_Isolated(_TLEF_CategoryCounts))

_TLEF_FileReads(Folder) {
	global _TomlFileCache, _TomlUnreadableFiles
	Path := Folder . "\a.toml", Broken := Folder . "\folder"
	FileAppend("one", Path, "UTF-8-RAW")
	DirCreate(Broken)
	Added := _TFRB_Counted(() => AssertEqual("one", ReadTomlFile(Path)))
	AssertEqual("{toml.file_read=i:1}", _TLSB_Show(Added))
	FileDelete(Path), FileAppend("two", Path, "UTF-8-RAW")
	Added := _TFRB_Counted(() => AssertEqual("one", ReadTomlFile(Path), "a file is read once"))
	AssertEqual("{toml.file_cache_hit=i:1}", _TLSB_Show(Added))
	AssertEqual("", ReadTomlFile(Folder . "\none.toml"))
	AssertFalse(_TomlFileCache.Has(Folder . "\none.toml") || TOML_UnreadableFile(Folder . "\none.toml"), "an absent file is neither kept nor flagged")
	Lines := _TFRB_Logged("TomlLoader", () => AssertEqual("", ReadTomlFile(Broken)))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "Cannot read '" . Broken . "'")
	AssertTrue(TOML_UnreadableFile(Broken) && !_TomlFileCache.Has(Broken))
	; A lent admission learns whether the text can be trusted.
	Owner := _TomlLoaderBeginCacheRead(Path)
	AssertFalse(Owner.readable)
	AssertEqual("one", ReadTomlFile(Path, Owner))
	AssertTrue(Owner.readable, "a cached text is readable")
	_TomlFileCache.Delete(Path)
	_TomlUnreadableFiles[Path] := true
	Owner := _TomlLoaderBeginCacheRead(Path)
	AssertEqual("two", ReadTomlFile(Path, Owner))
	AssertTrue(Owner.readable && !TOML_UnreadableFile(Path), "a read text clears the mark")
	AssertTrue(_TomlLoaderCacheReadCurrent(Owner), "the lender ends its own admission")
	_TomlLoaderInvalidateCacheRead(Path)
	Owner.readable := false
	AssertEqual("", ReadTomlFile(Path, Owner), "a revoked admission reads nothing")
	AssertFalse(Owner.readable)
	Owner := _TomlLoaderBeginCacheRead(Broken)
	ReadTomlFile(Broken, Owner)
	AssertFalse(Owner.readable)
	_TomlLoaderEndCacheRead(Owner)
}
Test("hotstring files: a text is read once and a failure is never kept", () => _TLEF_Isolated(_TLEF_FileReads))

_TLEF_ReadAdmissions(Folder) {
	global _TomlFileCache, _TomlFileSectionCounts, HotstringGroupConfig
	Path := Folder . "\A.toml", Alias := StrReplace(StrLower(Path), "\", "/")
	First := _TomlLoaderBeginCacheRead(Path)
	AssertTrue(_TomlLoaderCacheReadCurrent(First))
	Second := _TomlLoaderBeginCacheRead(Alias)
	AssertFalse(_TomlLoaderCacheReadCurrent(First), "a second read of the file revokes the first")
	_TomlLoaderEndCacheRead(First)
	AssertTrue(_TomlLoaderCacheReadCurrent(Second), "ending a revoked read leaves the current one")
	_TomlLoaderPublishCounts(First, Path, Map("a", 1), _TomlFileSectionCounts)
	_TomlLoaderPublishGroup(First, "k", 1, HotstringGroupConfig)
	_TomlLoaderPublishCounts(Second, Path, Map("a", 1), Map())
	_TomlLoaderPublishGroup(Second, "k", 1, Map())
	AssertEqual("0 0", _TomlFileSectionCounts.Count . " " . HotstringGroupConfig.Count, "a revoked read or a replaced cache publishes nothing")
	_TomlLoaderPublishCounts(Second, Path, Map("a", 1), _TomlFileSectionCounts)
	_TomlLoaderPublishGroup(Second, "k", 1, HotstringGroupConfig)
	AssertEqual("1 1", _TomlFileSectionCounts[Path]["a"] . " " . HotstringGroupConfig["k"])
	Kept := _TomlFileCache
	_TomlFileCache := Map()
	AssertFalse(_TomlLoaderCacheReadCurrent(Second), "an admission belongs to the cache it saw")
	_TomlFileCache := Kept
	_TomlLoaderInvalidateCacheRead(Alias)
	AssertFalse(_TomlLoaderCacheReadCurrent(Second))
	Third := _TomlLoaderBeginCacheRead(Path)
	_TomlLoaderEndCacheRead(Third)
	AssertFalse(_TomlLoaderCacheReadCurrent(Third))
}
Test("hotstring files: only the current read of a file publishes", () => _TLEF_Isolated(_TLEF_ReadAdmissions))

_TLEF_ShowGroup(Config) {
	Fields(Owner) {
		Shown := ""
		for Name in ["Delay", "Color", "ShowTooltip", "Priority", "Description", "Glyph", "GlyphNameKey"]
			if Owner.HasOwnProp(Name) && !(Owner.%Name% is String && Owner.%Name% == "")
				Shown .= " " . Name . "=" . _TLSB_Show(Owner.%Name%)
		return Shown
	}
	Text := "meta:" . Fields(Config)
	for Name, Section in Config.Sections
		Text .= " | " . Name . ":" . Fields(Section)
	return Text
}

_TLEF_GroupMetadata(Folder) {
	global HotstringGroupConfig, ScriptInformation
	static Sequence := 0
	Parse(Text) {
		Sequence += 1
		Path := Folder . "\g" . Sequence . ".toml"
		FileAppend(Text, Path, "UTF-8-RAW")
		return _TLEF_ShowGroup(ParseTomlGroupConfig("rules", Path))
	}
	_TLSB_Rows(Parse, [["s:meta:", ""], ["s:meta:", 'delay = 1`n[other]`ndelay = 1`n'],
		['s:meta: Delay=f:0.5 Color=s:#a"b ShowTooltip=i:1 Priority=i:7 Glyph=s:★ GlyphNameKey=s:k', '[_meta] # c`r`n# delay = 9`r`n`r`ndelay = 0.5 # c`r`ncolor = "#a\"b"`r`nshow_tooltip = true`r`npriority = 7`r`nglyph = "★"`r`nglyph_name_key = "k"`r`n'],
		["s:meta: Delay=i:2 ShowTooltip=i:0 Glyph=bool:1", "[_meta]`ndelay = 2`nshow_tooltip = false`nglyph = true"], ["s:meta:", '[_meta]`ndelay = -1`ncolor = 5`nshow_tooltip = yes`npriority = x`n'], ["s:meta:", "[_meta]`ndelay = 4294968`npriority = 101`n"],
		['s:meta: | a-b: Delay=f:1.5 Color=s:c ShowTooltip=i:0 Priority=i:3 Description=s:d"e', '[_meta.sections.A-b]`ndelay = 1.5`ncolor = "c"`nshow_tooltip = false`npriority = 3`ndescription = "d\"e"`nglyph = "x"'],
		["s:meta: | a: Delay=i:4294967 ShowTooltip=i:1", "[_meta.sections.a]`ndelay = 4294967`npriority = 101`nshow_tooltip = true"], ["s:meta: | a:", "[_meta.sections.a]`ndelay = 4294968"],
		["s:meta: | a: Delay=i:2 | b: Delay=f:0.5 | c:", "[_meta.section_delays]`nA = 2`nb = 0.5`nc = 4294968`nd = x"], ["s:meta: | a: Delay=i:2 Priority=i:1", "[_meta.section_delays]`na = 2`n[_meta.sections.a]`npriority = 1"],
		["s:meta: Priority=i:1 | a: Delay=i:2", "[_meta.sections.a]`ndelay = 2`n[_meta]`npriority = 1"], ["s:meta: Delay=i:1", "[_meta]`ndelay = 1`n[plain]`ndelay = 5`n[[words]]`n[_meta]`ndelay = 9"], ["s:meta: | a: Delay=i:1", "[_meta.sections.a]`ndelay = 1`n[plain]`ndelay = 5"]])
	Path := Folder . "\kept.toml", Broken := Folder . "\folder", Missing := Folder . "\none.toml"
	FileAppend("[_meta]`ndelay = 1", Path, "UTF-8-RAW")
	DirCreate(Broken)
	Config := ParseTomlGroupConfig("rules", Path)
	Added := _TFRB_Counted(() => AssertTrue(ParseTomlGroupConfig("other", Path) == Config, "a file is described once"))
	AssertEqual("{toml.group_config_hit=i:1}", _TLSB_Show(Added))
	AssertEqual("meta:", _TLEF_ShowGroup(ParseTomlGroupConfig("rules", Missing)))
	AssertEqual("meta:", _TLEF_ShowGroup(ParseTomlGroupConfig("rules", Broken)))
	AssertTrue(HotstringGroupConfig.Has(Missing) && !HotstringGroupConfig.Has(Broken), "a failed read is described again later")
	ScriptInformation["PersonalTomlPath"] := Path
	AssertEqual("meta: Delay=i:1", _TLEF_ShowGroup(ParseTomlGroupConfig("PERSONAL")))
	AssertTrue(HotstringGroupConfig.Has("personal"), "a category is kept under its lowercase name")
}
Test("hotstring files: metadata describes the file and its sections", () => _TLEF_Isolated(_TLEF_GroupMetadata))

_TLEF_Invalidation(Folder) {
	global _TomlFileCache, _TomlCountCache, _TomlFileSectionCounts, HotstringGroupConfig, ScriptInformation, _HotstringExtensionPaths, _HSResolveGen
	Path := Folder . "\a.toml", Other := Folder . "\b.toml"
	ScriptInformation["PersonalTomlPath"] := Path
	_HotstringExtensionPaths := Map("ext", Other)
	_TLSB_Rows(_ParseTomlGroupConfig_ResolveFile, [["s:" . Other, "any", Other], ["s:" . Other, "EXT"], ["s:" . Path, "Personal"], ["s:" . Other, "personal", Other], ["s:" . HotstringsBundledTomlPath("zz_rules"), "ZZ_rules"]])
	for Cache in [_TomlFileCache, _TomlFileSectionCounts, HotstringGroupConfig]
		Cache[Path] := 1, Cache[Other] := 1
	HotstringGroupConfig["personal"] := 1, HotstringGroupConfig["ext"] := 1
	_TomlCountCache[Path . "|one"] := 1, _TomlCountCache[Other . "|one"] := 1
	Owner := _TomlLoaderBeginCacheRead(Path), Before := _HSResolveGen
	_ParseTomlGroupConfig_InvalidatePath(Path)
	AssertFalse(_TomlLoaderCacheReadCurrent(Owner), "a read in progress is revoked")
	AssertTrue(_HSResolveGen > Before, "the resolved delays are computed again")
	AssertTrue(_TomlFileCache.Has(Other) && !_TomlFileCache.Has(Path), "only the edited text is read again")
	AssertEqual("{" . Other . "=i:1}", _TLSB_Show(_TomlFileSectionCounts))
	AssertEqual("{" . Other . "=i:1|ext=i:1}", _TLSB_Show(HotstringGroupConfig), "every name of the file is forgotten")
	AssertEqual("{" . Other . "|one=i:1}", _TLSB_Show(_TomlCountCache))
	_ParseTomlGroupConfig_InvalidatePath(Folder . "\never-read.toml")
	AssertTrue(_TomlFileCache.Has(Other))
}
Test("hotstring files: an edited file is forgotten under all its names", () => _TLEF_Isolated(_TLEF_Invalidation))

_TLEF_SectionOrder(Folder) {
	static Sequence := 0
	Order(Text) {
		Sequence += 1
		Path := Folder . "\o" . Sequence . ".toml"
		FileAppend(Text, Path, "UTF-8-RAW")
		return ReadTomlSectionsOrder("rules", Path)
	}
	_TLSB_Rows(Order, [["[]", ""], ['[s:b|s:a,"c]', '# c`n[_meta] # c`n`n# x`ndescription = "x"`nsections_order = ["b", "", "a,\"c", 5] # c`n'], ["[]", 'sections_order = ["a"]'], ["[]", '[_meta]`n[other]`nsections_order = ["a"]'],
		["[]", '[other]`nsections_order = ["a"]'], ["[s:a]", '[other]`n[_meta]`nsections_order = ["a"]'], ["[]", "[_meta]`nsections_order = []"]])
	AssertEqual("[]", _TLSB_Show(ReadTomlSectionsOrder("rules", Folder . "\none.toml")))
}
Test("hotstring files: the section order is read from the metadata only", () => _TLEF_Isolated(_TLEF_SectionOrder))

; The registered hotstrings, one line each.
_TLEF_Registered() {
	global HSE_RegistryByGroup
	Text := ""
	for Group, Specs in HSE_RegistryByGroup
		for Spec in Specs
			Text .= Group . " " . Spec.Trigger . "=" . Spec.Replacement . " word" . Spec.IsWord . " star" . Spec.Star . " strict" . Spec.CaseSensitive . " final" . Spec.FinalResult
				. " p" . Spec.Priority . " " . Spec.Category . "/" . Spec.Section . "`n"
	return Text
}

_TLEF_Registration(Folder) {
	global _HotstringRegistrar, ScriptInformation
	Saved := _HotstringRegistrar
	Path := Folder . "\pack.toml", Missing := Folder . "\none.toml"
	Entry(Trigger, Members) => Trigger . " = { is_case_sensitive = true, " . Members . " }`n"
	FileAppend('zz = "root"`n[_meta]`ndescription = "x"`n[One] # c`n' . Entry("aa", 'output = "1★"') . Entry("bb", 'output = "2", is_word = true, final_result = true, priority = 9')
		. Entry('"cc★"', 'output = "3", auto_expand = true, is_case_sensitive_strict = true') . Entry("dd", 'output = "4", enabled = false') . "# " . Entry("ee", 'output = "5"')
		. Entry("ff", 'output = "a", template = true, action = "select_all"') . "[two]`n" . Entry("gg", 'output = "6"'), Path, "UTF-8-RAW")
	Common := "aa=1ù word0 star0 strict0 final0 p", Rest := "bb=2 word1 star0 strict0 final1 p9 "
	try {
		_HotstringRegistrar := 0
		ScriptInformation["MagicKey"] := "ù", ScriptInformation["PersonalTomlPath"] := Path
		HSE_RegistryClear()
		AssertEqual(4, LoadExtTomlFile(Path, "pack"))
		AssertEqual("default " . Common . "30 pack/one`ndefault " . Rest . "pack/one`ndefault ccù=3 word0 star1 strict1 final0 p30 pack/one`ndefault gg=6 word0 star0 strict0 final0 p30 pack/two`n", _TLEF_Registered())
		HSE_RegistryClear()
		AssertEqual(1, LoadExtTomlFile(Path, "pack", "two"))
		AssertEqual("pack.two gg=6 word0 star0 strict0 final0 p" . HotstringsResolve("pack", "two").Priority . " pack/two`n", _TLEF_Registered())
		HSE_RegistryClear()
		LoadHotstringsSection("personal", "ONE", { TimeActivationSeconds: 0 })
		AssertEqual("personal.ONE " . Common . "50 personal/ONE`npersonal.ONE " . Rest . "personal/ONE`npersonal.ONE ccù=3 word0 star1 strict1 final0 p50 personal/ONE`n", _TLEF_Registered())
		_TLSB_Rows(LoadExtTomlFile, [["Error: The selected extension section is unavailable: zz", Path, "pack", "zz"], ["Error: The selected extension source is unavailable: " . Missing, Missing, "pack", "one"],
			["Error: The explicit personal-file activation owner is unavailable.", Path, "pack", "", unset, 5], ["TypeError: Invalid personal hotstring source descriptor.", Path, "pack", "", 5]])
		HSE_RegistryClear()
		Lines := _TFRB_Logged("TomlLoader", () => AssertEqual("", LoadExtTomlFile(Missing, "pack")))
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "not found — skipped.")
		ScriptInformation["PersonalTomlPath"] := Missing
		Lines := _TFRB_Logged("TomlLoader", () => LoadHotstringsSection("personal", "one", { TimeActivationSeconds: 0 }))
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "not found.")
		AssertEqual("", _TLEF_Registered())
	} finally {
		_HotstringRegistrar := Saved
		HSE_RegistryClear()
		HSE_FeedReset(true)
	}
}
Test("hotstring files: each entry registers with its own flags, priority and owner", () => _TLEF_Isolated(_TLEF_Registration))
