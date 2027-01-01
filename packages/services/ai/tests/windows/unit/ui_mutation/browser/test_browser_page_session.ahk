; tests/unit/ai/ui_mutation/test_browser_page_session.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: model browser session
; DESCRIPTION:
; The script queue, page-ready sequence, provider listings, pull progress and
; the teardown of one page session against passive window objects.
; ==============================================================================

#Requires AutoHotkey v2.0

class _BrowserMutPassive {
	__New(Log, Name := "") {
		this.Log := Log
		this.Name := Name
		this.FailClose := false
		this.FailDestroy := false
	}
	Close() {
		this.Log.Push(this.Name . "close")
		if this.FailClose
			throw Error("close refused")
	}
	Destroy() {
		this.Log.Push(this.Name . "destroy")
		if this.FailDestroy
			throw Error("destroy refused")
	}
	Hide() => this.Log.Push(this.Name . "hide")
}





; =====================================
; =====================================
; ======= 1/ Script Queue =============
; =====================================
; =====================================

_BrowserMutEvalQueued(Scope) {
	global _LLM_MBW_Queue, _LLM_MBW_Ready, _LLM_MBW_WebView
	Scope.Spy(_LLM_MBW_RunScript, "run")
	_LLM_MBW_Eval("a()")
	_LLM_MBW_Ready := true
	_LLM_MBW_Eval("b()", 500)
	_LLM_MBW_Ready := false, _LLM_MBW_WebView := {}
	_LLM_MBW_Eval("c()")
	BrowserMutDrain()
	AssertEqual(0, Scope.Calls.Length, "nothing runs before the page is ready with a view")
	AssertEqual(3, _LLM_MBW_Queue.Length)
	AssertEqual("a()", _LLM_MBW_Queue[1].Js)
	AssertEqual("b()", _LLM_MBW_Queue[2].Js)
	AssertEqual(500, _LLM_MBW_Queue[3].Epoch)
	_LLM_MBW_Eval("stale()", 499)
	_LLM_MBW_Eval("future()", 501)
	AssertEqual(3, _LLM_MBW_Queue.Length)
}
Test("browser mutation: scripts wait in order until the page is ready", BrowserMutRun.Bind(_BrowserMutEvalQueued))

_BrowserMutEvalCap(Scope) {
	global _LLM_MBW_Queue
	Loop 50
		_LLM_MBW_Eval("s" . A_Index)
	AssertEqual(50, _LLM_MBW_Queue.Length)
	AssertEqual("s1", _LLM_MBW_Queue[1].Js)
	_LLM_MBW_Eval("s51")
	AssertEqual(50, _LLM_MBW_Queue.Length)
	AssertEqual("s2", _LLM_MBW_Queue[1].Js, "the oldest script is dropped")
	AssertEqual("s51", _LLM_MBW_Queue[50].Js)
}
Test("browser mutation: the queue keeps the newest fifty scripts", BrowserMutRun.Bind(_BrowserMutEvalCap))

_BrowserMutEvalReady(Scope) {
	global _LLM_MBW_Ready, _LLM_MBW_WebView, _LLM_MBW_Queue
	Scope.Spy(_LLM_MBW_RunScript, "run")
	_LLM_MBW_Ready := true, _LLM_MBW_WebView := {}
	PreviousCritical := Critical("On")
	try {
		_LLM_MBW_Eval("now()")
		AssertEqual(0, Scope.Calls.Length, "a script never runs on the caller's stack")
	} finally Critical(PreviousCritical)
	BrowserMutDrain()
	AssertEqual(1, Scope.Calls.Length)
	AssertEqual("now()", Scope.Calls[1].args[1])
	AssertEqual(500, Scope.Calls[1].args[2])
	AssertEqual(0, _LLM_MBW_Queue.Length)
}
Test("browser mutation: a ready page runs a script on a fresh stack", BrowserMutRun.Bind(_BrowserMutEvalReady))

_BrowserMutRunScript(Scope) {
	global _LLM_MBW_WebView
	Scope.Spy(WebView_RunScriptAsync, "async")
	_LLM_MBW_RunScript("x()", 500)
	AssertEqual(0, Scope.Calls.Length, "no view, nothing runs")
	View := {}
	_LLM_MBW_WebView := View
	_LLM_MBW_RunScript("x()", 499)
	_LLM_MBW_RunScript("x()", 501)
	AssertEqual(0, Scope.Calls.Length)
	_LLM_MBW_RunScript("x()", 500)
	AssertEqual(1, Scope.Calls.Length)
	Args := Scope.Calls[1].args
	AssertTrue(Args[1] == View)
	AssertEqual("x()", Args[2])
	AssertEqual("LLM.browser", Args[3])
}
Test("browser mutation: a script runs in its own session's view", BrowserMutRun.Bind(_BrowserMutRunScript))

