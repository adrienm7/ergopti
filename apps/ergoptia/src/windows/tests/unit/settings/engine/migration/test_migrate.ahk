; tests/unit/settings/engine/migration/test_migrate.ahk

; ==============================================================================
; MODULE: Config Migration Tests
; DESCRIPTION:
; Replays the shared corpus (_shared/tests/corpus/config_migrations) through
; the Windows interpreter twice: as a pure plan, which must read as every
; expected.toml and change nothing when replayed on its own output, and as the
; boot transaction on a temporary config.toml, which must back the file up
; byte for byte before migrating it and must never write a newer, invalid or
; unsupported file, refusing every later TOML write to it for the session.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include test_migrate_records.ahk
#Include test_common_autocorrection_migration.ahk

global _CMG_STAMP := "20990101-000000"
global _CMG_MIN_CASES := 10

_CMG_CorpusDir() {
	global _SharedDir
	return _SharedDir . "\tests\corpus\config_migrations"
}

_CMG_NewDir() {
	static Seq := 0
	Seq += 1
	Dir := A_Temp . "\ergopti_config_migrate_" . A_TickCount . "_" . Seq
	DirCreate(Dir)
	return Dir
}

; Exact bytes of a file the test needs, failing the test when it is unreadable.
_CMG_Read(Path) {
	Content := FSReadUtf8Exact(Path)
	Assert(Content is String, "unreadable test file: " . Path)
	return Content
}

_CMG_Parse(Path) {
	return _ConfigMigrateParse(_CMG_Read(Path), Path)
}

_CMG_Has(List, Value) {
	for Item in List {
		if (Item == Value)
			return true
	}
	return false
}

; One line per key, for a failure message that shows both models.
_CMG_ModelText(Model) {
	Text := ""
	for Section, Entries in Model {
		for Key, Value in Entries
			Text .= "[" . Section . "] " . Key . " = " . TOML_RenderValue(Value) . "; "
	}
	return Text
}

; Every case the corpus index lists, with its spec and registry.
_CMG_Cases() {
	Dir := _CMG_CorpusDir()
	Cases := []
	for Name in _CMG_Parse(Dir . "\cases.toml")["corpus"]["cases"] {
		CaseDir := Dir . "\" . Name
		Own := CaseDir . "\migrations.toml"
		Cases.Push(Map("name", Name,
			"spec", _CMG_Parse(CaseDir . "\case.toml")["case"],
			"registry", FileExist(Own) ? ConfigMigrateLoadRegistry(Own) : ConfigMigrateShippedRegistry(),
			"input", CaseDir . "\input.toml", "expected", CaseDir . "\expected.toml", "dir", CaseDir))
	}
	return Cases
}

; Real macOS binding identities from the authoritative action registry and
; actual modifier matrix, not an expected fixture allowlist.
_CMG_MigrationContext() {
	global _SharedDir
	Catalogue := JsonParse(_CMG_Read(_SharedDir . "\shortcuts\data\actions\modifier_chords.json"))
	Registry := _CMG_Parse(_SharedDir . "\shortcuts\data\actions\actions.toml")
	Actions := Map()
	Actions.CaseSense := "On"
	for Family in ["sg", "ax"] {
		for Id in Registry[Family . "_order"]["items"] {
			Section := Family . "_actions." . Id
			if !Registry.Has(Section)
				continue
			Row := Registry[Section]
			if Row.Has("is_header") && (Row["is_header"] is TOML_Bool) && Row["is_header"].Value
				continue
			Claimed := StrSplit(Row["platform"], ",")
			for Platform in Claimed {
				if Trim(Platform) == "all" || Trim(Platform) == "hs"
					Actions[Id] := true
			}
		}
	}
	Modifiers := Catalogue["platforms"]["macos"]["modifiers"]
	Loop (2 ** Modifiers.Length) - 1 {
		Mask := A_Index, Prefix := ""
		for Index, Modifier in Modifiers {
			if Mod(Floor(Mask / (2 ** (Index - 1))), 2) == 1
				Prefix .= (Prefix == "" ? "" : "_") . Modifier["id"]
		}
		for Key in Catalogue["keys"]
			Actions[Prefix . "_" . Key["id"]] := true
	}
	return Map("modifier_chords", Catalogue, "assignable_actions", Actions)
}

; The migration context of one corpus case: the shared one, plus every
; companion its registry's import_companion ops name, read from
; companion_<file> beside the input as a driver hands it (absent when missing).
_CMG_CaseContext(CaseInfo) {
	Context := _CMG_MigrationContext()
	Companions := Map()
	for Step in CaseInfo["registry"]["steps"] {
		for Op in Step["ops"] {
			Named := Op.Has("file") ? [Op["file"]] : []
			for Condition in Op.Get("when", []) {
				if Condition.Has("file")
					Named.Push(Condition["file"])
			}
			for FileName in Named {
				if Companions.Has(FileName)
					continue
				Path := CaseInfo["dir"] . "\companion_" . FileName
				Companions[FileName] := FileExist(Path) ? Map("status", "ok", "content", _CMG_Read(Path))
					: Map("status", "absent")
			}
		}
	}
	Context["companions"] := Companions
	return Context
}

_CMG_RingText() {
	Text := ""
	for _, Line in LoggerRingBufferSnapshot()
		Text .= Line . "`n"
	return Text
}





; ================================
; ================================
; ======= 1/ Corpus replay =======
; ================================
; ================================

_CMG_CorpusPlansMatchExpected() {
	global _CMG_MIN_CASES
	Replayed := 0
	for CaseInfo in _CMG_Cases() {
		Spec := CaseInfo["spec"]
		if !_CMG_Has(Spec["drivers"], "ahk")
			continue
		Replayed += 1
		Name := CaseInfo["name"]
		Registry := CaseInfo["registry"]
		Plan := ConfigMigratePlan(_CMG_Read(CaseInfo["input"]), Registry, "ahk", _CMG_CaseContext(CaseInfo))
		AssertEqual(Spec["outcome"], Plan["outcome"], Name . ": outcome (" . Plan["detail"] . ")")
		if (Spec["outcome"] != "migrated") {
			AssertFalse(Plan.Has("candidate"), Name . ": a refused or current file has no candidate")
			continue
		}
		AssertEqual(Spec["from_version"], Plan["version"], Name . ": the version the migration starts from")
		AssertEqual(Spec["to_version"], Registry["current"], Name . ": the version it reaches")
		if Spec.Has("preserve_source") && Spec["preserve_source"].Value {
			Input := _CMG_Read(CaseInfo["input"])
			WithoutStamp := RegExReplace(Plan["candidate"], "\[_meta\]\nschema_version = 2\n\n", "", &Removed, 1)
			AssertEqual(1, Removed, Name . ": only the stamp is added")
			AssertEqual(Input, WithoutStamp, Name . ": every unsupported source and destination byte survives")
		}
		Migrated := _ConfigMigrateParse(Plan["candidate"], Name . " candidate")
		Expected := _CMG_Parse(CaseInfo["expected"])
		Assert(ConfigMigrateSameModel(Migrated, Expected), Name
			. ": the migrated file must read as expected.toml - got " . _CMG_ModelText(Migrated)
			. " expected " . _CMG_ModelText(Expected))
		Replay := ConfigMigrateApplySteps(_ConfigMigrateClone(Migrated), Registry, "ahk",
			Spec["from_version"], _CMG_CaseContext(CaseInfo))
		Assert(ConfigMigrateSameModel(Replay, Migrated),
			Name . ": replaying the steps on their own output must change nothing")
	}
	Assert(Replayed >= _CMG_MIN_CASES, "expected at least " . _CMG_MIN_CASES
		. " corpus cases for ahk, replayed " . Replayed)
}
Test("config migrate: every corpus case plans the expected model and replays idempotently "
	. "(config-migrate-corpus)", _CMG_CorpusPlansMatchExpected)

