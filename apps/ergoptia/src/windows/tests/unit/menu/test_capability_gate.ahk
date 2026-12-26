; apps/ergoptia/src/windows/tests/unit/menu/test_capability_gate.ahk

; ==============================================================================
; MODULE: The Capability Gate on Built Windows Menus
; DESCRIPTION:
; A feature whose enable row `requires` a capability this driver probes is
; greyed whole while the probe answers false: every row names the head of the
; capability's reason, unticked and inert, the switch included, and only the
; rows declaring `fixes` for it stay clickable. With the probe answering true,
; nothing, or no probe registered, the menu is as built. `remap_runtime` is not
; probed on Windows (its tap-holds are hooks of this process), so the rule is
; driven through a test capability over the real Tap-Holds declaration, and the
; real one is checked to leave this tray alone.
;
; ROOT CAUSE ENCODED: on macOS the Tap-Holds submenu and the key combinations
; stayed usable with the remap engine missing; the rule now lives in both
; renderers, from one declaration.
; ==============================================================================

; The registry admits snake_case names only, as its Lua twin does.
_MCG_ENGINE() => "test_capability_engine"
_MCG_FIX_ID() => "_test_capability_fix"

; The native rows of a built menu: { label, greyed, checked }, separators left out.
_MCG_Rows(TargetMenu) {
	static MF_GRAYED := 0x1, MF_CHECKED := 0x8
	Rows := []
	Handle := TargetMenu.Handle
	loop TrayMenuItemCount(TargetMenu) {
		Label := TrayMenuHandleItemText(Handle, A_Index - 1)
		if Label == ""
			continue
		State := TrayMenuHandleItemState(Handle, A_Index - 1)
		Rows.Push(Map("label", Label, "greyed", (State & MF_GRAYED) != 0, "checked", (State & MF_CHECKED) != 0))
	}
	return Rows
}

; Builds the Tap-Holds declaration with its switch requiring `Capability`, one
; fix row appended, the switch reading `On` and the capability probe answering
; `Answer` (1, 0, "" or "unregistered").
; @returns {Menu} The built menu.
_MCG_Build(Capability, Answer, On := true) {
	static PROBE_KEY := "_test_capability_gate_probe"
	Root := _MR_GetManifestRoot()
	Counter := 0
	Probe := []
	Providers := Map(), Commands := Map(), Getters := Map()
	for Item in _MMNDS_ProbeDeclaration(Root["tap_holds_menu"], &Counter) {
		if _MR_Get(Item, "type") == "toggle" {
			Item := Item.Clone()
			Item["requires"] := [Capability]
			for StateKey in Item["checked_when"]
				Getters[StateKey] := ((Value) => () => Value)(On)
		}
		Probe.Push(Item)
		Id := _MR_Get(Item, "id")
		if Id != "" {
			Providers[Id] := ((L) => () => [Map("label", L, "action", (*) => 0)])("Probe " . Id)
			Commands[_MR_Get(Item, "command") != "" ? _MR_Get(Item, "command") : Id] := (*) => 0
		}
		for StateKey in _MR_Get(Item, "disabled_when", [])
			Getters[StateKey] := () => true
	}
	Probe.Push(Map("type", "command", "id", _MCG_FIX_ID(), "i18n", "menu.tapholds.owned_install", "fixes", [Capability]))
	Commands[_MCG_FIX_ID()] := (*) => 0
	Root[PROBE_KEY] := Probe
	Declared := Root["capabilities"]
	Added := !Declared.Has(Capability)
	if Added
		Declared[Capability] := Map("reason_key", "menu.capability.remap_runtime_unavailable", "platforms", ["ahk"])
	MenuCapability_ResetForTest()
	if Answer != "unregistered"
		MenuCapability_Register(Capability, "test_capability_gate", ((Value) => () => Value)(Answer))
	try return MenuRenderer_Build(PROBE_KEY, "TapHolds", Map(), "", Providers, Commands, Getters)
	finally {
		Root.Delete(PROBE_KEY)
		if Added
			Declared.Delete(Capability)
		MenuCapability_ResetForTest()
	}
}

