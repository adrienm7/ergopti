; tests/unit/settings/ui/paths_editor/test_paths_editor_requests.ahk

; ==============================================================================
; MODULE: Folders Editor Page Request Tests
; DESCRIPTION:
; When each request of the page runs, what a caller that names no folder gets,
; what the log says of a refusal, and where a save makes the locator's folder.
;
; FEATURES & RATIONALE:
; 1. The timer the bridge arms is recorded, so the period itself is seen.
; 2. The harnesses of the bridge, save and outcome tests build every world.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ When requests run =======
; ====================================
; ====================================

; Records the periods the page's messages arm, without starting a timer.
_PEQ_Armed(Send) {
	Periods := [], Seams := _TXM_Seams()
	try {
		Seams.Stub(SetTimer, (Callback, Period := "none", *) => Periods.Push(Period))
		Send.Call()
	} finally Seams.Restore()
	return _PEO_Join(Periods)
}

; Work done inside WebView2's own callback would freeze the page: every request
; runs once, as soon as the callback has returned.
_PEQ_Deferred(View) {
	for Json in ['{"action":"ready"}', '{"action":"browse"}', '{"action":"save"}', '{"action":"cancel"}']
		AssertEqual("-1`n", _PEQ_Armed(_PathsEdWeb_OnWebMessage.Bind(500, 0, _PEB_Args(Json))), Json)
	AssertEqual("-1`n", _PEQ_Armed(() => _PathsEdWeb_OnNavigationCompleted(500, 0, 0)))
	AssertEqual("", _PEQ_Armed(() => _PathsEdWeb_OnWebMessage(500, 0, _PEB_Args('{"action":"other"}'))))
}
Test("paths request: each request runs once, right after the browser's call", _PEB_World.Bind(_PEQ_Deferred))

_PEQ_RetiredPage(View) {
	Reads := []
	Args := { TryGetWebMessageAsString: (*) => (Reads.Push(1), '{"action":"cancel"}') }
	_PathsEdWeb_OnWebMessage(499, 0, Args)
	AssertEqual(0, Reads.Length, "the message of a page already gone is not even read")
	_PathsEdWeb_OnWebMessage(500, 0, { TryGetWebMessageAsString: (*) => _TXM_Thrower("no text")() })
	AssertEqual(0, View.Scripts.Length)
}
Test("paths request: a page already gone is not read", _PEB_World.Bind(_PEQ_RetiredPage))





; ======================================
; ======================================
; ======= 2/ Answers to the page =======
; ======================================
; ======================================

_PEQ_BrowseDefaults(View) {
	Seams := _TXM_Seams()
	try {
		Seams.Stub(Ui_DirSelect, (*) => "E:\New")
		_PathsEdWeb_Browse()
	} finally Seams.Restore()
	AssertEqual('if(window.applyBrowseResult)window.applyBrowseResult("E:/New/","config")', View.Scripts[1])
	AssertEqual(false, _PathsEdWeb_Browse("logs", (*) => ""), "a canceled pick answers that nothing was chosen")
	AssertEqual(1, View.Scripts.Length)
}
Test("paths request: a pick that names no folder is for the configuration", _PEB_World.Bind(_PEQ_BrowseDefaults))

_PEQ_PageFails(View) {
	Lines := [], Seams := _TXM_Seams()
	View.DefineProp("ExecuteScriptAsync", { Call: _TXM_Thrower("gone") })
	try {
		Seams.Logs(Lines)
		_PathsEdWeb_Eval("x()")
	} finally Seams.Restore()
	AssertEqual("ERROR|WebViewScript|PathsEditor: script operation failed (phase=native, script_length=3, "
		. "error_type=Error, code=0).`n", _PEO_Join(Lines))
}
Test("paths request: a page that refuses a script is named in the log", _PEB_World.Bind(_PEQ_PageFails))





; ========================
; ========================
; ======= 3/ Saves =======
; ========================
; ========================

; The page writes folders with slashes: the folder in use is recognized.
_PEQ_SameFolder(World) {
	global _PathsEdWeb_Gui
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	_PathsEdWeb_Save(StrReplace(World.root, "\", "/") . "/current/")
	AssertEqual(1, Window.Destroyed, "the editor only closes")
	AssertTrue(World.released.Length == 0 && World.lines.Length == 0, "nothing is saved or reloaded")
}
Test("paths request: the folder in use, written with slashes, is no change", _POC_With.Bind(_PEQ_SameFolder))

_PEQ_LeaseRefused(World) {
	World.seams.Stub(ConfigTransitionAcquireLifecycleBundle, (*) => _POC_Failed("lease_busy"))
	AssertEqual(false, _PathsFile_Write(World.root . "\moved\", ""))
	AssertEqual("ERROR|PathsEditor|Configuration transition failed (fatal/lease_busy): by the test`n",
		_PEO_Join(World.lines))
	_PES_AssertRefusal(World.seen)
	AssertEqual(0, World.released.Length)
}
Test("paths request: a save refused its lease says why in the log", _POC_With.Bind(_PEQ_LeaseRefused))

; A first save on a machine without the locator's folder makes exactly it, with
; the keyboard still served: the caller's own protection is lifted meanwhile.
_PEQ_MakesLocatorFolder(World) {
	global _PathsFile
	_PathsFile := World.root . "\absent\deep\paths.toml"
	Levels := []
	Commit(*) {
		Levels.Push(A_IsCritical, DirExist(World.root . "\absent\deep") != "")
		return _POC_Failed("locator_busy")
	}
	World.seams.Stub(ConfigTransitionCommitOwned, Commit)
	Previous := Critical("On")
	try _PathsFile_Write(World.root . "\moved\")
	finally Critical(Previous)
	AssertEqual(0, Levels[1])
	AssertTrue(Levels[2], "the locator's folder exists before it is written")
	Made := ""
	loop files World.root . "\*", "DR"
		Made .= SubStr(A_LoopFileFullPath, StrLen(World.root) + 2) . " "
	AssertEqual("absent absent\deep ", Made, "and no other one is made")
}
Test("paths request: a save makes the folder of the locator, and only it",
	_POC_With.Bind(_PEQ_MakesLocatorFolder))
