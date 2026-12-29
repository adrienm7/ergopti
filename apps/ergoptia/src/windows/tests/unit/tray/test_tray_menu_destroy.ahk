; tests/unit/tray/test_tray_menu_destroy.ahk

; ==============================================================================
; MODULE: Tray Menu Destroy
; DESCRIPTION:
; The destroy port of tray/adapters/menu.ahk resets the tray to AutoHotkey's
; defaults. TraySetIcon() without a file changes nothing, so a destroyed tray
; kept the last custom icon; "*" restores the default one.
; ==============================================================================

#Requires AutoHotkey v2.0

_TME_DestroyRestoresTheDefaultIcon() {
	TraySetIcon("shell32.dll", 4)
	AssertTrue(A_IconFile != "", "control: a custom icon is drawn")
	TrayMenuDestroy()
	AssertEqual("", A_IconFile, "the destroyed tray shows the default icon again")
}
Test("tray menu destroy: destroy gives the tray its default icon back",
	(*) => _TMA_WithTray(_TME_DestroyRestoresTheDefaultIcon))
