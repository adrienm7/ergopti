; tests/unit/keyboard/engine/tap_hold/test_hand_sections.ahk

; ==============================================================================
; MODULE: Tap-Hold Keys Listed By Hand
; DESCRIPTION:
; The Tap-Hold submenu lists its keys under « Main gauche (tap / hold) » and
; « Main droite (tap / hold) », with a separator between the two hands. Which
; key goes under which hand is the shared key catalogue's ([tap_hold.catalog]
; in _shared/tap_hold/data/defaults.toml), read by TapHoldKeyDefs().
;
; ROOT CAUSE ENCODED: _TH_KeyDefs was a hardcoded array claiming to mirror a
; menu-manifest `tap_hold_keys_catalog` that never existed, and this menu had
; one undivided key list with no hand at all. The real manifest is rendered
; here with rows named by key id, so the headers, the separator and the order
; are the ones the tray draws.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Native menu readers =======
; ======================================
; ======================================

; The text of the row at a zero-based position.
_THHS_LabelAt(TargetMenu, Position) {
	static MF_BYPOSITION := 0x400
	Length := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", MF_BYPOSITION, "int")
	Assert(Length >= 0, "GetMenuStringW must read row " . Position)
	Buffer_ := Buffer((Length + 1) * 2, 0)
	DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", Buffer_, "int", Length + 1, "uint", MF_BYPOSITION, "int")
	return StrGet(Buffer_, "UTF-16")
}

; Zero-based position of the first row labelled exactly Label, or -1.
_THHS_PositionOf(TargetMenu, Label) {
	loop TrayMenuItemCount(TargetMenu) {
		if !TrayMenuIsSeparatorAt(TargetMenu, A_Index - 1)
				&& _THHS_LabelAt(TargetMenu, A_Index - 1) == Label
			return A_Index - 1
	}
	return -1
}

; Renders the real tap_holds_menu declaration with one inert row per key,
; labelled by the key's id, under the provider of its hand.
_THHS_Render() {
	Inert := (*) => ""
	Providers := Map(
		"tap_hold_keys_left", (*) => _THHS_KeyIdRows("left", Inert),
		"tap_hold_keys_right", (*) => _THHS_KeyIdRows("right", Inert))
	Commands := Map("tapholds_toggle", Inert, "scope_restore", Inert,
		"scope_clear", Inert, "edit_nav_layer", Inert)
	; Tap-holds on: an off category suffixes and greys every key row (category-off rule).
	return MenuRenderer_Build("tap_holds_menu", "TapHolds", "", "", Providers, Commands,
		Map("tapholds_enabled", () => true))
}

; One row per key of a hand, labelled by its id.
_THHS_KeyIdRows(Hand, Action) {
	Out := []
	for _, KeyDef in TapHoldKeyDefsOfHand(Hand)
		Out.Push(Map("label", KeyDef["id"], "action", Action))
	return Out
}





; ===========================================
; ===========================================
; ======= 2/ The catalogue's hands ==========
; ===========================================
; ===========================================

_THHS_CatalogueSplitsTheHands() {
	LeftKeys := TapHoldKeyDefsOfHand("left")
	RightKeys := TapHoldKeyDefsOfHand("right")
	AssertEqual(16, TapHoldKeyDefs().Length, "the Windows column of [tap_hold.catalog]")
	AssertEqual(TapHoldKeyDefs().Length, LeftKeys.Length + RightKeys.Length, "every key has a hand")
	AssertEqual("space", LeftKeys[LeftKeys.Length]["id"], "Space ends the left hand")
	AssertEqual("alt_gr", RightKeys[1]["id"], "AltGr opens the right hand")
	for _, KeyDef in TapHoldKeyDefs()
		AssertEqual(KeyNameI18n(KeyDef["id"]), KeyDef["i18n"], "key '" . KeyDef["id"] . "' is named by the shared key name table")
}
Test("tap-holds: the shared key catalogue gives every Windows key a hand (tap-hold-hand-sections)",
	_THHS_CatalogueSplitsTheHands)

