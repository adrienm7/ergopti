; tests/unit/keyboard/engine/tap_hold/test_key_altgr.ahk

; ==============================================================================
; MODULE: AltGr As A Tap-Hold Key
; DESCRIPTION:
; Presses AltGr as each kind of layout sends it: behind a fake LCtrl (SC01D &
; SC138), alone as a plain right Alt, and alone on a Kana layout. Held as AltGr or
; as nothing it passes through and only its tap is the driver's; any other hold is
; owned, and the fake LCtrl is given back or taken accordingly.
; Setups and traces: fixtures/keyboard/key_file_world.ahk and key_world_altgr.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KAG_Native() => KeyFileExpect("AltGrTapHoldDispatchV2", [
	["nothing configured", "", "SC01D & SC138", "native"],
	["nothing configured, right Alt alone", "", "SC138", "native"],
	["a tap", "tap.alt_gr=enter;ms.alt_gr=350", "SC01D & SC138", "~&~ take_lctrl(altgr) hold(alt_gr,SC138,,350,through:RAlt) tap(alt_gr) action:enter"],
	["a tap on a plain right Alt opens no menu", "tap.alt_gr=enter", "SC138", "~ mask take_lctrl(altgr) hold(alt_gr,SC138,,200,through:RAlt) tap(alt_gr) action:enter"],
	["the menu mask cannot be sent", "tap.alt_gr=enter;deny=mask", "SC138", "~ mask logged_error take_lctrl(altgr) hold(alt_gr,SC138,,200,through:RAlt) tap(alt_gr) action:enter"],
	["held as AltGr", "tap.alt_gr=enter;mod.alt_gr=alt_gr;tap=0", "SC01D & SC138", "~&~ take_lctrl(altgr) hold(alt_gr,SC138,RAlt,200,through:RAlt)"],
	["held as AltGr on a plain right Alt", "tap.alt_gr=enter;mod.alt_gr=alt_gr;tap=0", "SC138", "~ mask take_lctrl(altgr) hold(alt_gr,SC138,RAlt,200,through:RAlt)"],
	["another key in between", "tap.alt_gr=enter;mod.alt_gr=alt_gr;prior=0", "SC01D & SC138", "~&~ take_lctrl(altgr) hold(alt_gr,SC138,RAlt,200,through:RAlt)"],
	["the layer is on", "tap.alt_gr=enter;on=layer", "SC01D & SC138", "native"],
	["the first-run wizard is open", "tap.alt_gr=enter;on=wizard", "SC01D & SC138", "native"],
	["the first-run wizard is open, right Alt alone", "tap.alt_gr=enter;on=wizard", "SC138", "native"]
], "key_world_altgr.ahk")
Test("altgr key: held as AltGr or as nothing it passes through and taps (keyboard-windows)", _KAG_Native)

_KAG_Owned() => KeyFileExpect("AltGrTapHoldDispatchV2", [
	["held as Ctrl", "tap.alt_gr=enter;mod.alt_gr=ctrl;ms.alt_gr=350;tap=0", "SC01D & SC138", "~& take_lctrl() hold(alt_gr,SC138,LCtrl,350)"],
	["tapped under Ctrl", "tap.alt_gr=enter;mod.alt_gr=ctrl", "SC01D & SC138", "~& take_lctrl() hold(alt_gr,SC138,LCtrl,200) tap(alt_gr) action:enter"],
	["tapped under Ctrl on a plain right Alt", "tap.alt_gr=enter;mod.alt_gr=ctrl", "SC138", "take_lctrl() hold(alt_gr,SC138,LCtrl,200) tap(alt_gr) action:enter"],
	["another key under Ctrl", "tap.alt_gr=enter;mod.alt_gr=ctrl;prior=0", "SC01D & SC138", "~& take_lctrl() hold(alt_gr,SC138,LCtrl,200)"],
	["held as the layer", "tap.alt_gr=enter;layer.alt_gr=nav;ms.alt_gr=350;tap=0", "SC01D & SC138", "~& take_lctrl() layer(alt_gr,SC138,350)"],
	["tapped under the layer", "tap.alt_gr=enter;layer.alt_gr=nav", "SC138", "take_lctrl() layer(alt_gr,SC138,200) tap(alt_gr) action:enter"],
	["another key under the layer", "tap.alt_gr=enter;layer.alt_gr=nav;prior=0", "SC01D & SC138", "~& take_lctrl() layer(alt_gr,SC138,200)"],
	["the layer is already on", "mod.alt_gr=ctrl;on=layer", "SC01D & SC138", "native"],
	["the first-run wizard is open", "mod.alt_gr=ctrl;on=wizard", "SC138", "native"]
], "key_world_altgr.ahk")
Test("altgr key: any other hold is owned and a short press taps (keyboard-windows)", _KAG_Owned)

_KAG_Kana() => KeyFileExpect("AltGrTapHoldDispatchV2", [
	["nothing configured", "", "SC138", "native"],
	["a tap", "tap.alt_gr=enter", "SC138", "~ take_lctrl(altgr) hold(alt_gr,SC138,,200,through:SC138) tap(alt_gr) action:enter"],
	["held as AltGr", "tap.alt_gr=enter;mod.alt_gr=alt_gr;tap=0", "SC138", "~ take_lctrl(altgr) hold(alt_gr,SC138,SC138,200,through:SC138)"],
	["held as Ctrl", "tap.alt_gr=enter;mod.alt_gr=ctrl;tap=0", "SC138", "take_lctrl() hold(alt_gr,SC138,LCtrl,200)"],
	["tapped under the layer", "tap.alt_gr=enter;layer.alt_gr=nav", "SC138", "take_lctrl() layer(alt_gr,SC138,200) tap(alt_gr) action:enter"],
	["LCtrl held first is the user's own", "tap.alt_gr=enter", "SC01D & SC138", "native"],
	["the layer is on", "tap.alt_gr=enter;on=layer", "SC138", "native"],
	["the first-run wizard is open", "mod.alt_gr=ctrl;on=wizard", "SC138", "native"]
], "key_world_altgr_kana.ahk")
Test("altgr key: on a Kana layout SC138 alone is AltGr (keyboard-windows)", _KAG_Kana)

_KAG_Repeat() => KeyFileExpect("AltGrTapHoldDispatchV2", [
	["a repeat of its own press", "layer.alt_gr=nav;on=layer;owned=alt_gr", "SC138", "nothing"],
	["a repeat of another key's press", "layer.alt_gr=nav;on=layer;owned=tab", "SC138", "native"],
	["the combination that arms the AltGr prefix does nothing", "", "SC138 & F24", "~&~ nothing"]
], "key_world_altgr.ahk")
Test("altgr key: its own repeat is swallowed while its press is owned (keyboard-windows)", _KAG_Repeat)
