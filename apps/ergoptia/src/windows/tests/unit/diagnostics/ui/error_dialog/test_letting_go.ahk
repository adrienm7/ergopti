; tests/unit/diagnostics/ui/error_dialog/test_letting_go.ahk

; ==============================================================================
; MODULE: Error Window Letting Go Tests
; DESCRIPTION:
; What an open error window keeps, and in which order a closed one lets go of its
; page, its browser and itself.
; ==============================================================================

#Requires AutoHotkey v2.0

; A part of the window that tells when nothing holds it any more.
class _EDLO_Part {
	__New(Gone) {
		this.Gone := Gone
	}
	__Delete() {
		(this.Gone).Call()
	}
}





; =====================================
; =====================================
; ======= 1/ What The Page Says =======
; =====================================
; =====================================

_EDLO_Listening() {
	Gone := [], Listen := (*) => _EDLO_Part((*) => Gone.Push(!!A_IsCritical))
	Opened := _EDST_Open(, Map("listen", Listen))
	AssertEqual(0, Gone.Length, "an open window hears its page")
	_ErrorDialog_CloseWindow()
	AssertEqual("0|", _CWL_Join(Gone), "a closed one does not")
	for Look in [25, 28] {
		Gone := [], Steps := 0
		Made := _EDST_Open(Look, Map("listen", (*) => _EDLO_Part((*) => (Gone.Push(!!A_IsCritical), Steps.Push("unheard")))
			, "report", (*) => (Steps := [], Map())))
		AssertEqual("0|", _CWL_Join(Gone), "closed at look " . Look . ", its page is let go outside the held part")
	}
}
Test("error window: its page is heard until it is closed (error-letting-listening)", _EDX_Isolated.Bind(_EDLO_Listening))

_EDLO_Locale() {
	global _I18nLocale
	Saved := _I18nLocale, Boot := ""
	try {
		_I18nLocale := unset
		Made := _EDST_Open()
	} finally _I18nLocale := Saved
	for Step in Made.Steps
		Boot .= InStr(Step, "view.AddScript") ? Step : ""
	AssertContains(Boot, "window._i18n_locale='en';")
}
Test("error window: the page is in English while no language is chosen (error-letting-locale)",
	_EDX_Isolated.Bind(_EDLO_Locale))

_EDLO_Early() {
	global _ED_ResetDone, _ED_WindowEpoch
	Sent := []
	_ED_ResetDone := false
	_LXO_With(WebView_RunScriptAsync, (*) => Sent.Push(1), () => _ErrorDialog_Send(_ED_WindowEpoch, "{}"))
	AssertEqual(0, Sent.Length)
}
Test("error window: nothing is sent to a page that is not there yet (error-letting-early)", _EDX_Isolated.Bind(_EDLO_Early))





; =====================================================
; =====================================================
; ======= 2/ Refused Or Resized While It Closes =======
; =====================================================
; =====================================================

_EDLO_Refused() {
	Broken := () => (_ErrorDialog_CloseWindow(), _CWRU_Throw("late"))
	Made := _EDST_Open(, Map("create", Broken))
	AssertEqual(false, !!Made.Opened)
	AssertFalse(InStr(_CWL_Join(Made.Steps), "announce"), "an error the user closed does not come back")
	Made := _EDST_Open(, Map("create", _CWRU_Throw.Bind("refused")))
	AssertContains(_CWL_Join(Made.Steps), "create 7|?|window.Hide()|announce refused|")
}
Test("error window: an empty window never stands behind the message box (error-letting-refused)",
	_EDX_Isolated.Bind(_EDLO_Refused))

_EDLO_Resized() {
	global _ED_ResetDone, _ED_WindowEpoch, _ED_Gui, _ED_Controller
	Steps := []
	Size(OnItem, OnMove) {
		Steps.Length := 0
		Content := { Move: (Self, X, Y, Width, Height) => (Steps.Push("moved " . Width . "x" . Height), OnMove.Call()) }
		Window := {}
		Window.DefineProp("__Item", { get: (Self, Name) => (OnItem.Call(), Content) })
		_ED_ResetDone := false, _ED_Gui := Window, _ED_Controller := { Fill: (*) => Steps.Push("filled") }
		_ErrorDialog_OnSize(_ED_WindowEpoch, Window, 0, 30, 20)
		return _CWL_Join(Steps)
	}
	Replaced := () => _ED_WindowEpoch += 1
	Nothing := () => 0
	AssertEqual("moved 30x20|filled|", Size(Nothing, Nothing))
	AssertEqual("", Size(Replaced, Nothing), "closed before its page is moved")
	AssertEqual("moved 30x20|", Size(Nothing, Replaced), "the window that replaced it is left alone")
}
Test("error window: closed while it is resized it goes no further (error-letting-resized)",
	_EDX_Isolated.Bind(_EDLO_Resized))





