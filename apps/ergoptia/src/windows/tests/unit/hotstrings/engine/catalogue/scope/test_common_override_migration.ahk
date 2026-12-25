; tests/unit/hotstrings/engine/catalogue/scope/test_common_override_migration.ahk

; ==============================================================================
; MODULE: Common Autocorrection Settings Migration
; DESCRIPTION:
; The delay, colour, priority and tooltip a user gave the former « caps »
; section reach the sections that replaced it. A file the migration cannot read
; surely is left as it is, and the common autocorrection stays off, with a
; reason, until it can.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/common_autocorrection_migration.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The message an action refuses with, "" when it goes through.
_COM_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err.Message
	return ""
}

; Runs Body with the admission given, 0 for « not decided yet »; -1 leaves it unset.
_COM_WithAdmission(Admitted, Body) {
	global _HotstringsCommonOverrideAdmitted
	Had := IsSet(_HotstringsCommonOverrideAdmitted), Saved := Had ? _HotstringsCommonOverrideAdmitted : 0
	try {
		_HotstringsCommonOverrideAdmitted := Admitted == -1 ? unset : Admitted
		return Body.Call()
	} finally _HotstringsCommonOverrideAdmitted := Had ? Saved : unset
}

; Two copies then the deletion of one leaf, as the shipped policy orders them.
_COM_Operations() {
	Operations := []
	for Section in ["brands", "acronyms"]
		Operations.Push(Map("op", "copy_if_absent", "section", "autocorrection.caps", "key", "delay",
			"to_section", "autocorrection." . Section))
	Operations.Push(Map("op", "delete", "section", "autocorrection.caps", "key", "delay"))
	return Operations
}





; ================================
; ================================
; ======= 2/ Moved choices =======
; ================================
; ================================

_COM_MovedChoices() {
	Source := '# mine`n[autocorrection.caps]`ndelay = 0.3 # fast`nother = 1`n[autocorrection.brands]`ndelay = 0.9`n'
	Plan := HotstringsCommonOverridePlan(Source, _COM_Operations())
	AssertEqual("migrated", Plan["outcome"])
	AssertEqual(2, Plan.Count)
	Moved := TOML_ParseDocument(Plan["candidate"])["autocorrection"]
	AssertEqual(0.3, Moved["acronyms"]["delay"], "the former choice reaches a section that has none")
	AssertEqual(0.9, Moved["brands"]["delay"], "a choice already made there wins")
	AssertFalse(Moved["caps"].Has("delay"), "it leaves the former section")
	AssertEqual(1, Moved["caps"]["other"], "an unknown setting stays")
	AssertEqual(1, InStr(Plan["candidate"], "# mine`n"), "the user's comments stay")
	for Settled in [Plan["candidate"], "", "autocorrection = 5`n", "[autocorrection]`ncaps = 5`n", "[rolls]`ndelay = 1`n"] {
		Again := HotstringsCommonOverridePlan(Settled, _COM_Operations())
		AssertEqual("current", Again["outcome"], "nothing left to move " . A_Index)
		AssertTrue(Again["candidate"] == Settled, "and the file is not rewritten")
	}
}
Test("common override migration: a former « caps » choice moves to its sections (common-override-migration)",
	_COM_MovedChoices)

_COM_PlanRefusals() {
	Plan(Source, Operations := _COM_Operations()) => _COM_Refusal(() => HotstringsCommonOverridePlan(Source, Operations))
	Unowned := "The legacy override leaf has no addressable physical record."
	AssertEqual(Unowned, Plan('[autocorrection]`ncaps = { delay = 0.3 }`n'))
	AssertEqual("", Plan('[autocorrection]`ncaps = { color = "x" }`n'), "a leaf no step moves refuses nothing")
	AssertEqual("", Plan('[autocorrection]`ncaps = { delay = 0.3 }`n', [_COM_Operations()[3]]),
		"a deletion alone reads no former choice")
	AssertContains(Plan("", [_COM_Operations()[1], Map("op", "nothing")]), "common override operation 2",
		"the refusal names the wrong step")
	Assert(Plan('["autocorrection"."caps"]`ndelay = 0.3`n') != "", "a quoted table cannot be moved safely")
	Assert(Plan("[autocorrection.caps]`ndelay = '''`n0.3`n'''`n") != "", "nor a value on several lines")
}
Test("common override migration: a choice it cannot move surely is refused (common-override-migration)", _COM_PlanRefusals)





; ==================================
; ==================================
; ======= 3/ Guarded sources =======
; ==================================
; ==================================

