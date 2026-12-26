; tests/unit/keyboard/engine/tap_hold/test_writer_import.ahk

; ==============================================================================
; MODULE: Tap-Hold Preset Import
; DESCRIPTION:
; The images a preset gives, before anything is written: the keys a file
; already sets, the wizard's import of chosen keys with its backup, and the
; whole-preset owner behind « Restore recommended values » and « Clear ».
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ The keys a file already sets =======
; ===============================================
; ===============================================

; Writes Text to a file beside Target and returns its path.
_THWR_File(Target, Name, Text) {
	Path := Target . "." . Name
	Assert(FSWriteDurable(Path, Text))
	return Path
}
; A shipped preset: a file with no version needs its retired delays.
_THWR_Preset(Target, Keys) => _THWR_File(Target, "preset", "[tap_hold.retired_delays]`ntab = 0.2`n" . Keys)
_THWR_Stamp() => "[_meta]`nschema_version = " . TapHoldMigrationRegistry()["current"] . "`n"

_THWR_OwnedKeys(Target) {
	Keys := _TH_OwnedDocumentKeys(TOML_ParseDocument('[tap_hold.keys]`nflat = 5`n[tap_hold.keys.tab]`ntap_action = "copy"`n'
		. 'future_note = "x"`n[tap_hold.keys."a-b"]`ntap_action = "copy"`n[tap_hold.keys.space]`nfuture_note = "x"`n'))
	AssertEqual(2, Keys.Count, "a name no key has and a key that is no table are left alone")
	AssertEqual(1, Keys["tab"].Count, "a field no key has is not the owner's")
	AssertEqual("copy", Keys["tab"]["tap_action"])
	AssertEqual(0, Keys["space"].Count)
	_THWR_Throws("a tap_hold value", "The tap_hold source namespace must be a table.",
		_TH_OwnedDocumentKeys.Bind(TOML_ParseDocument("tap_hold = 5`n")))
	_THWR_Throws("a keys value", "The tap_hold.keys source namespace must be a table.",
		_TH_OwnedDocumentKeys.Bind(TOML_ParseDocument("[tap_hold]`nkeys = 5`n")))
}
Test("tap-hold import: a file owns the known fields of its well-named keys only",
	() => _THWR_In(_THWR_OwnedKeys))

_THWR_KeyReports(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`ntap_action = "copy"`nhold_modifier = "alt"`n'
		. '[tap_hold.keys.space]`nhold_layer = "nav"`n'
		. '[tap_hold.keys.enter]`nhold_modifier = "ctrl"`n')
	Report(Body) {
		Assert(FSWriteDurable(Target, _THWR_Stamp() . Body))
		Lines := []
		for KeyId, State in TapHoldKeyReport(Target, Defaults)
			Lines.Push(KeyId . "=" . State)
		return StrReplace(_THWR_Lines(Lines), "`n", " ")
	}
	Inherit := "[tap_hold]`ninherit_defaults = true`n"
	AssertEqual("", Report("[tap_hold]`ninherit_defaults = false`n"), "a file that sets nothing")
	AssertEqual("enter=recommended space=recommended tab=recommended", Report(Inherit), "the preset inherited whole")
	; A hold set here takes the place of the other kind, so the key is no longer
	; the preset's; a tap set to the preset's own value changes nothing.
	AssertEqual("enter=customised space=customised tab=recommended", Report(Inherit
		. '[tap_hold.keys.space]`nhold_modifier = "ctrl"`n[tap_hold.keys.enter]`nhold_layer = "nav"`n'
		. '[tap_hold.keys.tab]`ntap_action = "copy"`n'))
	AssertEqual("tab=customised", Report('[tap_hold.keys.tab]`ntap_action = "copy"`n[tap_hold.keys.space]`nfuture_note = "x"`n'),
		"a part of the preset is the user's own, a key with no known field is not set")
	Unread := "the tap-hold file '" . Target . "' could not be read"
	for Body in ["[tap_hold`n", "tap_hold = 5`n" . _THWR_Stamp()] {
		Assert(FSWriteDurable(Target, Body))
		AssertEqual(Unread, TapHoldKeyReport(Target, Defaults), "unreadable text " . A_Index)
	}
}
Test("tap-hold import: the report tells the preset's keys from the user's own, or names the file",
	() => _THWR_In(_THWR_KeyReports))





