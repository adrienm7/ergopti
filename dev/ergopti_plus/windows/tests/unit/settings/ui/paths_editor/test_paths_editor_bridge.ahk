; tests/unit/settings/ui/paths_editor/test_paths_editor_bridge.ahk

; ==============================================================================
; MODULE: Paths Editor Page Bridge Tests
; DESCRIPTION:
; What the folders page is sent and what each message of the page makes the
; editor do: the initData call, the folder pick result, the pushed scripts and
; the session ownership of every deferred action.
;
; FEATURES & RATIONALE:
; 1. A recording web view stands for the browser; no browser is launched.
; 2. Deferred actions are pumped with a short sleep, then observed by effect.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness and world =======
; ====================================
; ====================================

class _PEB_View {
	__New() {
		this.Scripts := []
	}
	ExecuteScriptAsync(Script) {
		this.Scripts.Push(Script)
		return { onSettled: (*) => 0 }
	}
}

class _PEB_Args {
	__New(Text) {
		this.Text := Text
	}
	TryGetWebMessageAsString() => this.Text
}

class _PEB_Window {
	__New() {
		this.Destroyed := 0, this.Hidden := 0
	}
	Destroy() {
		this.Destroyed += 1
	}
	Hide() {
		this.Hidden += 1
	}
}

; Runs Callback with a private editor state whose page is a recording view.
_PEB_World(Callback) {
	global _ConfigDir, _DefaultConfigDir, _LogsDir, _DefaultLogsDir, _I18nLocale
	global _PathsEdWeb_SessionEpoch, _PathsEdWeb_WebView, _PathsEdWeb_Gui, _PathsEdWeb_ResetDone
	Saved := [_ConfigDir ?? unset, _DefaultConfigDir ?? unset, _LogsDir ?? unset,
		_DefaultLogsDir ?? unset, _I18nLocale ?? unset, _PathsEdWeb_SessionEpoch,
		_PathsEdWeb_WebView ?? unset, _PathsEdWeb_Gui, _PathsEdWeb_ResetDone]
	View := _PEB_View()
	try {
		_ConfigDir := "C:\Users\Test\conf\"
		_DefaultConfigDir := "C:\Users\Test\default\"
		_LogsDir := "D:\logs\mine\"
		_DefaultLogsDir := "C:\Local\logs\"
		_I18nLocale := "fr"
		_PathsEdWeb_SessionEpoch := 500
		_PathsEdWeb_WebView := View
		_PathsEdWeb_Gui := 0
		_PathsEdWeb_ResetDone := false
		Callback.Call(View)
	} finally {
		_ConfigDir := Saved.Has(1) ? Saved[1] : unset
		_DefaultConfigDir := Saved.Has(2) ? Saved[2] : unset
		_LogsDir := Saved.Has(3) ? Saved[3] : unset
		_DefaultLogsDir := Saved.Has(4) ? Saved[4] : unset
		_I18nLocale := Saved.Has(5) ? Saved[5] : unset
		_PathsEdWeb_SessionEpoch := Saved[6]
		_PathsEdWeb_WebView := Saved.Has(7) ? Saved[7] : unset
		_PathsEdWeb_Gui := Saved[8]
		_PathsEdWeb_ResetDone := Saved[9]
	}
}

; The editor answers from a one-shot timer, so the script thread has to yield to it.
_PEB_Flush() {
	Sleep(60) ; host-bound: the handler's own SetTimer can only fire while this thread sleeps
}

_PEB_Post(Json, Epoch := 500) {
	_PathsEdWeb_OnWebMessage(Epoch, 0, _PEB_Args(Json))
	_PEB_Flush()
}





; ==============================
; ==============================
; ======= 2/ Page data =========
; ==============================
; ==============================

