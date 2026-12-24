; tests/fixtures/ai/ollama_window_session_body.ahk

; ==============================================================================
; MODULE: Ollama Download Window Child
; DESCRIPTION:
; Runs the shipped download window over recording stand-ins of the native
; window, the browser, the timers and the services it calls. No window opens,
; no browser starts and no timer runs: a case fires each timer itself.
; ==============================================================================

#Requires AutoHotkey v2.0

global _VendorDir := A_Args[1] . "\vendor"
global _SharedDir := A_Args[1] . "\shared"
global _I18nLocale := "fr"
; The armed timers in order, and what a case makes a stand-in do.
global _LOWV_Timers := []
global _LOWV_Set := 0
; The page scripts the browser was handed, in order.
global _LOWV_Scripts := []





; ============================
; ============================
; ======= 1/ Stand-Ins =======
; ============================
; ============================

SetTimer(Callback, Period := 250, *) {
	global _LOWV_Timers
	_LOCH_Note("timer " . Period)
	if _LOWV_Set.TimerFails
		throw OSError("no timer left")
	loop _LOWV_Timers.Length
		if _LOWV_Timers[A_Index] == Callback {
			_LOWV_Timers.RemoveAt(A_Index)
			break
		}
	if Period != 0
		_LOWV_Timers.Push(Callback)
	_LOWV_Hook("timer")
}

/** Runs what the case prepared for this stand-in, once. */
_LOWV_Hook(Name) {
	if !_LOWV_Set.Hooks.Has(Name)
		return
	Action := _LOWV_Set.Hooks.Delete(Name)
	Action()
}

/** Fires the oldest armed timer, as Windows would once the thread is free. */
_LOWV_Fire() {
	global _LOWV_Timers
	Callback := _LOWV_Timers.RemoveAt(1)
	Callback()
}

WinExist(Title) {
	if _LOWV_Set.Alive is Error
		throw _LOWV_Set.Alive
	return _LOWV_Set.Alive && Title == "ahk_id 4242" ? 4242 : 0
}

Run(Command) => _LOCH_Note("run " . Command)

RegRead(Key, Name, Default) => Default

DllCall(Name, Values*) {
	if Name == "SystemParametersInfo" {
		_LOCH_Note("work area " . Values[2] . " " . Values[4] . " " . Values[8])
		NumPut("Int", 100, "Int", 50, "Int", 1920, "Int", 1040, Values[6])
	}
	return 0
}

class _LOWV_Window {
	Hwnd := 4242
	__Enum(*) => (*) => false
	OnEvent(Name, Callback) {
		_LOCH_Note("on " . Name)
		this.CloseBox := Callback
	}
	Show(Options) => _LOCH_Note("show " . Options)
	Destroy() {
		_LOCH_Note("destroy")
		_LOWV_Hook("destroy")
	}
}

Gui_Create(Options, Title) {
	_LOCH_Note("window " . Options . " " . Title)
	return _LOWV_Set.Window := _LOWV_Window()
}

class _LOWV_Subscription {
	__Delete() => _LOCH_Note("unsubscribe")
}

class _LOWV_View {
	Settings := {}
	Source := "file:///page"
	WebMessageReceived(Callback) {
		_LOCH_Note("subscribe")
		this.Receive := Callback
		return _LOWV_Subscription()
	}
	AddScriptToExecuteOnDocumentCreated(Script) => _LOCH_Note("seed " . Script)
	Navigate(Url) => _LOCH_Note("navigate " . Url)
	ExecuteScriptAsync(Script) {
		global _LOWV_Scripts
		_LOWV_Scripts.Push(Script)
		_LOWV_Hook("script")
		return {onSettled: (*) => 0}
	}
}

class _LOWV_Controller {
	CoreWebView2 := _LOWV_View()
	Fill() => _LOCH_Note("fill")
	Close() {
		_LOCH_Note("controller close")
		_LOWV_Hook("close")
	}
}

class WebView2 {
	static create(Values*) {
		_LOCH_Note("browser " . Values[1] . " " . (Values.Has(2) ? "callback" : "none") . " " . Values[3] . " "
			. _LOWV_Short(Values[4]) . " '" . Values[5] . "' " . Values[6] . " " . _LOWV_Short(Values[7]))
		if _LOWV_Set.BrowserFails
			throw OSError("no browser")
		return _LOWV_Set.Controller := _LOWV_Controller()
	}
}

/** The child's scratch folder reads as ~ in what is recorded. */
_LOWV_Short(Text) => StrReplace(Text, A_Args[1], "~")

WebView_NewProfilePath(Prefix) => A_Args[1] . "\" . Prefix . "one"
WebView_SweepStaleProfiles(Prefix) => _LOCH_Note("sweep " . Prefix)
WebView_AbandonProfile(Path) => _LOCH_Note("abandon " . _LOWV_Short(Path))
WebView_RetireProfile(Path) => _LOCH_Note("retire " . _LOWV_Short(Path))
WebView_TakeFocus(Controller) => _LOCH_Note("focus " . (Controller == _LOWV_Set.Controller))

