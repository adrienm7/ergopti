; tests/unit/settings/engine/persistence/test_keyboard_binding_identity.ahk

; ==============================================================================
; MODULE: Shared Keyboard Binding Identity Tests
; DESCRIPTION:
; Pure native policy replays handwritten identities without inventing a native
; publication. Complete keyboard source admission remains the native owner task.
; ==============================================================================

#Requires AutoHotkey v2.0

TestConfigKeyboardBindingIdentity_Corpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\config_binding_identity\keyboard_vectors.json", "UTF-8"))
	AssertEqual(17, Corpus["vectors"].Length, "independent handwritten keyboard identity vectors")
	Ids := Corpus["ids"]
	Catalogue := ConfigBindingIdentityKeyboardCatalogue(Ids)
	Admitted := Ids[1]
	Ids[1] := "changed_after_capture"
	Assert(Catalogue["slots"].Has(Admitted), "detached publication retains the admitted source value")
	Assert(!Catalogue["slots"].Has("changed_after_capture"), "source mutation does not rewrite the detached catalogue")
	for Row in Corpus["vectors"] {
		AssertEqual(Row["expected"], ConfigBindingIdentityKeyboardStatus(Row["binding"], Catalogue), Row["name"])
		AssertEqual("unjudged", ConfigBindingIdentityKeyboardStatus(Row["binding"]), Row["name"] . ": unavailable authority")
	}
	AssertEqual("no keyboard shortcut slot of this build has this name", ConfigBindingIdentityKeyboardRetiredReason())
}

TestConfigKeyboardBindingIdentity_InvalidSources() {
	for Ids in [[], ["primary_k", "primary_k"], [""], ["nested__id"], [true], Map(1, "primary_k")]
		AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Ids), "invalid native source refuses before publication")
	Sparse := Array()
	Sparse.Length := 2
	Sparse[2] := "primary_k"
	AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Sparse), "sparse native source refuses before publication")
	Catalogue := ConfigBindingIdentityKeyboardCatalogue(["primary_k", "Ctrl_k"])
	AssertEqual(2, Catalogue["slots"].Count, "case-distinct admitted source identities remain independent")
}

TestConfigKeyboardBindingIdentity_InvalidCatalogues() {
	for Catalogue in [false, Map(), Map("prefix", "script__", "slots", Map("primary_k", true)),
		Map("prefix", "keyboard__", "slots", Map()), Map("prefix", "keyboard__", "slots", Map("primary_k", false)),
		Map("prefix", "keyboard__", "slots", Map("", true)), Map("prefix", "keyboard__", "slots", Map("nested__id", true))]
		AssertThrows(ConfigBindingIdentityKeyboardStatus.Bind("keyboard__removed", Catalogue), "malformed explicit authority refuses")
}

Test("Config binding identity: keyboard replays independent exact identities without publishing an owner",
	TestConfigKeyboardBindingIdentity_Corpus)
Test("Config binding identity: keyboard rejects empty sparse duplicate and typed native sources",
	TestConfigKeyboardBindingIdentity_InvalidSources)
Test("Config binding identity: keyboard rejects malformed explicit publication metadata",
	TestConfigKeyboardBindingIdentity_InvalidCatalogues)


class _CKBI_DerivedArray extends Array {
}

_CKBI_RejectCallback(Counter, *) {
	Counter[1] += 1
	throw Error("An invalid keyboard source callback must never execute.")
}

TestConfigKeyboardBindingIdentity_NamedProperties() {
	Named := ["primary_k"]
	Named.named := "primary_j"
	AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Named), "named native Array members refuse")
	for PropertyName in ["OwnProps", "Has", "Length", "__Item", "__Enum", "Get"] {
		Counter := [0]
		Ids := ["primary_k"]
		Ids.DefineProp(PropertyName, { Get: _CKBI_RejectCallback.Bind(Counter), Call: _CKBI_RejectCallback.Bind(Counter) })
		AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Ids), PropertyName . ": named callback source refuses")
		AssertEqual(0, Counter[1], PropertyName . ": source rejection must not execute any callback")
		AssertEqual("primary_k", Array.Prototype.Get.Call(Ids, 1), PropertyName . ": native indexed source stays intact")
	}
}

TestConfigKeyboardBindingIdentity_DerivedSources() {
	Derived := _CKBI_DerivedArray("primary_k")
	AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Derived), "derived native Array source refuses")
	Counter := [0]
	Prototype := Array()
	Prototype.DefineProp("Has", { Call: _CKBI_RejectCallback.Bind(Counter) })
	Ids := ["primary_k"]
	ObjSetBase(Ids, Prototype)
	AssertThrows(ConfigBindingIdentityKeyboardCatalogue.Bind(Ids), "a distinct inherited native Array source refuses")
	AssertEqual(0, Counter[1], "inherited source rejection must not execute its overridden Has")
	AssertEqual("primary_k", Array.Prototype.Get.Call(Ids, 1), "rejected inherited source retains its native indexed cell")
}

