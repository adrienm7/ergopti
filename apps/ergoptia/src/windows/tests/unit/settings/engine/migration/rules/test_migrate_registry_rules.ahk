; tests/unit/settings/engine/migration/rules/test_migrate_registry_rules.ahk

; ==============================================================================
; MODULE: Config Migration Registry Rules
; DESCRIPTION:
; A broken migration registry must be refused before any user's file is read,
; and the refusal must name the table, the step or the file at fault: it is the
; only trace a build with a bad registry leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Case builder =======
; ===============================
; ===============================

; One valid step from version From, with the named fields replaced; "-" removes one.
_MRG_Step(From := 1, Pairs*) {
	Step := Map("from", From, "to", From + 1, "drivers", ["ahk"], "reason", "why", "ops", [])
	loop Pairs.Length // 2 {
		Field := Pairs[A_Index * 2 - 1], Value := Pairs[A_Index * 2]
		if (Value is String) && Value == "-"
			Step.Delete(Field)
		else
			Step[Field] := Value
	}
	return Step
}

_MRG_Head(Current, Unstamped := 1, Oldest := unset) {
	Head := Map("current_version", Current, "unstamped_version", Unstamped)
	if IsSet(Oldest)
		Head["oldest_version"] := Oldest
	return Head
}

; The sections of a registry whose tables are Name, Table, Name, Table…
_MRG_Sections(Head, Tables*) {
	Sections := Map("registry", Head)
	loop Tables.Length // 2
		Sections[Tables[A_Index * 2 - 1]] := Tables[A_Index * 2]
	return Sections
}

; The refusal of a registry in full, "accepted" when it is accepted.
_MRG_Verdict(Sections) {
	try ConfigMigrateValidateRegistry(Sections)
	catch as Err
		return Err.Message
	return "accepted"
}

; Checks rows of [expected verdict, sections].
_MRG_Rows(Rows) {
	for Row in Rows
		AssertEqual(Row[1], _MRG_Verdict(Row[2]), "row " . A_Index . ": " . Row[1])
}





; ==================================
; ==================================
; ======= 2/ Registry header =======
; ==================================
; ==================================

_MRG_HeadRules() {
	Versions := "current_version and unstamped_version must be integers with 1 <= unstamped <= current"
	Oldest := "oldest_version must be an integer with unstamped <= oldest <= current"
	Unknown := _MRG_Head(1)
	Unknown["next_version"] := 2
	_MRG_Rows([
		["accepted", _MRG_Sections(_MRG_Head(1))],
		["the registry has no [registry] table", "text"],
		["the registry has no [registry] table", Map("steps", Map())],
		["[registry] has an unknown key 'next_version'", _MRG_Sections(Unknown)],
		[Versions, _MRG_Sections(Map("unstamped_version", 1))],
		[Versions, _MRG_Sections(Map("current_version", 1))],
		[Versions, _MRG_Sections(_MRG_Head("1"))],
		[Versions, _MRG_Sections(_MRG_Head(1.5))],
		[Versions, _MRG_Sections(_MRG_Head(1, 0))],
		[Versions, _MRG_Sections(_MRG_Head(1, "1"))],
		[Versions, _MRG_Sections(_MRG_Head(1, 2))],
		[Oldest, _MRG_Sections(_MRG_Head(3, 1, 1.5))],
		[Oldest, _MRG_Sections(_MRG_Head(3, 2, 1))],
		[Oldest, _MRG_Sections(_MRG_Head(3, 1, 4))]
	])
}
Test("config migrate registry: a header names its versions in order (config-migrate-registry-head)", _MRG_HeadRules)

_MRG_FloatVersions() {
	; Some TOML writers spell 3 as 3.0: the version stamped into a file stays an integer.
	Registry := ConfigMigrateValidateRegistry(_MRG_Sections(_MRG_Head(3.0, 1.0, 2.0),
		"steps.v2_to_v3", _MRG_Step(2.0, "to", 3.0)))
	for Field, Expected in Map("current", 3, "unstamped", 1, "oldest", 2) {
		AssertTrue(Registry[Field] is Integer, Field . " is an integer")
		AssertEqual(Expected, Registry[Field], Field)
	}
	AssertTrue(Registry["steps"][1]["from"] is Integer)
	AssertEqual("2 3", Registry["steps"][1]["from"] . " " . Registry["steps"][1]["to"])
}
Test("config migrate registry: an integral float is the integer it spells (config-migrate-registry-floats)",
	_MRG_FloatVersions)





; ========================
; ========================
; ======= 3/ Steps =======
; ========================
; ========================

