; tests/unit/gestures/engine/test_gesture_menu_rows.ahk

; ==============================================================================
; MODULE: Gesture Menu Rows and Scope
; DESCRIPTION:
; What each slot row of the Windows Gestures menu shows (the bound action, the
; graying while gestures are off), what a click on a mode or step row changes,
; and what the recommended and clear scopes leave behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The Slot Rows =======
; ================================
; ================================

; The built submenu is the one watched, and every slot has its row in it.
_GMNR_BuiltMenu() {
	State := GestureSystemState()
	Watched := State["menu"]
	Built := BuildGesturesMenu()
	try {
		AssertEqual(Built.Handle, State["menu"], "the built submenu is re-checked when it opens")
		Labels := ""
		loop TrayMenuItemCount(Built) {
			if !TrayMenuIsSeparatorAt(Built, A_Index - 1)
				Labels .= _CTC_LabelAt(Built, A_Index - 1) . "`n"
		}
		for Slot in GESTURE_SLOTS
			AssertContains(Labels, LabelValue(t("gesture.slots." . Slot), ""), Slot . " has its row")
	} finally {
		State["menu"] := Watched
		Built.Delete()
		MenuDispatcher_PruneMenu(Built)
	}
}
Test("gestures menu: the built submenu holds every slot and is the one watched", _GMNR_BuiltMenu)

; Runs Body with the given feature tree and assignments.
_GMNR_With(Tree, Assignments, Body) {
	global Features, GestureAssignments
	SavedFeatures := Features, SavedAssignments := GestureAssignments
	Features := Tree, GestureAssignments := Assignments
	try Body.Call()
	finally {
		Features := SavedFeatures, GestureAssignments := SavedAssignments
	}
}

; A tree with no Gestures section, or none with a switch, grays the row.
_GMNR_OffTrees() {
	for Tree in [Map(), Map("gestures", Map()), Map("gestures", Map("enabled", false))]
		_GMNR_With(Tree, Map(), () => AssertTrue(_GES_SlotRow("tap_3")["disabled"]))
}
Test("gestures menu: a slot row is grayed while gestures are not switched on", _GMNR_OffTrees)

_GMNR_Labels() {
	Read := Map()
	Keep(Name, Assignments) {
		_GMNR_With(Map("gestures", Map("enabled", true)), Assignments,
			() => Read[Name] := _GES_SlotRow("tap_3")["label"])
	}
	Keep("unassigned", Map())
	Keep("none", Map("tap_3", "none"))
	Keep("unknown", Map("tap_3", "no_such_action"))
	Keep("copy", Map("tap_3", "copy"))
	Slot := t("gesture.slots.tap_3")
	AssertEqual(Read["none"], Read["unassigned"], "an unassigned slot reads as the none action")
	AssertEqual(LabelValue(Slot, t("dialog.action_picker.disabled")), Read["unknown"],
		"an action this build lacks reads as disabled")
	AssertEqual(LabelValue(Slot, GestureActionDisplayLabel("copy", GestureBindingId("gesture", "tap_3"))),
		Read["copy"], "the row shows its action")
}
Test("gestures menu: each slot row shows its action", _GMNR_Labels)

_GMNR_ModeRows() {
	_GSSM_With(() => (
		AssertTrue(_GES_SlotRow("swipe_3_left").Has("items"), "a swipe slot with a mode opens its submenu"),
		AssertFalse(_GES_SlotRow("tap_3").Has("items"), "a tap has none"),
		AssertTrue(_GES_SlotRow("tap_3").Has("action"), "and opens its picker directly")))
}
Test("gestures menu: only a slot with a mode opens a submenu", _GMNR_ModeRows)

_GMNR_SlotWithoutCount() {
	global GESTURE_SLOTS
	Saved := GESTURE_SLOTS
	GESTURE_SLOTS := ["tap"]
	Message := ""
	try _GES_SlotRows((Name) => "")
	catch ValueError as Err
		Message := Err.Message
	finally GESTURE_SLOTS := Saved
	AssertContains(Message, "without a finger count: tap")
}
Test("gestures menu: a slot without a finger count is refused by name", _GMNR_SlotWithoutCount)





; =======================================
; =======================================
; ======= 2/ The Swipe Submenu ==========
; =======================================
; =======================================

_GMNR_SingleSlot() {
	Items := _GES_SwipeSlotItems("swipe_3_up", (*) => 0, true)
	Modes := Items[3]["items"]
	AssertEqual(1, Modes[1]["checked"], "x1 is checked")
	AssertEqual(0, Modes[2]["checked"], "incremental is not")
}
_GMNR_DefaultStep() {
	Default := ManifestDefaultFor("gestures.sensitivities.swipe_3_left")
	Wanted := Format("{:.1f}", Default) . " " . t("menu.gestures.default_sensitivity")
	Found := false
	for Row in _GES_SwipeSlotItems("swipe_3_left", (*) => 0, true)[4]["items"] {
		if Row.Get("label", "") == Wanted
			Found := true
		if Row.Get("checked", 0)
			AssertEqual(1, Row["checked"], "a checked step carries the menu's own tick")
	}
	AssertTrue(Found, "the default step reads " . Wanted)
}
Test("gestures menu: the default step is named after its value", () => _GSSM_With(_GMNR_DefaultStep))

