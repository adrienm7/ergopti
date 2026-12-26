; tests/fixtures/core/text/config_file_body.ahk

; ==============================================================================
; MODULE: Configuration File Reads and Writes
; DESCRIPTION:
; Reads a TOML file and writes it in every mode over stand-ins of the files, of
; the lease and of the schema: what is asked, in what order, and what happens
; when one of them refuses. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

PerfCount(Name, Amount := 1) => InStr(Name, "document") ? 0 : Story.Say("+" . Name . "=" . Amount)
HotPath_Now() => 7
HotPath_LogIfSlow(Label, Started, Detail := "") => Story.Say("slow(" . Label . "," . Started . "," . Detail . ")")
global Disk := Map()
FileExist(Path) => Story.Ask("exists", Disk.Has(Path) ? "A" : "", Path)
FileRead(Path, Encoding) => Story.Ask("read", Disk.Get(Path, ""), Path . "," . Encoding)
_ConfigWriteLeaseCurrent(Path) => Story.Ask("lease", 0, Path)
_ConfigWriteLeaseOwns(Owner, Path) => Story.Ask("owns", Owner is Object, Path)
_ConfigWriteLeaseTryAcquire(Path, Kind) => Story.Ask("acquire", {id: 1}, Path . "," . Kind)
_ConfigWriteLeaseRelease(Owner) => Story.Say("release")
ConfigMigrateCurrentVersion() => 12
Schema(Texts*) {
	Text := ""
	for Part in Texts
		Text .= (A_Index > 1 ? "," : "") . Told(Part)
	return Story.Ask("schema", 1, Text)
}
ConfigMigrateBoot(Path, Request, Candidate := "") => Story.Ask("boot", 1, Request . "," . Told(Candidate)) ? Schema : 0
AppFoldersDefaultConfigDir() => "C:\Users\me\conf"
; A text on one line, its byte order mark as « ^ ».
Told(Text) => StrReplace(StrReplace(StrReplace(String(Text), Chr(0xFEFF), "^"), "`r", "\r"), "`n", "\n")
Show(Value) {
	if Value is TOML_Bool
		return Value.Value ? "yes" : "no"
	if !IsObject(Value)
		return Value is String ? "'" . Told(Value) . "'" : String(Value)
	Text := ""
	for Name, Item in (Value is Map || Value is Array ? Value : Value.OwnProps())
		Text .= (A_Index > 1 ? "," : "") . (Value is Array ? "" : Name . "=") . Show(Item)
	return (Value is Array ? "[" : "{") . Text . (Value is Array ? "]" : "}")
}
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
global Partial := 0
Replace(FSResolveAbsolutePath, (Path) => Story.Ask("full", "C:\full\" . Path, Path))
Replace(FSReadUtf8Exact, (Path) => Story.Ask("bytes", Disk.Get(Path, ""), Path))
Replace(FSUtf8ExactMatches, (Path, Text) => Story.Ask("same", Disk.Get(Path, 0) == Text, Path))
Replace(FSNativeAcknowledge, (Admission) => Story.Ask("acknowledge", 1) && (Admission is Integer ? 1 : Admission()))
Replace(_FSNativeAdmissionAccepted, (Admission) => Story.Ask("admitted", Admission is Integer ? 1 : Admission()))
Replace(_FSCreateHeldStage, (Folder, Name, Attributes) => Story.Ask("stage", 21, Folder . "," . Name . "," . Attributes))
Replace(_FSRewind, (Handle) => Story.Say("rewind " . Handle))
Replace(_FSReadUtf8ExactHandle, (Handle, Low, Close) => Story.Ask("stage text", FSWriteReplaceOwned.Text, Handle . "," . Low . "," . Close))
Replace(FSAtomicTempOwnerIsGone, (Name, Target) => (Story.Say("gone(" . Name . "," . Target . ")"), !InStr(Name, "live")))
Replace(FSDelete, (Path) => (SplitPath(Path, &Name), Story.Say("delete " . Name)))
Replace(FSEnsureDirectoryStrict, (Path) => Story.Ask("folder", 1, Path))
Replace(FSWriteCreateDurable, (Path, Text) => Story.Ask("create", 1, Path . "," . Told(Text)))
; These do their own work, told as they start: « ! » says that nothing can come between.
Heard(Function, Name) => Replace(Function, (Values*) => (Story.Say(Name), (Func.Prototype.Call)(Function, Values*)))
Heard(_TOML_ParseCacheReadCurrent, "current?"), Heard(_TOML_ReapStaleTemps, "reap")
_TOML_ParseCacheOwners().DefineProp("Delete", {call: (Owners, Key) => (Story.Say("closed"), Map.Prototype.Delete.Call(Owners, Key))})
; The stage's name, its number told from the one before.
Numbered(Suffix) {
	static Before := 0
	RegExMatch(Suffix, "-(\d+)", &Part), Step := Part[1] - Before, Before := Part[1]
	return StrReplace(StrReplace(Suffix, A_ScriptHwnd, "HWND"), Part[0], "-+" . Step)
}
Publish(Path, Text, Suffix, &Detail, StageFn, BeforeFn, AdmissionFn, Present, &Receipt, FlushFn) {
	Story.Say("publish(" . Path . "," . Told(Text) . "," . Numbered(Suffix) . "," . Present . "," . FlushFn . ")")
	FSWriteReplaceOwned.Text := Text, Detail := "a detail", Receipt := {renamed: false, durable: false}
	StageFn("C:\full", "stage", 0)
	if !BeforeFn()
		return (Detail := "not the text", false)
	if !AdmissionFn()
		return (Detail := "withdrawn", false)
	Receipt := Partial || {renamed: true, durable: true}
	return Story.Ask("rename", 1)
}
FSWriteReplaceOwned.DefineProp("Call", {call: (Self, Path, Text, Suffix, &Detail, StageFn, BeforeFn, AdmissionFn, Present, &Receipt, FlushFn) => Publish(Path, Text, Suffix, &Detail, StageFn, BeforeFn, AdmissionFn, Present, &Receipt, FlushFn)})

Story.Tidy := (Text) => StrReplace(Text, A_Args[2] . "\", "F\")
Set(Section, Key, Value) => {Section: Section, Key: Key, Value: Value}
Drop(Section, Key) => {Section: Section, Key: Key, Delete: 1}
Kept() => " cached " . Show(_ParseTomlCache) . " failed " . Show(_TomlReadFailures) . " unreadable " . Show(_TomlUnreadableFiles) . " twin " . Show(TOML_TakeCaseTwinRefusal()) . " refused " . Show(TOML_WriteRefusal("c.toml"))
; One write of c.toml, holding Text (absent when 0).
Run(Label, Text, Work, Said := 0, Every := false) {
	Before() {
		global _ParseTomlCache := Map("c.toml", 1, "other.toml", 2), _TomlReadFailures := Map(), _TomlUnreadableFiles := Map(), Partial := 0
		_TOML_WriteRefusals().Clear(), Disk.Clear()
		if !(Text is Integer)
			Disk["C:\full\c.toml"] := Text, Disk["c.toml"] := Text
		return Show(Work()) . Kept()
	}
	if Every
		Story.Each(Label, Before, Said, "^exists|^full", [0]), Story.Each(Label, Before, Said, "^exists|^same", ["raise"])
	else
		Story.One(Label, Before, Said)
}
Received(Receipt) {
	global Partial := Receipt
}
Text := Chr(0xFEFF) . '# mine`r`n[b]`r`ny = 1`r`n[a.sub]`r`nkeep = "k"`r`n[a]`r`nx = true # why`r`n'
Flat := Chr(0xFEFF) . "[a]`nx = 1`n"
Write(Updates*) => TOML_BatchWrite("c.toml", Updates)
Run("write a new file", 0, () => Write(Set("b", "two words", "v"), Set("a.sub", "n", 5), Set("a", "z", TOML_Bool(1)), Set("a", "k", 1.5), Drop("none", "k"), Drop("a", "k")), , true)
Run("write a flat file", Flat, () => Write(Set("a", "x", 2)), , true), Run("write a file with comments", Text, () => Write(Set("a", "x", TOML_Bool(0)), Drop("b", "y")))
Run("write the same value", Flat, () => Write(Set("a", "x", 1)), , true), Run("write nothing", Flat, Write), Run("write one key", Flat, () => TOML_Write("v", "c.toml", "a", "y"))
Run("write the image already there", Flat, () => Write(Set("a", "x", 2)), Map("bytes1", Flat, "same1", 1, "same2", 1), true)
Run("write with an admission", Flat, () => TOML_BatchWrite("c.toml", [Set("a", "x", 2)], [], () => Story.Ask("mine", 1)), , true), Run("write nothing with an admission", Flat, () => TOML_BatchWrite("c.toml", [], [], () => Story.Ask("mine", 1)), , true)
Run("write, partly published", Flat, () => (Received({renamed: true, durable: false}), Write(Set("a", "x", 2)) . Write(Set("a", "x", 3))), Map("rename1", 0)), Run("write, published but refused", Flat, () => Write(Set("a", "x", 2)), Map("rename1", 0)), Run("write, a text for an answer", Flat, () => Write(Set("a", "x", 2)), Map("rename1", "1")), Run("write, a receipt that is none", Flat, () => (Received(5), Write(Set("a", "x", 2))), Map("rename1", 0))
Run("write a namespace again", "[p]`na = 1`n[p.one]`nb = 1`n[p_other]`nc = 1`n", () => TOML_BatchWrite("c.toml", [Set("p.two", "d", 1)], ["p"])), Run("write an unreadable file", Flat, () => Write(Set("a", "x", 2)), Map("bytes1", 0)), Run("write a file that opens an array", "[a]`nx = [1,`n", () => Write(Set("a", "x", 2))), Run("write a file changed meanwhile", Flat, () => Write(Set("a", "x", 2)), Map("same1", 0))
Run("write beside an array of tables", "[a]`nx = 1`n[[t]]`nk = 1`n", () => Write(Set("a", "x", 2))), Run("write into an array of tables", "[[t]]`nk = 1`n", () => Write(Set("t", "k", 2)))
for Name, Bad in Map("a wrong delete", {Section: "a", Key: "x", Delete: 2}, "a delete as text", {Section: "a", Key: "x", Delete: "1"}, "a delete of 0", {Section: "a", Key: "x", Delete: 0, Value: 8}, "a broken name", Set("a", Chr(0xD800), 1), "a broken section", Set(Chr(0xD800), "k", 1))
	Run("write with " . Name, Flat, Write.Bind(Bad))
for Name, Prefixes in Map("no list", 5, "an empty prefix", [""], "a number", [5], "a broken prefix", [Chr(0xDC00)])
	Run("write with " . Name . " of namespaces", Flat, TOML_BatchWrite.Bind("c.toml", [], Prefixes))
Run("write in a wrong mode", Flat, () => _TOML_BatchWriteImpl("c.toml", [], [], "other")), Run("write in no mode", Flat, () => _TOML_BatchWriteImpl("c.toml", [], [], 5))
Refused(Work) => (TOML_RefuseWrites("C.toml", "too new"), Work())
Run("write a refused file", Flat, () => Refused(() => Write(Set("a", "x", 2)))), Run("build a refused file", Flat, () => Refused(() => TOML_BuildUpdatedContent("c.toml", [Set("a", "x", 2)])))

Config(Updates*) => TOML_ConfigBatchWrite("c.toml", Updates)
Run("save a new file", 0, () => Config(Set("a", "x", 1)), , true), Run("save a file", Text, () => Config(Set("a", "x", TOML_Bool(0)), Set("n", "k", "v")), , true), Run("save the same", Text, () => Config(Set("b", "y", 1)), , true), Run("save nothing", Text, Config)
Run("save a new file with its version", 0, () => Config(Set("_meta", "schema_version", 3))), Run("save a new file with its metadata", 0, () => Config(Set("", "_meta", Map("schema_version", 4)))), Run("save a version of another table", 0, () => Config(Set("a", "schema_version", 3), Set("_meta", "x", 1))), Run("save a deletion alone in no file", 0, () => Config(Drop("a", "x"))), Run("save a deletion that is none in no file", 0, () => Config({Section: "a", Key: "x", Delete: 0, Value: 1}))
Run("save under a lease", Text, () => Config(Set("b", "y", 2)), Map("lease1", {id: 2})), Run("save without the lease", Text, () => Config(Set("b", "y", 2)), Map("acquire1", 0)), Run("save, the lease lost at the end", Text, () => Config(Set("b", "y", 2)), Map("owns2", 0)), Run("save another spelling", "[a]`nKey = 1`n", () => Config(Set("a", "key", 2))), Run("save a case twin", "[a]`nKey = 1`nKEY = 2`n", () => Config(Set("a", "key", 3))), Run("save without the schema", Text, () => Config(Set("b", "y", 2)), Map("boot1", 0))
Run("save a given image", Text, () => TOML_ConfigBatchWrite("c.toml", [Set("a", "x", 2)], [], 0, "[a]`nx = 1`n", 1)), Run("save a given absence", Text, () => TOML_ConfigBatchWrite("c.toml", [Set("a", "x", 2)], [], 0, "", 0))
for Value in [2, "1", -1]
	Run("save a given presence of " . Value . (Value is String ? " as text" : ""), Text, TOML_ConfigBatchWrite.Bind("c.toml", [Set("a", "x", 2)], [], 0, "", Value))
for Name, Build in Map("build", TOML_BuildUpdatedContent, "build a configuration", TOML_BuildConfigUpdatedContent) {
	Run(Name, Flat, Build.Bind("c.toml", [Set("a", "x", 2)])), Run(Name . " of a new file", 0, Build.Bind("c.toml", [Set("a", "x", 2)])), Run(Name . " of an unreadable file", Flat, Build.Bind("c.toml", [Set("a", "x", 2)]), Map("bytes1", 0)), Run(Name . " with nothing", Flat, Build.Bind("c.toml", [])), Run(Name . " of a broken file", "[a", Build.Bind("c.toml", [Set("a", "x", 2)])), Run(Name . " of a file changed meanwhile", Flat, Build.Bind("c.toml", [Set("a", "x", 2)]), Map("same1", 0)), Run(Name . " without a namespace", "[p.a]`nx = 1`n[q]`ny = 1`n", Build.Bind("c.toml", [], ["p"]))
}
Good := Map("status", "ok", "kind", "rendered", "content", "c")
Finished(Changes*) => (Result := Good.Clone(), Changes.Length ? Result.Set(Changes*) : 0, Show(_TOML_FinalizeBuildResult(Result, 1, "s")))
Without(Name) => (Result := Good.Clone(), Result.Delete(Name), Show(_TOML_FinalizeBuildResult(Result, 1, "s")))
Story.One("finished", Finished), Story.One("finished as no map", () => Show(_TOML_FinalizeBuildResult(5, 1, "s")))
for Name in ["status", "kind", "content"]
	Story.One("finished without " . Name, Without.Bind(Name)), Story.One("finished with another " . Name, Finished.Bind(Name, 5)), Story.One("finished with a text for " . Name, Finished.Bind(Name, "x"))

; Reads, and what a read keeps when something else happens during it.
Read(Label, Text, Work, Said := 0) => Run(Label, Text, () => (_ParseTomlCache.Delete("c.toml"), Work()), Said)
Many := Chr(0xFEFF) . 'lost = 1`r`n[ s ] # c`r`n# note`r`n a = 1 # c`r`nb = [1, # one`r`n # none`r`n`r`n "]", 3] # end`r`n"" = [`r`n4`r`n]`r`n[[t]]`r`nc = true`r`nd = [`r`n5`r`n[next]`r`ne = "x"`r`nnot a pair`r`n[s]`r`na = 2`r`nz = [`r`n[1],`r`n'
Read("read", Many, () => ParseTomlFile("c.toml")), Read("read twice", Flat, () => (ParseTomlFile("c.toml"), ParseTomlFile("c.toml"))), Read("read fresh", Flat, () => TOML_ParseFreshFile("c.toml")), Read("read typed", Many, () => [TOML_ParseFreshFileTyped("c.toml", &Lost), Lost]), Read("read none", 0, () => ParseTomlFile("c.toml")), Read("read empty", "", () => ParseTomlFile("c.toml")), Read("read only a mark", Chr(0xFEFF), () => ParseTomlFile("c.toml"))
Read("read one section", Many, () => _ParseTomlFileImpl("c.toml", false, false, , , &Lost, (Name) => Name == "next")), Read("read a given text", 0, () => _ParseTomlFileImpl("c.toml", false, false, Many)), Read("read a given number", 0, () => _ParseTomlFileImpl("c.toml", false, false, 5)), Read("read a given text, kept", 0, () => _ParseTomlFileImpl("c.toml", false, true, Flat)), Read("read a given text beside a reader", Flat, () => (_ParseTomlFileImpl("c.toml", false, false, "x = 1"), ParseTomlFile("c.toml")))
Read("read typed through the cache", Flat, () => _ParseTomlFileImpl("c.toml", true, false, , true)), Read("read typed into the cache", Flat, () => _ParseTomlFileImpl("c.toml", false, true, , true)), Read("read a section through the cache", Flat, () => _ParseTomlFileImpl("c.toml", true, false, , , &Lost, (Name) => 1)), Read("read a section into the cache", Flat, () => _ParseTomlFileImpl("c.toml", false, true, , , &Lost, (Name) => 1))
Read("read locked", Flat, () => ParseTomlFile("c.toml"), Map("read1", Error("locked"))), Read("read gone meanwhile", Flat, () => ParseTomlFile("c.toml"), Map("read1", Error("gone"), "exists2", "")), Read("read after failures", Flat, () => (_TomlReadFailures["c.toml"] := 1, _TomlUnreadableFiles["c.toml"] := 1, ParseTomlFile("c.toml")))
Read("read a list whose text was cut", 0, () => _ParseTomlFileImpl("c.toml", false, false, '[a]`nx = ["a\`n[b]`ny = [1,`n2]`nz = 3')), Read("read a list whose text is cut by an empty line", 0, () => _ParseTomlFileImpl("c.toml", false, false, '[a]`nx = ["a`n`n# c`nb", []]`ny = [ ]'))
; A quote is « ° » here.
for Shape in ["°x°°y # z° # c", "°°°°a°°°° # c", "°°°a°°°°° # c", "'a''b # c' # d", "°° # c", "°a\° # b° # c", "'a\' # c"]
	Story.One("comment cut from " . StrReplace(Shape, "°", '"'), TOML_StripInlineComment.Bind(StrReplace(Shape, "°", '"')))
Meanwhile(What) {
	Change() {
		global _ParseTomlCache
		(What == "forgotten") ? _TOML_InvalidateParseCache("C.toml") : (What == "read again") ? _TOML_ParseCacheOwners()["c.toml"] := {key: "c.toml", cache: 0} : (What == "renewed") ? _ParseTomlCache := Map() : 0
		return Flat
	}
	Read("read, " . What . " meanwhile", Flat, () => (_TomlUnreadableFiles["c.toml"] := 1, ParseTomlFile("c.toml")), Map("read1", Change))
	Read("read locked, " . What . " meanwhile", Flat, () => ParseTomlFile("c.toml"), Map("read1", () => (Change(), [][1])))
	Story.One("owners after " . What, () => _TOML_ParseCacheOwners().Count), _TOML_ParseCacheOwners().Clear()
}
for What in ["forgotten", "read again", "renewed", "left alone"]
	Meanwhile(What)

; The locator of the configuration folder.
Paths(Label, Text, Said := 0, Every := false) => Run(Label, Text, () => ReadPathsToml("c.toml"), Said, Every)
Raw(Text, Encoding := "UTF-8") {
	Bytes := Buffer(StrPut(Text, Encoding) - (Encoding == "UTF-8" ? 1 : 2)), StrPut(Text, Bytes, Bytes.Size // (Encoding == "UTF-8" ? 1 : 2), Encoding)
	return Bytes
}
Paths("paths", Raw('ConfigDirPath = "C:/é/x" # c`n"other key" = "a"`nn = 5`n')), Paths("paths marked", Raw(Chr(0xFEFF) . 'a = "b"')), Paths("paths broken", Raw('a = "b"`nx')), Paths("paths locked", Raw('a = "b"'), Map("read1", Error("locked")))
Run("paths absent", 0, () => ReadPathsToml("C:\conf\c.toml"), , true), Run("paths made meanwhile", 0, () => ReadPathsToml("C:\conf\c.toml"), Map("exists2", "A", "read1", Raw('a = "won"'))), Run("paths made at the end", 0, () => ReadPathsToml("C:\conf\c.toml"), Map("create1", 0, "exists3", "A", "read1", Raw('a = "won"')))

; The files a killed writer left, by their age.
for Name, Age in Map("c.toml.1-1.tmp", 61, "c.toml.live-2.tmp", 90, "c.toml.3-1.tmp", 30, "c.toml.tmp", 900, "d.toml.1-1.tmp", 900, "c.toml.4-1.txt", 900)
	FileAppend("", A_Args[2] . "\" . Name), FileSetTime(DateAdd(A_Now, -Age, "Seconds"), A_Args[2] . "\" . Name)
Story.One("reap", () => _TOML_ReapStaleTemps(A_Args[2] . "\c.toml", StaleTempAgeMs())), Story.One("reap without a folder", () => _TOML_ReapStaleTemps("c.toml", 0)), Story.One("reap without a name", () => _TOML_ReapStaleTemps(A_Args[2] . "\", 0))
Matches(Text, Expected) => _TOML_StageMatches("c.toml", Expected, (Path) => Text)
Story.One("stage matches", () => Matches("a", "a")), Story.One("stage of another case", () => Matches("A", "a")), Story.One("stage of a number", () => Matches(1, "1")), Story.One("stage unread", () => _TOML_StageMatches("c.toml", "a", (*) => [][1])), Run("stage read as a file", Flat, () => _TOML_StageMatches("c.toml", Flat))