WebView_WatchProfile(Path, Core) {
	_LOCH_Note("watch " . _LOWV_Short(Path) . " " . (Core == _LOWV_Set.Controller.CoreWebView2))
	if _LOWV_Set.WatchFails
		throw OSError("no profile")
}

WebView_SameCore(Sender, Expected) {
	_LOWV_Hook("sender")
	return Sender == Expected
}

t(Key) => "<" . Key . ">"
Ui_MsgBox(Body, Title, Options) => _LOCH_Note("tell " . Body)
JsonStringLiteral(Value) => '"' . Value . '"'
ShellRunner_SystemProgramCommand(Name) => "system " . Name

TimingsGet(Section, Key) {
	return Map("tooltip.ollama_webview_autoclose_ms", 1800, "ui.webview_page_safety_flush_ms", 2000)[Section . "." . Key]
}

LoggerDebug(*) => 0
LoggerInfo(*) => _LOWV_Hook("info")

LoggerError(Tag, Text, Values*) {
	_LOCH_Note("error " . _LOWV_Short(Format(Text, Values*)))
	_LOWV_Hook("error")
}





; ========================
; ========================
; ======= 2/ Setup =======
; ========================
; ========================

/** A closed window, the files it needs, and stand-ins that all succeed. */
_LOWV_Reset() {
	global _LOWV_Set, _LOWV_Timers, _LOWV_Scripts, _OllamaWV_OnCancel, _OllamaWV_OnRetry, _I18nLocale, _OllamaWV_Epoch
	Suspend(false)
	_LOWV_Set := {Alive: false, TimerFails: false, BrowserFails: false, WatchFails: false, Hooks: Map(), Window: 0, Controller: 0}
	OllamaWV_Close()
	_OllamaWV_OnCancel := unset, _OllamaWV_OnRetry := unset
	_OllamaWV_Epoch := 20, _I18nLocale := "fr"
	UpdateDownloadProgressWindow.Epoch := -1
	_LOWV_Timers := [], _LOWV_Scripts := []
	DirCreate(_VendorDir . "\64bit")
	DirCreate(_SharedDir . "\core\i18n\data\locales")
	DirCreate(_SharedDir . "\ui\download_window")
	for Row in [[_VendorDir . "\64bit\WebView2Loader.dll", "x"], [_SharedDir . "\core\i18n\data\locales\fr.json", '{"k":"é"}'],
			[_SharedDir . "\core\i18n\data\locales\empty.json", ""], [_SharedDir . "\ui\download_window\index.html", "x"]] {
		if FileExist(Row[1])
			FileDelete(Row[1])
		FileAppend(Row[2], Row[1], "UTF-8-RAW")
	}
	_LOCH_Take()
}

/** Opens the window; Ready also flushes it and runs every waiting script. */
_LOWV_Open(Ready := false) {
	global _LOWV_Timers, _LOWV_Scripts
	_LOWV_Reset()
	OllamaWV_Show("ollama_install", "sub")
	_LOWV_Set.Alive := true
	if Ready {
		OllamaWV_FlushQueue()
		_LOWV_Timers.RemoveAt(1)
		while _LOWV_Timers.Length
			_LOWV_Fire()
		_LOWV_Scripts := []
	}
	_LOCH_Take()
	return _LOWV_Set.Controller.CoreWebView2
}

_LOWV_Url(Tail) => "file:///" . StrReplace(_SharedDir, "\", "/") . Tail

_LOWV_Locale(Json) {
	return "window._i18n_strings=" . Json . ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);"
}

_LOWV_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : " | ") . Item
	return Text
}

/** Sends one page message as the browser would. */
_LOWV_Send(View, Message, Sender := 0) {
	OllamaWV_OnWebMessage(IsObject(Sender) ? Sender : View, {TryGetWebMessageAsString: (*) => (_LOWV_Hook("read"), Message)})
}

/** What closing the open window does, in order. */
_LOWV_Closing() => "unsubscribe | controller close | destroy | retire ~\ergopti_ollama_wv_one"

_LOWV_Throw(*) {
	throw OSError("refused")
}





; =============================
; =============================
; ======= 3/ The Window =======
; =============================
; =============================