Test("gestures menu: an x1 slot checks its own mode", () => _GSSM_With(_GMNR_SingleSlot))

; A slot with no configured step says so and checks none.
_GMNR_NoStep() {
	global Features
	Features["gestures"]["sensitivities"] := Map()
	Items := _GES_SwipeSlotItems("swipe_3_left", (*) => 0, true)
	AssertContains(Items[4]["label"], "-", "no step is named")
	for Row in Items[4]["items"]
		AssertFalse(Row.Get("checked", 0), "nothing is checked: " . Row.Get("label", ""))
	Features["gestures"]["sensitivities"] := Map("swipe_3_left", 5.0)
	AssertContains(_GES_SwipeSlotItems("swipe_3_left", (*) => 0, true)[4]["label"], "5.0")
}
Test("gestures menu: a slot without a step checks none", () => _GSSM_With(_GMNR_NoStep))

_GMNR_Clicks() {
	global Features
	Gesture := Features["gestures"]
	Items() => _GES_SwipeSlotItems("swipe_3_up", (*) => 0, true)
	_GMNU_RebuildRequests(() => Items()[3]["items"][2]["action"].Call())
	AssertEqual("incremental", Gesture["modes"]["swipe_3_up"], "the incremental row sets the mode")
	_GMNU_RebuildRequests(() => Items()[3]["items"][1]["action"].Call())
	AssertEqual("x1", Gesture["modes"]["swipe_3_up"], "the x1 row sets it back")
	Rows := Items()[4]["items"]
	Wanted := GESTURE_SENSITIVITY_OPTIONS[2]
	_GMNU_RebuildRequests(() => Rows[Rows.Length - GESTURE_SENSITIVITY_OPTIONS.Length + 2]["action"].Call())
	AssertEqual(Wanted, Gesture["sensitivities"]["swipe_3_up"], "a step row sets its own step")
}
Test("gestures menu: clicking a mode or step row applies it",
	() => _GSSM_WithPrivateConfig(_GMNR_Clicks))

; A template the renderer refuses publishes no partial submenu.
_GMNR_RefusedTemplate() {
	Root := _MR_GetManifestRoot()
	for Section in ["gesture_slot_mode_commands", "gesture_sensitivity_head"] {
		Saved := Root[Section], Name := Section
		Root.Delete(Section)
		try _GSSM_With(() => AssertEqual(false, _GES_SwipeSlotItems("swipe_3_up", (*) => 0, true), Name))
		finally Root[Section] := Saved
	}
}
Test("gestures menu: a refused template gives no swipe submenu", _GMNR_RefusedTemplate)





; ==========================
; ==========================
; ======= 3/ Scopes ========
; ==========================
; ==========================

_GMNR_SupplementRefused() {
	for Options in [Map("supplement", (*) => []), Array()] {
		Message := ""
		try _GES_ApplyScope("recommended", Options)
		catch ValueError as Err
			Message := Err.Message
		AssertContains(Message, "requires its own persistence supplement")
	}
}
Test("gestures scope: a foreign persistence supplement is refused", _GMNR_SupplementRefused)

_GMNR_Row(Section, Key, Value) => { Section: Section, Key: Key, Value: Value }

; Swaps one set of rows in from the given switch state; returns the reader's moves.
_GMNR_Swap(WasOn, Rows) {
	global Features, GestureAssignments, GestureActionParameters
	SavedParameters := GestureActionParameters
	Followed := []
	_GMNR_With(Map("gestures", Map("enabled", WasOn)), Map("tap_4", "none"), () =>
		AssertTrue(_GES_ScopeState((On) => Followed.Push(On), 0, Rows).Call(), "the swap succeeds"))
	GestureActionParameters := SavedParameters
	return Followed
}

_GMNR_ReaderFollowsTheSwitch() {
	Moves := _GMNR_Swap(false, [_GMNR_Row("gestures", "enabled", true)])
	AssertEqual(1, Moves.Length, "switching on moves the reader once")
	AssertTrue(Moves[1])
	Moves := _GMNR_Swap(true, [_GMNR_Row("gestures", "enabled", false)])
	AssertEqual(1, Moves.Length)
	AssertFalse(Moves[1])
	AssertEqual(0, _GMNR_Swap(true, [_GMNR_Row("gestures", "enabled", true)]).Length,
		"an unchanged switch leaves the reader alone")
}
Test("gestures scope: the touchpad reader follows a changed switch only", _GMNR_ReaderFollowsTheSwitch)