_BrowserMutFlush(Scope) {
	global _LLM_MBW_Queue, _LLM_MBW_Ready
	Scope.Spy(_LLM_MBW_RunScript, "run")
	_LLM_MBW_Queue := [{Js: "a", Epoch: 500}, {Js: "old", Epoch: 499}, {Js: "b", Epoch: 500}]
	_LLM_MBW_FlushQueue(499)
	AssertEqual(false, _LLM_MBW_Ready)
	AssertEqual(3, _LLM_MBW_Queue.Length)
	PreviousCritical := Critical("On")
	try {
		_LLM_MBW_FlushQueue(500)
		AssertEqual(0, Scope.Calls.Length)
	} finally Critical(PreviousCritical)
	AssertEqual(true, _LLM_MBW_Ready)
	AssertEqual(0, _LLM_MBW_Queue.Length)
	BrowserMutDrain()
	Ran := ""
	for Call in Scope.Calls
		Ran .= Call.args[1] . ":" . Call.args[2] . ";"
	AssertEqual(2, Scope.Calls.Length)
	AssertContains(Ran, "a:500;")
	AssertContains(Ran, "b:500;")
}
Test("browser mutation: a flush marks the page ready and runs only its scripts", BrowserMutRun.Bind(_BrowserMutFlush))

_BrowserMutLeavesNoTimer() {
	Ran := [], Previous := Critical("On")
	try {
		BrowserMutRun(Body)
		AssertEqual(1, Ran.Length, "the timer a test leaves runs before the test is over")
		AssertEqual(500, Ran[1], "in the session of that test")
	} finally Critical(Previous)
	Body(Scope) {
		global _LLM_MBW_Ready, _LLM_MBW_WebView
		Scope.Stub(_LLM_MBW_RunScript, (Js, Epoch) => Ran.Push(_LLM_MBW_SessionEpoch))
		_LLM_MBW_Ready := true, _LLM_MBW_WebView := {}
		_LLM_MBW_Eval("left()")
	}
}
Test("browser mutation: a test leaves no timer to the next one", _BrowserMutLeavesNoTimer)

_BrowserMutSafety(Scope) {
	global _LLM_MBW_Ready
	Scope.Spy(_LLM_MBW_OnPageReady, "ready")
	_LLM_MBW_SafetyFlush(499)
	AssertEqual(0, Scope.Calls.Length)
	_LLM_MBW_Ready := true
	_LLM_MBW_SafetyFlush(500)
	AssertEqual(0, Scope.Calls.Length, "a page that reported ready needs no fallback")
	_LLM_MBW_Ready := false
	_LLM_MBW_SafetyFlush(500)
	AssertEqual(1, Scope.Calls.Length)
	AssertEqual(500, Scope.Calls[1].args[1])
}
Test("browser mutation: the safety flush replaces a missing ready only", BrowserMutRun.Bind(_BrowserMutSafety))

_BrowserMutPageReady(Scope) {
	global LLM_PULL_PERCENT_LISTENER
	Scope.Spy(_LLM_MBW_FlushQueue, "flush")
	Scope.Spy(_LLM_MBW_InjectCatalogue, "inject")
	Scope.Spy(_LLM_MBW_StartListings, "listings")
	LLM_PULL_PERCENT_LISTENER := 0
	_LLM_MBW_OnPageReady(499)
	AssertEqual(0, Scope.Calls.Length)
	AssertEqual(0, LLM_PULL_PERCENT_LISTENER)
	_LLM_MBW_OnPageReady(500)
	Order := ""
	for Call in Scope.Calls {
		Order .= Call.name . ";"
		AssertEqual(500, Call.args[1])
	}
	AssertEqual("flush;inject;listings;", Order)
	AssertTrue(LLM_PULL_PERCENT_LISTENER == LLM_ModelBrowser_PullPercent)
}
Test("browser mutation: page ready flushes, injects, lists and listens", BrowserMutRun.Bind(_BrowserMutPageReady))

_BrowserMutInject(Scope) {
	Scope.Stub(_LLM_MBW_BuildPayload, (*) => "{p}")
	Scope.Spy(_LLM_MBW_Eval, "eval")
	_LLM_MBW_InjectCatalogue()
	_LLM_MBW_InjectCatalogue(77)
	AssertEqual("injectModels({p})", Scope.Calls[1].args[1])
	AssertEqual(1, Scope.Calls[1].args.Length)
	AssertEqual("injectModels({p})", Scope.Calls[2].args[1])
	AssertEqual(2, Scope.Calls[2].args.Length)
	AssertEqual(77, Scope.Calls[2].args[2])
}
Test("browser mutation: the payload is injected for the expected session", BrowserMutRun.Bind(_BrowserMutInject))

_BrowserMutRefresh(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_Ready
	Scope.Spy(_LLM_MBW_InjectCatalogue, "inject")
	AssertEqual(false, LLM_ModelBrowser_Refresh())
	_LLM_MBW_Ready := true
	AssertEqual(false, LLM_ModelBrowser_Refresh(), "no window, no refresh")
	_LLM_MBW_Ready := false, _LLM_MBW_Gui := {}
	AssertEqual(false, LLM_ModelBrowser_Refresh(), "a loading page waits for its ready")
	AssertEqual(0, Scope.Calls.Length)
	_LLM_MBW_Ready := true
	AssertEqual(true, LLM_ModelBrowser_Refresh())
	AssertEqual(500, Scope.Calls[1].args[1])
}
Test("browser mutation: refresh needs an open ready page", BrowserMutRun.Bind(_BrowserMutRefresh))





; =====================================
; =====================================
; ======= 2/ Listings And Pulls =======
; =====================================
; =====================================

