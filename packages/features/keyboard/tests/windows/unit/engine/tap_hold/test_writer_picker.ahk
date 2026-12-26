; tests/unit/keyboard/engine/tap_hold/test_writer_picker.ahk

; ==============================================================================
; MODULE: Tap-Hold Picker State
; DESCRIPTION:
; What the menu says a key does and which option the picker marks: a modifier,
; a combination, a layer, nothing, and a hold written by hand that the picker
; does not offer.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Labels =======
; =========================
; =========================

; Runs Body with the tab key alone holding Fields.
_THWR_WithTab(Fields, Body) {
	_THWR_SetLive(Map("keys", Map("tab", Fields)))
	return Body.Call()
}

_THWR_TapLabels(Target) {
	global GestureActionParameters
	Label := (Fields) => _THWR_WithTab(Fields, TapHoldCurrentTapLabel.Bind("tab"))
	AssertEqual(t("tap_hold.tap.none"), Label.Call(Map()), "a key without a tap")
	AssertEqual(t("tap_hold.tap.none"), Label.Call(Map("tap_action", "")), "a native tap")
	AssertEqual(GestureActionDisplayLabel("copy"), Label.Call(Map("tap_action", "copy")))
	Saved := GestureActionParameters
	try {
		GestureActionParameters := Map("tap_hold__tab__open_url", "https://tab.test", "tap_hold__space__open_url", "https://space.test")
		AssertContains(Label.Call(Map("tap_action", "open_url")), "[https://tab.test]", "an action with a value shows this key's value")
	} finally GestureActionParameters := Saved
}
Test("tap-hold picker: a key's tap is named with its own value, or as none",
	() => _THWR_In(_THWR_TapLabels))

_THWR_HoldLabels(Target) {
	Ctrl := KeyNameLabel("ctrl"), Shift := KeyNameLabel("shift")
	Cases := [
		["nothing", Map(), t("tap_hold.hold.none"), "none"],
		["an empty hold", Map("hold_modifier", ""), t("tap_hold.hold.none"), "none"],
		["a modifier", Map("hold_modifier", "ctrl"), Ctrl, "ctrl"],
		["a combination", Map("hold_modifier", "ctrl+shift"), Ctrl . " + " . Shift, "ctrl+shift"],
		["the layer", Map("hold_layer", "nav"), t("tap_hold.hold.nav_layer"), "nav"],
		; Written by hand: named all the same, and no option is marked for it.
		["another order", Map("hold_modifier", "shift+ctrl"), Shift . " + " . Ctrl, "none"],
		["another spelling", Map("hold_modifier", "lctrl"), KeyNameLabel("lctrl"), "none"],
		["only separators", Map("hold_modifier", " + "), t("tap_hold.hold.none"), "none"],
		["another layer", Map("hold_layer", "symbols"), "tap_hold.hold.symbols_layer", "none"]]
	for Row in Cases {
		AssertEqual(Row[3], _THWR_WithTab(Row[2], TapHoldCurrentHoldLabel.Bind("tab")), Row[1] . " is named")
		AssertEqual(Row[4], _THWR_WithTab(Row[2], TapHoldCurrentHoldPickId.Bind("tab")), Row[1] . " is marked")
	}
	AssertEqual(t("tap_hold.hold.none"), _TH_HoldOptionLabel(""), "an empty id is no hold")
}
Test("tap-hold picker: the menu names every hold and the picker marks the one it offers",
	() => _THWR_In(_THWR_HoldLabels))

; Runs Body with the picker offering Options instead of the shipped ones.
_THWR_Offering(Options, Body) {
	global _TH_HoldOptions
	Saved := _TH_HoldOptions
	_TH_HoldOptions := Options
	try return Body.Call()
	finally _TH_HoldOptions := Saved
}
_THWR_Option(Kind, Id, Text := "") => Map("kind", Kind, "id", Id, "i18n", Text)

_THWR_OptionTexts(Target) {
	None := "tap_hold.hold.none", Other := "menu.shortcuts.title"
	Named := (Options, Fields) => _THWR_Offering(Options, () => _THWR_WithTab(Fields, TapHoldCurrentHoldLabel.Bind("tab")))
	Options := [_THWR_Option("modifier", "ctrl"), _THWR_Option("none", "", Other), _THWR_Option("layer", "nav", None)]
	AssertEqual(t(Other), Named.Call(Options, Map()), "no hold reads as the option's own text")
	AssertEqual(t(None), Named.Call(Options, Map("hold_layer", "nav")), "so does a layer")
	AssertEqual(t(Other), Named.Call([_THWR_Option("layer", "nav", Other), _THWR_Option("layer", "sym", None)], Map()),
		"a picker that lost its empty row still names something")
}
Test("tap-hold picker: an option is named by its own text",
	() => _THWR_In(_THWR_OptionTexts))