_PEB_ExpectedInitData() {
	Keys := ["menu.paths.window_title", "paths_editor.heading", "paths_editor.subtitle",
		"paths_editor.label_config_dir", "paths_editor.label_logs_dir",
		"paths_editor.hint_logs_dir", "paths_editor.tag_default", "paths_editor.default_label",
		"paths_editor.tag_modified", "paths_editor.btn_browse", "paths_editor.btn_reset",
		"paths_editor.btn_cancel", "paths_editor.btn_save"]
	Strings := ""
	for Key in Keys
		Strings .= (Strings == "" ? "" : ",") . JsonStringLiteral(Key) . ":" . JsonStringLiteral(t(Key))
	return 'if(window.initData)window.initData({configDir:"C:/Users/Test/conf/",'
		. 'defaultConfigDir:"C:/Users/Test/default/",logsDir:"D:/logs/mine/",'
		. 'defaultLogsDir:"C:/Local/logs/",strings:{' . Strings . '}})'
}

_PEB_InitData(View) {
	AssertEqual(_PEB_ExpectedInitData(), _PathsEdWeb_InitDataJs())
	_PathsEdWeb_PushInitData()
	AssertEqual(1, View.Scripts.Length)
	AssertEqual(_PEB_ExpectedInitData(), View.Scripts[1])
}
Test("paths editor: the page receives both folders, both defaults and every label",
	_PEB_World.Bind(_PEB_InitData))

_PEB_PageSeeds(View) {
	AssertEqual('window._i18n_locale="fr";' . ReadingPrefs_SeedScript(), _PathsEdWeb_SeedScript())
	Url := _PathsEdWeb_HtmlUrl()
	AssertTrue(RegExMatch(Url, "^https://ergopti\.paths/ui/paths_editor/index\.html\?cb=\d+$"), Url)
}
Test("paths editor: the page is seeded with the locale and loaded from its virtual host",
	_PEB_World.Bind(_PEB_PageSeeds))

_PEB_EvalWithoutView(View) {
	global _PathsEdWeb_WebView
	_PathsEdWeb_WebView := unset
	_PathsEdWeb_Eval("x()")
	_PathsEdWeb_WebView := View
	_PathsEdWeb_Eval("y()")
	AssertEqual(1, View.Scripts.Length, "nothing is sent while no page exists")
	AssertEqual("y()", View.Scripts[1])
	AssertEqual(JsonStringLiteral('a"b\c'), _PathsEdWeb_JsStr('a"b\c'))
}
Test("paths editor: scripts reach the page only while it exists", _PEB_World.Bind(_PEB_EvalWithoutView))





; =================================
; =================================
; ======= 3/ Folder picker ========
; =================================
; =================================

_PEB_Pick(Calls, Answer, Args*) {
	Calls.Push(Args)
	return Answer
}

_PEB_Browse(Target, Answer, ExpectedStart, ExpectedScript, View) {
	global _ConfigDir, _LogsDir
	_ConfigDir := "  C:/Users/Test/conf/  "
	Calls := []
	_PathsEdWeb_Browse(Target, _PEB_Pick.Bind(Calls, Answer), _PathsEdWeb_Eval)
	AssertEqual(1, Calls.Length)
	AssertEqual(ExpectedStart, Calls[1][1], "the picker opens on the edited folder")
	AssertEqual(1, Calls[1][2])
	AssertEqual(t("dialog.config_folder.select_title"), Calls[1][3])
	AssertEqual(t("dialog.config_folder.select_title"), Calls[1][4])
	AssertEqual(0, Calls[1][5])
	AssertEqual(ExpectedScript == "" ? 0 : 1, View.Scripts.Length)
	if ExpectedScript != ""
		AssertEqual(ExpectedScript, View.Scripts[1])
}
Test("paths editor: browsing the configuration folder returns the pick with a trailing slash",
	_PEB_World.Bind(_PEB_Browse.Bind("config", "E:\New\Folder", "*C:\Users\Test\conf\",
		'if(window.applyBrowseResult)window.applyBrowseResult("E:/New/Folder/","config")')))
Test("paths editor: browsing the logs folder keeps the picked folder's single trailing slash",
	_PEB_World.Bind(_PEB_Browse.Bind("logs", "E:\Logs\", "*D:\logs\mine\",
		'if(window.applyBrowseResult)window.applyBrowseResult("E:/Logs/","logs")')))