_BrowserMutListingStubs(Scope) {
	Scope.Stub(LLM_RemoteProviderFormat, (Id) => "fmt-" . Id)
	Scope.Stub(LLM_ApiListingSupported, (Fmt) => Fmt != "fmt-none")
	Scope.Stub(LLM_ApiToken_Unusable, (Token) => Token == "sealed")
	Scope.Stub(LocalServerAuthEntryTokenAllowed, ObjBindMethod(_BrowserMutAuth, "Allowed", Scope))
	Scope.Spy(_LLM_MBW_NextListing, "next", "next-result")
	Scope.Spy(LoggerInfo, "info")
}

class _BrowserMutAuth {
	static Allowed(Scope, Provider, Token, BaseUrl, Servers) {
		Scope.Calls.Push({name: "auth", args: [Provider, Token, BaseUrl, Servers]})
		return Token != "foreign"
	}
}

_BrowserMutEntry(Id, Provider := "p", Token := "k", BaseUrl := "u") {
	return Map("Id", Id, "Provider", Provider, "Token", Token, "BaseUrl", BaseUrl)
}

_BrowserMutStartListings(Scope) {
	global _LLM_Menu, _LLM_MBW_Listings, _LLM_MBW_ListingQueue, _LLM_MBW_ListingEpoch, LLM_LOCAL_API_SERVERS
	_BrowserMutListingStubs(Scope)
	_LLM_Menu := Map("api_entries", [_BrowserMutEntry("a", "pa", "ta", "ua"), _BrowserMutEntry(""),
		_BrowserMutEntry("none", "none"), _BrowserMutEntry("sealed", "p", "sealed"),
		_BrowserMutEntry("foreign", "p", "foreign"), _BrowserMutEntry("b")])
	_LLM_MBW_Listings := Map("left", 1)
	AssertEqual("next-result", _LLM_MBW_StartListings(500))
	AssertEqual(500, _LLM_MBW_ListingEpoch)
	AssertEqual(2, _LLM_MBW_ListingQueue.Length)
	AssertEqual("a", _LLM_MBW_ListingQueue[1]["Id"])
	AssertEqual("b", _LLM_MBW_ListingQueue[2]["Id"])
	AssertEqual(2, _LLM_MBW_Listings.Count)
	AssertEqual("pending", _LLM_MBW_Listings["a"]["state"])
	AssertEqual("pending", _LLM_MBW_Listings["b"]["state"])
	Auth := Scope.Of("auth")[1].args
	AssertEqual("pa", Auth[1])
	AssertEqual("ta", Auth[2])
	AssertEqual("ua", Auth[3])
	AssertTrue(Auth[4] == LLM_LOCAL_API_SERVERS)
	AssertEqual(2, Scope.Of("info")[1].args[3])
	AssertEqual(500, Scope.Of("next")[1].args[1])
	Scope.Calls := []
	AssertEqual(false, _LLM_MBW_StartListings(500), "one listing run per page session")
	AssertEqual(0, Scope.Calls.Length)
	AssertEqual(2, _LLM_MBW_ListingQueue.Length)
	_LLM_Menu := Map()
	_LLM_MBW_StartListings(501)
	AssertEqual(0, _LLM_MBW_ListingQueue.Length)
	AssertEqual(0, _LLM_MBW_Listings.Count)
}
Test("browser mutation: only entries whose provider lists and accepts their key are asked",
	BrowserMutRun.Bind(_BrowserMutStartListings))

_BrowserMutListingCap(Scope) {
	global _LLM_Menu, _LLM_MBW_ListingQueue, LLM_API_LISTING_MAX_ENTRIES
	_BrowserMutListingStubs(Scope)
	Old := LLM_API_LISTING_MAX_ENTRIES
	Scope.Cleanup(() => _BrowserMutSetCap(Old))
	LLM_API_LISTING_MAX_ENTRIES := 2
	Epoch := 600
	for Count in [1, 2, 3] {
		Entries := []
		Loop Count
			Entries.Push(_BrowserMutEntry("e" . A_Index))
		_LLM_Menu := Map("api_entries", Entries)
		_LLM_MBW_StartListings(++Epoch)
		AssertEqual(Min(Count, 2), _LLM_MBW_ListingQueue.Length)
	}
}
Test("browser mutation: the number of providers asked is capped", BrowserMutRun.Bind(_BrowserMutListingCap))

_BrowserMutSetCap(Value) {
	global LLM_API_LISTING_MAX_ENTRIES := Value
}

_BrowserMutDispatch(Scope) {
	Scope.Calls.Push({name: "dispatch", args: []})
}