_THHS_MenuSeparatesTheHands() {
	Rendered := _THHS_Render()
	try {
		LeftHeader := _THHS_PositionOf(Rendered, MenuSectionTitle(t("menu.tapholds.left_hand_tap_hold")))
		RightHeader := _THHS_PositionOf(Rendered, MenuSectionTitle(t("menu.tapholds.right_hand_tap_hold")))
		Assert(LeftHeader >= 0, "the « Main gauche (tap / hold) » header is drawn")
		Assert(RightHeader > LeftHeader, "the « Main droite (tap / hold) » header follows it")
		SpaceRow := _THHS_PositionOf(Rendered, "space")
		Assert(SpaceRow > LeftHeader && SpaceRow < RightHeader, "Space is listed under the left hand")
		Assert(TrayMenuIsSeparatorAt(Rendered, SpaceRow + 1),
			"the row after the last left-hand key (Space) is a separator")
		AssertEqual(RightHeader, SpaceRow + 2, "the right-hand header follows that separator")
		AssertEqual("alt_gr", _THHS_LabelAt(Rendered, RightHeader + 1),
			"the first right-hand key row is AltGr")
		Assert(_THHS_PositionOf(Rendered, MenuSectionTitle("Tap / Hold")) < 0,
			"no « — Tap / Hold — » header of its own")
	} finally {
		_CTC_ReleaseMenu(Rendered)
	}
}
Test("tap-holds: the submenu separates the left-hand keys from the right-hand keys (tap-hold-hand-sections)",
	_THHS_MenuSeparatesTheHands)

; Maintainer, 2026-12-21: the Copilot key is a key of the right hand, listed
; right after Right Ctrl (the place it takes on the keyboard, often replacing
; Right Ctrl), then the Menu key a keyboard without one has there. The Copilot
; key's submenu ends with why its hold may not be read (some keyboards release
; it at once), and the right hand no longer ends with a « not a key » reason
; (copilot-key-row).
_THHS_MenuListsTheCopilotKey() {
	_THHS_WithNativeFixture(_THHS_CopilotRowsBody)
}
_THHS_CopilotRowsBody(*) {
	Right := TapHoldKeyDefsOfHand("right")
	Ids := []
	for _, KeyDef in Right
		Ids.Push(KeyDef["id"])
	RCtrlAt := 0
	for Index, Id in Ids
		RCtrlAt := (Id == "right_ctrl") ? Index : RCtrlAt
	Assert(RCtrlAt > 0, "Right Ctrl is a right-hand key")
	AssertEqual("copilot", Ids[RCtrlAt + 1], "the Copilot key follows Right Ctrl")
	AssertEqual("context_menu", Ids[RCtrlAt + 2], "then the Menu key")
	Rows := _TH_KeyRows("right")
	AssertEqual(Right.Length, Rows.Length, "one row per right-hand key, and nothing after them")
	Copilot := Rows[RCtrlAt + 1]
	AssertEqual(1, InStr(Copilot["label"], t("key_name.copilot") . "  :"), "the Copilot row is named by its key")
	Items := Copilot["items"]
	Last := Items[Items.Length]
	AssertEqual(t("menu.tapholds.copilot_key_release_hint"), Last["label"], "its submenu ends with the release reason")
	Assert(_MR_Get(Last, "disabled", false), "the reason is an inert row")
	for Index, Row in Rows {
		if (Index == RCtrlAt + 1)
			continue
		for _, Item in Row["items"]
			Assert(Item.Get("label", "") != Last["label"], "only the Copilot key carries the reason")
	}
	for _, Row in _TH_KeyRows("left")
		Assert(InStr(Row["label"], t("key_name.copilot")) != 1, "the Copilot key is no left-hand key")
}
Test("tap-holds: the Copilot and Menu keys follow Right Ctrl, the Copilot one says when it cannot hold (copilot-key-row)",
	_THHS_MenuListsTheCopilotKey)

; Actual provider rows must read their caption from the shared declaration.
_THHS_WithNativeFixture(TestFn) {
	Owner := MasterGateState()
	PreviousInitialized := Owner["initialized"]
	Owner["initialized"] := false
	try return _THGT_WithFixture(TestFn)
	finally Owner["initialized"] := PreviousInitialized
}

_THHS_NativeCommandRow(KeyId) {
	for Row in _TH_KeyRows("left") {
		if InStr(Row["label"], KeyNameLabel(KeyId) . "  :") == 1
			return Row["items"][1]
	}
	throw Error("Missing actual key provider: " . KeyId)
}

