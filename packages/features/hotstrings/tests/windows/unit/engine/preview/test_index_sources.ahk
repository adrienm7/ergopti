; tests/unit/hotstrings/engine/preview/test_index_sources.ahk

; ==============================================================================
; MODULE: Sources of the Trigger Index
; DESCRIPTION:
; How the index of triggers reads its files: line ends, comments, exact
; spellings, files that are gone, folders that are refused, and the magic key
; when the user set none.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with every warning written in the returned list instead of the log.
_HIS_Warnings(Body) {
	Warnings := []
	_HUI_With([[LoggerWarn, (Module, Words, Values*) => Warnings.Push(Module . ": " . Format(Words, Values*))]], Body)
	return Warnings
}

; One written entry whose trigger keeps the case the file gives it.
_HIS_Strict(Trigger, Output) {
	return '"' . Trigger . '" = { output = "' . Output . '", is_case_sensitive = false, is_case_sensitive_strict = true }`n'
}





; =========================================
; =========================================
; ======= 1/ What a file is read as =======
; =========================================
; =========================================

; The same entries in both kinds of file: lines ended as Windows does, indented,
; an entry turned into a comment, and one that is strict about its case.
_HIS_Lines() {
	Source := StrReplace("[[s]]`n`t" . _HIR_Row("ab1", "x") . " `n# " . _HIR_Row("no1", "x") . "  " . _HIS_Strict("cdE", "y"), "`n", "`r`n")
	_HIR_With(Source, Body)
	Body(Path) {
		global HSE_PRIORITY_PACKAGE
		Rolls := HotstringsResolve("rolls", "s").Priority
		for Kind, Priority in Map("category", Rolls, "pack", HSE_PRIORITY_PACKAGE) {
			Index := Map()
			Index.CaseSense := "On"
			Count := Kind == "pack" ? _RegisterExtPackTriggers(Path, "pack", Index, Map()) : _RegisterCategoryTriggers("rolls", Index, Map(), Path)
			AssertEqual(2, Count, "a commented entry is none")
			AssertExact("ab1:ab1>x@" . Priority . " | cdE:cdE>y@" . Priority, _HIR_Shown(Index), "each entry in its own spelling only")
		}
	}
}
Test("trigger sources: line ends, indents and comments change no entry (index-sources)", _HIS_Lines)

; A file read once is kept in memory: once deleted, it gives nothing all the same.
_HIS_Deleted() {
	_HIR_With("[[s]]`n" . _HIR_Row("ab1", "x"), Body)
	Body(Path) {
		AssertEqual(1, _RegisterCategoryTriggers("rolls", Map(), Map(), Path))
		AssertEqual(1, _RegisterExtPackTriggers(Path, "pack", Map(), Map()))
		FileDelete(Path)
		Shipped := _HIS_Warnings(() => AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path), "the entries of a deleted file"))
		AssertEqual(0, Shipped.Length, "only the user's own file is worth a warning")
		AssertEqual(0, _RegisterExtPackTriggers(Path, "pack", Map(), Map()), "a deleted pack")
		Own := _HIS_Warnings(() => AssertEqual(0, _RegisterCategoryTriggers("Personal", Map(), Map(), Path)))
		AssertExact("PrefixWatcher: Personal TOML not found at configured path: " . Path . ".", _HUI_Join(Own), "the log names the missing file")
	}
}
Test("trigger sources: a deleted file gives nothing and the user's own is reported (index-sources)", _HIS_Deleted)

_HIS_Owner() {
	_HIR_With("[[s]]`n" . _HIR_Row("ab1", "x"), Body)
	Body(Path) {
		Source := PersonalFileDescribe(["work", "pack.toml"])
		_HTRR_Refuses("Error", "owner is unavailable", () => _RegisterExtPackTriggers(Path, "p", Map(), Map(), , Source, {}),
			"a file is read for its real owner only")
	}
}
Test("trigger sources: a described file needs its real owner (index-sources)", _HIS_Owner)





; ======================================
; ======================================
; ======= 2/ Which folders count =======
; ======================================
; ======================================

