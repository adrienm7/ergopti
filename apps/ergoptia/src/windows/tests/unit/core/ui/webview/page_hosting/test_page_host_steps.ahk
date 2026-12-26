; tests/unit/core/ui/webview/page_hosting/test_page_host_steps.ahk

; ==============================================================================
; MODULE: Host Of A Page
; DESCRIPTION:
; The browser every page shares, then the window of a page opened, heard, paused,
; resumed and closed (page_host_body.ahk). A line is what is given, the state of the
; host, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class PageHostPiece {
	static Asked := "exists(V:\64bit\WebView2Loader.dll) exists(S:\ui\apps.manifest.json) read(S:\ui\apps.manifest.json,UTF-8) exists(V:\64bit\WebView2Loader.dll) screen 2"
	static Whole := "messages pages map(ergopti.page,S:,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/ui/page/index.html?cb=NOW) fit(9) fill focus(0) timer(bound,-70) OK<page shown via WebView2.>"
	static Loaded := "track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/ui/page/index.html?cb=NOW) fit(9) fill focus(0) timer(bound,-70) OK<page shown via WebView2.>"
	static Shown := "go(https://ergopti.page/ui/page/index.html?cb=NOW) fit(9) fill focus(0) timer(bound,-70) OK<page shown via WebView2.>"
	static Settings := "setting(AreDevToolsEnabled=0) setting(AreDefaultContextMenusEnabled=0) setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0)"
	static Boot := "folder(TEMP\ergopti_wv_shared) T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,"
	static Wait := "watch browser wait for browser(15000) DONE<Shared WebView2 environment booted in N ms.>"
	static Look := "exists(S:\ui\apps.manifest.json) read(S:\ui\apps.manifest.json,UTF-8)"
	static Win := "Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(w700 h500 Center)"
	static Live := "window controller page heard followed timed"
	static Released := "timer(bound,0) released messages released pages close destroy"
	static Untitled := "raised WebViewHost: the manifest declares no title_key for this window."
	static Need := "E<The page cannot open: WebView2 is required ("
	static Box := "box(webview.required,common.error_title,Iconx)"
	static Idle := "env 0 open 0 waiting 0 |"
	static One := "queue 0 open 1 waiting 0 |"
}

; The browser every page shares.
_PageHost_Shared() {
	P := PageHostPiece
	return ["same browser", "1 " . P.Idle . " identity(11,{00000000-0000-0000-C000-000000000046}) identity(12,{00000000-0000-0000-C000-000000000046})",
		"same browser without identity1", "0 " . P.Idle . " identity(12,{00000000-0000-0000-C000-000000000046})",
		"same browser without identity2", "0 " . P.Idle,
		"same browser without identity1 raising", "0 " . P.Idle . " W<Browser identity query refused: no identity1.>",
		"same browser without identity2 raising", "0 " . P.Idle . " W<Browser identity query refused: no identity2.>",
		"another browser", "0 " . P.Idle . " identity(10,{00000000-0000-0000-C000-000000000046}) identity(20,{00000000-0000-0000-C000-000000000046})",
		"same item", "1 " . P.Idle,
		"another item", "0 " . P.Idle,
		"an item for a browser", "0 " . P.Idle,
		"a browser for an item", "0 " . P.Idle,
		"nothing for a browser", "0 " . P.Idle,
		"a browser for nothing", "0 " . P.Idle,
		"nothing twice", "0 " . P.Idle,
		"a browser gone", "0 " . P.Idle,
		"for a browser gone", "0 " . P.Idle,
		"forget documents", "- " . P.Idle . " T<Invalidating the retained browser document cache…> tools(Network.clearBrowserCache,{}) wait for tools(5000) DONE<Retained browser document cache invalidated.>",
		"forget documents without tools1", "- " . P.Idle . " wait for tools(5000) DONE<Retained browser document cache invalidated.>",
		"forget documents without wait for tools1", "- " . P.Idle . " DONE<Retained browser document cache invalidated.>",
		"forget documents without tools1 raising", "raised Error no tools1 | E<Browser document cache invalidation failed: no tools1.>",
		"forget documents without wait for tools1 raising", "raised Error no wait for tools1 | E<Browser document cache invalidation failed: no wait for tools1.>",
		"fit", "- " . P.Idle . " fit(9) fill",
		"fit without fit1", "- " . P.Idle . " fill",
		"fit without fill1", "- " . P.Idle,
		"fit without fit1 raising", "raised Error no fit1 |",
		"fit without fill1 raising", "raised Error no fill1 |",
		"take focus", "1 " . P.Idle . " focus(0)",
		"take focus without focus1", "1 " . P.Idle,
		"take focus without focus1 raising", "0 " . P.Idle . " E<The page could not take the keyboard focus: no focus1.>",
		"text", '"a""k":"v" ' . P.Idle,
		"shared browser", "E1 env E1 open 0 waiting 0 | " . P.Boot . "L) " . P.Wait,
		"shared browser without folder1", "E1 env E1 open 0 waiting 0 | T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,L) " . P.Wait,
		"shared browser without boot1", "E1 env E1 open 0 waiting 0 | " . P.Wait,
		"shared browser without watch browser1", "E1 env E1 open 0 waiting 0 | wait for browser(15000) DONE<Shared WebView2 environment booted in N ms.>",
		"shared browser without wait for browser1", "0 " . P.Idle . " DONE<Shared WebView2 environment booted in N ms.>",
		"shared browser without folder1 raising", "E1 env E1 open 0 waiting 0 | W<Shared WebView2 profile directory could not be created: no folder1.> T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,L) " . P.Wait,
		"shared browser without boot1 raising", "raised Error no boot1 |",
		"shared browser without watch browser1 raising", "raised Error no watch browser1 |",
		"shared browser without wait for browser1 raising", "raised Error no wait for browser1 | E<Shared WebView2 environment boot failed after N ms: no wait for browser1.>",
		"shared browser twice", "E1 env E1 open 0 waiting 0 | " . P.Boot . "L) " . P.Wait,
		"shared browser given", "E1 env E1 open 0 waiting 0 | folder(TEMP\ergopti_wv_shared) T<Booting the shared WebView2 environment…> given(0,TEMP\ergopti_wv_shared,,L) watch other wait for other(15000) DONE<Shared WebView2 environment booted in N ms.>",
		"shared browser retired", "raised Error Shared browser ownership has retired |",
		"shared browser retired once there", "raised Error Shared browser ownership has retired | " . P.Boot . "L) " . P.Wait,
		"shared browser begun", "E1 env 0 booting awaited behind open 0 waiting 0 | wait for browser(15000)",
		"shared browser begun without wait for browser1", "0 env 0 booting awaited behind open 0 waiting 0 |",
		"shared browser begun without wait for browser1 raising", "raised Error no wait for browser1 |",
		"shared browser begun, asked twice", "raised Error WebView shared environment is still initializing |",
		"shared browser begun for a page", "raised Error WebView shared environment is still initializing |",
		"shared browser begun, not there yet", "raised Error WebView shared environment is still initializing |",
		"shared browser begun, seen by the waiting", "1 env 0 booting awaited behind open 0 waiting 0 | wait for browser(15000)",
		"a boot refused", "settled " . P.Idle,
		"a boot refused once retired", "settled " . P.Idle,
		"a boot refused, another one awaited", "settled env 0 booting awaited behind open 0 waiting 0 |",
		"a boot there", "settled env E9 open 0 waiting 0 |",
		"a boot there once retired", "settled " . P.Idle,
		"a boot there, another one awaited", "settled env 0 booting awaited behind open 0 waiting 0 |",
		"a boot that ends while waited for", "E2 env E2 open 0 waiting 0 | " . P.Boot . "L) " . P.Wait,
		"a boot that fails while waited for", "0 " . P.Idle . " " . P.Boot . "L) " . P.Wait,
		"a boot that ends after its time", "E2 env E2 open 0 waiting 0 | " . P.Boot . "L) watch browser wait for browser(15000) E<Shared WebView2 environment boot failed after N ms: late.>"]
}

