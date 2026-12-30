; tests/unit/keyboard/engine/layers/test_nav_layer_entry.ahk

; ==============================================================================
; MODULE: Entering The Navigation Layer
; DESCRIPTION:
; Loading the layer raises the hotkey limit and registers the user's bindings;
; the Left Alt that opened it leaves no Alt down under it. Setups and traces:
; fixtures/keyboard/key_file_world.ahk and key_world_nav_layer.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_NLE_Entry() => KeyFileExpect("NavLayer_BuildTable/nav_layer.ahk", [
	["what loading it asks for", "", "loaded", "limit:1234 bindings(shared,config)"],
	["Left Alt under the layer it opened", "on=thumb,layer", "SC038", "lift(LAlt)"],
	["Left Alt that cannot be let go", "on=thumb,layer;deny=lift", "SC038", "lift(LAlt)"],
	["Left Alt before the layer", "on=thumb", "SC038", "native"],
	["Left Alt under a layer another key opened", "on=layer", "SC038", "native"]
], "key_world_nav_layer.ahk")
Test("navigation layer: its bindings load once and Left Alt leaves no Alt down (keyboard-windows)", _NLE_Entry)