_LOWV_OpenOrder() {
	_LOWV_Reset()
	OllamaWV_Show("ollama_model", "sub")
	; The window's physical size and gap from the work area, at each scale.
	Place := Map(96, "x1450 y610", 120, "x1335 y505", 144, "x1220 y400", 192, "x990 y190")[A_ScreenDPI]
	_LOCH_Equal("window +Caption +MinimizeBox +Resize -DPIScale <ui_typing.dataset_ai> | on Close | work area 48 0 0"
		. " | show w460 h420 " . Place . " | sweep ergopti_ollama_wv_"
		. " | browser 4242 none 0 ~\ergopti_ollama_wv_one '' 0 ~\vendor\64bit\WebView2Loader.dll | watch ~\ergopti_ollama_wv_one 1"
		. " | subscribe | seed window.__i18n_base='" . _LOWV_Url("/core/i18n/data/locales/")
		. "';window._i18n_locale='fr';window.__ergopti_reading={};"
		. " | navigate " . _LOWV_Url("/ui/download_window/index.html") . " | fill | focus 1 | timer -2000", _LOCH_Take())
	_LOCH_Equal(21, _OllamaWV_Epoch)
	_LOCH_Equal("0 0", _LOWV_Set.Window.MarginX . " " . _LOWV_Set.Window.MarginY)
	_LOCH_Equal(true, InStr(FileExist(A_Args[1] . "\ergopti_ollama_wv_one"), "D") > 0, "the browser's profile folder is made")
	Settings := _LOWV_Set.Controller.CoreWebView2.Settings
	_LOCH_Equal("1 1 0 0", Settings.AreDevToolsEnabled . " " . Settings.AreDefaultContextMenusEnabled . " "
		. Settings.IsStatusBarEnabled . " " . Settings.AreBrowserAcceleratorKeysEnabled)
	_LOCH_Equal(false, _OllamaWV_Ready)
	_LOCH_Equal('setKind("ollama_model","","sub")', _LOWV_Join(_OllamaWV_Queue), "the first command waits for the page")
	_LOCH_Equal(true, _ReadingPrefsViews.Has(ObjPtr(_LOWV_Set.Controller.CoreWebView2)), "a reading choice reaches the page")
	; Without a ready message the page is flushed by its own timer.
	_LOWV_Fire()
	_LOCH_Equal(true, _OllamaWV_Ready)
	_LOCH_Equal("timer -1", _LOCH_Take())
	CloseBox := _LOWV_Set.Window.CloseBox
	CloseBox()
	_LOCH_Equal(false, IsSet(_OllamaWV_Gui), "the close box closes this window")
	_LOWV_Open()
	; Reset puts the epoch back, so the next window needs one of its own.
	OllamaWV_Close(), OllamaWV_Show()
	_LOCH_Take()
	CloseBox()
	_LOCH_Equal("", _LOCH_Take(), "a retired window's close box closes no other")
}

_LOWV_ShowAgain() {
	_LOWV_Open()
	OllamaWV_Show("app_update", "again")
	_LOCH_Equal("", _LOCH_Take(), "an open window is kept")
	_LOCH_Equal('setKind("ollama_install","","sub") | setKind("app_update","","again")', _LOWV_Join(_OllamaWV_Queue))
	_LOCH_Equal(false, IsSet(_OllamaWV_OnCancel))
	First := () => 1, Second := () => 2
	OllamaWV_Show(, , First, Second)
	_LOCH_Equal('setKind("ollama_install","","")', _OllamaWV_Queue[3], "an installation is the default")
	OllamaWV_Show("ollama_install")
	_LOCH_Equal(true, _OllamaWV_OnCancel == First && _OllamaWV_OnRetry == Second, "omitted callbacks are kept")
	_LOWV_Set.Alive := false
	OllamaWV_Show("ollama_install")
	_LOCH_Equal(true, InStr(_LOCH_Take(), "window ") > 0, "a window that is gone is made again")
	_LOCH_Equal(1, _OllamaWV_Queue.Length, "with a queue of its own")
}

_LOWV_Refused() {
	_LOWV_Reset()
	FileDelete(_VendorDir . "\64bit\WebView2Loader.dll")
	OllamaWV_EvalJS("stale()")
	OllamaWV_Show("ollama_install")
	_LOCH_Equal("error The model download window cannot open: WebView2 is required (WebView2Loader.dll is missing).",
		StrSplit(_LOCH_Take(), " | ")[1])
	_LOCH_Equal(false, IsSet(_OllamaWV_Gui))
	_LOCH_Equal("0 21", _OllamaWV_Queue.Length . " " . _OllamaWV_Epoch, "the refused opening still retires what waited")
	for Row in [["BrowserFails", "no browser", ""], ["WatchFails", "no profile", "controller close | "]] {
		_LOWV_Reset()
		_LOWV_Set.%Row[1]% := true
		OllamaWV_Show("ollama_install")
		Text := _LOCH_Take()
		_LOCH_Equal("error WebView2 controller creation failed: " . Row[2] . ". | " . Row[3]
			. "abandon ~\ergopti_ollama_wv_one | destroy", SubStr(Text, InStr(Text, "error ")))
		_LOCH_Equal(false, IsSet(_OllamaWV_Gui) || IsSet(_OllamaWV_WebView), "no window is left behind")
	}
}

_LOWV_Reopened() {
	_LOWV_Open(true)
	OllamaWV_AddLog("old")
	Old := _OllamaWV_Delivery
	_LOWV_Set.Alive := false
	_LOCH_Take()
	OllamaWV_Show("ollama_install", "new")
	_LOCH_Equal(1, InStr(_LOCH_Take(), "timer 0 | window "), "the replaced page's timer stops first")
	_LOCH_Equal("1 0", Old["retired"] . " " . Old["scheduled"])
	_LOCH_Equal("0 0 0", _OllamaWV_Delivery . " " . _OllamaWV_PendingFlush . " " . _OllamaWV_Ready)
	; A debt of the replaced page is dropped with it.
	_LOWV_Open()
	Suspend(true)
	OllamaWV_FlushQueue()
	_LOCH_Equal(true, _OllamaWV_PendingFlush is Map)
	Suspend(false)
	_LOWV_Set.Alive := false
	OllamaWV_Show("ollama_install", "new")
	_LOCH_Equal(0, _OllamaWV_PendingFlush)
}

