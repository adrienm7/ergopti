; tests/unit/menu/test_live_apply.ahk

; ==============================================================================
; MODULE: Tray Commands Applied Live
; DESCRIPTION:
; A tray command whose runtime reads its state at press time applies the
; change in place: the durable write publishes the state, the tray is rebuilt
; and no reload runs. A reload took ten to twelve seconds on the maintainer's
; machine, long enough to take the click for a failure (menu-live-apply-2026-12-03).
; The script-management chords are covered by test_script_control_submenu.ahk;
; this file covers the gesture slots and the « Rechargement… » notice every
; remaining reload shows at once.
; ==============================================================================

; How many reloads the stub recorded.
_MLA_ReloadCount() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText {
		if IsObject(Entry) && Entry.HasOwnProp("kind") && Entry.kind == "reload_preserving_suspend"
			Count += 1
	}
	return Count
}

; A gesture slot picked in the menu runs its new action at the next gesture:
; GestureRunSlotAction reads GestureAssignments, which the commit publishes.
_MLA_GestureSlotIsLive() {
	global ConfigurationFile, GestureAssignments
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldAssignments := GestureAssignments.Clone()
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Slot := GestureSlotIds()[1]
	try {
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(SetGestureSlotAction(Slot, "none", CountRebuild), "the gesture slot is cleared")
		AssertEqual("none", GestureAssignments[Slot], "the next gesture reads the new action")
		AssertTrue(SetGestureSlotAction(Slot, "tab_next", CountRebuild), "the gesture slot takes an action")
		AssertEqual("tab_next", GestureAssignments[Slot], "the next gesture runs it")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a gesture slot change never reloads")
		AssertEqual(2, Rebuilds, "each change rebuilds the tray once")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertEqual("tab_next", Parsed["gestures"][Slot], "the change is durable")
	} finally {
		GestureAssignments := OldAssignments
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a gesture slot's new action is live without a reload (menu-live-apply-2026-12-03)",
	_MLA_GestureSlotIsLive)

; The commands converted to live apply carry no reload, so a later edit that
; puts one back is caught even where no behaviour test reaches.
_MLA_ConvertedCommandsDoNotReload() {
	for Name in ["SetScriptShortcutAction", "SetScriptShortcutChordsOn", "ScriptShortcutsApplyScope",
			"_ScriptShortcutScopePlan", "ScriptShortcutsMenuFollow", "SetGestureSlotAction",
			"SetTapKeyAction", "MenuFollowLiveChange", "KeyboardShortcutApplyLive", "_KeyboardShortcutBindLive",
			"KeyboardShortcutsFollowBroker", "StarSlotRestartLive"] {
		Body := _StripFullLineComments(_DriverFuncBody(Name))
		Assert(Body != "", Name . " must exist for this scan to mean anything")
		AssertEqual(0, InStr(Body, "ReloadPreservingSuspend"), Name . " applies live and must not reload")
		AssertEqual(0, InStr(Body, "ConfigScopeCommitOperations"),
			Name . " must not take the terminal scope transaction, which settles through a reload")
	}
}
Test("menu live apply: the converted tray commands never reload (menu-live-apply-2026-12-03)",
	_MLA_ConvertedCommandsDoNotReload)

; A tray command that still reloads tells the user at once: the successor's
; tray answers only seconds later. The notice follows a launched successor and
; stays off for a caller with its own quiet stage report (the layout poll).
_MLA_ReloadAnnouncesItself() {
	Core := _StripFullLineComments(_DriverFuncBody("_ReloadPreservingSuspendNonCritical"))
	Announce := _StripFullLineComments(_DriverFuncBody("_ReloadAnnounce"))
	Assert(Core != "" && Announce != "", "the reload core and its notice must exist")
	Launch := InStr(Core, "Launched := SuspendHandoffReload(")
	Notice := InStr(Core, "_ReloadAnnounce()")
	Assert(Launch > 0 && Notice > Launch, "the notice follows the successor's launch")
	Assert(InStr(Core, "Launched == 1 && !HasMethod(StageFailureFn, " . Chr(34) . "Call" . Chr(34) . ")") > 0,
		"the notice shows only for a launched reload without a quiet stage report")
	Assert(InStr(Announce, "t(" . Chr(34) . "menu.reloading" . Chr(34) . ")") > 0,
		"the notice reads the shared « Rechargement… » text")
}
Test("menu live apply: a reload that still happens shows « Rechargement… » at once (menu-live-apply-2026-12-03)",
	_MLA_ReloadAnnouncesItself)

; A keyboard slot with its own hotkey follows its action live: "none" turns the
; hotkey off so the chord reaches the system, an action turns it back on, and an
; AI action stays off while the AI is off. Before, every slot change reloaded.
_MLA_KeyboardHandleFollowsAction() {
	Slot := "primary_shift_v"
	Bindings := _KeyboardShortcutBindings()
	Saved := Bindings.Get(Slot, 0)
	Calls := []
	SetEnabled(Handle, Enabled) {
		Calls.Push(Handle . "=" . (Enabled ? "on" : "off"))
		return true
	}
	try {
		_KeyboardShortcutRecordBinding(Slot, "handle", "h-test")
		AssertTrue(KeyboardShortcutApplyLive(Slot, "none", SetEnabled), "clearing the slot is live")
		AssertTrue(KeyboardShortcutApplyLive(Slot, "tab_next", SetEnabled), "a new action is live")
		AssertEqual("h-test=off,h-test=on", Calls[1] . "," . Calls[2], "the slot's own hotkey follows its action")
		_KeyboardShortcutRecordBinding(Slot, "layout")
		AssertTrue(KeyboardShortcutApplyLive(Slot, "none", SetEnabled), "a layout variant asks its action at each press")
		_KeyboardShortcutRecordBinding(Slot, "physical")
		AssertFalse(KeyboardShortcutApplyLive(Slot, "tab_next", SetEnabled),
			"a slot of the physical delivery owner still needs the reload that rebuilds its claims")
		AssertEqual(2, Calls.Length, "only the slot's own hotkey is touched")
	} finally {
		if (Saved is Map)
			Bindings[Slot] := Saved
		else if Bindings.Has(Slot)
			Bindings.Delete(Slot)
	}
}
Test("menu live apply: a keyboard slot's hotkey follows its new action live (menu-live-apply-2026-12-04)",
	_MLA_KeyboardHandleFollowsAction)

; The Shortcuts category switch follows live: off turns every slot's own hotkey
; off and stands a layout variant's slot down, on binds the slot the boot left
; unbound while the gate was off and turns the others back on, and the Win
; broker is acquired again each time. Before, each flip reloaded the driver
; because KeyboardShortcutsBindAll binds no slot while the gate is off.
_MLA_ShortcutsCategoryFollowsLive() {
	global KeyboardShortcutAssignments, CategoryEnabled
	Bound := "primary_shift_v"
	Fresh := "primary_b"
	Bindings := _KeyboardShortcutBindings()
	SavedBound := Bindings.Get(Bound, 0)
	SavedFresh := Bindings.Get(Fresh, 0)
	HadAssignments := IsSet(KeyboardShortcutAssignments)
	SavedAssignments := HadAssignments ? KeyboardShortcutAssignments : 0
	SavedCategories := CategoryEnabled.Clone()
	Calls := []
	Binds := []
	Brokers := 0
	SetEnabled(Handle, Enabled) {
		Calls.Push(Handle . "=" . (Enabled ? "on" : "off"))
		return true
	}
	Bind(Chord, Callback) {
		Binds.Push(Chord)
		return "h-fresh"
	}
	Broker() {
		Brokers += 1
		return true
	}
	try {
		KeyboardShortcutAssignments := Map(Bound, "tab_next", Fresh, "tab_previous")
		_KeyboardShortcutRecordBinding(Bound, "handle", "h-bound")
		if Bindings.Has(Fresh)
			Bindings.Delete(Fresh)
		CategoryEnabled["Shortcuts"] := false
		AssertTrue(KeyboardShortcutsFollowCategory(SetEnabled, Bind, Broker), "the gate off is followed")
		AssertEqual("h-bound=off", _MLA_Join(Calls), "the slot's own hotkey is released")
		AssertEqual(0, Binds.Length, "nothing is bound while the gate is off")
		AssertFalse(Bindings.Has(Fresh), "the unbound slot stays unbound")
		CategoryEnabled["Shortcuts"] := true
		Calls := []
		AssertTrue(KeyboardShortcutsFollowCategory(SetEnabled, Bind, Broker), "the gate on is followed")
		AssertEqual("h-bound=on", _MLA_Join(Calls), "the slot's own hotkey is armed again")
		AssertEqual(1, Binds.Length, "the slot the boot skipped is bound now")
		AssertEqual("h-fresh", Bindings[Fresh]["handle"], "its binding is recorded")
		AssertEqual(2, Brokers, "the Win broker is acquired again each time")
		AssertFalse(Bindings.Has(Bound) && Bindings[Bound]["kind"] != "handle", "the bound slot keeps its handle")
		; A slot on a layout variant asks the gate at each press.
		_KeyboardShortcutLayoutChords()["^+SC0FE"] := Bound
		CategoryEnabled["Shortcuts"] := false
		AssertFalse(KeyboardShortcutRunLayoutChord("^+SC0FE"), "a layout variant's slot stands down with the gate off")
		; ApplyLive keeps a slot's own hotkey off while the gate is off.
		Calls := []
		AssertTrue(KeyboardShortcutApplyLive(Bound, "tab_next", SetEnabled), "a slot change is live")
		AssertEqual("h-bound=off", _MLA_Join(Calls), "the gate off keeps the hotkey released")
	} finally {
		_KeyboardShortcutLayoutChords().Delete("^+SC0FE")
		KeyboardShortcutAssignments := HadAssignments ? SavedAssignments : unset
		CategoryEnabled := SavedCategories
		for Pair in [[Bound, SavedBound], [Fresh, SavedFresh]] {
			if (Pair[2] is Map)
				Bindings[Pair[1]] := Pair[2]
			else if Bindings.Has(Pair[1])
				Bindings.Delete(Pair[1])
		}
	}
}
Test("menu live apply: the Shortcuts category follows live (tray-live-rest-2026-12-12)",
	_MLA_ShortcutsCategoryFollowsLive)

; An unbound Win slot on a physical key taking its first action is the broker's:
; it binds no hotkey of its own and joins the cohort KeyboardShortcutsFollowBroker
; acquires again. Before, it was reported for a reload.
_MLA_KeyboardNewWinSlotIsLive() {
	Bindings := _KeyboardShortcutBindings()
	AssertFalse(Bindings.Has("meta_SC027"), "the probe slot starts unbound")
	AssertTrue(KeyboardShortcutApplyLive("meta_SC027", "tab_next", (*) => true, (*) => AssertTrue(false, "no bind")),
		"a new Win slot on a physical key waits for the broker, not for a reload")
	AssertTrue(KeyboardShortcutApplyLive("meta_SC027", "none", (*) => true), "clearing an unbound slot changes nothing")
}
Test("menu live apply: a new Win slot needs no reload (menu-live-apply-2026-12-09)",
	_MLA_KeyboardNewWinSlotIsLive)

; A physical slot follows the delivery owner live instead of reloading.
_MLA_KeyboardPhysicalSlotIsLive() {
	Bindings := _KeyboardShortcutBindings()
	Slot := PhysicalSlots.PREFIX . "live_probe"
	Saved := Bindings.Get(Slot, 0)
	Seen := []
	try {
		_KeyboardShortcutRecordBinding(Slot, "physical")
		Follow(S, A) {
			Seen.Push(S . "=" . A)
			return true
		}
		AssertTrue(KeyboardShortcutApplyLive(Slot, "tab_next", (*) => true, 0, Follow),
			"a physical slot's new action is live")
		AssertEqual(Slot . "=tab_next", Seen.Length ? Seen[1] : "", "the delivery owner follows the slot")
	} finally {
		if (Saved is Map)
			Bindings[Slot] := Saved
		else if Bindings.Has(Slot)
			Bindings.Delete(Slot)
	}
}
Test("menu live apply: a physical slot follows the delivery owner live (menu-live-apply-2026-12-09)",
	_MLA_KeyboardPhysicalSlotIsLive)

; While physical delivery is not qualified the boot binds nothing: a physical
; slot's change has nothing to follow and never touches a hotkey.
_MLA_PhysicalFollowWithoutDelivery() {
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_any", "tab_next",
		Map("available", (*) => false, "unbind", (*) => AssertTrue(false, "nothing to unbind"))),
		"an unqualified delivery owner follows by doing nothing")
}
Test("menu live apply: an unqualified physical owner has nothing to follow (menu-live-apply-2026-12-09)",
	_MLA_PhysicalFollowWithoutDelivery)