_THHS_NativeCommandStates(TargetPath) {
	global TapHold
	TapHold := Map("keys", Map("caps_lock", Map("tap_action", "copy", "hold_modifier", "ctrl")),
		"inherit_defaults", false)
	Active := _THHS_NativeCommandRow("caps_lock")
	AssertEqual(t("tap_hold.action.disable"), Active["label"], "established Windows caption")
	Assert(!_MR_Get(Active, "disabled", false), "configured key can be made native")
	TapHold := Map("keys", Map(), "inherit_defaults", false)
	Native := _THHS_NativeCommandRow("caps_lock")
	Assert(Native["disabled"], "native key remains disabled")
	AssertEqual(false, Native["action"].Call(), "disabled retained callback cannot write")
	AssertEqual(0, TapHold["keys"].Count, "disabled command does not mutate the owner")
}
Test("tap-holds: the actual native command retains both availability states (tap-hold-key-native)",
	() => _THHS_WithNativeFixture(_THHS_NativeCommandStates))

_THHS_NativeCommandCaption(TargetPath) {
	Definition := _MR_GetMenuDef("tap_hold_key_native_commands")[1]
	Previous := Definition["i18n"]
	try {
		Definition["i18n"] := "menu.shortcuts.title"
		Row := _THHS_NativeCommandRow("caps_lock")
		AssertEqual(t("menu.shortcuts.title"), Row["label"], "actual provider consumes shared caption")
		Assert(!_MR_Get(Row, "disabled", false), "caption mutation retains configured availability")
	} finally Definition["i18n"] := Previous
}
Test("tap-holds: the actual native command consumes its shared caption (tap-hold-key-native)",
	() => _THHS_WithNativeFixture(_THHS_NativeCommandCaption))

_THHS_NativeCommandLeaseRefusal(TargetPath) {
	global TapHold
	Row := _THHS_NativeCommandRow("caps_lock")
	BeforeTap := TapHold["keys"]["caps_lock"]["tap_action"]
	BeforeHold := TapHold["keys"]["caps_lock"]["hold_modifier"]
	Lease := _ConfigWriteLeaseTryAcquire(TargetPath, "tap-hold-key-native-test")
	Assert(Lease is Object, "fixture owns the actual native writer lease")
	try {
		AssertEqual(false, Row["action"].Call(), "actual native writer refuses a competing lease")
		AssertEqual(BeforeTap, TapHold["keys"]["caps_lock"]["tap_action"], "refusal preserves tap")
		AssertEqual(BeforeHold, TapHold["keys"]["caps_lock"]["hold_modifier"], "refusal preserves hold")
		Assert(!FileExist(TargetPath), "refusal cannot publish an absent private file")
	} finally _ConfigWriteLeaseRelease(Lease)
}
Test("tap-holds: the actual native command preserves writer lease refusal (tap-hold-key-native)",
	() => _THHS_WithNativeFixture(_THHS_NativeCommandLeaseRefusal))

; The complete child template owns row order, captions and platform projection.
_THHS_KeyChildren(KeyId) {
	for Row in _TH_KeyRows("left") {
		if InStr(Row["label"], KeyNameLabel(KeyId) . "  :") == 1
			return Row["items"]
	}
	throw Error("Missing actual key template: " . KeyId)
}

; The rows the tap dance draws below: one per slot, after a separator and a header.
_THHS_DanceSlotCount() => TapDanceTapFields().Length + TapDanceHoldFields().Length
_THHS_DanceRowCount() => 2 + _THHS_DanceSlotCount()

_THHS_KeyHeadRows(KeyId, ExpectedHeadCount := 4) {
	Rows := _THHS_KeyChildren(KeyId)
	Assert(Rows.Length == ExpectedHeadCount + 3 + _THHS_DanceRowCount()
		&& Rows[ExpectedHeadCount + 1].Get("separator", false)
		&& !Rows[ExpectedHeadCount + 2].Has("items")
		&& HasMethod(Rows[ExpectedHeadCount + 2].Get("action", 0), "Call")
		&& HasMethod(Rows[ExpectedHeadCount + 3].Get("action", 0), "Call"),
		"the projected head must retain the separator, genuine delay command and reset in order")
	Head := []
	for Index, Row in Rows {
		if Index <= ExpectedHeadCount
			Head.Push(Row)
	}
	return Head
}