_LOWV_Alive() {
	_LOWV_Reset()
	_LOWV_Set.Alive := true
	_LOCH_Equal(false, OllamaWV_IsAlive(), "no window was opened")
	_LOWV_Open()
	_LOCH_Equal(true, OllamaWV_IsAlive())
	_LOWV_Set.Alive := false
	_LOCH_Equal(false, OllamaWV_IsAlive())
	_LOWV_Set.Alive := OSError("no answer")
	_LOCH_Equal(false, OllamaWV_IsAlive())
}

_LOWV_Closed() {
	_LOWV_Open(true)
	OllamaWV_AddLog("late")
	_LOCH_Take()
	OllamaWV_Close()
	_LOCH_Equal("timer 0 | " . _LOWV_Closing(), _LOCH_Take(), "the page stops talking before its browser closes")
	_LOCH_Equal(22, _OllamaWV_Epoch)
	_LOCH_Equal(false, IsSet(_OllamaWV_Gui) || IsSet(_OllamaWV_WebView) || IsSet(_OllamaWV_Controller) || IsSet(_OllamaWV_MsgSub)
		|| IsSet(_OllamaWV_Udir))
	_LOCH_Equal("0 0 0 0", _OllamaWV_Ready . " " . _OllamaWV_Queue.Length . " " . _OllamaWV_PendingFlush . " " . _OllamaWV_Delivery)
	OllamaWV_Close()
	_LOCH_Equal("", _LOCH_Take(), "a closed window has nothing left to close")
	; A browser or a window that refuses still leaves no profile behind.
	_LOWV_Open()
	_LOWV_Set.Hooks["close"] := _LOWV_Throw
	_LOWV_Set.Hooks["destroy"] := _LOWV_Throw
	OllamaWV_Close()
	_LOCH_Equal(_LOWV_Closing(), _LOCH_Take())
	; Closing gives the caller's Critical back.
	_LOWV_Open()
	Critical("On")
	OllamaWV_Close()
	Kept := A_IsCritical
	Critical("Off")
	_LOCH_Equal(true, Kept > 0)
	OllamaWV_Close()
	_LOCH_Equal(0, A_IsCritical)
}





; =============================
; =============================
; ======= 4/ Page Calls =======
; =============================
; =============================

_LOWV_Commands() {
	global _OllamaWV_Queue
	_LOWV_Open()
	_OllamaWV_Queue := []
	OllamaWV_SetStep("s"), OllamaWV_SetDetail("d"), OllamaWV_SetProgress(0), OllamaWV_SetProgress(100), OllamaWV_AddLog("l")
	OllamaWV_Update(42), OllamaWV_Update(43, "a", "b", "c"), OllamaWV_SetModel("m"), OllamaWV_SetError("e")
	_LOCH_Equal('setStep("s") | setDetail("d") | setProgress(0) | setProgress(100) | addLog("l") | update(42,"","","",null)'
		. ' | update(43,"a","b","c",null) | setModel("m") | setError("e")', _LOWV_Join(_OllamaWV_Queue))
	for Value in [-1, 101, "50", 50.0, ""]
		_LOCH_Throws(OllamaWV_SetProgress.Bind(Value), ValueError,
			"The bootstrap progress must be a whole percentage from 0 to 100.", "progress " . A_Index)
	_LOCH_Equal(9, _OllamaWV_Queue.Length, "a refused progress is not shown")
	_LOCH_Equal("", _LOCH_Take())
}

_LOWV_Done() {
	global _LOWV_Timers
	_LOWV_Open()
	OllamaWV_Done(false, "why")
	_LOCH_Equal('done(false,"why")', _OllamaWV_Queue[2])
	_LOCH_Equal("", _LOCH_Take(), "a failure stays until it is read")
	OllamaWV_Done(true)
	_LOCH_Equal('done(true,"")', _OllamaWV_Queue[3])
	_LOCH_Equal("timer -1800", _LOCH_Take())
	_LOWV_Timers.RemoveAt(1)
	Closing := _LOWV_Timers[1]
	_LOWV_Fire()
	_LOCH_Equal(false, IsSet(_OllamaWV_Gui), "a success closes by itself")
	OllamaWV_Show()
	Closing()
	_LOCH_Equal(true, IsSet(_OllamaWV_Gui), "but never the window opened after it")
}

