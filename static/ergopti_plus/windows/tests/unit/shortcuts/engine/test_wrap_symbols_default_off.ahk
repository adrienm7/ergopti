; static/ergopti_plus/windows/tests/unit/shortcuts/engine/test_wrap_symbols_default_off.ahk

; ==============================================================================
; MODULE: Wrap-symbol default-off regression
; DESCRIPTION:
; A pair of a catalogue group declaring "default_enabled": false (the dashes,
; the punctuation, the signs…) does not wrap until the user checks it, and the user's choice survives a
; serialization round trip (wrap-default-off-2026-12-20). Before the flag, every
; built-in pair wrapped, so typing "-" over a selection wrapped it instead of
; replacing it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs TestFn against a two-group catalogue: "(" on by default, "-" off.
_WSDO_WithCatalogue(TestFn) {
	global _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF
	Saved := {pairs: _WS_BUILTIN_PAIRS, groups: _WS_BUILTIN_GROUPS, off: _WS_DEFAULT_OFF}
	try {
		_WS_BUILTIN_PAIRS := [], _WS_BUILTIN_GROUPS := [], _WS_DEFAULT_OFF := Map()
		_WS_IngestGroups(JsonParse('{"groups": ['
			. '{"i18n": "menu.shortcuts.wrap_group_delimiters", "default_enabled": true, "pairs": [{"left": "(", "right": ")"}]},'
			. '{"i18n": "menu.shortcuts.wrap_group_dashes", "default_enabled": false, "pairs": [{"left": "-", "right": "-"}]}]}')["groups"])
		TestFn.Call()
	} finally {
		_WS_BUILTIN_PAIRS := Saved.pairs, _WS_BUILTIN_GROUPS := Saved.groups, _WS_DEFAULT_OFF := Saved.off
	}
}

_WSDO_DefaultsFollowTheCatalogue() {
	Overrides := Map()
	AssertTrue(_WS_StateEnabled(Overrides, "("), "a pair of a default-on group wraps by default")
	AssertFalse(_WS_StateEnabled(Overrides, "-"), "a pair of a default-off group does not wrap by default")
	Active := _WS_BuildActivePairs(Overrides, [])
	AssertTrue(Active.Has("("), "the default-on pair is active")
	AssertFalse(Active.Has("-"), "the default-off pair is not active before the user checks it")
}
Test("WrapSymbols: enabled_by_default false keeps a pair off (wrap-default-off-2026-12-20)",
	_WSDO_WithCatalogue.Bind(_WSDO_DefaultsFollowTheCatalogue))

_WSDO_ToggleStoresOnlyOverrides() {
	Overrides := Map()
	_WS_BuildToggleCandidate("-", Overrides, [])
	AssertTrue(_WS_StateEnabled(Overrides, "-"), "checking a default-off pair turns it on")
	AssertEqual(false, Overrides["-"], "a default-off pair switched on is stored as an enabled override")
	AssertTrue(_WS_BuildActivePairs(Overrides, []).Has("-"), "the checked default-off pair wraps")
	_WS_BuildToggleCandidate("-", Overrides, [])
	AssertFalse(Overrides.Has("-"), "unchecking it again drops the override")
	_WS_BuildToggleCandidate("(", Overrides, [])
	AssertEqual(true, Overrides["("], "a default-on pair switched off is stored as a disabled override")
}
Test("WrapSymbols: toggles store only choices that differ from the catalogue",
	_WSDO_WithCatalogue.Bind(_WSDO_ToggleStoresOnlyOverrides))

_WSDO_AllAndResetCoverDefaultOff() {
	Overrides := Map()
	_WS_BuildEnableAllCandidate(Overrides, [])
	AssertTrue(_WS_StateEnabled(Overrides, "-"), "check all includes the default-off pairs")
	AssertTrue(_WS_StateEnabled(Overrides, "("), "check all keeps the default-on pairs")
	_WS_BuildDisableAllCandidate(Overrides, [])
	AssertFalse(_WS_StateEnabled(Overrides, "-"), "uncheck all leaves the default-off pairs off")
	AssertFalse(_WS_StateEnabled(Overrides, "("), "uncheck all switches the default-on pairs off")
	_WS_BuildResetCandidate(Overrides, [])
	AssertEqual(0, Overrides.Count, "restore returns to the catalogue defaults")
}
Test("WrapSymbols: check all, uncheck all and restore honour the catalogue defaults",
	_WSDO_WithCatalogue.Bind(_WSDO_AllAndResetCoverDefaultOff))

_WSDO_SerializationRoundTrip() {
	Overrides := Map("-", false, "(", true)
	Text := _WS_SerializeCandidate(Overrides, [])
	AssertTrue(Text is String, "the overrides serialize")
	AssertTrue(InStr(Text, "[[enabled]]`nchar = " . '"-"') > 0, "an enabled override is written under [[enabled]]")
	AssertTrue(InStr(Text, "[[disabled]]`nchar = " . '"("') > 0, "a disabled override is written under [[disabled]]")
	Document := TOML_ParseDocument(_WS_CanonicalTomlSource(Text), &Records, &Physical)
	Reloaded := Map()
	for Entry in Document["disabled"]
		_WS_ProjectDisabled(Entry, Reloaded)
	for Entry in Document["enabled"]
		_WS_ProjectEnabled(Entry, Reloaded)
	AssertEqual(false, Reloaded["-"], "the enabled override survives a reload")
	AssertEqual(true, Reloaded["("], "the disabled override survives a reload")
	Threw := false
	try _WS_ProjectEnabled(Map("char", "("), Reloaded)
	catch ValueError
		Threw := true
	AssertTrue(Threw, "a symbol listed both disabled and enabled is refused")
}
Test("WrapSymbols: default-off choices survive wrap_symbols.toml",
	_WSDO_WithCatalogue.Bind(_WSDO_SerializationRoundTrip))

_WSDO_GroupTitleSample() {
	Pairs := [Map("left", "(", "right", ")"), Map("left", "[", "right", "]"), Map("left", "{", "right", "}"),
		Map("left", "<", "right", ">"), Map("left", Chr(0x2039), "right", Chr(0x203A))]
	AssertEqual("Delimiters  ( ) [ ] { } < >", WrapSymbols_GroupLabel("Delimiters", Pairs),
		"whole pairs, up to eight symbols, generated from the group's own pairs")
	Quotes := [Map("left", Chr(0x22), "right", Chr(0x22)), Map("left", Chr(0xAB) . " ", "right", " " . Chr(0xBB))]
	AssertEqual("Q  " . Chr(0x22) . " " . Chr(0xAB) . " " . Chr(0xBB), WrapSymbols_GroupLabel("Q", Quotes),
		"a symmetric pair shows once, a spaced delimiter is trimmed")
	AssertEqual("Empty", WrapSymbols_GroupLabel("Empty", []))
}
Test("WrapSymbols: a group title samples its own pairs (wrap-group-titles-2026-12-20)", _WSDO_GroupTitleSample)
