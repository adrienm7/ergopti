; tests/unit/ai/ui_mutation/test_hotkeys_plan.ahk

; ==============================================================================
; MODULE: AI Hotkey Plan Mutation Tests
; DESCRIPTION:
; Pins the modifier prefixes read from the menu state, the all-or-nothing
; enrichment of a hotkey plan and the check of each enriched entry.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Modifier Prefixes =======
; ====================================
; ====================================

; Asserts the prefixes of one menu state, or its refusal when NavPrefix is false,
; and the number of warnings logged. The shared validation default is "alt".
_HKM_AssertPrefixes(MenuState, NavPrefix, ValPrefix := "", WarningCount := 0) {
	global LLM_Defaults
	HadDefaults := IsSet(LLM_Defaults)
	SavedDefaults := HadDefaults ? LLM_Defaults : 0
	Built := "unset"
	try {
		LLM_Defaults := Map("llm_val_modifiers", "alt", "llm_nav_modifiers", "shift")
		Lines := _HKM_Warnings(() => Built := _LLM_Menu_BuildNavModifierPrefixes(MenuState))
	} finally {
		if HadDefaults
			LLM_Defaults := SavedDefaults
		else
			LLM_Defaults := unset
	}
	AssertEqual(WarningCount, Lines.Length, "warning count")
	if !(NavPrefix is String) {
		AssertEqual(false, Built)
		return
	}
	AssertTrue(Built is Map, "the prefixes must be built")
	AssertEqual(2, Built.Count)
	AssertEqual(NavPrefix, Built["nav_prefix"])
	AssertEqual(ValPrefix, Built["val_prefix"])
}

_HKM_PrefixesBuilt() {
	_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", "win+shift"),
		"^", "+#")
	_HKM_AssertPrefixes(Map("nav_modifiers", "", "val_modifiers", ""), "", "")
	_HKM_AssertPrefixes(Map("nav_modifiers", "", "val_modifiers", "ctrl"), "", "^")
	_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", ""), "^", "")
	_HKM_AssertPrefixes(Map("nav_modifiers", "  ", "val_modifiers", " `t"), "", "")
	_HKM_AssertPrefixes(Map("nav_modifiers", " alt ", "val_modifiers", " ctrl "),
		"!", "^")
}
Test("[hotkeys-plan] each modifier setting becomes its own native prefix",
	_HKM_PrefixesBuilt)

_HKM_PrefixDefaults() {
	_HKM_AssertPrefixes(Map(), "", "!")
	_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl"), "^", "!")
	_HKM_AssertPrefixes(Map("val_modifiers", "ctrl"), "", "^")
}
Test("[hotkeys-plan] an absent validation setting uses the shared default",
	_HKM_PrefixDefaults)

_HKM_PrefixRefusals() {
	for MenuState in [0, "", ["ctrl"]]
		_HKM_AssertPrefixes(MenuState, false)
	for Bad in [5, 0, Map(), ["ctrl"], "ctrl+"] {
		_HKM_AssertPrefixes(Map("nav_modifiers", Bad, "val_modifiers", "ctrl"), false)
		_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", Bad), false)
	}
	_HKM_AssertPrefixes(Map("nav_modifiers", "crtl", "val_modifiers", "ctrl"),
		false, , 1)
	_HKM_AssertPrefixes(Map("nav_modifiers", "ctrl", "val_modifiers", "crtl"),
		false, , 1)
	_HKM_AssertPrefixes(Map("nav_modifiers", "crtl", "val_modifiers", "crtl"),
		false, , 1)
}
Test("[hotkeys-plan] one invalid modifier setting refuses both prefixes",
	_HKM_PrefixRefusals)





; ==================================
; ==================================
; ======= 2/ Plan Enrichment =======
; ==================================
; ==================================