_CMG_CopyOwnsNestedValues() {
	Dir := _CMG_CorpusDir() . "\op_copy_if_absent"
	Model := _CMG_Parse(Dir . "\input.toml")
	Expected := _CMG_Parse(Dir . "\expected.toml")
	Registry := ConfigMigrateLoadRegistry(Dir . "\migrations.toml")
	ConfigMigrateApplySteps(Model, Registry, "ahk", 1)
	Source := Model["source"]["records"]
	Copied := Model["destination"]["records"]
	Sibling := Model["sibling"]["records"]
	Assert(ConfigMigrateSameValue(Copied, Expected["destination"]["records"]), "copy matches the whole independent expected value")
	Assert(ConfigMigrateSameValue(Sibling, Expected["sibling"]["records"]), "sibling matches the independent expected value")
	Source[1]["palette"][1]["Key"] := "edited source"
	Source.Push(Map("future", "source only"))
	Assert(ConfigMigrateSameValue(Copied, Expected["destination"]["records"]), "source edits cannot change the copy")
	Assert(ConfigMigrateSameValue(Sibling, Expected["sibling"]["records"]), "source edits cannot change the sibling")
	Copied[1]["palette"][1]["key"] := "edited copy"
	Copied[1]["visible"].Value := true
	AssertEqual("lower", Source[1]["palette"][1]["key"], "copy edits cannot change the source's nested Map")
	AssertEqual(false, Source[1]["visible"].Value, "copy edits cannot change the source's typed Boolean")
	Assert(ConfigMigrateSameValue(Sibling, Expected["sibling"]["records"]), "copy edits cannot change another destination")
	Model["source"]["rows"][1][1] := 99
	Assert(ConfigMigrateSameValue(Model["destination"]["rows"], Expected["destination"]["rows"]),
		"nested copied arrays own every child")
}
Test("config migrate: conditional copies own nested values independently (config-migrate-copy-ownership)", _CMG_CopyOwnsNestedValues)

_CMG_CopyPreservesOccupiedNamespaceBytes() {
	Dir := _CMG_CorpusDir() . "\copy_preserves_occupied_namespaces"
	Input := _CMG_Read(Dir . "\input.toml")
	Plan := ConfigMigratePlan(Input, ConfigMigrateLoadRegistry(Dir . "\migrations.toml"), "ahk")
	AssertEqual("migrated", Plan["outcome"], Plan["detail"])
	AssertContains(Plan["candidate"], Input, "conditional copies preserve every source byte, including empty table headers")
}
Test("config migrate: conditional copies retain every occupied namespace byte (config-migrate-copy-bytes)",
	_CMG_CopyPreservesOccupiedNamespaceBytes)

_CMG_CopyPreservesInlineAncestor() {
	Input := _CMG_Read(_CMG_CorpusDir() . "\copy_preserves_occupied_namespaces\inline_ancestor.toml")
	Registry := ConfigMigrateValidateRegistry(_ConfigMigrateParse('[registry]`ncurrent_version = 2`nunstamped_version = 1`n'
		. '[steps.v1_to_v2]`nfrom = 1`nto = 2`ndrivers = ["ahk", "hs", "linux"]`n'
		. 'reason = "Contract: preserve occupied inline namespaces."`n'
		. 'ops = [{ op = "copy_if_absent", section = "source", key = "choice", to_section = "settings.inline.deep", to_key = "child" },'
		. '{ op = "copy_if_absent", section = "source", key = "choice", to_section = "settings", to_key = "inline" }]`n', "inline contract"))
	Plan := ConfigMigratePlan(Input, Registry, "ahk")
	AssertEqual("migrated", Plan["outcome"], Plan["detail"])
	Expected := _ConfigMigrateParse(Input, "independent inline choices")
	Expected["_meta"] := Map("schema_version", 2)
	Assert(ConfigMigrateSameModel(Plan["model"], Expected), "all source choices and the complete inline ancestor survive")
	for Line in StrSplit(Input, "`n") {
		if Line != ""
			AssertContains(Plan["candidate"], Line . "`n", "every original row keeps its exact bytes")
	}
}
Test("config migrate: conditional copies preserve occupied inline namespaces (config-migrate-copy-namespace)", _CMG_CopyPreservesInlineAncestor)

_CMG_ChordPreservesInlineAncestor() {
	Dir := _CMG_CorpusDir() . "\op_move_chord_scalar_ancestor"
	Input := _CMG_Read(Dir . "\inline_ancestor.toml")
	Plan := ConfigMigratePlan(Input, ConfigMigrateLoadRegistry(Dir . "\migrations.toml"), "ahk", _CMG_MigrationContext())
	AssertEqual("migrated", Plan["outcome"], Plan["detail"])
	WithoutStamp := RegExReplace(Plan["candidate"], "\[_meta\]\nschema_version = 2\n\n", "", &Removed, 1)
	AssertEqual(1, Removed)
	AssertEqual(Input, WithoutStamp, "both complete inline records and comments remain byte exact")
}
Test("config migrate: chord handoffs preserve inline ancestor ownership (config-migrate-chord-namespace)", _CMG_ChordPreservesInlineAncestor)

_CMG_ChordContextOwnsKnownActions() {
	Context := _CMG_MigrationContext(), Actions := Context["assignable_actions"]
	AssertTrue(Actions.Has("none"), "NONE comes from the real action catalogue")
	AssertTrue(Actions.Has("open_hotstrings_editor"), "the editor comes from the real action catalogue")
	AssertTrue(Actions.Has("cmd_ctrl_option_shift_comma"), "the actual modifier matrix is complete")
	AssertFalse(Actions.Has("future_action"), "unknown strings do not become recognized choices")
	AssertFalse(Actions.Has("alt_d"), "native aliases are not persisted action identities")
	AssertFalse(Actions.Has("_modifier_chords_placeholder"), "picker metadata is not an action")
}
Test("config migrate: chord context uses actual offered actions (config-migrate-chord-context)", _CMG_ChordContextOwnsKnownActions)

_CMG_ChordRequiresContext() {
	Dir := _CMG_CorpusDir() . "\op_move_chord_false"
	Input := _CMG_Read(Dir . "\input.toml")
	Registry := ConfigMigrateLoadRegistry(Dir . "\migrations.toml")
	Raised := false
	try ConfigMigratePlan(Input, Registry, "ahk")
	catch as Err {
		Raised := true
		AssertContains(Err.Message, "missing chord action context")
	}
	AssertTrue(Raised, "no legacy cleanup can be authorized without actual catalogue context")
	AssertEqual(Input, _CMG_Read(Dir . "\input.toml"), "the entire legacy source remains unchanged")
}
Test("config migrate: absent chord context refuses legacy cleanup (config-migrate-chord-context)", _CMG_ChordRequiresContext)

_CMG_ImportRequiresCompanion() {
	Dir := _CMG_CorpusDir() . "\op_import_companion"
	Input := _CMG_Read(Dir . "\input.toml")
	Registry := ConfigMigrateLoadRegistry(Dir . "\migrations.toml")
	Raised := false
	try ConfigMigratePlan(Input, Registry, "ahk", _CMG_MigrationContext())
	catch as Err {
		Raised := true
		AssertContains(Err.Message, "the companion tap_hold.toml")
	}
	AssertTrue(Raised, "an import without the companion the driver must hand refuses")
	AssertEqual(Input, _CMG_Read(Dir . "\input.toml"), "the source remains unchanged")
}
Test("config migrate: an import without its companion refuses (config-migrate-import-companion)", _CMG_ImportRequiresCompanion)

