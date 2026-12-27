; tests/unit/hotstrings/engine/personal/saving/test_reading_edges.ahk

; ==============================================================================
; MODULE: Personal Files Read In Rare Conditions
; DESCRIPTION:
; What the driver takes from the user's files when a line of them is damaged,
; before anything was read, or while another program holds them, and what it
; then remembers: a reading never frees nor blocks a file it did not read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ What the file shows =======
; ======================================
; ======================================

; A key written twice makes TOML refuse the settings of the file: the order of
; the sections is then read from its text.
_PRG_OrderOfDamagedFile() {
	Damaged := "x = 1`nx = 2`n[_meta]`n"
	Reads(Order) => _PFR_Read(Damaged . Order . "[[aa]]`n[[]]`n[[bb]]")
	AssertExact("aa=aa: | =: | bb=bb:", Reads(""), "as in the file")
	AssertExact("bb=bb: | aa=aa: | =:", Reads('sections_order = [ "bb" ,`n`t"" , "AA" ]`n'), "the saved order, then the section without a name")
}
Test("personal file: a damaged file keeps the order of its sections (personal-reading-edges)", _PRG_OrderOfDamagedFile)

_PRG_Lines() {
	X := _PFR_Line("x", "y")
	AssertExact("a=a: x>y/@2", _PFR_Read("[[a]]`n" . X . "`n `t[b]`n" . X), "an indented table ends the section")
	AssertExact("a=a: #todo>y/@2", _PFR_Read("[[a]]`n" . _PFR_Line("#todo", "y")), "a trigger may start with #")
	AssertExact("a=a:", _PFR_Read("[[a]]`n#`n# [b]`n#" . X), "a note is no hotstring")
}
Test("personal file: notes, triggers that look like one, and indented lines (personal-reading-edges)", _PRG_Lines)

; A text being checked is not the user's file, also when no file was read yet.
_PRG_NothingReadYet() {
	Body(Path, Logged) {
		global _PersonalTomlReadGeneration, _ReadPersonalTomlCache, _TomlUnreadableFiles
		Reads := _PersonalTomlReadGeneration, _PersonalTomlReadGeneration := 0
		try {
			_TomlUnreadableFiles[Path] := true
			AssertExact("b=b:", _PFR_Read("[[b]]"))
			AssertTrue(_TomlUnreadableFiles.Has(Path), "the file that could not be read still cannot be written over")
			AssertTrue(_ReadPersonalTomlCache == false, "and is still to be read")
			_TomlUnreadableFiles := Map()
			AssertExact("", _PFR_Read([]))
			AssertEqual(0, _TomlUnreadableFiles.Count, "a text that is none does not block the file")
			AssertExact("a=a:", _PFR_Text(ReadPersonalToml()))
		} finally _PersonalTomlReadGeneration := Reads
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal file: checking a text before the first reading changes nothing (personal-reading-edges)", _PRG_NothingReadYet)

; A place that is no path is not a file that is missing.
_PRG_NoPath() {
	for Place in ["", "A:\words" . Chr(0) . ".toml"] {
		Image := _PersonalTomlReadOpeningImage(Place)
		AssertExact("0|0|", _HUI_Join([Image["admitted"], Image["present"], Image["content"]]), "place " . A_Index)
	}
}
Test("personal file: a place that cannot be asked is not known to be empty (personal-reading-edges)", _PRG_NoPath)





; =======================================
; =======================================
; ======= 2/ What stays in memory =======
; =======================================
; =======================================

; The place of the file is looked at and noted in one go.
_PRG_PlaceAlone() {
	Body(Path, Logged) {
		Alone := ""
		Place() => (Alone .= A_IsCritical > 0, Path)
		_HUI_With([[PersonalTomlPath, Place]], () => ReadPersonalToml(true))
		AssertTrue(StrLen(Alone) > 1 && !InStr(Alone, "0"), Alone)
		AssertEqual(0, A_IsCritical, "the keys go through again afterwards")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal file: no key comes between the place of the file and its reading (personal-reading-edges)", _PRG_PlaceAlone)

; A list of the files that could not be read, which notes whether it is asked alone.
_PRG_WatchedFiles(Told) {
	Files := Map()
	Files.DefineProp("Has", { Call: (This, Key) => (Told.Push("asked" . (A_IsCritical > 0)), false) })
	Files.DefineProp("__Item", { set: (This, Value, Key) => Told.Push("noted" . (A_IsCritical > 0)) })
	return Files
}

_PRG_InformationAlone() {
	Body(Path, Logged) {
		global _TomlUnreadableFiles, _ReadPersonalInfoTomlCache
		Told := [], _TomlUnreadableFiles := _PRG_WatchedFiles(Told)
		ReadPersonalInfoToml(Path)
		AssertExact("asked1", _JoinParts(Told), "a good reading")
		Told.Length := 0, _ReadPersonalInfoTomlCache := false
		FileOpen(Path, "w", "UTF-8-RAW").Write("[info]`ncity = 3")
		ReadPersonalInfoToml(Path)
		AssertExact("noted1", _JoinParts(Told), "a wrong one")
		AssertExact("city=Lyon first_name= / c=city", _PIF_Known())
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("personal information: no key comes between a reading and what is remembered (personal-reading-edges)", _PRG_InformationAlone)

_PRG_BeforeTheList() {
	Body(Path, Logged) {
		global _TomlUnreadableFiles
		_TomlUnreadableFiles := unset
		ReadPersonalInfoToml(Path)
		AssertExact("city=Paris first_name= / c=city", _PIF_Known())
		AssertTrue(InStr(_PRS_Take(Logged), "hotstrings: Could not read or interpret personal info TOML 'FILE'.") == 1, "the reason is logged")
	}
	_PIF_With("[info]`ncity = 3", Body)
}
Test("personal information: a wrong file never stops the start (personal-reading-edges)", _PRG_BeforeTheList)