; =================================
; =================================
; ======= 2/ Rendered image =======
; =================================
; =================================

_THWR_SemanticImage(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`ntap_action = "copy"`n')
	Row := { Section: "tap_hold.keys.tab", Key: "tap_action", Value: "enter" }
	Expect(Label, Image, Present, Source, Preserve) {
		AssertEqual("ok rendered", Image["status"] . " " . Image["kind"], Label)
		_THWR_Strict(Label, Present, Image["source_present"])
		AssertEqual(Source, Image["source_content"], Label)
		AssertEqual(Preserve, Image["preserve_source"] ? true : false, Label)
		return Image["content"]
	}
	AssertEqual("", Expect("an absent file nothing changes", _TH_BuildSemanticImage(Target, "", 0, [], Defaults), 0, "", true),
		"nothing is created")
	Created := Expect("an absent file", _TH_BuildSemanticImage(Target, "", 0, [Row], Defaults), 0, "", false)
	AssertEqual("enter", TOML_ParseDocument(Created)["tap_hold"]["keys"]["tab"]["tap_action"])
	Old := '[tap_hold.keys.tab]`ntap_action = "copy"`n'
	Assert(FSWriteDurable(Target, Old))
	Migrated := Expect("an older file nothing else changes", _TH_BuildSemanticImage(Target, Old, 1, [], Defaults), 1, Old, false)
	AssertEqual(TapHoldMigrationRegistry()["current"], TOML_ParseDocument(Migrated)["_meta"]["schema_version"])
	Current := _THWR_Stamp() . Old
	Assert(FSWriteDurable(Target, Current))
	AssertEqual(Current, Expect("a current file nothing changes", _TH_BuildSemanticImage(Target, Current, 1, [], Defaults),
		1, Current, true))
	_THWR_Throws("a file that changed", "The tap-hold source changed during candidate preparation.",
		_TH_BuildSemanticImage.Bind(Target, Old, 1, [Row], Defaults))
	TOML_RefuseWrites(Target, "a test refusal")
	try _THWR_Throws("a refused file", "The tap-hold source is read-only for this session.",
		_TH_BuildSemanticImage.Bind(Target, Current, 1, [Row], Defaults))
	finally _TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Target))
}
Test("tap-hold import: an image keeps, migrates or creates the file, never over a change",
	() => _THWR_In(_THWR_SemanticImage))

_THWR_ImportRefusals(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`ntap_action = "copy"`n[tap_hold.keys.space]`ntap_action = "copy"`n')
	Empty := _THWR_File(Target, "empty", "# nothing`n")
	Needs := "The tap-hold import requires its file, the preset and at least one key."
	Hollow := "The canonical tap-hold preset is unreadable or empty."
	for Row in [[Needs, 5, Defaults, ["tab"]], [Needs, "", Defaults, ["tab"]], [Needs, Target, 5, ["tab"]],
			[Needs, Target, "", ["tab"]], [Needs, Target, Defaults, "tab"], [Needs, Target, Defaults, []],
			["The canonical tap-hold preset is missing.", Target, Target . ".none", ["tab"]], [Hollow, Target, Empty, ["tab"]],
			["The shipped preset recommends nothing for tap-hold key '5'.", Target, Defaults, [5]],
			["The shipped preset recommends nothing for tap-hold key 'escape'.", Target, Defaults, ["escape"]],
			["Tap-hold key 'tab' is imported twice.", Target, Defaults, ["tab", "space", "tab"]]]
		_THWR_Throws("import case " . A_Index, Row[1], TapHoldImportImage.Bind(Row[2], Row[3], Row[4]))
	Import := TapHoldImportImage.Bind(Target, Defaults, ["tab"])
	_THWR_Throws("an unread preset", Hollow, Import, [[TOML_UnreadableFile, (*) => 1]])
	_THWR_Throws("a preset of another build", "The canonical tap-hold preset contains an unknown field.", Import,
		[[LoadTapHoldToml, (*) => Map("keys", Map("tab", Map("future", "x")))]])
	Assert(FSWriteDurable(Target, '[tap_hold.keys.tab]`ntap_action = "enter"`n'))
	_THWR_Throws("the user's key", "Tap-hold key 'tab' holds the user's own setting.",
		TapHoldImportImage.Bind(Target, Defaults, ["space", "tab"]))
	_THWR_WriteInvalidUtf8(Target)
	_THWR_Throws("a file that is not UTF-8", "The tap-hold source cannot be read.", Import)
	FileDelete(Target)
	Good := Map("status", "ok", "kind", "rendered", "source_present", 0)
	for Name, Value in Map("status", "failed", "kind", "unchanged", "source_present", 1) {
		Image := Good.Clone()
		Image[Name] := Value
		_THWR_Throws("an image whose " . Name . " is wrong", "The tap-hold file '" . Target . "' could not be read or rendered.",
			Import, [[_TH_BuildSemanticImage, _THWR_Say.Bind(Image)]])
	}
	_THWR_Throws("no image", "The tap-hold file '" . Target . "' could not be read or rendered.", Import,
		[[_TH_BuildSemanticImage, (*) => 5]])
	Assert(!FileExist(Target), "no refused import writes a file")
}
Test("tap-hold import: an import that cannot be exact is refused whole, naming the key or the file",
	() => _THWR_In(_THWR_ImportRefusals))

