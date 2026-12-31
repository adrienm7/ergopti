; tests/fixtures/onboarding/webview_page_body.ahk

; What the wizard's page asks and what it receives, over passive ports.
#Include %A_LineFile%\..\webview_ports.ahk

_WVP.picked := "D:\Chosen"
global _WVB_FLAG := Chr(0x1F1EB) . Chr(0x1F1F7)
DirCreate(_SharedDir . "\core\i18n\data\locales")
DirCreate(_ImgDir . "\flags")
FileAppend('{"_meta.flag":"' . _WVB_FLAG . '","title":"Été {@app}"}', _SharedDir . "\core\i18n\data\locales\fr.json", "UTF-8-RAW")
FileAppend("png", _ImgDir . "\flags\fr.png")

_Onboarding_StartGestureAuto(OnDone) {
	_WVP.done := OnDone
	_WVP_Did("registers")
	return _WVP.registered
}
GestureShowManualTutorialDialog() => _WVP_Did("tutorial")
Ui_DirSelect(Root, Options, Prompt, Title, Owner) {
	_WVP_Did("picks", Root . " " . Options . " <" . Prompt . "> <" . Title . "> " . Owner)
	return _WVP.picked
}
NotifyPausedRefusal(What) => _WVP_Did("paused", What)
ConfigTransitionNormalizeConfigDir(Path) => RegExMatch(Path, "^[A-Za-z]:\\") ? Path : false
OnboardingImportRequest_AroundCommit(Wanted, CommitFn) {
	_WVP_Say("import " . Wanted)
	return CommitFn.Call()
}
_Onboarding_Commit(Locale, Folder, Rows, Keys, Teardown) {
	_WVP_Did("commits", Locale . " <" . Folder . "> rows=" . Rows.Length . " keys=" . Keys[1]
		. " teardown=" . (Teardown == _OnbWeb_Reset))
	return 1
}

; What waits for the page, in order.
_WVB_Sent(Label) {
	global _OnbWeb_Queue
	Text := ""
	for Js in _OnbWeb_Queue
		Text .= " " . Js
	_OnbWeb_Queue := []
	_WVP_Say(Label . ":" . (Text == "" ? " nothing sent" : Text))
}
_WVB_Post(Json) {
	global _OnbWeb_SessionEpoch
	_OnbWeb_OnWebMessage(_OnbWeb_SessionEpoch, 0, { TryGetWebMessageAsString: (*) => Json })
}
; Another wizard takes over at a named moment.
_WVB_Replace(Moment) {
	_WVP.on[Moment] := Replaced
	Replaced() {
		global _OnbWeb_SessionEpoch += 1
	}
}

; Every message of the page, with the work each one defers.
_WVB_Messages() {
	_WVP.registered := false
	for Message in ['"previewLocale","locale":"fr"', '"localeSelected","locale":"de"',
		'"resolveMetricsPath","config_dir":"D:\\M","request":1', '"resolveMetricsPath","request":2',
		'"resolveMetricsPath"', '"loadExistingConfig","config_dir":"D:\\L","request":3', '"loadExistingConfig","request":4',
		'"loadExistingConfig"', '"pickConfigDir","current":"C:\\Now"', '"pickConfigDir"',
		'"setReadingPreference","name":"nothing","value":"big"',
		'"setReadingPreference"', '"setReadingPreference","name":"font"', '"setReadingPreference","name":"font","value":"big"', '"registerGesturesAuto"', '"registerGesturesManual"',
		'"finish"', '"finish","answers":{"locale":"fr","config_dir":"D:\\F","operations":[1,2],"import_now":1}', '"nothing","answers":{}', '"ready"'] {
		_WVB_Post('{"action":' . Message . '}')
		_WVP_RunTimers()
		_WVB_Sent(StrSplit(Message, ",")[1])
	}
	_WVP_Say("language=" . _ob_locale)
}

_WVB_Suspended() {
	Suspend(true)
	_WVB_Post('{"action":"previewLocale","locale":"fr"}')
	_WVB_Post('{"locale":"fr"}')
	; Not a message of the page: nobody asked for anything.
	_WVB_Post('["finish"]')
	_WVB_Post('3')
	_WVB_Sent("paused")
	_WVP_Say("picks=" . _OnbWeb_PickConfigDir("C:\Now"))
	_WVP_Say("auto=" . _OnbWeb_RegisterGesturesAuto() . " manual=" . _OnbWeb_RegisterGesturesManual(_OnbWeb_SessionEpoch))
	_OnbWeb_GestureAutoDone(0, true)
	_WVB_Sent("paused result")
	Suspend(false)
	_WVP.on["picks"] := () => Suspend(true)
	_WVP_Say("picked=" . _OnbWeb_PickConfigDir("C:\Now"))
	Suspend(false)
	_WVP_RunTimers()
	_WVB_Sent("resumed")
	_OnbWeb_GestureAutoDone(9, true)
	_WVB_Sent("stale result")
}

