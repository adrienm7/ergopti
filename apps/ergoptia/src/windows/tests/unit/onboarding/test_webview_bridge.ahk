; tests/unit/onboarding/test_webview_bridge.ahk

; ==============================================================================
; MODULE: Onboarding WebView Bridge Tests
; DESCRIPTION:
; The messages the wizard page sends and the scripts the host sends back: which
; messages act, which are refused, and what the page receives. No web view is
; created; the not-ready queue is what the page would receive.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Saves the host globals, gives Body a fresh not-ready session, then restores.
_OBW_WithHost(Body) {
	global _OnbWeb_SessionEpoch, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue
	global _OnbWeb_Controller, _OnbWeb_WebView, _OnbWeb_MsgSub
	global _ob_gui, _ob_locale, _OB_ALTGR_PASSTHROUGH
	Saved := { epoch: _OnbWeb_SessionEpoch, reset: _OnbWeb_ResetDone, ready: _OnbWeb_Ready, queue: _OnbWeb_Queue,
		altgr: IsSet(_OB_ALTGR_PASSTHROUGH) ? [_OB_ALTGR_PASSTHROUGH] : [], gui: IsSet(_ob_gui) ? [_ob_gui] : [],
		locale: IsSet(_ob_locale) ? [_ob_locale] : [], paused: A_IsSuspended,
		controller: IsSet(_OnbWeb_Controller) ? [_OnbWeb_Controller] : [],
		view: IsSet(_OnbWeb_WebView) ? [_OnbWeb_WebView] : [], sub: IsSet(_OnbWeb_MsgSub) ? [_OnbWeb_MsgSub] : [] }
	try {
		Suspend(false)
		_OnbWeb_SessionEpoch += 1
		_OnbWeb_ResetDone := false, _OnbWeb_Ready := false, _OnbWeb_Queue := []
		_OnbWeb_Controller := unset, _OnbWeb_WebView := unset, _OnbWeb_MsgSub := unset
		_ob_gui := 0, _ob_locale := 'en', _OB_ALTGR_PASSTHROUGH := true
		Body.Call(_OnbWeb_SessionEpoch)
	} finally {
		Suspend(Saved.paused)
		; A deferred callback of this session must find it over.
		_OnbWeb_SessionEpoch += 1
		_OnbWeb_ResetDone := Saved.reset, _OnbWeb_Ready := Saved.ready, _OnbWeb_Queue := Saved.queue
		_OnbWeb_Controller := Saved.controller.Length ? Saved.controller[1] : unset
		_OnbWeb_WebView := Saved.view.Length ? Saved.view[1] : unset
		_OnbWeb_MsgSub := Saved.sub.Length ? Saved.sub[1] : unset
		_ob_gui := Saved.gui.Length ? Saved.gui[1] : unset
		_ob_locale := Saved.locale.Length ? Saved.locale[1] : unset
		_OB_ALTGR_PASSTHROUGH := Saved.altgr.Length ? Saved.altgr[1] : unset
		_OnbWeb_SessionEpoch := Saved.epoch + 2
	}
}

; Lets the bridge's deferred work run until Done() answers true.
_OBW_Await(Done) {
	Started := A_TickCount
	while !Done.Call() && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5) ; host-bound: the bridge's own SetTimer only fires while this thread sleeps
}

; Posts one page message to the bridge as WebView2 delivers it.
_OBW_Post(Epoch, Json) => _OnbWeb_OnWebMessage(Epoch, 0, { TryGetWebMessageAsString: (*) => Json })





; ================================
; ================================
; ======= 2/ Page messages =======
; ================================
; ================================

