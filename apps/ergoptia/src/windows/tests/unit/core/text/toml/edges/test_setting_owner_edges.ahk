; tests/unit/core/text/toml/edges/test_setting_owner_edges.ahk

; ==============================================================================
; MODULE: Edges of the Setting Owners
; DESCRIPTION:
; Who reads a setting the manifest does not list, which binding a parameter
; belongs to while its owner is not there yet, and what one file with several
; faults of a kind reports.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk
#Include %A_LineFile%\..\..\read_write_rules\test_config_value_rules.ahk

_TSOE_Names() {
	_TLSB_Rows(TomlConfigSectionParts, [["[s:mutated]", "mutated"], ["[s:a|s:mutated]", "a.mutated"], ["i:0", "a bc"], ["i:0", "a . b c"]])
}
Test("setting owners: a header with a word too many names nothing (setting-owner-edges)", _TSOE_Names)

; An extension put aside for a while keeps the user's choices about it.
_TSOE_Extensions() {
	_TLSB_Rows(TomlConfigForeignOwner, [["s:HotstringExtensions", "hotstrings.groups", "ext:pack:file"], ["s:HotstringExtensions", "hotstrings.modules", "ext:pack:file"],
		["s:HotstringExtensions", 'hotstrings.modules."ext:pack:file"', "one"], ["s:HotstringExtensions", 'hotstrings.modules."ext:p:a"', "x"],
		["s:", "hotstrings.groups", "rolls"], ["s:", "hotstrings.groups", "ext:pack"], ["s:", "hotstrings.groups", "ext::file"], ["s:", "hotstrings.modules", "x"],
		["s:", "hotstrings.modules.rolls", "one"], ["s:", 'hotstrings.groups."ext:pack:file"', "one"], ["s:", "hotstrings.other", "ext:pack:file"], ["s:", "script", "ext:pack:file"],
		["s:", 'hotstrings.models."ext:pack:file"', "one"]])
	Reason(Section, Value, Raw) => TomlConfigOutdatedReason(_TCLR_Tree(), Section, "ext:pack:file", Value, Raw, "HotstringExtensions")
	Refused := "s:a switch of an extension is true or false"
	_TLSB_Rows(Reason, [["s:", "hotstrings.groups", 1, "true"], ["s:", "hotstrings.groups", 0, "false"], [Refused, "hotstrings.groups", 5, "5"], [Refused, "hotstrings.groups", "x", '"x"'],
		["s:", "hotstrings.modules", Map("a", 1), "{ a = true }"], [Refused, "hotstrings.groups", Map("a", 1), "{ a = true }"], [Refused, "hotstrings.modules", "x", '"x"']])
}
Test("setting owners: the switches of an absent extension stay its own (setting-owner-edges)", _TSOE_Extensions)

_TSOE_Bindings() {
	global _ScriptShortcutBindingPublication, SCRIPT_SHORTCUT_SLOTS, _TapKeyBindingPublication, TAP_KEY_ORDER, TAP_KEY_SCANCODES
	_TLSB_Rows(TomlConfigActionParameterBindingStatus, [["s:unjudged", Map()], ["s:unjudged", "__open_url"], ["s:retired", "__open_url", Map("prefix", "", "slots", Map("only", true))]])
	_TLSB_Rows(TomlConfigParameterBindingStatus, [["s:current", "gesture__tap_4"], ["s:unjudged", ""]])
	_TLSB_Rows(TomlConfigActionParameterIsOwned, [["i:1", "keyboard__meta_SC03A__open_url"], ["i:0", "keyboard__meta_SC0FF__open_url"]])
	; An owner still starting proves nothing about its slots.
	Slots := SCRIPT_SHORTCUT_SLOTS, Order := TAP_KEY_ORDER, Scans := TAP_KEY_SCANCODES, Script := _ScriptShortcutBindingPublication, Tap := _TapKeyBindingPublication
	SCRIPT_SHORTCUT_SLOTS := unset
	AssertExact(false, TomlConfigScriptSlotCatalogue(), "no declared slot")
	SCRIPT_SHORTCUT_SLOTS := Slots, _ScriptShortcutBindingPublication := unset
	AssertExact(false, TomlConfigScriptSlotCatalogue(), "no published slot")
	TAP_KEY_ORDER := unset
	AssertExact(false, TomlConfigTapSlotCatalogue(), "no declared key")
	TAP_KEY_ORDER := Order, TAP_KEY_SCANCODES := unset
	AssertExact(false, TomlConfigTapSlotCatalogue(), "no scan code")
	TAP_KEY_SCANCODES := Scans, _TapKeyBindingPublication := unset
	AssertExact(false, TomlConfigTapSlotCatalogue(), "no published key")
	_TapKeyBindingPublication := Tap
	AssertTrue(TomlConfigTapSlotCatalogue() is Map, "and all of them do")
	; A publication that names an impossible slot is a fault, never a retirement.
	Script.Catalogue["slots"][""] := true, _ScriptShortcutBindingPublication := Script
	AssertTrue(InStr(_TLSB_Outcome(TomlConfigScriptSlotCatalogue), "ValueError: ") == 1)
}
Test("setting owners: a binding is retired only by an owner that is there (setting-owner-edges)", () => _TCLR_WithPublications(_TSOE_Bindings))

; Applies Source to a tree of settings and gives the answers and the log.
_TSOE_Applied(Tree, Source) {
	Path := _FM_WriteFixture("owner_edges", Source), Result := {}
	Run() {
		Result.Applied := ApplyConfigToml(Tree, Path, &Rejected, &Migrated, &Outdated, &Admitted)
		Result.Rejected := Rejected, Result.Admitted := Admitted
	}
	try {
		Text := ""
		Count() {
			for Line in _TFRB_Logged("TomlConfigLoader", Run)
				Text .= Line . "`n"
		}
		Result.Counted := _TFRB_Counted(Count).Get("config.apply", 0)
		Result.Text := StrReplace(Text, Path, "the file")
	} finally FileDelete(Path)
	return Result
}

_TSOE_File() {
	Objects := { in: { k: 1 } }
	Got := _TSOE_Applied(Map("obj", Objects, "table", Map("a", Map("x", 1), "b", Map("x", 1))), "[obj.in]`nk = 5`n[table]`na = 1`nb = 2`n")
	AssertEqual("1 0 1", Got.Applied . " " . Got.Rejected . " " . Got.Counted)
	AssertEqual(5, Objects.in.k, "a setting kept as a property is set")
	AssertContains(Got.Text, "Applying v2 config from 'the file'")
	AssertContains(Got.Text, "([table].a, [table].b)")
	Got := _TSOE_Applied(ManifestBuildFeaturesMap(), '[script]`nlog_level = "LOUD"`nconfirm_quit = "no"`n')
	AssertContains(Got.Text, "([script].log_level, [script].confirm_quit)")
	Got := _TSOE_Applied(Map(), "[a`n")
	AssertEqual("-1 1", Got.Applied . " " . Got.Rejected)
	AssertExact(0, Got.Admitted, "a refused file is handed to nobody")
}
Test("setting owners: one report names every fault of a file (setting-owner-edges)", _TSOE_File)