; What the declaration says of a window.
_PageHost_Declared() {
	P := PageHostPiece
	return ["size", "700x500 " . P.Idle . " " . P.Look,
		"size without exists1", "raised ValueError Missing app geometry: page. | W<apps.manifest.json not found at S:\ui\apps.manifest.json — geometry will be missing.>",
		"size without read1", "raised ValueError Missing app geometry: page. | W<Failed to parse apps.manifest.json: Expected a String but got an Integer.>",
		"size without exists1 raising", "raised Error no exists1 |",
		"size without read1 raising", "raised ValueError Missing app geometry: page. | W<Failed to parse apps.manifest.json: no read1>",
		"size twice", "700x500 " . P.Idle . " " . P.Look,
		"size of nothing", "raised ValueError An app geometry identifier is required. |",
		"size of a number", "raised ValueError An app geometry identifier is required. |",
		"size of another", "raised ValueError Missing app geometry: other. | " . P.Look,
		"size, a broken height", "raised ValueError Invalid app geometry page.height. | " . P.Look,
		"window, a broken height", "1x1.5 at least 1x1.5 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, a height of one", "1x1 " . P.Idle . " " . P.Look,
		"window, a height of one", "1x1 at least 1x1 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, a list", "raised ValueError Missing app geometry: page. | " . P.Look,
		"window, a list", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, a list of pages", "raised ValueError Missing app geometry: page. | " . P.Look,
		"window, a list of pages", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, a page that is a text", "raised ValueError Missing app geometry: page. | " . P.Look,
		"window, a page that is a text", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, a width of nothing", "raised ValueError Invalid app geometry page.width. | " . P.Look,
		"window, a width of nothing", "0x5 at least 0x5 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, broken", "raised ValueError Missing app geometry: page. | " . P.Look . " W<Failed to parse apps.manifest.json: JSON: expected string key at position 2.>",
		"window, broken", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " W<Failed to parse apps.manifest.json: JSON: expected string key at position 2.> screen 2",
		"size, no height", "raised ValueError Invalid app geometry page.height. | " . P.Look,
		"window, no height", "5x400 at least 5x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, no pages", "raised ValueError Missing app geometry: page. | " . P.Look,
		"window, no pages", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"size, no width", "raised ValueError Invalid app geometry page.width. | " . P.Look,
		"window, no width", "600x5 at least 600x5 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window", "700x500 at least 300x200 0 ergopti.page page.title env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window on a dense screen", "445x357 at least 300x200 0 ergopti.page page.title env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window titled", "700x500 at least 300x200 0 ergopti.page mine env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window on a small screen", "290x165 at least 290x165 0 ergopti.page page.title env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, a least size above", "300x200 at least 300x200 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, its own name", "600x400 at least 600x400 0 mine k env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, no least size", "300x200 at least 300x200 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, no name", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, not whole screen", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, whole screen", "600x400 at least 600x400 1 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2",
		"window, words for sizes", "600x400 at least 600x400 0 ergopti.page " . P.Untitled . " env 0 host 0 queue 0 open 0 waiting 0 | " . P.Look . " screen 2"]
}