_LOWV_Locales() {
	_LOWV_Reset()
	_LOCH_Equal(_LOWV_Locale('{"k":"é"}'), OllamaWV_I18nApplyScript("fr"))
	_LOCH_Equal("", _LOCH_Take())
	for Code in ["absent", "empty"] {
		_LOCH_Equal(_LOWV_Locale("{}"), OllamaWV_I18nApplyScript(Code))
		_LOCH_Equal("error i18n locale file not found: ~\shared\core\i18n\data\locales\" . Code . ".json.", _LOCH_Take())
	}
	_LOCH_Equal(_LOWV_Url("/core/i18n/data/locales/"), OllamaWV_LocalesUrl())
	_LOCH_Equal(_LOWV_Url("/ui/download_window/index.html"), OllamaWV_HtmlUrl())
}





; ===========================
; ===========================
; ======= 5/ Delivery =======
; ===========================
; ===========================

_LOWV_Fifo() {
	global _LOWV_Timers
	_LOWV_Open()
	OllamaWV_AddLog("one")
	Critical("On")
	OllamaWV_AddLog("two")
	Kept := A_IsCritical
	Critical("Off")
	_LOCH_Equal(true, Kept > 0)
	_LOWV_Timers.RemoveAt(1)
	OllamaWV_FlushQueue()
	_LOCH_Equal(0, A_IsCritical)
	_LOCH_Equal("timer -1", _LOCH_Take(), "nothing runs on the flushing thread")
	_LOCH_Equal("0 0", _LOWV_Scripts.Length . " " . _OllamaWV_Queue.Length)
	OllamaWV_AddLog("three")
	_LOCH_Equal("", _LOCH_Take(), "one timer serves every waiting script")
	Expected := [_LOWV_Locale('{"k":"é"}'), 'setKind("ollama_install","","sub")', 'addLog("one")', 'addLog("two")', 'addLog("three")']
	for Script in Expected {
		_LOCH_Equal(1, _LOWV_Timers.Length, "script " . A_Index)
		_LOWV_Fire()
		_LOCH_Equal(A_Index, _LOWV_Scripts.Length, "one script a timer turn")
		_LOCH_Equal(Script, _LOWV_Scripts[A_Index])
		_LOCH_Equal(A_Index < 5 ? "timer -1" : "", _LOCH_Take())
		_LOCH_Equal(0, A_IsCritical)
		if A_Index < 5 {
			_LOCH_Equal("", _OllamaWV_Delivery["prefix"], "a handed script is released")
			if A_Index > 1
				_LOCH_Equal("", _OllamaWV_Delivery["pending"][A_Index - 1])
		}
	}
	_LOCH_Equal("0 1 0 0", _OllamaWV_Delivery["pending"].Length . " " . _OllamaWV_Delivery["head"] . " "
		. _OllamaWV_Delivery["running"] . " " . _OllamaWV_Delivery["scheduled"], "an empty queue starts again")
	OllamaWV_AddLog("four")
	_LOCH_Equal("timer -1", _LOCH_Take())
	OllamaWV_FlushQueue()
	_LOCH_Equal("", _LOCH_Take(), "a page is flushed once")
	_LOWV_Fire()
	_LOCH_Equal('addLog("four")', _LOWV_Scripts[6])
	_LOCH_Equal(6, _LOWV_Scripts.Length)
}

_LOWV_DeliveryPaused() {
	_LOWV_Open(true)
	Suspend(true)
	OllamaWV_AddLog("paused")
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take(), "a pause arms no timer")
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal("timer -1", _LOCH_Take(), "the waiting script leaves at the resume")
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take(), "once")
	Suspend(true)
	_LOWV_Fire()
	_LOCH_Equal("0 0", _LOWV_Scripts.Length . " " . _OllamaWV_Delivery["scheduled"], "a timer fired during a pause runs nothing")
	Suspend(false)
	OllamaWV_OnResume()
	_LOWV_Fire()
	_LOCH_Equal('addLog("paused")', _LOWV_Join(_LOWV_Scripts))
	; Nothing is resumed for a page that was never ready, or is gone.
	_LOWV_Open()
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal(false, _OllamaWV_Ready)
	OllamaWV_Close()
	_LOCH_Take()
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take())
}

_LOWV_DeliveryNested() {
	; The browser's observer may talk to the page while a script is handed over.
	_LOWV_Open(true)
	OllamaWV_AddLog("a")
	Epoch := _OllamaWV_Epoch
	_LOWV_Set.Hooks["script"] := () => (OllamaWV_AddLog("b"), OllamaWV_RunScript(Epoch))
	_LOCH_Take()
	_LOWV_Fire()
	_LOCH_Equal('addLog("a")', _LOWV_Join(_LOWV_Scripts), "the running script is not interrupted by the next")
	_LOCH_Equal("timer -1", _LOCH_Take(), "which gets its own turn")
	_LOWV_Fire()
	_LOCH_Equal('addLog("a") | addLog("b")', _LOWV_Join(_LOWV_Scripts))
	; The window closes while its script is handed over.
	OllamaWV_AddLog("c"), OllamaWV_AddLog("d")
	Old := _OllamaWV_Delivery
	_LOWV_Set.Hooks["script"] := () => OllamaWV_Close()
	_LOCH_Take()
	_LOWV_Fire()
	_LOCH_Equal("timer 0 | " . _LOWV_Closing(), _LOCH_Take())
	_LOCH_Equal('addLog("c") 2 0', Old["pending"][1] . " " . Old["pending"].Length . " " . Old["running"],
		"a retired queue is left as it was")
	; A timer of the closed window runs nothing in the next one.
	_LOWV_Open(true)
	OllamaWV_AddLog("next")
	OllamaWV_RunScript(_OllamaWV_Epoch - 1)
	_LOCH_Equal("0 1", _LOWV_Scripts.Length . " " . _OllamaWV_Delivery["scheduled"])
	; Nothing waits: a spare turn hands over nothing.
	_LOWV_Fire()
	OllamaWV_RunScript(_OllamaWV_Epoch)
	_LOCH_Equal('addLog("next")', _LOWV_Join(_LOWV_Scripts))
	; A page without a delivery owner has nothing to run.
	_LOWV_Open()
	OllamaWV_RunScript(_OllamaWV_Epoch)
	_LOCH_Equal(0, _LOWV_Scripts.Length)
}