_THHS_KeyHeadOrder(TargetPath) {
	Rows := _THHS_KeyHeadRows("caps_lock")
	AssertEqual(4, Rows.Length, "the original four-row shared head retains its complete order")
	AssertEqual(t("tap_hold.action.disable"), Rows[1]["label"], "original clearing command remains first")
	Assert(Rows[2]["separator"], "declared separator is second")
	AssertEqual(StrReplace(t("tap_hold.picker.tap"), "%s", TapHoldCurrentTapLabel("caps_lock")),
		Rows[3]["label"], "shared tap caption uses the selected native label")
	AssertEqual(StrReplace(t("tap_hold.picker.hold"), "%s", TapHoldCurrentHoldLabel("caps_lock")),
		Rows[4]["label"], "shared hold caption uses the selected native label")
	Assert(Rows[3].Has("action") && !Rows[3].Has("items"), "tap remains the native picker command")
	; The hold opens the shared action picker, never a submenu (2026-10-22).
	Assert(HasMethod(Rows[4].Get("action", 0), "Call") && !Rows[4].Has("items"),
		"hold is the shared picker command")
	Rendered := Menu()
	try {
		; The renderer receipt counts labelled rows; separators still occupy native positions.
		AssertEqual(3, _MR_RenderRows(Rendered, Rows, "tap_hold_key_head_test", 1), "renderer reports all three labelled head rows")
		AssertEqual(4, DllCall("GetMenuItemCount", "ptr", Rendered.Handle, "int"),
			"real native renderer draws the complete four-row declared head")
		AssertEqual(Rows[1]["label"], _THHS_LabelAt(Rendered, 0), "native first caption")
		Assert(TrayMenuIsSeparatorAt(Rendered, 1), "real native separator follows the included command")
		AssertEqual(Rows[3]["label"], _THHS_LabelAt(Rendered, 2), "native tap caption")
		AssertEqual(Rows[4]["label"], _THHS_LabelAt(Rendered, 3), "native hold caption")
	} finally {
		_CTC_ReleaseMenu(Rendered)
	}
}
Test("tap-holds: actual key provider follows complete declared head (tap-hold-key-head)",
	() => _THHS_WithNativeFixture(_THHS_KeyHeadOrder))

_THHS_KeyHeadMutation(TargetPath) {
	Definition := _MR_GetMenuDef("tap_hold_key_head")
	Tap := Definition[3]
	Hold := Definition[4]
	PreviousCaption := Tap["i18n"]
	PreviousGetter := Tap["caption_getter"]
	try {
		Tap["i18n"] := "tap_hold.picker.hold"
		Tap["caption_getter"] := "tap_hold_key_hold_caption"
		Rows := _THHS_KeyChildren("caps_lock")
		AssertEqual(StrReplace(t("tap_hold.picker.hold"), "%s", TapHoldCurrentHoldLabel("caps_lock")),
			Rows[3]["label"], "actual provider reads both shared caption and getter metadata")
		Assert(Rows[3].Has("action") && !Rows[3].Has("items"), "caption changes retain the picker owner")
		Definition[3] := Hold
		Definition[4] := Tap
		Rows := _THHS_KeyChildren("caps_lock")
		AssertEqual(StrReplace(t("tap_hold.picker.hold"), "%s", TapHoldCurrentHoldLabel("caps_lock")),
			Rows[3]["label"], "declaration determines hold-before-tap order")
		Assert(Rows[3].Has("action") && Rows[4].Has("action"), "both rows remain picker commands")
	} finally {
		Tap["i18n"] := PreviousCaption
		Tap["caption_getter"] := PreviousGetter
		Definition[3] := Tap
		Definition[4] := Hold
	}
}
Test("tap-holds: actual key provider reads shared order and caption getter mutations (tap-hold-key-head)",
	() => _THHS_WithNativeFixture(_THHS_KeyHeadMutation))

_THHS_KeyHeadPlatform(TargetPath) {
	Tap := _MR_GetMenuDef("tap_hold_key_head")[3]
	Previous := Tap["platforms"]
	try {
		Tap["platforms"] := ["linux"]
		Rows := _THHS_KeyHeadRows("caps_lock", 3)
		AssertEqual(3, Rows.Length, "only the unavailable tap row is hidden")
		Assert(Rows[2]["separator"], "the shared separator retains its declared position")
		Assert(HasMethod(Rows[3].Get("action", 0), "Call"), "the hold command remains present")
	} finally Tap["platforms"] := Previous
}
Test("tap-holds: actual key provider honors declared platform hiding (tap-hold-key-head)",
	() => _THHS_WithNativeFixture(_THHS_KeyHeadPlatform))