_COM_Admission() {
	Refused := "Common autocorrection cannot register before override migration is acknowledged."
	Require(Category, Enabled) => _COM_Refusal(() => HotstringsCommonRequireAdmission(Category, Enabled))
	_COM_WithAdmission(false, Closed), _COM_WithAdmission(true, Open), _COM_WithAdmission(-1, Undecided)
	Closed() {
		AssertTrue(HotstringsCommonOverrideAdmitted() is Integer && HotstringsCommonOverrideAdmitted() == 0)
		for On in [true, TOML_Bool(true)]
			AssertEqual(Refused, Require("Autocorrection", On))
		for Off in [false, TOML_Bool(false), "1", 2, ""]
			AssertEqual("", Require("autocorrection", Off), "a section that is off asks nothing")
		AssertEqual("", Require("french_autocorrection", true), "another category registers")
	}
	Open() {
		AssertEqual(1, HotstringsCommonOverrideAdmitted())
		AssertEqual("", Require("autocorrection", true))
	}
	Undecided() {
		AssertEqual("", HotstringsCommonOverrideAdmitted(), "nothing is decided before the overrides are read")
		AssertEqual("", Require("autocorrection", true))
	}
}
Test("common override migration: a refused migration keeps the common sections off (common-override-migration)", _COM_Admission)

_COM_BootRefusal() {
	Tree(Nodes*) => Map("hotstrings", Map("autocorrection", Map(Nodes*)))
	Off := Map("enabled", false)
	Asked := [Tree("a", Off, "b", Map("enabled", true)), Tree("b", Map("enabled", TOML_Bool(true)))]
	Quiet := [Tree("a", Off), Tree("a", Map("delay", 1)), Tree("a", 5), Tree("a", Map("enabled", TOML_Bool(false))),
		Tree("a", Map("enabled", "1")), Tree("a", Map("enabled", 2)), Tree(), Map(), Map("hotstrings", 5),
		Map("hotstrings", Map()), Map("hotstrings", Map("autocorrection", 5)), 0]
	Closed() {
		for Features in Asked
			AssertContains(HotstringsCommonAdmissionRefusal(Features), "migration is unacknowledged", "a wanted section " . A_Index)
		for Features in Quiet
			AssertTrue(HotstringsCommonAdmissionRefusal(Features) == "", "nothing wanted " . A_Index)
	}
	Free() => AssertTrue(HotstringsCommonAdmissionRefusal(Asked[1]) == "")
	_COM_WithAdmission(false, Closed), _COM_WithAdmission(true, Free), _COM_WithAdmission(-1, Free)
}
Test("common override migration: only a wanted common section stops the start (common-override-migration)", _COM_BootRefusal)

; Whether a file that does not parse may hold the former settings.
_COM_PossibleSources() {
	for Source, Possible in Map("[autocorrection.caps]`nx = 1`n", 1, "[autocorrection.caps.deep]`n", 1,
			"[autocorrection]`ncaps = 1`n", 1, "[autocorrection]`ncaps.delay = 1`n", 1, "autocorrection.caps = 1`n", 1,
			"autocorrection = 1`n", 1, '["autocorrection".caps]`n', 1, "[a..b]`n", 1, "[rolls]`na..b = 1`n", 1,
			"", 0, "[autocorrection]`n", 0, "[autocorrection]`nnames = 1`n", 0, "[autocorrection.names]`ncaps = 1`n", 0,
			"[rolls]`ncaps = 1`n", 0, "caps = 1`n", 0, "[rolls.caps]`ndelay = 1`n", 0)
		AssertEqual(Possible, _HotstringsCommonLegacyPossible(Source), "« " . StrReplace(Source, "`n", " / ") . " »")
}
Test("common override migration: a broken file is judged by the tables it may hold (common-override-migration)",
	_COM_PossibleSources)





; ===============================
; ===============================
; ======= 4/ File on disk =======
; ===============================
; ===============================