; A page opened.
_PageHost_Open1() {
	P := PageHostPiece
	return ["open", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without exists1", "- " . P.Idle . " " . P.Need . "WebView2Loader.dll is missing).> " . P.Box,
		"open without exists2", "raised ValueError WebViewHost: the manifest declares no title_key for this window. at WebViewHost.Prototype._CaptionLabel [page] | W<apps.manifest.json not found at S:\ui\apps.manifest.json — geometry will be missing.> exists(V:\64bit\WebView2Loader.dll) screen 2",
		"open without read1", "raised ValueError WebViewHost: the manifest declares no title_key for this window. at WebViewHost.Prototype._CaptionLabel [page] | W<Failed to parse apps.manifest.json: Expected a String but got an Integer.> exists(V:\64bit\WebView2Loader.dll) screen 2",
		"open without exists3", "- " . P.Idle . " W<WebView2 unavailable for 'page'.>",
		"open without window1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without dress1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without add1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " event(Close) event(Size) show(w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without event1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " event(Size) show(w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without event2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " show(w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without show1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without folder1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without boot1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without watch browser1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " wait for browser(15000) DONE<Shared WebView2 environment booted in N ms.> controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without wait for browser1", "WebViewHost env 0 host 1 " . P.Live . " " . P.One . " DONE<Shared WebView2 environment booted in N ms.> controller(8,none,0) core settings " . P.Settings . " " . P.Whole,
		"open without controller1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " core settings " . P.Settings . " " . P.Whole,
		"open without core1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " settings " . P.Settings . " " . P.Whole,
		"open without settings1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Settings . " " . P.Whole,
		"open without setting1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(AreDefaultContextMenusEnabled=0) setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) " . P.Whole,
		"open without setting2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) " . P.Whole,
		"open without setting3", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) " . P.Whole,
		"open without setting4", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(IsSwipeNavigationEnabled=0) " . P.Whole,
		"open without setting5", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without messages1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " pages map(ergopti.page,S:,1) " . P.Loaded,
		"open without pages1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(ergopti.page,S:,1) " . P.Loaded,
		"open without map1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Loaded,
		"open without track1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) " . P.Shown,
		"open without seed1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Shown,
		"open without go1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without fit1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fill focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without fill1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without focus1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-70) OK<page shown via WebView2.>",
		"open without timer1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " OK<page shown via WebView2.>",
		"open without exists1 raising", "raised Error no exists1 |",
		"open without exists2 raising", "raised Error no exists2 |",
		"open without read1 raising", "raised ValueError WebViewHost: the manifest declares no title_key for this window. at WebViewHost.Prototype._CaptionLabel [page] | W<Failed to parse apps.manifest.json: no read1> exists(V:\64bit\WebView2Loader.dll) screen 2",
		"open without exists3 raising", "raised Error no exists3 |",
		"open without window1 raising", "raised Error no window1 |",
		"open without dress1 raising", "raised Error no dress1 | destroy",
		"open without add1 raising", "raised Error no add1 | destroy",
		"open without event1 raising", "raised Error no event1 | destroy",
		"open without event2 raising", "raised Error no event2 | destroy",
		"open without show1 raising", "raised Error no show1 | destroy",
		"open without folder1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " W<Shared WebView2 profile directory could not be created: no folder1.> T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without boot1 raising", "- " . P.Idle . " " . P.Need . "no boot1).> " . P.Box . " destroy",
		"open without watch browser1 raising", "- " . P.Idle . " " . P.Need . "no watch browser1).> " . P.Box . " destroy",
		"open without wait for browser1 raising", "- env 0 booting awaited open 0 waiting 0 | E<Shared WebView2 environment boot failed after N ms: no wait for browser1.> " . P.Need . "no wait for browser1).> " . P.Box . " destroy",
		"open without controller1 raising", "- env E1 open 0 waiting 0 | " . P.Need . "no controller1).> " . P.Box . " destroy",
		"open without core1 raising", "raised Error no core1 | close destroy",
		"open without settings1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without setting1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without setting2 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without setting3 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without setting4 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without setting5 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Whole,
		"open without messages1 raising", "raised Error no messages1 | close destroy",
		"open without pages1 raising", "raised Error no pages1 | released messages close destroy",
		"open without map1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Loaded,
		"open without track1 raising", "raised Error no track1 | released messages released pages close destroy",
		"open without seed1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Shown,
		"open without go1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without fit1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without fill1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " focus(0) timer(bound,-70) OK<page shown via WebView2.>",
		"open without focus1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " E<The page could not take the keyboard focus: no focus1.> timer(bound,-70) OK<page shown via WebView2.>",
		"open without timer1 raising", "raised Error no timer1 | " . P.Released,
		"open in a corner", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " place 300x200 window(+Resize +MinSize300x200,page.title) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w300 h200,) event(Close) event(Size) show(w300 h200 x3 y4) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open whole screen", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize600x400,k) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w600 h400,) event(Close) event(Size) show(w600 h400 Center Maximize) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open without seed", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) " . P.Shown,
		"open with seed", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open, other pages unknown", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole]
}

