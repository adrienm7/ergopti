; tests/unit/settings/engine/migration/rules/test_migrate_plan_refusals.ahk

; ==============================================================================
; MODULE: Config Migration Plan Refusals
; DESCRIPTION:
; A plan that cannot be proven never reaches the user's file. Each refusal says
; which proof failed, and a stamp-only plan changes the version and nothing
; else, wherever the metadata table sits.
; ==============================================================================

#Requires AutoHotkey v2.0

global _MPR_TRIPLE := Chr(34) . Chr(34) . Chr(34)





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_MPR_Registry(Ops := "") {
	return _MJM_Registry(Ops)
}

_MPR_Rename() {
	return _MPR_Registry('{ op = "rename", section = "a", key = "old", to_key = "new" }')
}

_MPR_Plan(Source, Registry := 0) {
	return ConfigMigratePlan(Source, Registry is Map ? Registry : _MPR_Rename(), "ahk")
}

; Checks that a plan failed for Detail and carries nothing a caller could write.
_MPR_Refused(Plan, Detail, Label := "", Outcome := "failed") {
	AssertEqual(Detail, Plan["detail"], Label)
	AssertEqual(Outcome, Plan["outcome"], Label)
	AssertEqual(3, Plan.Count, "a refused plan holds its outcome, version and detail only: " . Label)
}

; Runs Body(Seams) and withdraws every replacement.
_MPR_With(Body) {
	Seams := _TXM_Seams()
	try Body(Seams)
	finally Seams.Restore()
}





; =================================
; =================================
; ======= 2/ Stamp in place =======
; =================================
; =================================

_MPR_Stamps() {
	; A nested array opens lines with a bracket, like a header does.
	Nested := "[_meta]`nlist = [`n  [1],`n]`nschema_version = "
	Tight := "[_meta]`nlist=[1,`n  [2],`n]`nschema_version = "
	Key := '[a]`n"k=x[" = 1`n[_meta]`nschema_version = '
	for Sample in [
		[Nested . "1 # keep`n", Nested . "3 # keep`n"],
		[Tight . "1 # keep`n", Tight . "3 # keep`n"],
		[Key . "1 # keep`n", Key . "3 # keep`n"],
		["[_meta]`n", "[_meta]`nschema_version = 3`n"],
		["[_meta]`n#", "[_meta]`nschema_version = 3`n#"],
		["[_meta]`nother = 1", "[_meta]`nschema_version = 3`nother = 1"],
		["schema_version = 9`n[_meta]`nother = 1`n", "schema_version = 9`n[_meta]`nschema_version = 3`nother = 1`n"]
	]
		AssertEqual(Sample[2], _CMX_Stamp(Sample[1]), "stamp row " . A_Index)
	_RCA_Refuses(() => _CMX_Stamp("[_meta]`nschema_version = # none`n"),
		"The migration metadata stamp cannot be located.")
}
Test("config migrate plan: the stamp changes one number wherever it sits (config-migrate-plan-stamp)", _MPR_Stamps)

; TOML reads "schema_version" and schema_version as one key.
_MPR_QuotedStamp() {
	Mark := Chr(0xFEFF)
	for Sample in [
		['[_meta]`n"schema_version" = 1 # "schema_version"`n', '[_meta]`nschema_version = 2 # "schema_version"`n'],
		["[_meta]`r`n  'schema_version'=1`r`n# end", "[_meta]`r`n  schema_version=2`r`n# end"],
		[Mark . '[_meta]`nother = "x"`n"schema_version" = 1`n', Mark . '[_meta]`nother = "x"`nschema_version = 2`n'],
		['[a]`n"schema_version" = 1`n[_meta]`n"schema_version" = 1`n', '[a]`n"schema_version" = 1`n[_meta]`nschema_version = 2`n']
	] {
		Plan := _MPR_Plan(Sample[1], _MPR_Registry())
		AssertEqual("migrated", Plan["outcome"], "row " . A_Index . ": " . Plan["detail"])
		AssertExact(Sample[2], Plan["candidate"], "row " . A_Index)
	}
}
Test("config migrate plan: a quoted version key is the version (config-migrate-plan-quoted)", _MPR_QuotedStamp)





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_MPR_SourceRefusals() {
	Record := "the migration source is not an addressable physical TOML record"
	_MPR_Refused(_MPR_Plan("[a]`nold = [1,`n"),
		"the file is not valid TOML: config.toml has 1 unterminated array(s)", "open array")
	_MPR_Refused(_MPR_Plan("[a]`nold = " . _MPR_TRIPLE . "x" . _MPR_TRIPLE . "`n"), "the migration record owner refused: "
		. "the native TOML reader cannot represent multiline string ownership", "multiline string")
	_MPR_Refused(_MPR_Plan("[[a]]`nold = 1`n"), "the migration record source refused: " . Record, "table array")
	_MPR_Refused(_MPR_Plan("_meta = { note = 1 }`n", _MPR_Registry()), "the migration record renderer refused: "
		. "the migration target occupies a physical TOML value namespace", "inline stamp table")
	_MPR_Refused(_MPR_Plan("_meta.schema_version = 1`n[a]`nold = 1`n"),
		"legacy metadata is not addressable by this migration owner", "dotted stamp")
	Newer := _MPR_Plan("[_meta]`nschema_version = 7`n")
	_MPR_Refused(Newer, "", "newer", "newer")
	AssertEqual(7, Newer["version"], "the plan names the version it read")
}
Test("config migrate plan: a source without proof is refused by name (config-migrate-plan-source)",
	_MPR_SourceRefusals)