; A condition reads a malformed companion as holding nothing, and refuses one
; the driver did not hand, as the Lua engine does.
_CMG_ConditionCompanion() {
	Op := Map("op", "set_if_absent_when", "section", "out", "key", "k", "value", "v",
		"when", [Map("file", "tap_hold.toml", "section", "keys.a", "key", "hold", "absent", TOML_Bool(true))])
	Model := Map()
	_ConfigMigrateApplyOp(Model, Op, Map("companions",
		Map("tap_hold.toml", Map("status", "ok", "content", '[keys.a]`nhold = "nav"`nlist = [1,'))))
	AssertEqual("v", Model["out"]["k"], "a malformed companion holds nothing")
	AssertThrows(() => _ConfigMigrateApplyOp(Map(), Op, Map()), "a companion never handed must refuse")
}
Test("config migrate: a condition reads a malformed companion as empty (config-migrate-condition)", _CMG_ConditionCompanion)

_CMG_StampOnlyPreservesExactRecords() {
	Dir := _CMG_CorpusDir() . "\copy_preserves_occupied_namespaces"
	Input := _CMG_Read(Dir . "\input.toml")
	Registry := ConfigMigrateLoadRegistry(Dir . "\migrations.toml")
	OldMeta := '[_meta] # metadata owner`nschema_version = 1.0 # retain this comment`nunknown = "keep"`n`n'
	NewMeta := StrReplace(OldMeta, "= 1.0", "= 2")
	Missing := '[_meta]`nunknown = "keep"`n`n'
	TightMeta := '[_meta]`nschema_version = 1.0#metadata-owner`nunknown = "keep"`n`n'
	Cases := [
		{ Source: TightMeta . Input, Expected: StrReplace(TightMeta, "1.0#", "2#") . Input },
		{ Source: OldMeta . Input, Expected: NewMeta . Input },
		{ Source: Missing . Input, Expected: '[_meta]`nschema_version = 2`nunknown = "keep"`n`n' . Input },
		{ Source: Chr(0xFEFF) . StrReplace(OldMeta . Input, "`n", "`r`n"),
			Expected: Chr(0xFEFF) . StrReplace(NewMeta . Input, "`n", "`r`n") },
		{ Source: RTrim(OldMeta . Input, "`n"), Expected: RTrim(NewMeta . Input, "`n") },
		{ Source: Input . "[_meta]", Expected: Input . "[_meta]`nschema_version = 2`n" }
	]
	for CaseInfo in Cases {
		Plan := ConfigMigratePlan(CaseInfo.Source, Registry, "ahk")
		AssertEqual("migrated", Plan["outcome"], Plan["detail"])
		AssertEqual(CaseInfo.Expected, Plan["candidate"], "only the metadata stamp may change")
	}
}
Test("config migrate: stamp-only plans preserve comments, BOM, EOL and final rows (config-migrate-stamp-bytes)",
	_CMG_StampOnlyPreservesExactRecords)

; The boot transaction on a real file: backup, publication or refusal.
_CMG_CorpusBootTransactions() {
	global _CMG_STAMP
	Ran := 0
	for CaseInfo in _CMG_Cases() {
		Spec := CaseInfo["spec"]
		if !_CMG_Has(Spec["drivers"], "ahk")
			continue
		Ran += 1
		Name := CaseInfo["name"]
		Registry := CaseInfo["registry"]
		Dir := _CMG_NewDir()
		try {
			Path := Dir . "\config.toml"
			Input := _CMG_Read(CaseInfo["input"])
			AssertTrue(FSWriteDurable(Path, Input), Name . ": the fixture config must be written")
			Result := ConfigMigrateRun(Path, Registry, _CMG_STAMP, 0, 0, _CMG_CaseContext(CaseInfo))
			AssertEqual(Spec["outcome"], Result["status"], Name . ": boot status (" . Result["detail"] . ")")
			Backup := ConfigMigrateBackupPath(Path, Registry["current"], _CMG_STAMP)
			if (Spec["outcome"] == "migrated") {
				AssertEqual(0, Result["read_only"], Name . ": a migrated file stays writable")
				AssertEqual(Backup, Result["backup"], Name . ": the backup sits next to the file")
				Assert(FSUtf8ExactMatches(Backup, Input), Name . ": the backup holds the exact old bytes")
				Assert(ConfigMigrateSameModel(_CMG_Parse(Path), _CMG_Parse(CaseInfo["expected"])),
					Name . ": the published file reads as expected.toml")
				Published := _CMG_Read(Path)
				Again := ConfigMigrateRun(Path, Registry, "20990101-000001", 0, 0, _CMG_CaseContext(CaseInfo))
				AssertEqual("current", Again["status"], Name . ": a second boot finds the file current")
				Assert(FSUtf8ExactMatches(Path, Published), Name . ": a current file is not rewritten")
				AssertFalse(FileExist(ConfigMigrateBackupPath(Path, Registry["current"], "20990101-000001")),
					Name . ": a current file is not backed up")
			} else if (Spec["outcome"] == "current") {
				AssertEqual(0, Result["read_only"])
				Assert(FSUtf8ExactMatches(Path, Input), Name . ": a current file is not rewritten")
				AssertFalse(FileExist(Backup), Name . ": a current file is not backed up")
			} else {
				AssertEqual(1, Result["read_only"], Name . ": the session becomes read-only")
				Assert(FSUtf8ExactMatches(Path, Input), Name . ": a refused file keeps its exact bytes")
				AssertFalse(FileExist(Backup), Name . ": a refused file is not backed up")
				Assert(TOML_WriteRefusal(Path) != "", Name . ": later writes are refused")
				AssertFalse(TOML_BatchWrite(Path, [{ Section: "gestures", Key: "enabled", Value: TOML_Bool(false) }]),
					Name . ": a later batch write must refuse")
				Assert(FSUtf8ExactMatches(Path, Input), Name . ": the refused write changed nothing")
			}
		} finally DirDelete(Dir, true)
	}
	Assert(Ran > 0, "the corpus must hold boot cases for ahk")
}
Test("config migrate: the boot transaction backs up, publishes or refuses every corpus case "
	. "(config-migrate-boot-corpus)", _CMG_CorpusBootTransactions)





; ==============================
; ==============================
; ======= 2/ Boot guards =======
; ==============================
; ==============================

_CMG_NewerFileIsLoggedAndReadOnly() {
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Newer := "[_meta]`nschema_version = 999`n`n[gestures]`nenabled = true`n"
		AssertTrue(FSWriteDurable(Path, Newer))
		Result := ConfigMigrateRun(Path)
		AssertEqual("newer", Result["status"])
		Ring := _CMG_RingText()
		Assert(InStr(Ring, "Config migration of '" . Path . "' refused (newer)", true),
			"the refusal must reach the log")
		Built := TOML_BuildUpdatedContent(Path, [{ Section: "gestures", Key: "enabled", Value: TOML_Bool(false) }])
		AssertEqual("error", Built["status"], "a transactional candidate over the refused file must refuse too")
		Assert(FSUtf8ExactMatches(Path, Newer), "the refused file keeps its exact bytes")
	} finally DirDelete(Dir, true)
}
Test("config migrate: a newer config logs its refusal and refuses candidate rendering "
	. "(config-migrate-newer-read-only)", _CMG_NewerFileIsLoggedAndReadOnly)

