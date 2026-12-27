; tests/unit/hotstrings/engine/catalogue/scope/test_common_override_readings.ahk

; ==============================================================================
; MODULE: Readings of the Common Autocorrection Migration
; DESCRIPTION:
; Moving the former « caps » choices reads the user's file, the shipped policy
; and the text about to be written. The log names the one that could not be
; read, and a choice spelled in a way that cannot be moved line by line is
; refused before anything is planned.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/common_autocorrection_migration.ahk





; ===========================
; ===========================
; ======= 1/ Readings =======
; ===========================
; ===========================

; Migrates a former choice while the reading of the given rank fails.
_COR_Failing(Rank) {
	Read := 0
	Parse(_This, Source, Label) {
		if (++Read == Rank)
			throw Error("cannot read the " . Label)
		return (Func.Prototype.Call)(_ConfigMigrateParse, Source, Label)
	}
	return _EXP_WithPorts(Map(_ConfigMigrateParse, Parse), () => _COM_Migrate("[autocorrection.caps]`ndelay = 0.3`n"))
}

_COR_NamesTheReading() {
	for Label in ["hotstring overrides", "common override policy", "hotstring overrides", "migrated hotstring overrides"] {
		Seen := _COR_Failing(A_Index)
		AssertEqual("00 0 1 closed", _COM_Outcome(Seen), "nothing is written after a failed reading " . A_Index)
		AssertExact("Common autocorrection override migration refused: cannot read the " . Label, Seen.log[1])
		AssertExact("cannot read the " . Label, Seen.refusal)
	}
	AssertEqual("11 1 0 open", _COM_Outcome(_COR_Failing(0)), "control: every reading succeeds")
	AssertExact("Error: hotstring overrides has 1 unterminated array(s)",
		_EXP_Answer(() => HotstringsCommonOverridePlan("[rolls]`nx = [1,`n", _COM_Operations())), "a real file cut short")
}
Test("common override readings: the log names what could not be read (common-override-readings)", _COR_NamesTheReading)





; ==========================
; ==========================
; ======= 2/ Choices =======
; ==========================
; ==========================

; A quoted name cannot be moved line by line: refused, not left behind.
_COR_QuotedChoice() {
	Refused := "the migration source is not an addressable physical TOML record"
	AssertExact("Error: " . Refused, _EXP_Answer(() => HotstringsCommonOverridePlan('[autocorrection.caps]`n"delay" = 0.3`n', _COM_Operations())))
	Seen := _COM_Migrate('[autocorrection.caps]`n"delay" = 0.3`n')
	AssertEqual("00 0 1 closed", _COM_Outcome(Seen))
	AssertExact(Refused, Seen.refusal)
	AssertEqual("migrated", HotstringsCommonOverridePlan("[autocorrection.caps]`ndelay = 0.3`n", _COM_Operations())["outcome"],
		"control: the plain name moves")
}
Test("common override readings: a choice under a quoted name is refused (common-override-readings)", _COR_QuotedChoice)

; The file is held under the migration's own name, which a refusal elsewhere reads.
_COR_Holder() {
	Asked := []
	_HUI_With([[_ConfigWriteLeaseTryAcquire, (Path, Kind := "none", *) => (Asked.Push(Kind), 0)]], Body)
	Body() {
		Folder := _CMG_NewDir(), Path := Folder . "\overrides.toml"
		try {
			FileAppend("[rolls]`n", Path, "UTF-8-RAW")
			_COM_WithAdmission(-1, () => AssertTrue(HotstringsCommonOverrideMigrate(Path) == false))
		} finally DirDelete(Folder, true)
	}
	AssertExact("common-autocorrection-overrides", _HUI_Join(Asked))
}
Test("common override readings: the migration names itself while it holds the file (common-override-readings)", _COR_Holder)