_LOWV_TimerRefused() {
	_LOWV_Open(true)
	_LOWV_Set.TimerFails := true
	_LOCH_Throws(() => OllamaWV_AddLog("kept"), OSError, "no timer left", "the refusal is not hidden")
	_LOWV_Set.TimerFails := false
	_LOCH_Equal(0, _OllamaWV_Delivery["scheduled"])
	_LOCH_Take()
	OllamaWV_AddLog("after")
	_LOCH_Equal("timer -1", _LOCH_Take())
	_LOWV_Fire(), _LOWV_Fire()
	_LOCH_Equal('addLog("kept") | addLog("after")', _LOWV_Join(_LOWV_Scripts), "the unsent script keeps its place")
	; The window closes just as its timer is armed.
	Old := _OllamaWV_Delivery
	_LOWV_Set.Hooks["timer"] := () => OllamaWV_Close()
	_LOCH_Take()
	OllamaWV_AddLog("y")
	_LOCH_Equal("timer -1 | timer 0 | " . _LOWV_Closing() . " | timer 0", _LOCH_Take())
	_LOCH_Equal("0 0", _LOWV_Timers.Length . " " . Old["scheduled"], "no timer outlives the window")
}

_LOWV_OwnerRequired() {
	global _OllamaWV_Delivery
	Message := "A ready Ollama page requires its exact script delivery owner."
	_LOWV_Open(true)
	Good := _OllamaWV_Delivery
	_LOCH_Equal(true, _OllamaWV_DeliveryCurrent(Good) ? true : false)
	for Change in [["retired", true], ["epoch", Good["epoch"] + 1], ["view", {}]] {
		Bad := Good.Clone()
		Bad[Change[1]] := Change[2]
		_OllamaWV_Delivery := Bad
		_LOCH_Throws(() => OllamaWV_AddLog("x"), Error, Message, Change[1])
		_LOCH_Equal(false, _OllamaWV_DeliveryCurrent(Good) ? true : false, "an owner that is not the installed one")
	}
	_OllamaWV_Delivery := 0
	_LOCH_Throws(() => OllamaWV_AddLog("x"), Error, Message, "no owner")
	_LOCH_Equal("0 0", Good["pending"].Length . " " . A_IsCritical, "nothing is queued for a page without an owner")
	_LOCH_Equal("", _LOCH_Take())
}





; ==============================
; ==============================
; ======= 6/ First Flush =======
; ==============================
; ==============================

_LOWV_FlushPaused() {
	global _OllamaWV_PendingFlush
	_LOWV_Open()
	Suspend(true)
	OllamaWV_FlushQueue()
	OllamaWV_AddLog("later")
	_LOCH_Equal("0 21", _OllamaWV_Ready . " " . _OllamaWV_PendingFlush["epoch"], "a pause remembers the page was ready")
	OllamaWV_OnResume()
	_LOCH_Equal(false, _OllamaWV_Ready, "nothing is flushed before the resume")
	_LOCH_Equal("", _LOCH_Take())
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal(true, _OllamaWV_Ready)
	_LOCH_Equal("timer -1", _LOCH_Take())
	_LOCH_Equal("0 2", _LOCH_Show(_OllamaWV_PendingFlush) . " " . _OllamaWV_Delivery["pending"].Length)
	; A page that became ready meanwhile only settles the debt.
	_OllamaWV_PendingFlush := Map("epoch", 21, "view", _OllamaWV_WebView, "queue", _OllamaWV_Queue)
	OllamaWV_OnResume()
	_LOCH_Equal("0", _LOCH_Show(_OllamaWV_PendingFlush))
	_LOCH_Equal("", _LOCH_Take())
}

_LOWV_FlushStale() {
	global _OllamaWV_WebView, _OllamaWV_PendingFlush
	View := _LOWV_Open()
	OllamaWV_FlushQueue(20)
	_LOCH_Equal(false, _OllamaWV_Ready, "an older window's timer")
	_OllamaWV_WebView := unset
	OllamaWV_FlushQueue()
	_LOCH_Equal(false, _OllamaWV_Ready, "no page yet")
	_OllamaWV_WebView := View
	; A debt of another window, page or queue flushes nothing.
	for Change in [["epoch", 20], ["view", {}], ["queue", []]] {
		Owner := Map("epoch", 21, "view", View, "queue", _OllamaWV_Queue)
		Owner[Change[1]] := Change[2]
		_OllamaWV_PendingFlush := Owner
		OllamaWV_OnResume()
		_LOCH_Equal(false, _OllamaWV_Ready, "debt " . A_Index)
		_LOCH_Equal(true, _OllamaWV_PendingFlush == Owner)
	}
	; Only the flush that read the debt may consume it.
	_OllamaWV_PendingFlush := 0
	_OllamaWV_FlushOwned(Map("epoch", 21, "view", View, "queue", _OllamaWV_Queue), Map())
	_LOCH_Equal(false, _OllamaWV_Ready)
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal(0, A_IsCritical)
}