_MPR_VariantRefusalIsInvalid() {
	Registry := ConfigMigrateValidateRegistry(Map("registry", Map("current_version", 2, "unstamped_version", 1),
		"steps.v1_to_v2", Map("from", 1, "to", 2, "drivers", ["ahk"], "reason", "r", "ops", [_CMG_VariantOperation()])))
	_MPR_Refused(_MPR_Plan("[[layout]]`n" . _CMG_VariantOperation()["key"] . " = true`n", Registry),
		"Ergopti variant migration refused: joint source ownership disagrees", "table array variant", "invalid")
	_MPR_Refused(_MPR_Plan("[layout]`n" . _CMG_VariantOperation()["key"] . " = 1`n", Registry),
		"Ergopti variant migration refused: the historical variant is not an exact TOML boolean", "integer", "invalid")
}
Test("config migrate plan: an ambiguous variant makes the file invalid (config-migrate-plan-variant)",
	_MPR_VariantRefusalIsInvalid)

_MPR_RespellRefusals() {
	_MPR_With(Body)
	Body(Seams) {
		Seams.Stub(ConfigMigrateRespell, _TXM_Thrower("no exact image"))
		_MPR_Refused(_MPR_Plan("[a]`nold = 1`n"),
			"the hand-edited tables could not be respelled: no exact image", "respell failure")
		for Row in [["[a]`nold = [1,`n", "config.toml has 1 unterminated array(s)"],
			["[a]`nold = " . _MPR_TRIPLE . "x" . _MPR_TRIPLE . "`n", "the native TOML reader cannot represent multiline string ownership"]] {
			Seams.Stub(ConfigMigrateRespell, _TXM_Spy([], "respell", Row[1]))
			_MPR_Refused(_MPR_Plan("[a]`nold = 1`n"), "the respelled configuration refused: " . Row[2], Row[1])
		}
	}
}
Test("config migrate plan: a respelling that cannot be proven is refused (config-migrate-plan-respell)",
	_MPR_RespellRefusals)

_MPR_CanonicalSourceIsParsedOnce() {
	_MPR_With(Body)
	Body(Seams) {
		Labels := [], Registry := _MPR_Rename()
		Seams.Stub(_ConfigMigrateParse, Parse)
		Parse(Source, Label) {
			Labels.Push(Label)
			return Func.Prototype.Call.Call(_ConfigMigrateParse, Source, Label)
		}
		AssertEqual("migrated", _MPR_Plan("[a]`nold = 1`n", Registry)["outcome"])
		AssertEqual(2, Labels.Length, "a file that needs no respelling is parsed once, then its candidate")
	}
}
Test("config migrate plan: a canonical file is not parsed again as respelled (config-migrate-plan-once)",
	_MPR_CanonicalSourceIsParsedOnce)





; =============================
; =============================
; ======= 4/ Candidates =======
; =============================
; =============================

_MPR_RendererRefusals() {
	Source := "[a]`nold = 1`n"
	Refused := "the record renderer refused the migrated configuration"
	Good := "[_meta]`nschema_version = 2`n`n[a]`nnew = 1`n"
	_MPR_With(Body)
	Body(Seams) {
		Registry := _MPR_Rename()
		for Built in [5, Map(), Map("status", "ok"), Map("status", "ok", "content", 5), Map("content", Good),
			Map("status", "partial", "content", Good)] {
			Seams.Stub(_ConfigMigrateRenderRecords, _TXM_Spy([], "render", Built))
			_MPR_Refused(_MPR_Plan(Source, Registry), Refused, "renderer row " . A_Index)
		}
		Seams.Stub(_ConfigMigrateRenderRecords, _TXM_Spy([], "render", Map("status", "ok", "content", Good)))
		AssertEqual("migrated", _MPR_Plan(Source, Registry)["outcome"], "the renderer's own answer is accepted")
		Seams.Stub(_ConfigMigrateRenderRecords, _TXM_Spy([], "render",
			Map("status", "ok", "content", StrReplace(Good, "new = 1", "new = 2"))))
		_MPR_Refused(_MPR_Plan(Source, Registry),
			"the rewritten file would not read back as the migrated configuration", "another value")
		; Valid TOML, whose inner quote the flat reader takes for the end of the string.
		Seams.Stub(_ConfigMigrateRenderRecords, _TXM_Spy([], "render",
			Map("status", "ok", "content", Good . "x = [" . _MPR_TRIPLE . 'a"b' . _MPR_TRIPLE . "]`n")))
		_MPR_Refused(_MPR_Plan(Source, Registry), "the migrated candidate does not parse: "
			. "the migrated candidate has 1 unterminated array(s)", "open array")
	}
}
Test("config migrate plan: a candidate that proves nothing is not published (config-migrate-plan-candidate)",
	_MPR_RendererRefusals)
