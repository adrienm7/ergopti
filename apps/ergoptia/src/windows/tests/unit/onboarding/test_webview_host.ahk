; tests/unit/onboarding/test_webview_host.ahk

; ==============================================================================
; MODULE: Onboarding WebView Host Tests
; DESCRIPTION:
; The wizard window's teardown, the replies of the folder picker and gesture
; worker, and what the page is initialised from. Fakes stand for the web view
; and the window; none is created.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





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
	AssertTrue(SubStr(Locales, 1, 7) == '[{code:' && SubStr(Locales, -1) == ']', 'the array starts on its first entry')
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





; ==============================================
; ==============================================
; ======= 3/ Refusals and late callbacks =======
; ==============================================
; ==============================================

; Records every native window Show instead of displaying it.
_OBW_HiddenShows(Body) {
	Original := Gui.Prototype.GetOwnPropDesc('Show')
	Titles := []
	Gui.Prototype.DefineProp('Show', { Call: (Window, *) => Titles.Push(Window.Title) })
	try Body.Call(Titles)
	finally Gui.Prototype.DefineProp('Show', Original)
}

_OBW_NoWebView(Epoch) {
	Told := []
	TestMsgBoxResponder((Text, *) => (Told.Push(Text), 'OK'))
	try AssertFalse(_Onboarding_TryWeb(), 'without WebView2 the wizard is not shown')
	finally TestMsgBoxResponder('')
	AssertEqual(1, Told.Length, 'the user is told how to recover')
}
Test('onboarding host: without WebView2 the opening reports failure', _OBW_WithHost.Bind(_OBW_NoWebView))

_OBW_Manual(Epoch) {
	Title := t('onboarding.gestures.register_manual')
	_OBW_HiddenShows(Body)
	Body(Titles) {
		Suspend(true)
		_OnbWeb_RegisterGesturesManual(Epoch)
		Suspend(false)
		_OnbWeb_RegisterGesturesManual(Epoch + 1)
		AssertEqual(0, Titles.Length, 'a paused driver or an old page opens no tutorial')
		_OBW_Post(Epoch, '{"action":"registerGesturesManual"}')
		_OBW_Await(() => Titles.Length > 0)
		AssertEqual(1, Titles.Length, 'the manual button opens the tutorial')
		AssertContains(Titles[1], Title)
		if Hwnd := WinExistHidden(Titles[1])
			WinClose(Hwnd)
	}
}
WinExistHidden(Title) {
	Previous := DetectHiddenWindows(true)
	try return WinExist(Title . ' ahk_pid ' . DllCall('GetCurrentProcessId', 'UInt'))
	finally DetectHiddenWindows(Previous)
}
Test('onboarding host: the manual gesture button opens the tutorial once', _OBW_WithHost.Bind(_OBW_Manual))

; A worker already being started refuses the click, so no registry is touched.
_OBW_AutoRefused(Epoch) {
	global _OnboardingGestureJob, _OnbWeb_Queue
	Saved := _OnboardingGestureJob
	try {
		_OnboardingGestureJob := Map('epoch', 1, 'pid', 0, 'script', '', 'result', '', 'done', 0, 'starting', true)
		_OnbWeb_RegisterGesturesAuto()
		AssertEqual('window.setGestureRegisterStatus(false)', _OnbWeb_Queue[1], 'the page is told it did not start')
	} finally _OnboardingGestureJob := Saved
}
Test('onboarding host: a refused gesture start answers the current page', _OBW_WithHost.Bind(_OBW_AutoRefused))

_OBW_PausedDone(Epoch) {
	global _OnbWeb_Queue
	Suspend(true)
	_OnbWeb_GestureAutoDone(Epoch, true)
	AssertEqual(0, _OnbWeb_Queue.Length, 'a paused driver reports nothing yet')
	Suspend(false)
	_OBW_Await(() => _OnbWeb_Queue.Length > 0)
	AssertEqual('window.setGestureRegisterStatus(true)', _OnbWeb_Queue[1], 'the result arrives after the pause')
}
Test('onboarding host: a gesture result waits for the pause to end', _OBW_WithHost.Bind(_OBW_PausedDone))

