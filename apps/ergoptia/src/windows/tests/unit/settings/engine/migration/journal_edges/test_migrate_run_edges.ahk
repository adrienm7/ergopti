; tests/unit/settings/engine/migration/journal_edges/test_migrate_run_edges.ahk

; ==============================================================================
; MODULE: Config Migration Run Edges
; DESCRIPTION:
; What a migration reports when it plans, refuses or half publishes a file.
; ==============================================================================

#Requires AutoHotkey v2.0

_MJM_Registry(Ops) {
	return ConfigMigrateValidateRegistry(_ConfigMigrateParse('[registry]`ncurrent_version = 2`nunstamped_version = 1`n'
		. '[steps.v1_to_v2]`nfrom = 1`nto = 2`ndrivers = ["ahk"]`nreason = "r"`nops = [' . Ops . ']`n', "edge registry"))
}





; =================================
; =================================
; ======= 1/ Plans and runs =======
; =================================
; =================================

_MJM_UnknownRegistryTableIsNamed() {
	Message := ""
	try ConfigMigrateValidateRegistry(Map("registry", Map("current_version", 1, "unstamped_version", 1),
		"extra", Map()))
	catch as Err
		Message := Err.Message
	AssertContains(Message, "unknown table [extra]")
}
Test("config migrate: an unknown registry table is named (config-migrate-unknown-table)",
	_MJM_UnknownRegistryTableIsNamed)

_MJM_CurrentPlanHasNoDetail() {
	Plan := ConfigMigratePlan(_MJM_Current(), ConfigMigrateShippedRegistry(), "ahk")
	AssertEqual("current", Plan["outcome"])
	AssertEqual("", Plan["detail"])
}
Test("config migrate: a current file is planned without a diagnostic (config-migrate-current-plan)",
	_MJM_CurrentPlanHasNoDetail)

_MJM_EarlyRefusalHasNoVersions() {
	_MJM_With("[a]`nk = 1`n", Body)
	Body(Path, Dir) {
		Result := ConfigMigrateRun(Path, , , , , , () => 0)
		AssertEqual("failed", Result["status"])
		AssertEqual("", Result["from"])
		AssertEqual("", Result["to"], "no registry was read yet")
	}
}
Test("config migrate: a refusal before any registry names no version (config-migrate-early-refusal)",
	_MJM_EarlyRefusalHasNoVersions)

_MJM_PartialPublicationIsNotCalledUntouched() {
	_MJM_With("[a]`nold = 1`n", Body)
	Body(Path, Dir) {
		Publish(Target, Candidate, Source) {
			_TOML_RecordPartialPublication(Target, { renamed: true, durable: false })
			return "the rename was not acknowledged"
		}
		Run() => ConfigMigrateRun(Path, _MJM_Registry('{ op = "rename", section = "a", key = "old", to_key = "new" }'),
			"s", , Publish)
		Text := _MJM_Log(Run)
		AssertContains(Text, "without complete durable acknowledgement")
		AssertFalse(InStr(Text, "The file is left untouched"))
	}
}
Test("config migrate: a half-acknowledged publication is not reported untouched (config-migrate-partial)",
	_MJM_PartialPublicationIsNotCalledUntouched)

_MJM_PrefixCollisionIsInvalid() {
	_MJM_With("[source]`nold_a = 1`nnew_a = 2`n", Body)
	Body(Path, Dir) {
		Result := ConfigMigrateRun(Path, _MJM_Registry('{ op = "rename_prefix", section = "source", '
			. 'prefix = "old_", to_prefix = "new_" }'), "s")
		AssertEqual("invalid", Result["status"], Result["detail"])
		AssertEqual(1, Result["read_only"])
	}
}
Test("config migrate: an occupied renamed prefix is an invalid file (config-migrate-prefix-invalid)",
	_MJM_PrefixCollisionIsInvalid)

; The variant handoff of the shared migration corpus: the one owner of the
; historic key and choices now that the shipped step is squashed away.
_MJM_VariantOp() {
	global _SharedDir
	Registry := ConfigMigrateLoadRegistry(_SharedDir . "\tests\corpus\config_migrations\joint_variant_true_full\migrations.toml")
	for Step in Registry["steps"]
		for Op in Step["ops"]
			if Op["op"] == "move_ergopti_variant"
				return Op
	throw Error("the shared corpus has no variant handoff")
}

_MJM_OccupiedVariantNamespaceRefuses() {
	Op := _MJM_VariantOp()
	Message := ""
	try _ConfigMigrateMoveErgoptiVariant(Map("layout", Map(Op["key"], TOML_Bool(true)),
		"layout." . Op["to_key"], Map("future", "kept")), Op)
	catch as Err
		Message := Err.Message
	AssertContains(Message, "occupied namespace")
}
Test("config migrate: a variant never lands on an occupied table (config-migrate-variant-namespace)",
	_MJM_OccupiedVariantNamespaceRefuses)

_MJM_GateTypeIsStillChecked() {
	Op := _MJM_VariantOp()
	_MJM_With("[layout]`n" . Op["to_key"] . ' = "' . Op["false_variant"] . '"`n' . Op["base_key"] . " = 5`n", Body)
	Body(Path, Dir) {
		AssertContains(_ConfigMigrateVariantBootRefusal(Map(), Path), "independent layer gate")
	}
}
Test("config migrate: a current variant beside a broken gate is refused (config-migrate-variant-gate)",
	_MJM_GateTypeIsStillChecked)

_MJM_ComparisonOwnersAreBounded() {
	global TOML_DOCUMENT_PARSE_OWNER_LIMIT
	ConfigMigrateDeepCompareOwnersTake()
	loop TOML_DOCUMENT_PARSE_OWNER_LIMIT + 3
		_ConfigMigrateDeepCompareOwnerCount("owner" . A_Index)
	AssertEqual(TOML_DOCUMENT_PARSE_OWNER_LIMIT, ConfigMigrateDeepCompareOwnersTake().Count)
}
Test("config migrate: the comparison owners stay within their bound (config-migrate-owner-bound)",
	_MJM_ComparisonOwnersAreBounded)

