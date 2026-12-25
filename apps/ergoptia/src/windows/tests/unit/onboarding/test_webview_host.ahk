; tests/unit/onboarding/test_webview_host.ahk

; ==============================================================================
; MODULE: Onboarding WebView Host Tests
; DESCRIPTION:
; The wizard window's teardown, the replies of the folder picker and gesture
; worker, and what the page is initialised from. Fakes stand for the web view
; and the window; none is created.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Teardown and replies =======
; =======================================
; =======================================

_OBW_Controller(Closed) => { Close: (this) => Closed.Push(1) }

_OBW_ResetPlumbing(Epoch) {
	global _OnbWeb_SessionEpoch, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_Controller
	global _ob_gui, _OB_ALTGR_PASSTHROUGH
	Closed := [], Window := {}
	_OnbWeb_Controller := _OBW_Controller(Closed), _ob_gui := Window
	_OnbWeb_Ready := true, _OnbWeb_Queue := ['x();']
	AssertEqual(0, _OnbWeb_Reset({}), 'a teardown for another window is refused')
	AssertEqual(0, _OnbWeb_Reset(Window, Epoch + 1), 'a teardown for another session is refused')
	AssertFalse(_OnbWeb_ResetDone)
	AssertEqual(0, Closed.Length)
	AssertTrue(_OnbWeb_Reset() == Window, 'the window is handed to the caller')
	AssertEqual(1, Closed.Length)
	AssertTrue(_OnbWeb_ResetDone)
	AssertFalse(_OnbWeb_Ready)
	AssertEqual(0, _OnbWeb_Queue.Length)
	AssertEqual(Epoch + 1, _OnbWeb_SessionEpoch, 'every earlier callback is retired')
	AssertTrue(_ob_gui == Window, 'a reload hand-off keeps the window for a retry')
	AssertTrue(_OB_ALTGR_PASSTHROUGH)
	AssertEqual(0, _OnbWeb_Reset(), 'a second teardown does nothing')
	AssertEqual(1, Closed.Length)
	AssertEqual(Epoch + 1, _OnbWeb_SessionEpoch)
	AssertTrue(_OnbWeb_Reset(Window) == Window, 'that window can still be closed')
	AssertEqual(0, _ob_gui)
	AssertFalse(_OB_ALTGR_PASSTHROUGH)
}
Test('onboarding host: the reload teardown closes the web view once and keeps the window', _OBW_WithHost.Bind(_OBW_ResetPlumbing))

_OBW_Close(Epoch) {
	global _ob_gui, _OB_ALTGR_PASSTHROUGH, _OnbWeb_Controller
	Closed := [], Destroyed := []
	Window := { Destroy: (this) => Destroyed.Push(1) }
	_OnbWeb_Controller := _OBW_Controller(Closed), _ob_gui := Window
	_OnbWeb_OnClose({ Destroy: (this) => Destroyed.Push(2) })
	AssertEqual(0, Destroyed.Length, 'another window closing leaves the wizard')
	AssertTrue(_ob_gui == Window)
	_OnbWeb_OnClose()
	AssertEqual(1, Destroyed.Length)
	AssertEqual(1, Destroyed[1])
	AssertEqual(1, Closed.Length)
	AssertEqual(0, _ob_gui, 'the park loop ends')
	AssertFalse(_OB_ALTGR_PASSTHROUGH)
}
Test('onboarding host: closing the window tears it down and releases the sentinel', _OBW_WithHost.Bind(_OBW_Close))

_OBW_Resize(Epoch) {
	global _OnbWeb_Controller
	Filled := []
	_OnbWeb_Controller := { Fill: (this) => Filled.Push(1) }
	_OnbWeb_OnResize(0, -1, 10, 10)
	AssertEqual(0, Filled.Length, 'a minimised window is not refitted')
}
Test('onboarding host: a minimised window is left alone', _OBW_WithHost.Bind(_OBW_Resize))

_OBW_GestureDone(Epoch) {
	global _OnbWeb_Queue
	_OnbWeb_GestureAutoDone(Epoch + 1, true)
	AssertEqual(0, _OnbWeb_Queue.Length, 'an old worker never reports to a new window')
	_OnbWeb_GestureAutoDone(Epoch, true)
	_OnbWeb_GestureAutoDone(Epoch, false)
	AssertEqual('window.setGestureRegisterStatus(true)', _OnbWeb_Queue[1])
	AssertEqual('window.setGestureRegisterStatus(false)', _OnbWeb_Queue[2])
}
Test('onboarding host: the gesture result reaches the page that asked', _OBW_WithHost.Bind(_OBW_GestureDone))