; The maintainer's decision of 2026-10-22: a key's hold opens the shared action
; picker on the hold options, as its tap does, never a submenu of them.
_THHS_HoldOpensSharedPicker(TargetPath) {
	Hold := _THHS_KeyChildren("caps_lock")[4]
	Assert(!Hold.Has("items") && !Hold.Has("submenu"), "the hold row opens no submenu")
	Assert(HasMethod(Hold.Get("action", 0), "Call"), "the hold row is a command")
	Opened := [], Writes := [], Reloads := []
	Capture(Title, Current, OnConfirm, ShowNative, BindingId, Slot) {
		Opened.Push({ Title: Title, Current: Current, OnConfirm: OnConfirm, ShowNative: ShowNative, Slot: Slot })
		return true
	}
	Accept(KeyId, HoldOpt, Dir) {
		Writes.Push(KeyId . ":" . HoldOpt["kind"] . ":" . HoldOpt["id"])
		return 1
	}
	Refuse(KeyId, HoldOpt, Dir) => false
	Reload(Reason, KeyId) {
		Reloads.Push(Reason . ":" . KeyId)
		return 1
	}
	KeyLabel := t("key_name.caps_lock")
	_TH_OpenHoldPicker("caps_lock", KeyLabel, Capture, Accept, Reload)
	AssertEqual(1, Opened.Length, "the hold opens the shared picker once")
	Picker := Opened[1]
	AssertEqual(t("tap_hold.picker.hold_title_prefix") . KeyLabel, Picker.Title, "titled by the hold and the key")
	AssertEqual(TapHoldCurrentHoldPickId("caps_lock"), Picker.Current, "the current hold is marked")
	AssertFalse(Picker.ShowNative, "the picker's own none row clears the hold")
	Items := Picker.Slot["items"]
	AssertEqual(TapHoldHoldOptions().Length - 1, Items.Length, "every hold option but the none row the picker draws")
	Labels := Map()
	for Item in Items {
		AssertEqual("action", Item.Type)
		Labels[Item.Id] := Item.Label
	}
	AssertEqual(t("tap_hold.hold.nav_layer"), Labels.Get("nav", ""), "the navigation layer is a holdable entry")
	AssertEqual(t("key_name.ctrl") . " + " . t("key_name.shift"), Labels.Get("ctrl+shift", ""),
		"a modifier combination is a holdable entry")
	AssertFalse(Labels.Has("copy"), "no tap action is offered for a hold")
	AssertFalse(Picker.OnConfirm.Call("copy"), "an action the hold does not offer is refused")
	AssertFalse(_ActionPickerSlotCommitted(Picker.OnConfirm, "copy"), "so the picker stays open")
	AssertEqual(0, Writes.Length, "a refused pick writes nothing")
	AssertEqual(1, Picker.OnConfirm.Call("nav"), "an offered hold is written")
	AssertEqual("caps_lock:layer:nav", Writes[1], "through the hold owner")
	AssertEqual(0, Reloads.Length, "the script reloads only once the picker has closed")
	Picker.Slot["after_close"].Call("nav")
	AssertEqual("hold_set:caps_lock", Reloads[1])
	AssertEqual(1, Picker.OnConfirm.Call("none"), "the none row clears the hold")
	AssertEqual("caps_lock:none:", Writes[2])
	_TH_OpenHoldPicker("caps_lock", KeyLabel, Capture, Refuse, Reload)
	AssertFalse(Opened[2].OnConfirm.Call("shift"), "a refused write keeps the picker open")
	Raised := false
	try ShowActionPicker("t", "none", (*) => 1, false, "", Map("items", []))
	catch ValueError
		Raised := true
	AssertTrue(Raised, "a slot without its after_close step is refused before any window opens")
}
Test("tap-holds: a key's hold opens the shared action picker on the hold options (tap-hold-hold-action-picker)",
	() => _THHS_WithNativeFixture(_THHS_HoldOpensSharedPicker))

