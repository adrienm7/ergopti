; tests/unit/keyboard/engine/keys/test_key_win.ahk

; ==============================================================================
; MODULE: Win As A Tap-Hold Key
; DESCRIPTION:
; Held as Win the key reaches the system itself, behind the mask that keeps the
; Start menu closed; held as anything else it is suppressed. A short press runs
; its action. Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KWI_Holds() => KeyFileExpect("_WinDispatch", [
	["nothing configured", "", "SC15B", "native"],
	["held as Win", "tap.win=launch;mod.win=win;tap=0", "SC15B", "~ mask hold(win,LWin,LWin,200,through)"],
	["tapped as Win", "tap.win=launch;mod.win=win", "SC15B", "~ mask hold(win,LWin,LWin,200,through) tap(win) action:launch"],
	["the mask does not go out", "tap.win=launch;mod.win=win;tap=0;deny=mask", "SC15B", "~ mask logged_error hold(win,LWin,LWin,200,through)"],
	["held as Win with the layer on", "mod.win=win;on=layer", "SC15B", "native"],
	["held as Ctrl", "tap.win=launch;mod.win=ctrl;ms.win=350;tap=0", "SC15B", "hold(win,LWin,LCtrl,350)"],
	["tapped under Ctrl", "tap.win=launch;mod.win=ctrl", "SC15B", "hold(win,LWin,LCtrl,200) tap(win) action:launch"],
	["another key struck under Ctrl", "tap.win=launch;mod.win=ctrl;prior=0", "SC15B", "hold(win,LWin,LCtrl,200)"],
	["held as Ctrl with the layer on", "mod.win=ctrl;on=layer", "SC15B", "native"]
])
Test("win key: held as Win it stays native and masked, as another modifier it is suppressed (keyboard-windows)", _KWI_Holds)

_KWI_LayerAndTap() => KeyFileExpect("_WinDispatch", [
	["an action without a hold", "tap.win=launch", "SC15B", "tap(win) action:launch"],
	["an action with the layer on", "tap.win=launch;on=layer", "SC15B", "native"],
	["held as the layer", "tap.win=launch;layer.win=nav;ms.win=350;tap=0", "SC15B", "layer(win,LWin,350)"],
	["tapped under the layer", "tap.win=launch;layer.win=nav", "SC15B", "layer(win,LWin,200) tap(win) action:launch"],
	["another key struck under the layer", "tap.win=launch;layer.win=nav;prior=0", "SC15B", "layer(win,LWin,200)"],
	["its own repeat under the layer", "layer.win=nav;on=layer;owned=win", "SC15B", "nothing"],
	["a repeat of another key's press", "layer.win=nav;on=layer;owned=tab", "SC15B", "native"]
])
Test("win key: a layer hold, a tap alone, and its own repeat (keyboard-windows)", _KWI_LayerAndTap)
