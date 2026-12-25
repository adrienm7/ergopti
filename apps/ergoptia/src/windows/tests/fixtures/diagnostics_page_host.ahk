; tests/fixtures/diagnostics_page_host.ahk

; ==============================================================================
; MODULE: Diagnostics Page Host Fixture
; DESCRIPTION:
; One open diagnostics page with a recording web view, controller and window.
; The host's globals are restored after each case; no browser is involved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Replaces the Call of each function while Body runs.
; @param Stubs {Array} Pairs [Func, Callback]; the callback gets the call's own arguments.
; @param Body {Func}
_HCPW_WithStubs(Stubs, Body) {
	Installed := []
	try {
		for Pair in Stubs {
			Pair[1].DefineProp("Call", {Call: _HCPW_Forward.Bind(Pair[2])})
			Installed.Push(Pair[1])
		}
		return Body.Call()
	} finally {
		for Target in Installed
			Target.DeleteProp("Call")
	}
}

_HCPW_Forward(Callback, This, Args*) {
	return Callback.Call(Args*)
}

; Records what the host submits to the page and does to the native view.
class _HCPW_View {
	__New() {
		this.Scripts := [], this.Settings := {}, this.Calls := [], this.Subscribed := 0
	}
	ExecuteScriptAsync(Script) {
		this.Scripts.Push(Script)
		return {onSettled: (*) => 0}
	}
	WebMessageReceived(Callback) {
		this.Subscribed := Callback
		return {}
	}
	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Calls.Push("boot-script")
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) {
		this.Calls.Push("map " . Host . " " . Folder . " " . Access)
	}
	Navigate(Url) {
		this.Calls.Push("navigate"), this.Url := Url
	}
}

class _HCPW_Controller {
	__New(View) {
		this.CoreWebView2 := View, this.IsVisible := false, this.Fills := 0, this.Closed := 0
	}
	Fill() {
		this.Fills += 1
	}
	Close() {
		this.Closed += 1
	}
}

class _HCPW_Window {
	__New() {
		this.Hwnd := A_ScriptHwnd, this.ContentCtl := {Hwnd: A_ScriptHwnd}, this.Calls := []
	}
	Show(Options := "") {
		this.Calls.Push("show")
	}
	Hide() {
		this.Calls.Push("hide")
	}
	Destroy() {
		this.Calls.Push("destroy")
	}
}

; Runs Body(Page) with one open diagnostics page of epoch 61 and restores the
; host's state. Page: View, Controller, Window, Session, Lines (the log).
_HCPW_Page(Body) {
	global _HC_Gui, _HC_Controller, _HC_WebView, _HC_MsgSub, _HC_WindowEpoch, _HC_Session, _HC_ResetDone
	global _HC_Opening, _HC_Retiring, _HC_PendingOpen, _HC_CloseDuringOpen, _HC_RequestSerial, _HC_PendingSerial
	global _HC_ProbeRun, _HC_ReuseKey, _HC_OpenStarted, _HC_Collection, _HC_WindowlessEffects
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_REPEAT_ENABLED
	if _HC_ProbeRun || _HC_Session is Map
		throw Error("A foreign diagnostics session is active.")
	Saved := Map()
	for Name in ["_HC_Gui", "_HC_Controller", "_HC_WebView", "_HC_MsgSub", "_HC_WindowEpoch", "_HC_Session",
		"_HC_ResetDone", "_HC_Opening", "_HC_Retiring", "_HC_PendingOpen", "_HC_CloseDuringOpen", "_HC_RequestSerial",
		"_HC_PendingSerial", "_HC_ReuseKey", "_HC_OpenStarted", "_HC_Collection", "_HC_WindowlessEffects",
		"_LOGGER_TEST_SINK", "_LOGGER_INFO_ENABLED", "_LOGGER_REPEAT_ENABLED"]
		Saved[Name] := IsSet(%Name%) ? {Value: %Name%} : 0
	View := _HCPW_View()
	Page := {View: View, Controller: _HCPW_Controller(View), Window: _HCPW_Window(), Lines: []}
	Page.Session := Map("epoch", 61, "page_url", "https://diagnostics.invalid/?epoch=61", "extensive", false, "detailed", false,
		"snapshot", Map("driver", "windows", "generated_at", "2026-12-01T10:00:00Z", "export_revision", 4,
			"probes", Map(), "sections", Map("paths", Map(), "network", Map())))
	try {
		_LOGGER_INFO_ENABLED := true, _LOGGER_REPEAT_ENABLED := false
		LoggerSetTestSink((Line) => Page.Lines.Push(Line))
		_HC_Gui := Page.Window, _HC_Controller := Page.Controller, _HC_WebView := View, _HC_MsgSub := {}
		_HC_WindowEpoch := 61, _HC_Session := Page.Session, _HC_ResetDone := false, _HC_Collection := 0
		_HC_Opening := false, _HC_Retiring := false, _HC_PendingOpen := false, _HC_CloseDuringOpen := false
		_HC_RequestSerial := 10, _HC_PendingSerial := 0
		Body.Call(Page)
	} finally {
		HealthCheck_CancelProbes()
		for Name, Entry in Saved
			%Name% := IsObject(Entry) ? Entry.Value : unset
	}
}

; The message one submitted script hands to the page, as raw JSON.
_HCPW_Json(Script) {
	Marker := ")window.receiveDiagnostics("
	At := InStr(Script, Marker, true)
	AssertTrue(At > 0 && SubStr(Script, -1) == ")", "the script calls the page's receiver")
	Start := At + StrLen(Marker)
	return SubStr(Script, Start, StrLen(Script) - Start)
}

_HCPW_HasLine(Lines, Level, Needle) {
	for Line in Lines
		if InStr(Line, "[" . Level . "]", true) && InStr(Line, Needle, true)
			return true
	return false
}