_BrowserMutNext(Scope) {
	global _LLM_MBW_ListingQueue
	Scope.Spy(LLM_RemoteListModels_Async, "list")
	Scope.Spy(_LLM_MBW_ListingDone, "done")
	Scope.Spy(LoggerError, "error")
	AssertEqual(false, _LLM_MBW_NextListing(500), "an empty queue asks nothing")
	First := _BrowserMutEntry("one"), Second := _BrowserMutEntry("two")
	_LLM_MBW_ListingQueue := [First, Second]
	AssertEqual(false, _LLM_MBW_NextListing(499))
	WasSuspended := A_IsSuspended
	Suspend(true)
	try AssertEqual(false, _LLM_MBW_NextListing(500))
	finally Suspend(WasSuspended)
	AssertEqual(2, _LLM_MBW_ListingQueue.Length)
	AssertEqual(0, Scope.Calls.Length)
	AssertEqual(true, _LLM_MBW_NextListing(500))
	AssertEqual(1, _LLM_MBW_ListingQueue.Length, "one request at a time")
	AssertTrue(Scope.Of("list")[1].args[1] == First)
	Scope.Of("list")[1].args[2].Call("answer")
	Done := Scope.Of("done")[1].args
	AssertEqual(500, Done[1])
	AssertEqual("one", Done[2])
	AssertEqual("answer", Done[3])
	Scope.Calls := []
	Scope.Stub(LLM_RemoteListModels_Async, _BrowserMutThrow.Bind("refused"))
	AssertEqual(true, _LLM_MBW_NextListing(500))
	AssertEqual("refused", Scope.Of("error")[1].args[3])
	Done := Scope.Of("done")[1].args
	AssertEqual("two", Done[2])
	AssertEqual("failed", Done[3]["state"])
	AssertEqual("unavailable", Done[3]["reason"])
}
Test("browser mutation: listings are sent one at a time and failures recorded", BrowserMutRun.Bind(_BrowserMutNext))

_BrowserMutDone(Scope) {
	global _LLM_MBW_Listings
	Scope.Spy(LLM_ModelBrowser_Refresh, "refresh")
	Scope.Spy(_LLM_MBW_NextListing, "next", "more")
	AssertEqual(false, _LLM_MBW_ListingDone(499, "e", Map("state", "ok")))
	AssertEqual(0, _LLM_MBW_Listings.Count)
	AssertEqual(0, Scope.Calls.Length)
	Answer := Map("state", "ok")
	AssertEqual("more", _LLM_MBW_ListingDone(500, "e", Answer))
	AssertTrue(_LLM_MBW_Listings["e"] == Answer)
	AssertEqual("refresh", Scope.Calls[1].name)
	AssertEqual("next", Scope.Calls[2].name)
	AssertEqual(500, Scope.Calls[2].args[1])
	_LLM_MBW_ListingDone(500, "f", "garbage")
	AssertEqual("failed", _LLM_MBW_Listings["f"]["state"])
	AssertEqual("unavailable", _LLM_MBW_Listings["f"]["reason"])
}
Test("browser mutation: a listing answer is kept and the page repainted", BrowserMutRun.Bind(_BrowserMutDone))

_BrowserMutPercent(Scope) {
	global _LLM_MBW_PullPercents, _LLM_MBW_Rows, _LLM_MBW_Ready, _LLM_MBW_Gui
	Scope.Spy(_LLM_MBW_Eval, "eval")
	_LLM_MBW_Rows := Map("api`nA", Map("backend", "api", "tag", "q:1", "name", "api-row"),
		"ollama`nB", Map("backend", "ollama", "name", "no-tag"),
		"ollama`nC", Map("backend", "ollama", "tag", "other:1", "name", "Other"),
		"ollama`nD", Map("backend", "ollama", "tag", "Q:1", "name", 'Q "one"'))
	AssertEqual(false, LLM_ModelBrowser_PullPercent(5, 10))
	AssertEqual(false, LLM_ModelBrowser_PullPercent("", 10))
	AssertEqual(0, _LLM_MBW_PullPercents.Count)
	AssertEqual(false, LLM_ModelBrowser_PullPercent("q:1", 10))
	AssertEqual(10, _LLM_MBW_PullPercents["q:1"], "kept for the next payload without a page")
	_LLM_MBW_Ready := true
	AssertEqual(false, LLM_ModelBrowser_PullPercent("q:1", 11))
	_LLM_MBW_Ready := false, _LLM_MBW_Gui := {}
	AssertEqual(false, LLM_ModelBrowser_PullPercent("q:1", 12))
	AssertEqual(0, Scope.Calls.Length)
	_LLM_MBW_Ready := true
	AssertEqual(true, LLM_ModelBrowser_PullPercent("q:1", 42.9))
	AssertEqual(1, Scope.Calls.Length)
	AssertEqual('injectProgress({backend:"ollama",name:"Q \"one\"",percent:42})', Scope.Calls[1].args[1])
	AssertEqual(500, Scope.Calls[1].args[2])
	AssertEqual(false, LLM_ModelBrowser_PullPercent("unknown:1", 5))
	AssertEqual(1, Scope.Calls.Length)
	AssertEqual(false, LLM_ModelBrowser_PullPercent("q:1", ""))
	AssertFalse(_LLM_MBW_PullPercents.Has("q:1"))
	AssertEqual(true, _LLM_MBW_PullPercents.Has("unknown:1"))
	AssertEqual(false, LLM_ModelBrowser_PullPercent("q:1", ""), "clearing twice is harmless")
	AssertEqual(true, LLM_ModelBrowser_PullPercent("q:1", 0), "zero percent is a value, not a clear")
}
Test("browser mutation: a pull percentage reaches its row and is cleared", BrowserMutRun.Bind(_BrowserMutPercent))





; =====================================
; =====================================
; ======= 3/ Page Addresses ===========
; =====================================
; =====================================

