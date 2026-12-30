; tests/unit/settings/engine/migration/test_legacy_folder_paths_rewrite.ahk

; ==============================================================================
; MODULE: Legacy Folder paths.toml Rewrite (Windows)
; DESCRIPTION:
; The strings the legacy folder migration reads and writes in paths.toml, the
; new value of each locator, the refusals that leave the file byte for byte as
; it was, and the configuration moving back when the file cannot follow.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk

; Runs Body(Root) on a private folder.
_LFP_WithDir(Body) {
	static Seq := 0
	Seq += 1
	Root := TestLongTemp() . "\driver_test_legacy_rewrite_" . A_TickCount . "_" . Seq
	DirCreate(Root)
	SavedGate := FSWriteGate.Fn
	try Body(Root)
	finally {
		FSWriteGate.Fn := SavedGate
		DirDelete(Root, true)
	}
}

_LFP_Read(Path) {
	return FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "<absent>"
}

_LFP_Rules() {
	return [Map("key", "ConfigDirPath", "old", ["C:\old"], "new", "C:\new")]
}

; "value|kind|after" of the TOML string at the start of Text, or "refused".
_LFP_Parse(Text) {
	if !LegacyFolderReadTomlString(Text, 1, &Value, &After, &Kind)
		return "refused"
	return Value . "|" . Kind . "|" . After
}





; ================================
; ================================
; ======= 1/ TOML strings ========
; ================================
; ================================