; Every keyboard slot change advances the configuration generation each Win
; broker variant was acquired with. Without a new cohort, Win+★ and every Win
; slot the broker serves stopped answering after the first live slot change.
_MLA_BrokerRestartsAfterSlotChange() {
	State := StarSlotState(), Saved := State.Clone()
	Calls := []
	try {
		State["initialized"] := true
		State["native_handles"] := Map("SC027", "native-old")
		State["ordinary_claim"] := Map("slot", "meta_x", "slots", ["meta_x"])
		State["ordinary_handles"] := Map("meta_x", "own-x")
		State["ordinary_restore"] := Map()
		Generation := State["configuration_generation"]
		StarSlotConfigurationChanged()
		AssertFalse(_StarSlotBrokerCriterion("SC027", Generation, State["source_generation"]),
			"a variant of the old generation no longer admits its key")
		Record() {
			Calls.Push("record:" . (State["initialized"] ? "open" : "closed"))
		}
		Start(Present) {
			Calls.Push("start:" . Present.Count)
			State["initialized"] := true
		}
		Ports := Map("retire", (H) => (Calls.Push("retire:" . H), true),
			"set_enabled", (H, On) => (Calls.Push("enable:" . H . "=" . (On ? 1 : 0)), true), "start", Start)
		AssertTrue(StarSlotRestartLive(Record, Map("meta_x", "copy"), Ports), "the cohort is acquired again")
		AssertEqual("retire:native-old,enable:own-x=1,record:closed,start:1",
			_MLA_Join(Calls), "the old cohort is retired and handed back before the new one is recorded and started")
		AssertEqual(0, State["native_handles"].Count, "no handle of the old cohort survives")
		AssertTrue(State["initialized"], "the broker admits again")
		Body := _StripFullLineComments(_DriverFuncBody("SetKeyboardShortcutAction"))
		Assert(Body != "", "SetKeyboardShortcutAction must exist for this scan to mean anything")
		Assert(InStr(Body, "KeyboardShortcutsFollowBroker(") > InStr(Body, "StarSlotConfigurationChanged()"),
			"every slot change acquires the broker's cohort again after advancing its generation")
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
	}
}
Test("menu live apply: the Win broker is acquired again after a slot change (menu-live-apply-2026-12-09)",
	_MLA_BrokerRestartsAfterSlotChange)

