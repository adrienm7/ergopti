; tests/unit/settings/engine/io/test_io_writer_entry.ahk

; ==============================================================================
; MODULE: The entry of the configuration writer
; DESCRIPTION:
; Which file gets typed rows, which writer an admission allows, what a busy
; file answers, and how each row that breaks its declared type is named.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Writer entry =======
; ===============================
; ===============================

; The writer's entry, called the way a rollback calls it.
_TIWE_Enter(Path, Updates, Writer, &Detail, Extra*) =>
	_ConfigInvokeCommitWriter(Path, Updates, Writer, "the writer", &Detail, Extra*)

_TIWE_BusyFile() {
	Path := _TIOC_File(), Written := []
	for Earlier in ["", "earlier"] {
		Detail := Earlier
		AssertEqual(0, _TICM_Reading(Path, () => _TIWE_Enter(Path, [], (*) => Written.Push(1), &Detail)))
		AssertEqual((Earlier == "" ? "" : "earlier; ") . "an exact configuration read is still in progress", Detail)
	}
	AssertEqual(0, Written.Length, "a file being read is not replaced")
	Detail := "earlier"
	AssertEqual(1, _TIWE_Enter(Path, [], (*) => 1, &Detail))
	AssertEqual("earlier", Detail, "a success adds nothing")
	FileDelete(Path)
}
Test("io writer entry: a file being read is not written", _TIWE_BusyFile)

; Rows as a custom writer receives them, for the driver's file or another.
_TIWE_Received(Path) {
	Rows := 0, Detail := ""
	Take(Target, Updates) {
		Rows := Updates
		return 1
	}
	AssertEqual(1, _TIWE_Enter(Path, [{ Section: "category_enabled", Key: "layout", Value: 1 }], Take, &Detail), Detail)
	return Rows[1].Value
}

_TIWE_OnlyTheConfigurationIsTyped() {
	global ConfigurationFile
	Saved := ConfigurationFile, Path := _TIOC_File()
	try {
		AssertEqual(1, _TIWE_Received(Path), "another file does not follow this schema")
		ConfigurationFile := ""
		AssertEqual(1, _TIWE_Received(""), "an unnamed file is not the configuration")
		AssertFalse(_ConfigSchemaEntrySelected(""))
	} finally {
		ConfigurationFile := Saved
		FileDelete(Path)
	}
}
Test("io writer entry: only the driver's configuration gets typed rows", _TIWE_OnlyTheConfigurationIsTyped)

_TIWE_TypedConfiguration(Path) {
	Detail := "", Seen := []
	Typed := _TIWE_Received(Path)
	AssertTrue(Typed is TOML_Bool, "the configuration's own switches are Booleans")
	AssertEqual(1, _TIWE_Enter(Path, [{ Section: "category_enabled", Key: "layout", Value: 0 }],
		TOML_ConfigBatchWrite, &Detail, (*) => 1), Detail)
	AssertContains(FSReadUtf8Exact(Path), "layout = false")
}
Test("io writer entry: a switch of the configuration is written as a Boolean",
	_CFGFS_DurableDebtFixture.Bind(_TIWE_TypedConfiguration))

; Under an admission only the two genuine writers may run, by either name.
_TIWE_GuardedWriters() {
	for Writer in [TOML_BatchWrite, TOML_ConfigBatchWrite, 0] {
		Path := _TIOC_File(), Detail := ""
		AssertEqual(1, _TIWE_Enter(Path, _TIOC_Rows("guarded"), Writer, &Detail, (*) => 1), Detail)
		AssertContains(FileRead(Path, "UTF-8"), 'b = "guarded"')
		FileDelete(Path)
	}
}
Test("io writer entry: an admission accepts both genuine writers", _TIWE_GuardedWriters)





; ============================
; ============================
; ======= 2/ Row types =======
; ============================
; ============================

_TIWE_Refuses(Section, Key, Value, Words) {
	Message := ""
	try _ConfigPrepareTypedUpdates([{ Section: Section, Key: Key, Value: Value }])
	catch TypeError as Err
		Message := Err.Message
	AssertEqual(Words, Message)
}
_TIWE_Sentinel(Value) {
	Flag := TOML_Bool(true)
	Flag.Value := Value
	return Flag
}

_TIWE_RefusalWords() {
	_RCA_Refuses(() => _ConfigPrepareTypedUpdates("no"), "Configuration updates must be an Array")
	for Bad in [3, "1", -1]
		_TIWE_Refuses("category_enabled", "layout", _TIWE_Sentinel(Bad), "Invalid Boolean serialization sentinel")
	_TIWE_Refuses("category_enabled", "layout", 2, "Invalid boolean configuration value at category_enabled.layout")
	for Bad in [2, "on", _TIWE_Sentinel(1.5)]
		_TIWE_Refuses("hotstrings.groups", "mine", Bad, Bad is TOML_Bool
			? "Invalid Boolean serialization sentinel" : "Invalid dynamic Boolean configuration value.")
}
Test("io writer entry: each value of the wrong type is named", _TIWE_RefusalWords)

_TIWE_DynamicSwitch() {
	for Value in [0, 1] {
		Typed := _ConfigPrepareTypedUpdates([{ Section: "hotstrings.groups", Key: "mine", Value: Value }])[1].Value
		AssertTrue(Typed is TOML_Bool, "a switch the user's own group brings is a Boolean")
		AssertEqual(Value, Typed.Value)
	}
	Text := _ConfigPrepareTypedUpdates([{ Section: "shortcuts.keyboard", Key: "mine", Value: 1 }])[1].Value
	AssertEqual(1, Text)
	AssertFalse(Text is TOML_Bool, "a value of another dynamic type is left alone")
}
Test("io writer entry: a runtime-discovered switch is typed, other values are not", _TIWE_DynamicSwitch)

; A generated definition without its type is a broken build, not a user's fault.
_TIWE_UntypedDefinition() {
	Definition := ManifestDynamicEntry("hotstrings.groups.mine")
	Type := Definition["type"]
	Definition.Delete("type")
	try _TIWE_Refuses("hotstrings.groups", "mine", 1, "Dynamic configuration metadata has no generated type.")
	finally Definition["type"] := Type
	AssertEqual("boolean", ManifestDynamicEntry("hotstrings.groups.mine")["type"])
}
Test("io writer entry: a definition without a type is refused by name", _TIWE_UntypedDefinition)