Test("Config binding identity: keyboard rejects named Array metadata without invoking source callbacks",
	TestConfigKeyboardBindingIdentity_NamedProperties)
Test("Config binding identity: keyboard rejects derived and inherited callback Array sources",
	TestConfigKeyboardBindingIdentity_DerivedSources)





; ================================================
; ================================================
; ======= Native Keyboard Slot Publication =======
; ================================================
; ================================================

; The boot loader, the cleanup and the input owner judged keyboard slots by
; three different rules: the loader by a lowercase grammar, the input owner by
; no rule at all (any persisted slot whose prefix resolved became a live
; hotkey, a case-insensitive « CTRL_K » or a hand-written « primary_f1 »
; included, while the cleanup offered to delete it), and the parameter owner
; never judged a keyboard binding, so a parameter of a slot this build lacks
; stayed unread and unoffered forever. One published slot domain now serves
; all three (keyboard-slot-publication).
_CKBI_CurrentSlots() {
	return ["primary_k", "primary_shift_space", "alt_9", "meta_period", "meta_sc029", "meta_SC03A", "meta_star"]
}
_CKBI_ForeignSlots() {
	return ["primary_f1", "CTRL_K", "ctrl_alt_k", "meta_SC0FF", "super_space"]
}

TestConfigKeyboardBindingIdentity_OwnerAndLoaderAgree() {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, _IniCache, KEYBOARD_SLOT_GROUPS
	SavedAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	try {
		Tree := ManifestBuildFeaturesMap()
		Stored := Map()
		Stored.CaseSense := "On"
		for Slot in _CKBI_CurrentSlots() {
			AssertEqual("", TomlConfigUnknownKind(Tree, "shortcuts.keyboard", Slot), Slot . ": a slot the input owner binds is no unused key")
			Stored[Slot] := "none"
		}
		for Slot in _CKBI_ForeignSlots() {
			AssertEqual("leaf", TomlConfigUnknownKind(Tree, "shortcuts.keyboard", Slot), Slot . ": the loader reports it as unused")
			Stored[Slot] := "none"
		}
		KEYBOARD_SHORTCUT_DEFAULTS := Map()
		KeyboardShortcutAssignments := Map()
		KeyboardShortcutAssignments.CaseSense := "On"
		_IniCache := Map("shortcuts.keyboard", Stored)
		ReadKeyboardShortcutsConfig()
		for Slot in _CKBI_CurrentSlots()
			AssertTrue(KeyboardShortcutAssignments.Has(Slot), Slot . ": the input owner reads its own slot")
		for Slot in _CKBI_ForeignSlots()
			AssertFalse(KeyboardShortcutAssignments.Has(Slot), Slot . ": an unused key never becomes a live hotkey")
		Offered := []
		for Group in KEYBOARD_SLOT_GROUPS
			Offered.Push(Group["prefix"])
		AssertEqual(_CUK_Join(KeyboardSlotDeclaration()["groups"]), _CUK_Join(Offered),
			"the tray's chord groups are exactly the published slot groups")
	} finally {
		KeyboardShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(SavedDefaults) ? SavedDefaults : unset
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
	}
}
Test("Config binding identity: the keyboard input owner and the boot loader admit the same slots (keyboard-slot-publication)",
	TestConfigKeyboardBindingIdentity_OwnerAndLoaderAgree)

; An action an upgrade retired, or a mistyped one, leaves its slot on the shipped
; default: the key then runs another action than the configured one, so both
; readers must name it in the log. The two are drifted twins, and only one had
; learned to.
TestConfigKeyboardBindingIdentity_UnknownActionsAreReported() {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, _IniCache
	global SCRIPT_SHORTCUT_SLOTS, ScriptShortcutAssignments, ScriptShortcutChordsOn, ScriptShortcutChordsRead
	SavedAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedDefaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	SavedScript := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	SavedSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	SavedOn := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	SavedRead := IsSet(ScriptShortcutChordsRead) ? ScriptShortcutChordsRead : unset
	ScriptSlot := "script_altgr_enter"
	Lines := []
	try {
		KEYBOARD_SHORTCUT_DEFAULTS := Map("primary_k", "none")
		KeyboardShortcutAssignments := Map()
		SCRIPT_SHORTCUT_SLOTS := [ScriptSlot]
		ScriptShortcutAssignments := Map(ScriptSlot, "none")
		_IniCache := Map(ConfigKey.SHORTCUTS_KEYBOARD, Map("primary_k", "retired_keyboard_action"),
			ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Map(ScriptSlot, "retired_script_action"))
		LoggerSetTestSink((Line) => Lines.Push(Line))
		ReadKeyboardShortcutsConfig()
		ReadScriptShortcutsConfig()
		KeptScript := ScriptShortcutAssignments[ScriptSlot]
	} finally {
		LoggerClearTestSink()
		KeyboardShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(SavedDefaults) ? SavedDefaults : unset
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
		ScriptShortcutAssignments := IsSet(SavedScript) ? SavedScript : unset
		SCRIPT_SHORTCUT_SLOTS := IsSet(SavedSlots) ? SavedSlots : unset
		ScriptShortcutChordsOn := IsSet(SavedOn) ? SavedOn : unset
		ScriptShortcutChordsRead := IsSet(SavedRead) ? SavedRead : unset
	}
	AssertEqual("none", KeptScript, "the slot keeps its default")
	for Expected in [["primary_k", "retired_keyboard_action"], [ScriptSlot, "retired_script_action"]] {
		Reported := 0
		for Line in Lines
			Reported += InStr(Line, "[WARNING]") && InStr(Line, Expected[1]) && InStr(Line, Expected[2]) ? 1 : 0
		AssertEqual(1, Reported, Expected[1] . ": the unknown action is reported once")
	}
}
Test("Config binding identity: both shortcut readers report an action this build does not have",
	TestConfigKeyboardBindingIdentity_UnknownActionsAreReported)