; The chain was squashed to v2: v1 has no path left.
_CMG_SquashedRegistry() {
	return ConfigMigrateValidateRegistry(_ConfigMigrateParse(
		"[registry]`ncurrent_version = 3`nunstamped_version = 1`noldest_version = 2`n`n"
		. '[steps.v2_to_v3]`nfrom = 2`nto = 3`ndrivers = ["ahk"]`nreason = "r"`n'
		. 'ops = [{ op = "delete", section = "gestures", key = "old_toggle" }]`n',
		"the squashed test registry"))
}

_CMG_OlderFileIsRefusedInWords(Older) {
	global _CMG_STAMP
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		AssertTrue(FSWriteDurable(Path, Older))
		Result := ConfigMigrateRun(Path, _CMG_SquashedRegistry(), _CMG_STAMP)
		AssertEqual("unsupported", Result["status"])
		AssertEqual(1, Result["read_only"])
		Assert(InStr(Result["detail"], "oldest this build migrates is v2", true), Result["detail"])
		Assert(FSUtf8ExactMatches(Path, Older), "the refused file keeps its exact bytes")
		AssertFalse(FileExist(ConfigMigrateBackupPath(Path, 3, _CMG_STAMP)), "no backup is written over anything")
		Built := TOML_BuildUpdatedContent(Path, [{ Section: "gestures", Key: "enabled", Value: TOML_Bool(false) }])
		AssertEqual("error", Built["status"], "a transactional candidate over the refused file must refuse too")
		Assert(FSUtf8ExactMatches(Path, Older), "the refused file still keeps its exact bytes")
	} finally DirDelete(Dir, true)
}
Test("config migrate: a stamp below the oldest version is refused and left byte for byte "
	. "(config-migrate-older-refused)", _CMG_OlderFileIsRefusedInWords.Bind(
	"[_meta]`nschema_version = 1`n`n[gestures]`nold_toggle = false`n"))

_CMG_NoStampIsCurrent() {
	global _CMG_STAMP
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Handwritten := "# by hand`n[gestures]`nold_toggle = false`n"
		AssertTrue(FSWriteDurable(Path, Handwritten))
		Result := ConfigMigrateRun(Path, _CMG_SquashedRegistry(), _CMG_STAMP)
		AssertEqual("current", Result["status"])
		AssertEqual(0, Result["read_only"])
		Assert(FSUtf8ExactMatches(Path, Handwritten), "no step ran and nothing was written")
		AssertFalse(FileExist(ConfigMigrateBackupPath(Path, 3, _CMG_STAMP)), "nothing is backed up")
		AssertEqual("", TOML_WriteRefusal(Path), "the session can save it")
	} finally DirDelete(Dir, true)
}
Test("config migrate: a file with no stamp is current once the chain was squashed "
	. "(config-migrate-no-stamp-current)", _CMG_NoStampIsCurrent)

_CMG_OldestVersionStillMigrates() {
	global _CMG_STAMP
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		AssertTrue(FSWriteDurable(Path, "[_meta]`nschema_version = 2`n`n[gestures]`nold_toggle = false`n"))
		Result := ConfigMigrateRun(Path, _CMG_SquashedRegistry(), _CMG_STAMP)
		AssertEqual("migrated", Result["status"])
		AssertEqual(2, Result["from"])
	} finally DirDelete(Dir, true)
}
Test("config migrate: a file at the oldest version still climbs the chain "
	. "(config-migrate-older-refused)", _CMG_OldestVersionStillMigrates)

_CMG_OlderFileNamesItsCauseInWords() {
	global ConfigurationFile
	Dir := _CMG_NewDir()
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : ""
	try {
		ConfigurationFile := Dir . "\config.toml"
		; What ErgoptiPlus 1.0.7 and 1.0.8 wrote: released, yet below the squashed floor.
		Old := "[_meta]`nschema_version = 16`n`n[gestures]`nenabled = true`n"
		AssertTrue(FSWriteDurable(ConfigurationFile, Old))
		AssertEqual("unsupported", ConfigMigrateBoot(ConfigurationFile)["status"])
		AssertTrue(ConfigOlderSchemaReadOnly(), "the session names the old file as the cause")
		AssertFalse(ConfigNewerSchemaReadOnly(), "an old file is not a newer one")
		Messages := []
		AssertTrue(ConfigNotifyOlderSchemaAtBoot((Message, *) => Messages.Push(Message)))
		AssertEqual(1, Messages.Length)
		AssertEqual(t("config.read_only.older_schema"), Messages[1], "the user reads the sentence, not a key")
		AssertFalse(Messages[1] == "config.read_only.older_schema", "the locale carries the sentence")
		Assert(InStr(Messages[1], "1.0.9"), "the sentence names the release that bridges the file")
		ConfigReportPersistenceFailure("the test", (Message, *) => Messages.Push(Message))
		AssertEqual(t("config.read_only.older_schema"), Messages[2], "a refused save repeats the cause")
		AssertEqual("menu.read_only.older_schema", _LLM_Menu_ConfigBlockReason(), "the native parents name the cause")
		Assert(FSUtf8ExactMatches(ConfigurationFile, Old), "every check leaves the exact bytes")
	} finally {
		ConfigurationFile := Saved
		DirDelete(Dir, true)
	}
}
Test("config migrate: an old file says what to do at boot, on a refused save and in the menus "
	. "(config-migrate-older-refused)", _CMG_OlderFileNamesItsCauseInWords)

_CMG_AbsentFileIsLeftAlone() {
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Result := ConfigMigrateRun(Path)
		AssertEqual("absent", Result["status"])
		AssertEqual(0, Result["read_only"])
		AssertFalse(FileExist(Path), "no config is created")
		AssertEqual("", TOML_WriteRefusal(Path))
	} finally DirDelete(Dir, true)
}
Test("config migrate: an absent config.toml is left for onboarding (config-migrate-absent)",
	_CMG_AbsentFileIsLeftAlone)

; A migration step: v1 renames hotstrings.dynamic.datefr.
_CMG_OneStepRegistry() {
	return ConfigMigrateValidateRegistry(_ConfigMigrateParse(
		"[registry]`ncurrent_version = 2`nunstamped_version = 1`n`n"
		. '[steps.v1_to_v2]`nfrom = 1`nto = 2`ndrivers = ["ahk"]`nreason = "r"`n'
		. 'ops = [{ op = "rename", section = "hotstrings.dynamic", key = "datefr", to_key = "date_fr" }]`n',
		"the test registry"))
}

_CMG_FailedBackupAndConcurrentEditKeepTheFile() {
	global _CMG_STAMP
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Source := "[hotstrings.dynamic]`ndatefr = true`n"
		AssertTrue(FSWriteDurable(Path, Source))
		Result := ConfigMigrateRun(Path, _CMG_OneStepRegistry(), _CMG_STAMP, (*) => 0)
		AssertEqual("failed", Result["status"], "a refused backup fails the migration")
		AssertEqual(1, Result["read_only"])
		Assert(FSUtf8ExactMatches(Path, Source), "a refused backup leaves the file untouched")

		Other := Dir . "\edited.toml"
		AssertTrue(FSWriteDurable(Other, Source))
		Edited := Source . "`n[layout]`nedited = true`n"
		EditingBackup(BackupPath, Content) {
			FSWriteCreateDurable(BackupPath, Content)
			FSWriteDurable(Other, Edited)
			return 1
		}
		Result := ConfigMigrateRun(Other, _CMG_OneStepRegistry(), _CMG_STAMP, EditingBackup)
		AssertEqual("failed", Result["status"], "an edit made after the read fails the publication")
		Assert(FSUtf8ExactMatches(Other, Edited), "the edit made after the read survives")
	} finally DirDelete(Dir, true)
}
Test("config migrate: a refused backup or a concurrent edit leaves the file untouched "
	. "(config-migrate-backup-and-edit)", _CMG_FailedBackupAndConcurrentEditKeepTheFile)