_OBW_PreviewMessage(Epoch) {
	global _OnbWeb_Queue, _ob_locale
	_OBW_Post(Epoch, '{"action":"previewLocale","locale":"fr"}')
	AssertEqual(1, _OnbWeb_Queue.Length)
	AssertTrue(InStr(_OnbWeb_Queue[1], 'window.applyStrings({locale:"fr",strings:{') == 1)
	AssertEqual('en', _ob_locale, 'a preview does not choose the language')
	_OBW_Post(Epoch, '{"action":"previewLocale","locale":"xx"}')
	_OBW_Post(Epoch, '{"action":"previewLocale"}')
	AssertEqual(1, _OnbWeb_Queue.Length, 'an unshipped locale sends nothing')
}
Test('onboarding bridge: a preview sends the strings of a shipped locale only', _OBW_WithHost.Bind(_OBW_PreviewMessage))

_OBW_LocaleSelected(Epoch) {
	global _ob_locale
	_OBW_Post(Epoch, '{"action":"localeSelected","locale":"xx"}')
	_OBW_Post(Epoch, '{"action":"localeSelected"}')
	AssertEqual('en', _ob_locale)
	_OBW_Post(Epoch, '{"action":"localeSelected","locale":"fr"}')
	AssertEqual('fr', _ob_locale)
}
Test('onboarding bridge: only a shipped locale is selected', _OBW_WithHost.Bind(_OBW_LocaleSelected))

_OBW_MetricsMessage(Epoch) {
	global _OnbWeb_Queue
	_OBW_Post(Epoch, '{"action":"resolveMetricsPath","config_dir":"D:\\Elsewhere"}')
	_OBW_Post(Epoch, '{"action":"resolveMetricsPath","config_dir":"D:\\Elsewhere","request":"7"}')
	AssertEqual(0, _OnbWeb_Queue.Length, 'a reply without a request number would be applied to the wrong folder')
	_OBW_Post(Epoch, '{"action":"resolveMetricsPath","config_dir":"D:\\Elsewhere","request":7}')
	AssertEqual(1, _OnbWeb_Queue.Length)
	AssertEqual('window.setMetricsPath({request:7,path:"D:/Elsewhere/metrics"})', _OnbWeb_Queue[1])
}
Test('onboarding bridge: the metrics path answers its request number', _OBW_WithHost.Bind(_OBW_MetricsMessage))