/** Flushes a page whose words cannot be read, Action running meanwhile. */
_LOWV_FlushDuring(Action) {
	global _I18nLocale
	_LOWV_Open()
	_I18nLocale := "absent"
	_LOWV_Set.Hooks["error"] := Action
	OllamaWV_FlushQueue()
}

_LOWV_FlushInterrupted() {
	_LOWV_FlushDuring(() => OllamaWV_AddLog("during"))
	_LOCH_Equal(true, _OllamaWV_Ready)
	_LOCH_Equal('setKind("ollama_install","","sub") | addLog("during")', _LOWV_Join(_OllamaWV_Delivery["pending"]))
	_LOWV_FlushDuring(() => OllamaWV_Close())
	_LOCH_Equal("0 0", _OllamaWV_Ready . " " . _LOCH_Show(_OllamaWV_Delivery), "a closed window is not made ready")
	_LOWV_FlushDuring(() => Suspend(true))
	_LOCH_Equal(false, _OllamaWV_Ready, "a pause meanwhile keeps the debt")
	_LOCH_Equal(true, _OllamaWV_PendingFlush is Map && _OllamaWV_PendingFlush["queue"] == _OllamaWV_Queue)
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal("1 0", _OllamaWV_Ready . " " . _LOCH_Show(_OllamaWV_PendingFlush), "until the resume")
	; A newer debt recorded meanwhile is neither overwritten nor consumed.
	Newer := Map("epoch", 21, "view", 0, "queue", 0)
	_LOWV_FlushDuring(() => (Suspend(true), _LOWV_SetDebt(Newer)))
	_LOCH_Equal(true, _OllamaWV_PendingFlush == Newer)
	_LOWV_FlushDuring(() => _LOWV_SetDebt(Newer))
	_LOCH_Equal(true, _OllamaWV_Ready && _OllamaWV_PendingFlush == Newer)
	; A nested flush wins, and its delivery is kept.
	Won := []
	_LOWV_FlushDuring(() => (OllamaWV_FlushQueue(), Won.Push(_OllamaWV_Delivery)))
	_LOCH_Equal(true, _OllamaWV_Delivery == Won[1])
	_LOCH_Equal(0, _OllamaWV_Delivery["retired"])
	; The queue was replaced under the same window.
	_LOWV_FlushDuring(() => _LOWV_SetQueue([]))
	_LOCH_Equal(false, _OllamaWV_Ready)
	_LOCH_Equal(0, A_IsCritical)
}

_LOWV_SetDebt(Debt) {
	global _OllamaWV_PendingFlush
	_OllamaWV_PendingFlush := Debt
}

_LOWV_SetQueue(Queue) {
	global _OllamaWV_Queue
	_OllamaWV_Queue := Queue
}





; =======================================
; =======================================
; ======= 7/ Messages And Updates =======
; =======================================
; =======================================

_LOWV_Messages() {
	View := _LOWV_Open()
	_LOWV_Send(View, "cancel")
	_LOCH_Equal(_LOWV_Closing(), _LOCH_Take(), "cancel closes without a callback")
	View := _LOWV_Open()
	for Message in ["retry", "unknown", ""]
		_LOWV_Send(View, Message)
	_LOCH_Equal("", _LOCH_Take())
	_LOWV_Send(View, "terminal")
	_LOCH_Equal("run system cmd.exe", _LOCH_Take())
	OllamaWV_Show(, , () => _LOCH_Note("cancelled"), () => _LOCH_Note("retried"))
	_LOWV_Send(View, "retry")
	_LOCH_Equal("retried", _LOCH_Take(), "a retry keeps the window")
	_LOCH_Equal(true, IsSet(_OllamaWV_Gui))
	_LOWV_Send(View, "cancel")
	_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take(), "the window is closed before the caller is told")
	View := _LOWV_Open()
	_LOWV_Send(View, "ready")
	_LOCH_Equal(true, _OllamaWV_Ready)
	; A payload that cannot be read is no message.
	View := _LOWV_Open()
	OllamaWV_OnWebMessage(View, {TryGetWebMessageAsString: _LOWV_Throw})
	_LOCH_Equal("0 ", _OllamaWV_Ready . " " . _LOCH_Take())
	_LOCH_Equal(true, View.Receive == OllamaWV_OnWebMessage, "the subscription is this handler")
}

