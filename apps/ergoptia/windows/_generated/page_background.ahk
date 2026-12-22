; _generated/page_background.ahk
; AUTO-GENERATED from _shared/core/ui/data/web_theme_scale.toml.
; DO NOT EDIT BY HAND: run `npm run gen` to refresh.
#Requires AutoHotkey v2.0

; The canvas of the app's pages, as Gui.BackColor takes it.
; @param {Boolean} Dark The appearance.
; @returns {String} "0xRRGGBB".
PageBackgroundOf(Dark) {
	return Dark ? "0x1c1e21" : "0xffffff"
}
