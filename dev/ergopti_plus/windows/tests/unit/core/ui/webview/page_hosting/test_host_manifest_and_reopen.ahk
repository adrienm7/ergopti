; tests/unit/core/ui/webview/page_hosting/test_host_manifest_and_reopen.ahk

; ==============================================================================
; MODULE: WebView Host Manifest and Reopen Tests
; DESCRIPTION:
; What the shared manifest gives a page window (size, address, caption) and
; what a missing or broken one leaves, whether an app is open, and that asking
; again brings its window forward.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\page_host_double.ahk





; =============================================
; =============================================
; ======= 1/ Manifest geometry and name =======
; =============================================
; =============================================

_HBCT_Size(Entry) {
	Size := ""
	_HBCT_With(Entry, Map(), (Host) => Size := Host._Geometry())
	return Size.w . "x" . Size.h . " " . Size.min_w . "x" . Size.min_h . " " . Size.maximized
}

_HBCT_GeometryDefaults() {
	AssertEqual("300x200 220x120 0", _HBCT_Size(_HBCT_Entry()))
	AssertEqual("600x400 600x400 0", _HBCT_Size(Map()), "an app without geometry")
	AssertEqual("600x400 600x400 0", _HBCT_Size("not an entry"))
	AssertEqual("600x400 600x400 0", _HBCT_Size(Map("width", "wide", "height", "high", "min_width", "x", "min_height", "y")))
	AssertEqual("310x210 310x210 0", _HBCT_Size(Map("width", 310, "height", 210)), "its smallest size is its size")
	AssertEqual("310x210 310x210 1", _HBCT_Size(Map("width", 310, "height", 210, "min_width", 900, "min_height", 900,
		"maximized", true)), "never larger than the window")
	AssertEqual("310x210 310x210 0", _HBCT_Size(Map("width", 310, "height", 210, "maximized", false)))
}
Test("page host: the geometry has defaults and bounds (host-build-contract)", _HBCT_GeometryDefaults)

; A window larger than the screen ends with its frame on the edges of the work area.
_HBCT_GeometryFitsTheScreen(Host) {
	Size := Host._Geometry()
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	Window := Gui("+Resize")
	try {
		Window.Show("Hide w" . Size.w . " h" . Size.h)
		Rect := Buffer(16, 0)
		DllCall("GetWindowRect", "Ptr", Window.Hwnd, "Ptr", Rect)
		W := NumGet(Rect, 8, "Int") - NumGet(Rect, 0, "Int"), H := NumGet(Rect, 12, "Int") - NumGet(Rect, 4, "Int")
		; Windows 10 pads each invisible border; a scale rounds down by one unit.
		Padding := 2 * SysGet(92), Unit := Ceil(A_ScreenDPI / 96)
		AssertTrue(W <= Right - Left + Padding && W >= Right - Left - Unit, "width " . W)
		AssertTrue(H <= Bottom - Top + Padding && H >= Bottom - Top - Unit, "height " . H)
	} finally Window.Destroy()
}
Test("page host: an oversized app fits the work area (host-build-contract)",
	(*) => _HBCT_With(Map("width", 90000, "height", 90000), Map(), _HBCT_GeometryFitsTheScreen))

_HBCT_NamesAndCaption() {
	Vhost := (Entry) => _HBCT_With(Entry, Map(), (Host) => Names.Push(Host._VhostName()))
	Names := []
	Vhost(_HBCT_Entry()), Vhost(Map()), Vhost(Map("vhost", ""))
	AssertEqual("page.custom,ergopti.private,ergopti.private", ArrayJoin(Names, ","))
	for Entry in [Map(), Map("title_key", "")] {
		Refused := ""
		try _HBCT_With(Entry, Map(), (Host) => Host._CaptionLabel())
		catch ValueError as Err
			Refused := Err.Extra
		AssertEqual("private", Refused, "a window without a title names its app")
	}
}
Test("page host: the address and the caption come from the manifest (host-build-contract)", _HBCT_NamesAndCaption)

_HBCT_AppGeometry() {
	Saved := WebViewHost._ManifestCache
	Refusal(AppId) {
		try WebViewHost.AppGeometry(AppId)
		catch ValueError as Err
			return Err.Message
		return ""
	}
	try {
		WebViewHost._ManifestCache := Map("good", Map("width", 1, "height", 2), "flat", "x", "narrow", Map("height", 2),
			"empty", Map("width", 5, "height", 0), "text", Map("width", "5", "height", 2))
		Size := WebViewHost.AppGeometry("good")
		AssertEqual("1x2", Size.w . "x" . Size.h)
		AssertEqual("An app geometry identifier is required.", Refusal(""))
		AssertEqual("An app geometry identifier is required.", Refusal(5))
		AssertEqual("Missing app geometry: absent.", Refusal("absent"))
		AssertEqual("Missing app geometry: flat.", Refusal("flat"))
		AssertEqual("Invalid app geometry narrow.width.", Refusal("narrow"))
		AssertEqual("Invalid app geometry empty.height.", Refusal("empty"))
		AssertEqual("Invalid app geometry text.width.", Refusal("text"))
		WebViewHost._ManifestCache := ""
		AssertEqual("480x440", WebViewHost.AppGeometry("update_check").w . "x" . WebViewHost.AppGeometry("update_check").h,
			"the shared manifest is read when first needed")
	} finally WebViewHost._ManifestCache := Saved
}
Test("page host: a required geometry has no fallback (host-build-contract)", _HBCT_AppGeometry)

