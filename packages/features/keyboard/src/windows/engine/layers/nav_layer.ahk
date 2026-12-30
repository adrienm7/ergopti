; keyboard/engine/layers/nav_layer.ahk
; Requires: TextSender, keyboard/engine/layers/nav_layer_table.ahk

; ==============================================================================
; MODULE: Tap-Holds — Navigation Layer
; DESCRIPTION:
; The layer the configured hold key enters. What each key does there is data:
; the user's layers.toml in the configuration folder, registered at boot by
; keyboard/engine/layers/nav_layer_table.ahk as one hotkey per bound key under the
; LayerEnabled gate. Without a layers.toml nothing is bound and every key keeps
; its normal behavior while the layer is held; the app's own layer is
; common/layouts/data/layers.recommended.toml, which reaches layers.toml through the
; first-run wizard or "Restore recommended values".
;
; What stays here is the code no binding can express: how a hold key ENTERS the
; layer. The entry script creates the hotkeys of those fixes
; before the table's variants: AutoHotkey fires the earliest-created eligible
; variant, so each fix wins over whatever layers.toml binds on the same key.
; ==============================================================================

#Requires AutoHotkey v2.0

; Raise the per-interval hotkey limit once at load time so rapid wheel events
; never trigger the "too many hotkeys" warning before the first WheelUp/Down
; fires. Single-sourced from keyboard/engine/layers/nav_layer_helpers.ahk (loaded earlier, see
; Ergoptia.ahk's #Include order) so ActivateLayer/DisableLayer restore
; this exact same ceiling instead of drifting to a different hardcoded number.
A_MaxHotkeysPerInterval := NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL





; ==========================================
; ==========================================
; ======= 1/ Entering the layer ============
; ==========================================
; ==========================================

; ActivateLayer, DisableLayer, ResetNumberOfRepetitions, SetNumberOfRepetitions,
; and ActionLayer are defined in keyboard/engine/layers/nav_layer_helpers.ahk and loaded globally.

; Fix when LAlt triggers the layer
; Clear the orphaned physical Alt bit that can leave VSCode in multicursor mode,
; while preserving an Alt legitimately held by another synthetic gesture.
_NavLayerOnEnteringTheLayer(ThisHotkey) {
	if !TapHoldReleasePhysicalKey("LAlt")
		return
}





; ==========================================
; ==========================================
; ======= 2/ The layer's bindings ==========
; ==========================================
; ==========================================

; Registered here, at this file's #Include position: after the layout
; emulation and the shortcuts have created their own variants. None of those
; can compete with the layer — the emulation's plain remaps are global variants
; (always the lowest precedence) and its CapsLock layer excludes LayerEnabled.
NavLayer_Init(_SharedDir, _ConfigDir)

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
NavLayerHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => ( _LAltIsBackspaceLayer() and LayerEnabled ))
	Keys.Create("*SC038", _NavLayerOnEnteringTheLayer)
}