_BrowserMutAddresses(Scope) {
	global LLM_MBW_VHOST
	AssertEqual("ergopti.modelbrowser", LLM_MBW_VHOST)
	Before := A_TickCount
	Url := _LLM_MBW_HtmlUrl()
	AssertTrue(RegExMatch(Url, "^https://ergopti\.modelbrowser/ui/model_browser/index\.html\?cb=(\d+)$", &M) > 0)
	AssertTrue(Integer(M[1]) >= Before)
	AssertEqual("https://ergopti.modelbrowser/core/i18n/data/locales/", _LLM_MBW_LocalesUrl())
}
Test("browser mutation: the page and its locales are served from the virtual host", BrowserMutRun.Bind(_BrowserMutAddresses))

_BrowserMutI18n(Scope) {
	global _SharedDir, _I18nLocale
	Root := A_Temp . "\ergopti_browser_mut_i18n_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Root . "\core\i18n\data\locales")
	Scope.Cleanup(DirDelete.Bind(Root, true))
	FileAppend('{"k":"é"}', Root . "\core\i18n\data\locales\xx.json", "UTF-8-RAW")
	OldDir := _SharedDir, OldLocale := _I18nLocale
	Scope.Cleanup(_BrowserMutSetLocale.Bind(OldDir, OldLocale))
	_BrowserMutSetLocale(Root, "xx")
	Tail := ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);"
	AssertEqual('window._i18n_strings={"k":"é"}' . Tail, _LLM_MBW_I18nApplyScript())
	_BrowserMutSetLocale(Root, "absent")
	AssertEqual("window._i18n_strings={}" . Tail, _LLM_MBW_I18nApplyScript())
}
Test("browser mutation: the page strings come from the locale file or nothing", BrowserMutRun.Bind(_BrowserMutI18n))

_BrowserMutSetLocale(Dir, Locale) {
	global _SharedDir := Dir, _I18nLocale := Locale
}





; =====================================
; =====================================
; ======= 4/ Teardown =================
; =====================================
; =====================================

_BrowserMutSessionCall(Scope) {
	global _LLM_MBW_ResetDone
	Seen := []
	Callback := (Args*) => (Seen.Push(Args), "ran")
	AssertEqual("ran", _LLM_MBW_SessionCall(500, Callback, 1, 2))
	AssertEqual(2, Seen[1].Length)
	AssertEqual(2, Seen[1][2])
	AssertEqual("", _LLM_MBW_SessionCall(499, Callback))
	_LLM_MBW_ResetDone := true
	AssertEqual("", _LLM_MBW_SessionCall(500, Callback))
	AssertEqual(1, Seen.Length)
}
Test("browser mutation: a window event reaches only its live session", BrowserMutRun.Bind(_BrowserMutSessionCall))

_BrowserMutCurrent(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_ResetDone
	Window := {}
	AssertEqual(true, _LLM_MBW_StartupCurrent(500))
	AssertEqual(false, _LLM_MBW_StartupCurrent(499))
	AssertEqual(false, _LLM_MBW_StartupCurrent(501))
	AssertEqual(false, _LLM_MBW_StartupCurrent(500, Window), "an unpublished window is not current")
	_LLM_MBW_Gui := Window
	AssertEqual(true, _LLM_MBW_StartupCurrent(500, Window))
	AssertEqual(false, _LLM_MBW_StartupCurrent(500, {}))
	_LLM_MBW_ResetDone := true
	AssertEqual(false, _LLM_MBW_StartupCurrent(500, Window))
	AssertEqual(false, _LLM_MBW_StartupCurrent(500))
}
Test("browser mutation: a startup is current only with its epoch and window", BrowserMutRun.Bind(_BrowserMutCurrent))

_BrowserMutPublished(Log) {
	global _LLM_MBW_Gui, _LLM_MBW_WebView, _LLM_MBW_Controller, _LLM_MBW_MsgSub
	global _LLM_MBW_Ready, _LLM_MBW_Queue
	_LLM_MBW_Gui := _BrowserMutPassive(Log, "gui-")
	_LLM_MBW_WebView := {}
	_LLM_MBW_Controller := _BrowserMutPassive(Log, "ctl-")
	_LLM_MBW_MsgSub := {}
	_LLM_MBW_Ready := true
	_LLM_MBW_Queue := [1]
}

_BrowserMutNothingPublished() {
	global _LLM_MBW_Gui, _LLM_MBW_WebView, _LLM_MBW_Controller, _LLM_MBW_MsgSub
	return !IsSet(_LLM_MBW_Gui) && !IsSet(_LLM_MBW_WebView) && !IsSet(_LLM_MBW_Controller) && !IsSet(_LLM_MBW_MsgSub)
}

_BrowserMutReset(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_Ready, _LLM_MBW_Queue, _LLM_MBW_ResetDone, _LLM_MBW_SessionEpoch
	Log := []
	_BrowserMutPublished(Log)
	AssertEqual(false, _LLM_MBW_Reset(499))
	AssertEqual(false, _LLM_MBW_Reset(501))
	AssertEqual(false, _LLM_MBW_Reset(, {}), "another window's close cannot retire this one")
	AssertEqual(false, _LLM_MBW_Reset(500, {}))
	AssertEqual(0, Log.Length)
	AssertEqual(true, _LLM_MBW_Ready)
	AssertEqual(500, _LLM_MBW_SessionEpoch)
	Window := _LLM_MBW_Gui
	AssertEqual(true, _LLM_MBW_Reset(500, Window))
	AssertEqual(501, _LLM_MBW_SessionEpoch)
	AssertEqual(true, _LLM_MBW_ResetDone)
	AssertEqual(false, _LLM_MBW_Ready)
	AssertEqual(0, _LLM_MBW_Queue.Length)
	AssertTrue(_BrowserMutNothingPublished())
	AssertEqual("ctl-close", Log[1], "an unsubscribed controller closes directly")
	AssertEqual(1, Log.Length)
	AssertEqual(false, _LLM_MBW_Reset(), "a second trigger does nothing")
	AssertEqual(501, _LLM_MBW_SessionEpoch)
	AssertEqual(1, Log.Length)
}
Test("browser mutation: reset retires only its own session once", BrowserMutRun.Bind(_BrowserMutReset))

