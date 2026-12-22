; core/ui/adapters/page_background.ahk

; ==============================================================================
; MODULE: Page Background Adapter
; DESCRIPTION:
; The colour a page's window shows until the page is drawn. The pages follow the
; system's light or dark appearance; a window that always started dark flashed
; before a light page.
;
; FEATURES & RATIONALE:
; 1. The same switch as the page: WebView2 answers prefers-color-scheme from the
;    apps' Personalize value read here.
; 2. The page's own colour, generated from the shared colour scale.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\_generated\page_background.ahk

/**
 * The page canvas in the system's appearance. Windows without the value (before
 * its dark mode) is light, as WebView2 has it.
 * @param {Func} Read (Key, Name, Default) => value, for a test; the registry otherwise.
 * @returns {String} "0xRRGGBB", as Gui.BackColor takes it.
 */
WebView_PageBackground(Read := RegRead) {
	Light := Read("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1)
	return PageBackgroundOf(Light = 0)
}