; The page of an earlier wizard, replaced at each moment its reply can wait.
_WVB_Replaced() {
	global _OnbWeb_SessionEpoch, _ob_gui, _ob_locale, _OB_ALTGR_PASSTHROUGH
	Finish := () => _OnbWeb_Finish(Map("locale", "fr", "operations", [], "import_now", 0))
	Refused := () => _OnbWeb_Finish(Map("locale", "xx"))
	Load := () => _OnbWeb_LoadExistingConfig("D:\L", 1)
	Shown := { Title: "kept", Destroy: (this) => _WVP_Say("destroyed") }
	_ob_gui := Shown
	for Step in [["catalogue", _OnbWeb_InjectInitData], ["reads", _OnbWeb_InjectInitData], ["catalogue", Load],
		["catalogue", Finish], ["info", Finish], ["error", Refused], ["debug", () => _OnbWeb_PreviewLocale("fr", _OnbWeb_SessionEpoch)], ["translate", () => _OnbWeb_PreviewLocale("fr", _OnbWeb_SessionEpoch)],
		["error", () => _OnbWeb_OpenFailed("why", _OnbWeb_SessionEpoch)],
		["told", () => _OnbWeb_OpenFailed("why", _OnbWeb_SessionEpoch)]] {
		_WVB_Replace(Step[1])
		_WVP_Say("answers " . Step[2].Call())
		_WVB_Sent("replaced")
	}
	_WVP.values := "unreadable"
	_WVB_Replace("reads")
	_WVP_Say("answers " . _OnbWeb_InjectInitData())
	_WVP_Say("title=" . Shown.Title . " language=" . _ob_locale . " altgr=" . _OB_ALTGR_PASSTHROUGH)
}

_WVB_Failures() {
	global _ob_gui
	Raise(Why) {
		throw Error(Why)
	}
	Without() => _WVP.on["catalogue"] := () => Raise("no catalogue")
	Without(), _WVP_Say("plan: " . _OnbWeb_FinishPlan(Map("locale", "fr")))
	_WVP_Say("plan: " . _OnbWeb_FinishPlan(Map("locale", "fr")))
	Without(), _WVP_Say("load=" . _OnbWeb_LoadExistingConfig("D:\L", 1))
	_WVP_Say("load=" . _OnbWeb_LoadExistingConfig("relative", 1))
	_WVP.values := "unreadable"
	_WVP_Say("load=" . _OnbWeb_LoadExistingConfig("D:\L", 1))
	_ob_gui := { Destroy: (this) => _WVP_Say("destroyed") }
	_OnbWeb_InjectInitData()
	Without(), _OnbWeb_InjectInitData()
	_WVP_Say("closed=" . _OnbWeb_OpenFailed("why", _OnbWeb_SessionEpoch))
	_WVP.on["picks"] := () => Raise("no dialog")
	_OnbWeb_PickConfigDir("C:\Now")
	_WVP.picked := ""
	_WVP_Say("cancelled=" . _OnbWeb_PickConfigDir("C:\Now") . " unshipped=" . _OnbWeb_PreviewLocale("xx", _OnbWeb_SessionEpoch))
	_WVP_Say("finish=" . _OnbWeb_Finish([]) . " " . _OnbWeb_Finish(Map("locale", "xx")))
	_WVB_Sent("failures")
}

_WVB_Titles() {
	global _ob_gui := { Title: "kept" }
	for Code in ["de", "fr"] {
		_OnbWeb_PreviewLocale(Code, _OnbWeb_SessionEpoch)
		_WVP_Say(Code . ": " . _ob_gui.Title)
	}
	_ob_gui.Title := "kept"
	_WVP.titles := Map()
	_OnbWeb_PreviewLocale("fr", _OnbWeb_SessionEpoch)
	_WVP_Say("untranslated: " . _ob_gui.Title)
	_WVB_Sent("previews")
}

_WVB_Sources() {
	global _DefaultConfigDir
	_WVP_Say("locales " . _OnbWeb_LocalesJson())
	_WVP_Say("strings " . _OnbWeb_LocaleStringsJson("fr") . " " . _OnbWeb_LocaleStringsJson("de"))
	for Values in [Map(), Map("base", TOML_Bool(true)), Map("base", TOML_Bool(false)), Map("base", 1), Map("base", 0),
		Map("emulated", ""), Map("emulated", "ergol"), Map("emulated", 3)]
		_WVP_Say("magic " . _OnbWeb_MagicKeyDefault(Values))
	_DefaultConfigDir := ""
	_WVP_Say("no default folder <" . _Onboarding_ConfigDirFor("") . ">")
	Saved(Key, Value) => (_WVP_Say("saves " . Key . "=" . Value), 1)
	_WVP_Say(_OnbWeb_SetReadingPreference("spacing", "wide", Saved) . _OnbWeb_SetReadingPreference("size", "big", Saved))
}

