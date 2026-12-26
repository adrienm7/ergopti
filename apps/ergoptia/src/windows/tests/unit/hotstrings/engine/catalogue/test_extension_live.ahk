; tests/unit/hotstrings/engine/catalogue/test_extension_live.ahk

; ==============================================================================
; MODULE: Live Extension Pack Change Tests
; DESCRIPTION:
; Installing a layout that ships hotstrings reloaded the driver, which closed the
; window the user was in (maintainer decision, 2026-11-25). These tests hold the
; live change to what the next boot would build from the same files.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Fn in a session with one pack on disk, a stored configuration and none loaded.
; @param Config {String} The configuration beside the fixture's own.
; @param Fn {Func} (Root) -> nothing.
_HXL_With(Config, Fn) {
	_L4R_WithPack(Session)
	Session(Root, Path) {
		global Features, ConfigurationFile
		global _HotstringExtensionPacks, _HotstringExtensionPaths, _HotstringBoundSources
		HadFeatures := IsSet(Features), HadFile := IsSet(ConfigurationFile)
		Saved := [HadFeatures ? Features : 0, HadFile ? ConfigurationFile : "", _HotstringExtensionPacks,
			_HotstringExtensionPaths, _HotstringBoundSources]
		State := MasterGateState(), SavedState := State.Clone()
		Fixture := _ScopeOwnerFixture()
		try {
			Assert(FSWriteDurable(Fixture.path, Fixture.source . Config))
			ConfigurationFile := Fixture.path
			Features := ManifestBuildFeaturesMap()
			_HotstringExtensionPacks := [], _HotstringExtensionPaths := Map(), _HotstringBoundSources := Map()
			State["initialized"] := false
			Fn.Call(Root)
		} finally {
			Features := HadFeatures ? Saved[1] : unset
			ConfigurationFile := HadFile ? Saved[2] : unset
			_HotstringExtensionPacks := Saved[3], _HotstringExtensionPaths := Saved[4], _HotstringBoundSources := Saved[5]
			for Name, Value in SavedState
				State[Name] := Value
			_ScopeOwnerCleanup(Fixture)
		}
	}
}

; The pack leaves of a feature map, as text.
_HXL_Leaves(Source) {
	Text := ""
	for Category, Enabled in Source["hotstrings"]["groups"] {
		if SubStr(Category, 1, 4) == "ext:"
			Text .= Category . "=" . Enabled . "`n"
	}
	for Category, Sections in Source["hotstrings"]["modules"] {
		if SubStr(Category, 1, 4) != "ext:"
			continue
		for Section, Enabled in Sections
			Text .= Category . "." . Section . "=" . Enabled . "`n"
	}
	return Text
}

global _HXL_CHOICES := '[hotstrings.groups]`n"ext:sample:words" = true`n'
	. '[hotstrings.modules."ext:sample:words"]`nwanted = true`n'

_HXL_MatchesTheNextBoot() {
	_HXL_With(_HXL_CHOICES, Check)
	Check(Root) {
		global Features, ConfigurationFile, _HotstringExtensionPacks, _HSResolveGen
		Boot := ManifestBuildFeaturesMap()
		BootPacks := HotstringExtensions_Prepare(Boot, [Root])
		ApplyConfigToml(Boot, ConfigurationFile)
		Expected := _HXL_Leaves(Boot)
		AssertContains(Expected, "ext:sample:words=1", "the fixture stores a choice for the pack")
		Untouched := Features["hotstrings"]["modules"], Rebuilt := 0, Resolved := _HSResolveGen
		AssertTrue(HotstringExtensions_ApplyLive(HotstringExtensions_Scan([Root]), () => (Rebuilt += 1, true)))
		AssertEqual(Expected, _HXL_Leaves(Features), "an installed pack has the switches its next boot gives it")
		AssertTrue(LayoutManager_SamePacks(BootPacks, _HotstringExtensionPacks))
		AssertEqual(HotstringExtensions_RegistrationPlan(Boot, BootPacks, true).Length,
			HotstringExtensions_RegistrationPlan(Features, _HotstringExtensionPacks, true).Length)
		AssertTrue(_HSResolveGen > Resolved, "a delay or colour resolved before is read again")
		AssertEqual(1, Rebuilt, "the hotstrings are registered again once")
		AssertEqual(ObjPtr(Untouched), ObjPtr(Features["hotstrings"]["modules"]), "no other setting is replaced")
		AssertTrue(HotstringExtensions_ApplyLive([], () => true))
		AssertEqual("", _HXL_Leaves(Features), "a removed pack leaves nothing behind")
		AssertEqual(0, _HotstringExtensionPacks.Length)
	}
}
Test("extension packs: a live change builds what the next boot would (layout-change-in-place)", _HXL_MatchesTheNextBoot)

_HXL_KeepsTheChoiceUnderTheMaster() {
	_HXL_With(_HXL_CHOICES, Check)
	Check(Root) {
		global Features
		MasterGateInitialize(Features, Map("keys", Map()), (*) => false)
		AssertTrue(HotstringExtensions_ApplyLive(HotstringExtensions_Scan([Root]), () => true, Map("master", () => false)))
		AssertEqual(1, MasterGateState()["features"]["hotstrings"]["groups"]["ext:sample:words"], "the choice is kept")
		AssertEqual(0, Features["hotstrings"]["groups"]["ext:sample:words"], "and nothing runs while Hotstrings is off")
		for Name, Expected in Map("Hotstrings", 1, "Layout", 0) {
			_HUI_With([[IsCategoryGated, ((Open, Asked) => Asked == Open).Bind(Name)]],
				() => HotstringExtensions_ApplyLive(HotstringExtensions_Scan([Root]), () => true))
			AssertEqual(Expected, Features["hotstrings"]["groups"]["ext:sample:words"], "the switch asked is the one of Hotstrings")
		}
	}
}
Test("extension packs: a live change respects the Hotstrings switch (layout-change-in-place)", _HXL_KeepsTheChoiceUnderTheMaster)

_HXL_LeavesBoundCategoriesToABoot() {
	_HXL_With("", Check)
	Check(Root) {
		global Features, _HotstringExtensionPacks
		Binding := Map("category", "magic_key", "feature_section", "hotstrings.magic_key", "source", "common")
		Pack := { id: "bound", name: "Bound", dir: Root . "\bound", toml_files: [],
			bound_files: [{ path: Root . "\bound.toml", stem: "bound", category: "ext:bound:bound", sections: [], count: 0, binding: Binding }] }
		Before := _HXL_Leaves(Features), Rebuilt := 0
		AssertFalse(HotstringExtensions_ApplyLive([Pack], () => (Rebuilt += 1, true)),
			"a pack that supplies a bundled category needs a boot")
		AssertEqual(0, Rebuilt)
		AssertEqual(0, _HotstringExtensionPacks.Length, "a refusal changes nothing")
		AssertEqual(Before, _HXL_Leaves(Features))
	}
}
Test("extension packs: a bundled category changes with a boot only (layout-change-in-place)", _HXL_LeavesBoundCategoriesToABoot)
