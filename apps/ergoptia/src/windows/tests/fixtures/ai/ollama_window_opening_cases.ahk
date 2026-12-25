; tests/fixtures/ai/ollama_window_opening_cases.ahk

; ==============================================================================
; MODULE: Ollama Download Window Opening Cases
; DESCRIPTION:
; The window from its opening to its close, and the commands it hands to its
; page, over the shared stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Window =======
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
	_LOCH_Equal("Window position: w460 h420 " . Place . " (wa_r=1920 wa_b=1040 dpi=" . A_ScreenDPI . "). | i18n seed injected: base="
		. _LOWV_Short(_LOWV_Url("/core/i18n/data/locales/")) . " locale=fr. | WebView navigating to: "
		. _LOWV_Short(_LOWV_Url("/ui/download_window/index.html")) . ".", _LOWV_Join(_LOWV_Infos), "the opening tells what it does")
	_LOCH_Equal(PageBackgroundOf(WebView_AppsAreDark()), _LOWV_Set.Window.BackColor, "the window has the page's colour")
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

; The scaled window keeps its gap from both edges at every scale of the screen.
_LOWV_Place() {
	for Row in [[96, "x1450 y610"], [120, "x1335 y505"], [144, "x1220 y400"], [192, "x990 y190"]]
		_LOCH_Equal("w460 h420 " . Row[2], _OllamaWV_Place(1920, 1040, Row[1]), Row[1] . " dots per inch")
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
	; A page that became ready during a pause owes nothing once closed.
	_LOWV_Open()
	Suspend(true)
	OllamaWV_FlushQueue()
	Suspend(false)
	OllamaWV_Close()
	_LOCH_Equal(0, _OllamaWV_PendingFlush)
	_LOCH_Take()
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
; ======= 2/ Page Calls =======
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
	_LOWV_RelativePage()
}

; A shared folder given from the working one still makes a whole address.
_LOWV_RelativePage() {
	global _SharedDir
	Shared := _SharedDir, Folder := A_WorkingDir
	Expected := OllamaWV_HtmlUrl()
	try {
		SetWorkingDir(A_Args[1])
		_SharedDir := "shared"
		_LOCH_Equal(Expected, OllamaWV_HtmlUrl())
	} finally _SharedDir := Shared, SetWorkingDir(Folder)
}

/** Notes when it is released, and whether the thread could be interrupted then. */
class _LOWV_Freed {
	__New(Name) => this.Name := Name
	__Delete() => _LOCH_Note(this.Name . " freed " . (A_IsCritical ? "too early" : "last"))
}

/** A detached owner is released once the native cleanup is over: its release may run anything. */
_LOWV_Released() {
	global _OllamaWV_Queue, _OllamaWV_PendingFlush, _OllamaWV_WebView
	_LOWV_Open()
	_OllamaWV_Queue := [_LOWV_Freed("queue")]
	OllamaWV_Close()
	_LOCH_Equal(_LOWV_Closing() . " | queue freed last", _LOCH_Take())
	_LOWV_Open()
	_OllamaWV_PendingFlush := _LOWV_Freed("debt")
	OllamaWV_Close()
	_LOCH_Equal(_LOWV_Closing() . " | debt freed last", _LOCH_Take())
	_LOWV_Open()
	_OllamaWV_WebView := _LOWV_Freed("view")
	OllamaWV_Close()
	_LOCH_Equal(_LOWV_Closing() . " | view freed last", _LOCH_Take())
	for Name in ["queue", "debt"] {
		_LOWV_Open()
		if Name == "queue"
			_OllamaWV_Queue := [_LOWV_Freed(Name)]
		else
			_OllamaWV_PendingFlush := _LOWV_Freed(Name)
		OllamaWV_Create("ollama_install", "")
		_LOCH_Equal(true, InStr(_LOCH_Take(), " | " . Name . " freed last") > 0, "the replaced " . Name)
	}
}