_BrowserMutResetForms(Scope) {
	global _LLM_MBW_ResetDone, _LLM_MBW_SubscriptionOwner
	Log := []
	AssertEqual(true, _LLM_MBW_Reset(, _BrowserMutPassive(Log)), "nothing published: any window may retire it")
	AssertEqual(0, Log.Length)
	_LLM_MBW_ResetDone := false
	Scope.Spy(_LLM_MBW_RetireSubscriptionHost, "retire")
	_BrowserMutPublished(Log)
	Host := {retired: false}
	_LLM_MBW_SubscriptionOwner := Host
	AssertEqual(true, _LLM_MBW_Reset())
	AssertEqual(true, Host.retired)
	AssertEqual(0, _LLM_MBW_SubscriptionOwner)
	AssertTrue(Scope.Of("retire")[1].args[1] == Host)
	AssertEqual(0, Log.Length, "the host owns its controller's closing")
}
Test("browser mutation: a subscribed session retires through its host", BrowserMutRun.Bind(_BrowserMutResetForms))

_BrowserMutOnClose(Scope) {
	global _LLM_MBW_ResetDone, _LLM_MBW_SubscriptionOwner, _LLM_MBW_Gui
	Log := []
	_BrowserMutPublished(Log)
	_LLM_MBW_OnClose()
	AssertEqual("ctl-close,gui-destroy", _BrowserMutJoin(Log))
	_LLM_MBW_OnClose()
	AssertEqual(2, Log.Length, "a closed session closes nothing again")
	Log := [], _LLM_MBW_ResetDone := false
	_BrowserMutPublished(Log)
	_LLM_MBW_OnClose(_BrowserMutPassive(Log, "other-"))
	AssertEqual(0, Log.Length, "a foreign window's event is ignored")
	_LLM_MBW_OnClose(_LLM_MBW_Gui, "extra")
	AssertEqual("ctl-close,gui-destroy", _BrowserMutJoin(Log))
	Log := [], _LLM_MBW_ResetDone := false
	_BrowserMutPublished(Log)
	Scope.Spy(_LLM_MBW_RetireSubscriptionHost, "retire")
	_LLM_MBW_SubscriptionOwner := {retired: false}
	_LLM_MBW_OnClose()
	AssertEqual(0, Log.Length, "the subscription host destroys its own window")
	_LLM_MBW_ResetDone := false
	_LLM_MBW_OnClose()
	AssertEqual(0, Log.Length)
}
Test("browser mutation: closing destroys the window it owns exactly once", BrowserMutRun.Bind(_BrowserMutOnClose))

_BrowserMutJoin(Items) {
	Out := ""
	for Item in Items
		Out .= (Out == "" ? "" : ",") . Item
	return Out
}

_BrowserMutResize(Scope) {
	global _LLM_MBW_Controller
	Scope.Spy(WebView_FitToWindow, "fit")
	_LLM_MBW_OnResize({}, 0, 10, 10)
	AssertEqual(0, Scope.Calls.Length)
	Controller := {}
	_LLM_MBW_Controller := Controller
	_LLM_MBW_OnResize({}, -1, 10, 10)
	AssertEqual(0, Scope.Calls.Length, "a minimized window is not fitted")
	_LLM_MBW_OnResize({}, 0, 10, 10)
	_LLM_MBW_OnResize({}, 1, 10, 10)
	AssertEqual(2, Scope.Calls.Length)
	AssertTrue(Scope.Calls[1].args[1] == Controller)
}
Test("browser mutation: the view follows its window unless minimized", BrowserMutRun.Bind(_BrowserMutResize))

