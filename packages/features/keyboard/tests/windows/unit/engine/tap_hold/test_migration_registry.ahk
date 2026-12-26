; tests/unit/keyboard/engine/tap_hold/test_migration_registry.ahk

; ==============================================================================
; MODULE: The tap-hold migration registry and its edits (Windows)
; DESCRIPTION:
; A malformed migrations.toml is refused with the step, the op and the reason
; named: a build that guessed would rewrite a user's file wrongly. The plan of a
; document is pinned on registries of more than one step, which the shipped one
; does not have yet.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; What a refused call says, "<accepted>" when it is not refused.
_THMG_Refusal(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "<accepted>"
}

; What the registry written as Text is refused with.
_THMG_RegistryRefusal(Text) =>
	_THMG_Refusal(() => TapHoldMigrationParseRegistry(TOML_ParseDocument(Text)))

; The lines logged while Body runs, every level included, without their time.
_THMG_Logged(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LOGGER_REPEAT_ENABLED
	global _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED
	Saved := [_LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED,
		_LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED]
	Lines := []
	try {
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0, _LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEBUG_ENABLED := true, _LOGGER_INFO_ENABLED := true
		_LOGGER_WARN_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		_LOGGER_TEST_SINK := (Line) => Lines.Push(SubStr(Line, InStr(Line, "[")))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_REPEAT_ENABLED := Saved[2]
		_LOGGER_DEBUG_ENABLED := Saved[3], _LOGGER_INFO_ENABLED := Saved[4]
		_LOGGER_WARN_ENABLED := Saved[5], _LOGGER_ERROR_ENABLED := Saved[6]
		; The next test may log the same line: it must not be read as a repeat.
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	}
	return Lines
}

; Fails unless Lines holds Expected, whole.
_THMG_AssertLogged(Lines, Expected) {
	Said := ""
	for Line in Lines {
		if (Line == Expected)
			return
		Said .= "`n" . Line
	}
	throw Error("not logged: <" . Expected . ">, but:" . Said)
}

; A registry of one step whose ops are the given TOML lines.
_THMG_OneStep(Ops) {
	return "[registry]`ncurrent_version = 1`nunstamped_version = 0`n"
		. "[steps.v0_to_v1]`nfrom = 0`nto = 1`nops = [`n" . Ops . "`n]`n"
}

; A registry of the two given steps' ops, from v0 to v2.
_THMG_TwoSteps(First, Second) {
	return TapHoldMigrationParseRegistry(TOML_ParseDocument(
		"[registry]`ncurrent_version = 2`nunstamped_version = 0`n"
		. "[steps.v0_to_v1]`nfrom = 0`nto = 1`nops = [" . First . "]`n"
		. "[steps.v1_to_v2]`nfrom = 1`nto = 2`nops = [" . Second . "]`n"))
}





; ===========================================
; ===========================================
; ======= 2/ A registry that is wrong =======
; ===========================================
; ===========================================

_THMG_HeadAndStepsAreNamed() {
	Head := "tap-hold migration registry: [registry] needs current_version above unstamped_version"
	Named := " must be named v<from>_to_v<to> with to = from + 1"
	Good := "[registry]`ncurrent_version = 1`nunstamped_version = 0`n"
	Step := "tap-hold migration registry: [steps."
	for Row in [
		["", Head],
		["registry = 3`n", Head],
		["[registry]`nunstamped_version = 0`n", Head],
		["[registry]`ncurrent_version = 1`n", Head],
		['[registry]`ncurrent_version = "1"`nunstamped_version = 0`n', Head],
		["[registry]`ncurrent_version = 1.5`nunstamped_version = 0`n", Head],
		["[registry]`ncurrent_version = 1`nunstamped_version = -1`n", Head],
		["[registry]`ncurrent_version = 1`nunstamped_version = 1`n", Head],
		["steps = 3`n" . Good, "tap-hold migration registry: [steps] is not a table"],
		[Good . "[steps]`nv0_to_v1 = 3`n", Step . "v0_to_v1]" . Named],
		[Good . "[steps.v0_to_v1]`nto = 1`nops = []`n", Step . "v0_to_v1]" . Named],
		[Good . "[steps.v0_to_v1]`nfrom = 0`nops = []`n", Step . "v0_to_v1]" . Named],
		[Good . "[steps.v0_to_v2]`nfrom = 0`nto = 2`nops = []`n", Step . "v0_to_v2]" . Named],
		[Good . "[steps.first]`nfrom = 0`nto = 1`nops = []`n", Step . "first]" . Named],
		[Good . "[steps.v0_to_v1]`nfrom = 0`nto = 1`n", Step . "v0_to_v1] needs an ops array"],
		[Good . "[steps.v0_to_v1]`nfrom = 0`nto = 1`nops = 3`n", Step . "v0_to_v1] needs an ops array"],
		[Good, "tap-hold migration registry: the steps do not chain v0 to v1"],
		[Good . "[steps.v0_to_v1]`nfrom = 0`nto = 1`nops = []`n[steps.v2_to_v3]`nfrom = 2`nto = 3`nops = []`n",
			"tap-hold migration registry: the steps do not chain v0 to v1"],
	]
		AssertEqual(Row[2], _THMG_RegistryRefusal(Row[1]), Row[1])
}
Test("tap-hold migration registry: a wrong head or step is refused by name", _THMG_HeadAndStepsAreNamed)