; Field report of 2026-12-15 on v1.1.5: « on Right Ctrl I get the hold choices
; but not the tap; on AltGr I can set holds but not Shift ». The checks above
; read the left-hand CapsLock only. Every key of BOTH hands opens a tap command
; and a hold command, and each hold picker offers every modifier of
; [tap_hold.hold_picker], Shift included: there is no per-key filter
; (right-hand-rows-complete).
_THHS_EveryKeyOffersTapAndEveryHold(TargetPath) {
	Modifiers := _TH_ReadHoldPickerArray("modifiers")
	Assert(Modifiers.Length >= 5, "the shared hold picker declares its modifiers")
	HasShift := false
	for Modifier in Modifiers
		HasShift := HasShift || Modifier == "shift"
	AssertTrue(HasShift, "Shift is a holdable modifier")
	Slots := []
	Capture(Title, Current, OnConfirm, ShowNative, BindingId, Slot) {
		Slots.Push(Slot)
		return true
	}
	Checked := 0
	for Hand in ["left", "right"] {
		Rows := _TH_KeyRows(Hand)
		for _, KeyDef in TapHoldKeyDefsOfHand(Hand) {
			KeyId := KeyDef["id"]
			Children := 0
			for Row in Rows {
				if InStr(Row["label"], t(KeyDef["i18n"]) . "  :") == 1
					Children := Row["items"]
			}
			Assert(Children is Array, "key '" . KeyId . "' has its row")
			TapLabel := StrReplace(t("tap_hold.picker.tap"), "%s", TapHoldCurrentTapLabel(KeyId))
			HoldLabel := StrReplace(t("tap_hold.picker.hold"), "%s", TapHoldCurrentHoldLabel(KeyId))
			Found := Map()
			for Child in Children {
				if (Child.Get("label", "") == TapLabel || Child.Get("label", "") == HoldLabel)
						&& HasMethod(Child.Get("action", 0), "Call") && !_MR_Get(Child, "disabled", false)
					Found[Child["label"]] := true
			}
			AssertTrue(Found.Has(TapLabel), "key '" . KeyId . "' opens its tap picker")
			AssertTrue(Found.Has(HoldLabel), "key '" . KeyId . "' opens its hold picker")
			_TH_OpenHoldPicker(KeyId, t(KeyDef["i18n"]), Capture, (*) => 1, (*) => 1)
			Offered := Map()
			for Item in Slots[Slots.Length]["items"]
				Offered[Item.Id] := true
			for Modifier in Modifiers
				AssertTrue(Offered.Has(Modifier), "the hold of '" . KeyId . "' offers '" . Modifier . "'")
			Checked += 1
		}
	}
	AssertEqual(TapHoldKeyDefs().Length, Checked, "every catalogue key was checked")
}
Test("tap-holds: every key of both hands offers its tap and every holdable modifier (right-hand-rows-complete)",
	() => _THHS_WithNativeFixture(_THHS_EveryKeyOffersTapAndEveryHold))

_THHS_KeyHeadRefusesBrokenData() {
	Definition := _MR_GetMenuDef("tap_hold_key_head")
	PreviousInclude := Definition[1]["section"]
	PreviousGetter := Definition[3]["caption_getter"]
	Commands := Map("tap_hold_key_native", () => true, "tap_hold_key_tap", () => true,
		"tap_hold_key_hold_action", () => true)
	Getters := Map("tap_hold_key_configured", () => true,
		"tap_hold_key_tap_caption", () => "copy 100%", "tap_hold_key_hold_caption", () => "Ctrl / {}")
	Children := Map()
	try {
		Definition[1]["section"] := "missing_child_template"
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"missing include cannot return a partial key head")
		Definition[1]["section"] := "tap_hold_key_head"
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"cyclic include cannot recurse forever")
		Definition[1]["section"] := PreviousInclude
		Definition[3]["caption_getter"] := "missing_getter"
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"missing caption getter cannot return a partial key head")
		Definition[3]["caption_getter"] := PreviousGetter
		Getters["tap_hold_key_tap_caption"] := 42
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"non-callable caption getter cannot return a partial key head")
		Getters["tap_hold_key_tap_caption"] := () => 42
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"non-string caption cannot return a partial key head")
		Getters["tap_hold_key_tap_caption"] := () => "copy 100%"
		Assert(MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children) is Array,
			"the repaired declaration renders the complete key head")
		Commands.Delete("tap_hold_key_hold_action")
		AssertEqual(false, MenuRenderer_TemplateRows("tap_hold_key_head", Commands, Getters, Children),
			"a missing hold picker command cannot return a partial key head")
	} finally {
		Definition[1]["section"] := PreviousInclude
		Definition[3]["caption_getter"] := PreviousGetter
	}
}
Test("tap-holds: declared key head refuses missing or cyclic data (tap-hold-key-head)",
	_THHS_KeyHeadRefusesBrokenData)