_BrowserMutRetry(Scope) {
	global _LLM_MBW_RetiredHosts
	Log := []
	Busy := {in_flight: true, closing: false, closed: false, message: 1, controller: _BrowserMutPassive(Log, "busy-"),
		gui: _BrowserMutPassive(Log, "busy-"), view: {}}
	Closing := {in_flight: false, closing: true, closed: false, message: 1, controller: Busy.controller,
		gui: Busy.gui, view: {}}
	Done := {in_flight: false, closing: false, closed: false, message: 1, controller: _BrowserMutPassive(Log, "c-"),
		gui: _BrowserMutPassive(Log, "g-"), view: {}}
	Failing := {in_flight: false, closing: false, closed: false, message: 1, controller: _BrowserMutPassive(Log, "f-"),
		gui: _BrowserMutPassive(Log, "fg-"), view: {}}
	Failing.gui.FailDestroy := true
	Scope.Spy(LoggerWarn, "warn")
	_LLM_MBW_RetiredHosts := [Busy, Closing, Done, Failing]
	_LLM_MBW_RetryRetiredHosts()
	AssertEqual("c-close,g-destroy,f-close,fg-destroy", _BrowserMutJoin(Log))
	AssertEqual(3, _LLM_MBW_RetiredHosts.Length)
	AssertTrue(_LLM_MBW_RetiredHosts[3] == Failing)
	AssertEqual(1, Busy.message, "a subscription in flight keeps its host untouched")
	AssertEqual(true, Closing.closing)
	AssertEqual(0, Done.message)
	AssertEqual(true, Done.closed)
	AssertEqual(0, Done.gui)
	AssertEqual(0, Done.controller)
	AssertEqual(0, Done.view)
	AssertEqual(false, Done.closing)
	AssertEqual(false, Failing.closing, "a failed retirement may be retried")
	AssertEqual(true, Failing.closed)
	AssertEqual("Error", Scope.Of("warn")[1].args[3])
	Failing.gui.FailDestroy := false
	Log.Length := 0
	_LLM_MBW_RetryRetiredHosts()
	AssertEqual("fg-destroy", _BrowserMutJoin(Log), "a controller closed once is not closed again")
	AssertEqual(2, _LLM_MBW_RetiredHosts.Length)
}
Test("browser mutation: retirement retries until each host is destroyed", BrowserMutRun.Bind(_BrowserMutRetry))

_BrowserMutRetireHost(Scope) {
	global _LLM_MBW_RetiredHosts
	Log := []
	Scope.Spy(_LLM_MBW_RetryRetiredHosts, "retry")
	_LLM_MBW_RetireSubscriptionHost({gui: 0, retired: false})
	AssertEqual(0, _LLM_MBW_RetiredHosts.Length)
	AssertEqual(0, Scope.Calls.Length)
	Host := {gui: _BrowserMutPassive(Log), retired: false}
	_LLM_MBW_RetireSubscriptionHost(Host)
	AssertEqual(true, Host.retired)
	AssertEqual(1, _LLM_MBW_RetiredHosts.Length)
	AssertEqual("hide", _BrowserMutJoin(Log))
	AssertEqual(1, Scope.Calls.Length)
	_LLM_MBW_RetireSubscriptionHost(Host)
	AssertEqual(1, _LLM_MBW_RetiredHosts.Length, "a host is queued once")
}
Test("browser mutation: a retired host is hidden and queued once", BrowserMutRun.Bind(_BrowserMutRetireHost))

_BrowserMutBegin(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_SubscriptionOwner
	Window := {}, Controller := {}, View := {}
	AssertEqual(0, _LLM_MBW_BeginSubscriptions(500, Window, Controller, View), "an unpublished window owns nothing")
	_LLM_MBW_Gui := Window
	AssertEqual(0, _LLM_MBW_BeginSubscriptions(499, Window, Controller, View))
	AssertEqual(0, _LLM_MBW_SubscriptionOwner)
	Host := _LLM_MBW_BeginSubscriptions(500, Window, Controller, View)
	AssertTrue(Host == _LLM_MBW_SubscriptionOwner)
	AssertTrue(Host.gui == Window && Host.controller == Controller && Host.view == View)
	AssertEqual(500, Host.epoch)
	AssertEqual(0, Host.message)
	AssertEqual(false, Host.in_flight)
	AssertEqual(false, Host.retired)
	AssertEqual(false, Host.closing)
	AssertEqual(false, Host.closed)
	AssertEqual(0, _LLM_MBW_BeginSubscriptions(500, Window, Controller, View), "one owner at a time")
}
Test("browser mutation: one host owns a current window's subscription", BrowserMutRun.Bind(_BrowserMutBegin))

class _BrowserMutView {
	__New(Behaviour := "") {
		this.Behaviour := Behaviour
		this.Handlers := []
		this.InFlightSeen := ""
	}
	WebMessageReceived(Handler) {
		global _LLM_MBW_SubscriptionOwner, _LLM_MBW_ResetDone
		this.Handlers.Push(Handler)
		this.InFlightSeen := _LLM_MBW_SubscriptionOwner.in_flight
		if this.Behaviour == "retire"
			_LLM_MBW_SubscriptionOwner.retired := true
		if this.Behaviour == "stale" || this.Behaviour == "stale-throw"
			_LLM_MBW_ResetDone := true
		if this.Behaviour == "throw" || this.Behaviour == "stale-throw"
			throw Error("sdk refusal")
		return "handle"
	}
}

_BrowserMutHost(Behaviour := "") {
	global _LLM_MBW_Gui
	_LLM_MBW_Gui := {}
	View := _BrowserMutView(Behaviour)
	return _LLM_MBW_BeginSubscriptions(500, _LLM_MBW_Gui, {}, View)
}

_BrowserMutSubscribe(Scope) {
	Scope.Spy(_LLM_MBW_RetryRetiredHosts, "retry")
	Scope.Spy(LoggerError, "error")
	Host := _BrowserMutHost()
	Handler := (*) => 1
	AssertEqual(true, _LLM_MBW_Subscribe(Host, Handler))
	AssertTrue(Host.view.Handlers[1] == Handler)
	AssertEqual(true, Host.view.InFlightSeen)
	AssertEqual(false, Host.in_flight)
	AssertEqual("handle", Host.message)
	AssertEqual(0, Scope.Calls.Length)
}
Test("browser mutation: a subscription is held by its host", BrowserMutRun.Bind(_BrowserMutSubscribe))

