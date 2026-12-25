; tests/unit/settings/engine/scope/test_scope_state_patches.ahk

; ==============================================================================
; MODULE: Scoped State Patch Tests
; DESCRIPTION:
; What the committed rows of a scope leave in the running state: the Features
; leaves, the category gates, the action parameters and the tap-hold intent, and
; which rows refuse the whole scope before anything is written.
;
; FEATURES & RATIONALE:
; 1. Private Features, gates and parameters per case; the gate state is restored.
; 2. Refusals assert that no live map moved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness and world =======
; ====================================
; ====================================

_SSP_World(Callback) {
	global Features, CategoryEnabled, TapHold, GestureActionParameters
	Saved := [Features ?? unset, CategoryEnabled ?? unset, TapHold ?? unset,
		GestureActionParameters ?? unset]
	State := MasterGateState()
	SavedState := State.Clone()
	try {
		Features := Map("layout", Map("ergopti_variant", "plus", "alt", Map("enabled", true)),
			"shortcuts", Map("accented", Map("enabled", true)),
			"hotstrings", Map("sample", Map("one", Map("enabled", true))),
			"llm", Map("max_tokens", 5, "nested", Map("a", 1)))
		CategoryEnabled := Map("Layout", true, "Shortcuts", true, "Hotstrings", true,
			"TapHolds", true, "KeyCombinations", true, "MagicKey", true)
		TapHold := Map("keys", Map("capslock", "escape"), "delay", 3)
		GestureActionParameters := Map("gesture__a", "old", "gesture__b", "keep")
		; Boot initialises the gate state before any scope can run.
		State["initialized"] := true, State["features"] := Map()
		State["tap_hold"] := Map("keys", Map("capslock", "escape"), "delay", 3)
		Callback.Call()
	} finally {
		Features := Saved.Has(1) ? Saved[1] : unset
		CategoryEnabled := Saved.Has(2) ? Saved[2] : unset
		TapHold := Saved.Has(3) ? Saved[3] : unset
		GestureActionParameters := Saved.Has(4) ? Saved[4] : unset
		for Key, Value in SavedState
			State[Key] := Value
	}
}

_SSP_Row(Section, Key, Value) => { Section: Section, Key: Key, Value: Value }
_SSP_Delete(Section, Key) => { Section: Section, Key: Key, Delete: true }
_SSP_None(*) => false





; ======================================
; ======================================
; ======= 2/ Feature patches ===========
; ======================================
; ======================================

_SSP_Patches() {
	global Features
	Claimed := _SSP_Row("not.a.section", "x", 1)
	Rows := [_SSP_Row("llm", "max_tokens", 9), _SSP_Row("action_parameters", "gesture__a", "v"),
		Claimed, _SSP_Delete("layout", "ergopti_variant")]
	Patches := ConfigScopeFeaturePatches(Rows, (Row) => Row == Claimed)
	AssertEqual(2, Patches.Length, "parameter rows and claimed rows patch no feature")
	AssertEqual(5, Features["llm"]["max_tokens"], "building patches changes nothing")
	AssertEqual("plus", Features["layout"]["ergopti_variant"])
	ConfigScopeApplyFeaturePatches(Patches)
	AssertEqual(9, Features["llm"]["max_tokens"])
	AssertEqual(ManifestDefaultFor("layout.ergopti_variant"), Features["layout"]["ergopti_variant"],
		"a deleted row puts the manifest default back")
}
Test("scope patches: written rows set their leaf and deleted rows restore the default",
	_SSP_World.Bind(_SSP_Patches))

_SSP_PatchValueWithFalseDelete() {
	global Features
	Row := _SSP_Row("llm", "max_tokens", 11)
	Row.Delete := false
	ConfigScopeApplyFeaturePatches(ConfigScopeFeaturePatches([Row], _SSP_None))
	AssertEqual(11, Features["llm"]["max_tokens"])
}
Test("scope patches: a row that does not delete keeps its value",
	_SSP_World.Bind(_SSP_PatchValueWithFalseDelete))