_THMG_OpsAreNamed() {
	Where := "tap-hold migration registry: [steps.v0_to_v1] op 1"
	Drop := '{ op = "drop_retired_values", section = "a", key = "b", retired = "r", unless = '
	Unless := Where . " has an invalid unless condition"
	for Row in [
		['3,', Where . " names no known op"],
		['{ section = "a", key = "b" },', Where . " names no known op"],
		['{ op = "explode", section = "a", key = "b" },', Where . " names no known op"],
		['{ op = "delete", key = "b" },', Where . " needs a section path and a key"],
		['{ op = "delete", section = "a" },', Where . " needs a section path and a key"],
		['{ op = "delete", section = "a..c", key = "b" },', Where . " needs a section path and a key"],
		['{ op = "drop_retired_values", section = "a", key = "b" },',
			Where . " needs the name of its retired table"],
		[Drop . '3 },', Unless],
		[Drop . '{ key = "k", value = true } },', Unless],
		[Drop . '{ section = "s", value = true } },', Unless],
		[Drop . '{ section = "s", key = "k" } },', Unless],
		[Drop . '{ section = "s", key = "k", value = true } },', "<accepted>"],
		['{ op = "drop_retired_values", section = "a", key = "b", retired = "r" },', "<accepted>"],
		['{ op = "delete", section = "a", key = "b" }, { op = "delete", section = "a" },',
			"tap-hold migration registry: [steps.v0_to_v1] op 2 needs a section path and a key"],
	]
		AssertEqual(Row[2], _THMG_RegistryRefusal(_THMG_OneStep(Row[1])), Row[1])
}
Test("tap-hold migration registry: a wrong op is refused by its step and its number", _THMG_OpsAreNamed)

_THMG_StepsComeBackInOrder() {
	Registry := _THMG_TwoSteps('{ op = "delete", section = "a", key = "b" }', "")
	AssertEqual(2, Registry["current"])
	AssertEqual(0, Registry["unstamped"])
	AssertEqual(2, Registry["steps"].Length)
	for Index, Step in Registry["steps"] {
		AssertEqual(Index - 1, Step["from"], "the steps follow each other")
		AssertEqual(Index, Step["to"], "each step names the version it leaves")
	}
	AssertEqual("b", Registry["steps"][1]["ops"][1]["key"])
	AssertEqual(0, Registry["steps"][2]["ops"].Length)
	AssertTrue(TapHoldMigrationRegistry() == TapHoldMigrationRegistry(), "the shipped registry is read once")
}
Test("tap-hold migration registry: the steps come back in order with both their versions", _THMG_StepsComeBackInOrder)





; ==========================================
; ==========================================
; ======= 3/ What a document becomes =======
; ==========================================
; ==========================================

_THMG_VersionIsReadOrExplained() {
	Registry := TapHoldMigrationRegistry()
	for Row in [
		["[tap_hold]`nenabled = true`n", "migrated", 0, ""],
		['[_meta]`nnote = "kept"`n', "migrated", 0, ""],
		["[_meta]`nschema_version = 1`n", "current", 1, ""],
		["[_meta]`nschema_version = 1.0`n", "current", 1, ""],
		["[_meta]`nschema_version = 2`n", "newer", 2, ""],
		["_meta = 3`n", "invalid", "", "[_meta] is not a table"],
		["[_meta]`nschema_version = -1`n", "invalid", "",
			"[_meta] schema_version is not a non-negative integer"],
		['[_meta]`nschema_version = "1"`n', "invalid", "",
			"[_meta] schema_version is not a non-negative integer"],
	] {
		Plan := TapHoldMigrationApply(TOML_ParseDocument(Row[1]), Registry, _THM_Defaults())
		AssertEqual(Row[2], Plan["outcome"], Row[1])
		AssertEqual(Row[3], Plan["version"], Row[1] . ": the version it carries")
		AssertEqual(Row[4], Plan["detail"], Row[1] . ": why it is unusable")
	}
}
Test("tap-hold migration: a document's version is read, or the reason it cannot be is given",
	_THMG_VersionIsReadOrExplained)

