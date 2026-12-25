; tests/unit/core/text/toml/read_write_rules/test_flat_reader_rules.ahk

; ==============================================================================
; MODULE: Flat TOML Reader Rules
; DESCRIPTION:
; What the flat reader returns for each line shape, what it keeps in its cache,
; and how the accessors above it answer an absent or malformed entry.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TFRB_Flat(Text, Typed := false, Filter := 0) {
	Sections := _ParseTomlFileImpl("flat-rules", false, false, Text, Typed, &Discarded, Filter)
	return _TLSB_Show(Sections) . " " . Discarded
}

_TFRB_Lines() {
	_TLSB_Rows(_TFRB_Flat, [
		["s:{} 0", ""], ["s:{} 0", Chr(0xFEFF)], ["s:{} 0", "x = 1`n# c`n`n"],
		["s:{a={x=i:1|y=s:s}|b.c={z=i:1}} 0", '[a]`r`nx = 1`r`ny = "s" # c`r`n[b.c]`r`nz=true'],
		["s:{a={x=i:1}} 0", Chr(0xFEFF) . "[a]`nx = 1"], ["s:{a={x=i:2}} 0", "[a] # c`njunk`n#x = 1`n x = 2"],
		["s:{a={x=i:1}} 0", "[[a]]`nx = 1"], ["s:{a={}} 0", "[ a ]"],
		["s:{a={x=i:1|y=i:2}|b={}} 0", "[a]`nx=1`n[b]`n[a]`ny=2"], ["s:{A={x=i:1}|a={x=i:2}} 0", "[A]`nx=1`n[a]`nx=2"],
		["s:{a={a.b=i:1|c d=i:2}} 0", "[a]`n" . '"' . "a.b" . '"' . " = 1`n'c d' = 2"], ["s:{a={x=s:}} 0", "[a]`nx ="],
		["s:{a={x=i:2}} 0", "[a]`nx = 1`nx = 2"], ["s:{a={x=s:b = c}} 0", "[a]`nx = b = c"],
		["s:{a={x=bool:1|y=i:1}} 0", "[a]`nx = true`ny = 1", true]])
}
Test("toml flat reader: each line shape lands on its section and key", _TFRB_Lines)

_TFRB_MultilineArrays() {
	_TLSB_Rows(_TFRB_Flat, [
		["s:{a={x=[i:1|i:2]|y=i:3}} 0", "[a]`nx = [`n 1, # one`n`n # none`n 2`n]`ny = 3"],
		['s:{a={x=[s:]|s:b]|y=i:1}} 0', '[a]`nx = ["]",`n"b"]`ny = 1'],
		["s:{a={x=[[i:1|i:2]|[i:3]]}} 0", "[a]`nx = [[1,`n2],`n[3]]"],
		["s:{a={x=[bool:1]}} 0", "[a]`nx = [`ntrue]", true],
		["s:{a={x=[i:1]|y=i:2}} 0", "[a]`nx = [1]`ny = 2"],
		["s:{a={}|b={y=i:2}} 1", "[a]`nx = [`n1,`n[b] # c`ny = 2"],
		["s:{a={y=i:2|z=i:0}|b={}} 1", "[a]`nz = 0`n[b]`nx = [`n[a]`ny = 2"],
		["s:{a={}} 1", "[a]`nx = [`n1,"], ["s:{a={}|b={}} 2", "[a]`nx = [`n[b]`ny = ["]])
	EofLines := _TFRB_Logged("TomlParse", () => _TFRB_Flat("[a]`nx = [1,"))
	AssertEqual(1, EofLines.Length)
	AssertContains(EofLines[1], "Unterminated multi-line array for key 'x' reached EOF in [a]")
	Lost := _TFRB_Logged("TomlParse", () => _TFRB_Flat("[a]`nx = [1,`n[b]`ny = 1"))
	AssertEqual(1, Lost.Length)
	AssertContains(Lost[1], "Unterminated multi-line array for key 'x' in [a]")
}
Test("toml flat reader: a multi-line array ends at its bracket, a section header or the file end", _TFRB_MultilineArrays)

