; tests/meta/keyboard/tap_hold/test_none_sentinel.ahk

; ==============================================================================
; MODULE: Tap-Hold None Sentinel Meta Test
; DESCRIPTION:
; Regression guard for the tap-hold "none" sentinel conventions.
;
; The tap-hold subsystem uses two "none" sentinels:
;   - Hold "none": an entry in _TH_HoldOptions with id="" and kind="none",
;     meaning the key has no hold modifier — it behaves as a tap-only key.
;     Stored as an empty string in TOML (hold_modifier = "").
;   - Tap "none": _TH_TapNoneI18n = "tap_hold.tap.none", returned by
;     TapHoldCurrentTapLabel when the key has no configured tap action
;     (tap_action key absent or empty).
;
; Without these sentinels, the action picker would crash when a key has no hold
; or tap assignment (nil vs empty string mismatch, missing Map key access).
;
; This test asserts:
;   1. _TH_HoldOptions contains a sentinel entry with id="" and kind="none".
;   2. TapHoldTapAction returns "" for a key absent from TapHold["keys"].
;   3. A key with no tap action is labelled through _TH_TapNoneI18n.
;
; SCOPE: the real hold-option builder, tap accessor and tap label.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Test implementations ===================
; ===================================================
; ===================================================

; The none sentinel, if any, among the built hold options.
_THNS_NoneOption() {
	Found := ""
	for Option in _TH_BuildHoldOptions() {
		if Option["kind"] == "none" {
			Assert(Found == "", "the hold options must hold one none sentinel")
			Found := Option
		}
	}
	return Found
}

_THNS_HoldOptionsHasNoneSentinel() {
	Options := _TH_BuildHoldOptions()
	Assert(Options.Length > 1, "the hold options must list the modifiers and layers besides the sentinel")
	Assert(IsObject(_THNS_NoneOption()),
		"the hold options must contain a kind=none entry — the sentinel for tap-only keys that have no hold modifier assigned")
}

Test("tap_hold_writer: _TH_HoldOptions contains a none-sentinel entry (tap-hold-none-sentinel)",
	_THNS_HoldOptionsHasNoneSentinel)


_THNS_NoneHoldIdIsEmptyString() {
	None := _THNS_NoneOption()
	Assert(IsObject(None), "none sentinel must be present — prerequisite for this test")
	AssertEqual("", None["id"],
		"the none-sentinel hold option must have an empty id — the canonical TOML value for 'no hold modifier'")
}

Test("tap_hold_writer: none-sentinel hold entry has empty-string id (tap-hold-none-sentinel)",
	_THNS_NoneHoldIdIsEmptyString)


; A key with no tap action is labelled with the tap-none string the action
; picker displays, resolved through the locale rather than shown as a raw key.
_THNS_TapNoneI18nDeclared() {
	global TapHold
	Saved := TapHold
	TapHold := Map("keys", Map())
	try {
		Label := TapHoldCurrentTapLabel("SC010")
		AssertEqual(t("tap_hold.tap.none"), Label, "an unconfigured key must show the tap-none label")
		Assert(Label != "" && Label != "tap_hold.tap.none", "the tap-none key must resolve in the locale")
	} finally
		TapHold := Saved
}

Test("tap_hold_writer: _TH_TapNoneI18n is declared (tap-hold-none-sentinel)",
	_THNS_TapNoneI18nDeclared)


_THNS_TapHoldTapActionReturnsSentinel() {
	AssertEqual("", TapHoldConfiguredTapAction(Map(), "SC010"),
		"a tap-hold Map without keys must yield the tap-none sentinel, not throw")
	AssertEqual("", TapHoldConfiguredTapAction(Map("keys", Map()), "SC010"),
		"a key absent from the keys Map must yield the tap-none sentinel, not throw")
	AssertEqual("", TapHoldConfiguredTapAction(Map("keys", Map("SC010", Map("hold_modifier", "shift"))), "SC010"),
		"a key with a hold but no tap action must yield the tap-none sentinel")
	AssertEqual("SC010", TapHoldConfiguredTapAction(Map("keys", Map("SC010", Map("tap_action", "SC010"))), "SC010"),
		"a configured tap action is still returned, so the refusals above are not vacuous")
}

Test("tap_hold_writer: TapHoldTapAction returns empty-string for absent key (tap-hold-none-sentinel)",
	_THNS_TapHoldTapActionReturnsSentinel)
