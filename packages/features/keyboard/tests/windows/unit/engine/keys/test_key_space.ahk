; tests/unit/keyboard/engine/keys/test_key_space.ahk

; ==============================================================================
; MODULE: Space As A Tap-Hold Key
; DESCRIPTION:
; A tap types a space, feeds it to the hotstring engine and expands what it
; completes; a hold owns its modifier or the layer. Setups and traces:
; fixtures/keyboard/key_file_world.ahk and key_world_space.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _KSP_FED := "tap(space) type(Space) feed(_,physical) context(0,_) "
global _KSP_SPACE := _KSP_FED . "reset_preview last( )"
global _KSP_EXPANDED := _KSP_FED . "span(hotstring.expand) expand(btw,_,4321) spanned(hotstring.expand,77,"

_KSP_Holds() => KeyFileExpect("_SpaceTap", [
	["nothing configured", "", "SC039", "native"],
	["Space itself without a hold", "tap.space=space", "SC039", "native"],
	["an action without a hold", "tap.space=launch", "SC039", "tap(space) action:launch"],
	["an action with the layer on", "tap.space=launch;on=layer", "SC039", "native"],
	["an action under a Kana AltGr", "tap.space=launch;on=kana", "SC039", "native"],
	["held as Shift", "mod.space=shift;ms.space=350;tap=0", "SC039", "roll_hold(space,SC039,LShift,350)"],
	["tapped under Shift", "mod.space=shift", "SC039", "roll_hold(space,SC039,LShift,200) " . _KSP_SPACE],
	["tapped under Shift with an action", "tap.space=launch;mod.space=shift", "SC039", "roll_hold(space,SC039,LShift,200) tap(space) action:launch"],
	["tapped under Shift with Space as its own action", "tap.space=space;mod.space=shift", "SC039", "roll_hold(space,SC039,LShift,200) " . _KSP_SPACE],
	["typed before Shift was decided", "mod.space=shift;early=1", "SC039", "roll_hold(space,SC039,LShift,200) early: " . _KSP_SPACE],
	["Shift with the layer on", "mod.space=shift;on=layer", "SC039", "native"],
	["held as the layer", "layer.space=nav;ms.space=350;tap=0", "SC039", "roll_layer(space,SC039,350) last(Space)"],
	["tapped under the layer", "layer.space=nav", "SC039", "roll_layer(space,SC039,200) " . _KSP_SPACE],
	["typed before the layer was decided", "layer.space=nav;early=1", "SC039", "roll_layer(space,SC039,200) early: " . _KSP_SPACE],
	["the layer already on", "layer.space=nav;on=layer", "SC039", "native"]
], "key_world_space_watcher.ahk")
Test("space key: a tap types a space or its action, a hold owns its modifier or its layer (keyboard-windows)", _KSP_Holds)

_KSP_Repeat() {
	Cases := [["a repeat of another key's press", "layer.space=nav;on=layer;owned=tab", "SC039", "native"]]
	for Chord in ["", "^", "!", "^!", "+", "^+", "!+", "^!+", "#", "^#", "!#", "^!#", "+#", "^+#", "!+#", "^!+#"]
		Cases.Push(["its own repeat under « " . Chord . " »", "layer.space=nav;on=layer;owned=space", Chord . "SC039", "nothing"])
	KeyFileExpect("_SpaceTap", Cases, "key_world_space_watcher.ahk")
}
Test("space key: its own repeat is swallowed under every chord while its press is owned (keyboard-windows)", _KSP_Repeat)

_KSP_Case(Name, Setup, Tail) => [Name, "mod.space=shift;" . Setup, "SC039", "roll_hold(space,SC039,LShift,200) " . Tail]

_KSP_Hotstrings() => KeyFileExpect("_SpaceTap", [
	_KSP_Case("the space cannot be sent", "deny=type", "tap(space) type(Space) untapped"),
	_KSP_Case("a thread already uninterruptible stays so", "on=critical", _KSP_SPACE),
	_KSP_Case("a hotstring with nothing to say", "match=plain", _KSP_EXPANDED . "fired) commit(effect) record(btw,btw,endchar,,)"),
	_KSP_Case("a described hotstring", "match=category,section,replacement,public,norepeat",
		_KSP_EXPANDED . "fired) commit(effect) record(btw,bytheway,endchar,cat,sec)"),
	_KSP_Case("a private hotstring", "match=private,section", _KSP_EXPANDED . "fired) commit(effect,private) record(btw,btw,endchar,,sec,private)"),
	_KSP_Case("the repeat key", "match=repeat,category", _KSP_EXPANDED . "fired) commit(effect) record(btw,btw,endchar,repeat_key,)"),
	_KSP_Case("a dispatcher that reports no effect", "match=plain;effect=none", _KSP_EXPANDED . "fired) commit(0) record(btw,btw,endchar,,)"),
	_KSP_Case("a hotstring that declines", "match=plain;fired=0", _KSP_EXPANDED . "declined) reset_preview last( )"),
	_KSP_Case("a hotstring typed later", "match=plain;fired=pending", _KSP_EXPANDED . "pending)")
], "key_world_space_watcher.ahk")
Test("space key: the space it types completes a hotstring once, private ones marked (keyboard-windows)", _KSP_Hotstrings)

; The preview is a comfort: without it a space is still typed and still expands.
_KSP_NoWatcher() => KeyFileExpect("_SpaceTap", [
	_KSP_Case("a plain space", "", _KSP_FED . "last( )"),
	_KSP_Case("a hotstring", "match=plain", _KSP_EXPANDED . "fired)"),
	_KSP_Case("a private hotstring", "match=private", _KSP_EXPANDED . "fired)")
], "key_world_space.ahk")
Test("space key: it types and expands without a prefix watcher (keyboard-windows)", _KSP_NoWatcher)