; A cohort that cannot be retired keeps its debt and asks for the reload.
_MLA_BrokerRestartRefusalKeepsDebt() {
	State := StarSlotState(), Saved := State.Clone()
	try {
		State["initialized"] := true
		State["native_handles"] := Map("SC027", "native-stuck")
		State["ordinary_claim"] := 0
		State["ordinary_handles"] := Map()
		State["ordinary_restore"] := Map()
		Ports := Map("retire", (*) => false, "set_enabled", (*) => true,
			"start", (*) => AssertTrue(false, "no start over retained debt"))
		AssertFalse(StarSlotRestartLive((*) => 0, Map(), Ports), "a stuck cohort reports the reload")
		AssertEqual("native-stuck", State["native_handles"]["SC027"], "custody of the stuck handle is kept")
		AssertFalse(State["initialized"], "the broker stays closed")
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
	}
}
Test("menu live apply: a broker that cannot retire its cohort keeps the debt (menu-live-apply-2026-12-09)",
	_MLA_BrokerRestartRefusalKeepsDebt)

_MLA_Join(Items) {
	Out := ""
	for Item in Items
		Out .= (Out == "" ? "" : ",") . Item
	return Out
}

; End to end: the slot's action is published with the durable write and the
; command returns without a reload.
_MLA_KeyboardSlotCommandIsLive() {
	global ConfigurationFile, KeyboardShortcutAssignments
	Slot := "primary_shift_v"
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	KeyboardShortcutAssignments := IsSet(OldAssignments) ? OldAssignments.Clone() : Map()
	Bindings := _KeyboardShortcutBindings()
	Saved := Bindings.Get(Slot, 0)
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		_KeyboardShortcutRecordBinding(Slot, "layout")
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(SetKeyboardShortcutAction(Slot, "tab_next", CountRebuild), "the slot takes its action")
		AssertEqual("tab_next", KeyboardShortcutAssignments[Slot], "the next press reads the new action")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a keyboard slot change never reloads")
		AssertEqual(1, Rebuilds, "the tray is rebuilt once")
		AssertEqual("tab_next", TOML_ParseFreshFile(Fixture.path)["shortcuts.keyboard"][Slot], "the change is durable")
	} finally {
		KeyboardShortcutAssignments := IsSet(OldAssignments) ? OldAssignments : unset
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		if (Saved is Map)
			Bindings[Slot] := Saved
		else if Bindings.Has(Slot)
			Bindings.Delete(Slot)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a keyboard slot command is live without a reload (menu-live-apply-2026-12-04)",
	_MLA_KeyboardSlotCommandIsLive)

