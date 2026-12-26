; tests/unit/hotstrings/engine/personal/test_shortcut_saved_switch.ahk

; ==============================================================================
; MODULE: Personal Shortcut Saved Switch Tests
; DESCRIPTION:
; config.toml is read before personal_shortcuts.ahk registers its switches.
; The loader once judged every [shortcuts.personal] key unused at that point,
; so a switch the menu enabled came back disabled after the reload it asked
; for (2026-12-12). These tests replay the menu write and the reload in boot
; order.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================================
; =================================================
; ======= 1/ Menu write survives the reload =======
; =================================================
; =================================================

; Starts one simulated session: a fresh Features tree, an empty registry and
; an open inventory, as at the top of the driver's auto-execute section.
_PSS_BeginSession() {
	global Features, _PersonalShortcutsRegistry
	Features := ManifestBuildFeaturesMap()
	_PersonalShortcutsRegistry := Map("__Order", [])
	_PersonalShortcutsInventoryState()["sealed"] := false
}

_PSS_EnabledSwitchSurvivesReload() {
	global ConfigurationFile, Features, _PersonalShortcutsRegistry, CategoryEnabled
	SavedPath := ConfigurationFile, SavedFeatures := Features, SavedCategories := CategoryEnabled
	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	Inventory := _PersonalShortcutsInventoryState(), SavedSealed := Inventory["sealed"]
	Gates := MasterGateState(), SavedGates := Gates.Clone()
	Directory := A_Temp . "\ergopti-personal-switch-" . A_TickCount . "-" . Random(10000, 99999)
	DirCreate(Directory)
	try {
		ConfigurationFile := Directory . "\config.toml"
		AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"],
			"the fixture starts from a fresh configuration")
		Gates["initialized"] := false
		CategoryEnabled := Map("Shortcuts", true)

		; Running session: the file registered the switch, the menu enables it.
		_PSS_BeginSession()
		RegisterPersonalFeature("laptop_broken_key", true, "fixture")
		PersonalShortcutsInventorySeal(Features)
		AssertFalse(PersonalFeatureEnabled("laptop_broken_key"), "a new switch starts disabled")
		AssertTrue(WriteFeatureV2(Features, "shortcuts.personal.laptop_broken_key", true),
			"the menu write must persist the switch")

		; Reload: config.toml is applied before the file registers again.
		_PSS_BeginSession()
		Applied := ApplyConfigToml(Features, ConfigurationFile, &Rejected)
		AssertEqual(1, Applied, "the saved switch must be applied, not ignored as unused")
		AssertEqual(0, Rejected)
		RegisterPersonalFeature("laptop_broken_key", true, "fixture")
		PersonalShortcutsInventorySeal(Features)
		AssertTrue(PersonalFeatureEnabled("laptop_broken_key"),
			"the switch the menu enabled must be active after the reload")

		; Once sealed, only a name no registration claims is unused.
		AssertEqual("", TomlConfigUnknownKind(Features, "shortcuts.personal", "laptop_broken_key"))
		AssertEqual("leaf", TomlConfigUnknownKind(Features, "shortcuts.personal", "never_registered"))
		AssertThrows(() => PersonalShortcutsInventorySeal(Features),
			"a second seal is an initialization error")
	} finally {
		ConfigurationFile := SavedPath, Features := SavedFeatures, CategoryEnabled := SavedCategories
		_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		Inventory["sealed"] := SavedSealed
		Gates.Clear()
		for Key, Value in SavedGates
			Gates[Key] := Value
		if DirExist(Directory)
			DirDelete(Directory, true)
	}
}
Test("personal-shortcut-saved-switch: a switch enabled from the menu is active after the reload",
	_PSS_EnabledSwitchSurvivesReload)

_PSS_StringSwitchIsOutdated() {
	AssertEqual("boolean", TomlConfigExpectedType("shortcuts.personal", "any_name", &Entry),
		"a personal shortcut switch is a boolean whatever its name")
}
Test("personal-shortcut-saved-switch: a saved switch must be a boolean",
	_PSS_StringSwitchIsOutdated)