_MRG_StepRules() {
	Refused := (Words, Step, Name := "v1_to_v2") => ["step '" . Name . "' " . Words,
		_MRG_Sections(_MRG_Head(2), "steps." . Name, Step)]
	NToN := "must go from N to N + 1"
	_MRG_Rows([
		["accepted", _MRG_Sections(_MRG_Head(2), "steps", Map(), "steps.v1_to_v2", _MRG_Step())],
		["the registry has an unknown table [steps]", _MRG_Sections(_MRG_Head(1), "steps", Map("note", 1))],
		["the registry has an unknown table [extra]", _MRG_Sections(_MRG_Head(1), "extra", Map())],
		Refused("has an unknown field 'comment'", _MRG_Step(1, "comment", "x")),
		Refused(NToN, _MRG_Step(1, "from", "-")),
		Refused(NToN, _MRG_Step(1, "to", "-")),
		Refused(NToN, _MRG_Step(1, "from", "1")),
		Refused(NToN, _MRG_Step(0), "v0_to_v1"),
		Refused(NToN, _MRG_Step(1, "to", 1.5)),
		Refused(NToN, _MRG_Step(1, "to", 3)),
		Refused("is misnamed", _MRG_Step(), "v1_to_v3"),
		Refused("names no driver", _MRG_Step(1, "drivers", "-")),
		Refused("names no driver", _MRG_Step(1, "drivers", "ahk")),
		Refused("names no driver", _MRG_Step(1, "drivers", [])),
		Refused("names an unknown driver", _MRG_Step(1, "drivers", ["ahk", "bsd"])),
		Refused("names an unknown driver", _MRG_Step(1, "drivers", [1])),
		Refused("has no reason", _MRG_Step(1, "reason", "-")),
		Refused("has no reason", _MRG_Step(1, "reason", 5)),
		Refused("has no reason", _MRG_Step(1, "reason", "  `t")),
		Refused("has no ops array", _MRG_Step(1, "ops", "-")),
		Refused("has no ops array", _MRG_Step(1, "ops", Map())),
		Refused("op 2: unknown op 'shuffle'", _MRG_Step(1, "ops",
			[Map("op", "delete", "section", "a"), Map("op", "shuffle")]))
	])
}
Test("config migrate registry: a broken step is named with its defect (config-migrate-registry-steps)", _MRG_StepRules)

_MRG_Chain() {
	_MRG_Rows([
		["the steps do not chain v1 to v3", _MRG_Sections(_MRG_Head(3), "steps.v1_to_v2", _MRG_Step())],
		["the steps do not chain v2 to v3", _MRG_Sections(_MRG_Head(3, 1, 2),
			"steps.v1_to_v2", _MRG_Step(), "steps.v2_to_v3", _MRG_Step(2))],
		["the chain has a gap at v2", _MRG_Sections(_MRG_Head(3),
			"steps.v1_to_v2", _MRG_Step(), "steps.v3_to_v4", _MRG_Step(3))]
	])
	; A Map enumerates v10 before v9: the order is that of the versions.
	Registry := ConfigMigrateValidateRegistry(_MRG_Sections(_MRG_Head(12, 1, 9),
		"steps.v9_to_v10", _MRG_Step(9, "reason", "nine"), "steps.v10_to_v11", _MRG_Step(10, "drivers", ["hs", "linux"]),
		"steps.v11_to_v12", _MRG_Step(11)))
	Order := ""
	for Step in Registry["steps"]
		Order .= Step["from"] . ">" . Step["to"] . " "
	AssertEqual("9>10 10>11 11>12 ", Order)
	First := Registry["steps"][1], Second := Registry["steps"][2]
	AssertEqual("nine", First["reason"])
	AssertEqual(1, First["drivers"].Count)
	AssertTrue(First["drivers"]["ahk"], "the drivers are a set of flags")
	AssertTrue(Second["drivers"]["hs"] && Second["drivers"]["linux"])
	AssertFalse(Second["drivers"].Has("ahk"))
}
Test("config migrate registry: the steps chain without a gap, in version order (config-migrate-registry-chain)",
	_MRG_Chain)

_MRG_OpDetails() {
	Chord := Map("op", "move_chord_action", "section", "shortcuts", "key", "k", "to_section", "other",
		"action", "copy", "conditional_key", "a.b", "disabled_action", "none", "platform", "macos")
	Pairs := Map("op", "map_value", "section", "a", "key", "k", "map", [Map("to", 1, "also", 2)])
	Said(Op) {
		try _ConfigMigrateValidateOp(Op, "op 1")
		catch as Err
			return Err.Message
		return "accepted"
	}
	AssertEqual("op 1: 'conditional_key' must be one bare segment", Said(Chord))
	AssertEqual("op 1: each map entry is { from, to } with scalar values", Said(Pairs))
	Variant := Map("op", "move_ergopti_variant", "section", "layout", "key", "old", "to_key", "new",
		"base_key", "base", "alt_gr_key", "altgr", "source_key", "origin",
		"false_variant", "plain", "true_variant", "plus", "neutral_variant", "Plus")
	AssertEqual("accepted", Said(Variant), "a choice in another case is another choice")
}
Test("config migrate registry: an op refusal names its own field (config-migrate-registry-ops)", _MRG_OpDetails)