_SSP_PatchRefused(Section, Key, Value) {
	AssertThrows(() => ConfigScopeFeaturePatches([_SSP_Row(Section, Key, Value)], _SSP_None))
}
for _SSP_Case in [["unknown", "max_tokens", 1], ["llm", "unknown", 1], ["llm.max_tokens", "x", 1],
		["llm", "nested", 1], ["llm", "max_tokens", Map()]]
	Test("scope patches: [" . _SSP_Case[1] . "]." . _SSP_Case[2] . " with a "
		. Type(_SSP_Case[3]) . " is refused",
		_SSP_World.Bind(_SSP_PatchRefused.Bind(_SSP_Case[1], _SSP_Case[2], _SSP_Case[3])))





; ======================================
; ======================================
; ======= 3/ Desired state swap ========
; ======================================
; ======================================

_SSP_SwapPublishes() {
	global Features, CategoryEnabled, TapHold, GestureActionParameters
	Rows := [_SSP_Row("action_parameters", "gesture__a", TOML_Bool(true)),
		_SSP_Row("action_parameters", "gesture__c", "new"),
		_SSP_Delete("action_parameters", "gesture__b"),
		_SSP_Delete("action_parameters", "gesture__absent"),
		_SSP_Row("llm", "max_tokens", 7)]
	Runtime := 0
	Swap := ConfigScopeDesiredStateSwap(Rows, _SSP_None, 0, &Runtime)
	AssertEqual(5, Features["llm"]["max_tokens"], "nothing is live before the swap")
	AssertEqual("old", GestureActionParameters["gesture__a"])
	AssertEqual(7, Runtime["llm"]["max_tokens"])
	AssertEqual(true, Swap.Call())
	AssertEqual(7, Features["llm"]["max_tokens"])
	AssertEqual(1, GestureActionParameters["gesture__a"], "a TOML Boolean is a native Boolean")
	AssertEqual("new", GestureActionParameters["gesture__c"])
	AssertFalse(GestureActionParameters.Has("gesture__b"))
	AssertEqual(2, GestureActionParameters.Count)
	AssertEqual("escape", TapHold["keys"]["capslock"], "untouched tap-holds stay")
}
Test("scope swap: features and action parameters are published together",
	_SSP_World.Bind(_SSP_SwapPublishes))

_SSP_SwapCategoryOff(Value) {
	global Features, CategoryEnabled
	Runtime := 0
	Swap := ConfigScopeDesiredStateSwap(
		[_SSP_Row("category_enabled", "layout", Value)], _SSP_None, 0, &Runtime)
	AssertTrue(CategoryEnabled["Layout"])
	AssertFalse(Runtime["layout"]["alt"]["enabled"], "the closed gate projects the layout off")
	Swap.Call()
	AssertEqual(false, CategoryEnabled["Layout"] ? true : false)
	AssertFalse(Features["layout"]["alt"]["enabled"])
	AssertTrue(MasterGateState()["features"]["layout"]["alt"]["enabled"], "the user's choice is retained")
	AssertTrue(Features["shortcuts"]["accented"]["enabled"], "another root is untouched")
}
Test("scope swap: a written category gate replaces its whole root",
	_SSP_World.Bind(_SSP_SwapCategoryOff.Bind(false)))
Test("scope swap: a TOML Boolean closes a category gate too",
	_SSP_World.Bind(_SSP_SwapCategoryOff.Bind(TOML_Bool(false))))

_SSP_SwapCategoryDeleted() {
	global CategoryEnabled
	CategoryEnabled["Shortcuts"] := !ManifestDefaultFor("category_enabled.shortcuts")
	ConfigScopeDesiredStateSwap([_SSP_Delete("category_enabled", "shortcuts")], _SSP_None).Call()
	AssertEqual(ManifestDefaultFor("category_enabled.shortcuts"), CategoryEnabled["Shortcuts"])
}
Test("scope swap: a deleted category gate returns to its default", _SSP_World.Bind(_SSP_SwapCategoryDeleted))