TestConfigKeyboardBindingIdentity_ParametersFollowThePublication() {
	global GestureActionParameters
	Saved := GestureActionParameters
	try {
		Tree := ManifestBuildFeaturesMap()
		for Slot in _CKBI_CurrentSlots() {
			if Slot == "meta_SC03A"
				continue
			Key := GestureBindingId("keyboard", Slot) . "__open_url"
			AssertEqual("current", TomlConfigActionParameterBindingStatus(Key), Slot)
			Owner := ""
			AssertEqual("", TomlConfigUnknownKind(Tree, "action_parameters", Key, &Owner), Slot)
			AssertEqual("Gestures", Owner, Slot)
		}
		Retired := "keyboard__primary_f1__open_url"
		AssertEqual("retired", TomlConfigActionParameterBindingStatus(Retired))
		AssertEqual("section", TomlConfigUnknownKind(Tree, "action_parameters", Retired),
			"a retired keyboard parameter is offered for explicit cleanup")
		AssertEqual("unjudged", TomlConfigActionParameterBindingStatus("Keyboard__ctrl_k__open_url"),
			"another prefix spelling is no keyboard binding")
		GestureActionParameters := Map()
		GestureActionParameters.CaseSense := "On"
		GestureActionParameters[Retired] := "https://example.invalid/"
		AssertEqual("", GestureGetActionParameter("keyboard__primary_f1", "open_url"), "a retired binding reads neutral")
		Writes := 0
		Writer := (*) => (Writes += 1, true)
		AssertFalse(GestureSetActionParameter("keyboard__primary_f1", "open_url", "https://other.invalid/", Writer, (*) => 0))
		AssertEqual(0, Writes, "a retired binding is refused before any write")
		AssertEqual("https://example.invalid/", GestureActionParameters[Retired], "its source value is kept for the cleanup")
	} finally GestureActionParameters := Saved
}
Test("Config binding identity: keyboard parameters are judged against the published slot domain (keyboard-slot-publication)",
	TestConfigKeyboardBindingIdentity_ParametersFollowThePublication)

; (keyboard-slot-row-cost) Every keyboard row of the Shortcuts menu reads its action's
; parameter, and each read rebuilt the slot catalogue to judge retirement, about 4 ms,
; even with nothing stored: 180 ms of one menu build (2026-12-15). An absent parameter
; now reads "" at once; a stored one on a retired binding still reads neutral.
_CKBI_ReadAbsent(Binding) {
	loop 100
		GestureGetActionParameter(Binding, "open_url")
}

TestConfigKeyboardBindingIdentity_AbsentParameterSkipsTheJudgement() {
	global GestureActionParameters
	Saved := GestureActionParameters
	try {
		GestureActionParameters := Map()
		GestureActionParameters.CaseSense := "On"
		Binding := GestureBindingId("keyboard", _CKBI_CurrentSlots()[1])
		AssertEqual("current", TomlConfigParameterBindingStatus(Binding), "control: a published binding")
		AssertEqual("", GestureGetActionParameter(Binding, "open_url"))
		; 100 absent reads against one judgement: a read that judged would cost 100.
		Cost := TestCostRatio(_CKBI_ReadAbsent.Bind(Binding), () => TomlConfigParameterBindingStatus(Binding))
		Assert(Cost < 20, "100 absent parameters are read without judging the binding, at the cost of "
			. Round(Cost, 1) . " judgement(s)")
		GestureActionParameters["keyboard__primary_f1__open_url"] := "https://example.invalid/"
		AssertEqual("", GestureGetActionParameter("keyboard__primary_f1", "open_url"), "a retired binding still reads neutral")
		GestureActionParameters[Binding . "__open_url"] := "https://example.invalid/"
		AssertEqual("https://example.invalid/", GestureGetActionParameter(Binding, "open_url"), "a current one reads its value")
	} finally GestureActionParameters := Saved
}
Test("Config binding identity: an absent keyboard parameter reads empty without judging its binding (keyboard-slot-row-cost)",
	TestConfigKeyboardBindingIdentity_AbsentParameterSkipsTheJudgement)