Test("paths editor: a cancelled folder pick changes nothing on the page",
	_PEB_World.Bind(_PEB_Browse.Bind("config", "", "*C:\Users\Test\conf\", "")))





; ====================================
; ====================================
; ======= 4/ Messages of the page ====
; ====================================
; ====================================

_PEB_Ready(View) {
	_PEB_Post('{"action":"ready"}')
	AssertEqual(1, View.Scripts.Length)
	AssertEqual(_PEB_ExpectedInitData(), View.Scripts[1])
}
Test("paths editor: a ready page is sent its data", _PEB_World.Bind(_PEB_Ready))

_PEB_NavigationCompleted(View) {
	_PathsEdWeb_OnNavigationCompleted(500, 0, 0)
	_PEB_Flush()
	AssertEqual(1, View.Scripts.Length)
	AssertEqual(_PEB_ExpectedInitData(), View.Scripts[1])
	_PathsEdWeb_OnNavigationCompleted(499, 0, 0)
	_PEB_Flush()
	AssertEqual(1, View.Scripts.Length, "a retired session sends nothing")
}
Test("paths editor: the end of the page load sends the data of the current session only",
	_PEB_World.Bind(_PEB_NavigationCompleted))

_PEB_Ignored(Json, Epoch, View) {
	global _PathsEdWeb_Gui
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	_PEB_Post(Json, Epoch)
	AssertEqual(0, View.Scripts.Length)
	AssertEqual(0, Window.Destroyed, "the editor stays open")
}
Test("paths editor: a message of a retired session is ignored",
	_PEB_World.Bind(_PEB_Ignored.Bind('{"action":"cancel"}', 499)))
Test("paths editor: an unknown action is ignored",
	_PEB_World.Bind(_PEB_Ignored.Bind('{"action":"reset"}', 500)))
Test("paths editor: a message without an action is ignored",
	_PEB_World.Bind(_PEB_Ignored.Bind('{"target":"logs"}', 500)))
Test("paths editor: a message that is not an object is ignored",
	_PEB_World.Bind(_PEB_Ignored.Bind('["cancel"]', 500)))
Test("paths editor: a message that is not JSON is ignored",
	_PEB_World.Bind(_PEB_Ignored.Bind('{"action":', 500)))

_PEB_Cancel(View) {
	global _PathsEdWeb_Gui, _PathsEdWeb_SessionEpoch
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	_PEB_Post('{"action":"cancel"}')
	AssertEqual(1, Window.Destroyed, "cancel destroys the window")
	AssertEqual(501, _PathsEdWeb_SessionEpoch, "the session is retired")
}
Test("paths editor: the page's cancel closes the window", _PEB_World.Bind(_PEB_Cancel))

_PEB_SessionCall(View) {
	Seen := []
	AssertEqual(true, _PathsEdWeb_SessionCall(500, (A, B) => Seen.Push(A . B), "x", "y"))
	AssertEqual(false, _PathsEdWeb_SessionCall(501, (A) => Seen.Push(A), "z"))
	AssertEqual(1, Seen.Length)
	AssertEqual("xy", Seen[1])
}
Test("paths editor: a deferred action runs only for the current session", _PEB_World.Bind(_PEB_SessionCall))

_PEB_StartupCurrent(View) {
	global _PathsEdWeb_Gui, _PathsEdWeb_ResetDone
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	AssertTrue(_PathsEdWeb_StartupCurrent(500, Window))
	AssertFalse(_PathsEdWeb_StartupCurrent(499, Window), "another session")
	AssertFalse(_PathsEdWeb_StartupCurrent(500, _PEB_Window()), "another window")
	_PathsEdWeb_ResetDone := true
	AssertFalse(_PathsEdWeb_StartupCurrent(500, Window), "a torn down session")
}
Test("paths editor: a startup continues only for its own live window", _PEB_World.Bind(_PEB_StartupCurrent))