_THHS_KeyDelayVisible(TargetPath) {
	global TapHold
	TapHold["keys"]["caps_lock"]["time_activation_seconds"] := 0.35
	Rows := _THHS_KeyChildren("caps_lock")
	AssertEqual(7 + _THHS_DanceRowCount(), Rows.Length,
		"Windows exposes the complete head, the genuine per-key delay, its reset and the tap dance")
	AssertEqual(StrReplace(t("menu.tapholds.key_tap_delay"), "%s", "350 ms"),
		Rows[6]["label"], "caption reads the key's own duration once it has one")
	; The delay row opens the prompt itself: the one-row submenu is retired (2026-10-22).
	Assert(!Rows[6].Has("items") && !Rows[6].Has("submenu"), "the delay row is a command, not a submenu")
	Assert(HasMethod(Rows[6]["action"], "Call"), "clicking the delay row runs the native prompt owner")
	Assert(HasMethod(Rows[7]["action"], "Call") && !_MR_Get(Rows[7], "disabled", false),
		"a key with its own delay offers the reset to the global delay")
	Rendered := Menu()
	try {
		AssertEqual(4 + _THHS_DanceRowCount(), _MR_RenderRows(Rendered, Rows, "tap_hold_key_delay_test", 1),
			"the complete receipt counts the labelled rows and excludes the three separators")
		AssertEqual(7 + _THHS_DanceRowCount(), DllCall("GetMenuItemCount", "ptr", Rendered.Handle, "int"),
			"the actual native menu retains every physical position")
		AssertEqual(Rows[7]["label"], _THHS_LabelAt(Rendered, 6), "the reset to the global delay ends the delay rows")
		AssertEqual(Rows[6]["label"], _THHS_LabelAt(Rendered, 5), "the genuine delay precedes it")
		Assert(TrayMenuIsSeparatorAt(Rendered, 1), "the original separator remains second")
		Assert(TrayMenuIsSeparatorAt(Rendered, 4), "the delay tail separator remains fifth")
	} finally {
		_CTC_ReleaseMenu(Rendered)
	}
}
Test("tap-holds: Windows exposes real per-key delay after the original head (tap-hold-key-delay)",
	() => _THHS_WithNativeFixture(_THHS_KeyDelayVisible))

; Exercise the real per-key provider and retained command, not a synthetic wrapper call.
_THHS_KeyDelayProviderContract(TargetPath) {
	Definition := _MR_FindItemById("tap_hold_key_delay_tail", "tap_hold_key_delay")
	Assert(Definition is Map && Definition["type"] == "command", "the declared delay row is a command")
	PreviousCaption := Definition["i18n"]
	PreviousCommand := Definition["id"]
	try {
		for Hand in ["left", "right"]
			AssertEqual(TapHoldKeyDefsOfHand(Hand).Length, _TH_KeyRows(Hand).Length,
				"the actual provider renders every declared physical key without a construction exception")
		Definition["i18n"] := "menu.tapholds.simultaneous_title"
		Rows := _THHS_KeyChildren("caps_lock")
		Prefix := StrSplit(t("menu.tapholds.simultaneous_title"), "%s")[1]
		AssertEqual(Prefix, SubStr(Rows[6]["label"], 1, StrLen(Prefix)),
			"the real delay row consumes its shared command caption")
		Assert(HasMethod(Rows[6]["action"], "Call"),
			"caption mutation retains the actual native delay owner")
		Definition["id"] := "unowned_delay_command"
		AssertEqual(0, _TH_KeyRows("left").Length,
			"a missing native command owner refuses physical key rows rather than publishing a partial child")
	} finally {
		Definition["i18n"] := PreviousCaption
		Definition["id"] := PreviousCommand
	}
	Assert(!FileExist(TargetPath), "building and refusing native rows cannot publish preferences")
}
Test("tap-holds: actual delay provider constructs both hands and refuses unowned commands (tap-hold-key-delay)",
	() => _THHS_WithNativeFixture(_THHS_KeyDelayProviderContract))

_THHS_Corpus(Name) {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\" . Name . ".json", "UTF-8"))
}

; Each corpus field names a declaration row; the shared manifest must carry it.
_THHS_AssertDeclaredRows(Section, Expected) {
	Definition := _MR_GetMenuDef(Section)
	AssertEqual(Expected.Length, Definition.Length, Section . ": one declaration row per corpus row")
	for Index, Want in Expected
		for Field, Value in Want
			if !(Value is Array)
				AssertEqual(Value, Definition[Index][Field], Section . ": row " . Index . " " . Field)
}

