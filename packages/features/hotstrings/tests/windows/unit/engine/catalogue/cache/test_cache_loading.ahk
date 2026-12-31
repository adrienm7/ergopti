; tests/unit/hotstrings/engine/catalogue/cache/test_cache_loading.ahk

; ==============================================================================
; MODULE: Starting From the Kept Hotstrings
; DESCRIPTION:
; The kept file is used only while every shipped file is the one it was made
; from. Otherwise the shipped files are read again. What is loaded is then
; counted by the menu and registered with the options of its section.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Same sources =======
; ===============================
; ===============================

; Runs Body(Root) on a shared folder of its own: an index, « rolls » with one
; hotstring « x », and « gone », which has no file. No cache is loaded.
_CLD_With(Body, Fakes*) {
	global _SharedDir, _HS_CACHE_ROWS, _HS_CACHE_LOADED, _GENERATED_HOTSTRINGS, HS_BUNDLED_CATEGORIES
	Saved := [_SharedDir, _HS_CACHE_ROWS, _HS_CACHE_LOADED, _GENERATED_HOTSTRINGS, HS_BUNDLED_CATEGORIES]
	Folder := _LCT_TempDir(), Root := Folder . "hotstrings\data\catalogue\"
	try {
		DirCreate(Root)
		FileAppend('[menu]`ncategories_order = ["gone", "rolls"]`n', Root . "_index.toml", "UTF-8-RAW")
		FileAppend("[[a]]`n" . _CRW_Entry("x") . _CRW_Entry("y") . "[[b.c]]`n" . _CRW_Entry("z"), Root . "rolls.toml", "UTF-8-RAW")
		_SharedDir := RTrim(Folder, "\"), _HS_CACHE_ROWS := Map(), _HS_CACHE_LOADED := false, _GENERATED_HOTSTRINGS := Map()
		return Fakes.Length ? _HUI_With(Fakes, () => Body.Call(Root)) : Body.Call(Root)
	} finally {
		_SharedDir := Saved[1], _HS_CACHE_ROWS := Saved[2], _HS_CACHE_LOADED := Saved[3], _GENERATED_HOTSTRINGS := Saved[4], HS_BUNDLED_CATEGORIES := Saved[5]
		DirDelete(Folder, true)
	}
}

_CLD_Matches() {
	Body(Root) {
		Rows := _HotstringsCacheBuildRows()
		Told := ""
		for Source in Rows.SourceInventory
			Told .= Source.category . " " . StrReplace(Source.path, Root) . " " . Source.present . " " . (Source.hash == "-" ? "-" : Source.hash == CryptoSha256(FileRead(Source.path, "UTF-8"))) . "; "
		AssertExact("gone gone.toml 0 -; rolls rolls.toml 1 1; ", Told)
		AssertExact(Root . "_index.toml " . CryptoSha256(FileRead(Root . "_index.toml", "UTF-8")), Rows.SourceIndex.path . " " . Rows.SourceIndex.hash)
		Same(Terminal := false) => _HotstringsCacheInventoryMatches(Rows, Terminal) ? 1 : 0
		AssertEqual("100", Same() . Same(true) . (_HotstringsCacheInventoryMatches(Rows) ? 1 : 0))
		Rows.SourceReceiptComplete := false
		AssertEqual(0, Same(true))
		Rows.SourceReceiptComplete := true
		AssertEqual("11", Same(true) . (_HotstringsCacheInventoryMatches(Rows) ? 1 : 0))
		Index := Rows.SourceIndex, Gone := Rows.SourceInventory[1], Rolls := Rows.SourceInventory[2], Other := CryptoSha256("other")
		for Row in [[Index, "hash", Other], [Index, "hash", "x"], [Index, "path", Root . "other.toml"], [Gone, "category", "Gone"], [Gone, "path", Root . "x.toml"], [Gone, "present", 1], [Gone, "present", "0"],
			[Gone, "hash", ""], [Gone, "hash", Other], [Rolls, "category", "roll"], [Rolls, "present", 0], [Rolls, "present", 2], [Rolls, "present", "1"], [Rolls, "hash", Other], [Rolls, "hash", "-"], [Rolls, "hash", "x"]] {
			Kept := Row[1].%Row[2]%
			Row[1].%Row[2]% := Row[3]
			AssertEqual(0, Same(), "change " . A_Index)
			Row[1].%Row[2]% := Kept
		}
		Index.path := StrUpper(StrReplace(Index.path, "\", "/")), Rolls.path := StrReplace(Rolls.path, "\", "/")
		AssertEqual(1, Same(), "one path has several spellings")
		Rows.SourceInventory.Push(Rolls), AssertEqual(0, Same()), Rows.SourceInventory.Pop()
		for Name in ["SourceIndex", "SourceInventory"] {
			Kept := Rows.%Name%
			Rows.DeleteProp(Name), AssertEqual(0, Same()), Rows.%Name% := Kept
		}
		AssertEqual(0, _HotstringsCacheInventoryMatches({ SourceIndex: Index, SourceInventory: Rows.SourceInventory }, false))
		Rows.SourceIndex := { hash: Index.hash }
		AssertEqual(0, Same(), "a receipt without its path proves nothing")
		Rows.SourceIndex := Index
		AssertEqual(1, Same())
		FileAppend("`n", Root . "rolls.toml", "UTF-8-RAW"), AssertEqual(0, Same(), "a shipped file changed")
		Rolls.hash := CryptoSha256(FileRead(Root . "rolls.toml", "UTF-8")), AssertEqual(1, Same())
		FileAppend("", Root . "gone.toml", "UTF-8-RAW"), AssertEqual(0, Same(), "a missing file came")
		FileDelete(Root . "gone.toml"), FileAppend("# more`n", Root . "_index.toml", "UTF-8-RAW")
		AssertEqual(0, Same(), "the list of files changed on the disk")
		_ParseTomlGroupConfig_InvalidatePath(Root . "_index.toml")
		AssertEqual(0, Same(), "and in memory")
	}
	_CLD_With(Body)
	Fresh(Root) {
		Path := Root . "generated_hotstrings.tsv"
		AssertEqual(0, _HotstringsCacheIsFresh(Path), "no file")
		_HotstringsCacheWriteTsv(Path, _HotstringsCacheBuildRows())
		AssertEqual(1, _HotstringsCacheIsFresh(Path))
		_ORL_Write(Root . "rolls.toml", "[[a]]`n" . _CRW_Entry("é★")), _HotstringsCacheWriteTsv(Path, _HotstringsCacheBuildRows())
		AssertEqual(1, _HotstringsCacheIsFresh(Path), "accents")
		FileAppend("x", Path, "UTF-8-RAW")
		AssertEqual(0, _HotstringsCacheIsFresh(Path))
	}
	_CLD_With(Fresh)
}
Test("kept hotstrings: they are used only with the files they came from (kept-hotstrings)", _CLD_Matches)

; When Windows cannot compute a proof, an empty one is never a match.
_CLD_NoProof() {
	Without(Content, Body) => _HUI_With([[CryptoSha256, (Text) => Text == Content ? "" : _CryptoSha256WithProvider(Text, _CryptoSha256Cng)]], Body)
	Body(Root) {
		Rows := _HotstringsCacheBuildRows(), Rolls := Rows.SourceInventory[2]
		Same() => _HotstringsCacheInventoryMatches(Rows, false) ? 1 : 0
		AssertEqual(1, Same())
		Kept := Rolls.hash, Rolls.hash := ""
		AssertEqual(0, Without(FileRead(Root . "rolls.toml", "UTF-8"), Same), "a shipped file")
		Rolls.hash := Kept, Rows.SourceIndex.hash := ""
		AssertEqual(0, Without(FileRead(Root . "_index.toml", "UTF-8"), Same), "the list of files")
	}
	_CLD_With(Body)
	Head := "# source-order-v2`n# index-v1`tC:\\i`t" . _CRW_HASH() . "`n"
	AssertExact("ValueError: Hotstring cache source receipt is incomplete.",
		Without(Head, () => _EXP_Answer(() => _HotstringsCacheReadTsv(Head . "# receipt-v1`t0`t0`t`n"))), "the kept file itself")
}
Test("kept hotstrings: a proof that cannot be computed proves nothing (kept-hotstrings)", _CLD_NoProof)





; ==============================
; ==============================
; ======= 2/ One loading =======
; ==============================
; ==============================

_CLD_Loads() {
	Logged := []
	Log(Level) => (Tag, Text, Values*) => Logged.Push(Level . " " . Tag . ": " . RegExReplace(Format(Text, Values*), "'[^']*\\", "'"))
	Fakes := [[LoggerWarn, Log("WARN")], [LoggerDone, Log("DONE")]]
	Body(Root) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS, _GENERATED_HOTSTRINGS
		Path := Root . "generated_hotstrings.tsv"
		Load(Expected) {
			global _HS_CACHE_LOADED, _HS_CACHE_ROWS, _GENERATED_HOTSTRINGS
			_HS_CACHE_LOADED := false, _HS_CACHE_ROWS := Map(), _GENERATED_HOTSTRINGS := Map("old", 1)
			HotstringsCacheEnsure()
			AssertExact(Expected, _PRS_Take(Logged))
			AssertExact("1 2 2 1", _HS_CACHE_LOADED . " " . _HS_CACHE_ROWS.Count . " " . _GENERATED_HOTSTRINGS.Count . " " . _GENERATED_HOTSTRINGS.Has("rolls.b.c"))
			AssertEqual(0, A_IsCritical)
		}
		Rebuilt := "DONE Hotstrings: Hotstring cache ready (2 section(s), rebuilt).", Fast := "DONE Hotstrings: Hotstring cache ready (2 section(s), fast)."
		Load(Rebuilt), AssertTrue(_HotstringsCacheIsFresh(Path)), Load(Fast)
		HotstringsCacheEnsure()
		AssertEqual(0, Logged.Length, "loaded once")
		_ORL_Write(Path, "x"), Load("WARN Hotstrings: Hotstring cache 'generated_hotstrings.tsv' unreadable (Hotstring cache source-order header is invalid.); rebuilding from TOML. | " . Rebuilt), Load(Fast)
		FileAppend("[[a]]`n" . _CRW_Entry("é"), Root . "rolls.toml", "UTF-8-RAW"), Load(Rebuilt), Load(Fast)
		AssertExact("é", _HS_CACHE_ROWS["rolls.a"][3][2])
		_ORL_Write(Path, _CRW_Closed("# source-order-v2`n# index-v1`t" . _HsCacheEscape(Root) . "`t" . _CRW_HASH() . "`n", 0, 0)), Load(Rebuilt)
	}
	_CLD_With(Body, Fakes*)
	Empty(Root) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS
		_ORL_Write(Root . "rolls.toml", "")
		loop 2 {
			_HS_CACHE_LOADED := false
			HotstringsCacheEnsure()
			AssertExact("DONE Hotstrings: Hotstring cache ready (0 section(s), rebuilt).", _PRS_Take(Logged), "a cache without a hotstring is made again")
		}
	}
	_CLD_With(Empty, Fakes*)
}
Test("kept hotstrings: the shipped files are read again only when needed (kept-hotstrings)", _CLD_Loads)

; A kept file that matches is loaded as it is: the shipped files are not read.
_CLD_KeptIsUsed() {
	Body(Root) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS
		HotstringsCacheEnsure()
		_HS_CACHE_LOADED := false
		Builds := []
		_HUI_With([[_HotstringsCacheBuildRows, _HUI_Note(Builds, "build")]], HotstringsCacheEnsure)
		AssertExact("0 1 1", Builds.Length . " " . _HS_CACHE_LOADED . " " . _HS_CACHE_ROWS.SourceReceiptComplete)
	}
	_CLD_With(Body, [LoggerDone, (*) => 0])
}
Test("kept hotstrings: a kept file that matches is not made again (kept-hotstrings)", _CLD_KeptIsUsed)

