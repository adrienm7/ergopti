; tests/fixtures/keyboard/key_world_dance.ahk

; ==============================================================================
; MODULE: The Owner Of The Tap Dances
; DESCRIPTION:
; Added to key_file_world.ahk for the hotkeys of tap_dance_keys.ahk.
;
; SETUP: dance=<key>,…      keys a tap dance is set on; « <key>~ » when their
;                           press must reach the system
;        on=waiting         a dance holds the next keys back
; ==============================================================================

#Requires AutoHotkey v2.0

TapDanceKeyEligible(KeyId, Through := false) => KeyListed("dance", KeyKnown(KeyId) . (Through ? "~" : ""))
TapDanceKeyDown(KeyId) => KeyNote("dance_down(" . KeyKnown(KeyId) . ")")
TapDanceKeyUp(KeyId) => KeyNote("dance_up(" . KeyKnown(KeyId) . ")")
TapDanceHoldsKeysBack() => KeyListed("on", "waiting")
TapHoldRollOtherKey(HotkeyName) => KeyNote("other(" . HotkeyName . ")")