; The three corpora of the per-key child: the native command variant, the head
; composition and the delay tail. The real Windows key provider draws the ahk
; projection of each, in both native command states.
_THHS_CorpusKeyChild(TargetPath) {
	global TapHold
	Native := _THHS_Corpus("tap_hold_key_native")
	Head := _THHS_Corpus("tap_hold_key_head")
	Delay := _THHS_Corpus("tap_hold_key_delay")
	Variant := false
	for Candidate in Native["variants"]
		for Platform in Candidate["platforms"]
			if Platform == "ahk"
				Variant := Candidate
	AssertTrue(Variant is Map, "the native corpus names the Windows command")
	Expected := Head["platforms"]["ahk"]
	AssertEqual(Expected["native"], Variant["id"], "the head and native corpora name one Windows command")
	AssertEqual(Native["section"], Head["include"], "the head includes the native command section")
	_THHS_AssertDeclaredRows(Head["section"], Head["rows"])
	_THHS_AssertDeclaredRows(Delay["tail_section"], Delay["tail"])
	_THHS_AssertDeclaredRows(Delay["complete_section"], Delay["complete"])
	for State in Native["states"] {
		TapHold := Map("keys", State["configured"]
			? Map("caps_lock", Map("tap_action", "copy", "hold_modifier", "ctrl")) : Map(), "inherit_defaults", false)
		Row := _THHS_NativeCommandRow("caps_lock")
		AssertEqual(t(Variant["label_key"]), Row["label"], State["name"] . ": the Windows native caption")
		AssertEqual(State["disabled"], _MR_Get(Row, "disabled", false) ? true : false,
			State["name"] . ": the native command availability")
	}
	TapHold := Map("keys", Map("caps_lock", Map("tap_action", "copy", "hold_modifier", "ctrl")), "inherit_defaults", false)
	Rows := _THHS_KeyChildren("caps_lock")
	Spec := Delay["platforms"]["ahk"]
	; The corpus counts the declared rows; the tap dance draws its slots after them.
	AssertEqual(Spec["key_rows"] + _THHS_DanceSlotCount(), Rows.Length, "the Windows key child row count")
	AssertEqual(t(Variant["label_key"]), Rows[1]["label"], "the native command opens the child")
	AssertTrue(Rows[2].Get("separator", false), "the head separator follows it")
	AssertEqual(StrReplace(t(Expected["tap_label"]), "%s", TapHoldCurrentTapLabel("caps_lock")), Rows[3]["label"])
	AssertEqual(StrReplace(t(Expected["hold_label"]), "%s", TapHoldCurrentHoldLabel("caps_lock")), Rows[4]["label"])
	for Index, Kind in Map(3, Expected["tap_kind"], 4, Expected["hold_kind"]) {
		AssertEqual("action", Kind, "the corpus picker kind of row " . Index)
		AssertTrue(HasMethod(Rows[Index].Get("action", 0), "Call") && !Rows[Index].Has("items"),
			"row " . Index . " opens the shared action picker")
	}
	AssertTrue(Rows[Spec["delay_index"] - 1].Get("separator", false), "the delay tail opens with its separator")
	Prefix := StrSplit(t(Delay["tail"][2]["i18n"]), "%s")[1]
	AssertEqual(Prefix, SubStr(Rows[Spec["delay_index"]]["label"], 1, StrLen(Prefix)),
		"the per-key delay sits at the corpus position")
}
Test("tap-holds: the Windows key child matches the native, head and delay corpora (tap-hold-key-corpus)",
	() => _THHS_WithNativeFixture(_THHS_CorpusKeyChild))

_THHS_KeyDelayRetainedOwnerRefusal(TargetPath) {
	global TapHold
	Rows := _THHS_KeyChildren("caps_lock")
	DelayCommand := Rows[6]
	Previous := TapHold
	try {
		TapHold := 0
		AssertEqual(false, DelayCommand["action"].Call(),
			"the retained actual delay callback refuses withdrawn native state before opening its prompt")
		AssertEqual(0, TapHold, "callback refusal cannot rebuild an uninitialized owner")
		Assert(!FileExist(TargetPath), "callback refusal cannot write the private target")
	} finally TapHold := Previous
}
Test("tap-holds: retained actual delay command refuses native owner withdrawal (tap-hold-key-delay)",
	() => _THHS_WithNativeFixture(_THHS_KeyDelayRetainedOwnerRefusal))