; Without a shared folder there is nothing to load yet, and no error.
_CLD_NoSharedFolder() {
	Body(Root) {
		global _SharedDir, _HS_CACHE_LOADED
		_SharedDir := unset
		AssertExact("", _EXP_Answer(HotstringsCacheEnsure))
		AssertEqual(0, _HS_CACHE_LOADED)
	}
	_CLD_With(Body)
}
Test("kept hotstrings: nothing is loaded before the shared folder is known (kept-hotstrings)", _CLD_NoSharedFolder)

; The rows of an earlier loading: they note whether a key could interrupt their
; replacement.
class _CLD_OldRows extends Map {
	static Interruptible := []
	__Delete() => _CLD_OldRows.Interruptible.Push(A_IsCritical ? 0 : 1)
}

_CLD_Unstable() {
	Builds := 0, Answers := []
	Build(*) {
		global _HS_CACHE_LOADED
		Builds += 1
		Rows := Map("rolls.a", [Builds])
		Rows.SourceOrderVersion := true
		return Rows
	}
	Fakes := [[_HotstringsCacheBuildRows, Build], [_HotstringsCacheWriteTsv, (*) => 0], [LoggerDone, (*) => 0]]
	Match(Rows, Terminal) => (AssertTrue(Terminal == false), Answers.RemoveAt(1))
	Body(Root) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS, _GENERATED_HOTSTRINGS
		_CLD_OldRows.Interruptible := []
		Answers.Push(0, 0), _GENERATED_HOTSTRINGS := Map("old", 1), _HS_CACHE_ROWS := _CLD_OldRows("old.a", [1])
		AssertExact("Error: Hotstring sources changed or could not be verified during cache initialization; no cache projection was published. Retry once the sources are stable.",
			_EXP_Answer(HotstringsCacheEnsure))
		AssertExact("2 0 0 0 0", Builds . " " . _HS_CACHE_LOADED . " " . _HS_CACHE_ROWS.Count . " " . _HS_CACHE_ROWS.SourceOrder.Length . " " . _GENERATED_HOTSTRINGS.Count)
		Answers.Push(0, 1), _HS_CACHE_ROWS := _CLD_OldRows("old.a", [1])
		HotstringsCacheEnsure()
		AssertExact("0 0", _HUI_Join(_CLD_OldRows.Interruptible, " "), "no key sees half of a change")
		AssertExact("4 1 4", Builds . " " . _HS_CACHE_LOADED . " " . _HS_CACHE_ROWS["rolls.a"][1], "one change during the reading is waited out")
	}
	_CLD_With(Body, [_HotstringsCacheInventoryMatches, Match], Fakes*)
	; A key pressed during the loading asks for it again.
	Again := ""
	Reenter(*) => (Again := _EXP_Answer(HotstringsCacheEnsure), Build())
	_CLD_With((Root) => HotstringsCacheEnsure(), [_HotstringsCacheInventoryMatches, (*) => 1], [_HotstringsCacheBuildRows, Reenter], [_HotstringsCacheWriteTsv, (*) => 0], [LoggerDone, (*) => 0])
	AssertExact("Error: Hotstring cache initialization is already in progress; retry after its owner completes.", Again)
}
Test("kept hotstrings: files that keep changing are not loaded (kept-hotstrings)", _CLD_Unstable)