_SSP_SwapTapHold() {
	global TapHold
	Desired := Map("keys", Map("capslock", "enter"), "delay", 4)
	ConfigScopeDesiredStateSwap([], _SSP_None, Desired).Call()
	AssertEqual("enter", TapHold["keys"]["capslock"])
	AssertEqual(4, TapHold["delay"])
	AssertEqual("enter", MasterGateState()["tap_hold"]["keys"]["capslock"])
}
Test("scope swap: a tap-hold intent is published with its desired copy", _SSP_World.Bind(_SSP_SwapTapHold))

_SSP_SwapTapHoldGate() {
	global TapHold
	ConfigScopeDesiredStateSwap([_SSP_Row("category_enabled", "tap_holds", false)], _SSP_None).Call()
	AssertEqual(0, TapHold["keys"].Count, "a closed tap-hold gate empties the runtime keys")
	AssertEqual("escape", MasterGateState()["tap_hold"]["keys"]["capslock"], "the intent is retained")
}
Test("scope swap: closing the tap-hold gate empties only the runtime", _SSP_World.Bind(_SSP_SwapTapHoldGate))

_SSP_SwapClaimed() {
	global Features
	ConfigScopeDesiredStateSwap([_SSP_Row("nowhere", "x", 1)], (*) => true).Call()
	AssertEqual(5, Features["llm"]["max_tokens"])
}
Test("scope swap: a row the caller applies itself is not resolved", _SSP_World.Bind(_SSP_SwapClaimed))

_SSP_SwapRefused(Section, Key, Value) {
	global Features
	AssertThrows(() => ConfigScopeDesiredStateSwap([_SSP_Row(Section, Key, Value)], _SSP_None))
	AssertEqual(5, Features["llm"]["max_tokens"])
}
for _SSP_Case in [["unknown", "max_tokens", 1], ["llm", "unknown", 1], ["llm.max_tokens", "x", 1],
		["llm", "nested", 1], ["llm", "max_tokens", Map()], ["category_enabled", "nothing", true]]
	Test("scope swap: [" . _SSP_Case[1] . "]." . _SSP_Case[2] . " with a "
		. Type(_SSP_Case[3]) . " refuses the scope",
		_SSP_World.Bind(_SSP_SwapRefused.Bind(_SSP_Case[1], _SSP_Case[2], _SSP_Case[3])))

_SSP_CategoryNamesAndRoots() {
	global CategoryEnabled
	AssertEqual("KeyCombinations", _ConfigScopeCategoryName(CategoryEnabled, "key_combinations"))
	AssertEqual("TapHolds", _ConfigScopeCategoryName(CategoryEnabled, "tap_holds"))
	for Name, Root in Map("Layout", "layout", "Shortcuts", "shortcuts", "KeyCombinations", "shortcuts",
			"TapHolds", "tap_holds", "Hotstrings", "hotstrings", "MagicKey", "hotstrings")
		AssertEqual(Root, _ConfigScopeCategoryRoot(Name), Name)
	AssertEqual(1, _ConfigScopeRowValue({ Value: TOML_Bool(true) }))
	AssertEqual(0, _ConfigScopeRowValue({ Value: TOML_Bool(false) }))
	AssertEqual("1", _ConfigScopeRowValue({ Value: "1" }))
}
Test("scope swap: each category gate maps to its config key and Features root",
	_SSP_World.Bind(_SSP_CategoryNamesAndRoots))

_SSP_LiveParameters() {
	global GestureActionParameters
	Kept := _SSP_Row("action_parameters", "gesture__b", "x")
	NotDeleted := _SSP_Row("action_parameters", "gesture__b", "x")
	NotDeleted.Delete := false
	Result := ConfigScopeLiveParameters([_SSP_Delete("action_parameters", "gesture__a"), Kept, NotDeleted,
		_SSP_Delete("llm", "gesture__b"), _SSP_Delete("action_parameters", "gesture__absent")])
	AssertEqual(1, Result.Count)
	AssertEqual("keep", Result["gesture__b"])
	AssertEqual(2, GestureActionParameters.Count, "the live map is untouched")
}
Test("scope parameters: only deleted action parameters leave the copy", _SSP_World.Bind(_SSP_LiveParameters))