_LFP_ReadsEveryStringForm() {
	AssertEqual("a\b|literal|6", _LFP_Parse("'a\b' # x"), "a literal string keeps its backslash")
	AssertEqual("|literal|3", _LFP_Parse("''"))
	AssertEqual("|basic|3", _LFP_Parse('""'))
	AssertEqual("ab|basic|5", _LFP_Parse('"ab" tail'))
	for Escaped, Code in Map("b", 8, "t", 9, "n", 10, "f", 12, "r", 13, '"', 34, "\", 92)
		AssertEqual("x" . Chr(Code) . "y|basic|7", _LFP_Parse('"x\' . Escaped . 'y"'), "escape " . Escaped)
	AssertEqual("A" . "B|basic|10", _LFP_Parse('"\u0041B"'))
	AssertEqual(Chr(0x1F600) . "|basic|13", _LFP_Parse('"\U0001F600"'))
	AssertEqual(Chr(0xD7FF) . "|basic|9", _LFP_Parse('"\uD7FF"'), "just below the surrogates")
	AssertEqual(Chr(0xE000) . "|basic|9", _LFP_Parse('"\uE000"'), "just above the surrogates")
	AssertEqual(Chr(0x10FFFF) . "|basic|13", _LFP_Parse('"\U0010FFFF"'), "the last code point")
}
Test("legacy paths.toml: every TOML string form is decoded", _LFP_ReadsEveryStringForm)

_LFP_RefusesInvalidStrings() {
	for Text in ["plain", "", "'open", '"open', '"end\', '"\x41"', '"\u004"', '"\u00G1"', '"\U0041"',
		'"\uD800"', '"\uDFFF"', '"\U00110000"']
		AssertEqual("refused", _LFP_Parse(Text), "refused: " . Text)
}
Test("legacy paths.toml: a string the boot reader refuses is not read", _LFP_RefusesInvalidStrings)

_LFP_SpellsBackWhatItRead() {
	AssertEqual("'C:\a b'", LegacyFolderSpellTomlString("C:\a b", "literal"))
	AssertEqual('"C:\\a"', LegacyFolderSpellTomlString("C:\a", "basic"))
	AssertEqual('"it' . "'" . 's"', LegacyFolderSpellTomlString("it's", "literal"), "a quote forces a basic string")
	AssertEqual('"a\tb"', LegacyFolderSpellTomlString("a`tb", "literal"), "so does a control character")
	AssertEqual('"a\u007Fb"', LegacyFolderSpellTomlString("a" . Chr(0x7F) . "b", "literal"), "and DEL")
	AssertEqual('"\b\t\n\f\r\"\\"', LegacyFolderSpellTomlString(Chr(8) . Chr(9) . Chr(10) . Chr(12) . Chr(13) . '"\', "basic"))
	AssertEqual('"\u0001\u001F ~é"', LegacyFolderSpellTomlString(Chr(1) . Chr(0x1F) . " ~é", "basic"))
}
Test("legacy paths.toml: a value is spelled so that it reads back unchanged", _LFP_SpellsBackWhatItRead)

_LFP_SplitsAnAssignmentLine() {
	Parts := LegacyFolderParseAssignment("`t " . "'My Key'  =   'v' # note")
	AssertEqual("`t |My Key|'My Key'|  =   |v|literal| # note", Parts["indent"] . "|" . Parts["key"] . "|"
		. Parts["key_text"] . "|" . Parts["spacing"] . "|" . Parts["value"] . "|" . Parts["kind"] . "|" . Parts["rest"])
	Parts := LegacyFolderParseAssignment('a-b_1="x"`r')
	AssertEqual("|a-b_1|a-b_1|=|x|basic|`r", Parts["indent"] . "|" . Parts["key"] . "|" . Parts["key_text"] . "|"
		. Parts["spacing"] . "|" . Parts["value"] . "|" . Parts["kind"] . "|" . Parts["rest"])
	for Line in ["", "# ConfigDirPath = 'x'", "[section]", "key 'v'", "key = 3", "key = ", "'open = 'v'", "= 'v'"]
		AssertFalse(IsObject(LegacyFolderParseAssignment(Line)), "not an assignment: " . Line)
}
Test("legacy paths.toml: a line is split into its parts or refused whole", _LFP_SplitsAnAssignmentLine)

_LFP_ReadsTheFirstValueOfAKey() {
	Text := "# x`nOther = 'o'`nconfigdirpath = 'lower'`nConfigDirPath = 'one'`nConfigDirPath = 'two'`n"
	AssertEqual("one", LegacyFolderPathsValue(Text, "ConfigDirPath"), "keys are case-sensitive, the first wins")
	AssertEqual("", LegacyFolderPathsValue(Text, "LogsDirPath"))
}
Test("legacy paths.toml: the value of a key is its first assignment", _LFP_ReadsTheFirstValueOfAKey)





; ====================================
; ====================================
; ======= 2/ Rebased locators ========
; ====================================
; ====================================

_LFP_RebasesOnlyTheOldFolderAndBelow() {
	Rule := Map("old", ["C:\Data\Old\", "D:/first"], "new", "E:\New\")
	AssertEqual("E:\New", LegacyFolderRebased("c:\data\OLD", Rule), "case is ignored")
	AssertEqual("E:\New\", LegacyFolderRebased("C:\Data\Old\", Rule), "a trailing separator is kept")
	AssertEqual("E:/New//", LegacyFolderRebased("C:/Data/Old//", Rule), "in the value's own style")
	AssertEqual("E:\New\sub\x", LegacyFolderRebased("C:\Data\Old\sub\x", Rule))
	AssertEqual("E:/New", LegacyFolderRebased("D:/first", Rule), "a second old form")
	for Kept in ["", "C:\Data\Older", "C:\Data\Ol", "C:\Data", "X:\C:\Data\Old"]
		AssertEqual("", LegacyFolderRebased(Kept, Rule), "not the old folder: " . Kept)
	Rule["under"] := "F:\Went"
	AssertEqual("F:\Went\a", LegacyFolderRebased("C:\Data\Old\a", Rule), "below follows where the folder went")
	AssertEqual("E:\New", LegacyFolderRebased("C:\Data\Old", Rule), "the folder itself becomes the new one")
	AssertEqual("", LegacyFolderRebased("\x", Map("old", [""], "new", "E:\New")), "an empty old folder names nothing")
}
Test("legacy paths.toml: only the old folder and what is below it are rebased", _LFP_RebasesOnlyTheOldFolderAndBelow)

_LFP_RenamesOnlyAFolderNamedLikeTheOldOne() {
	Renamed := Map("from", "Old", "to", "New")
	AssertEqual("C:\u\New", LegacyFolderRenamedFolder("C:\u\Old", Renamed))
	AssertEqual("C:\u\New", LegacyFolderRenamedFolder("C:\u\old\new", Renamed), "the appended subfolder goes too")
	AssertEqual("", LegacyFolderRenamedFolder("C:\u\Other", Renamed))
	AssertEqual("", LegacyFolderRenamedFolder("C:\u\Old\Other", Renamed))
	AssertEqual("", LegacyFolderRenamedFolder("C:\u\New", Renamed), "already renamed")
	AssertEqual("", LegacyFolderRenamedFolder("Old", Renamed), "a bare name has no parent to keep")
	Rule := Map("old", ["C:\gone"], "new", "C:\n", "renamed", Renamed)
	AssertEqual("D:/u/New/", LegacyFolderRebased("D:/u/Old/", Rule))
	AssertEqual("", LegacyFolderRebased("D:\u\Other", Rule))
	AssertEqual("C:\n", LegacyFolderRebased("C:\gone", Rule), "the old default rule comes first")
}
Test("legacy paths.toml: a chosen folder is renamed only when it bears the old name", _LFP_RenamesOnlyAFolderNamedLikeTheOldOne)

_LFP_RewritesOnlyTheNamedLines() {
	Text := "# head`r`n  ConfigDirPath = 'C:\old' # keep`r`nconfigdirpath = 'C:\old'`r`nOther = 'C:\old'`r`n"
	AssertEqual("# head`r`n  ConfigDirPath = 'C:\new' # keep`r`nconfigdirpath = 'C:\old'`r`nOther = 'C:\old'`r`n",
		LegacyFolderRewritePathsText(Text, _LFP_Rules()), "comments, endings and other keys stay")
	AssertEqual("", LegacyFolderRewritePathsText("ConfigDirPath = 'C:\kept'", _LFP_Rules()))
	Same := [Map("key", "ConfigDirPath", "old", ["C:\old"], "new", "C:\old")]
	AssertEqual("", LegacyFolderRewritePathsText("ConfigDirPath = 'C:\old'", Same), "no change is no rewrite")
	Two := [Map("key", "ConfigDirPath", "old", ["C:\x"], "new", "C:\y"), _LFP_Rules()[1],
		Map("key", "ConfigDirPath", "old", ["C:\old"], "new", "C:\third")]
	AssertEqual("ConfigDirPath = 'C:\new'", LegacyFolderRewritePathsText("ConfigDirPath = 'C:\old'", Two),
		"the first rule that names the value decides")
}
Test("legacy paths.toml: only a line a rule names changes", _LFP_RewritesOnlyTheNamedLines)

_LFP_SettlesRulesFromTheOutcome() {
	Report := Map("moved", [Map("from", "C:\a", "to", "C:\na")], "backed_up", [Map("from", "C:\b", "to", "C:\bak\b")],
		"kept", [Map("from", "C:\c", "to", "C:\nc", "reason", "rename_failed")])
	Renamed := Map("from", "o", "to", "n")
	Rules := [Map("key", "K", "old", ["C:\a"], "new", "C:\n", "source", "c:/A/", "renamed", Renamed),
		Map("key", "K", "old", ["C:\b"], "new", "C:\n", "source", "C:\b"),
		Map("key", "K", "old", ["C:\c"], "new", "C:\n", "source", "C:\c"),
		Map("key", "K", "old", ["C:\d"], "new", "C:\n", "source", "C:\d"),
		Map("key", "K", "old", ["C:\e"], "new", "C:\n")]
	Settled := LegacyFolderSettleRewrites(Rules, Report)
	AssertEqual(4, Settled.Length, "the rule of a folder that stayed is dropped")
	AssertEqual("C:\a|C:\na", Settled[1]["old"][1] . "|" . Settled[1]["under"])
	AssertTrue(Settled[1]["renamed"] == Renamed)
	AssertEqual("C:\b|C:\bak\b", Settled[2]["old"][1] . "|" . Settled[2]["under"], "a backed-up folder too")
	AssertFalse(Settled[2].Has("renamed"))
	AssertTrue(Settled[3] == Rules[4] && Settled[4] == Rules[5], "an unmoved source leaves its rule as it was")
	Kind := "?"
	AssertEqual("", LegacyFolderOutcomeOf(Report, "C:\zz", &Kind))
	AssertEqual("", Kind)
	AssertEqual("C:\nc", LegacyFolderOutcomeOf(Report, "C:\C\", &Kind)["to"])
	AssertEqual("kept", Kind)
}
Test("legacy paths.toml: each locator follows what happened to its folder", _LFP_SettlesRulesFromTheOutcome)