_TFRB_FilteredSections() {
	Keep := (Section) => Section == "keep"
	_TLSB_Rows(_TFRB_Flat, [
		["s:{keep={x=i:1}|skip={}} 0", "[keep]`nx = 1`n[skip]`ny = 2`nz = [1]`nw = [`n2`n]", false, Keep],
		["s:{keep={y=i:1}|skip={}} 1", "[skip]`nx = [`n1`n[keep]`ny = 1", false, Keep],
		["s:{keep={}|skip={}} 1", "[keep]`nx = [`n1`n[skip]`ny = 1`nz = [1`n]", false, Keep]])
	Text := "[keep]`nx = 1`ny = [`n1]`n[skip]`nz = 2`nw = [`n1]"
	AssertEqual(2, _TFRB_Counted(() => _TFRB_Flat(Text, false, Keep))["toml.flat_values"], "only decoded values count")
	AssertEqual(4, _TFRB_Counted(() => _TFRB_Flat(Text))["toml.flat_values"])
}
Test("toml flat reader: a section filter skips values and keeps the line state", _TFRB_FilteredSections)

_TFRB_ReaderContracts() {
	Typed := "ValueError: Writer Boolean sentinels cannot use the reader cache"
	Filtered := "ValueError: A section-filtered parse cannot use the reader cache"
	Filter := (Section) => true
	_TLSB_Rows((Use, Store, Preserve, Kept) => _ParseTomlFileImpl("flat-rules", Use, Store, "[a]", Preserve, , Kept), [
		[Typed, true, false, true, 0], [Typed, false, true, true, 0],
		[Filtered, true, false, false, Filter], [Filtered, false, true, false, Filter],
		["{a={}}", false, false, true, Filter]])
	AssertEqual("{}", _TLSB_Show(_ParseTomlFileImpl("flat-rules", false, false, 5)), "a non-text image holds no section")
}
Test("toml flat reader: typed and filtered parses never touch the shared cache", _TFRB_ReaderContracts)

_TFRB_CacheIdentity(Folder) {
	global _ParseTomlCache
	Path := Folder . "\a.toml"
	FileAppend("[a]`nx = true`ny = [", Path, "UTF-8-RAW")
	Phase := PhaseStats().Figures("toml.parse"), Before := Phase ? Phase.N : 0
	First := ParseTomlFile(Path)
	AssertEqual("{a={x=i:1}}", _TLSB_Show(First))
	AssertTrue(ParseTomlFile(Path) == First, "a second read answers the cached object")
	Fresh := TOML_ParseFreshFile(Path)
	AssertEqual("{a={x=i:1}}", _TLSB_Show(Fresh))
	AssertFalse(Fresh == First, "a fresh read is a new object")
	AssertTrue(_ParseTomlCache[Path] == First, "a fresh read leaves the cache alone")
	AssertEqual(Before + 3, PhaseStats().Figures("toml.parse").N, "each public parse is timed")
	AssertEqual("{a={x=bool:1}}", _TLSB_Show(TOML_ParseFreshFileTyped(Path, &Discarded)))
	AssertEqual(1, Discarded)
	AssertTrue(_ParseTomlCache[Path] == First)
	AssertFalse(_TOML_ParseCacheOwners().Has(_TOML_WriteRefusalKey(Path)), "a finished read keeps no admission")
	_TOML_InvalidateParseCache(Path)
	AssertFalse(_ParseTomlCache.Has(Path))
	AssertFalse(ParseTomlFile(Path) == First, "an invalidated path is read again")
}
Test("toml flat reader: only ParseTomlFile owns the cached object", () => _TFRB_InFolder(_TFRB_CacheIdentity))