; ========================
; ========================
; ======= 4/ Files =======
; ========================
; ========================

_MRG_Files() {
	_RCA_InFolder(Body)
	Body(Root) {
		Path := Root . "\migrations.toml"
		_RCA_Refuses(() => ConfigMigrateLoadRegistry(Path), "the registry '" . Path . "' does not exist")
		File := FileOpen(Path, "w", "UTF-8-RAW")
		File.RawWrite(Buffer(4, 0xFF))
		File.Close()
		_RCA_Refuses(() => ConfigMigrateLoadRegistry(Path), "the registry '" . Path . "' could not be read")
		FileDelete(Path)
		AssertTrue(FSWriteDurable(Path, "[registry]`ncurrent_version = [1,`n"))
		_RCA_Refuses(() => ConfigMigrateLoadRegistry(Path),
			"the registry '" . Path . "' has 1 unterminated array(s)")
	}
}
Test("config migrate registry: an unusable registry file is named (config-migrate-registry-files)", _MRG_Files)

_MRG_LabelIsNotAPath() {
	global _TomlReadFailures
	Label := "C:\never\read\config.toml"
	_TomlReadFailures[Label] := true
	try {
		AssertEqual(1, _ConfigMigrateParse("[a]`nk = 1`n", Label)["a"]["k"])
		AssertTrue(TOML_ReadFailed(Label), "parsing text named after a file proves nothing about that file")
	} finally {
		if _TomlReadFailures.Has(Label)
			_TomlReadFailures.Delete(Label)
	}
}
Test("config migrate registry: labeled text is never taken for its file (config-migrate-registry-label)",
	_MRG_LabelIsNotAPath)

_MRG_UnchangedFileIsNotParsedAgain() {
	_RCA_InFolder(Body)
	Body(Root) {
		Path := Root . "\migrations.toml", Counts := _PerfCountersOwner().Counts
		Source := "[registry]`ncurrent_version = 1`nunstamped_version = 1`n"
		Counted() => Counts.Get("config_migrate.registry_source_hash_match", 0) . " "
			. Counts.Get("config_migrate.registry_source_parsed", 0)
		Expect(Matched, Parsed, Label) {
			Before := StrSplit(Counted(), " ")
			AssertEqual(1, ConfigMigrateLoadRegistry(Path)["current"], Label)
			AssertEqual((Before[1] + Matched) . " " . (Before[2] + Parsed), Counted(), Label)
		}
		AssertTrue(FSWriteDurable(Path, Source))
		Expect(0, 1, "a text never validated is parsed")
		ConfigRegistryCacheLoad(Path, Root . "\cache.bin", CryptoSha256("a build"))
		Expect(1, 0, "the text the boot validated is matched by its hash")
		AssertTrue(FSWriteDurable(Path, Source . "# edited`n"))
		Expect(0, 1, "an edited text is parsed again")
	}
}
Test("config migrate registry: an unchanged registry is validated once (config-migrate-registry-unchanged)",
	_MRG_UnchangedFileIsNotParsedAgain)

_MRG_FirstMoments() {
	global _SharedDir
	AssertEqual(_SharedDir . "\settings\data\config_schema\migrations.toml", ConfigMigrateRegistryPath())
	AssertChildReport([
		"registry", "S:\settings\data\config_schema\migrations.toml C:\cache\migration-registry-v1.cache",
		"stages", ".HWND-migration-1.stage .HWND-migration-2.stage "],
		TestReportOfChild("fixtures\settings\migration_first_moments_child.ahk"))
}
Test("config migrate registry: a process opens its own cache and numbers its stages (config-migrate-registry-first)",
	_MRG_FirstMoments)

_MRG_OnlyANewFileIsStamped() {
	_CMU_With("[a]`nk = 1`n", Body)
	Body(Path, Dir) {
		AssertEqual(0, ConfigMigrateStampNewFile([], Path).Length, "an existing file keeps the steps it still needs")
		Updates := ConfigMigrateStampNewFile([], Dir . "\new.toml")
		AssertEqual(1, Updates.Length)
		AssertEqual("_meta.schema_version=" . ConfigMigrateCurrentVersion(),
			Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value)
	}
}
Test("config migrate registry: only a file being created is stamped (config-migrate-registry-stamp)",
	_MRG_OnlyANewFileIsStamped)
