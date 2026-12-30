; tests/fixtures/core/text/config_snapshot_body.ahk

; ==============================================================================
; MODULE: Configuration Snapshots
; DESCRIPTION:
; What the driver holds of a configuration text, when it reads the file again,
; and what it does of a file it may not or cannot read, over a stand-in of the
; manifest, of the journal and of the file. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

; The manifest: three settings, one of them deep.
class Manifest {
	static Entries := Map("ui.theme", "light", "ui.size", 3, "llm.navigation.on", true, "deep.er.on", 1)
	static Rows := Manifest.All()
	static All() {
		Rows := []
		for Name, Default in this.Entries
			Rows.Push(Map("path", Name, "default", Default))
		return Rows
	}
}
; « extra » is a table whose settings the manifest does not list.
ManifestSections() => ["ui", "llm.navigation", "extra"]
ManifestFeatures() => Manifest.Rows
ManifestFindEntryByPath(Path) {
	for Row in Manifest.Rows
		if Row["path"] == Path
			return Row
	return Path == "ui.bare" ? Map("path", Path) : 0
}
TomlConfigValueMatchesManifest(Section, Key, Value, &Expected, Raw) => Story.Ask("fits", 1, Section . "." . Key . "," . Raw)
_ConfigWriteLeaseKey(Path) => StrLower(Path)
PerfCount(Name, Count := 1) => Name ~= "^config" || Name == "toml.document_parse" ? Story.Say(Name) : 0
; The journal, which admits a source or not, before and after it is read.
ConfigMigrateBoot(Path, Phase, Rest*) => Phase != "capture_read" ? Story.Ask(Phase, 0) : Story.Ask("admit", 1) ? (Source, Present) => Story.Ask("still", 1, StrLen(Source) . "," . Present) : 0
FileExist(Path) => Story.Ask("exists", "A")
FSReadStrict.DefineProp("Call", {call: (Self, Path) => Story.Ask("read", Held.Text)})
class Held {
	static Text := '[ui]`ntheme = "dark"`n'
}
ConfigurationFile := "C:\c.toml", _TomlFileCache := Map(), ConfigMigrateBootReadProof := {open: false}, _ConfigBootReadFailed := false
_TomlLoaderInvalidateCacheRead(Path) => Story.Say("forget")

Show(Value) {
	if Value is TOML_Bool
		return Value.Value ? "yes" : "no"
	if Value is String
		return "'" . Value . "'"
	if Value is Array || Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? "," : "") . (Value is Map ? Name . "=" : "") . Show(Item)
		return (Value is Map ? "{" : "[") . Text . (Value is Map ? "}" : "]")
	}
	return IsObject(Value) ? Type(Value) : Value
}
Rows(List) {
	Text := ""
	for Row in List
		Text .= " " . Row.Section . "|" . Row.Key . "=" . Show(Row.Value) . "/" . Show(Row.Typed) . "/" . StrReplace(Row.Raw, "`n", "¶") . (Row.HasOwnProp("ChildRaw") && Row.ChildRaw is Map ? "/" . Show(Row.ChildRaw) : "")
	return Text
}
Decoded(Source) => (Snapshot := ConfigTomlDecodeSnapshot(StrReplace(Source, "¶", "`n")), Show(Snapshot.Cache) . " rows" . Rows(Snapshot.Rows) . " arrays" . Rows(Snapshot.ArrayRows) . " skipped " . Snapshot.SkippedRecords)
Story.One("a new process", () => _ConfigTomlSnapshotReads . " " . _ConfigTomlBootReadMemo)
for Source in ["", "a = 1", "extra = {x = 1}", '[ui]¶theme = "dark" # c¶size = 4', "ui.size = 4", "ui = {size = 4, more = {x = 1}}", "ui = {size = {x = 1}}", "[ui]¶size = {x = 1}", "[llm]¶navigation = {on = false}", "llm = {navigation = {on = false, n = 1}}", "[llm.navigation]¶on = false", "[llm]¶other = {a = {b = true}}", "[hotstrings]¶terminators = {a = 1}", "hotstrings = {terminators = {a = 1}}", "[hotstrings]¶personal = {mine = {a = true}}", "[hotstrings.personal]¶mine = {a = true}", "[hotstrings.personal.mine]¶a = {b = 1}", "[hotstrings.other]¶mine = {a = true}",
		"[[ui]]¶size = 1¶[[ui]]¶size = 2", "[[ui.l]]¶a = 1¶[ui.l.b]¶c = 1¶[[ui.l]]¶a = 2", "[[l]]¶[[l.m]]¶a = 1", " [[l]]¶a = [1, {b = true}]", "[[l]]", '["a.b"]¶c = 1', '["a.b"]¶c = {d = 1}', '[ui]¶"" = {x = 1}', "[ui]¶list = [1, true, {a = 1}]", "ui.a = 1¶[ui.b]¶c = 1", '["ui"]¶"size" = 4', "[UI]¶size = 1¶[ui]¶size = 2", '[ui]¶"a b" = 1', "ui = {}", "[ui]", "[ui]¶theme = {}", "deep = {er = {x = 1}}", '"llm.navigation" = {n = 1}', "'ui' = {n = 1}", "a = 1¶a = 2", "a", 'llm = {navigation = {on = "x"}, "a.b" = 2}']
	Story.One("decode " . Source, Decoded.Bind(Source), , "^$")