_CMG_UnparsableFileIsRefused() {
	global _CMG_STAMP
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Broken := '[gestures]`nitems = [`n"a",`n'
		AssertTrue(FSWriteDurable(Path, Broken))
		Result := ConfigMigrateRun(Path, _CMG_OneStepRegistry(), _CMG_STAMP)
		AssertEqual("failed", Result["status"])
		AssertEqual(1, Result["read_only"])
		Assert(FSUtf8ExactMatches(Path, Broken), "the broken file keeps its exact bytes")
	} finally DirDelete(Dir, true)
}
Test("config migrate: a file the reader cannot fully parse is refused, never rewritten "
	. "(config-migrate-unparsable)", _CMG_UnparsableFileIsRefused)

; The shared registry-defect corpus: the loader accepts the control and rejects
; every defect the Lua engine and the JS reference reject too.
_CMG_RegistryLoaderRejectsDefects() {
	global _SharedDir
	Corpus := _SharedDir . "\tests\corpus\config_migration_registries"
	Index := _CMG_Parse(Corpus . "\cases.toml")["corpus"]
	Control := ConfigMigrateLoadRegistry(Corpus . "\" . Index["control"] . ".toml")
	AssertEqual(2, Control["current"], "the control registry must be accepted")
	Rejected := 0
	for Name in Index["rejected"] {
		Path := Corpus . "\" . Name . ".toml"
		_CMG_Parse(Path)
		AssertThrows(() => ConfigMigrateLoadRegistry(Path), Name . " must be rejected")
		Rejected += 1
	}
	Assert(Rejected >= 20, "expected at least 20 rejected registries, found " . Rejected)
	Shipped := ConfigMigrateShippedRegistry()
	Assert(Shipped["steps"].Length >= 1
		&& Shipped["steps"].Length == Shipped["current"] - Shipped["oldest"],
		"the shipped registry is a gap-free chain with at least one step")
	AssertEqual(Shipped["current"], ConfigMigrateCurrentVersion())
}
Test("config migrate: the registry loader accepts the control and rejects every shared registry "
	. "defect (config-migrate-registry)", _CMG_RegistryLoaderRejectsDefects)





; ================================
; ================================
; ======= 3/ Driver wiring =======
; ================================
; ================================

; The full save stamps what the boot migration reads.
_CMG_FullSaveStampsTheCurrentVersion() {
	global _LLM_Menu
	Menu := _HSDeepCloneMap(_LLM_Menu)
	Menu["onboarding_seen"] := false
	Menu["app_profile_overrides"] := Map()
	Menu["user_profiles"] := []
	Stamps := []
	for Update in _ConfigCollectFullSaveUpdates(ManifestBuildFeaturesMap(), Menu) {
		if (Update.Section == "_meta" && Update.Key == "schema_version")
			Stamps.Push(Update.Value)
	}
	AssertEqual(1, Stamps.Length, "a full save stamps the version exactly once")
	AssertEqual(ConfigMigrateCurrentVersion(), Stamps[1],
		"a full save must stamp the registry's current version, not a literal")
}
Test("config migrate: the full save stamps the registry's current version "
	. "(config-migrate-full-save-stamp)", _CMG_FullSaveStampsTheCurrentVersion)

; The boot migrates before the first read of config.toml and before every
; producer that can save it; the entry script cannot run headless, so its
; order is read from the source.
_CMG_BootMigratesBeforeAnyReaderOrWriter() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	Body := ""
	try Body := FileRead(WindowsDir . "\Ergoptia.ahk", "UTF-8")
	Assert(Body != "", "Ergoptia.ahk must be readable")
	Migrate := InStr(Body, "`nConfigMigrateBoot(ConfigurationFile)")
	Snapshot := InStr(Body, "`nglobal _IniCache := ParseConfigTomlFile(ConfigurationFile)")
	Apply := InStr(Body, "ApplyBootConfigToml(Features,")
	FullSave := InStr(Body, "_ConfigQueueFullSave(CONFIG_FULL_SAVE_BOOT_DELAY_MS")
	Assert(Migrate > 0 && Snapshot > 0 && Apply > 0 && FullSave > 0,
		"every boot marker must still exist in Ergoptia.ahk")
	Assert(Migrate < Snapshot && Snapshot < Apply && Apply < FullSave,
		"the migration runs before the boot snapshot, ApplyBootConfigToml and the boot full save")
	StrReplace(Body, "ConfigMigrateBoot(", , , &Calls)
	AssertEqual(1, Calls, "the boot migrates exactly once")
}
Test("config migrate: the boot migrates config.toml before reading or saving it "
	. "(config-migrate-boot-order)", _CMG_BootMigratesBeforeAnyReaderOrWriter)

; A config.toml the session must not write keeps every full save disarmed.
_CMG_ReadOnlyConfigBlocksFullSaves() {
	global ConfigurationFile
	Dir := _CMG_NewDir()
	Previous := ConfigurationFile
	try {
		Path := Dir . "\config.toml"
		AssertTrue(FSWriteDurable(Path, "[_meta]`nschema_version = 999`n"))
		AssertEqual("newer", ConfigMigrateRun(Path)["status"])
		ConfigurationFile := Path
		AssertFalse(ConfigFullStateCanPersist(), "full saves stay disarmed for a read-only config")
	} finally {
		ConfigurationFile := Previous
		DirDelete(Dir, true)
	}
}
Test("config migrate: a read-only config.toml keeps every full save disarmed "
	. "(config-migrate-full-save-read-only)", _CMG_ReadOnlyConfigBlocksFullSaves)

; A file this build creates carries this build's version; an existing file
; keeps its own, since stamping it would skip the steps it still needs.
_CMG_OnlyANewFileIsStamped() {
	Dir := _CMG_NewDir()
	try {
		Path := Dir . "\config.toml"
		Updates := ConfigMigrateStampNewFile([{ Section: "script", Key: "locale", Value: "fr" }], Path)
		AssertEqual(2, Updates.Length, "a file about to be created gets the stamp")
		AssertEqual("_meta", Updates[2].Section)
		AssertEqual("schema_version", Updates[2].Key)
		AssertEqual(ConfigMigrateCurrentVersion(), Updates[2].Value)
		AssertTrue(FSWriteDurable(Path, '[script]`nlocale = "en"`n'))
		AssertEqual(1, ConfigMigrateStampNewFile([{ Section: "script", Key: "locale", Value: "fr" }], Path).Length,
			"an existing file is never stamped by a writer")
	} finally DirDelete(Dir, true)
	Body := _DriverFuncBody("_Onboarding_Commit")
	Assert(Body != "", "_Onboarding_Commit must be found")
	Assert(InStr(Body, "ConfigMigrateStampNewFile(updates, CandidateConfig)", true) > 0,
		"the wizard stamps the config.toml it creates")
}
Test("config migrate: only a config.toml this build creates is stamped by a writer "
	. "(config-migrate-stamp-new-file)", _CMG_OnlyANewFileIsStamped)


