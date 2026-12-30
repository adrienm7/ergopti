; tests/unit/core/ui/webview/page_hosting/test_runtime_availability_reasons.ahk

; ==============================================================================
; MODULE: WebView Runtime Availability Reason Tests
; DESCRIPTION:
; Which WebView2 version is read from the registry, and why a window is refused
; for each missing part. The registry is read under a client key of this test's
; own, deleted at the end.
; ==============================================================================

#Requires AutoHotkey v2.0

_RAR_VersionFromTheRegistry() {
	global WEBVIEW_RUNTIME_CLIENT
	Saved := WEBVIEW_RUNTIME_CLIENT
	WEBVIEW_RUNTIME_CLIENT := "RuntimeProbe_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	Key := "HKCU\Software\" . WEBVIEW_RUNTIME_CLIENT
	try {
		AssertEqual("", WebView_RuntimeVersion(), "no runtime installed")
		RegWrite("0.0.0.0", "REG_SZ", Key, "pv")
		AssertEqual("", WebView_RuntimeVersion(), "an uninstalled runtime leaves zeros")
		RegWrite("141.0.3537.71", "REG_SZ", Key, "pv")
		AssertEqual("141.0.3537.71", WebView_RuntimeVersion(), "a runtime installed for this user")
		AssertFalse(WebView_RuntimeIsRefused(), "a current runtime is read and admitted")
		RegWrite("86.0.1.0", "REG_SZ", Key, "pv")
		AssertTrue(WebView_RuntimeIsRefused(), "an old one is read and refused")
		AssertContains(WebView_RecoveryText(), "86.0.1.0", "the message names the version found")
		RegWrite("87.0.664.8", "REG_SZ", Key, "pv")
		AssertEqual(t("webview.required"), WebView_RecoveryText(), "the oldest supported one is not too old")
	} finally {
		WEBVIEW_RUNTIME_CLIENT := Saved
		try RegDeleteKey(Key)
	}
}
Test("webview runtime: its version is read from its own key (runtime-availability-reasons)", _RAR_VersionFromTheRegistry)

_RAR_EachReason() {
	global WebView2, _VendorDir
	HadWebView2 := IsSet(WebView2)
	Saved := HadWebView2 ? WebView2 : 0, SavedVendor := _VendorDir
	try {
		WebView2 := unset
		AssertEqual("the WebView2 binding is not loaded", WebView_UnavailableReason(() => "141.0.0.0"))
		WebView2 := {}
		AssertEqual("", WebView_UnavailableReason(() => "141.0.0.0"), "every part is there")
		AssertTrue(WebView_RequireAvailable("probe window", () => "141.0.0.0") == true)
		AssertEqual("the WebView2 Runtime is below 87.0.664.8", WebView_UnavailableReason(() => "86.9.9.9"))
		_VendorDir := A_Temp . "\ui_test_no_vendor"
		AssertEqual("WebView2Loader.dll is missing", WebView_UnavailableReason(() => "141.0.0.0"))
		_VendorDir := unset
		AssertEqual("WebView2Loader.dll is missing", WebView_UnavailableReason(() => "141.0.0.0"), "before the boot found it")
	} finally {
		_VendorDir := SavedVendor
		if HadWebView2
			WebView2 := Saved
		else
			WebView2 := unset
	}
}
Test("webview runtime: each missing part has its reason (runtime-availability-reasons)", _RAR_EachReason)