; The file read, then read again after something changed.
Fresh() {
	global
	_ConfigTomlSnapshots := Map(), _ParseTomlCache := Map(), _TomlFileCache := Map(), _TomlReadFailures := Map(), _TomlUnreadableFiles := Map(), _ConfigTomlBootReadMemo := 0, _ConfigBootReadFailed := false, ConfigMigrateBootReadProof := {open: false}, ConfigurationFile := "C:\c.toml"
	Held.Text := '[ui]`ntheme = "dark"`n'
}
Path := 0
; Each case has a file of its own: a snapshot outlives the case that made it.
Next() {
	global Path += 1
	return "C:\" . Path . ".toml"
}
Flags(Name) => " |" . (_ConfigTomlSnapshots.Has(Name) ? " kept" : "") . (_ParseTomlCache.Has(Name) ? " cached" : "") . (_TomlFileCache.Has(Name) ? " text" : "") . (_TomlReadFailures.Has(Name) ? " failed" : "") . (_TomlUnreadableFiles.Has(Name) ? " unreadable" : "") . (_ConfigBootReadFailed ? " boot failed" : "")
Tell(Label, Work, Said := 0, From := "") {
	Run() => (Fresh(), Name := Next(), Answered(Work, Name) . Flags(Name))
	Story.One(Label, Run, Said, From)
}
Answered(Work, Name) {
	try Answer := Work(Name)
	catch as Err
		return "refused " . Err.Message
	return Answer is Map ? Show(Answer) : IsObject(Answer) ? Show(Answer.Cache) . (Answer.Present ? "" : " absent") : Answer
}
for Name, Work in Map("read", ConfigTomlReadSnapshot, "parse", ParseConfigTomlFile) {
	Tell(Name, Work), Tell(Name . " a missing file", Work, Map("exists1", "")), Tell(Name . " a missing file nobody admits", Work, Map("exists1", "", "still1", 0))
	for Answer in [0, 1, 2, "1", 3]
		Tell(Name . " without admission, " . Type(Answer) . " " . Answer, Work, Map("admit1", 0, "consume_read_failure1", Answer))
	Tell(Name . " raising", Work, Map("read1", Error("disk"))), Tell(Name . " raising as it goes", Work, Map("read1", Error("disk"), "exists2", "")), Tell(Name . " a file changed", Work, Map("still1", 0)), Tell(Name . " what cannot be read", Work, Map("read1", "a = 1`na = 2"))
	Tell(Name . " after a failure", AfterFailure.Bind(Work))
}
AfterFailure(Work, File) => (_TomlReadFailures[File] := true, _TomlUnreadableFiles[File] := true, Work(File))
Tell("parse, writes refused already", (File) => (TOML_RefuseWrites(File, "before"), ParseConfigTomlFile(File), TOML_WriteRefusal(File)), Map("admit1", 0)), Tell("parse, writes refused", (File) => (ParseConfigTomlFile(File), TOML_WriteRefusal(File)), Map("admit1", 0)), Tell("parse, unreadable", (File) => (ParseConfigTomlFile(File), TOML_WriteRefusal(File)), Map("read1", Error("disk")))
; What was being read of the file when its new cache is published is out of date.
Overtaken(File) {
	Owners := _TOML_ParseCacheOwners(), Owners[_TOML_WriteRefusalKey(File)] := {}
	ParseConfigTomlFile(File)
	return Owners.Count
}
; A process that never reads a hotstring file has no cache of their texts.
Textless(File) {
	global _TomlFileCache := unset
	try return ParseConfigTomlFile(File)
	finally _TomlFileCache := Map()
}
Tell("parse during another read", Overtaken), Tell("parse without a cache of texts", Textless)
Again(Change, File) {
	ParseConfigTomlFile(File), First := _ConfigTomlSnapshots[File], Story.Trace := ""
	switch Change {
		case "the shadow": First.Rows[1].Value := "light"
		case "the document": First.Document["ui"]["theme"] := "light"
		case "no snapshot": _ConfigTomlSnapshots.Delete(File)
		case "another snapshot": _ConfigTomlSnapshots[File] := {Cache: First.Cache}
		case "no cache": _ParseTomlCache.Delete(File)
		case "another cache": _ParseTomlCache[File] := Map()
		case "no text": _TomlFileCache.Delete(File)
		case "another text": _TomlFileCache[File] := "[ui]"
		case "another case of text": _TomlFileCache[File] := StrUpper(_TomlFileCache[File])
		case "a text cut by a NUL": _TomlFileCache[File] .= Chr(0) . "x"
	}
	return (ConfigTomlReadSnapshot(File) == First) . (_ConfigTomlSnapshots.Has(File) ? "kept" : "")
}
for Change in ["nothing", "the shadow", "the document", "no snapshot", "another snapshot", "no cache", "another cache", "no text", "another text", "another case of text", "a text cut by a NUL"]
	Tell("read again after " . Change, Again.Bind(Change))