; A page opened.
_PageHost_Open2() {
	P := PageHostPiece
	return ["open, no language", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='en';reading;) " . P.Shown,
		"open while a page of the others closes it", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) hide released messages released pages close destroy",
		"open while the last page of the others closes it", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h2,p2,1) hide released messages released pages close destroy",
		"open several", "WebViewHost env E1 host 1 " . P.Live . " queue 0 open 0 waiting 0 | " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open, no browser", "- " . P.Idle . " exists(V:\64bit\WebView2Loader.dll) " . P.Need . "the WebView2 Runtime is below 87.0.664.8).> box(webview.runtime_too_old,common.error_title,Iconx)",
		"open, no browser in the end", "raised ValueError WebViewHost: the manifest declares no title_key for this window. at WebViewHost.Prototype._CaptionLabel [page] | exists(V:\64bit\WebView2Loader.dll) exists(S:\ui\apps.manifest.json) W<apps.manifest.json not found at S:\ui\apps.manifest.json — geometry will be missing.> exists(V:\64bit\WebView2Loader.dll) screen 2"]
}

; A page opened with every wish.
_PageHost_OpenFull() {
	P := PageHostPiece
	return ["open in full", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize9x8,mine) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without exists1", "- " . P.Idle . " " . P.Need . "WebView2Loader.dll is missing).> " . P.Box,
		"open in full without exists2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " W<apps.manifest.json not found at S:\ui\apps.manifest.json — geometry will be missing.> exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize9x8,mine) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w600 h400,) event(Close) event(Size) show(NoActivate w600 h400 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without read1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " W<Failed to parse apps.manifest.json: Expected a String but got an Integer.> exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize9x8,mine) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w600 h400,) event(Close) event(Size) show(NoActivate w600 h400 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without exists3", "- " . P.Idle . " W<WebView2 unavailable for 'page'.>",
		"open in full without window1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without dress1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without add1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " event(Close) event(Size) show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without event1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " event(Size) show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without event2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " show(NoActivate w700 h500 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without show1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without folder1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without boot1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without watch browser1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " wait for browser(15000) DONE<Shared WebView2 environment booted in N ms.> controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without wait for browser1", "WebViewHost env 0 host 1 " . P.Live . " " . P.One . " DONE<Shared WebView2 environment booted in N ms.> controller(8,none,0) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without controller1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without core1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without settings1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(AreDefaultContextMenusEnabled=0) setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting3", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting4", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " setting(IsSwipeNavigationEnabled=0) messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting5", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without messages1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without pages1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without map1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without map2", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without map3", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without track1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without seed1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without go1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without fit1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without fill1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without timer1", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " OK<page shown via WebView2.>",
		"open in full without exists1 raising", "raised Error no exists1 |",
		"open in full without exists2 raising", "raised Error no exists2 |",
		"open in full without read1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " W<Failed to parse apps.manifest.json: no read1> exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize9x8,mine) Hwnd=7 dress MarginX=0 MarginY=0 add(Text,x0 y0 w600 h400,) event(Close) event(Size) show(NoActivate w600 h400 Center) " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without exists3 raising", "raised Error no exists3 |",
		"open in full without window1 raising", "raised Error no window1 |",
		"open in full without dress1 raising", "raised Error no dress1 | destroy",
		"open in full without add1 raising", "raised Error no add1 | destroy",
		"open in full without event1 raising", "raised Error no event1 | destroy",
		"open in full without event2 raising", "raised Error no event2 | destroy",
		"open in full without show1 raising", "raised Error no show1 | destroy",
		"open in full without folder1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " W<Shared WebView2 profile directory could not be created: no folder1.> T<Booting the shared WebView2 environment…> boot(0,TEMP\ergopti_wv_shared,,V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without boot1 raising", "- " . P.Idle . " " . P.Need . "no boot1).> " . P.Box . " destroy",
		"open in full without watch browser1 raising", "- " . P.Idle . " " . P.Need . "no watch browser1).> " . P.Box . " destroy",
		"open in full without wait for browser1 raising", "- env 0 booting awaited open 0 waiting 0 | E<Shared WebView2 environment boot failed after N ms: no wait for browser1.> " . P.Need . "no wait for browser1).> " . P.Box . " destroy",
		"open in full without controller1 raising", "- env E1 open 0 waiting 0 | " . P.Need . "no controller1).> " . P.Box . " destroy",
		"open in full without core1 raising", "raised Error no core1 | close destroy",
		"open in full without settings1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting2 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting3 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting4 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without setting5 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " messages pages map(ergopti.page,S:,1) map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without messages1 raising", "raised Error no messages1 | close destroy",
		"open in full without pages1 raising", "raised Error no pages1 | released messages close destroy",
		"open in full without map1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(h1,p1,1) map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without map2 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " map(h4,p4,1) track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without map3 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " track seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without track1 raising", "raised Error no track1 | released messages released pages close destroy",
		"open in full without seed1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " go(https://ergopti.page/x.html?cb=NOW) fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without go1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without fit1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without fill1 raising", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-70) OK<page shown via WebView2.>",
		"open in full without timer1 raising", "raised Error no timer1 | " . P.Released]
}