_THWR_ImportedFields(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`nenabled = true`ntap_action = "copy"`n')
	Old := _THWR_Stamp() . '[tap_hold.keys.tab]`ntap_action = "copy"`nhold_modifier = "alt"`nfuture_note = "x"`n'
		. '[tap_hold.keys.space]`ntap_action = "enter"`n'
	Assert(FSWriteDurable(Target, Old))
	; Even when no report names the key as the user's, the import leaves exactly
	; the preset's fields.
	Image := _THWR_Doors([[_TH_KeyReportDocument, (*) => Map()]], () => TapHoldImportImage(Target, Defaults, ["tab"]))
	AssertContains(Image["content"], "enabled = true", "a preset's switch is written as a Boolean")
	Keys := TOML_ParseDocument(Image["content"])["tap_hold"]["keys"]
	AssertEqual("copy", Keys["tab"]["tap_action"])
	Assert(!Keys["tab"].Has("hold_modifier"), "a field the preset leaves out goes")
	AssertEqual("x", Keys["tab"]["future_note"], "a field this build does not know stays")
	AssertEqual("enter", Keys["space"]["tap_action"], "a key that is not named keeps its own")
}
Test("tap-hold import: an imported key has exactly the preset's fields",
	() => _THWR_In(_THWR_ImportedFields))

_THWR_ImportBackup(Target) {
	Source := '# mine é`n[tap_hold.keys.tab]`ntap_action = "copy"`n'
	Image := Map("source_present", 1, "source_content", Source)
	AssertEqual("", TapHoldImportBackup(Target, Map("source_present", 0)), "a created file has nothing to save")
	Backup := TapHoldImportBackup(Target, Image)
	SplitPath(Backup, &Name)
	Assert(RegExMatch(Name, "^tap_hold\.backup-\d{8}-\d{6}-\d+\.toml$"), "the copy is dated beside the file: " . Name)
	Assert(FSUtf8ExactMatches(Backup, Source), "byte for byte")
	Copy(Answer, Self, Args*) {
		_THWR_Real(Self, Args*)
		return Answer
	}
	for Create in [_THWR_Say.Bind(0), _THWR_Say.Bind(1), Copy.Bind(2), Copy.Bind("1")] {
		; A file of its own for each case, so no copy meets an earlier one.
		Path := Target . "." . A_Index . ".toml"
		_THWR_Throws("backup case " . A_Index, "The tap-hold file '" . Path . "' could not be backed up.",
			TapHoldImportBackup.Bind(Path, Image), [[FSWriteCreateDurable, Create]])
	}
}
Test("tap-hold import: a file is replaced only after a verified copy of it",
	() => _THWR_In(_THWR_ImportBackup))