_THMG_OtherMetaStays() {
	Plan := TapHoldMigrationPlanSource('[_meta]`nnote = "kept"`n', TapHoldMigrationRegistry(), _THM_Defaults())
	Document := TOML_ParseDocument(Plan["candidate"])
	AssertEqual("kept", Document["_meta"]["note"], "the stamp joins what [_meta] held")
	AssertEqual(1, Document["_meta"]["schema_version"])
	View := TOML_ParseDocument('[_meta]`nnote = "kept"`n')
	TapHoldMigrationReadAsCurrent(View, _THM_Defaults())
	AssertEqual("kept", View["_meta"]["note"], "a reader sees it too")
}
Test("tap-hold migration: the stamp joins what [_meta] already held", _THMG_OtherMetaStays)

_THMG_OnlyLaterStepsRun() {
	Registry := _THMG_TwoSteps('{ op = "delete", section = "a", key = "first" }',
		'{ op = "delete", section = "a", key = "second" }')
	for Row in [["", 0, 0], ["[_meta]`nschema_version = 1`n", 1, 0]] {
		Document := TOML_ParseDocument(Row[1] . "[a]`nfirst = 1`nsecond = 2`nthird = 3`n")
		Plan := TapHoldMigrationApply(Document, Registry, _THM_Defaults())
		AssertEqual("migrated", Plan["outcome"])
		AssertEqual(Row[2], Document["a"].Has("first") ? 1 : 0, "a step already run is not run again: " . Row[1])
		AssertFalse(Document["a"].Has("second"), "the later step ran")
		AssertEqual(3, Document["a"]["third"], "what no step names stays")
		AssertEqual(2, Document["_meta"]["schema_version"])
	}
}
Test("tap-hold migration: a file at a middle version runs only the later steps", _THMG_OnlyLaterStepsRun)

; An op that has no unless condition drops the copied delay whatever the file says.
_THMG_UnconditionalDrop() {
	Registry := TapHoldMigrationParseRegistry(TOML_ParseDocument(_THMG_OneStep(
		'{ op = "drop_retired_values", section = "tap_hold.keys", key = "time_activation_seconds", retired = "tap_hold.retired_delays" },')))
	Document := TOML_ParseDocument("[tap_hold]`nexplicit_delays = true`n"
		. "[tap_hold.keys.caps_lock]`ntime_activation_seconds = 0.35`n"
		. '[tap_hold.keys.tab]`ntap_action = "tab"`ntime_activation_seconds = 0.2`n')
	Plan := TapHoldMigrationApply(Document, Registry, _THM_Defaults())
	AssertEqual("migrated", Plan["outcome"])
	AssertFalse(Document["tap_hold"]["keys"].Has("caps_lock"), "a key left empty goes with its delay")
	AssertFalse(Document["tap_hold"]["keys"]["tab"].Has("time_activation_seconds"))
	AssertEqual("tab", Document["tap_hold"]["keys"]["tab"]["tap_action"])
}
Test("tap-hold migration: an op without a condition always runs", _THMG_UnconditionalDrop)

_THMG_AbsentTableIsZero() {
	Document := TOML_ParseDocument("[a.b]`nc = 3`n")
	AssertEqual(3, _TapHoldMigrationTableAt(Document, "a.b")["c"])
	for Path in ["x", "a.x", "a.b.c", "a.b.c.d"]
		AssertEqual(0, _TapHoldMigrationTableAt(Document, Path), Path . " is no table")
}
Test("tap-hold migration: a path that names no table answers 0", _THMG_AbsentTableIsZero)

; The retired delays of a hand-written table can name a key id with a dot, which a
; dotted path cannot spell: the bytes then differ from the model and must not be
; published.
_THMG_UnfaithfulEditIsRefused() {
	_THM_WithFile("[tap_hold.retired_delays]`n" . '"x.y" = 0.2' . "`n", _THMG_UnfaithfulEditBody)
}
_THMG_UnfaithfulEditBody(Defaults) {
	Source := '[tap_hold.keys."x.y"]`ntime_activation_seconds = 0.2`ntap_action = "tab"`n'
	AssertEqual("the migrated tap-hold file would not read back as the migrated document",
		_THMG_Refusal(() => TapHoldMigrationPlanSource(Source, TapHoldMigrationRegistry(), Defaults)))
}
Test("tap-hold migration: bytes that would not read back as the migrated document are refused",
	_THMG_UnfaithfulEditIsRefused)