_OBW_LoadMessage(Epoch) {
	global _OnbWeb_Queue, _AhkSubDir
	Had := IsSet(_AhkSubDir) ? [_AhkSubDir] : []
	Folder := TestLongTemp() . '\ergopti-onboarding-bridge-' . A_ScriptHwnd . '-' . A_TickCount
	DirCreate(Folder)
	try {
		_AhkSubDir := ''
		AssertTrue(FSWriteDurable(Folder . '\config.toml', '[gestures]`nenabled = false`n'))
		Json := StrReplace(Folder, '\', '\\')
		_OBW_Post(Epoch, '{"action":"loadExistingConfig","config_dir":"' . Json . '","request":"3"}')
		_OBW_Post(Epoch, '{"action":"loadExistingConfig","config_dir":"' . Json . '"}')
		AssertEqual(0, _OnbWeb_Queue.Length)
		_OBW_Post(Epoch, '{"action":"loadExistingConfig","config_dir":"' . Json . '","request":3}')
		AssertEqual(0, _OnbWeb_Queue.Length, 'the read is deferred off the message callback')
		_OBW_Await(() => _OnbWeb_Queue.Length > 0)
		AssertEqual(1, _OnbWeb_Queue.Length)
		AssertEqual('window.applyCurrentValues({request:3,values:{"gestures.enabled":false}})', _OnbWeb_Queue[1])
		AssertEqual(1, _OnbWeb_LoadExistingConfig(Folder . '\none', 4), 'a folder without a file answers neutral')
		AssertEqual('window.applyCurrentValues({request:4,values:{}})', _OnbWeb_Queue[2])
		AssertEqual(0, _OnbWeb_LoadExistingConfig('relative', 5))
		AssertEqual(0, _OnbWeb_LoadExistingConfig(3, 5))
		AssertEqual(0, _OnbWeb_LoadExistingConfig(Folder, 5, Epoch + 1))
		AssertTrue(FSWriteDurable(Folder . '\config.toml', '[gestures]`nenabled = [`n'))
		AssertEqual(0, _OnbWeb_LoadExistingConfig(Folder, 6), 'a damaged file is never answered as neutral')
		AssertEqual(2, _OnbWeb_Queue.Length)
	} finally {
		_AhkSubDir := Had.Length ? Had[1] : unset
		DirDelete(Folder, true)
	}
}
Test('onboarding bridge: a chosen folder is read back under its request number', _OBW_WithHost.Bind(_OBW_LoadMessage))

_OBW_Ready(Epoch) {
	global _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_SessionEpoch
	Suspend(true)
	_OBW_Post(Epoch, '{"action":"previewLocale","locale":"fr"}')
	_OBW_Post(Epoch, '{"action":"localeSelected","locale":"fr"}')
	_OBW_Post(Epoch, '{"action":"resolveMetricsPath","config_dir":"D:\\E","request":1}')
	AssertEqual(0, _OnbWeb_Queue.Length, 'a paused driver does nothing the page asks')
	AssertFalse(_OnbWeb_Ready)
	_OnbWeb_Queue := ['queued();']
	; ready also defers the page's initialisation, which reads the driver's
	; configuration: retire the session before that deferred call can run.
	PreviousCritical := Critical('On')
	try {
		_OBW_Post(Epoch, '{"action":"ready"}')
		_OnbWeb_SessionEpoch += 1
	} finally Critical(PreviousCritical)
	AssertTrue(_OnbWeb_Ready, 'the page lifecycle is not paused')
	AssertEqual(0, _OnbWeb_Queue.Length, 'the queued scripts are released')
	Suspend(false)
}
Test('onboarding bridge: a paused driver only honours ready', _OBW_WithHost.Bind(_OBW_Ready))

_OBW_Ignored(Epoch) {
	global _OnbWeb_Queue, _OnbWeb_Ready, _ob_locale
	_OBW_Post(Epoch, 'not json')
	_OBW_Post(Epoch, '["ready"]')
	_OBW_Post(Epoch, '{"locale":"fr"}')
	_OBW_Post(Epoch, '{"action":"nothing","locale":"fr"}')
	_OnbWeb_OnWebMessage(Epoch, 0, { TryGetWebMessageAsString: _OBW_Throws })
	_OBW_Post(Epoch + 1, '{"action":"ready"}')
	_OBW_Post(Epoch + 1, '{"action":"localeSelected","locale":"fr"}')
	AssertFalse(_OnbWeb_Ready)
	AssertEqual(0, _OnbWeb_Queue.Length)
	AssertEqual('en', _ob_locale)
}
_OBW_Throws(*) {
	throw Error('not a string message')
}
Test('onboarding bridge: unreadable, unknown and stale messages change nothing', _OBW_WithHost.Bind(_OBW_Ignored))

_OBW_FinishMessage(Epoch) {
	Seen := []
	TestMsgBoxResponder((Text, *) => (Seen.Push(Text), 'OK'))
	try {
		_OBW_Post(Epoch, '{"action":"finish"}')
		_OBW_Post(Epoch, '{"action":"finish","answers":[]}')
		AssertEqual(0, Seen.Length, 'a finish without answers is dropped')
		_OBW_Post(Epoch, '{"action":"finish","answers":{"locale":"xx"}}')
		AssertEqual(0, Seen.Length, 'the commit is deferred off the message callback')
		_OBW_Await(() => Seen.Length > 0)
		AssertEqual(1, Seen.Length, 'only the finish that carries answers is validated')
		AssertContains(Seen[1], _Onboarding_Translate('en', 'onboarding.error.invalid_answers'))
	} finally TestMsgBoxResponder('')
}
Test('onboarding bridge: a finish message reaches validation on its own stack', _OBW_WithHost.Bind(_OBW_FinishMessage))





; ===============================
; ===============================
; ======= 3/ Script queue =======
; ===============================
; ===============================

_OBW_Queue(Epoch) {
	global _OnbWeb_Queue, _OnbWeb_Ready
	Loop 51
		AssertTrue(_OnbWeb_Eval('s(' . A_Index . ');', Epoch))
	AssertEqual(50, _OnbWeb_Queue.Length, 'the queue is bounded')
	AssertEqual('s(2);', _OnbWeb_Queue[1], 'the oldest script is dropped')
	AssertEqual('s(51);', _OnbWeb_Queue[50])
	AssertFalse(_OnbWeb_Eval('stale();', Epoch + 1))
	AssertFalse(_OnbWeb_FlushQueue(Epoch + 1))
	AssertEqual(50, _OnbWeb_Queue.Length)
	AssertFalse(_OnbWeb_Ready)
	AssertTrue(_OnbWeb_FlushQueue(Epoch))
	AssertTrue(_OnbWeb_Ready)
	AssertEqual(0, _OnbWeb_Queue.Length)
	_OnbWeb_Eval('later();')
	AssertEqual(1, _OnbWeb_Queue.Length, 'with no web view a script waits')
}
Test('onboarding bridge: scripts queue until ready, newest fifty kept', _OBW_WithHost.Bind(_OBW_Queue))

_OBW_ReadyView(Epoch) {
	global _OnbWeb_Queue, _OnbWeb_Ready, _OnbWeb_WebView
	Run := []
	_OnbWeb_WebView := { ExecuteScriptAsync: (this, Js) => (Run.Push(Js), { then: (*) => 0 }) }
	_OnbWeb_Queue := ['a();', 'b();']
	; A slow machine may let the timers run between two lines: hold them, so a
	; script counted here could only have run on this stack.
	PreviousCritical := Critical('On')
	try {
		_OnbWeb_FlushQueue(Epoch)
		_OnbWeb_Eval('c();', Epoch)
		AssertEqual(0, Run.Length, 'scripts run off the calling stack')
		AssertEqual(0, _OnbWeb_Queue.Length)
	} finally Critical(PreviousCritical)
	_OBW_Await(() => Run.Length >= 3)
	AssertEqual(3, Run.Length, 'every script reaches the web view once')
	for Js in ['a();', 'b();', 'c();'] {
		Seen := 0
		for Ran in Run
			Seen += Ran == Js
		AssertEqual(1, Seen, Js)
	}
	_OnbWeb_RunScript(Epoch + 1, 'stale();')
	AssertEqual(3, Run.Length)
}
Test('onboarding bridge: a ready page runs each script once, off the caller', _OBW_WithHost.Bind(_OBW_ReadyView))

_OBW_SafetyFlushReady(Epoch) {
	global _OnbWeb_Queue, _OnbWeb_Ready
	_OnbWeb_Ready := true, _OnbWeb_Queue := ['waiting();']
	_OnbWeb_SafetyFlush(Epoch)
	AssertEqual(1, _OnbWeb_Queue.Length, 'a page that answered is not initialised twice')
	AssertFalse(_OnbWeb_SafetyFlush(Epoch + 1))
}
Test('onboarding bridge: the safety flush does nothing after ready', _OBW_WithHost.Bind(_OBW_SafetyFlushReady))

_OBW_SessionCall(Epoch) {
	Ran := []
	AssertFalse(_OnbWeb_SessionCall(Epoch + 1, (V) => Ran.Push(V), 1))
	AssertEqual(0, Ran.Length)
	AssertTrue(_OnbWeb_SessionCall(Epoch, (V) => Ran.Push(V), 'x'))
	AssertEqual('x', Ran[1])
}
Test('onboarding bridge: a callback of an earlier session never runs', _OBW_WithHost.Bind(_OBW_SessionCall))