; A page closed while it opens.
_PageHost_Meanwhile() {
	P := PageHostPiece
	return ["open, closed meanwhile", "WebViewHost env E1 host 1 " . P.Live . " " . P.One . " " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open, closed meanwhile, Closing during dress1", "WebViewHost env 0 host 3 closing over queue 0 open 0 waiting 0 | hide MarginX=0 MarginY=0 add(Text,x0 y0 w700 h500,) event(Close) event(Size) show(w700 h500 Center) destroy",
		"open, closed meanwhile, Closing during add1", "WebViewHost env 0 host 3 closing over queue 0 open 0 waiting 0 | hide event(Close) event(Size) show(w700 h500 Center) destroy",
		"open, closed meanwhile, Closing during event1", "WebViewHost env 0 host 3 closing over queue 0 open 0 waiting 0 | hide event(Size) show(w700 h500 Center) destroy",
		"open, closed meanwhile, Closing during event2", "WebViewHost env 0 host 3 closing over queue 0 open 0 waiting 0 | hide show(w700 h500 Center) destroy",
		"open, closed meanwhile, Closing during show1", "WebViewHost env 0 host 3 closing over queue 0 open 0 waiting 0 | hide destroy",
		"open, closed meanwhile, Closing during controller1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide close destroy",
		"open, closed meanwhile, Closing during core1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide close destroy",
		"open, closed meanwhile, Closing during settings1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide " . P.Settings . " close destroy",
		"open, closed meanwhile, Closing during setting1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide setting(AreDefaultContextMenusEnabled=0) setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) close destroy",
		"open, closed meanwhile, Closing during setting2", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide setting(IsStatusBarEnabled=0) setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) close destroy",
		"open, closed meanwhile, Closing during setting3", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide setting(AreBrowserAcceleratorKeysEnabled=0) setting(IsSwipeNavigationEnabled=0) close destroy",
		"open, closed meanwhile, Closing during setting4", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide setting(IsSwipeNavigationEnabled=0) close destroy",
		"open, closed meanwhile, Closing during setting5", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide close destroy",
		"open, closed meanwhile, Closing during messages1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages close destroy",
		"open, closed meanwhile, Closing during pages1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during map1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during track1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide seed(window.__i18n_base='https://ergopti.page/core/i18n/data/locales/';window._i18n_locale='fr';reading;) released messages released pages close destroy",
		"open, closed meanwhile, Closing during seed1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during go1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during fit1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide fill released messages released pages close destroy",
		"open, closed meanwhile, Closing during fill1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during focus1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide released messages released pages close destroy",
		"open, closed meanwhile, Closing during timer1", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | hide OK<page shown via WebView2.> " . P.Released,
		"open, closed while its browser is refused", "WebViewHost env E1 host 3 closing over queue 0 open 0 waiting 0 | " . P.Asked . " window(+Resize +MinSize300x200,page.title) " . P.Win . " " . P.Boot . "V:\64bit\WebView2Loader.dll) " . P.Wait . " controller(8,none,E1) hide destroy"]
}

; A page opened again.
_PageHost_Again() {
	P := PageHostPiece
	return ["open again", "WebViewHost same env E1 host 1 " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll) present focus(0)",
		"open again without exists1", "- another env E1 open 1 waiting 0 | " . P.Need . "WebView2Loader.dll is missing).> " . P.Box,
		"open again without present1", "WebViewHost same env E1 host 1 " . P.Live . " " . P.One . " focus(0)",
		"open again without focus1", "WebViewHost same env E1 host 1 " . P.Live . " " . P.One,
		"open again without exists1 raising", "raised Error no exists1 |",
		"open again without present1 raising", "raised Error no present1 |",
		"open again without focus1 raising", "WebViewHost same env E1 host 1 " . P.Live . " " . P.One . " E<The page could not take the keyboard focus: no focus1.>",
		"open again without focus", "WebViewHost same env E1 host 1 " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll) present",
		"open again, several", "WebViewHost another env E1 host 1 " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll) exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize300x200,page.title) " . P.Win . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open again while closing", "WebViewHost another env E1 host 1 " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll) exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize300x200,page.title) " . P.Win . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open again while built", "WebViewHost same env E1 host 1 building closing " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll)",
		"open again once over", "WebViewHost another env E1 host 1 " . P.Live . " " . P.One . " exists(V:\64bit\WebView2Loader.dll) exists(V:\64bit\WebView2Loader.dll) screen 2 window(+Resize +MinSize300x200,page.title) " . P.Win . " controller(8,none,E1) core settings " . P.Settings . " " . P.Whole,
		"open again without its window", "WebViewHost same env E1 host 1 controller page heard followed timed " . P.One . " exists(V:\64bit\WebView2Loader.dll)",
		"open again without its page", "WebViewHost same env E1 host 1 window page heard followed timed " . P.One . " exists(V:\64bit\WebView2Loader.dll) present",
		"build twice", "raised Error WebViewHost cannot build an active or retired host. |",
		"build once over", "raised Error WebViewHost cannot build an active or retired host. | " . P.Released,
		"is open", "1 env E1 host 1 " . P.Live . " " . P.One,
		"is open, another", "0 env E1 host 1 " . P.Live . " " . P.One,
		"is open once over", "0 env E1 host 1 over " . P.Live . " " . P.One,
		"is open while built", "1 env E1 host 1 building over " . P.Live . " " . P.One]
}