_GMNR_Claims() {
	AssertEqual(0, _GMNR_Swap(false, [_GMNR_Row("gestures", "auto_configure_on_next_start", true)]).Length,
		"the boot marker names no live setting")
	AssertThrows(() => _GES_ScopeState(0, 0, [_GMNR_Row("llm", "tap_4", "copy")]),
		"a row of another section is never taken for a slot")
}

; A slot row is applied to the assignments alone: it needs no feature setting.
_GMNR_SlotRowAssigns() {
	global GestureAssignments, GestureActionParameters
	SavedParameters := GestureActionParameters
	_GMNR_With(Map("gestures", Map("enabled", true)), Map("tap_4", "none"), () => (
		_GES_ScopeState(0, 0, [_GMNR_Row("gestures", "tap_4", "copy")]).Call(),
		AssertEqual("copy", GestureAssignments["tap_4"], "the next gesture runs the row")))
	GestureActionParameters := SavedParameters
}
Test("gestures scope: a slot row changes the assignment", _GMNR_SlotRowAssigns)

; The bound action's own parameter is read from this slot's binding.
_GMNR_ParameterInLabel() {
	global GestureActionParameters
	Saved := GestureActionParameters
	GestureActionParameters := Map("gesture__tap_3__open_url", "https://example.com/bound")
	try _GMNR_With(Map("gestures", Map("enabled", true)), Map("tap_3", "open_url"), () =>
		AssertContains(_GES_SlotRow("tap_3")["label"], "https://example.com/bound"))
	finally GestureActionParameters := Saved
}
Test("gestures menu: a slot row names what its action opens", _GMNR_ParameterInLabel)
Test("gestures scope: only its own slot rows are assignments", _GMNR_Claims)

; A refused write rebuilds nothing; a refused rebuild is logged under Gestures.
_GMNR_Receipts() {
	global ConfigurationFile, Features, GestureAssignments, GestureActionParameters
	Fixture := _ScopeOwnerFixture('[gestures]`nenabled = true`n')
	SavedConfig := ConfigurationFile, SavedFeatures := Features
	SavedAssignments := GestureAssignments.Clone(), SavedParameters := GestureActionParameters
	Rebuilds := []
	Followed := []
	Fixture.options["touchpad"] := (On) => Followed.Push(On)
	Fixture.options["rebuild"] := () => (Rebuilds.Push(1), 0)
	try {
		ConfigurationFile := Fixture.path, Features := ManifestBuildFeaturesMap()
		Fixture.options["backup"] := (*) => false
		Receipt := Map()
		_GMNU_Logged(() => Receipt["refused"] := _GES_ApplyScope("recommended", Fixture.options))
		AssertEqual("refused", Receipt["refused"]["status"])
		AssertEqual(0, Rebuilds.Length, "a refused scope rebuilds nothing")
		Features["gestures"]["enabled"] := !ManifestRecommendedFor("gestures.enabled")
		Fixture.options["backup"] := FSWriteCreateDurable
		Fixture.options["stamp"] := "second"
		Log := _GMNU_Logged(() => Receipt["done"] := _GES_ApplyScope("recommended", Fixture.options))
		AssertEqual("committed", Receipt["done"]["status"])
		AssertEqual(1, Rebuilds.Length)
		AssertEqual(1, Followed.Length, "the reader given with the scope follows the flipped switch")
		AssertContains(Log, "Gestures scope 'recommended' applied live")
		AssertContains(Log, "[Gestures] The setting changed live, but the tray rebuild was refused")
	} finally {
		ConfigurationFile := SavedConfig, Features := SavedFeatures
		GestureAssignments := SavedAssignments, GestureActionParameters := SavedParameters
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("gestures scope: only a committed scope is followed by the menu", _GMNR_Receipts)

; Each row's click, up to the owner it reaches.
_GMNR_RowEffects() {
	Asked := []
	Record(Name) => {call: (This, Args*) => Asked.Push(Name . (Args.Length && !IsObject(Args[1]) ? " " . Args[1] : ""))}
	Owners := [ToggleGesturesEnabled, GestureAutoConfigureAction, GestureShowManualTutorialDialog, GestureSlotOpenPicker]
	try {
		for Owner in Owners
			Owner.DefineProp("Call", Record(Owner.Name))
		Commands := _GES_MenuCommands(Map())
		for Command in [MenuCommand.GESTURES_TOGGLE, MenuCommand.AUTO_CONFIGURE, MenuCommand.MANUAL_TUTORIAL]
			Commands[Command].Call()
		_GMNR_With(Map("gestures", Map("enabled", true)), Map(), () => _GES_SlotRow("tap_3")["action"].Call("tap_3", 1, 0))
	} finally {
		for Owner in Owners
			Owner.DeleteProp("Call")
	}
	Told := ""
	for Name in Asked
		Told .= (A_Index > 1 ? "|" : "") . Name
	AssertEqual("ToggleGesturesEnabled|GestureAutoConfigureAction|GestureShowManualTutorialDialog|GestureSlotOpenPicker tap_3", Told)
}
Test("gestures menu: the switch, the two setup rows and a gesture each do what they name", _GMNR_RowEffects)