; The parser's own warning is the moment another reader can act: each callback
; runs there, once, while the outer parse has not published yet.
_TFRB_Superseded(Folder) {
	global _ParseTomlCache
	Path := Folder . "\a.toml", Text := "[a]`nx = ["
	FileAppend(Text, Path, "UTF-8-RAW")
	During(Callback) {
		Ran := false
		Once() {
			if Ran
				return
			Ran := true
			Callback()
		}
		Older := 0
		Read() {
			Older := ParseTomlFile(Path)
		}
		_TFRB_Logged("TomlParse", Read, Once)
		AssertTrue(Ran, "the callback ran inside the outer parse")
		AssertEqual("{a={}}", _TLSB_Show(Older), "the outer parse still answers its own image")
		return Older
	}
	Older := During(() => 0)
	AssertTrue(_ParseTomlCache[Path] == Older, "an undisturbed parse publishes")
	_TOML_InvalidateParseCache(Path)
	During(() => _TOML_InvalidateParseCache(Path))
	AssertFalse(_ParseTomlCache.Has(Path), "an invalidation during the parse wins")
	During(() => TOML_ParseFreshFile(Path))
	AssertFalse(_ParseTomlCache.Has(Path), "a newer read of the file wins")
	Older := During(() => _ParseTomlFileImpl(Path, false, false, Text))
	AssertTrue(_ParseTomlCache[Path] == Older, "parsing supplied text revokes nothing")
	_TOML_InvalidateParseCache(Path)
	Saved := _ParseTomlCache
	Replace() {
		global _ParseTomlCache
		_ParseTomlCache := Map()
	}
	try {
		During(Replace)
		AssertEqual(0, _ParseTomlCache.Count, "a replaced cache receives nothing")
		AssertFalse(Saved.Has(Path))
	} finally _ParseTomlCache := Saved
}
Test("toml flat reader: a superseded parse answers but does not publish", () => _TFRB_InFolder(_TFRB_Superseded))

_TFRB_Unreadable(Folder) {
	; A folder exists and can never be read as a file.
	global _ParseTomlCache
	Missing := Folder . "\none.toml", Path := Folder . "\folder"
	DirCreate(Path)
	AssertEqual("{}", _TLSB_Show(ParseTomlFile(Missing)))
	AssertFalse(TOML_ReadFailed(Missing))
	AssertFalse(_ParseTomlCache.Has(Missing), "an absent file is not cached")
	Lines := _TFRB_Logged("TomlParse", () => AssertEqual("{}", _TLSB_Show(ParseTomlFile(Path))))
	AssertEqual(1, Lines.Length, "the failure is reported once")
	AssertContains(Lines[1], "Cannot read '" . Path . "'")
	AssertTrue(TOML_ReadFailed(Path))
	AssertTrue(TOML_UnreadableFile(Path))
	AssertFalse(_ParseTomlCache.Has(Path), "a failed read is not cached")
	_ParseTomlFileImpl(Path, false, false, "[a]")
	AssertFalse(TOML_ReadFailed(Path), "the per-parse mark covers one parse")
	DirDelete(Path)
	FileAppend("[a]", Path, "UTF-8-RAW")
	AssertEqual("{a={}}", _TLSB_Show(ParseTomlFile(Path)))
	AssertFalse(TOML_UnreadableFile(Path), "a real read clears the lasting mark")
}
Test("toml flat reader: an unreadable file is marked, an absent one is not", () => _TFRB_InFolder(_TFRB_Unreadable))

_TFRB_ParseCacheAdmission() {
	global _ParseTomlCache
	Owners := _TOML_ParseCacheOwners()
	AssertTrue(_TOML_ParseCacheReadCurrent(0), "a parse without an admission is always current")
	Owner := { key: "toml-rules-admission", cache: _ParseTomlCache }
	AssertFalse(_TOML_ParseCacheReadCurrent(Owner), "an unregistered admission is not current")
	try {
		Owners[Owner.key] := Owner
		AssertTrue(_TOML_ParseCacheReadCurrent(Owner))
		AssertFalse(_TOML_ParseCacheReadCurrent({ key: Owner.key, cache: _ParseTomlCache }))
		Owner.cache := Map()
		AssertFalse(_TOML_ParseCacheReadCurrent(Owner), "an admission belongs to the cache it saw")
	} finally Owners.Delete("toml-rules-admission")
}
Test("toml flat reader: an admission is current only for its own cache and key", _TFRB_ParseCacheAdmission)