; =========================================
; =========================================
; ======= 3/ Counted and registered =======
; =========================================
; =========================================

_CLD_Counts() {
	Body(Root) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS
		Count(Path := Root . "rolls.toml") {
			Found := HotstringsCacheSectionCounts(Path), Text := ""
			if !(Found is Map)
				return Found
			for Section, Total in Found
				Text .= Section . "=" . Total . " "
			return Text
		}
		_HS_CACHE_ROWS := _HotstringsCacheBuildRows()
		_HS_CACHE_ROWS["roll.a"] := [1], _HS_CACHE_ROWS["rollsx.a"] := [1]
		AssertExact("0", String(Count()), "nothing is loaded")
		_HS_CACHE_LOADED := true
		AssertExact("a=2 b.c=1 ", Count())
		AssertExact("a=2 b.c=1 ", Count(StrUpper(StrReplace(Root, "\", "/")) . "ROLLS.toml"))
		AssertExact("0 0", Count(Root . "gone.toml") . " " . Count(Root . "other.toml"))
		_HS_CACHE_ROWS.DeleteProp("SourceInventory")
		AssertExact("0", String(Count()))
		_HS_CACHE_ROWS := 0
		AssertExact("0", String(Count()))
	}
	_CLD_With(Body)
}
Test("kept hotstrings: the menu counts what was loaded (kept-hotstrings)", _CLD_Counts)

_CLD_Registers() {
	global ScriptInformation, _HS_CACHE_ROWS
	Seen := [], SavedInfo := ScriptInformation, SavedRows := _HS_CACHE_ROWS
	Note(CaseSensitive, Flags, Trigger, Output, Options) {
		Text := CaseSensitive . " " . Flags . " " . Trigger . " " . Output
		for Name, Value in Options
			Text .= " " . Name . "=" . Value
		Seen.Push(Text)
	}
	First := ["*", "a★", "★b", true, false, true, 7, "de,en"], Second := ["?", "off", "o", false, true, false, "", ""], Third := ["", "c", "d", false, true, false, "", ""], Short := ["", "e", "f", false, false, false], Seven := ["", "g", "h", false, false, false, 9]
	Fakes := [[HSE_RegisterFromTomlFlags, Note], [LanguageConflicts_IsDisabled, (Category, Section, Trigger) => Category . Section . Trigger == "rollsa.boff"]]
	Run(Expected, Args*) {
		Seen.Length := 0
		_HUI_With(Fakes, () => _HsCacheRegisterSection(Args*))
		AssertExact(Expected, _HUI_Join(Seen, "; "))
	}
	try {
		ScriptInformation := Map("MagicKey", "j"), _HS_CACHE_ROWS := Map("rolls.a.b", [First, Second, Third], "bare", [Short], "seven", [Seven])
		Mask := LanguageConflicts_TagMask(["de", "en"])
		AssertTrue(Mask > 0)
		Extra := Map("OnlyText", 0, "Priority", 99)
		Run("1 * aj jb Category=rolls ConflictMask=" . Mask . " FinalResult=1 IsRepeat=0 OnlyText=0 Priority=7 Section=a.b SourceTrigger=a★ TimeActivationSeconds=2; "
			. "0  c d Category=rolls FinalResult=0 IsRepeat=1 OnlyText=0 Priority=33 Section=a.b SourceTrigger=c TimeActivationSeconds=2", "rolls.a.b", { TimeActivationSeconds: 2 }, Extra, 33)
		AssertEqual(2, Extra.Count, "the caller's options are left as they were")
		Run("0  e f Category=bare FinalResult=0 IsRepeat=0 Priority=" . HSE_PRIORITY_COMMON . " Section= SourceTrigger=e TimeActivationSeconds=0", "bare", {}, 0)
		Run("0  e f Category=bare FinalResult=0 IsRepeat=0 Priority=0 Section= SourceTrigger=e TimeActivationSeconds=0", "bare", {}, "", 0)
		Run("0  g h Category=seven FinalResult=0 IsRepeat=0 Priority=9 Section= SourceTrigger=g TimeActivationSeconds=0", "seven", {}, 0)
		Run("", "none", {}, 0)
		Seen.Length := 0
		_HUI_With(Fakes, () => _HsCacheRegisterRows("bare", [Short], {}, 0))
		AssertExact("0  e f Category=bare FinalResult=0 IsRepeat=0 Priority=" . HSE_PRIORITY_COMMON . " Section= SourceTrigger=e TimeActivationSeconds=0",
			_HUI_Join(Seen, "; "), "rows given no priority take the common one")
	} finally ScriptInformation := SavedInfo, _HS_CACHE_ROWS := SavedRows
}
Test("kept hotstrings: each one is registered with its section's options (kept-hotstrings)", _CLD_Registers)

; Read before the boot knows where the shipped files are, or by two callers at once.
_CLD_TooEarly() {
	Body(Root) {
		global _SharedDir, _HS_CACHE_LOADED, _HS_CACHE_ROWS
		Shared := _SharedDir
		_SharedDir := unset
		try HotstringsCacheEnsure()
		finally _SharedDir := Shared
		AssertExact("0 0", _HS_CACHE_LOADED . " " . _HS_CACHE_ROWS.Count, "nothing is taken for loaded")
		; Another thread loads them between the question and the lock.
		Locked(This, Args*) {
			global _HS_CACHE_LOADED := true
			return (Func.Prototype.Call)(Critical, Args*)
		}
		Builds := []
		_HUI_With([[_HotstringsCacheBuildRows, _HUI_Note(Builds, "build")]],
			() => _EXP_WithPorts(Map(Critical, Locked), HotstringsCacheEnsure))
		AssertExact(0, Builds.Length, "they are not loaded a second time")
		AssertEqual(0, A_IsCritical)
	}
	_CLD_With(Body)
}
Test("kept hotstrings: nothing is loaded too early or twice (kept-hotstrings)", _CLD_TooEarly)