_HKM_AttachEnriches() {
	Reads := []
	Entries := [Map("spec", "^Q", "slot", 1), Map("spec", "up"), Map("spec", "~!f8")]
	Plan := [Entries*]
	AssertEqual(true, _LLM_Menu_AttachPlanPhysicalIdentities(Plan,
		_HKM_CountingPort(Reads)))
	AssertEqual(1, Reads.Length, "the whole plan shares one layout snapshot")
	AssertEqual(3, Plan.Length)
	Expected := [["^vk0051", "^vk51", "^vk51", "^q"],
		["sc0148", "up", "up", "up"],
		["!vk0077", "~!f8", "!f8", "~!f8"]]
	for Index, Values in Expected {
		Entry := Plan[Index]
		AssertTrue(Entry == Entries[Index], "the caller's entries are enriched in place")
		AssertEqual(Values[1], Entry["physical_id"])
		AssertEqual(Values[2], Entry["native_spec"])
		AssertEqual(Values[3], Entry["native_id"])
		AssertEqual(Values[4], Entry["descriptor"]["logical_spec"])
		AssertEqual(Values[1], Entry["descriptor"]["identity"])
	}
	AssertEqual(6, Plan[1].Count)
	AssertEqual(1, Plan[1]["slot"])
	Native := [Map("spec", "^tab")]
	AssertEqual(true, _LLM_Menu_AttachPlanPhysicalIdentities(Native))
	AssertEqual("^vk0009", Native[1]["physical_id"],
		"the running layout answers by default")
	AssertEqual(true, _LLM_Menu_AttachPlanPhysicalIdentities([], _HKM_PermissiveKey))
}
Test("[hotkeys-plan] a valid plan is enriched in place from one layout snapshot",
	_HKM_AttachEnriches)

; Asserts that a plan is refused and that no Map entry gained a key.
_HKM_AssertPlanRefused(Plan, Resolver, Why) {
	Before := []
	for Entry in Plan
		Before.Push(IsSet(Entry) && Entry is Map ? Entry.Count : -1)
	AssertEqual(false, _LLM_Menu_AttachPlanPhysicalIdentities(Plan, Resolver), Why)
	for Index, Count in Before {
		if Count >= 0
			AssertEqual(Count, Plan[Index].Count, Why . ": entry " . Index . " untouched")
	}
}

_HKM_AttachRefusesMalformedPlans() {
	for Plan in [0, "^a", Map("spec", "^a")]
		AssertEqual(false, _LLM_Menu_AttachPlanPhysicalIdentities(Plan,
			_HKM_PermissiveKey), "a " . Type(Plan) . " is not a plan")
	_HKM_AssertPlanRefused([Map("spec", "^tab")], _HKM_FailingPort(),
		"an unreadable layout")
	_HKM_AssertPlanRefused([], _HKM_FailingPort(), "an unreadable layout, empty plan")
	_HKM_AssertPlanRefused([Map("spec", "^a"), , Map("spec", "!a")],
		_HKM_PermissiveKey, "a hole")
	_HKM_AssertPlanRefused([Map("spec", "^a"), "!a"], _HKM_PermissiveKey,
		"an entry that is not a Map")
	_HKM_AssertPlanRefused([Map("spec", "^a"), Map("slot", 2)], _HKM_PermissiveKey,
		"an entry without a spec")
	_HKM_AssertPlanRefused([Map("spec", "^a"), Map("spec", "^b")],
		_HKM_Resolver(Map("a", _HKM_Key("vk", 0x41))), "a key the layout refuses")
	_HKM_AssertPlanRefused([Map("spec", "^a"), Map("spec", "!vk0")],
		_HKM_PermissiveKey, "a spec without textual identity")
}
Test("[hotkeys-plan] a malformed plan is refused before any entry changes",
	_HKM_AttachRefusesMalformedPlans)