; A tap key's static hotkey asks TapKeyShouldFire at each press: the new
; assignment is live as soon as it is published.
_MLA_TapKeyIsLive() {
	global ConfigurationFile, TapKeyAssignments
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldAssignments := TapKeyAssignments.Clone()
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(SetTapKeyAction("number_row_left", "tab_next", CountRebuild), "the tap key takes its action")
		AssertEqual("tab_next", TapKeyAssignments["number_row_left"], "the next tap reads the new action")
		AssertTrue(SetTapKeyAction("number_row_left", "none", CountRebuild), "the tap key is cleared")
		AssertFalse(TapKeyShouldFire("number_row_left"), "a cleared tap key gives its key back at once")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a tap key change never reloads")
		AssertEqual(2, Rebuilds, "each change rebuilds the tray once")
	} finally {
		TapKeyAssignments := OldAssignments
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a tap key's new action is live without a reload (menu-live-apply-2026-12-04)",
	_MLA_TapKeyIsLive)

; Click-to-live time of the converted commands on the real filesystem, written
; to stdout for the perf report: each one replaced a reload of ten seconds or
; more on the maintainer's machine. The ceiling is loose for slow CI.
_MLA_Median(Samples) {
	Sorted := []
	for Value in Samples
		Sorted.Push(Value)
	loop Sorted.Length - 1 {
		loop Sorted.Length - A_Index {
			if Sorted[A_Index] > Sorted[A_Index + 1] {
				Swap := Sorted[A_Index], Sorted[A_Index] := Sorted[A_Index + 1], Sorted[A_Index + 1] := Swap
			}
		}
	}
	return { median: Sorted[Sorted.Length // 2 + 1], max: Sorted[Sorted.Length] }
}

_MLA_Time(Name, Fn, Runs := 10) {
	DllCall("QueryPerformanceFrequency", "int64*", &Freq := 0)
	Samples := []
	loop Runs {
		DllCall("QueryPerformanceCounter", "int64*", &T0 := 0)
		Result := Fn.Call(A_Index)
		DllCall("QueryPerformanceCounter", "int64*", &T1 := 0)
		AssertTrue(Result, Name . " commits live")
		Samples.Push((T1 - T0) * 1000.0 / Freq)
	}
	Stats := _MLA_Median(Samples)
	FileAppend(Format("[perf] {1} click-to-live: n={2} median={3:.1f} ms max={4:.1f} ms`n",
		Name, Runs, Stats.median, Stats.max), "*")
	Assert(Stats.median < 1000, Name . " stays far below the reload it replaced")
}

_MLA_LiveTimings() {
	global ConfigurationFile, TapKeyAssignments, KeyboardShortcutAssignments
	global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys, GestureActionParameters
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	OldTaps := TapKeyAssignments.Clone()
	OldKeyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldPairs := [KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys]
	Bindings := _KeyboardShortcutBindings()
	Saved := Bindings.Get("primary_shift_v", 0)
	NoRebuild := () => 1
	ReloadsBefore := _MLA_ReloadCount()
	try {
		ConfigurationFile := Fixture.path
		KeyboardShortcutAssignments := IsSet(OldKeyboard) ? OldKeyboard.Clone() : Map()
		_KeyboardShortcutRecordBinding("primary_shift_v", "layout")
		_MLA_Time("keyboard slot", (I) => SetKeyboardShortcutAction("primary_shift_v", Mod(I, 2) ? "tab_next" : "none", NoRebuild))
		_MLA_Time("tap key", (I) => SetTapKeyAction("number_row_left", Mod(I, 2) ? "tab_next" : "none", NoRebuild))
		_MLA_Time("key combination hold", (I) => SetKeyCombinationHold("left_alt_then_caps_lock", Mod(I, 2) ? "ctrl" : "none",
			Fixture.path, NoRebuild))
		SavedLive := _KCT_SaveLiveState()
		try {
			GestureActionParameters := Map()
			_MLA_Time("key combinations scope", (I) => KeyCombinationsApplyScope(Mod(I, 2) ? "clear" : "recommended",
				Map("path", Fixture.path, "stamp", "timing-" . I, "rebuild", NoRebuild))["status"] == "committed")
		} finally _KCT_RestoreLiveState(SavedLive)
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "no timed command reloads")
	} finally {
		TapKeyAssignments := OldTaps
		KeyboardShortcutAssignments := IsSet(OldKeyboard) ? OldKeyboard : unset
		KeyCombinationTaps := OldPairs[1], KeyCombinationHolds := OldPairs[2], _KeyCombinationFirstKeys := OldPairs[3]
		if (Saved is Map)
			Bindings["primary_shift_v"] := Saved
		else if Bindings.Has("primary_shift_v")
			Bindings.Delete("primary_shift_v")
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the converted commands are live in well under a second (menu-live-apply-2026-12-04)",
	_MLA_LiveTimings)

; A tap-hold change is followed live: every tap-hold hotkey asks TapHold at each
; press and the writer published it, so only the tray is rebuilt. Before, every
; tap, hold, delay and disable command reloaded the driver.
_MLA_TapHoldFollowIsLive() {
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	ReloadsBefore := _MLA_ReloadCount()
	AssertEqual(1, _TH_FollowTapHoldMenu("tap_set", "space", CountRebuild), "the change is live")
	AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a tap-hold change never reloads")
	AssertEqual(1, Rebuilds, "the tray is rebuilt once")
	for Name in ["_TH_ApplyTap", "_TH_DisableAll", "_TH_AfterHoldPick", "_TH_CommitLoneTapMaxMs",
			"_TH_CommitOneShotTimeoutMs", "_TH_PromptGlobalDelay", "_TH_ResetKeyDelay", "_TH_PromptKeyDelay",
			"_TH_FollowTapHoldReset"] {
		Body := _StripFullLineComments(_DriverFuncBody(Name))
		Assert(Body != "", Name . " must exist for this scan to mean anything")
		AssertEqual(0, InStr(Body, "ReloadPreservingSuspend"), Name . " follows live and must not reload")
	}
}
Test("menu live apply: a tap-hold change is followed live (menu-live-apply-2026-12-09)",
	_MLA_TapHoldFollowIsLive)

; Resetting the tap-holds deletes tap_hold.toml; what the boot would read
; then is put in force at once.
_MLA_TapHoldResetPublishesDefaults() {
	global TapHold, _SharedDir
	Saved := TapHold
	Gate := MasterGateState()
	SavedDesired := Gate["tap_hold"]
	Path := A_Temp . "\ergopti_mla_reset_" . A_TickCount . ".toml"
	AssertFalse(FileExist(Path), "the reset target is absent, as after the delete")
	try {
		TapHold := Map("keys", Map("probe_key", Map("tap_action", "tab_next")))
		if Gate["initialized"]
			Gate["tap_hold"] := TapHold
		AssertEqual(1, _TH_FollowTapHoldReset(Path, (*) => 1), "the reset is followed live")
		Defaults := LoadTapHoldToml(Path, _SharedDir . "\tap_hold\data\defaults.toml")
		Desired := Gate["initialized"] ? Gate["tap_hold"] : TapHold
		AssertFalse(Desired["keys"].Has("probe_key"), "the deleted file's keys are no longer in force")
		AssertEqual(Defaults["keys"].Count, Desired["keys"].Count, "what the boot reads is in force")
	} finally {
		TapHold := Saved
		Gate["tap_hold"] := SavedDesired
	}
}
Test("menu live apply: a tap-hold reset puts the defaults in force live (menu-live-apply-2026-12-09)",
	_MLA_TapHoldResetPublishesDefaults)

; A hold that brought the recommended navigation layer along created the
; layers.toml the boot found absent: the layer is registered now.
_MLA_TapHoldHoldRegistersNewLayer() {
	global _NavLayerRegistrationAttempted, _ConfigDir, _SharedDir
	SavedAttempted := _NavLayerRegistrationAttempted, SavedDir := _ConfigDir
	Dir := A_Temp . "\ergopti_mla_layers_" . A_TickCount
	DirCreate(Dir)
	Seen := []
	try {
		_ConfigDir := Dir
		_NavLayerRegistrationAttempted := false
		Init(Shared, Folder) {
			Seen.Push(Folder)
			return 3
		}
		AssertEqual(0, _TH_FollowNavLayer(Init), "no layers.toml, nothing to register")
		LayersPath := KeymapLayers_UserFilePathFromVocabulary(_SharedDir, Dir)
		SplitPath(LayersPath, , &LayersDir)
		DirCreate(LayersDir)
		FileAppend("", LayersPath, "UTF-8-RAW")
		AssertEqual(3, _TH_FollowNavLayer(Init), "the new layers.toml is registered live")
		AssertEqual(Dir, Seen.Length ? Seen[1] : "", "from the configuration folder")
		_NavLayerRegistrationAttempted := true
		AssertEqual(0, _TH_FollowNavLayer(Init), "a layer registered at start keeps its table")
	} finally {
		_NavLayerRegistrationAttempted := SavedAttempted
		_ConfigDir := SavedDir
		DirDelete(Dir, true)
	}
}
Test("menu live apply: a hold's new navigation layer is registered live (menu-live-apply-2026-12-09)",
	_MLA_TapHoldHoldRegistersNewLayer)

; The Gestures switch is read at each gesture: it is applied live and only the
; raw touchpad reader follows it. Before, it reloaded the driver.
_MLA_GesturesSwitchIsLive() {
	global ConfigurationFile, Features
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Saved := Features["gestures"]["enabled"]
	Seen := []
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		Features["gestures"]["enabled"] := false
		Logged := []
		LoggerSetTestSink((Line) => Logged.Push(Line))
		AssertTrue(ToggleGesturesEnabled((On) => Seen.Push(On), CountRebuild), "the switch is committed")
		AssertTrue(Features["gestures"]["enabled"], "the next gesture reads it on")
		AssertTrue(ToggleGesturesEnabled((On) => Seen.Push(On), CountRebuild), "and back off")
		AssertFalse(Features["gestures"]["enabled"], "the next gesture reads it off")
		LoggerClearTestSink()
		Joined := ""
		for Line in Logged
			Joined .= Line . "`n"
		Notice := "Feature toggled from the menu: '" . t("menu.gestures.notify_title") . "' " . Chr(0x2192)
		AssertContains(Joined, Notice . " enabled.", "switching on is announced")
		AssertContains(Joined, Notice . " disabled.", "switching off is announced")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the Gestures switch never reloads")
		AssertEqual("1,0", _MLA_Join(Seen), "the raw touchpad reader follows the switch")
		AssertEqual(2, Rebuilds, "the tray is rebuilt for each switch")
	} finally {
		LoggerClearTestSink()
		Features["gestures"]["enabled"] := Saved
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the Gestures switch is live (menu-live-apply-2026-12-09)", _MLA_GesturesSwitchIsLive)

; The TapHolds category, MagicKey and Personal flip live.
_MLA_CategorySwitchesAreLive() {
	for Category in ["Rolls", "SFBsReduction", "MagicKey", "Personal"]
		AssertTrue(_IsLiveHotstringCategory(Category), Category . " flips live")
	Applied := 0
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Writer(*) => 1
	ReloadsBefore := _MLA_ReloadCount()
	Body := _StripFullLineComments(_DriverFuncBody("ToggleCategoryAllFeatures"))
	Assert(Body != "", "ToggleCategoryAllFeatures must exist for this scan to mean anything")
	TapHolds := InStr(Body, 'Category == "TapHolds"')
	Assert(TapHolds > 0 && InStr(Body, "_TH_FollowTapHoldMenu(", , TapHolds) > TapHolds
		&& InStr(Body, "_TH_FollowTapHoldMenu(", , TapHolds) < InStr(Body, "ReloadPreservingSuspend()"),
		"the TapHolds category follows live before the reload fallback")
}
Test("menu live apply: category switches follow live where their content allows (menu-live-apply-2026-12-09)",
	_MLA_CategorySwitchesAreLive)

; The metrics privacy filters and excluded applications are read at each
; keystroke, so their rows apply live; before, each click reloaded the driver.
_MLA_MetricsFiltersAreLive() {
	global ConfigurationFile, _SaveFullConfigReady
	Fixture := _ScopeOwnerFixture('[metrics]`nprivate_filter_enabled = true`n')
	OldConfig := ConfigurationFile
	HadReady := IsSet(_SaveFullConfigReady)
	SavedReady := HadReady ? _SaveFullConfigReady : false
	SavedPrivate := MetricsFilters.private_browsing
	SavedApps := MetricsFilters.disabled_apps
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		_SaveFullConfigReady := true
		MetricsFilters.private_browsing := true
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(_MetricsToggleFilterLive("private_browsing", 0, 0, CountRebuild), "the filter is committed")
		AssertFalse(MetricsFilters.private_browsing, "the next keystroke reads the filter off")
		AssertTrue(_MetricsSaveAppPickerLive(["notepad.exe"], 0, 0, CountRebuild), "the exclusions are committed")
		AssertTrue(MetricsFilters.disabled_apps.Has("notepad.exe"), "the next keystroke reads the exclusion")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a metrics filter row never reloads")
		AssertEqual(2, Rebuilds, "the tray follows each row once")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertFalse(Parsed["metrics"]["private_filter_enabled"], "the filter is durable")
	} finally {
		MetricsFilters.private_browsing := SavedPrivate
		MetricsFilters.disabled_apps := SavedApps
		ConfigurationFile := OldConfig
		_SaveFullConfigReady := HadReady ? SavedReady : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the metrics filters and excluded applications are live (menu-live-apply-2026-12-09)",
	_MLA_MetricsFiltersAreLive)

; The encryption row switches the cipher with its commit and asks for the
; stored rows' conversion in the background, without a reload.
_MLA_MetricsEncryptionIsLive() {
	global ConfigurationFile, _SaveFullConfigReady
	Fixture := _ScopeOwnerFixture('[metrics]`nencrypt = true`n')
	OldConfig := ConfigurationFile
	HadReady := IsSet(_SaveFullConfigReady)
	SavedReady := HadReady ? _SaveFullConfigReady : false
	SavedEncrypt := MetricsFilters.encrypt
	Syncs := 0, Rebuilds := 0
	CountSync() {
		Syncs += 1
	}
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		_SaveFullConfigReady := true
		MetricsFilters.encrypt := true
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(_MetricsToggleEncryptionLive(0, 0, CountRebuild, (*) => 1, (*) => 1, CountSync),
			"switching encryption off is committed")
		AssertFalse(MetricsFilters.encrypt, "the new rows are written in clear")
		AssertEqual(1, Syncs, "the stored rows' conversion is requested once")
		AssertEqual(1, Rebuilds, "the tray follows")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the encryption row never reloads")
	} finally {
		MetricsFilters.encrypt := SavedEncrypt
		ConfigurationFile := OldConfig
		_SaveFullConfigReady := HadReady ? SavedReady : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the at-rest encryption row is live (menu-live-apply-2026-12-09)",
	_MLA_MetricsEncryptionIsLive)

; A letter picker applies live: the write publishes the letter the chords read
; at each press, the key's RemappedList entry follows and the tray is rebuilt.
; Before, each pick reloaded the driver.
_MLA_LetterPickerIsLive() {
	global ConfigurationFile, Features
	Fixture := _ScopeOwnerFixture()
	OldConfig := ConfigurationFile
	; The whole manifest tree, as the driver boots it: the suite's own may lack it.
	SavedFeatures := Features
	Features := ManifestBuildFeaturesMap()
	; The emulation's own table, which RemappedList publishes while it is on
	; and its owner keeps while it is off (LayoutEmulationRemapped).
	Remapped := LayoutEmulationRemapped()
	SavedRemapped := Remapped.Clone()
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		Features["shortcuts"]["a_grave"] := Map("letter", "")
		ErgoptiShortcutKeyRecord("a_grave", "SC0FE", "v", "v")
		Remapped["v"] := "SC0FE"
		if Remapped.Has("q")
			Remapped.Delete("q")
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(SetFeatureLetter("shortcuts.a_grave", "q", CountRebuild), "the pick is committed")
		AssertEqual("q", ErgoptiShortcutLetter("a_grave", "v"), "the next chord sends the new letter")
		AssertEqual("SC0FE", Remapped.Get("q", ""), "the key's letter entry follows")
		AssertTrue(InStr(FSReadUtf8Exact(Fixture.path), 'letter = "q"') > 0, "the letter is durable")
		AssertFalse(Remapped.Has("v"), "the old letter no longer names the key")
		AssertTrue(SetFeatureLetterDefault("shortcuts.a_grave", CountRebuild), "the reset is committed")
		AssertEqual("v", ErgoptiShortcutLetter("a_grave", "v"), "unset: the chord sends the layout's letter")
		AssertEqual("SC0FE", Remapped.Get("v", ""), "the layout's letter names the key again")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a letter pick never reloads")
		AssertEqual(2, Rebuilds, "the tray follows each pick")
		AssertEqual(0, InStr(FSReadUtf8Exact(Fixture.path), 'letter = "q"'), "the reset is durable")
	} finally {
		Features := SavedFeatures
		Remapped.Clear()
		for Letter, Scan in SavedRemapped
			Remapped[Letter] := Scan
		ConfigurationFile := OldConfig
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a letter picker is live (menu-live-apply-2026-12-09)", _MLA_LetterPickerIsLive)

; The Gestures restore and clear apply live: the next gesture reads the
; assignments the scope leaves. Before, both reloaded the driver.
_MLA_GestureScopeIsLive() {
	global GestureAssignments, GestureActionParameters, Features, ConfigurationFile
	Fixture := _ScopeOwnerFixture('[gestures]`nenabled = true`ntap_4 = "open_url"`n')
	OldConfig := ConfigurationFile
	SavedAssignments := GestureAssignments.Clone()
	SavedParameters := GestureActionParameters
	; The whole manifest tree, as the driver boots it: the suite's own may lack it.
	SavedFeatures := Features
	Features := ManifestBuildFeaturesMap()
	Rebuilds := 0, Followed := []
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		ConfigurationFile := Fixture.path
		Notices := ""
		Fixture.options["notify"] := (Message, *) => (Notices .= " | " . String(Message), 0)
		Fixture.options["rebuild"] := CountRebuild
		Fixture.options["touchpad"] := (On) => Followed.Push(On)
		Fixture.options["backup"] := FSWriteCreateDurable
		Features["gestures"]["enabled"] := true
		GestureAssignments["tap_4"] := "open_url"
		; Every row either scope writes names a setting memory holds: a row
		; naming none would refuse the scope before it is written.
		for Mode in ["recommended", "clear"] {
			Rows := ManifestScopePlan("gestures", Mode).operations
			for Row in GestureScopeResetOperations("gestures", Mode)
				Rows.Push(Row)
			AssertTrue(HasMethod(_GES_ScopeState(0, 0, Rows), "Call"), Mode . ": the scope's state is readable")
		}
		ReloadsBefore := _MLA_ReloadCount()
		Fixture.options["stamp"] := "gesture-restore"
		Receipt := _GES_ApplyScope("recommended", Fixture.options)
		AssertEqual("committed", Receipt["status"], "the restore is committed" . Notices)
		AssertEqual("alt_tab_monitor", GestureAssignments["tap_4"], "the next gesture runs the recommended action")
		Fixture.options["stamp"] := "gesture-clear"
		Receipt := _GES_ApplyScope("clear", Fixture.options)
		AssertEqual("committed", Receipt["status"], "the clear is committed" . Notices)
		AssertEqual(ManifestDefaultFor("gestures.tap_4"), GestureAssignments["tap_4"], "the clear empties the assignment")
		AssertTrue(Features["gestures"]["enabled"], "the clear keeps the switch")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the Gestures scope never reloads")
		AssertEqual(2, Rebuilds, "the tray follows each scope")
		AssertTrue(Fixture.touchpad.Length >= 1, "the clear still restores the touchpad")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertFalse(Parsed["gestures"].Has("tap_4"), "the clear is durable")
	} finally {
		GestureAssignments := SavedAssignments
		GestureActionParameters := SavedParameters
		Features := SavedFeatures
		ConfigurationFile := OldConfig
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the Gestures restore and clear are live (menu-live-apply-2026-12-09)", _MLA_GestureScopeIsLive)

; Sets a desired section on or off, whatever its node's shape, and returns the
; undo; "" when the path resolves nowhere.
_MLA_SetSection(Path, On) {
	global Features
	Loc := FeatureDesiredLocateV2(Features, Path)
	if !(Loc is Map)
		return ""
	Node := Loc["v2_node"], Key := Loc["key"]
	if (Node[Key] is Map) {
		Saved := Node[Key].Get("enabled", false)
		Node[Key]["enabled"] := On
		return () => (Node[Key]["enabled"] := Saved)
	}
	Saved := Node[Key]
	Node[Key] := On
	return () => (Node[Key] := Saved)
}

; Every hotstring gate flips live even while the Ê dead key, the « … » rule and
; the programmable hotstrings are on: the rebuild re-registers the first two and
; UserHotstringsInit follows the gate for the third. Until 2026-12-12 the
; Hotstrings master and the categories holding them reloaded in that state.
_MLA_HotstringGatesAreLiveWithEverySectionOn() {
	global Features
	Undo := []
	SavedFeatures := Features
	Features := ManifestBuildFeaturesMap()
	try {
		for Path in ["hotstrings.distances_reduction.dead_key_e_circumflex",
				"hotstrings.french_autocorrection.multiple_punctuation_marks",
				ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE] {
			Restore := _MLA_SetSection(Path, true)
			if (Restore != "")
				Undo.Push(Restore)
		}
		AssertEqual(3, Undo.Length, "the formerly reload-only sections resolve")
		for Category in ["Hotstrings", "DistancesReduction", "FrenchAutocorrection", "DynamicHotstrings", "Personal"]
			AssertTrue(_IsLiveHotstringCategory(Category), Category . " flips live")
		for Category in ["Layout", "Shortcuts", "TapHolds", "KeyCombinations"]
			AssertFalse(_IsLiveHotstringCategory(Category), Category . " is no hotstring gate")
		AssertTrue(_HS_SelectionAppliesLive(["hotstrings.distances_reduction.dead_key_e_circumflex",
			"hotstrings.french_autocorrection.multiple_punctuation_marks"], ["DistancesReduction"]),
			"a selection with the dead key and the « … » rule rebuilds in-process")
	} finally {
		loop Undo.Length
			Undo[Undo.Length - A_Index + 1].Call()
		Features := SavedFeatures
	}
}
Test("menu live apply: every hotstring gate is live with every section on (tray-live-rest-2026-12-12)",
	_MLA_HotstringGatesAreLiveWithEverySectionOn)

; A switch every reader asks at the press (the AltGr layer, an emulated row,
; the selection wrap) applies live; the Ergopti emulation is not read at the
; press, its owner flips its hotkeys (_MLA_EmulationSwitchIsLive). Before,
; every one of them reloaded.
_MLA_PressReadSwitchesAreLive() {
	global ConfigurationFile, Features
	Fixture := _ScopeOwnerFixture()
	OldConfig := ConfigurationFile
	SavedFeatures := Features
	Features := ManifestBuildFeaturesMap()
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	try {
		for Path in ["layout.ergopti_alt_gr", "layout.emulate_number_row", "layout.emulate_top_row",
				"layout.emulate_home_row", "layout.emulate_bottom_row", "shortcuts.wrap_text_if_selected"]
			AssertTrue(FeatureSwitchIsReadAtPress(Path), Path . " is read at the press")
		AssertFalse(FeatureSwitchIsReadAtPress("layout.ergopti_base"), "the emulation's owner flips its hotkeys")
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		Was := ReadFeatureStateV2("layout.emulate_top_row").Get("enabled", false)
		AssertTrue(ToggleFeatureV2("layout.emulate_top_row", "top row", CountRebuild), "the switch is committed")
		AssertEqual(!Was, ReadFeatureStateV2("layout.emulate_top_row").Get("enabled", false), "the next press reads it")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "a press-read switch never reloads")
		AssertEqual(1, Rebuilds, "the tray follows")
	} finally {
		Features := SavedFeatures
		ConfigurationFile := OldConfig
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: a switch read at the press is live (menu-live-apply-2026-12-09)", _MLA_PressReadSwitchesAreLive)

; The Ergopti emulation switch and the Layout category hand the flip to the
; emulation's owner (LayoutEmulationFollow) and rebuild only the tray; a flip
; the owner refuses reloads. Before, both always reloaded (tray-live-emulation-2026-12-12).
_MLA_EmulationSwitchIsLive() {
	global ConfigurationFile, Features, CategoryEnabled
	Fixture := _ScopeOwnerFixture()
	OldConfig := ConfigurationFile
	SavedFeatures := Features
	SavedCategories := CategoryEnabled.Clone()
	Features := ManifestBuildFeaturesMap()
	Rebuilds := 0
	Follows := 0
	Accepts := true
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Follow() {
		Follows += 1
		return Accepts
	}
	try {
		ConfigurationFile := Fixture.path
		ReloadsBefore := _MLA_ReloadCount()
		AssertTrue(ToggleFeatureV2(ConfigKey.LAYOUT_ERGOPTI_BASE, "emulation", CountRebuild, Follow), "the switch is committed")
		AssertEqual(1, Follows, "the emulation's owner follows the switch")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the emulation switch no longer reloads")
		AssertEqual(1, Rebuilds, "the tray follows")
		AssertTrue(ToggleCategoryAllFeatures("Layout", !IsCategoryGated("Layout"), 0, 0, 0, CountRebuild, Follow),
			"the Layout category is committed")
		AssertEqual(2, Follows, "the emulation's owner follows the Layout category")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the Layout category no longer reloads")
		AssertEqual(2, Rebuilds, "the tray follows")
		Accepts := false
		ToggleFeatureV2(ConfigKey.LAYOUT_ERGOPTI_BASE, "emulation", CountRebuild, Follow)
		AssertEqual(ReloadsBefore + 1, _MLA_ReloadCount(), "a flip the owner refuses reloads")
		AssertEqual(2, Rebuilds, "and does not pretend the tray followed")
	} finally {
		Features := SavedFeatures
		CategoryEnabled := SavedCategories
		ConfigurationFile := OldConfig
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("menu live apply: the Ergopti emulation switch and the Layout category are live (tray-live-emulation-2026-12-12)",
	_MLA_EmulationSwitchIsLive)
