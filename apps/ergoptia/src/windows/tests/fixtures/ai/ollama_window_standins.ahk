; tests/fixtures/ai/ollama_window_standins.ahk

; ==============================================================================
; MODULE: Ollama Download Window Stand-Ins
; DESCRIPTION:
; Recording stand-ins of the native window, the browser, the timers and the
; services the download window calls, and the setup its cases share. No window
; opens, no browser starts and no timer runs: a case fires each timer itself.
; ==============================================================================

#Requires AutoHotkey v2.0

global _VendorDir := A_Args[1] . "\vendor"
global _SharedDir := A_Args[1] . "\shared"
global _I18nLocale := "fr"
; The armed timers in order, and what a case makes a stand-in do.
global _LOWV_Timers := []
global _LOWV_Set := 0
; The information lines logged, in order.
global _LOWV_Infos := []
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
		if Values[1] . Values[3] . Values[5] . Values[7] != "UIntUIntPtrUInt"
			throw TypeError("the work area was asked with other argument types")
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
	; A failed case leaves its window open: the exit then releases it after the record,
	; and an error raised there would hold the child before its report is read.
	__Delete() {
		if IsSet(_LOCH_Events)
			_LOCH_Note("unsubscribe")
	}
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

LoggerInfo(Tag, Text, *) {
	global _LOWV_Infos
	_LOWV_Infos.Push(_LOWV_Short(Text))
	_LOWV_Hook("info")
}

LoggerError(Tag, Text, Values*) {
	_LOCH_Note("error " . _LOWV_Short(Format(Text, Values*)))
	_LOWV_Hook("error")
}





; ========================
; ========================
; ======= 2/ Setup =======
; ========================
; ========================

; What the update window remembers before it opens for the first time.
global _LOWV_NeverOpened := UpdateDownloadProgressWindow.Epoch

/** A closed window, the files it needs, and stand-ins that all succeed. */
_LOWV_Reset() {
	global _LOWV_NeverOpened, _LOWV_Set, _LOWV_Timers, _LOWV_Scripts, _LOWV_Infos, _OllamaWV_OnCancel, _OllamaWV_OnRetry, _I18nLocale, _OllamaWV_Epoch
	Suspend(false)
	_LOWV_Set := {Alive: false, TimerFails: false, BrowserFails: false, WatchFails: false, Hooks: Map(), Window: 0, Controller: 0}
	OllamaWV_Close()
	_OllamaWV_OnCancel := unset, _OllamaWV_OnRetry := unset
	_OllamaWV_Epoch := 20, _I18nLocale := "fr"
	UpdateDownloadProgressWindow.Epoch := _LOWV_NeverOpened
	_LOWV_Timers := [], _LOWV_Scripts := [], _LOWV_Infos := []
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
