; tests/unit/core/ui/webview/page_hosting/test_page_host_untouched.ahk

; ==============================================================================
; MODULE: Host Of A Page, As Loaded
; DESCRIPTION:
; The first browser of a process, before any test replaced its state: where it
; lives, how long a page waits for it, and that a refused or slow start leaves
; the next page free to ask (page_host_untouched_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_PHU_FirstBrowser() {
	Boot := "boot(0,TEMP\ergopti_wv_shared,,L)"
	AssertChildReport([
		"first browser, refused", "raised Error no | " . Boot,
		"next browser, too slow", "raised IndexError Invalid index. at Array.Prototype.__Item.Get [1] | " . Boot
			. " wait for browser(15000) refused WebView shared environment is still initializing"
			. " E<Shared WebView2 environment boot failed after N ms: Invalid index..>",
		"browser of the warm-up", "Pending E1 | " . Boot . " wait for browser(15000)",
		"forget documents", "forgotten | wait for tools(5000)",
		"take focus", "1 | focus(0)",
		"size of a page", "700x500 |"
	], TestReportOfChild("fixtures\core\ui\page_host_untouched_body.ahk"))
}
Test("page host: the first browser of a process starts free, in its one folder (page-host-untouched)", _PHU_FirstBrowser)