; ==========================================
; ==========================================
; ======= 3/ The Order Of Letting Go =======
; ==========================================
; ==========================================

; A window ready to be let go, that tells each step.
_EDLO_Host(Steps, Name) {
	Window := { Destroy: (*) => Steps.Push(Name . " destroyed") }
	Controller := { Close: (*) => Steps.Push(Name . " browser closed") }
	return { Building: false, Closing: false, Window: Window, Controller: Controller, Subscription: 0,
		WebView: _EDLO_Part((*) => Steps.Push(Name . " view gone")) }
}

_EDLO_Order() {
	global _ED_RetiredHosts
	Steps := [], _ED_RetiredHosts := []
	Busy := _EDLO_Host(Steps, "busy"), Ready := _EDLO_Host(Steps, "ready"), Busy.Building := true
	for Host in [Busy, Ready, Ready]
		_ErrorDialog_QueueHost(Host)
	AssertEqual(2, _ED_RetiredHosts.Length, "each window waits once")
	AssertFalse(_ErrorDialog_RetireHosts(), "one is still opening")
	AssertEqual("ready browser closed|ready view gone|ready destroyed|", _CWL_Join(Steps))
	AssertTrue(_ED_RetiredHosts.Length == 1 && _ED_RetiredHosts[1] == Busy, "the one still opening is kept")
}
Test("error window: the browser goes before its window (error-letting-order)", _EDX_Isolated.Bind(_EDLO_Order))

_EDLO_Again() {
	global _ED_RetiredHosts
	Steps := [], Host := _EDLO_Host(Steps, "it"), _ED_RetiredHosts := [Host]
	Whole := Host.Window.Destroy
	Host.Window.Destroy := _CWRU_Throw.Bind("busy")
	AssertFalse(_ErrorDialog_RetireHosts())
	Host.Window.Destroy := Whole
	AssertTrue(_ErrorDialog_RetireHosts(), "the second try ends it")
	AssertEqual("it browser closed|it view gone|it destroyed|", _CWL_Join(Steps), "the browser is closed once")
	AssertEqual(0, _ED_RetiredHosts.Length)
}
Test("error window: a window that would not go is let go at the next try (error-letting-again)",
	_EDX_Isolated.Bind(_EDLO_Again))

_EDLO_Closed() {
	global _ED_ResetDone, _ED_WebView, _ED_PendingRecord
	Steps := [], Record := Map("module", "m")
	_ED_ResetDone := false, _ED_PendingRecord := Record
	_ED_WebView := _EDLO_Part((*) => Steps.Push("view gone"))
	_ErrorDialog_CloseWindow()
	AssertEqual("view gone|", _CWL_Join(Steps), "nothing keeps the page of a closed window")
	AssertFalse(_ErrorDialog_TakePending(Record), "nor the error it was about to show")
}
Test("error window: closing it forgets its page and its error (error-letting-closed)", _EDX_Isolated.Bind(_EDLO_Closed))

_EDLO_Nested() {
	global _ED_RetiredHosts
	Steps := [], First := _EDLO_Host(Steps, "first"), Second := _EDLO_Host(Steps, "second")
	First.Controller.Close := (*) => _ErrorDialog_RetireHosts()
	_ED_RetiredHosts := [First, Second]
	AssertTrue(_ErrorDialog_RetireHosts())
	AssertEqual("second browser closed|second view gone|second destroyed|first view gone|first destroyed|", _CWL_Join(Steps),
		"a window let go meanwhile is not let go twice")
	AssertEqual(0, _ED_RetiredHosts.Length)
}
Test("error window: letting go of one while another goes ends both once (error-letting-nested)",
	_EDX_Isolated.Bind(_EDLO_Nested))