_TFRB_SingleKeyRead(Folder) {
	Path := Folder . "\a.toml"
	FileAppend('[001]`nx = "1"`ny = false', Path, "UTF-8-RAW")
	_TLSB_Rows(TOML_Read, [["s:1", Path, "001", "x"], ["i:0", Path, "001", "y", "d"], ["s:", Path, "001", "z"],
		["s:d", Path, "001", "z", "d"], ["s:d", Path, "1", "x", "d"], ["s:d", Path . "x", "001", "x", "d"]])
}
Test("toml single key: a present value keeps its type and an absent one answers the default",
	() => _TFRB_InFolder(_TFRB_SingleKeyRead))

_TFRB_CacheAccessors() {
	Cache := Map("s", Map("one", 1, "text", " TRUE ", "no", 0, "word", "yes", "two", 2, "list", [1], "digit", "1"), "flat", 5)
	_TLSB_Rows(IniCacheGet, [["i:1", Cache, "s", "one"], ["s:_", Cache, "s", "none"], ["s:_", Cache, "none", "one"],
		["s:_", Cache, "flat", "one"], ["s:_", 5, "s", "one"], ["i:9", Cache, "s", "none", 9], ["i:9", 5, "s", "x", 9],
		["i:9", Cache, "flat", "x", 9]])
	_TLSB_Rows(TomlCacheBool, [["i:1", Cache, "s", "one"], ["i:1", Cache, "s", "text"], ["i:0", Cache, "s", "no"],
		["i:0", Cache, "s", "word"], ["i:0", Cache, "s", "two"], ["i:0", Cache, "s", "list"], ["i:1", Cache, "s", "digit"],
		["i:0", Cache, "s", "none"], ["i:0", Cache, "none", "one"]])
}
Test("toml cache accessors: absent, scalar and foreign shapes answer the default", _TFRB_CacheAccessors)

_TFRB_PathsLocator(Folder) {
	Path := Folder . "\new\deep\paths.toml"
	AssertEqual("{}", _TLSB_Show(ReadPathsToml(Path)), "a first run overrides nothing")
	Default := StrReplace(AppFoldersDefaultConfigDir(), "\", "/")
	Generated := FileRead(Path, "UTF-8")
	; The name the first line gives the program is not this test's subject.
	AssertEqual(1, RegExMatch(Generated, "^# Custom paths — auto-generated by \w+\.\r\n", &Title))
	AssertEqual("# Edit this file to point to your personal configuration folder.`r`n"
		. "# If absent or commented out, files are looked up in: " . Default . "`r`n`r`n"
		. '# ConfigDirPath = "' . Default . '"`r`n', SubStr(Generated, Title.Len + 1))
	AssertEqual(0xEF, NumGet(FileRead(Path, "RAW"), 0, "UChar"), "the generated file opens with a byte order mark")
	AssertEqual("{}", _TLSB_Show(ReadPathsToml(Path)), "the generated file sets nothing")
	Written := Folder . "\paths.toml"
	FileAppend('ConfigDirPath = "D:/é/b" # c`ncount = 3`n"a.b" = ' . "'x\y'", Written, "UTF-8-RAW")
	AssertEqual("{ConfigDirPath=s:D:\é\b|a.b=s:x\y}", _TLSB_Show(ReadPathsToml(Written)), "only texts, as Windows paths")
	Broken := Folder . "\broken.toml", Bytes := Buffer(1, 0xE9)
	FileAppend(Bytes, Broken, "RAW")
	Lines := _TFRB_Logged("TomlPaths", () => AssertEqual("{}", _TLSB_Show(ReadPathsToml(Broken))))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "Cannot read '" . Broken . "'")
	Blocked := Written . "\paths.toml"
	AssertEqual("{}", _TLSB_Show(ReadPathsToml(Blocked)), "a locator that cannot be created overrides nothing")
}
Test("toml paths locator: a missing file is generated, a real one is decoded as TOML",
	() => _TFRB_InFolder(_TFRB_PathsLocator))
