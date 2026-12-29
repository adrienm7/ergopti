; tests/unit/shortcuts/engine/test_physical_slots_model.ahk

; ==============================================================================
; MODULE: Physical Shortcut Slot Names
; DESCRIPTION:
; The namespace of the slots a user saved on a physical key: which registry is
; accepted, which keys may be bound, the canonical spelling of a slot and the
; lookup of a captured scan code (shortcuts/engine/physical_slots.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; A minimal registry around the given key records.
_PSM_Registry(Keys, Changes := unset) {
	Registry := Map("schema_version", 1, "keys", Keys, "forms", [])
	if IsSet(Changes) {
		for Key, Value in Changes
			Registry[Key] := Value
	}
	return Registry
}

_PSM_Key(Ahk) {
	return Map("kind", "key", "ahk", Ahk)
}

_PSM_Model() {
	return PhysicalSlots(_PSM_Registry(Map("KeyQ", _PSM_Key("SC010"), "KeyA", _PSM_Key("SC01E"),
		"Twin", _PSM_Key("SC030"), "TwinB", _PSM_Key("SC030"), "apple", _PSM_Key("SC031"),
		"Zed", _PSM_Key(JSON_NULL), "NoIdentity", Map("kind", "key"))))
}

; Asserts that building a registry is refused with a message holding Fragment.
_PSM_Refused(Registry, Fragment, Label) {
	Caught := 0
	try PhysicalSlots(Registry)
	catch ValueError as Err
		Caught := Err
	AssertTrue(IsObject(Caught), Label . " is refused")
	AssertContains(Caught.Message, Fragment, Label)
}

_PSM_Namespace() {
	AssertEqual("physical_", PhysicalSlots.PREFIX, "the shared prefix of every driver")
	AssertTrue(PhysicalShortcutsShared() == PhysicalShortcutsShared(), "the shared file is read once")
	AssertTrue(PhysicalSlots.IsNamespace("physical_anything"))
	AssertFalse(PhysicalSlots.IsNamespace("meta_c"))
	AssertFalse(PhysicalSlots.IsNamespace("Physical_ctrl_KeyQ"), "the prefix is case-sensitive")
	AssertFalse(PhysicalSlots.IsNamespace(12), "a number is no slot")
}
Test("physical slots: the namespace is the shared case-sensitive prefix", _PSM_Namespace)

_PSM_RegistryShape() {
	Keys := Map("KeyQ", _PSM_Key("SC010"))
	_PSM_Refused("text", "canonical", "a text")
	_PSM_Refused(_PSM_Registry(Keys, Map("schema_version", 2)), "canonical", "another schema version")
	_PSM_Refused(Map("keys", Keys, "forms", []), "canonical", "a missing schema version")
	_PSM_Refused(Map("schema_version", 1, "forms", []), "canonical", "a missing key table")
	_PSM_Refused(_PSM_Registry(Keys, Map("keys", [])), "canonical", "a key list")
	_PSM_Refused(Map("schema_version", 1, "keys", Keys), "canonical", "missing forms")
	_PSM_Refused(_PSM_Registry(Keys, Map("forms", Map())), "canonical", "a form table")
	AssertEqual(1, PhysicalSlots(_PSM_Registry(Keys)).Candidates().Length)
}
Test("physical slots: only the canonical registry shape is accepted", _PSM_RegistryShape)

_PSM_Records() {
	for Code in ["1Key", "Key-Q", "_Key", ""]
		_PSM_Refused(_PSM_Registry(Map(Code, _PSM_Key("SC010"))), "record is invalid", "the code '" . Code . "'")
	_PSM_Refused(_PSM_Registry(Map("KeyQ", "SC010")), "record is invalid", "a record that is no table")
	for Identity in [16, "", "SC`n010", "SC" . Chr(31)]
		_PSM_Refused(_PSM_Registry(Map("KeyQ", _PSM_Key(Identity))), "identity is invalid", "a bad identity")
	_PSM_Refused(_PSM_Registry(Map()), "no shortcut keys", "an empty registry")
	_PSM_Refused(_PSM_Registry(Map("KeyQ", Map("ahk", "SC010"))), "no shortcut keys", "a record of no kind")
	_PSM_Refused(_PSM_Registry(Map("Media", Map("kind", "media", "ahk", "SC010"))), "no shortcut keys",
		"a non-key record")
}
Test("physical slots: an invalid record refuses the whole registry", _PSM_Records)

_PSM_Modifiers() {
	Keys := Map("KeyQ", _PSM_Key("SC010"))
	for Code in ["ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight",
		"MetaLeft", "MetaRight", "CapsLock"]
		Keys[Code] := _PSM_Key("SC02A")
	Listed := PhysicalSlots(_PSM_Registry(Keys)).Candidates()
	AssertEqual(1, Listed.Length, "a modifier position is never a shortcut key")
	AssertEqual("KeyQ", Listed[1])
}
Test("physical slots: modifier positions are never bindable", _PSM_Modifiers)

_PSM_Candidates() {
	Listed := _PSM_Model().Candidates()
	Text := ""
	for Code in Listed
		Text .= Code . " "
	AssertEqual("KeyA KeyQ Twin TwinB apple ", Text, "byte order, keys without a Windows identity left out")
}
Test("physical slots: candidates are the keys with a Windows identity, in byte order", _PSM_Candidates)

_PSM_CodeFor() {
	Model := _PSM_Model()
	AssertEqual("KeyQ", Model.CodeFor("SC010"))
	AssertEqual("KeyQ", Model.CodeFor("sc010"), "a scan code is matched whatever its case")
	AssertEqual("", Model.CodeFor("SC030"), "two keys sharing an identity are not guessed")
	AssertEqual("", Model.CodeFor("SC0FF"))
	AssertEqual("", Model.CodeFor(""), "an empty identity names no key, not even an unbound one")
	AssertEqual("", Model.CodeFor(16))
}
Test("physical slots: a captured scan code resolves only when unambiguous", _PSM_CodeFor)

_PSM_Sets() {
	AssertEqual(0, PhysicalSlots.ModifierSet("").Count)
	Listed := PhysicalSlots.ModifierSet(["shift", "ctrl"])
	AssertEqual(2, Listed.Count)
	AssertTrue(Listed["shift"] && Listed["ctrl"])
	Held := PhysicalSlots.ModifierSet(Map("ctrl", 1, "alt", 0, "shift", true, "super", false))
	AssertEqual(2, Held.Count, "an unheld modifier is left out")
	AssertTrue(Held.Has("ctrl") && Held.Has("shift"))
	for Bad in ["ctrl", 3, ["ctrl", "ctrl"], ["Ctrl"], ["hyper"], [5], Map("hyper", 1), Map("ctrl", 2),
		Map("ctrl", "1"), Map("ctrl", -1), Map(5, 1)]
		AssertEqual(0, PhysicalSlots.ModifierSet(Bad), "a malformed set answers 0")
	AssertTrue(Held["ctrl"] && Held["shift"], "a held modifier is recorded as held")
}
Test("physical slots: a modifier set is closed and exact", _PSM_Sets)

_PSM_Encode() {
	Model := _PSM_Model()
	AssertEqual("physical_none_KeyQ", Model.Encode("KeyQ"))
	AssertEqual("physical_ctrl_alt_shift_super_KeyQ", Model.Encode("KeyQ", ["super", "shift", "alt", "ctrl"]))
	AssertEqual("physical_alt_KeyA", Model.Encode("KeyA", Map("alt", 1)))
	AssertEqual("", Model.Encode("KeyZ"), "an unknown key")
	AssertEqual("", Model.Encode("keyq"), "codes are case-sensitive")
	AssertEqual("", Model.Encode(5))
	AssertEqual("", Model.Encode("KeyQ", ["hyper"]))
}
Test("physical slots: a slot is spelled with its modifiers in one order", _PSM_Encode)

_PSM_Parse() {
	Model := _PSM_Model()
	Parsed := Model.Parse("physical_ctrl_shift_KeyQ")
	AssertEqual("physical_ctrl_shift_KeyQ", Parsed["slot"])
	AssertEqual("KeyQ", Parsed["code"])
	AssertEqual(2, Parsed["mods"].Count)
	AssertTrue(Parsed["mods"].Has("ctrl") && Parsed["mods"].Has("shift"))
	AssertEqual(0, Model.Parse("physical_none_KeyQ")["mods"].Count)
	for Bad in ["meta_KeyQ", 7, "physical_KeyQ", "physical_none_Nope", "physical_hyper_KeyQ",
		"physical_ctrl_ctrl_KeyQ", "physical_shift_ctrl_KeyQ", "physical__KeyQ", "physical_Ctrl_KeyQ"] {
		AssertEqual(0, Model.Parse(Bad), "only the canonical spelling parses")
		AssertFalse(Model.Owns(Bad))
	}
	AssertEqual(0, Model.Parse(Map()), "a stored value of another type answers 0")
	AssertFalse(Model.Owns([]))
	AssertTrue(Model.Owns("physical_super_KeyA"))
}
Test("physical slots: only the canonical spelling of a slot is owned", _PSM_Parse)

_PSM_Load() {
	global _SharedDir
	Shared := PhysicalSlots.Load()
	AssertEqual("SC010", Shared.Native["KeyQ"], "the shared registry by default")
	Path := A_Temp . "\psm_registry_" . A_TickCount . ".json"
	FileAppend('{"schema_version":1,"forms":[],"keys":{"KeyQ":{"kind":"key","ahk":"SC07B"}}}', Path, "UTF-8-RAW")
	try AssertEqual("SC07B", PhysicalSlots.Load(Path).Native["KeyQ"], "the named file when given")
	finally FileDelete(Path)
}
Test("physical slots: the registry is the shared one unless another is named", _PSM_Load)

_PSM_Named() {
	for Registry in [_PSM_Registry(Map("Key-Q", _PSM_Key("SC010"))), _PSM_Registry(Map("KeyQ", _PSM_Key("")))] {
		Caught := 0
		try PhysicalSlots(Registry)
		catch ValueError as Err
			Caught := Err
		AssertContains(Caught.What, "__New", "the refusal points at the constructor")
		AssertContains(Caught.Extra, "Key", "the refusal names the bad key")
	}
	; One key without identity must not answer an empty capture.
	Model := PhysicalSlots(_PSM_Registry(Map("KeyQ", _PSM_Key(JSON_NULL), "KeyA", _PSM_Key("SC01E"))))
	AssertEqual("", Model.CodeFor(""))
}
Test("physical slots: a refusal names the key, an empty capture none", _PSM_Named)

; The vectors both Lua drivers replay, on the shipped registry: a slot saved on one
; computer must be the same slot on the two others.
_PSM_Corpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\shortcuts\physical_slots.json", "UTF-8"))
	Model := PhysicalSlots.Load()
	AssertTrue(Corpus["valid"].Length > 0 && Corpus["invalid_slots"].Length > 0, "the corpus holds both answers")
	for Vector in Corpus["valid"] {
		Parsed := Model.Parse(Vector["slot"])
		AssertTrue(Parsed is Map, Vector["slot"] . " is owned")
		AssertEqual(Vector["slot"], Parsed["slot"])
		AssertEqual(Vector["code"], Parsed["code"], Vector["slot"])
		AssertEqual(Vector["mods"].Count, Parsed["mods"].Count, Vector["slot"] . ": number of modifiers")
		for Name in Vector["mods"]
			AssertTrue(Parsed["mods"].Has(Name), Vector["slot"] . " holds " . Name)
		AssertEqual(Vector["slot"], Model.Encode(Vector["code"], Vector["mods"]))
	}
	for Slot in Corpus["invalid_slots"]
		AssertFalse(Model.Owns(Slot), "'" . Slot . "' is no slot")
	for Code in Corpus["arbitrary_codes"] {
		AssertEqual("physical_none_" . Code, Model.Encode(Code))
		AssertEqual(Code, Model.Parse("physical_none_" . Code)["code"])
	}
	; The other fields are the identities macOS and Linux read.
	Checked := 0
	for Fact in Corpus["native"] {
		if (Fact["field"] != "ahk")
			continue
		Checked += 1
		AssertEqual(Fact["identity"], Model.Native[Model.Parse(Fact["slot"])["code"]], Fact["slot"])
	}
	AssertTrue(Checked > 0, "the corpus holds a Windows identity")
}
Test("physical slots: the shared vectors both Lua drivers replay hold on Windows (physical-slots)", _PSM_Corpus)
