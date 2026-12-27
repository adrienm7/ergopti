; tests/fixtures/keyboard/key_world_nav_layer.ahk

; ==============================================================================
; MODULE: What The Navigation Layer Starts With
; DESCRIPTION:
; Added to key_file_world.ahk for nav_layer.ahk, which acts as it is loaded.
;
; SETUP: on=thumb           Left Alt taps Backspace and holds the layer
; PRESSES: « loaded » tells what loading the file asked for.
; ==============================================================================

#Requires AutoHotkey v2.0

global NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL := 1234, _SharedDir := "shared", _ConfigDir := "config"
global KeyLoaded := []

KeyFileVariant("loaded", KeyFileAlways, KeyTellLoaded)
KeyTellLoaded(*) {
	KeyTrace("limit:" . A_MaxHotkeysPerInterval)
	for Call in KeyLoaded
		KeyTrace(Call)
}

NavLayer_Init(SharedDir, ConfigDir) => KeyLoaded.Push("bindings(" . SharedDir . "," . ConfigDir . ")")
_LAltIsBackspaceLayer() => KeyListed("on", "thumb")