; Migrates one file holding Content (bytes when a Buffer, none when 0). The
; answer: result, admission, publications, log lines and write refusal.
_COM_Migrate(Content, Publish := "", Policy := "", Prepare := 0) {
	global _SharedDir, _HotstringsCommonOverrideAdmitted
	Folder := _CMG_NewDir(), Path := Folder . "\overrides.toml", SavedShared := _SharedDir
	Seen := { published: [], log: [] }
	Port(Target, Candidate, Source) {
		Assert(!(_ConfigWriteLeaseTryAcquire(Path, "probe") is Object), "the file is held while it is rewritten")
		Seen.published.Push(Target == Path, Candidate, Source)
		return Publish
	}
	Log(_This, Tag, Text, Values*) => Seen.log.Push(Format(Text, Values*))
	Run() {
		LoggerError.DefineProp("Call", { Call: Log })
		try Seen.result := HotstringsCommonOverrideMigrate(Path, Port)
		finally LoggerError.DeleteProp("Call")
		Seen.admitted := HotstringsCommonOverrideAdmitted()
	}
	try {
		if Content is Buffer
			Raw := FileOpen(Path, "w"), Raw.RawWrite(Content), Raw.Close()
		else if Content is String
			FileAppend(Content, Path, "UTF-8-RAW")
		if Policy != "" {
			_SharedDir := Folder
			DirCreate(Folder . "\hotstrings\data\autocorrection")
			FileAppend(Policy, Folder . "\hotstrings\data\autocorrection\common_autocorrection_migration.toml", "UTF-8-RAW")
		}
		Held := HasMethod(Prepare) ? Prepare.Call(Path) : 0
		_COM_WithAdmission(-1, Run)
		if Held is Object
			_ConfigWriteLeaseRelease(Held)
		Probe := _ConfigWriteLeaseTryAcquire(Path, "probe")
		AssertTrue(Probe is Object, "the file is free again")
		_ConfigWriteLeaseRelease(Probe)
		Seen.refusal := TOML_WriteRefusal(Path)
		return Seen
	} finally {
		_SharedDir := SavedShared
		if _TOML_WriteRefusals().Has(_TOML_WriteRefusalKey(Path))
			_TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
		DirDelete(Folder, true)
	}
}

; Result and admission, then publications, log lines and the write refusal.
_COM_Outcome(Seen) => Seen.result . Seen.admitted . " " . Seen.published.Length // 3 . " " . Seen.log.Length
	. " " . (Seen.refusal == "" ? "open" : "closed")

_COM_FilesOnDisk() {
	Former := "[autocorrection.caps]`ndelay = 0.3`n"
	for Content in [0, "", "[rolls]`ndelay = 1`n", "autocorrection = 5`n", "[autocorrection.names]`ndelay = 1`n",
		"[autocorrection.caps]`nother = 1`n"]
		AssertEqual("11 0 0 open", _COM_Outcome(_COM_Migrate(Content)), "nothing to move " . A_Index)
	Seen := _COM_Migrate(Former)
	AssertEqual("11 1 0 open", _COM_Outcome(Seen))
	AssertTrue(Seen.published[1] && Seen.published[3] == Former, "the rewrite expects the bytes it read")
	AssertEqual(0.3, TOML_ParseDocument(Seen.published[2])["autocorrection"]["media"]["delay"])
	Seen := _COM_Migrate(Former, "disk full")
	AssertEqual("00 1 1 closed", _COM_Outcome(Seen), "a failed rewrite leaves the common sections off")
	AssertEqual("Common hotstring override migration publication refused: disk full", Seen.refusal)
	AssertContains(Seen.log[1], Seen.refusal, "the log says why")
	Seen := _COM_Migrate(Buffer(4, 0xFF))
	AssertEqual("00 0 1 closed", _COM_Outcome(Seen))
	AssertEqual("Hotstring override source is not readable exact UTF-8.", Seen.refusal)
	for Policy in ["[other]`nx = 1`n", "[migration]`nx = 1`n"] {
		Seen := _COM_Migrate(Former, "", Policy)
		AssertEqual("00 0 1 closed", _COM_Outcome(Seen))
		AssertEqual("Common hotstring override migration policy is invalid.", Seen.refusal)
	}
}
Test("common override migration: each file ends moved, untouched or refused (common-override-migration)", _COM_FilesOnDisk)

_COM_BusyOrBrokenFiles() {
	Former := "[autocorrection.caps]`ndelay = 0.3`n"
	Seen := _COM_Migrate(Former, "", "", (Path) => _ConfigWriteLeaseTryAcquire(Path, "other"))
	AssertEqual("00 0 0 open", _COM_Outcome(Seen), "a file being saved elsewhere waits for the next start")
	Seen := _COM_Migrate(Former, "", "", (Path) => (TOML_RefuseWrites(Path, "earlier"), 0))
	AssertEqual("00 0 0 closed", _COM_Outcome(Seen))
	AssertEqual("earlier", Seen.refusal, "an earlier refusal stands")
	Broken := '[other]`nx = "bad\uD800"`n'
	AssertEqual("10 0 0 open", _COM_Outcome(_COM_Migrate(Broken)), "a broken unrelated table is kept, the common sections off")
	Seen := _COM_Migrate(Broken . Former)
	AssertEqual("00 0 1 closed", _COM_Outcome(Seen), "a broken file with the former settings is refused")
}
Test("common override migration: a busy or broken file is never rewritten (common-override-migration)", _COM_BusyOrBrokenFiles)