/** What a retry does when Action runs at Hook, or before it when Hook is "". */
_LOWV_RetryDuring(Hook, Action, Sender := 0) {
	View := _LOWV_Open()
	OllamaWV_Show(, , () => _LOCH_Note("cancelled"), () => _LOCH_Note("retried"))
	if Hook == ""
		Action()
	else
		_LOWV_Set.Hooks[Hook] := Action
	_LOWV_Send(View, "retry", Sender)
	Suspend(false)
	return _LOCH_Take()
}

_LOWV_MessageRefused() {
	_LOCH_Equal("retried", _LOWV_RetryDuring("", () => 0))
	_LOCH_Equal("", _LOWV_RetryDuring("", () => 0, {}), "another page")
	_LOCH_Equal("", _LOWV_RetryDuring("", () => Suspend(true)), "a paused driver")
	_LOCH_Equal("", _LOWV_RetryDuring("", _LOWV_DropView), "a page that is gone")
	; Whatever changes at each step of the reading retires the message.
	for Hook in ["sender", "read", "info"] {
		_LOCH_Equal("", _LOWV_RetryDuring(Hook, () => Suspend(true)), "paused at " . Hook)
		_LOCH_Equal("", _LOWV_RetryDuring(Hook, _LOWV_NextEpoch), "another window at " . Hook)
		_LOCH_Equal("", _LOWV_RetryDuring(Hook, _LOWV_DropView), "no page at " . Hook)
		_LOCH_Equal("", _LOWV_RetryDuring(Hook, _LOWV_OtherView), "another page at " . Hook)
	}
}

_LOWV_NextEpoch() {
	global _OllamaWV_Epoch
	_OllamaWV_Epoch += 1
}

_LOWV_DropView() {
	global _OllamaWV_WebView
	_OllamaWV_WebView := unset
}

_LOWV_OtherView() {
	global _OllamaWV_WebView
	_OllamaWV_WebView := _LOWV_View()
}

/** The update window open and shown, with nothing recorded yet. */
_LOWV_Presented(Tag) {
	_LOWV_Reset()
	_LOCH_Equal(true, UpdateDownloadProgressWindow.Show(Tag, () => _LOCH_Note("cancelled")))
	_LOWV_Set.Alive := true
	_LOCH_Take()
}

_LOWV_Presenter() {
	global _OllamaWV_Epoch
	Window := UpdateDownloadProgressWindow
	_LOWV_Open()
	_OllamaWV_Epoch := 1
	_LOCH_Equal(false, Window.Current(), "a window it did not open")
	_LOCH_Equal(false, Window.Show("v1", 0), "is left to its owner")
	Window.Update(5), Window.Done(true, "x"), Window.Close()
	_LOCH_Equal(1, _OllamaWV_Queue.Length)
	_LOCH_Equal("", _LOCH_Take())
	_LOWV_Presented("v2")
	_LOCH_Equal('setKind("app_update","","") | setModel("Ergoptia v2")', _LOWV_Join(_OllamaWV_Queue))
	_LOCH_Equal(true, Window.Current())
	Window.Update(7)
	_LOCH_Equal('update(7,"","","",null)', _OllamaWV_Queue[3])
	_LOWV_Set.Alive := false
	Window.Update(8)
	_LOCH_Equal(3, _OllamaWV_Queue.Length, "a hidden window is not updated")
	_LOWV_Set.Alive := true
	Window.Done(false, "why")
	_LOCH_Equal('done(false,"why")', _OllamaWV_Queue[4])
	_OllamaWV_Epoch := 1
	_LOCH_Equal(false, Window.Current(), "an ended update shows nothing more")
	_LOWV_Presented("v3")
	Window.Done(true, "ok")
	_LOCH_Equal('done(true,"ok")', _OllamaWV_Queue[3])
	_LOCH_Equal("timer -1800", _LOCH_Take())
	_LOWV_Presented("v4")
	Window.Close()
	_LOCH_Equal(_LOWV_Closing(), _LOCH_Take())
	OllamaWV_Show()
	_OllamaWV_Epoch := 1
	_LOCH_Take()
	Window.Close()
	_LOCH_Equal("", _LOCH_Take(), "a closed presenter closes no other window")
	_LOWV_Presented("v5")
	_LOWV_Send(_OllamaWV_WebView, "cancel")
	_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take())
}

for _LOWV_Row in [["open", _LOWV_OpenOrder], ["again", _LOWV_ShowAgain], ["refused", _LOWV_Refused],
	["reopened", _LOWV_Reopened], ["alive", _LOWV_Alive], ["closed", _LOWV_Closed], ["commands", _LOWV_Commands],
	["done", _LOWV_Done], ["locales", _LOWV_Locales], ["fifo", _LOWV_Fifo], ["paused", _LOWV_DeliveryPaused],
	["nested", _LOWV_DeliveryNested], ["timer", _LOWV_TimerRefused], ["owner", _LOWV_OwnerRequired],
	["flush-paused", _LOWV_FlushPaused], ["flush-stale", _LOWV_FlushStale], ["flush-interrupted", _LOWV_FlushInterrupted],
	["messages", _LOWV_Messages], ["message-refused", _LOWV_MessageRefused], ["presenter", _LOWV_Presenter]]
	_LOCH_Case(_LOWV_Row*)
_LOCH_RunAll()