_CMG_SemanticSourceAndCandidateProofs() {
	Registry := _CMR_CopyRegistry()
	Duplicate := '[source]`nchoice="legitimate"`n[future]`na.b=1`na."b"=2`n'
	Before := _ConfigMigrateParse(Duplicate, "legacy dotted source projection")
	AssertEqual(1, Before["future"]["a.b"])
	AssertEqual(2, Before["future"]['a."b"'], "the flat model cannot observe the semantic duplicate")
	Plan := ConfigMigratePlan(Duplicate, Registry, "ahk")
	AssertEqual("failed", Plan["outcome"], "an unrelated malformed namespace cannot authorize publication")
	AssertFalse(Plan.Has("candidate"))
	AssertContains(Plan["detail"], "Duplicate TOML semantic assignment")

	; move_section owns its source shape, so nothing respells this dotted
	; parent first: only the candidate proof can refuse the new header.
	Source := '[source]`nchoice="legitimate"`n[foo]`nbar.future=1`n'
	Registry := _CMR_TargetRegistry("move_section")
	Before := _ConfigMigrateParse(Source, "dotted parent before")
	After := ConfigMigrateApplySteps(_ConfigMigrateClone(Before), Registry, "ahk", 1)
	Updates := _ConfigMigrateWriterBatch(Before, After, &Drops)
	Built := _ConfigMigrateRenderRecords(Source, Updates, Drops)
	Assert(ConfigMigrateSameModel(After, _ConfigMigrateParse(Built["content"], "legacy dotted candidate projection")),
		"the old flat candidate readback cannot detect the redeclared dotted parent")
	AssertThrows(TOML_ParseDocument.Bind(Built["content"]), "the independent semantic namespace owner rejects the candidate")
	Plan := ConfigMigratePlan(Source, Registry, "ahk")
	AssertEqual("failed", Plan["outcome"], "candidate namespace validation precedes publication")
	AssertFalse(Plan.Has("candidate"))
	AssertContains(Plan["detail"], "Duplicate or closed TOML table namespace")
}
Test("config migrate: exact semantic source and candidate namespaces precede publication (config-migrate-dotted-document)",
	_CMG_SemanticSourceAndCandidateProofs)

_CMG_SemanticProofPreservesUnownedValues() {
	Foreign := 'future.a.b = 1`n"future.a.b" = "literal dot"`n'
		. '[[profiles]]`nshortcut.key="first"`n[[profiles]]`nshortcut.key="second"`n'
		. '[legacy]`ntext = ' . "O'Brien" . '`nshape = { rows=[{ flag=false, count=0, text="001" }] }`n'
	Source := Foreign . '[source]`nchoice="legitimate"`n'
	Plan := ConfigMigratePlan(Source, _CMR_CopyRegistry(), "ahk")
	AssertEqual("migrated", Plan["outcome"], Plan["detail"])
	; The metadata owner inserts its new table before the first physical header,
	; after root values. Pin the entire independent byte image, including that
	; owned insertion, rather than assuming all foreign records are contiguous.
	Expected := 'future.a.b = 1`n"future.a.b" = "literal dot"`n'
		. '[_meta]`nschema_version = 2`n`n'
		. '[[profiles]]`nshortcut.key="first"`n[[profiles]]`nshortcut.key="second"`n'
		. '[legacy]`ntext = ' . "O'Brien" . '`nshape = { rows=[{ flag=false, count=0, text="001" }] }`n'
		. '[source]`nchoice="legitimate"`n`n[destination]`nchoice = "legitimate"`n'
	Assert(StrCompare(Plan["candidate"], Expected, true) == 0,
		"all unknown source bytes and the exact owned metadata and destination insertions remain exact")
	Document := TOML_ParseDocument(Plan["candidate"])
	AssertEqual(1, Document["future"]["a"]["b"])
	AssertEqual("literal dot", Document["future.a.b"])
	AssertEqual(2, Document["profiles"].Length)
	AssertEqual("first", Document["profiles"][1]["shortcut"]["key"])
	AssertEqual("second", Document["profiles"][2]["shortcut"]["key"])
	AssertEqual("O'Brien", Document["legacy"]["text"], "an unowned legacy bare scalar retains its existing contract")
	AssertTrue(Document["legacy"]["shape"]["rows"][1]["flag"] is TOML_Bool)
	AssertTrue(Document["legacy"]["shape"]["rows"][1]["count"] is Integer)
	AssertTrue(Document["legacy"]["shape"]["rows"][1]["text"] is String)
	AssertEqual("legitimate", Document["destination"]["choice"])
}
Test("config migrate: semantic proof preserves valid unknown and legacy values (config-migrate-dotted-document-preservation)",
	_CMG_SemanticProofPreservesUnownedValues)

_CMG_CurrentSemanticRefusalOwnsBoot() {
	global _CMG_STAMP
	Directory := _CMG_NewDir(), Calls := { Backup: 0, Publish: 0 }
	Backup(Path, Bytes) {
		Calls.Backup += 1
		return 1
	}
	Publish(Path, Candidate, Source) {
		Calls.Publish += 1
		return ""
	}
	Path := Directory . "\config.toml"
	Source := '[_meta]`nschema_version=2`n[future]`na.b=1`na."b"=2`n'
	try {
		AssertTrue(FSWriteDurable(Path, Source))
		Legacy := _ConfigMigrateParse(Source, "current flat source projection")
		AssertEqual("current", ConfigMigrateClassify(Legacy, _CMR_CopyRegistry(), &Version),
			"a current stamp alone cannot prove semantic source ownership")
		Result := ConfigMigrateRun(Path, _CMR_CopyRegistry(), _CMG_STAMP, Backup, Publish)
		AssertEqual("failed", Result["status"])
		AssertEqual(1, Result["read_only"])
		AssertEqual(0, Calls.Backup, "callbacks only observe: no backup before source proof")
		AssertEqual(0, Calls.Publish, "the exact publication owner receives no unsafe candidate")
		AssertContains(Result["detail"], "Duplicate TOML semantic assignment")
		AssertTrue(FSUtf8ExactMatches(Path, Source))
		AssertFalse(TOML_BatchWrite(Path, [{ Section: "future", Key: "value", Value: 7 }]))
		AssertTrue(FSUtf8ExactMatches(Path, Source), "later writes retain the actual owner's refusal")
	} finally {
		if _TOML_WriteRefusals().Has(Path)
			_TOML_WriteRefusals().Delete(Path)
		DirDelete(Directory, true)
	}
}
Test("config migrate: current-version boot still requires the exact semantic source proof (config-migrate-dotted-document-boot)",
	_CMG_CurrentSemanticRefusalOwnsBoot)

_CMG_SemanticSnapshotKeepsStampAuthority(Literal, ExpectedStatus) {
	Dir := _CMG_NewDir(), Path := Dir . "\config.toml"
	Source := 'hotstrings.trigger_char = "@"`n[_meta]`nschema_version = ' . Literal . "`n"
	Calls := { Backup: 0, Publish: 0 }
	Backup(Destination, Content) {
		Calls.Backup += 1
		return 1
	}
	Publish(Destination, Candidate, Previous) {
		Calls.Publish += 1
		return ""
	}
	try {
		AssertTrue(FSWriteDurable(Path, Source))
		; Custom migration ports exercise the algorithm, not native read authority.
		AssertEqual(ExpectedStatus, ConfigMigrateBoot(Path)["status"])
		Result := ConfigMigrateRun(Path, 0, "semantic-snapshot", Backup, Publish)
		AssertEqual(ExpectedStatus, Result["status"])
		AssertEqual(0, Calls.Backup)
		AssertEqual(0, Calls.Publish)
		Cache := ParseConfigTomlFile(Path)
		AssertEqual("@", IniCacheGet(Cache, "hotstrings", "trigger_char"),
			"the reader consumes the admitted setting without inventing stamp authority")
		if ExpectedStatus == "current" {
			AssertEqual("", TOML_WriteRefusal(Path))
			AssertTrue(TOML_ConfigBatchWrite(Path, [{ Section: "hotstrings", Key: "trigger_char", Value: "@" }]))
		} else {
			AssertEqual(1, Result["read_only"])
			Reason := TOML_WriteRefusal(Path)
			Assert(Reason != "", "the actual migration owns the session write refusal")
			ParseConfigTomlFile(Path)
			AssertEqual(Reason, TOML_WriteRefusal(Path), "repeated semantic reads never clear invalid/newer stamp refusal")
			AssertFalse(TOML_BatchWrite(Path, [{ Section: "hotstrings", Key: "trigger_char", Value: "!" }]))
			Built := TOML_BuildUpdatedContent(Path, [{ Section: "hotstrings", Key: "trigger_char", Value: "!" }])
			AssertEqual("error", Built["status"])
		}
		AssertTrue(FSUtf8ExactMatches(Path, Source), "boot consumption must not rewrite any source bytes")
	} finally _CMJ_Cleanup(Dir, Path)
}
_CMG_SemanticCurrentSourceConsumesRootSettings() {
	_CMG_SemanticSnapshotKeepsStampAuthority(String(ConfigMigrateCurrentVersion()), "current")
}
_CMG_SemanticInvalidStampsStayReadOnly() {
	_CMG_SemanticSnapshotKeepsStampAuthority('"10"', "invalid")
	_CMG_SemanticSnapshotKeepsStampAuthority("false", "invalid")
	_CMG_SemanticSnapshotKeepsStampAuthority("999", "newer")
}
Test("config migrate: a current semantic snapshot consumes root settings without rewriting (config-semantic-snapshot)",
	_CMG_SemanticCurrentSourceConsumesRootSettings)