; ==================================
; ==================================
; ======= 2/ Marks and picks =======
; ==================================
; ==================================

_THWR_ActiveOptions(Target) {
	global TapHold
	Tap := (Fields, ActionId) => _THWR_WithTab(Fields, IsTapHoldTapActive.Bind("tab", ActionId))
	Hold := (Fields, Kind, Id) => _THWR_WithTab(Fields, IsTapHoldHoldActive.Bind("tab", _THWR_Option(Kind, Id)))
	for Row in [[1, Map(), ""], [1, Map("tap_action", ""), ""], [0, Map("tap_action", "copy"), ""],
			[1, Map("tap_action", "copy"), "copy"], [0, Map("tap_action", "copy"), "paste"], [0, Map(), "copy"], [0, Map(), "mutated"]]
		_THWR_Strict("tap " . A_Index, Row[1], Tap.Call(Row[2], Row[3]))
	Ctrl := Map("hold_modifier", "ctrl"), Nav := Map("hold_layer", "nav")
	for Row in [[1, Map(), "none", ""], [0, Ctrl, "none", ""], [0, Nav, "none", ""], [1, Ctrl, "modifier", "ctrl"],
			[0, Ctrl, "modifier", "alt"], [0, Nav, "modifier", "nav"], [1, Nav, "layer", "nav"], [0, Ctrl, "layer", "ctrl"],
			[0, Map(), "chord", ""], [0, Nav, "chord", "nav"]]
		_THWR_Strict("hold " . A_Index, Row[1], Hold.Call(Row[2], Row[3], Row[4]))
	Saved := TapHold
	try {
		TapHold := unset
		_THWR_Strict("a tap before the file is read", 0, IsTapHoldTapActive("tab", ""))
		_THWR_Strict("a hold before the file is read", 0, IsTapHoldHoldActive("tab", _THWR_Option("none", "")))
	} finally TapHold := Saved
}
Test("tap-hold picker: an option is active only for exactly what the key does",
	() => _THWR_In(_THWR_ActiveOptions))

_THWR_PickerItems(Target) {
	Options := [_THWR_Option("none", "", "tap_hold.hold.none"), _THWR_Option("modifier", "ctrl"),
		_THWR_Option("layer", "nav", "tap_hold.hold.nav_layer")]
	Items := _THWR_Offering(Options, TapHoldHoldPickerItems)
	Lines := []
	for Item in Items
		Lines.Push(Item.Type . " " . Item.Id . " " . Item.Label)
	AssertEqual("action ctrl " . KeyNameLabel("ctrl") . "`naction nav " . t("tap_hold.hold.nav_layer"), _THWR_Lines(Lines),
		"every hold but none, which has its own row")
	for Extra in [_THWR_Option("modifier", "ctrl"), _THWR_Option("modifier", "none")] {
		Failure := 0
		try _THWR_Offering([Options[2], Extra], TapHoldHoldPickerItems)
		catch as Err
			Failure := Err
		Assert(Failure is ValueError, "two rows of one id cannot both be picked")
		AssertEqual("A hold option id must be distinct and never the picker's none.", Failure.Message)
		AssertEqual("TapHoldHoldPickerItems", Failure.What, "the error is the picker's own")
		AssertEqual(Extra["id"], Failure.Extra)
	}
}
Test("tap-hold picker: its rows are the holds, each with an id of its own",
	() => _THWR_In(_THWR_PickerItems))

_THWR_PickedOption(Target) {
	Options := [_THWR_Option("none", ""), _THWR_Option("modifier", "ctrl"), _THWR_Option("modifier", "5")]
	Pick := (Id) => _THWR_Offering(Options, TapHoldHoldOptionForPick.Bind(Id))
	Assert(Pick.Call("none") == Options[1], "the none row removes the hold")
	Assert(Pick.Call("ctrl") == Options[2])
	for Id in ["", "alt", 5, Map()]
		_THWR_Strict("a pick of " . Type(Id) . " " . A_Index, 0, Pick.Call(Id))
}
Test("tap-hold picker: a pick names one of the options or nothing",
	() => _THWR_In(_THWR_PickedOption))