Tell("read again, the file changed", Again.Bind("nothing"), Map("still2", 0)), Tell("read again, the journal raising", Again.Bind("nothing"), Map("still2", Error("lost")))
Swapped(Owner, File) {
	Owner.DefineProp("Call", {call: (Self, Rest*) => 0})
	try return ConfigTomlReadSnapshot(File)
	finally Owner.DeleteProp("Call")
}
for Owner in [ConfigTomlDecodeSnapshot, ConfigMigrateBoot, _ConfigTomlSnapshotEqual]
	Tell("read with " . Owner.Name . " replaced", Swapped.Bind(Owner))

; The values asked before the settings are loaded.
Boot(Change, File) {
	global ConfigurationFile := File, _ConfigTomlBootReadMemo
	Cache := ParseConfigTomlFile(File), Story.Trace := "", Value := "none"
	switch Change {
		case "no file name": ConfigurationFile := ""
		case "another file": ConfigurationFile := "C:\other.toml"
		case "another cache": Cache := Map()
		case "no snapshot": _ConfigTomlSnapshots.Delete(File)
		case "a snapshot of another cache": _ConfigTomlSnapshots[File] := {Cache: Map()}
		case "a stretch": ConfigMigrateBootReadProof.open := true
		case "a stretch and another snapshot": ConfigMigrateBootReadProof.open := true, _ConfigTomlBootReadMemo := {Cache: Cache}
	}
	Found := ConfigTomlTryReadBootValue(Cache, "ui", "theme", &Value), Again := "none", Second := ConfigTomlTryReadBootValue(Cache, "ui", "size", &Again)
	return Found . " " . Value . "; " . Second . " " . Again . "; " . IsObject(_ConfigTomlBootReadMemo) . (ConfigTomlBootReadsRelease(File)) . IsObject(_ConfigTomlBootReadMemo)
}
for Change in ["nothing", "no file name", "another file", "another cache", "no snapshot", "a snapshot of another cache", "a stretch", "a stretch and another snapshot"]
	Tell("boot value after " . Change, Boot.Bind(Change))