_HIS_Folders() {
	global ScriptInformation
	Saved := ScriptInformation.Clone(), Root := RTrim(_LCT_TempDir(), "\")
	Asked := []
	Admit(Refused, Path, Depth) {
		Asked.Push(SubStr(Path, StrLen(Root) + 2) . "@" . Depth)
		return InStr(Path, Root) == 1 && !(Path == Root . "\" . Refused)
	}
	Walk(Refused) => _HUI_With([[HS_PersonalDirectoryAdmitted, Admit.Bind(Refused)]], HS_EnumeratePersonalExtFiles)
	try {
		DirCreate(Root . "\work\deep")
		FileAppend("", Root . "\work\deep\three.toml")
		ScriptInformation["PersonalHotstringsDir"] := Root
		AssertEqual(1, Walk("none").Length)
		AssertExact("work@2|work\deep@3", _HUI_Join(Asked), "the folder of the user is the first level")
		Warnings := _HIS_Warnings(() => AssertEqual(0, Walk("work\deep").Length, "a refused folder is not read"))
		AssertEqual(1, Warnings.Length, "and the log says a folder was left out")
		Asked := []
		ScriptInformation["PersonalHotstringsDir"] := ""
		AssertEqual(0, Walk("none").Length)
		AssertEqual(0, Asked.Length, "without a folder of the user, the disk is not read instead")
	} finally {
		ScriptInformation.Clear()
		for Key, Value in Saved
			ScriptInformation[Key] := Value
		DirDelete(Root, true)
	}
}
Test("trigger sources: a refused folder is left out and no folder reads nothing (index-sources)", _HIS_Folders)





; ================================
; ================================
; ======= 3/ The magic key =======
; ================================
; ================================

_HIS_MagicKey() {
	global _HS_CACHE_ROWS
	SavedRows := _HS_CACHE_ROWS
	Source := "[[s]]`n" . _HIR_Row("cd★", "y★", ", priority = 5")
	try _HIR_With(Source, Body)
	finally _HS_CACHE_ROWS := SavedRows
	Body(Path) {
		global ScriptInformation, _HS_CACHE_ROWS
		_HS_CACHE_ROWS := Map("rolls.s", [["*", "cd★", "y★", false, false, true, 5]])
		Shown(Fill) {
			Index := Map()
			Fill.Call(Index)
			return _HIR_Shown(Index)
		}
		Fills := [(Index) => _RegisterCategoryTriggers("rolls", Index, Map(), Path), (Index) => _RegisterExtPackTriggers(Path, "p", Index, Map()),
			(Index) => _RegisterCategoryTriggersFromCache("rolls", Index, Map())]
		for Fill in Fills
			AssertExact("cd:cd*>y*@5", Shown(Fill), "the key of the user")
		ScriptInformation.Delete("MagicKey")
		for Fill in Fills
			AssertExact("cd:cd★>y★@5", Shown(Fill), "the shipped key when the user set none")
		Index := Map()
		Index.CaseSense := "On"
		_AddTriggerVariants("e★", "xy", "rolls", "s", false, false, 5, Index, Map())
		AssertExact("E:E★>Xy@5 | e:e★>xy@5", _HIR_Shown(Index), "one letter and the key have two spellings")
		ScriptInformation["MagicKey"] := ""
		AssertExact("", Shown((Entries) => _AddTriggerToIndex("a", "x", "rolls", "s", 5, Entries, Map())), "without a key, one letter is still too short")
	}
}
Test("trigger sources: each source reads the magic key the same way (index-sources)", _HIS_MagicKey)

_HIS_Live() {
	global _HS_CACHE_ROWS, _PrefixIndex, _TriggerSet
	Saved := [_HS_CACHE_ROWS, _PrefixIndex, _TriggerSet]
	try _HIR_With("", Body)
	finally _HS_CACHE_ROWS := Saved[1], _PrefixIndex := Saved[2], _TriggerSet := Saved[3]
	Body(Path) {
		global Features, _HS_CACHE_ROWS, _PrefixIndex, _TriggerSet
		Rolls := HotstringsResolve("rolls", "s").Priority
		_PrefixIndex := Map(), _TriggerSet := Map()
		_AddTriggerToIndex("ab", "x", "rolls", "s")
		AssertExact("ab:ab>x@" . Rolls, _HIR_Shown(_PrefixIndex), "an entry without a priority takes the one of its section")
		_AddTriggerVariants("ef", "x", "rolls", "s", true, false, "")
		AssertExact("ab:ab>x@" . Rolls . " | ef:ef>x@" . Rolls, _HIR_Shown(_PrefixIndex))
		AssertExact("ef", _TriggerSet["ef"].Trigger)
		_PrefixIndex := Map(), _TriggerSet := Map()
		Features["hotstrings"]["rolls"]["one.two"] := Map("enabled", true)
		_HS_CACHE_ROWS := Map("rolls.one.two", [["*", "cd", "y", false, false, true, ""]])
		AssertEqual(1, _RegisterCategoryTriggersFromCache("rolls"), "a section may have a dot in its name")
		AssertExact("one.two", _PrefixIndex["cd"][1].Section)
		AssertExact("cd", _TriggerSet["cd"].Trigger, "the live index unless another is given")
	}
}
Test("trigger sources: without an index given, the live one is filled (index-sources)", _HIS_Live)

; A file of the program is read as it is: a text no reader can decode never fires.
_HIS_Undecodable() {
	Source := "[[s]]`n" . _HIR_Row("ab1", "x") . _HIR_Row("no1", "\uD800") . '"no2" = "\uD800"`n' . _HIR_Row("ab2", "y")
	_HIR_With(Source, Body)
	Body(Path) {
		global _SharedDir
		; The folder of the file has no index of its own: the driver's answers for it
		Saved := _SharedDir, Index := _HotstringsIndexSource()
		SplitPath(Path, , &Folder)
		_SharedDir := Folder
		try _HUI_With([[_HotstringsIndexSource, (*) => Index]], Read)
		finally _SharedDir := Saved
		Read() {
			AssertTrue(HotstringsLanguagePacks().Length > 0, "the first reader of the languages keeps what it finds")
			for Kind in ["category", "pack"] {
				Triggers := Map()
				Count := Kind == "pack" ? _RegisterExtPackTriggers(Path, "pack", Map(), Triggers) : _RegisterCategoryTriggers("rolls", Map(), Triggers, Path)
				AssertEqual(2, Count, Kind . ": the two readable entries")
				AssertTrue(Triggers.Has("ab1") && Triggers.Has("ab2"), Kind)
				AssertFalse(Triggers.Has("no1") || Triggers.Has("no2"), Kind . ": what never fires has no preview")
			}
		}
	}
}
Test("trigger sources: an entry whose text cannot be decoded has no preview (index-sources)", _HIS_Undecodable)