_HKM_AttachRefusesDuplicates() {
	; Two spellings, one physical key: Return and Enter.
	SamePhysical := _HKM_Resolver(Map("return", _HKM_Key("vk", 0x0D),
		"enter", _HKM_Key("vk", 0x0D), "a", _HKM_Key("vk", 0x41)))
	_HKM_AssertPlanRefused([Map("spec", "^return"), Map("spec", "a"),
		Map("spec", "^enter")], SamePhysical, "one physical owner twice")
	AssertEqual(true, _LLM_Menu_AttachPlanPhysicalIdentities(
		[Map("spec", "^return"), Map("spec", "!enter")], SamePhysical),
		"other modifiers make another owner")
	; One permanent hotkey name, although the resolver tells the keys apart.
	SameName := _HKM_Resolver(Map("vk041", _HKM_Key("vk", 0x41),
		"vk41", _HKM_Key("vk", 0x42), "a", _HKM_Key("vk", 0x43)))
	_HKM_AssertPlanRefused([Map("spec", "vk041"), Map("spec", "a"),
		Map("spec", "vk41")], SameName, "one permanent name twice")
}
Test("[hotkeys-plan] a duplicate physical key or permanent name refuses the plan",
	_HKM_AttachRefusesDuplicates)





; =================================
; =================================
; ======= 3/ Entry Validity =======
; =================================
; =================================

_HKM_ValidEntry(Spec, Resolver) {
	Plan := [Map("spec", Spec)]
	AssertEqual(true, _LLM_Menu_AttachPlanPhysicalIdentities(Plan, Resolver))
	AssertEqual(true, _LLM_Menu_PlanEntryDescriptorIsValid(Plan[1]),
		"the enriched entry of <" . Spec . "> is valid")
	return Plan[1]
}

_HKM_EntryValidity() {
	Resolver := _HKM_Resolver(Map("l", _HKM_Key("vk", 0x4C), "5", _HKM_Key("vk", 0x35)))
	Entry := _HKM_ValidEntry("^L", Resolver)
	for Field in ["spec", "native_spec", "native_id", "physical_id", "descriptor"] {
		Missing := Entry.Clone()
		Missing.Delete(Field)
		AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Missing),
			"an entry without " . Field)
	}
	for Changes in [Map("spec", "^m"), Map("spec", ""), Map("physical_id", "^vk004D"),
			Map("native_id", "^vk4d"), Map("native_id", ""),
			Map("native_spec", "^vk4D", "native_id", "^vk4d")] {
		Poisoned := Entry.Clone()
		for Field, Value in Changes
			Poisoned[Field] := Value
		AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Poisoned),
			"an entry that disagrees with its descriptor")
	}
	Broken := Entry.Clone()
	Broken["descriptor"] := Entry["descriptor"].Clone()
	Broken["descriptor"]["resolver"] := 0
	AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Broken),
		"a descriptor that cannot be resolved again")
	for Bad in [0, "^l", [Entry]]
		AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Bad))
	; A number equal to the spec text is still not a spec.
	Digit := _HKM_ValidEntry("5", Resolver)
	Digit["spec"] := 5
	AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Digit))
}
Test("[hotkeys-plan] an enriched entry must agree with its frozen descriptor",
	_HKM_EntryValidity)

_HKM_EntryWithoutTextualIdentity() {
	; "vk0" names no key, whatever a resolver answers for it.
	Descriptor := _LLM_Menu_HotkeyResolvedDescriptor("^vk0", _HKM_PermissiveKey)
	AssertTrue(Descriptor is Map)
	AssertEqual("", _LLM_Menu_HotkeyNativeIdentity(Descriptor["native_spec"]))
	AssertEqual(false, _LLM_Menu_PlanEntryDescriptorIsValid(Map("spec", "^vk0",
		"native_spec", Descriptor["native_spec"], "native_id", "",
		"physical_id", Descriptor["identity"], "descriptor", Descriptor)))
}
Test("[hotkeys-plan] an entry without a textual identity is never valid",
	_HKM_EntryWithoutTextualIdentity)