_MCG_MissingCapabilityGreysAllButTheFix() {
	Head := _MR_ReasonHead(t("menu.capability.remap_runtime_unavailable"))
	Fix := t("menu.tapholds.owned_install")
	for On in [true, false] {
		Greyed := 0, Fixes := 0
		for Row in _MCG_Rows(_MCG_Build(_MCG_ENGINE(), 0, On)) {
			if Row["label"] == Fix {
				Assert(!Row["greyed"], "the fix row stays clickable")
				Fixes++
				continue
			}
			Assert(Row["greyed"], "greyed while the capability is missing: " . Row["label"])
			Assert(!Row["checked"], "reads as off while the capability is missing: " . Row["label"])
			Assert(!InStr(Row["label"], _MR_ReasonHead(t("menu.category_off_reason"))),
				"the category-off reason gives way to the capability: " . Row["label"])
			Greyed += InStr(Row["label"], " — " . Head) != 0
		}
		AssertEqual(1, Fixes, "the fix row is drawn once")
		Assert(Greyed > 1, "the greyed rows name the missing capability")
		Assert(InStr(_MCG_Rows(_MCG_Build(_MCG_ENGINE(), 0, On))[1]["label"], t("menu.tapholds.enable")) == 1,
			"the switch stays visible")
	}
}
Test("menu: a missing capability greys its feature but the fix row (menu-capability-gating)",
	_MCG_MissingCapabilityGreysAllButTheFix)

_MCG_AnsweredOrUnknownCapabilityLeavesTheMenu() {
	Head := _MR_ReasonHead(t("menu.capability.remap_runtime_unavailable"))
	for Answer in [1, "", "unregistered"] {
		Live := 0
		for Row in _MCG_Rows(_MCG_Build(_MCG_ENGINE(), Answer)) {
			Assert(!InStr(Row["label"], " — " . Head), "no capability reason: " . Row["label"])
			Live += !Row["greyed"]
		}
		Assert(Live > 3, "the rows stay live for the answer " . Answer)
	}
}
Test("menu: an available, unanswered or unprobed capability leaves its feature live (menu-capability-gating)",
	_MCG_AnsweredOrUnknownCapabilityLeavesTheMenu)

; Windows declares no probe for the remap runtime: its tap-holds are hooks of
; this process, so even a probe answering false must not grey them here.
_MCG_RemapRuntimeIsNotProbedOnWindows() {
	Declared := _MR_GetManifestRoot()["capabilities"]
	Assert(Declared.Has("remap_runtime"), "the remap runtime is declared")
	Assert(!_MR_IsForAhk(Declared["remap_runtime"]), "Windows does not probe the remap runtime")
	Head := _MR_ReasonHead(t(Declared["remap_runtime"]["reason_key"]))
	for Row in _MCG_Rows(_MCG_Build("remap_runtime", 0)) {
		Assert(!InStr(Row["label"], " — " . Head), "Tap-Holds stays live on Windows: " . Row["label"])
	}
}
Test("menu: the remap runtime gates nothing on Windows (menu-capability-gating)",
	_MCG_RemapRuntimeIsNotProbedOnWindows)

_MCG_RegistryRefusesASecondProbe() {
	MenuCapability_ResetForTest()
	try {
		MenuCapability_Register(_MCG_ENGINE(), "owner.one", () => 1)
		MenuCapability_Register(_MCG_ENGINE(), "owner.one", () => 0)
		AssertEqual(0, MenuCapability_Read(_MCG_ENGINE()), "its owner registering again replaces its probe")
		Refused := ""
		try MenuCapability_Register(_MCG_ENGINE(), "owner.two", () => 1)
		catch Error as Failure
			Refused := Failure.Message
		AssertContains(Refused, "is already probed by owner.one", "two owners cannot answer for one engine")
		Refused := ""
		try MenuCapability_Register("_" . _MCG_ENGINE(), "owner.one", () => 1)
		catch ValueError as Failure
			Refused := Failure.Message
		AssertEqual("A menu capability name must be snake_case.", Refused, "a name outside snake_case is refused")
		MenuCapability_ResetForTest()
		MenuCapability_Register(_MCG_ENGINE(), "owner.one", () => "no")
		Value := MenuCapability_Read(_MCG_ENGINE(), &Err)
		AssertEqual("", Value, "a non-Boolean answer is no answer")
		Assert(Err != "", "and says why")
	} finally MenuCapability_ResetForTest()
}
Test("menu: a capability takes one owner and a Boolean answer (menu-capability-gating)",
	_MCG_RegistryRefusesASecondProbe)

; A registration refused for its owner or probe says which capability it was.
_MCG_RefusalsNameTheCapability() {
	MenuCapability_ResetForTest()
	try {
		for Case_ in [["", (*) => 1, "owner"], ["probing_module", "probe", "probe function"]] {
			Message := ""
			try MenuCapability_Register(_MCG_ENGINE(), Case_[1], Case_[2])
			catch Error as Failure
				Message := Failure.Message
			AssertContains(Message, _MCG_ENGINE())
			AssertContains(Message, Case_[3])
		}
	} finally MenuCapability_ResetForTest()
}
Test("capability gate: a refused registration names its capability", _MCG_RefusalsNameTheCapability)