; What a page says.
_PageHost_Hearing() {
	P := PageHostPiece
	return ["hear", "ticks - env E1 host 1 " . P.Live . " " . P.One . " message timer(bound,-1) heard 1 1",
		"hear without message1", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear without timer1", "ticks - env E1 host 1 " . P.Live . " " . P.One . " heard 1 1",
		"hear without message1 raising", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear without timer1 raising", "raised Error no timer1 |",
		"hear ready", "ticks - env E1 host 1 ready told " . P.Live . " " . P.One . " message timer(bound,-1) greeted 1",
		"hear ready without message1", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear ready without timer1", "ticks - env E1 host 1 ready told " . P.Live . " " . P.One . " greeted 1",
		"hear ready without message1 raising", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear ready without timer1 raising", "raised Error no timer1 |",
		"hear a text", "ticks env E1 host 1 " . P.Live . " " . P.One . " message",
		"hear a broken text", "ticks env E1 host 1 " . P.Live . " " . P.One . " message",
		"hear nothing asked", "ticks env E1 host 1 " . P.Live . " " . P.One . " message",
		"hear ready, nobody asked", "ticks env E1 host 1 ready told " . P.Live . " " . P.One . " message",
		"hear exact numbers", "ticks - env E1 host 1 " . P.Live . " " . P.One . " message timer(bound,-1)",
		"hear a message while closing", "ticks env E1 host 1 closing " . P.Live . " " . P.One,
		"hear a message while closing, awake", "ticks env E1 host 1 closing " . P.Live . " " . P.One,
		"hear ready while closing", "ticks env E1 host 1 closing " . P.Live . " " . P.One,
		"hear ready while closing, awake", "ticks env E1 host 1 closing " . P.Live . " " . P.One,
		"hear a message while over", "ticks env E1 host 1 over " . P.Live . " " . P.One,
		"hear a message while over, awake", "ticks env E1 host 1 over " . P.Live . " " . P.One,
		"hear ready while over", "ticks env E1 host 1 over " . P.Live . " " . P.One,
		"hear ready while over, awake", "ticks env E1 host 1 over " . P.Live . " " . P.One,
		"hear a message while paused", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear a message while paused, awake", "ticks - env E1 host 1 " . P.Live . " " . P.One . " message timer(bound,-1) heard 1 1",
		"hear ready while paused", "ticks env E1 host 1 " . P.Live . " " . P.One,
		"hear ready while paused, awake", "ticks - env E1 host 1 ready told " . P.Live . " " . P.One . " message timer(bound,-1) greeted 1",
		"page there", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script greeted 1",
		"page there without timer1", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " timer(bound,-1) run(early) watch script greeted 1",
		"page there without timer2", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " run(early) watch script greeted 1",
		"page there without run1", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " watch script greeted 1",
		"page there without watch script1", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " greeted 1",
		"page there without timer1 raising", "raised Error no timer1 |",
		"page there without timer2 raising", "raised Error no timer2 |",
		"page there without run1 raising", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " E<WebViewHost.page: script operation failed (phase=native, script_length=5, error_type=Error, code=0).> greeted 1",
		"page there without watch script1 raising", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " E<WebViewHost.page: script operation failed (phase=native, script_length=5, error_type=Error, code=0).> greeted 1",
		"page there twice", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script greeted 1",
		"heard once closing", "ticks - env E1 host 1 closing " . P.Live . " " . P.One . " timer(bound,-1)",
		"page there while closing", "ticks env E1 host 1 closing " . P.Live . " queue 1 open 1 waiting 0 |",
		"page there, then closing", "ticks - - env E1 host 1 closing ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1)",
		"page there while closing, awake", "ticks env E1 host 1 closing " . P.Live . " queue 1 open 1 waiting 0 |",
		"heard once opened anew", "ticks - env E1 host 2 " . P.Live . " " . P.One . " timer(bound,-1)",
		"page there while opened anew", "ticks - - env E1 host 2 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script greeted 1",
		"page there, then opened anew", "ticks - - env E1 host 2 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script",
		"page there while opened anew, awake", "ticks - - env E1 host 2 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script greeted 1",
		"heard once over", "ticks - env E1 host 1 over " . P.Live . " " . P.One . " timer(bound,-1)",
		"page there while over", "ticks env E1 host 1 over " . P.Live . " queue 1 open 1 waiting 0 |",
		"page there, then over", "ticks - - env E1 host 1 over ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1)",
		"page there while over, awake", "ticks env E1 host 1 over " . P.Live . " queue 1 open 1 waiting 0 |",
		"heard once paused", "ticks - env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-1)",
		"page there while paused", "ticks - env E1 host 1 told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1)",
		"page there, then paused", "ticks - - env E1 host 1 ready told " . P.Live . " queue 0 open 1 waiting 1 | timer(bound,-1) timer(bound,-1)",
		"page there while paused, awake", "ticks - - env E1 host 1 ready told " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(early) watch script greeted 1"]
}

; What waits for the resume.
_PageHost_Paused() {
	P := PageHostPiece
	return ["resume", "ticks - env E1 host 1 ready told " . P.Live . " queue 1 open 1 waiting 0 | timer(bound,-1) timer(bound,-1)! resumed 1 greeted 1",
		"resume twice", "ticks env E1 host 1 ready told " . P.Live . " queue 1 open 1 waiting 0 | timer(bound,-1) timer(bound,-1)! resumed 1 greeted 1 resumed 1",
		"resume while paused", "0 env E1 host 1 told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1)",
		"resume nobody", "ticks env E1 host 1 told " . P.Live . " queue 1 open 1 waiting 0 | resumed 1",
		"resume, armed already", "ticks - env E1 host 1 ready told " . P.Live . " queue 1 open 1 waiting 0 | timer(bound,-1) timer(bound,-1)! resumed 1 resumed 1 greeted 1",
		"resume, paused again", "ticks - env E1 host 1 ready told " . P.Live . " queue 1 open 1 waiting 0 | timer(bound,-1) timer(bound,-1)! resumed 1 timer(bound,-1)! resumed 1 greeted 1",
		"resume refused by the timer", "- ticks - - ticks env E1 host 1 ready told " . P.Live . " queue 1 open 1 waiting 0 | timer(bound,-1) timer(bound,-1)! greeted 1",
		"resume while closing", "ticks env E1 host 1 closing told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) resumed 1",
		"resume, then closing", "ticks - env E1 host 1 closing told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) timer(bound,-1)! resumed 1",
		"resume while opened anew", "ticks env E1 host 2 told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) resumed 1",
		"resume, then opened anew", "ticks - env E1 host 2 told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) timer(bound,-1)! resumed 1",
		"resume while over", "ticks env E1 host 1 over told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) resumed 1",
		"resume, then over", "ticks - env E1 host 1 over told " . P.Live . " queue 1 open 1 waiting 1 | timer(bound,-1) timer(bound,-1)! resumed 1",
		"ready of another opening", "- env E1 host 1 " . P.Live . " queue 0 open 1 waiting 1 |",
		"ready held twice", "0 env E1 host 1 told " . P.Live . " queue 0 open 1 waiting 1 |",
		"ready held for another opening", "1 env E1 host 1 told " . P.Live . " queue 0 open 1 waiting 1 |",
		"ready held, never told", "- env E1 host 1 " . P.Live . " " . P.One,
		"ready held, nobody asked", "- env E1 host 1 told " . P.Live . " " . P.One]
}

; The scripts given to a page.
_PageHost_Scripts() {
	P := PageHostPiece
	return ["run", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " timer(bound,-1) run(js) watch script",
		"run without timer1", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " run(js) watch script",
		"run without run1", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " watch script",
		"run without watch script1", "ticks - env E1 host 1 ready " . P.Live . " " . P.One,
		"run without timer1 raising", "raised Error no timer1 |",
		"run without run1 raising", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " E<WebViewHost.page: script operation failed (phase=native, script_length=2, error_type=Error, code=0).>",
		"run without watch script1 raising", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " E<WebViewHost.page: script operation failed (phase=native, script_length=2, error_type=Error, code=0).>",
		"ask", "1 ticks - - env E1 host 1 ready " . P.Live . " " . P.One . ' timer(bound,-1) run(js) watch script D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"ask without timer1", "1 ticks - - env E1 host 1 ready " . P.Live . " " . P.One . ' run(js) watch script D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"ask without run1", "1 ticks - - env E1 host 1 ready " . P.Live . " " . P.One . ' watch script D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"ask without watch script1", "1 ticks - - env E1 host 1 ready " . P.Live . " " . P.One . ' D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"ask without timer1 raising", "raised Error no timer1 |",
		"ask without run1 raising", "1 ticks - env E1 host 1 ready " . P.Live . " " . P.One . " E<WebViewHost.page: script operation failed (phase=native, script_length=2, error_type=Error, code=0).> answer(0,-)",
		"ask without watch script1 raising", "1 ticks - - env E1 host 1 ready " . P.Live . " " . P.One . ' E<WebViewHost.page: script operation failed (phase=native, script_length=2, error_type=Error, code=0).> answer(0,-) D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"ask nobody", "raised TypeError A WebView script result needs a callback |",
		"run while closing", "ticks env E1 host 1 closing ready " . P.Live . " " . P.One,
		"ask while closing", "0 ticks env E1 host 1 closing ready " . P.Live . " " . P.One . " answer(0,-)",
		"run, then closing", "ticks - env E1 host 1 closing ready " . P.Live . " " . P.One . " timer(bound,-1)",
		"ask, then closing", "1 ticks - env E1 host 1 closing ready " . P.Live . " " . P.One . " timer(bound,-1) answer(0,-)",
		"run while cut", "ticks env E1 host 1 ready window controller heard followed timed queue 1 open 1 waiting 0 |",
		"ask while cut", "0 ticks env E1 host 1 ready window controller heard followed timed " . P.One . " answer(0,-)",
		"run, then cut", "ticks - env E1 host 1 ready window controller heard followed timed " . P.One . " timer(bound,-1)",
		"ask, then cut", "1 ticks - env E1 host 1 ready window controller heard followed timed " . P.One . " timer(bound,-1) answer(0,-)",
		"run while early", "ticks env E1 host 1 " . P.Live . " queue 1 open 1 waiting 0 |",
		"ask while early", "0 ticks env E1 host 1 " . P.Live . " " . P.One . " answer(0,-)",
		"run, then early", "ticks - env E1 host 1 " . P.Live . " " . P.One . " timer(bound,-1) run(js) watch script",
		"ask, then early", "1 ticks - - env E1 host 1 " . P.Live . " " . P.One . ' timer(bound,-1) run(js) watch script D<WebViewHost.page: native script call completed (script_length=2).> answer(1,"r")',
		"run while over", "ticks env E1 host 1 over ready " . P.Live . " " . P.One,
		"ask while over", "0 ticks env E1 host 1 over ready " . P.Live . " " . P.One . " answer(0,-)",
		"run, then over", "ticks - env E1 host 1 over ready " . P.Live . " " . P.One . " timer(bound,-1)",
		"ask, then over", "1 ticks - env E1 host 1 over ready " . P.Live . " " . P.One . " timer(bound,-1) answer(0,-)",
		"run while paused", "ticks env E1 host 1 ready " . P.Live . " " . P.One,
		"ask while paused", "0 ticks env E1 host 1 ready " . P.Live . " " . P.One . " answer(0,-)",
		"run, then paused", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " timer(bound,-1)",
		"ask, then paused", "1 ticks - env E1 host 1 ready " . P.Live . " " . P.One . " timer(bound,-1) answer(0,-)",
		"many scripts", "n1 to n200 env E1 host 1 " . P.Live . " queue 200 open 1 waiting 0 |",
		"too many scripts", "n2 to n201 env E1 host 1 " . P.Live . " queue 200 open 1 waiting 0 |",
		"flush", "ticks - - env E1 host 1 ready " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1) run(a) watch script run(b) watch script",
		"late", "ticks - env E1 host 1 ready " . P.Live . " " . P.One . " W<page: page did not signal ready within timeout — flushing.> timer(bound,-1) run(a) watch script",
		"late once ready", "ticks env E1 host 1 ready " . P.Live . " queue 1 open 1 waiting 0 |",
		"flush while closing", "ticks env E1 host 1 closing " . P.Live . " queue 2 open 1 waiting 0 |",
		"late while closing", "ticks env E1 host 1 closing " . P.Live . " queue 1 open 1 waiting 0 |",
		"flush while cut", "ticks env E1 host 1 ready window controller heard followed timed " . P.One,
		"late while cut", "ticks env E1 host 1 ready window controller heard followed timed " . P.One . " W<page: page did not signal ready within timeout — flushing.>",
		"flush while over", "ticks env E1 host 1 over " . P.Live . " queue 2 open 1 waiting 0 |",
		"late while over", "ticks env E1 host 1 over " . P.Live . " queue 1 open 1 waiting 0 |",
		"flush while paused", "ticks - - env E1 host 1 ready " . P.Live . " " . P.One . " timer(bound,-1) timer(bound,-1)",
		"late while paused", "ticks env E1 host 1 " . P.Live . " queue 1 open 1 waiting 0 |"]
}