_BrowserMutSubscribeRefused(Scope) {
	global _LLM_MBW_SubscriptionOwner, _LLM_MBW_ResetDone
	Host := _BrowserMutHost()
	Host.retired := true
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1))
	Host.retired := false, _LLM_MBW_SubscriptionOwner := {}
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1))
	_LLM_MBW_SubscriptionOwner := Host, _LLM_MBW_ResetDone := true
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1))
	AssertEqual(0, Host.view.Handlers.Length, "a refused host never calls the SDK")
	AssertEqual(false, Host.in_flight)
}
Test("browser mutation: a retired, replaced or stale host subscribes nothing", BrowserMutRun.Bind(_BrowserMutSubscribeRefused))

_BrowserMutSubscribeLate(Scope) {
	global _LLM_MBW_SubscriptionOwner, _LLM_MBW_ResetDone
	Scope.Spy(_LLM_MBW_RetryRetiredHosts, "retry")
	Scope.Spy(LoggerError, "error")
	Host := _BrowserMutHost("retire")
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1))
	AssertEqual(1, Scope.Of("retry").Length, "a host retired during the call is released")
	AssertEqual(0, Scope.Of("error").Length)
	_LLM_MBW_SubscriptionOwner := 0, _LLM_MBW_ResetDone := false, Scope.Calls := []
	Host := _BrowserMutHost("stale")
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1))
	AssertEqual(0, Scope.Calls.Length)
}
Test("browser mutation: a subscription that returns too late is not admitted", BrowserMutRun.Bind(_BrowserMutSubscribeLate))

_BrowserMutSubscribeThrow(Scope) {
	global _LLM_MBW_SubscriptionOwner, _LLM_MBW_ResetDone
	Scope.Spy(_LLM_MBW_RetryRetiredHosts, "retry")
	Scope.Spy(LoggerError, "error")
	Host := _BrowserMutHost("throw")
	Failure := ""
	try _LLM_MBW_Subscribe(Host, (*) => 1)
	catch as Err
		Failure := Err.Message
	AssertEqual("sdk refusal", Failure, "a current opening keeps its SDK error")
	AssertEqual(false, Host.in_flight)
	AssertEqual(0, Scope.Of("error").Length)
	_LLM_MBW_SubscriptionOwner := 0, _LLM_MBW_ResetDone := false
	Host := _BrowserMutHost("stale-throw")
	AssertEqual(false, _LLM_MBW_Subscribe(Host, (*) => 1), "a canceled opening consumes its late error")
	AssertEqual(1, Scope.Of("error").Length)
	AssertEqual("Error", Scope.Of("error")[1].args[3])
}
Test("browser mutation: an SDK refusal is rethrown only to a current opening", BrowserMutRun.Bind(_BrowserMutSubscribeThrow))





; =====================================
; =====================================
; ======= 5/ Interruptibility =========
; =====================================
; =====================================

_BrowserMutRestoresCritical(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_Ready, _LLM_MBW_WebView, _LLM_MBW_ResetDone, _LLM_MBW_SubscriptionOwner
	Scope.Stub(_LLM_MBW_RunScript, (*) => "")
	Scope.Stub(WebView_RunScriptAsync, (*) => "")
	Previous := Critical("Off")
	try {
		_LLM_MBW_Eval("a")
		AssertEqual(0, A_IsCritical, "queueing a script")
		_LLM_MBW_FlushQueue(500)
		AssertEqual(0, A_IsCritical, "flushing")
		_LLM_MBW_WebView := {}
		_LLM_MBW_RunScript("a", 500)
		AssertEqual(0, A_IsCritical, "running a script")
		Log := []
		_LLM_MBW_Gui := _BrowserMutPassive(Log)
		Host := _LLM_MBW_BeginSubscriptions(500, _LLM_MBW_Gui, _BrowserMutPassive(Log), _BrowserMutView())
		AssertEqual(0, A_IsCritical, "claiming the subscription")
		_LLM_MBW_Subscribe(Host, (*) => 1)
		AssertEqual(0, A_IsCritical, "subscribing")
		_LLM_MBW_RetireSubscriptionHost(Host)
		AssertEqual(0, A_IsCritical, "retiring the host")
		_LLM_MBW_RetryRetiredHosts()
		AssertEqual(0, A_IsCritical, "retrying retirements")
		_LLM_MBW_ResetDone := false, _LLM_MBW_SubscriptionOwner := 0
		_LLM_MBW_Gui := _BrowserMutPassive(Log)
		_LLM_MBW_OnClose()
		AssertEqual(0, A_IsCritical, "closing")
		_LLM_MBW_ResetDone := false
		_LLM_MBW_Reset()
		AssertEqual(0, A_IsCritical, "resetting")
		Critical("On")
		Inherited := A_IsCritical
		_LLM_MBW_Eval("b")
		AssertEqual(Inherited, A_IsCritical, "an inherited Critical survives")
		_LLM_MBW_ResetDone := false
		_LLM_MBW_Reset()
		AssertEqual(Inherited, A_IsCritical)
	} finally Critical(Previous)
}
Test("browser mutation: session steps leave interruptibility as they found it", BrowserMutRun.Bind(_BrowserMutRestoresCritical))