_HBCT_ManifestFile() {
	global _SharedDir
	SavedDir := _SharedDir, SavedManifest := WebViewHost._ManifestCache
	Folder := A_Temp . "\ui_test_hbc_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	DirCreate(Folder . "\ui")
	Load(Text) {
		if (Text != "")
			FileOpen(Folder . "\ui\apps.manifest.json", "w", "UTF-8-RAW").Write(Text)
		Lines := []
		WebViewHost._ManifestCache := "stale"
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try WebViewHost._LoadManifest()
		finally LoggerClearTestSink()
		return Lines.Length ? Lines[1] : ""
	}
	try {
		_SharedDir := Folder
		AssertContains(Load(""), "apps.manifest.json not found")
		AssertEqual(0, WebViewHost._ManifestCache.Count, "a missing manifest is empty, not stale")
		AssertContains(Load("{ broken"), "Failed to parse apps.manifest.json")
		AssertEqual(0, WebViewHost._ManifestCache.Count)
		for Text in ["[]", "{}", '{"apps":5}'] {
			AssertEqual("", Load(Text))
			AssertEqual(0, WebViewHost._ManifestCache.Count)
		}
		AssertEqual("", Load('{"apps":{"one":{"width":7}}}'))
		AssertEqual(7, WebViewHost._ManifestCache["one"]["width"])
	} finally {
		_SharedDir := SavedDir, WebViewHost._ManifestCache := SavedManifest
		DirDelete(Folder, true)
	}
}
Test("page host: a missing or broken manifest is logged and empty (host-build-contract)", _HBCT_ManifestFile)





; ================================================
; ================================================
; ======= 2/ Reopening and script literals =======
; ================================================
; ================================================

_HBCT_OpenStates() {
	Saved := WebViewHost._Instances
	Host := WebViewHost()
	try {
		WebViewHost._Instances := Map("private", Host)
		AssertTrue(WebViewHost.IsOpen("private"))
		AssertFalse(WebViewHost.IsOpen("other"))
		Host.ResetDone := true
		AssertFalse(WebViewHost.IsOpen("private"), "a retired window is closed")
		Host.BuildActive := true
		AssertTrue(WebViewHost.IsOpen("private"), "one still opening is open")
	} finally WebViewHost._Instances := Saved
}
Test("page host: an app is open while a window lives or opens (host-build-contract)", _HBCT_OpenStates)

_HBCT_ReopenFocusesThePage(Existing) {
	global WebView2
	HadWebView2 := IsSet(WebView2)
	if !HadWebView2
		WebView2 := {}
	SavedIsWindow := _WMForegroundNative.GetOwnPropDesc("IsWindow")
	Presented := []
	_WMForegroundNative.DefineProp("IsWindow", {Call: (Native, Hwnd) => (Presented.Push(Hwnd), false)})
	try {
		WebViewHost._Instances["private"] := Existing
		Existing.Gui := {Hwnd: 4242, Destroy: (*) => 0}
		Existing.Controller := _HBCT_Controller(0, Existing.Log)
		AssertTrue(WebViewHost.TryOpen("private", Map()) == Existing, "the open window is reused")
		AssertEqual("4242", ArrayJoin(Presented, ","), "and brought forward")
		AssertEqual("focus 0", ArrayJoin(Existing.Log, ","))
		Existing.Opts := Map("NoActivate", true)
		WebViewHost.TryOpen("private", Map())
		AssertEqual(1, Existing.Log.Length, "a window that never activates keeps the keyboard where it is")
		AssertEqual(2, Presented.Length)
		Existing.BuildActive := true, Existing.CloseRequested := true
		AssertFalse(WebViewHost.TryOpen("private", Map()) == Existing, "a new window waits for the closing one")
		AssertEqual(2, Presented.Length, "a window being closed is not brought back")
		Existing.BuildActive := false, Existing.CloseRequested := false
	} finally {
		_WMForegroundNative.DefineProp("IsWindow", SavedIsWindow)
		if !HadWebView2
			WebView2 := unset
	}
}
Test("page host: reopening brings the open window forward (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_ReopenFocusesThePage))

_HBCT_ScriptLiterals() {
	AssertEqual('"a\"b\\c\n"', WebView_JsStr('a"b\c`n'))
	AssertEqual('"name":"a\"b"', WebView_Kv("name", 'a"b'))
}
Test("page host: a value is escaped for the page (host-build-contract)", _HBCT_ScriptLiterals)
