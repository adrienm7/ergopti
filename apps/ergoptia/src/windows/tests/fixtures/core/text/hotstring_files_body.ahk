; tests/fixtures/core/text/hotstring_files_body.ahk

; ==============================================================================
; MODULE: Hotstring Files
; DESCRIPTION:
; Reads, counts and registers the entries of hotstring files over stand-ins of
; the files and of the engine that registers them. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

LoggerTrace(Owner, Text, Values*) => Story.Say("T<" . Format(Text, Values*) . ">")
LoggerDone(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
LoggerMaskUserName(Name) => "*" . Name
PerfCount(Name, *) => Story.Say("+" . Name)
; One value as text, its members in the order of their names.
Show(Value) {
	if Value is String
		return "'" . StrReplace(Value, "`n", "\n") . "'"
	if Value is TOML_Bool
		return Value.Value ? "yes" : "no"
	if !IsObject(Value)
		return String(Value)
	if Value is Page
		return Value.id
	Text := ""
	if Value is Array {
		for Item in Value
			Text .= (A_Index > 1 ? "," : "") . Show(Item)
		return "[" . Text . "]"
	}
	for Name, Item in (Value is Map ? Value : Value.OwnProps())
		Text .= (A_Index > 1 ? "," : "") . Name . "=" . Show(Item)
	return "{" . Text . "}"
}
; The files, by path; an Error is a file that is there and cannot be read.
global Disk := Map(), Bound := Map(), BoundSections := Map(), Counted := Map(), Levels := Map(), Refused := 0
FileExist(Path) => Disk.Has(Path) ? "A" : ""
FileRead(Path, Encoding) {
	Story.Ask("read", 1, Path . "," . Encoding)
	if !Disk.Has(Path)
		throw OSError(2)
	if Disk[Path] is Error
		throw Disk[Path]
	return Disk[Path]
}
ManifestFindEntryByPath(Path) => Map("enum_values", ["de", "en", "fr"])
; Which lines of a user's file read is another module's: here every line does.
class HotstringReadableSource {
	static TextOf(Path, Content) => Content
}
HotstringsBoundTomlPath(Category, Section := "") => Bound.Get(StrLower(Category . (Section == "" ? "" : "." . Section)), "")
HotstringsBoundSections(Category) => BoundSections.Get(StrLower(Category), Map())
HotstringsBundledTomlPath(Category) => "V:\shared\" . StrLower(Category) . ".toml"
HotstringsCacheSectionCounts(Path) => Story.Ask("counts", Counted.Get(Path, 0), Path)
HotstringsCacheEnsure() => Story.Say("cache")
HotstringsResolve(Category, Section := "") => Story.Ask("resolve", Levels.Get(StrLower(Section), {Delay: 0.5, Priority: 31}), Category . "," . Section)
HotstringsResolveBumpGen() => Story.Say("bump")
HotstringsTryPriority(Value, &Priority) => Value is Integer && Value >= 0 && Value <= 100 ? (Priority := Value, true) : false
_HSE_SourcePriority(Category) => StrLower(Category) == "personal" ? 50 : 10
TickTryDurationMsFromSeconds(Seconds, &Ms) => Seconds <= 60 ? (Ms := Seconds * 1000, true) : false
_HsCacheRegisterRows(Key, Rows, Config, Extra, Priority := "") => Story.Ask("rows", 1, Key . "," . Show(Rows) . "," . Show(Config) . "," . Show(Extra) . "," . Priority)
HSE_RegisterFromTomlFlags(IsCaseSensitive, Flags, Trigger, Output, Options) => Story.Ask("add", 1, IsCaseSensitive . "," . Flags . "," . Show(Trigger) . "," . Show(Output) . "," . Show(Options))
CreateCaseSensitiveHotstrings(Flags, Trigger, Output, Options) => Story.Ask("simple", 1, Flags . "," . Show(Trigger) . "," . Show(Output) . "," . Show(Options))
HsTplAdmitEntry(Output, Template, HasAction, &Refusal := 0, Entry := 0) {
	Asked := Show(Output) . "," . Show(Template) . "," . Show(HasAction) . "," . Show(Entry)
	if Story.Ask("template", 1, Asked)
		return Map("compiled", Output)
	Refusal := Map("reason", "brace", "pos", 4, "name", Output == "{x" ? "x" : "")
	return 0
}
HSE_ActionEntryFields(Probe, &Refusal := "") {
	Refusal := Probe.Has("action") && Probe["action"] == "bad" ? "unknown_action" : ""
	return Refusal == "" && Probe.Has("action") ? Probe : 0
}
global JSON_TRUE := "json yes", JSON_FALSE := "json no", HSE_PRIORITY_PACKAGE := 30
class Page {
	__New(Id) => this.id := Id
}
class PersonalFileControls {
	static SectionName(Text) => StrLower(Trim(Text))
}
class PersonalFileAdoptedOwner {
	__New(Id, Content) => (this.id := Id, this.parsedContent := Content)
	Authorize(Path, Source) => Story.Ask("authorize", 1, Path . "," . Show(Source))
	Enabled(Section) => Story.Ask("enabled", Section != "off", Section)
	Resolve(Section) => Story.Ask("own", {Delay: 0.75, Priority: 71}, Section)
}
PersonalFileDescriptorValid(Source) => Source is Page

#Include ..\..\..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\..\..\core\text\engine\toml\loader.ahk

global ScriptInformation := Map("MagicKey", "✦", "PersonalTomlPath", "C:\own.toml"), _SharedDir := "V:\shared", ConfigurationFile := "config.toml"
; Everything a run reads twice is read afresh.
Fresh() {
	global _TomlFileCache := Map(), _TomlFileSectionCounts := Map(), HotstringGroupConfig := Map(), _TomlUnreadableFiles := Map(), _TomlCountCache := Map()
	_TomlLoaderCacheReads().Clear()
}
Kept() => " raw " . Show(_TomlFileCache.Count) . " counts " . Show(_TomlFileSectionCounts) . " unreadable " . Show(_TomlUnreadableFiles.Count) . " owners " . _TomlLoaderCacheReads().Count
Tell(Label, Work, Said := 0) => (Fresh(), Story.One(Label, () => Show(Work()) . Kept(), Said))

; What a line is taken for.
Entry := _HOTSTRING_ENTRY_PATTERN
Line(Text) => RegExMatch(Text, Entry, &M) ? M[1] . "|" . M[2] . "|" . M[3] . "|" . M[4] . "|" . M[5] . "|" . M[6] . "|" . M[7] . "|" . M[8] : "none"
Full := 'k = { output = "o", is_word = true, auto_expand = false, is_case_sensitive = true, final_result = false, is_case_sensitive_strict = true, priority = 12, template = false, enabled = true, alternatives = ["a", "b" , "c",], pick = "first", action = "run", workflow = "w", erase_trigger = false, conflicts = ["de", "en"] }'
for Name, Text in Map(
	"every member", Full, "a quoted trigger", '"a \" b" = { output = "x \" y" }', "a tight line", 'k={output="o",is_word=true,priority=3}', "a loose line", 'k  =  {  output  =  "o"  ,  auto_expand  =  true  }',
	"the output last", 'k = { priority = 7, is_word = false, output = "o" }', "a flag in the output", 'k = { output = "is_word = true, priority = 9" }', "a flag in an alternative", 'k = { alternatives = ["output = 1"], pick = "x", action = "a" }',
	"no output", 'k = { is_word = true }', "an action", 'k = { action = "run" }', "a workflow", 'k = { workflow = "w", is_word = true }', "an erased trigger", 'k = { erase_trigger = true }',
	"no alternative", 'k = { alternatives = [ ], output = "o" }', "no conflict", 'k = { conflicts = [], output = "o" }', "a long language", 'k = { conflicts = ["deu"], output = "o" }', "one language", 'k = { conflicts = ["de"], output = "o" }',
	"an unknown member", 'k = { output = "o", other = 1 }', "a trailing comma", 'k = { output = "o", }', "a comment after", 'k = { output = "o" } # why', "capitals", 'K-_9 = { OUTPUT = "o", IS_WORD = TRUE }', "a dotted key", 'a.b = { output = "o" }', "a space before", ' k = { output = "o" }', "a priority in letters", 'k = { output = "o", priority = high }', "a flag as text", 'k = { output = "o", is_word = "true" }', "nothing", "k = { }")
	Story.One("line of " . Name, Line.Bind(Text))
Hint(Text) => Show(HS_EntryLineConflicts(Text)) . " template " . Show(HS_EntryLineTemplate(Text)) . " off " . Show(HS_EntryLineDisabled(Text)) . " priority " . Show(_ParseEntryPriority(Text, "usual"))
for Name, Text in Map(
	"all", 'k = { output = "o", conflicts = ["en", "de"], priority = 12, template = true, enabled = false }', "in the output", 'k = { output = "conflicts = 1 template = true enabled = false priority = 9" }',
	"unknown languages", 'k = { conflicts = ["xx", "de", 5, "yy"] }', "one language as text", 'k = { conflicts = "de" }', "no assignment", "conflicts template= enabled= priority", "no table", 'k = "conflicts template= enabled= priority"', "unreadable", 'k = { template = , enabled = , priority = }',
	"capitals", 'k = { Priority = 4, Template = true, Enabled = false }', "as text", 'k = { template = "no", enabled = "yes", priority = "4" }', "not a template", 'k = { template = false, enabled = true, priority = 101 }', "alternatives", 'k = { alternatives = ["a"] }', "a pick", 'k = { pick = "a" }', "a comment", 'k = { priority = 4 } # template = true, enabled = false, priority = 5', "a negative one", "k = { priority = -4 }", "another member", "k = { other = 1, priority = 8 }", "a tight line", 'k={conflicts=["de"],priority=3,template=true,enabled=false}', "a tight line, off", 'k={conflicts=["fr"],template=false,enabled=true}', "a table alone", "{ } # template = 1, enabled = 1, priority = 1", "a list never closed", "[conflicts template= enabled= priority", "a list alone", "[conflicts priority")
	Story.One("hints of " . Name, Hint.Bind(Text))
Applied(Text) => (Options := Map("FinalResult", false), Show(HS_EntryApplyAction(Text, Options, "cat.sec")) . " " . Show(Options))
for Name, Text in Map("a text", 'k = { output = "o" }', "an action", 'k = { action = "run", erase_trigger = true }', "a workflow", 'k = { action = "a", workflow = "w", erase_trigger = false }', "a wrong erase", 'k = { action = "a", erase_trigger = 2 }', "erase as 1", 'k = { action = "a", erase_trigger = 1 }', "erase as 0", 'k = { action = "a", erase_trigger = 0 }', "a refused action", 'k = { action = "bad" }', "nothing to do", "k = { erase_trigger = true }", "an erase with a text", 'k = { output = "o", erase_trigger = true }',
	"a template", 'k = { output = "{x", template = true }', "a template with an action", 'k = { output = "o", template = true, action = "a" }', "several results", 'k = { template = true, workflow = "w", alternatives = ["a", "b"], pick = "x" }', "a template as text", 'k = { output = "o", template = "yes" }', "an unreadable template", "k = { template = }", "a template without assignment", "template = ", "no action table", 'k = "action = 1"', "an action without assignment", "'action =", "an unreadable action", "k = { action = }", "a pick alone", 'k = { output = "o", pick = "x" }', "a tight action", 'k={action="run"}', "a tight template", 'k={output="o",template=true}', "a template and more", 'k = { output = "o", template = true, other = 1, is_word = true }')
	Story.One("applied " . Name, Applied.Bind(Text)), Story.One("applied, refused, " . Name, Applied.Bind(Text), Map("template1", 0))

; Sections of a file.
Entries := '"a★" = { output = "★b", is_word = true, auto_expand = true, final_result = true }`nplain = { output = "p", is_case_sensitive = true, priority = 12 }`nstrict = { output = "s", is_case_sensitive_strict = true, is_word = true, conflicts = ["de", "fr"] }`noff = { output = "x", enabled = false }`nact = { action = "run" }`nbadact = { action = "bad" }`nsimple★ = "t★"`n"quoted\"" = "u"`nnot an entry`nk = 5'
Body := '# head`r`n[_meta]`r`ndescription = "d"`r`n[_meta.sections.one]`r`ndelay = "1"`r`n  [[One]] # first`r`n' . StrReplace(Entries, "`n", "`r`n") . '`r`n`t# note`r`n`r`n[ two ]`r`nz = { output = "2" }`r`n[[off]]`r`nw = { output = "w" }`r`n[[One]]`r`nagain = { output = "3" }`r`n'
Disk["V:\shared\cat.toml"] := Body, Disk["C:\own.toml"] := Body, Disk["C:\bound.toml"] := '[[bound]]`nb1 = { output = "1" }`nb2 = "2"`n[[one]]`nb3 = "3"`n  "#b" = { output = "4" }`n`t"#c" = "5"`n"#d" = { output = "6" }', Disk["C:\locked.toml"] := OSError(32), Disk["C:\MagicKey.toml"] := '[repeatcorrections]`n"★a" = { output = "aa" }`nb = { output = "b" }`n[other]`n"★c" = { output = "c" }'
Section(Category, Name, Config, Extra*) => LoadHotstringsSection(Category, Name, Config, Extra*)
On := {Enabled: true}
Tell("section", () => Section("Cat", "One", On.Clone(), Map("IsPrivate", true, "Priority", 1)))
Tell("section of the menu", () => Section("cat", "two", Map("enabled", true, "time_activation_seconds", 3))), Tell("section with a delay of its own", () => Section("cat", "two", Map("enabled", true, "time_activation_seconds", 3)), Map("resolve1", {Delay: "", Priority: ""})), Tell("section unresolved", () => Section("cat", "two", {Enabled: true}), Map("resolve1", Error("no")))
Tell("section without a delay", () => Section("cat", "two", {}), Map("resolve1", {Delay: ""})), Tell("section absent", () => Section("cat", "none", On.Clone())), Tell("section without a file", () => Section("missing", "one", On.Clone())), Tell("section of the user", () => Section("Personal", "two", On.Clone()))
Bound["cat.one"] := "C:\bound.toml", Tell("section bound", () => Section("cat", "one", On.Clone())), Bound.Clear()
_LC_Settings := Map("disabled_set", Map("cat/one/plain", true)), Tell("section with a word never corrected", () => Section("cat", "One", On.Clone())), _LC_Settings := 0
global _GENERATED_HOTSTRINGS := Map("cat.one", (Config, Extra, Priority) => Story.Ask("generated", 1, Show(Config) . "," . Show(Extra) . "," . Priority)), _HS_CACHE_ROWS := Map("cat.one", ["r1", "r2"])
Tell("section cached", () => Section("Cat", "One", On.Clone(), Map("x", 1)))
Rows(Got) => IsObject(Got) ? (Got.Register.Call(Got.Rows), Show(Got.Rows)) : Got
Tell("rows cached", () => Rows(HotstringsSectionCachedRows("Cat", "One", On.Clone(), Map("x", 1)))), Tell("rows cached alone", () => Rows(HotstringsSectionCachedRows("Cat", "One", On.Clone()))), Tell("rows not cached", () => Rows(HotstringsSectionCachedRows("cat", "two", On.Clone())))
Bound["cat.one"] := "C:\bound.toml", Tell("rows bound", () => Rows(HotstringsSectionCachedRows("cat", "one", On.Clone()))), Bound.Clear(), _GENERATED_HOTSTRINGS["personal.one"] := 5, Tell("rows of the user", () => Rows(HotstringsSectionCachedRows("personal", "one", On.Clone())))
_HS_CACHE_ROWS.Delete("cat.one"), Tell("rows lost", () => Rows(HotstringsSectionCachedRows("cat", "one", On.Clone())))
_HotstringsCommonOverrideAdmitted := false
Tell("corrections refused", () => Section("Autocorrection", "one", On.Clone())), Tell("corrections off", () => Section("autocorrection", "one", {Enabled: false})), Tell("corrections unsaid", () => Section("autocorrection", "one", {})), Tell("corrections refused from the menu", () => Section("autocorrection", "one", Map("enabled", true))), Tell("corrections unsaid by the menu", () => Section("autocorrection", "one", Map()))
Sections := Map("one", Map("enabled", true), "two", Map("enabled", true), "one.more", Map("enabled", true), "off", Map("enabled", false), "unsaid", Map(), "plain", 1)
Category(Name, Extra*) => LoadHotstringsCategory(Name, Sections, Extra*)
Tell("category refused", () => Category("autocorrection")), _HotstringsCommonOverrideAdmitted := unset
Tell("category without an order", () => Category("cat"))
_HS_CACHE_ROWS.SourceOrder := [["cat.two", "r5"], ["cat.one", "r1"], ["dog.one", "r9"], ["cat.off", "r3"], ["cat", "r0"], ["cat.one", "r2"], ["cat.one.more", "r4"], ["cat.plain", "r6"], ["cat.unsaid", "r7"]]
Levels["two"] := {Delay: 2, Priority: 22}, Levels["one.more"] := {Delay: 4, Priority: 44}
Tell("category", () => Category("Cat", Map("x", 1))), Tell("category alone", () => Category("Cat"))
Levels.Clear(), BoundSections["cat"] := Map("two", 1), Tell("category with bound sections", () => Category("cat")), BoundSections.Clear(), Bound["cat"] := "C:\bound.toml", Tell("category bound", () => Category("cat", Map("x", 1))), Bound.Clear()

; A whole file, and one section of it.
Ext(Path, Rest*) => LoadExtTomlFile(Path, "label", Rest*)
Tell("file", () => Ext("V:\shared\cat.toml")), Tell("file with a source", () => Ext("V:\shared\cat.toml", , Page("source"))), Tell("file selected", () => Ext("V:\shared\cat.toml", "one")), Tell("file selected, its source told", () => Ext("V:\shared\cat.toml", "two", Page("source")))
Tell("file missing", () => Ext("C:\missing.toml")), Tell("file missing, selected", () => Ext("C:\missing.toml", "one")), Tell("file locked", () => Ext("C:\locked.toml")), Tell("file locked, selected", () => Ext("C:\locked.toml", "one")), Tell("file without the section", () => Ext("V:\shared\cat.toml", "none"))
Tell("file selecting its metadata", () => Ext("V:\shared\cat.toml", "_meta")), Tell("file with a wrong source", () => Ext("V:\shared\cat.toml", , 5)), Tell("file of repeats", () => Ext("C:\MagicKey.toml")), Disk["C:\plain.toml"] := '[one]`n"m★" = "★n"', Tell("file of plain entries", () => Ext("C:\plain.toml"))
Own := PersonalFileAdoptedOwner("owned", Body)
Tell("file adopted", () => Ext("C:\own.toml", , Page("source"), Own)), Tell("file adopted, selected", () => Ext("C:\own.toml", "two", Page("source"), Own)), Tell("file adopted without a source", () => Ext("C:\own.toml", , , Own)), Tell("file adopted by another", () => Ext("C:\own.toml", , Page("source"), 5)), Tell("file adoption refused", () => Ext("C:\own.toml", , Page("source"), Own), Map("authorize1", 0))
Tell("file adopted with comments", () => Ext("C:\own.toml", , Page("source"), PersonalFileAdoptedOwner("owned", "[one]`n#`n# word`n`n#`n")))

; Counts, and what a read keeps when something else happens during it.
Tell("count", () => CountTomlSection("cat", "One")), Tell("count of a section absent", () => CountTomlSection("cat", "none")), Tell("count of the user", () => CountTomlSection("Personal", "two")), Tell("count of a path", () => CountTomlSection("cat", "bound", "C:\bound.toml")), Tell("count of all", () => CountTomlHotstrings("cat")), Tell("count of all the user's", () => CountTomlHotstrings("personal")), Tell("count of all in a path", () => CountTomlHotstrings("cat", "C:\bound.toml")), Tell("count without a file", () => CountTomlHotstrings("missing")), Tell("count locked", () => CountTomlHotstrings("cat", "C:\locked.toml"))
Bound["cat.one"] := "C:\bound.toml", BoundSections["cat"] := Map("one", "C:\bound.toml", "none", "C:\bound.toml"), Tell("count bound", () => CountTomlSection("cat", "one")), Tell("count of all, bound", () => CountTomlHotstrings("cat")), Bound.Clear(), BoundSections.Clear()
Counted["V:\shared\cat.toml"] := Map("one", 40, "two", 2), Tell("count admitted", () => CountTomlSection("cat", "One")), Tell("count admitted twice", () => CountTomlHotstrings("cat") . CountTomlHotstrings("cat")), Counted.Clear()
Own := ScriptInformation, ScriptInformation := Map(), Tell("count of the user without a path", () => CountTomlHotstrings("personal") . CountTomlSection("personal", "one")), ScriptInformation := Own
Changed(What) => (Path := "V:\shared\cat.toml", What == "asked again" ? _TomlLoaderBeginCacheRead(Path) : What == "changed" ? _ParseTomlGroupConfig_InvalidatePath(Path) : What == "changed elsewhere" ? _ParseTomlGroupConfig_InvalidatePath("C:\own.toml") : What == "emptied" ? Empty() : 0, 1)
Empty() {
	global _TomlFileCache := Map(), _TomlFileSectionCounts := Map(), HotstringGroupConfig := Map()
}
Renewed() {
	global _TomlFileSectionCounts := Map(), HotstringGroupConfig := Map()
	return 1
}
Meanwhile(What) {
	Tell("read, " . What . " meanwhile", () => StrLen(ReadTomlFile("V:\shared\cat.toml")), Map("read1", () => Changed(What))), Tell("count, " . What . " meanwhile", () => CountTomlSection("cat", "one"), Map("read1", () => Changed(What))), Tell("group, " . What . " meanwhile", () => ParseTomlGroupConfig("cat").Sections.Count . " " . Show(HotstringGroupConfig.Count), Map("read1", () => Changed(What)))
	Tell("admitted count, " . What . " meanwhile", () => CountTomlSection("cat", "one"), Map("counts1", () => (Changed(What), Map("one", 9)))), Disk["V:\shared\cat.toml"] := OSError(32), Tell("locked read, " . What . " meanwhile", () => ReadTomlFile("V:\shared\cat.toml"), Map("read1", () => Changed(What))), Disk["V:\shared\cat.toml"] := Body
}
for What in ["asked again", "changed", "changed elsewhere", "emptied"]
	Meanwhile(What)
; A file removed between the question whether it is there and its reading.
Gone() => (Disk.Delete("V:\shared\cat.toml"), 1)
Tell("count, removed meanwhile", () => CountTomlSection("cat", "one"), Map("read1", Gone)), Disk["V:\shared\cat.toml"] := Body
Tell("group, removed meanwhile", () => ParseTomlGroupConfig("cat").Sections.Count . " " . Show(HotstringGroupConfig.Count), Map("read1", Gone)), Disk["V:\shared\cat.toml"] := Body
Tell("count, its map renewed meanwhile", () => CountTomlSection("cat", "one"), Map("read1", Renewed)), Tell("group, its map renewed meanwhile", () => ParseTomlGroupConfig("cat").Sections.Count . " " . Show(HotstringGroupConfig.Count), Map("read1", Renewed))
Tell("read twice", () => StrLen(ReadTomlFile("C:\bound.toml")) . "," . StrLen(ReadTomlFile("C:\bound.toml"))), Tell("read missing", () => ReadTomlFile("C:\missing.toml")), Tell("read by a revoked owner", () => (Late := _TomlLoaderBeginCacheRead("C:\bound.toml"), _TomlLoaderInvalidateCacheRead("C:\bound.toml"), Show(ReadTomlFile("C:\bound.toml", Late)) . Show(Late.readable)))
Tell("read, kept, by an owner", () => (ReadTomlFile("C:\bound.toml"), Now := _TomlLoaderBeginCacheRead("C:\bound.toml"), StrLen(ReadTomlFile("C:\bound.toml", Now)) . Show(Now.readable))), Tell("read after a failure", () => (_TomlUnreadableFiles["C:\bound.toml"] := true, StrLen(ReadTomlFile("C:\bound.toml")))), Tell("end by an old owner", () => (Old := _TomlLoaderBeginCacheRead("C:\bound.toml"), _TomlLoaderBeginCacheRead("C:\BOUND.toml"), _TomlLoaderEndCacheRead(Old)))
Tell("ended", () => _TomlLoaderEndCacheRead(_TomlLoaderBeginCacheRead("C:\bound.toml")))
; A folder whose name starts like the shipped one is still the user's.
_HotstringExtensionPaths := Map("pack", "C:\bound.toml", "beside", "V:\shared-mine\words.toml"), Disk["V:\shared-mine\words.toml"] := "[one]"
for Name in ["cat", "Pack", "personal", "missing", "beside", ""]
	Tell("log name of " . (Name == "" ? "nothing" : Name), HotstringCategoryLogName.Bind(Name))

; The metadata of a file.
Meta(Text) => (Disk["C:\meta.toml"] := Text, Show(ParseTomlGroupConfig("cat", "C:\meta.toml")) . Show(HotstringGroupConfig.Count))
Every := 'delay = 1.5 # why`ncolor = "#a\\b"`nshow_tooltip = true`npriority = 42`nglyph = "★"`nglyph_name_key = "g.k"`ndescription = "say \"hi\""`nother = 1'
Lines := Map("the whole file", "# note`nlost = 1`n[_meta]`n" . Every . "`n`n[_meta.sections.A-_9]`n" . Every . '`n[_meta.section_delays]`na-_9 = 3`nnew = 4.25`nlong = 90`nbad key = 1`n[_meta.sections.new]`nshow_tooltip = false`n[_meta.sections.A-_9]`ncolor = "last"`n[other]`npriority = 1`n[[one]]`n[_meta]`npriority = 9',
	"refused values", "[_meta]`ndelay = 90`npriority = 101`nshow_tooltip = yes`ncolor = red`nglyph = `n[_meta.sections.s]`ndelay = 90`npriority = 101`nshow_tooltip = no`ncolor = blue", "spaces", '  [_meta]  `r`n`tpriority=3`t`r`ndelay=2`r`ncolor="c"`r`nshow_tooltip=false`r`n[_meta.sections.s] # x`r`npriority=4`r`ndelay=5`r`n [_meta.section_delays] `r`ns=6 `r`n', "values not to be cut", '[_meta]`ndelay = 1.x`ndelay = -1`npriority = 4.0`nxdelay = 1`nxpriority = 2`nxcolor = "c"`nxshow_tooltip = true`nxglyph = 1', "nothing", "")
for Name, Text in Lines
	Tell("group of " . Name, Meta.Bind(Text))
Tell("group kept", () => (Meta("[_meta]`npriority = 1"), Meta("[_meta]`npriority = 2"))), Tell("group missing", () => Show(ParseTomlGroupConfig("missing")) . Show(HotstringGroupConfig.Has("missing"))), Tell("group locked", () => Show(ParseTomlGroupConfig("cat", "C:\locked.toml")) . HotstringGroupConfig.Count)
Order(Text) => (Disk["C:\meta.toml"] := Text, ReadTomlSectionsOrder("cat", "C:\meta.toml"))
for Name, Text in Map("some", 'x = 1`nsections_order = ["no"]`n[_meta]`n# c`ndelay = 1`nsections_order = ["a, b", "", 5, "c\""] # why', "none", "[_meta]`ndelay = 1", "another block", '[_meta]`n[other]`nsections_order = ["a"]', "an empty list", "[_meta]`nsections_order = []", "two", '[_meta]`nsections_order=["a"]`nsections_order=["b"]')
	Tell("order of " . Name, Order.Bind(Text))
Tell("order of the catalogue", () => ReadTomlSectionsOrder("cat")), Tell("order missing", () => ReadTomlSectionsOrder("missing"))