_OBW_PickFolder(Epoch) {
	global _OnbWeb_SessionEpoch
	Asked := [], Sent := []
	Pick := (Args*) => (Asked.Push(Args), 'D:\Chosen "A"')
	Eval := (Js) => Sent.Push(Js)
	_OnbWeb_PickConfigDir('C:\Now', Pick, Eval)
	AssertEqual('*C:\Now', Asked[1][1], 'the picker opens on the folder in the field')
	AssertEqual(3, Asked[1][2])
	AssertEqual(0, Asked[1][5])
	AssertEqual('window.setConfigDir("D:\\Chosen \"A\"")', Sent[1])
	AssertFalse(_OnbWeb_PickConfigDir('', (*) => '', Eval), 'a cancelled dialog leaves the field')
	Superseded(*) {
		_OnbWeb_SessionEpoch += 1
		return 'D:\Late'
	}
	AssertFalse(_OnbWeb_PickConfigDir('', Superseded, Eval))
	_OnbWeb_PickConfigDir('', (*) => _OBW_Throws(), Eval)
	Suspend(true)
	AssertFalse(_OnbWeb_PickConfigDir('', Pick, Eval))
	Suspend(false)
	AssertEqual(1, Sent.Length, 'only the first pick reached the page')
	AssertEqual(1, Asked.Length, 'a paused driver opens no picker')
}
Test('onboarding host: the folder picker feeds only the session that opened it', _OBW_WithHost.Bind(_OBW_PickFolder))

_OBW_OpenFailed(Epoch) {
	global _OnbWeb_SessionEpoch, _ob_gui
	Shown := [], Destroyed := []
	_ob_gui := { Destroy: (this) => Destroyed.Push(1) }
	AssertFalse(_OnbWeb_OpenFailed('why', Epoch + 1, (Key) => Shown.Push(Key)))
	AssertEqual(0, Shown.Length)
	AssertTrue(_OnbWeb_OpenFailed('why', Epoch, (Key) => Shown.Push(Key)))
	AssertEqual('onboarding.error.open_failed', Shown[1])
	AssertEqual(1, Destroyed.Length)
	AssertEqual(0, _ob_gui)
}
Test('onboarding host: a wizard that cannot start says so and closes', _OBW_WithHost.Bind(_OBW_OpenFailed))





; ===============================
; ===============================
; ======= 2/ Page sources =======
; ===============================
; ===============================

_OBW_Locales() {
	global _ImgDir
	Locales := _OnbWeb_LocalesJson()
	AssertTrue(SubStr(Locales, 1, 1) == '[' && SubStr(Locales, -1) == ']')
	Count := 0
	for Locale in _I18nSortedLocales() {
		Count += 1
		AssertContains(Locales, '{code:"' . Locale.Code . '",name:' . _OnbWeb_JsStr(Locale.Name))
	}
	StrReplace(Locales, '},{code:', , , &Separators)
	AssertEqual(Count - 1, Separators, 'the entries are separated by one comma')
	AssertContains(Locales, 'flag:' . _OnbWeb_JsStr(_OnbWeb_LocaleFlag('fr')))
	Assert(_OnbWeb_LocaleFlag('fr') != '', 'French has a flag')
	AssertEqual('', _OnbWeb_LocaleFlag('xx'))
	AssertEqual('', _OnbWeb_FlagUrl('xx'), 'a missing image is not linked')
	AssertEqual(FileExist(_ImgDir . '\flags\fr.png') ? 'https://ergopti.assets/flags/fr.png' : '', _OnbWeb_FlagUrl('fr'))
}
Test('onboarding sources: the language list carries each shipped locale once', _OBW_Locales)

_OBW_Strings() {
	Assert(_OnbWeb_LocaleStringsJson('xx') == '{}', 'a missing locale gives an empty table')
	English := _OnbWeb_LocaleStringsJson('en')
	Assert(!InStr(English, '{@'), 'the product names are filled in')
	AssertTrue(JsonParse(English) is Map)
}
Test('onboarding sources: locale strings are complete text', _OBW_Strings)