; A window resized, then closed.
_PageHost_Closing() {
	P := PageHostPiece
	return ["resize", "- env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill",
		"resize without fit1", "- env E1 host 1 " . P.Live . " " . P.One . " fill",
		"resize without fill1", "- env E1 host 1 " . P.Live . " " . P.One,
		"resize without fit1 raising", "- env E1 host 1 " . P.Live . " " . P.One,
		"resize without fill1 raising", "- env E1 host 1 " . P.Live . " " . P.One,
		"resize to nothing", "- env E1 host 1 " . P.Live . " " . P.One,
		"resize whole screen", "- env E1 host 1 " . P.Live . " " . P.One . " fit(9) fill",
		"resize without page", "- env E1 host 1 window page heard followed timed " . P.One,
		"resize while closing", "- env E1 host 1 closing " . P.Live . " " . P.One,
		"resize while over", "- env E1 host 1 over " . P.Live . " " . P.One,
		"resize while paused", "- env E1 host 1 " . P.Live . " " . P.One,
		"close", "1 env E1 host 2 over queue 0 open 0 waiting 0 | " . P.Released . " told closed",
		"close without timer1", "1 env E1 host 2 over queue 0 open 0 waiting 0 | released messages released pages close destroy told closed",
		"close without close1", "1 env E1 host 2 over queue 0 open 0 waiting 0 | destroy told closed",
		"close without destroy1", "1 env E1 host 2 over queue 0 open 0 waiting 0 | told closed",
		"close without told closed1", "1 env E1 host 2 over queue 0 open 0 waiting 0 |",
		"close without timer1 raising", "1 env E1 host 2 over queue 0 open 0 waiting 0 | released messages released pages close destroy told closed",
		"close without close1 raising", "1 env E1 host 2 over queue 0 open 0 waiting 0 | destroy told closed",
		"close without destroy1 raising", "1 env E1 host 2 over queue 0 open 0 waiting 0 | told closed",
		"close without told closed1 raising", "raised Error no told closed1 |",
		"close untold", "1 env E1 host 2 over queue 0 open 0 waiting 0 | " . P.Released,
		"close twice", "1 env E1 host 2 over queue 0 open 0 waiting 0 | " . P.Released . " told closed",
		"close without window", "1 env E1 host 2 over queue 0 open 0 waiting 0 | timer(bound,0) released messages released pages close told closed",
		"close, another one opened", "1 env E1 host 2 over " . P.One . " " . P.Released . " told closed",
		"close, never known", "1 env E1 host 2 over queue 0 open 0 waiting 0 | " . P.Released . " told closed",
		"close while built", "1 env E1 host 2 building closing " . P.Live . " " . P.One . " hide",
		"close while built and closing", "1 env E1 host 1 building closing " . P.Live . " " . P.One . " hide",
		"close while built, no window", "1 env E1 host 2 building closing controller page heard followed timed " . P.One,
		"close while held", "1 env E1 host 2 over queue 0 open 0 waiting 0 | timer(bound,-1) " . P.Released . " told closed",
		"reset", "- env E1 host 2 over window " . P.One . " timer(bound,0) released messages released pages close",
		"reset keeping the page", "- env E1 host 2 over window " . P.One . " timer(bound,0) released messages released pages",
		"reset, timed out", "- env E1 host 2 over window " . P.One . " released messages released pages close",
		"reset without page", "- env E1 host 2 over window " . P.One . " timer(bound,0) released messages released pages"]
}

_PageHost_All() {
	Expected := _PageHost_Shared()
	Expected.Push(_PageHost_Declared()*)
	Expected.Push(_PageHost_Open1()*)
	Expected.Push(_PageHost_Open2()*)
	Expected.Push(_PageHost_OpenFull()*)
	Expected.Push(_PageHost_Meanwhile()*)
	Expected.Push(_PageHost_Again()*)
	Expected.Push(_PageHost_Hearing()*)
	Expected.Push(_PageHost_Paused()*)
	Expected.Push(_PageHost_Scripts()*)
	Expected.Push(_PageHost_Closing()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\page_host_body.ahk"))
}
Test("page host: a page opens once, says what it is told, and leaves nothing behind when it closes (page-host-steps)", _PageHost_All)