_OBW_PickCurrent(Epoch) {
	Seen := []
	Names := ['ProcessId', 'ThreadId', 'InitCom', 'ReleaseCom', 'MakeCallback', 'FreeCallback', 'Browse',
		'MatchesWindow', 'ClaimWindow', 'SetCaption', 'OwnsWindow', 'SetInitial', 'ExistsWindow']
	Held := Map()
	Browse(this, Info) {
		Held['fn'].Call(1, 1, 0, NumGet(Info, A_PtrSize * 6, 'Ptr'))
		return 0
	}
	Keep(this, Fn) {
		Held['fn'] := Fn
		return 1
	}
	Ports := Map('ProcessId', (*) => 1, 'ThreadId', (*) => 1, 'InitCom', (*) => 0, 'ReleaseCom', (*) => 0,
		'MakeCallback', Keep, 'FreeCallback', (*) => 0, 'Browse', Browse, 'MatchesWindow', (*) => true,
		'ClaimWindow', (*) => true, 'SetCaption', (*) => true, 'OwnsWindow', (*) => true,
		'SetInitial', (this, Hwnd, Path) => Seen.Push(Path), 'ExistsWindow', (*) => false)
	Saved := Map()
	try {
		for Name in Names {
			Saved[Name] := _Ui_FolderNative.HasOwnProp(Name) ? _Ui_FolderNative.GetOwnPropDesc(Name) : 0
			_Ui_FolderNative.DefineProp(Name, { Call: Ports[Name] })
		}
		_OBW_Post(Epoch, '{"action":"pickConfigDir","current":"C:\\Now"}')
	} finally {
		for Name, Descriptor in Saved
			if Descriptor
				_Ui_FolderNative.DefineProp(Name, Descriptor)
			else
				_Ui_FolderNative.DeleteProp(Name)
	}
	AssertEqual(1, Seen.Length, 'the folder dialog is opened once')
	AssertEqual('C:\Now', Seen[1], 'on the folder the field names')
}
Test('onboarding host: the folder button opens on the folder in the field', _OBW_WithHost.Bind(_OBW_PickCurrent))