Test("config migrate: semantic readers cannot clear invalid/newer stamp write refusal (config-semantic-snapshot)",
	_CMG_SemanticInvalidStampsStayReadOnly)





; ===========================================================
; ===========================================================
; ======= Registry cross-check by source content hash =======
; ===========================================================
; ===========================================================

_CMG_RegistryHashCrossCheck() {
	Counts := _PerfCountersOwner().Counts
	Dir := A_Temp . "\ergopti_registry_hash_" . A_TickCount
	Path := Dir . "\migrations.toml"
	Shipped := FSReadUtf8Exact(ConfigMigrateRegistryPath())
	try {
		DirCreate(Dir)
		AssertTrue(FSWriteDurable(Path, Shipped))
		; An authoritative load of this exact text records the pristine registry.
		Live := ConfigRegistryCacheLoad(Path, Dir . "\cache.bin", "0123456789012345678901234567890123456789012345678901234567890123")
		Matches := Counts.Get("config_migrate.registry_source_hash_match", 0)
		Parsed := Counts.Get("config_migrate.registry_source_parsed", 0)
		Fresh := ConfigMigrateLoadRegistry(Path)
		AssertEqual(Matches + 1, Counts.Get("config_migrate.registry_source_hash_match", 0),
			"unchanged content is matched by hash instead of parsed")
		AssertEqual(Parsed, Counts.Get("config_migrate.registry_source_parsed", 0))
		Assert(Fresh != Live, "the cross-check copy is independent of the live registry")
		Assert(ConfigMigrateSameValue(Fresh, Live),
			"and equal to it")
		Fresh["steps"].Push(Map())
		Assert(ConfigMigrateSameValue(ConfigMigrateLoadRegistry(Path)["steps"], Live["steps"]),
			"mutating a returned copy cannot change the next cross-check")
		; Live registry mutated after load: the cross-check copy still exposes the difference.
		Live["steps"].Push(Map())
		Assert(!ConfigMigrateSameValue(ConfigMigrateLoadRegistry(Path)["steps"], Live["steps"]),
			"a registry mutated after load is still caught by comparing with the pristine copy")
		Live["steps"].Pop()
		; Changed content is parsed again, never matched.
		AssertTrue(FSWriteDurable(Path, Shipped . "`n# trailing comment`n"))
		Before := Counts.Get("config_migrate.registry_source_parsed", 0)
		ConfigMigrateLoadRegistry(Path)
		AssertEqual(Before + 1, Counts.Get("config_migrate.registry_source_parsed", 0),
			"changed content is parsed and validated")
		; Invalid content is refused.
		AssertTrue(FSWriteDurable(Path, "[[steps"))
		AssertThrows(() => ConfigMigrateLoadRegistry(Path), "invalid migrations.toml is refused")
		; Removed content is refused although its text was validated before.
		FileDelete(Path)
		AssertThrows(() => ConfigMigrateLoadRegistry(Path), "a removed migrations.toml is refused")
	} finally try DirDelete(Dir, true)
}
Test("config migrate: the registry cross-check matches by content hash and still refuses changed, invalid or removed sources (config-registry-hash)",
	_CMG_RegistryHashCrossCheck)

_CMGS_ForeignStage(Collision) {
	Root := A_Temp . "\ergopti_config_migration_stage_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999)
	Path := Root . "\config.toml", Created := false
	Owner := FSWriteReplaceOwned, HadOwn := Owner.HasOwnProp("Call")
	if HadOwn
		SavedCall := Owner.GetOwnPropDesc("Call")
	Installed := false
	State := {hits: 0, stagePath: "", sentinelBytes: 0, createdSentinel: 0, originalEntered: 0, originalCompleted: 0}
	Source := '[hotstrings.dynamic]`ndatefr = "Original"`n'
	Sentinel := "Foreign migration stage: é😀 unchanged"
	Observe(This, Target, Content, Suffix, &Detail := "", StageFn := 0,
			BeforePublishFn := 0, AdmissionFn := 0, ReplaceExisting := true,
			&Publication := 0, FlushFn := 0) {
		Mine := (Target is String) && StrCompare(Target, Path, true) == 0
		CreateOriginal(Folder, Name, Attributes) {
			SplitPath(Path, &Leaf)
			AssertEqual(Leaf . Suffix, Name)
			State.hits += 1
			State.stagePath := Path . Suffix
			if Collision {
				State.createdSentinel := FSWriteCreateDurable(State.stagePath, Sentinel)
				AssertEqual(1, State.createdSentinel, "the foreign migration stage is actually created exclusively")
				State.sentinelBytes := FSReadBytesStrict(State.stagePath)
			}
			return StageFn.Call(Folder, Name, Attributes)
		}
		if Mine
			State.originalEntered += 1
		NativeResult := Func.Prototype.Call.Call(This, Target, Content, Suffix, &Detail,
			Mine ? CreateOriginal : StageFn, BeforePublishFn, AdmissionFn, ReplaceExisting, &Publication, FlushFn)
		if Mine
			State.originalCompleted += 1
		return NativeResult
	}
	try {
		Creation := FSCreateDirectoryExclusiveStrict(Root)
		Created := (Creation is Integer) && Creation == 1
		AssertTrue(Created)
		AssertEqual(1, FSWriteCreateDurable(Path, Source))
		Before := FSReadBytesStrict(Path)
		Owner.DefineProp("Call", {Call: Observe})
		Installed := true
		Result := ConfigMigrateRun(Path, _CMG_OneStepRegistry(), "20990101-000000")
		After := FSReadBytesStrict(Path)
		StagePresent := State.stagePath != "" && FSStrictExists(State.stagePath)
		StageBytes := StagePresent ? FSReadBytesStrict(State.stagePath) : Buffer(0)
		_TestPrint("# config-migration-stage collision=" . Collision . " calls=" . State.hits
			. " created_sentinel=" . State.createdSentinel . " original_entered=" . State.originalEntered
			. " original_completed=" . State.originalCompleted
			. " status=" . Result["status"] . " stage_present=" . StagePresent
			. " before_bytes=" . Before.Size . " after_bytes=" . After.Size
			. " detail=" . Result["detail"])
		AssertEqual(1, State.hits, "the actual default migration publisher must reach its real native staging owner")
		AssertEqual(1, State.originalEntered, "the real staging writer must be delegated exactly once")
		AssertEqual(1, State.originalCompleted, "the real original writer must return before business assertions")
		AssertEqual(Collision ? 1 : 0, State.createdSentinel)
		AssertTrue(FSUtf8ExactMatches(Result["backup"], Source), "the actual backup retains the admitted original source")
		if Collision {
			AssertTrue(StagePresent, "a migration cannot rename or delete another owner's stage")
			AssertEqual(State.sentinelBytes.Size, StageBytes.Size)
			AssertEqual(StageBytes.Size, DllCall("ntdll\RtlCompareMemory", "Ptr", State.sentinelBytes,
				"Ptr", StageBytes, "UPtr", StageBytes.Size, "UPtr"), "foreign bytes must remain exact")
			AssertEqual("failed", Result["status"])
			AssertEqual(1, Result["read_only"])
			AssertEqual(Before.Size, After.Size)
			AssertEqual(Before.Size, DllCall("ntdll\RtlCompareMemory", "Ptr", Before,
				"Ptr", After, "UPtr", Before.Size, "UPtr"), "collision refuses all target publication")
		} else {
			AssertEqual("migrated", Result["status"])
			AssertFalse(StagePresent)
			Actual := TOML_ParseDocument(FSReadUtf8Exact(Path))
			AssertEqual(2, Actual["_meta"]["schema_version"])
			AssertEqual("Original", Actual["hotstrings"]["dynamic"]["date_fr"])
			AssertFalse(Actual["hotstrings"]["dynamic"].Has("datefr"))
		}
	} finally {
		if Installed {
			if HadOwn
				Owner.DefineProp("Call", SavedCall)
			else
				Owner.DeleteProp("Call")
		}
		if Created {
			_TOML_InvalidateParseCache(Path)
			Refusals := _TOML_WriteRefusals(), RefusalKey := _TOML_WriteRefusalKey(Path)
			if Refusals.Has(RefusalKey)
				Refusals.Delete(RefusalKey)
			DirDelete(Root, true)
		}
	}
}
for _CMGS_Collision in [true, false]
	Test("config migration stage: foreign collision=" . _CMGS_Collision . " (config-migration-stage-ownership)", _CMGS_ForeignStage.Bind(_CMGS_Collision))

