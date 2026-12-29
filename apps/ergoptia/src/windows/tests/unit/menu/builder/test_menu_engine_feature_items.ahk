; tests/unit/menu/builder/test_menu_engine_feature_items.ahk

; ==============================================================================
; MODULE: Feature Items Added to a Native Menu
; DESCRIPTION:
; A manifest switch, or a switch whose label its caller holds, becomes one
; native item with its label, its tick and its replay identity; a switch the
; feature tree does not hold adds nothing and the log names it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMEFI_FromManifest(Fixture) {
	Path := "hotstrings.autocorrection.brands_consumer"
	Entry := ManifestFindEntryByPath(Path)
	Assert(Entry is Map, "the manifest declares " . Path)
	Row := MenuRowFromManifest(Entry, "Autocorrection")
	N := CountTomlSection("autocorrection", "brands_consumer")
	Assert(N > 0, "the section must hold entries for this test")
	AssertEqual(MenuLabelFromManifestEntry(Entry) . " (" . N . ")", Row["label"], "the label names its count")
	AssertEqual(_MR_ReplayIdentity("@feature", Path), Row.Get("replay_id", ""), "a click replays by the feature")
	Target := Menu()
	MenuAddItemFromManifest(Target, Entry, "Autocorrection")
	AssertEqual(1, TrayMenuItemCount(Target), "the switch is one item")
	AssertEqual(MenuFeatureRowChecked(Path), _CTC_IsChecked(Target, 0), "ticked as stored")
	Ghost := Map("path", "hotstrings.no_such_group.no_such_section", "id", "no_such_section")
	Empty := Menu()
	Seen := _TMCR_Observe(() => MenuAddItemFromManifest(Empty, Ghost, "Autocorrection"))
	AssertEqual(0, TrayMenuItemCount(Empty), "a switch outside the feature tree adds nothing")
	AssertContains(Seen.log, "MenuRowFromManifest: 'hotstrings.no_such_group.no_such_section' does not resolve in Features")
}
Test("menu engine: a manifest switch is one item, an unknown one adds nothing", _TMER_Live.Bind(_TMEFI_FromManifest))

_TMEFI_WithLabel(Fixture) {
	global Features
	Shortcuts := Features["shortcuts"]
	Had := Shortcuts.Has("personal")
	if !Had
		Shortcuts["personal"] := Map()
	Personal := Shortcuts["personal"]
	Personal["menuprobe"] := Map("enabled", false)
	try {
		Off := MenuRowWithLabel("shortcuts.personal.menuprobe", "Probe", "Shortcuts")
		AssertEqual("Probe", Off["label"])
		AssertEqual(false, Off["checked"], "a switch with no stored state is unchecked")
		Target := Menu()
		MenuAddItemWithLabel(Target, "shortcuts.personal.menuprobe", "Probe", "Shortcuts")
		AssertEqual(1, TrayMenuItemCount(Target), "the switch is one item")
	} finally {
		Personal.Delete("menuprobe")
		if !Had
			Shortcuts.Delete("personal")
	}
	Empty := Menu()
	Seen := _TMCR_Observe(() => MenuAddItemWithLabel(Empty, "shortcuts.personal.menuprobe", "Probe", "Shortcuts"))
	AssertEqual(0, TrayMenuItemCount(Empty), "a switch outside the feature tree adds nothing")
	AssertContains(Seen.log, "MenuRowWithLabel: 'shortcuts.personal.menuprobe' does not resolve in Features")
}
Test("menu engine: a labeled switch is one item, an unknown one adds nothing", _TMER_Live.Bind(_TMEFI_WithLabel))
