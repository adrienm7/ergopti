; tests/unit/settings/engine/migration/rules/test_migrate_variant_refusals.ahk

; ==============================================================================
; MODULE: Config Migration Variant Refusals
; DESCRIPTION:
; The Ergopti layer a user chose is kept through a joint reading of five
; settings. Anything ambiguous stops the start with a reason that names the
; setting to repair, and everything else must not stop it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Handoff =======
; ==========================
; ==========================

_MVR_PREFIX() => "Ergopti variant migration refused: "

; The former switch of the layout, and the choice it became.
_MVR_Old() => _CMG_VariantOperation()["key"]
_MVR_Choice() => _CMG_VariantOperation()["true_variant"]

_MVR_Flag(Value) {
	Flag := TOML_Bool(true)
	Flag.Value := Value
	return Flag
}

; The refusal of the variant op over a [layout] table, "accepted" when it moves.
_MVR_Moved(Layout, Pairs*) {
	Op := _CMG_VariantOperation()
	loop Pairs.Length // 2
		Op[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	try _ConfigMigrateMoveErgoptiVariant(Map("layout", Layout), Op)
	catch ConfigMigrateVariantRefusal as Err
		return Err.Message
	return "accepted"
}

_MVR_HandoffRefusals() {
	Gate := _MVR_PREFIX() . "an independent layer gate is not an exact TOML boolean"
	Source := _MVR_PREFIX() . "the registry source intent is malformed"
	Choice := _MVR_PREFIX() . "the new variant is not a recognized exact choice"
	Legacy := _MVR_PREFIX() . "the historical variant is not an exact TOML boolean"
	for Row in [
		["accepted", Map()],
		["accepted", Map("ergopti_base", TOML_Bool(true), "emulated_layout", "azerty_fr2")],
		[Gate, Map("ergopti_base", 1)],
		[Gate, Map("ergopti_alt_gr", _MVR_Flag(2))],
		[Gate, Map("ergopti_alt_gr", _MVR_Flag("on"))],
		[Source, Map("emulated_layout", 5)],
		[Source, Map("emulated_layout", "Azerty FR")],
		[Choice, Map("ergopti_variant", "ERGOPTI")],
		[Choice, Map("ergopti_variant", 5)],
		[Legacy, Map(_MVR_Old(), 1)],
		[Legacy, Map(_MVR_Old(), _MVR_Flag(2))],
		[_MVR_PREFIX() . "recognized old and new variants conflict",
			Map(_MVR_Old(), TOML_Bool(true), "ergopti_variant", "ergopti")]
	]
		AssertEqual(Row[1], _MVR_Moved(Row[2]), "handoff row " . A_Index)
	; Choices are compared exactly, so two that differ by case still conflict.
	AssertEqual(_MVR_PREFIX() . "recognized old and new variants conflict",
		_MVR_Moved(Map(_MVR_Old(), TOML_Bool(true), "ergopti_variant", "plain"),
			"false_variant", "plain", "true_variant", "Plain"))
}
Test("config migrate variant: each refusal names the setting at fault (config-migrate-variant-words)",
	_MVR_HandoffRefusals)

_MVR_Witness(Source, Before := 0, Pairs*) {
	Step := (From, Driver) => Map("from", From, "drivers", Map(Driver, true), "ops", [_CMG_VariantOperation()])
	Registry := Map("steps", [Step(Pairs.Length ? Pairs[1] : 1, Pairs.Length ? Pairs[2] : "ahk")])
	try _ConfigMigrateVariantSourceWitness(Source, _ConfigMigrateRecordScan(Source),
		Before is Map ? Before : _ConfigMigrateParse(Source, "witness"), Registry, "ahk", 1)
	catch ConfigMigrateVariantRefusal as Err
		return Err.Message
	return "accepted"
}

_MVR_Witnesses() {
	Good := "[layout]`n" . _MVR_Old() . " = true`n"
	Tables := "[[layout]]`n" . _MVR_Old() . " = true`n"
	Disagree := _MVR_PREFIX() . "joint source ownership disagrees"
	AssertEqual("accepted", _MVR_Witness(Good))
	AssertEqual(Disagree, _MVR_Witness(Tables))
	AssertEqual("accepted", _MVR_Witness(Tables, 0, 0, "ahk"), "a step already applied reads nothing")
	AssertEqual("accepted", _MVR_Witness(Tables, 0, 1, "hs"), "another driver's step reads nothing here")
	AssertEqual(_MVR_PREFIX() . "joint source types disagree",
		_MVR_Witness(Good, Map("layout", Map(_MVR_Old(), 1))))
	; TOML names are exact: a table or key in another case is another owner.
	AssertEqual("accepted", _MVR_Witness("[Layout]`n" . _MVR_Old() . " = false`n" . Good . StrUpper(_MVR_Old()) . " = false`n"))
	AssertEqual(_MVR_PREFIX() . "joint source is not one addressable physical leaf",
		_MVR_Witness('[layout]`n"' . _MVR_Old() . '" = true`n'))
}
Test("config migrate variant: the choice is read from one physical record (config-migrate-variant-witness)",
	_MVR_Witnesses)





; ===============================
; ===============================
; ======= 2/ Boot verdict =======
; ===============================
; ===============================

; The words that stop the start for a [layout] table holding Rows, "" for none.
_MVR_Boot(Rows, Result := Map()) {
	Answer := "none"
	_CMU_With("[layout]`n" . Rows . "`n", (Path, Dir) => Answer := _ConfigMigrateVariantBootRefusal(Result, Path))
	return Answer
}

_MVR_BootVerdicts() {
	Prefix := "Ergopti variant migration refused:"
	Known := Prefix . " the choice is ambiguous"
	Owned := Prefix . " historical or occupied variant ownership remains unadmitted"
	Choice := Prefix . " current variant ownership is not a recognized exact choice"
	Source := Prefix . " the registry source intent is malformed"
	Gate := Prefix . " an independent layer gate is not an exact TOML boolean"
	ReadOnly := Prefix . " the joint source remains refused by its migration owner"
	AssertEqual(Known, _MVR_Boot("x = 1", Map("detail", Known)), "a refusal already worded is kept")
	AssertEqual("", _MVR_Boot("x = 1", Map("detail", "another reason")))
	Variant := (Name) => 'ergopti_variant = "' . Name . '"'
	for Row in [
		["", "x = 1"], ["", Variant("none")], ["", Variant("ergopti")], ["", Variant(_MVR_Choice())],
		[Owned, _MVR_Old() . " = false"],
		[Choice, Variant("None")], [Choice, Variant("Ergopti")], [Choice, Variant(StrUpper(_MVR_Choice()))],
		[Choice, Variant("future")], [Choice, "ergopti_variant = 5"],
		["", Variant("none") . '`nemulated_layout = ""'], ["", Variant("none") . '`nemulated_layout = "azerty_fr2"'],
		[Source, Variant("none") . '`nemulated_layout = "Azerty FR"'], [Source, Variant("none") . "`nemulated_layout = 5"],
		["", Variant("none") . "`nergopti_base = false`nergopti_alt_gr = true"],
		[Gate, Variant("none") . "`nergopti_alt_gr = 1"]
	]
		AssertEqual(Row[1], _MVR_Boot(Row[2]), "boot row " . A_Index)
	AssertEqual(ReadOnly, _MVR_Boot(Variant("none"), Map("read_only", 1)))
	AssertEqual("", _MVR_Boot(Variant("none"), Map("read_only", 0)))
}
Test("config migrate variant: the start stops only on an ambiguous layer (config-migrate-variant-boot)",
	_MVR_BootVerdicts)

_MVR_UnreadableStopsNothing() {
	; Another owner reports a file that cannot be read; no layer is known from it.
	AssertEqual("", _MVR_Boot("x = 1`nx = 2"))
	Seams := _TXM_Seams()
	try {
		Seams.Stub(FSReadUtf8Exact, _TXM_Spy([], "read", false))
		AssertEqual("", _MVR_Boot(""))
		Seams.Restore()
		Seams.Stub(TOML_ParseDocumentShared, _TXM_Spy([], "document",
			Map("layout", Map("ergopti_variant", "none", "ergopti_base", _MVR_Flag(2)))))
		AssertEqual("Ergopti variant migration refused: an independent layer gate is not an exact TOML boolean",
			_MVR_Boot(""), "a flag that is neither on nor off is no gate")
	} finally Seams.Restore()
}
Test("config migrate variant: an unreadable file leaves the start to its own owner (config-migrate-variant-unread)",
	_MVR_UnreadableStopsNothing)