Tell("boot value of a file changed", Boot.Bind("nothing"), Map("still2", 0)), Tell("read a missing file twice", (File) => (ParseConfigTomlFile(File), Show(ParseConfigTomlFile(File))), Map("exists1", "", "exists2", ""))
Asker(File) => ConfigTomlReadSnapshot(File)
Askers(File) => (Asker(File), Show(ConfigTomlSnapshotReadOwnersTake()) . Show(ConfigTomlSnapshotReadOwnersTake()))
ConfigTomlSnapshotReadOwnersTake(), Tell("who read", Askers)
Tell("boot value that does not fit", Boot.Bind("nothing"), Map("fits1", 0))
Bare(Key, File) => ConfigTomlBootSnapshotValue({Rows: []}, "ui", Key, &Value) . Value
for Key in ["theme", "bare", "nobody"]
	Tell("boot value of " . Key, Bare.Bind(Key))
Served(Change, File) {
	global ConfigurationFile := File, _ConfigTomlBootReadMemo
	Cache := ParseConfigTomlFile(File), ConfigMigrateBootReadProof.open := true, First := ConfigTomlBootSnapshot(Cache), Story.Trace := ""
	switch Change {
		case "the stretch ended": ConfigMigrateBootReadProof.open := false
		case "another file": ConfigurationFile := "C:\other.toml"
		case "another snapshot": _ConfigTomlSnapshots[File] := {Cache: Cache}
		case "no snapshot": _ConfigTomlSnapshots.Delete(File)
		case "another cache": _ParseTomlCache[File] := Map()
		case "no cache": _ParseTomlCache.Delete(File)
		case "no memory": _ConfigTomlBootReadMemo := 0
	}
	return (ConfigTomlReadBootServedSnapshot(File) == First) . ConfigTomlBootReadsRelease(File)
}
for Change in ["nothing", "the stretch ended", "another file", "another snapshot", "no snapshot", "another cache", "no cache", "no memory"]
	Tell("served after " . Change, Served.Bind(Change))
Unread(File) {
	global _ConfigTomlBootReadMemo
	Served("nothing", File), _ConfigTomlBootReadMemo := {Cache: 1}
	ConfigTomlReadSnapshot.DefineProp("Call", {call: (*) => Refuse()})
	try return ConfigTomlBootReadsRelease(File) . IsObject(_ConfigTomlBootReadMemo)
	finally ConfigTomlReadSnapshot.DeleteProp("Call")
}
Unserved(File) {
	global _ConfigTomlBootReadMemo
	Served("nothing", File), _ConfigTomlBootReadMemo := 5
	return ConfigTomlBootReadsRelease(File)
}
Refuse() {
	throw Error("no read")
}
Tell("release of a file nobody reads", Unread), Tell("release of a file lost", Unserved)

; The same text decoded once, and the document of a source.
Shared(File) {
	Text := ""
	for Source in ["a = 1", "a = 2", "a = 1", "a = 3", "a = 4", "a = 5", "a = 1", "A = 1"]
		Text .= Show(ConfigTomlDecodeSnapshotShared(Source).Cache)
	return Text
}
Tell("shared", Shared), Tell("shared of a number", (File) => ConfigTomlDecodeSnapshotShared(5)), Tell("source of a number", (File) => ConfigTomlSourceDocument(5))
Sourced(Change, File) {
	global ConfigurationFile := File
	ParseConfigTomlFile(File), First := _ConfigTomlSnapshots[File].Document
	switch Change {
		case "another file": ConfigurationFile := "C:\other.toml"
		case "another cache": _ParseTomlCache[File] := Map()
		case "no cache": _ParseTomlCache.Delete(File)
	}
	return ConfigTomlSourceDocument(Change == "another text" ? "a = 9" : Change == "a damaged text" ? Held.Text . Chr(0) . "x" : Held.Text) == First
}
for Change in ["nothing", "another file", "another cache", "no cache", "another text", "a damaged text"]
	Tell("source after " . Change, Sourced.Bind(Change), , "^$")