; Each entry called for the wizard before this one, then for this one.
_WVB_Sessions() {
	global _OnbWeb_SessionEpoch := 5, _OnbWeb_WebView := _WVP_View(), _OnbWeb_Ready
	Asked := { TryGetWebMessageAsString: (*) => (_WVP_Say("read"), '{"action":"ready"}') }
	Plan := Map("locale", "fr", "operations", [], "import_now", 0)
	Build := (Folder, Request) => (_WVP_Say("builds"), _OnbWeb_MetricsPathJs(Folder, Request))
	for Epoch in [4, 5] {
		_WVP_Say("session " . Epoch)
		_OnbWeb_Ready := false
		_OnbWeb_OnWebMessage(Epoch, 0, Asked)
		_OnbWeb_Ready := false
		_OnbWeb_RunScript(Epoch, "script();")
		_WVP_Say("eval " . _OnbWeb_Eval("eval();", Epoch))
		_WVP_Say("flush " . _OnbWeb_FlushQueue(Epoch) . " ready=" . _OnbWeb_Ready)
		_OnbWeb_Ready := false
		_WVP_Say("safety " . _OnbWeb_SafetyFlush(Epoch))
		_WVP_Say("safety again " . _OnbWeb_SafetyFlush(Epoch))
		_WVP_Say("call " . _OnbWeb_SessionCall(Epoch, _WVP_Say, "called"))
		_WVP_Say("init " . _OnbWeb_InjectInitData(Epoch))
		_WVP_Say("preview " . _OnbWeb_PreviewLocale("fr", Epoch))
		_WVP_Say("metrics " . _OnbWeb_ResolveMetricsPath("D:\M", 1, Epoch, Build))
		_WVP_Say("load " . _OnbWeb_LoadExistingConfig("D:\L", 1, Epoch))
		_WVP_Say("finish " . _OnbWeb_Finish(Plan, Epoch))
		_WVP.registered := true
		_WVP_Say("auto " . _OnbWeb_RegisterGesturesAuto(Epoch) . " manual " . _OnbWeb_RegisterGesturesManual(Epoch))
		_WVP_RunTimers()
	}
	_WVP_Say("failed " . _OnbWeb_OpenFailed("why", 4))
}

; An entry that may be called without a session serves the wizard on screen.
_WVB_Unnamed() {
	global _OnbWeb_SessionEpoch := 5
	_WVP_Say("safety " . _OnbWeb_SafetyFlush())
	_WVB_Sent("safety")
	; Without a browser there is nothing to run a script in, now or later.
	_OnbWeb_Eval("kept();")
	_OnbWeb_RunScript(5, "lost();")
	_WVP_Say("flush " . _OnbWeb_FlushQueue())
	_WVP_Say("metrics " . _OnbWeb_ResolveMetricsPath("D:\M", 1, _OnbWeb_SessionEpoch))
	_WVB_Sent("metrics")
	_WVP_Say("load " . _OnbWeb_LoadExistingConfig("D:\L", 1))
	_WVB_Sent("load")
	_WVP.registered := true
	_OnbWeb_RegisterGesturesAuto()
	_WVP.done.Call(true)
	_WVB_Sent("registered")
	_OnbWeb_RegisterGesturesManual(_OnbWeb_SessionEpoch)
	_WVP_Say("finish " . _OnbWeb_Finish(Map("locale", "fr", "operations", [], "import_now", 0)))
}

; The browser half handed back in order: its messages stop before it closes,
; and its page is let go last.
_WVB_Teardown() {
	global _OnbWeb_Controller, _OnbWeb_WebView, _OnbWeb_MsgSub, _ob_gui, _OnbWeb_Ready
	_OnbWeb_Controller := _WVP_Controller()
	_OnbWeb_WebView := _OnbWeb_Controller.CoreWebView2
	_OnbWeb_Controller.DeleteProp("CoreWebView2")
	_OnbWeb_MsgSub := _WVP_Subscription()
	_OnbWeb_Ready := true
	_OnbWeb_Eval("one();")
	_WVP_RunTimers()
	_OnbWeb_Reset()
	_WVP_Say("torn down")
	_OnbWeb_Eval("late();")
	_WVB_Sent("after")
}

_WVP_Run("_WVB_")