_OBW_Shipped() {
	AssertTrue(_OnbWeb_LocaleShipped('fr'))
	AssertFalse(_OnbWeb_LocaleShipped(''))
	AssertFalse(_OnbWeb_LocaleShipped('xx'))
	AssertFalse(_OnbWeb_LocaleShipped(1))
}
Test('onboarding sources: only shipped locale codes are accepted', _OBW_Shipped)

_OBW_Folders() {
	global _DefaultConfigDir, _ConfigDir
	Saved := [IsSet(_DefaultConfigDir) ? [_DefaultConfigDir] : [], IsSet(_ConfigDir) ? [_ConfigDir] : []]
	try {
		_DefaultConfigDir := 'C:\Def\'
		AssertEqual('C:\Def\', _Onboarding_ConfigDirFor(''))
		AssertEqual('D:\x\', _Onboarding_ConfigDirFor('D:\x'))
		AssertEqual('D:\x\', _Onboarding_ConfigDirFor('D:\x\'))
		AssertEqual('D:/x/', _Onboarding_ConfigDirFor('D:/x/'))
		_ConfigDir := 'c:\def'
		AssertEqual('', _OnbWeb_CustomConfigDir(), 'the default folder shows as an empty field')
		_ConfigDir := 'E:\Mine\'
		AssertEqual('E:\Mine\', _OnbWeb_CustomConfigDir())
	} finally {
		_DefaultConfigDir := Saved[1].Length ? Saved[1][1] : unset
		_ConfigDir := Saved[2].Length ? Saved[2][1] : unset
	}
}
Test('onboarding sources: the folder field starts empty on the default folder', _OBW_Folders)

_OBW_MagicDefault() {
	Layout := KS_ResolveKeyboardLayout()
	Native := MagicKeyLayoutDefaultFor(false, Layout), Emulated := MagicKeyLayoutDefaultFor(true, Layout)
	AssertEqual(Native, _OnbWeb_MagicKeyDefault(Map()))
	AssertEqual(Native, _OnbWeb_MagicKeyDefault(Map(ConfigKey.LAYOUT_ERGOPTI_BASE, TOML_Bool(false),
		ConfigKey.LAYOUT_EMULATED_LAYOUT, '')))
	AssertEqual(Emulated, _OnbWeb_MagicKeyDefault(Map(ConfigKey.LAYOUT_ERGOPTI_BASE, TOML_Bool(true))))
	AssertEqual(Emulated, _OnbWeb_MagicKeyDefault(Map(ConfigKey.LAYOUT_ERGOPTI_BASE, 1)))
	AssertEqual(Emulated, _OnbWeb_MagicKeyDefault(Map(ConfigKey.LAYOUT_EMULATED_LAYOUT, 'ergol')))
}
Test('onboarding sources: the proposed magic key follows the layout being emulated', _OBW_MagicDefault)

_OBW_Geometry() {
	global _SharedDir
	Entry := JsonParse(FileRead(_SharedDir . '\ui\apps.manifest.json', 'UTF-8'))['apps']['onboarding']
	Size := _OnbWeb_Geometry()
	Assert(Size.w <= Entry['width'] && Size.h <= Entry['height'], 'never larger than the manifest')
	Assert(Size.min_w <= Entry['min_width'] && Size.min_h <= Entry['min_height'])
	Assert(Size.min_w <= Size.w && Size.min_h <= Size.h, 'the minimum never exceeds the size')
	Assert(Size.w > 0 && Size.h > 0)
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	Scale := A_ScreenDPI / 96
	Assert(Size.w * Scale <= Right - Left && Size.h * Scale <= Bottom - Top, 'the footer stays on screen')
}
Test('onboarding sources: the window fits the manifest and the screen', _OBW_Geometry)

_OBW_Urls() {
	Url := _OnbWeb_HtmlUrl()
	AssertTrue(RegExMatch(Url, '^https://ergopti\.onboarding/onboarding/index\.html\?cb=\d+$'))
	AssertTrue(InStr(_OnbWeb_SeedScript('fr'), 'window._i18n_locale="fr";') == 1)
}
Test('onboarding sources: the page loads from its mapped origin with its language', _OBW_Urls)