; Runs Body over a shared tree holding only the given locale files.
_OBW_WithShared(Files, Body) {
	global _SharedDir
	static Serial := 0
	Saved := _SharedDir
	Root := TestLongTemp() . '\ergopti-onboarding-shared-' . A_ScriptHwnd . '-' . A_TickCount . '-' . ++Serial
	DirCreate(Root . '\core\i18n\data\locales')
	try {
		for Name, Content in Files
			FileAppend(Content, Root . '\core\i18n\data\locales\' . Name . '.json', 'UTF-8-RAW')
		_SharedDir := Root
		Body.Call()
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}

_OBW_NoCatalogue(Epoch) {
	global _OnboardingCatalogue
	Saved := _OnboardingCatalogue, Why := []
	try {
		_OnboardingCatalogue := 0
		_OBW_WithShared(Map(), () => _OnbWeb_InjectInitData(Epoch, , (Detail, *) => Why.Push(Detail)))
	} finally _OnboardingCatalogue := Saved
	AssertEqual(1, Why.Length, 'an unreadable catalogue closes the wizard with its reason')
	AssertContains(Why[1], 'the onboarding catalogue is unavailable')
}
Test('onboarding host: a missing catalogue fails the opening', _OBW_WithHost.Bind(_OBW_NoCatalogue))

_OBW_UntranslatedTitle(Epoch) {
	global _ob_gui
	_ob_gui := { Title: 'kept' }
	_OBW_WithShared(Map('fr', '{}'), () => _OnbWeb_PreviewLocale('fr', Epoch, (*) => '{}'))
	AssertEqual('kept', _ob_gui.Title, 'a locale without a window title never shows its key')
}
Test('onboarding host: a preview keeps the caption it cannot translate', _OBW_WithHost.Bind(_OBW_UntranslatedTitle))

_OBW_NoFlag() {
	_OBW_WithShared(Map('zz', '{}'), () => AssertEqual('', _OnbWeb_LocaleFlag('zz'), 'a locale without a flag has none'))
}
Test('onboarding sources: a locale without a flag shows none', _OBW_NoFlag)

_OBW_Refit(Epoch) {
	global _OnbWeb_Controller
	Filled := []
	Host := Gui()
	try {
		_OnbWeb_Controller := { ParentWindow: Host.Hwnd, Fill: (this) => Filled.Push(1), Close: (this) => 0 }
		_OnbWeb_OnResize(0, -1, 10, 10)
		AssertEqual(0, Filled.Length, 'a minimised window is not refitted')
		_OnbWeb_OnResize(0, 1, 10, 10)
		AssertEqual(1, Filled.Length, 'a maximised window is refitted')
		_OnbWeb_Reset()
		_OnbWeb_OnResize(0, 0, 10, 10)
		AssertEqual(1, Filled.Length, 'a closed web view is never resized')
	} finally Host.Destroy()
}
Test('onboarding host: only a live visible web view follows the window', _OBW_WithHost.Bind(_OBW_Refit))





; =====================================
; =====================================
; ======= 4/ Opening the window =======
; =====================================
; =====================================

; Opens the wizard with WebView2 said present and its window replaced by a fake;
; Extra answers for other functions. Returns what the opening did.
_OBW_Open(Extra := Map(), Shown := (*) => 0, Added := (*) => 0) {
	Seen := { result: "", threw: "", lines: "", destroyed: 0, made: 0 }
	Window := { Add: (This, *) => (Added.Call(), { Hwnd: 0 }), OnEvent: (*) => 0, Show: (*) => Shown.Call(), Destroy: (*) => Seen.destroyed += 1 }
	Answers := Map("WebView_RequireAvailable", (*) => true, "WebView_DressWindow", (*) => 0, "Gui_Create", (*) => (Seen.made += 1, Window))
	for Name, Answer in Extra
		Answers[Name] := Answer
	Seen.lines := CoreCapturedLog(() => _LMDB_Watching(Answers, Work))
	Work(Log) {
		try Seen.result := _Onboarding_TryWeb()
		catch as Err
			Seen.threw := Err.Message
	}
	return Seen
}
_OBW_Supersede(*) {
	global _OnbWeb_SessionEpoch
	_OnbWeb_SessionEpoch += 1
}

_OBW_OpenTwice(Epoch) {
	global _ob_gui, _OnbWeb_SessionEpoch
	_ob_gui := { Hwnd: 77 }, Presented := []
	Seen := _OBW_Open(Map("WMPresentWindow", (Window, *) => Presented.Push(Window.Hwnd)))
	AssertTrue(Seen.result)
	AssertEqual("1 77 0", Presented.Length . " " . Presented[1] . " " . Seen.made, "the open wizard comes forward, no second one is made")
	AssertEqual(Epoch, _OnbWeb_SessionEpoch, "the page already shown stays the current one")
	; The other click opened its window between the two looks.
	_ob_gui := 0
	Late(Value) {
		global _ob_gui
		_ob_gui := { Hwnd: 78 }
		return (Func.Prototype.Call)(Critical, Value)
	}
	Seen := _OBW_Open(Map("Critical", Late))
	AssertEqual("1 0", Seen.result . " " . Seen.made)
	AssertEqual(Epoch, _OnbWeb_SessionEpoch)
}
Test('onboarding host: a second opening brings the first window forward', _OBW_WithHost.Bind(_OBW_OpenTwice))

_OBW_OpenRefused(Epoch) {
	global _ob_gui
	Seen := _OBW_Open(Map("_OnbWeb_Geometry", (*) => _OGW_Raise("no size")))
	AssertEqual("0 0", Seen.result . " " . Seen.made)
	AssertEqual(1, CoreCapturedLogCount(Seen.lines, "[ERROR] [Onboarding]", "The wizard cannot be sized from apps.manifest.json: no size"))
	; Closed or replaced while Windows builds it: the window made for nothing goes away.
	Seen := _OBW_Open(, , _OBW_Supersede)
	AssertEqual("0 1", Seen.result . " " . Seen.destroyed)
	AssertEqual(0, _ob_gui)
	Seen := _OBW_Open(, () => _OGW_Raise("no screen"))
	AssertEqual("no screen 1", Seen.threw . " " . Seen.destroyed, "a window that cannot be shown is closed and said")
	AssertEqual(0, _ob_gui, "so the next opening makes a new one")
	Seen := _OBW_Open(, () => (_OBW_Supersede(), _OGW_Raise("no screen")))
	AssertEqual("0  0", Seen.result . " " . Seen.threw . " " . Seen.destroyed, "a window already replaced belongs to its successor")
}
Test('onboarding host: a window that cannot open leaves nothing behind', _OBW_WithHost.Bind(_OBW_OpenRefused))





; =====================================
; =====================================
; ======= 5/ Superseded answers =======
; =====================================
; =====================================

_OBW_Choices(Epoch) {
	Saved := [], Armed := []
	Answers := Map("ReadingPrefs_Set", (Key, Value) => (Saved.Push(Key . "=" . Value), true), "SetTimer", (Fn, Period, *) => Armed.Push(Period))
	for Key, PageName in ReadingPrefs_Names() {
		Message := '{"action":"setReadingPreference","name":"' . PageName . '","value":"large"}'
		_LMDB_Watching(Answers, (Log) => (_OBW_Post(Epoch, Message),
			_OBW_Post(Epoch, '{"action":"registerGesturesAuto"}')))
		AssertEqual(Key . "=large", Saved[1], "the reader's choice is saved as the menu saves it")
		AssertEqual(1, Armed.Length, "the elevation prompt never opens inside the page's own call")
		AssertEqual(-1, Armed[1])
		return
	}
}
Test('onboarding bridge: a reading choice is saved and a gesture click runs after the call', _OBW_WithHost.Bind(_OBW_Choices))

_OBW_SilentPage(Epoch) {
	global _OnbWeb_Ready, _OnbWeb_Queue
	Sent := []
	Lines := CoreCapturedLog(() => _LMDB_Watching(Map("_OnbWeb_InjectInitData", (Session) => Sent.Push(Session)), (Log) => _OnbWeb_SafetyFlush()))
	AssertEqual("1 " . Epoch, Sent.Length . " " . Sent[1], "a page that never says it is ready is filled anyway")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [Onboarding]", "did not signal ready"))
	AssertTrue(_OnbWeb_Ready)
	_LMDB_Watching(Map("_OnbWeb_InjectInitData", (Session) => Sent.Push(Session)), (Log) => (_OnbWeb_SafetyFlush(), _OnbWeb_SafetyFlush(Epoch + 1)))
	AssertEqual(1, Sent.Length, "a ready page is left alone")
	_OnbWeb_RunScript(Epoch, "x()")
	_OnbWeb_RunScript(Epoch + 1, "x()")
}
Test('onboarding host: a page that stays silent is filled once', _OBW_WithHost.Bind(_OBW_SilentPage))

; The window is closed or reopened while each step reads or writes: its answer is for nobody.
_OBW_ClosedMeanwhile(Epoch) {
	global _OnbWeb_SessionEpoch, _OnbWeb_Queue, _ob_gui
	_ob_gui := { Destroy: (*) => _OGW_Raise("the new window was closed") }
	Told := [], Ignore := (*) => Told.Push(1), Read := (*) => (Told.Push(1), Map())
	Catalogue := Map("OnboardingCatalogue", (*) => (_OBW_Supersede(), Map()))
	Committed := Map("_Onboarding_Commit", (*) => Told.Push(1), "_Onboarding_ShowError", (*) => Told.Push(1))
	for Row in [["the values of the first page", Catalogue, () => _OnbWeb_InjectInitData(, Read, Ignore)],
		["the values of another folder", Catalogue, () => _OnbWeb_LoadExistingConfig("C:\x", 1, , Read)],
		["the reason logged", Map("LoggerError", _OBW_Supersede), () => _OnbWeb_OpenFailed("why", _OnbWeb_SessionEpoch, Ignore)],
		["the reason read", Map(), () => _OnbWeb_OpenFailed("why", _OnbWeb_SessionEpoch, _OBW_Supersede)],
		["the answers checked", _OBW_And(Committed, "_OnbWeb_FinishPlan", (*) => (_OBW_Supersede(), Map())), () => _OnbWeb_Finish(Map())],
		["the answers refused", _OBW_And(Committed, "_OnbWeb_FinishPlan", (*) => "why", "LoggerError", _OBW_Supersede), () => _OnbWeb_Finish(Map())],
		["the answers accepted", _OBW_And(Committed, "_OnbWeb_FinishPlan", (*) => Map("rows", [], "tap_hold_keys", []), "LoggerInfo", _OBW_Supersede),
			() => _OnbWeb_Finish(Map())],
	] {
		Answer := "", Work := Row[3]
		_LMDB_Watching(Row[2], (Log) => Answer := Work.Call())
		AssertEqual(0, Answer, Row[1])
		AssertEqual(0, Told.Length, Row[1])
	}
	AssertEqual(0, _OnbWeb_Queue.Length, "nothing is sent to the page that took its place")
}
_OBW_And(Base, Pairs*) {
	All := Base.Clone()
	All.Set(Pairs*)
	return All
}
Test('onboarding host: a window closed meanwhile gets no late answer', _OBW_WithHost.Bind(_OBW_ClosedMeanwhile))

_OBW_BrokenCatalogue(Epoch) {
	global _OnbWeb_Queue
	Broken := Map("OnboardingCatalogue", (*) => _OGW_Raise("no catalogue"))
	Lines := CoreCapturedLog(() => _LMDB_Watching(Broken, (Log) => AssertFalse(_OnbWeb_LoadExistingConfig("C:\x", 1))))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [Onboarding]", "loadExistingConfig refused: no catalogue"))
	Answers := Map("locale", "en", "config_dir", "", "operations", [], "import_now", TOML_Bool(false))
	_LMDB_Watching(Broken, (Log) => AssertEqual("the onboarding catalogue is unavailable: no catalogue", _OnbWeb_FinishPlan(Answers)))
	_LMDB_Watching(Map("OnboardingAnswerRows", (*) => [], "OnboardingTapHoldKeys", (*) => "an unknown key"), (Log) =>
		AssertEqual("an unknown key", _OnbWeb_FinishPlan(Answers)))
	AssertEqual(0, _OnbWeb_Queue.Length)
}
Test('onboarding host: a catalogue that cannot be read refuses the answers', _OBW_WithHost.Bind(_OBW_BrokenCatalogue))