_CMHP_Outcome(Denied) {
	Root := A_Temp . "\ergopti_migration_partial_owner_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999)
	Path := Root . "\config.toml", Created := false
	Owner := FSWriteReplaceOwned, HadOwn := Owner.HasOwnProp("Call"), Installed := false
	if HadOwn
		SavedCall := Owner.GetOwnPropDesc("Call")
	State := {calls: 0, completed: 0, publishedFlushes: 0, nativeFlushAck: 0, handle: -1, handleQuery: -1, handleError: 0}
	Source := '[hotstrings.dynamic]`ndatefr = "Original"`n'
	FlushNative(Handle, Phase) {
		NativeAck := DllCall("kernel32\FlushFileBuffers", "Ptr", Handle, "Int")
		if Phase == "published" {
			State.publishedFlushes += 1
			State.nativeFlushAck := NativeAck
			State.handle := Handle
		}
		if !NativeAck
			throw OSError(A_LastError, "fixture actual private migration flush")
		; The native flush happened; only its typed durable acknowledgement is
		; declined at the published boundary. This is not a claim of OS failure.
		return Denied && Phase == "published" ? 0 : 1
	}
	Observe(This, Target, Content, Suffix, &Detail := "", StageFn := 0,
			BeforePublishFn := 0, AdmissionFn := 0, ReplaceExisting := true,
			&Publication := 0, FlushFn := 0) {
		Mine := (Target is String) && StrCompare(Target, Path, true) == 0
		if Mine {
			State.calls += 1
			AssertTrue((FlushFn is Integer) && FlushFn == 0)
		}
		Result := Func.Prototype.Call.Call(This, Target, Content, Suffix, &Detail,
			StageFn, BeforePublishFn, AdmissionFn, ReplaceExisting, &Publication, Mine ? FlushNative : FlushFn)
		if Mine {
			State.completed += 1
			if State.handle != -1 {
				Info := Buffer(52, 0)
				DllCall("kernel32\SetLastError", "UInt", 0)
				State.handleQuery := DllCall("kernel32\GetFileInformationByHandle", "Ptr", State.handle, "Ptr", Info, "Int")
				State.handleError := A_LastError
			}
		}
		return Result
	}
	try {
		Creation := FSCreateDirectoryExclusiveStrict(Root)
		Created := (Creation is Integer) && Creation == 1
		AssertTrue(Created)
		AssertEqual(1, FSWriteCreateDurable(Path, Source))
		Owner.DefineProp("Call", {Call: Observe})
		Installed := true
		Result := ConfigMigrateRun(Path, _CMG_OneStepRegistry(), "20990101-000000")
		Disk := TOML_ParseDocument(FSReadUtf8Exact(Path))
		Partial := _TOML_SessionHasPartialPublication(Path)
		_TestPrint("# config-migration-partial denied_ack=" . Denied . " calls=" . State.calls
			. " completed=" . State.completed . " native_flush_ack=" . State.nativeFlushAck
			. " published_flushes=" . State.publishedFlushes . " handle_query=" . State.handleQuery
			. " handle_error=" . State.handleError . " status=" . Result["status"]
			. " partial_session=" . Partial . " schema=" . Disk["_meta"]["schema_version"])
		AssertEqual(1, State.calls)
		AssertEqual(1, State.completed)
		AssertEqual(1, State.publishedFlushes)
		AssertEqual(1, State.nativeFlushAck)
		AssertEqual(0, State.handleQuery, "the exact returned stage handle must have been retired before any logging")
		AssertEqual(6, State.handleError)
		AssertEqual(2, Disk["_meta"]["schema_version"])
		AssertEqual("Original", Disk["hotstrings"]["dynamic"]["date_fr"])
		AssertTrue(FSUtf8ExactMatches(Result["backup"], Source))
		AssertEqual(Denied ? "failed" : "migrated", Result["status"])
		AssertEqual(Denied ? 1 : 0, Result["read_only"])
		AssertEqual(Denied, Partial)
		if Denied {
			BeforeRetry := FSReadBytesStrict(Path)
			AssertFalse(TOML_BatchWrite(Path, [{Section: "hotstrings.dynamic", Key: "date_fr", Value: "must refuse"}]))
			AfterRetry := FSReadBytesStrict(Path)
			AssertEqual(BeforeRetry.Size, AfterRetry.Size)
			AssertEqual(BeforeRetry.Size, DllCall("ntdll\RtlCompareMemory", "Ptr", BeforeRetry,
				"Ptr", AfterRetry, "UPtr", BeforeRetry.Size, "UPtr"))
			AssertEqual(1, State.calls, "a session refusal does not rename the candidate again")
		}
	} finally {
		if Installed {
			if HadOwn
				Owner.DefineProp("Call", SavedCall)
			else
				Owner.DeleteProp("Call")
		}
		if Created {
			_TOML_InvalidateParseCache(Path)
			Refusals := _TOML_WriteRefusals(), Key := _TOML_WriteRefusalKey(Path)
			if Refusals.Has(Key)
				Refusals.Delete(Key)
			DirDelete(Root, true)
		}
	}
}
for _CMHP_Denied in [true, false]
	Test("config migration partial: actual rename declined durable ack=" . _CMHP_Denied
		. " (config-migration-partial-publication)", _CMHP_Outcome.Bind(_CMHP_Denied))