; Which values are the same, each beside each.
Cased(State, Pairs*) => (Made := Map(), Made.CaseSense := State, Made.Set(Pairs*), Made)
Marked(Value) => (Value.Extra := 1, Value)
Holed(Value) => (Value.Length := 2, Value)
Lazy() => (Made := {a: 1}, Made.DefineProp("b", {get: (Self) => 1}), Made)
class Other extends Map {
}
class OtherList extends Array {
}
Values := [["1", 1], ["2", 2], ["1.0", 1.0], ["'1'", "1"], ["'a'", "a"], ["'A'", "A"], ["yes", TOML_Bool(true)], ["no", TOML_Bool(false)], ["marked yes", Marked(TOML_Bool(true))], ["{}", Map()], ["{a=1}", Cased("On", "a", 1)], ["{a=1} any case", Cased("Off", "a", 1)], ["{A=1} any case", Cased("Off", "A", 1)], ["{a=2}", Cased("On", "a", 2)], ["{a='1'}", Cased("On", "a", "1")], ["{a='x'}", Cased("On", "a", "x")], ["{a='X'}", Cased("On", "a", "X")], ["{b=1}", Cased("On", "b", 1)], ["{a=1,b=1}", Cased("On", "a", 1, "b", 1)], ["{a=[1]}", Cased("On", "a", [1])], ["{a=[2]}", Cased("On", "a", [2])], ["marked {}", Marked(Map())], ["other {}", Other()],
	["[]", []], ["[1]", [1]], ["[2]", [2]], ["['1']", ["1"]], ["['x']", ["x"]], ["['X']", ["X"]], ["[1,1]", [1, 1]], ["[1,]", Holed([1])], ["[[1]]", [[1]]], ["[[2]]", [[2]]], ["marked []", Marked([])], ["other []", OtherList()], ["(a:1)", {a: 1}], ["(a:2)", {a: 2}], ["(b:1)", {b: 1}], ["(a:1,b:1)", {a: 1, b: 1}], ["(lazy)", Lazy()], ["(a:[1])", {a: [1]}], ["(a:[2])", {a: [2]}]]
for Left in Values {
	Same := ""
	for Right in Values
		if _ConfigTomlSnapshotEqual(Left[2], Right[2])
			Same .= " " . Right[1]
	Story.One("same as " . Left[1], () => Same)
}
Twin(Work) => _ConfigTomlSnapshotEqual(Work(), Work())
Story.One("made twice", () => Twin(() => Cased("On", "a", [1, "x", Map("b", TOML_Bool(false))])) . Twin(() => Lazy()) . Twin(() => Marked([])) . Twin(() => Holed([1])) . Twin(() => {a: {b: "x"}}) . Twin(() => Marked(TOML_Bool(true))) . Twin(() => Other()))
Owners(File) {
	global _ConfigTomlSnapshotReadOwners := Map(), TOML_DOCUMENT_PARSE_OWNER_LIMIT := 2
	for Owner in ["a", "b", "a", "c", "b", "a"]
		_ConfigTomlSnapshotReadOwnerCount(Owner)
	return Show(ConfigTomlSnapshotReadOwnersTake()) . Show(ConfigTomlSnapshotReadOwnersTake())
}
Tell("readers counted", Owners), Tell("foreign settings", (File) => Show(TomlConfigStaticForeignOwnershipRegistry()))
; One file under two spellings: refused under the second, what the first read is out of date.
Spelled(File) {
	ParseConfigTomlFile(File), First := _ConfigTomlSnapshots[File], Story.Trace := ""
	try ConfigTomlReadSnapshot(StrLower(File))
	return ConfigTomlReadSnapshot(File) == First
}
Tell("read again after a refusal under another spelling", Spelled, Map("admit2", 0))
Tell("two values for one place", (File) => (Cache := Map(), _ConfigTomlProjectRecord(["a", "k"], 1, "1", Map(), Cache, []), _ConfigTomlProjectRecord(["a", "k"], 2, "2", Map(), Cache, [])))
