; tests/unit/ai/ui_mutation/browser/test_g8kill_browser.ahk

; ==============================================================================
; MODULE: Model Browser Teardown And Refusal Tests
; DESCRIPTION:
; Boot state, claims and interruptions of the construction, the subscription
; host's lifetime, listing admission and the page's incomplete messages.
; ==============================================================================

#Requires AutoHotkey v2.0




; Read at include time, before any test replaces it.
global _G8K_BootRefusedKey := _LLM_MBW_InstallRefusedKey





; ===============================
; ===============================
; ======= 1/ Construction =======
; ===============================
; ===============================

_G8K_Placeholder(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.Open()
	AssertEqual("", W.Window.Added[1][3], "the placeholder under the page shows no text")
}
Test("g8kill browser: the placeholder is blank", BrowserMutRun.Bind(_G8K_Placeholder))

_G8K_PublicationClaims(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	Real := Func.Prototype.Call
	Seen := []
	Current(Epoch, Window?) {
		Seen.Push({windowless: !IsSet(Window), after: W.Log.Length ? W.Log[W.Log.Length] : "", critical: A_IsCritical})
		return Real(_LLM_MBW_StartupCurrent, Epoch, Window?)
	}
	Scope.Stub(_LLM_MBW_StartupCurrent, Current)
	PreviousCritical := Critical("Off")
	try W.Open()
	finally Critical(PreviousCritical)
	Windowless := []
	Publication := 0
	for Call in Seen {
		if Call.windowless
			Windowless.Push(Call)
		if Call.after == "seed" && !Publication
			Publication := Call
	}
	AssertTrue(Windowless[2].critical != 0, "the window is published under Critical")
	AssertTrue(Publication.critical != 0, "the page is published under Critical")
}
Test("g8kill browser: the window and the page are published under Critical",
	BrowserMutRun.Bind(_G8K_PublicationClaims))

_G8K_OccupiedOwner(Scope) {
	global _LLM_MBW_SubscriptionOwner
	W := _BrowserMutWindowWorld(Scope)
	_LLM_MBW_SubscriptionOwner := {gui: 0, retired: false}
	Result := W.Open()
	AssertTrue(Result == W.Window, "the refused construction is handled")
	AssertFalse(W.Saw("settings"), "no page is configured without its own host")
	AssertFalse(W.Saw("subscription"))
}
Test("g8kill browser: a second subscription owner stops the construction", BrowserMutRun.Bind(_G8K_OccupiedOwner))

_G8K_CloseDuringLastSetting(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.View.Stored.DefineProp("IsSwipeNavigationEnabled", {Get: (*) => true, Set: (*) => _LLM_MBW_Reset()})
	Result := W.Open()
	AssertTrue(Result == W.Window)
	AssertFalse(W.Saw("subscription"))
}
Test("g8kill browser: a Close during the last setting is handled", BrowserMutRun.Bind(_G8K_CloseDuringLastSetting))

_G8K_CloseAfterSubscription(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	Scope.Stub(_LLM_MBW_Subscribe, (*) => (_LLM_MBW_Reset(), true))
	Result := W.Open()
	AssertTrue(Result == W.Window)
	AssertFalse(W.Saw("mapping"), "a page closed after subscribing is not mapped")
}
Test("g8kill browser: a Close after the subscription stops the construction",
	BrowserMutRun.Bind(_G8K_CloseAfterSubscription))

_G8K_PendingRetirement(Scope) {
	global _LLM_MBW_RetiredHosts
	W := _BrowserMutWindowWorld(Scope)
	Scope.Spy(LoggerWarn, "warn")
	Attempts := {count: 0}
	Close(*) {
		Attempts.count += 1
		if Attempts.count == 1
			throw Error("close refused once")
	}
	W.Controller.DefineProp("Close", {Call: Close})
	W.Withdraw := "settings"
	W.Open()
	AssertEqual(2, Attempts.count, "the failed startup retries its own host")
	AssertEqual(1, W.Window.Destroyed)
	AssertEqual(0, _LLM_MBW_RetiredHosts.Length)
}
Test("g8kill browser: a failed startup retries the retirement a Close left pending",
	BrowserMutRun.Bind(_G8K_PendingRetirement))





; ======================================
; ======================================
; ======= 2/ Claims And Teardown =======
; ======================================
; ======================================

/** A host whose state writes record whether they ran under Critical. */
_G8K_ProbeHost(Properties) {
	Host := {Writes: Map()}
	for Name, Value in Properties.OwnProps()
		_G8K_Probe(Host, Name, Value)
	return Host
}

_G8K_Probe(Host, Name, Initial) {
	Cell := {value: Initial}
	Host.Writes[Name] := []
	Write(This, Value) {
		Host.Writes[Name].Push(A_IsCritical)
		Cell.value := Value
	}
	Host.DefineProp(Name, {Get: (*) => Cell.value, Set: Write})
}

_G8K_SubscriptionClaim(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_SubscriptionOwner
	Window := {name: "window"}
	Host := _G8K_ProbeHost({retired: false, epoch: 500, gui: Window, message: 0, in_flight: false,
		view: {WebMessageReceived: (*) => "handle"}})
	_LLM_MBW_Gui := Window
	_LLM_MBW_SubscriptionOwner := Host
	PreviousCritical := Critical("Off")
	try AssertTrue(_LLM_MBW_Subscribe(Host, (*) => 0))
	finally Critical(PreviousCritical)
	AssertEqual("handle", Host.message)
	AssertEqual(2, Host.Writes["in_flight"].Length)
	AssertTrue(Host.Writes["in_flight"][2] != 0, "the returned handle is published under Critical")
}
Test("g8kill browser: a returned subscription is published under Critical",
	BrowserMutRun.Bind(_G8K_SubscriptionClaim))

_G8K_RetirementClaims(Scope) {
	global _LLM_MBW_RetiredHosts
	Host := _G8K_ProbeHost({in_flight: false, closing: false, closed: false, message: 0,
		gui: {Destroy: (*) => 0}, controller: {Close: (*) => 0}, view: 0})
	_LLM_MBW_RetiredHosts := [Host]
	PreviousCritical := Critical("Off")
	try _LLM_MBW_RetryRetiredHosts()
	finally Critical(PreviousCritical)
	AssertEqual(0, _LLM_MBW_RetiredHosts.Length)
	AssertEqual(2, Host.Writes["closing"].Length)
	AssertTrue(Host.Writes["closing"][1] != 0, "a retirement is claimed under Critical")
	AssertTrue(Host.Writes["closing"][2] != 0, "and released under Critical")
}
Test("g8kill browser: a retirement is claimed and released under Critical",
	BrowserMutRun.Bind(_G8K_RetirementClaims))

/** A page object that records the Critical state in which it was released. */
class _G8K_Released {
	__New(Seen) => this.Seen := Seen
	__Delete() => this.Seen.Push(A_IsCritical)
}

_G8K_ReleaseOutsideCritical(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_WebView, _LLM_MBW_MsgSub
	Seen := []
	_LLM_MBW_Gui := _G8K_Released(Seen)
	_LLM_MBW_WebView := _G8K_Released(Seen)
	_LLM_MBW_MsgSub := _G8K_Released(Seen)
	PreviousCritical := Critical("Off")
	try AssertTrue(_LLM_MBW_Reset())
	finally Critical(PreviousCritical)
	AssertEqual(3, Seen.Length)
	for Value in Seen
		AssertEqual(0, Value, "a release can pump, so it waits for the end of the detach")
}
Test("g8kill browser: a reset releases the page objects outside Critical",
	BrowserMutRun.Bind(_G8K_ReleaseOutsideCritical))





; =================================================
; =================================================
; ======= 3/ Payload, Listings And Messages =======
; =================================================
; =================================================

_G8K_BootInstallState(Scope) {
	global _LLM_MBW_InstallRefusedKey, _G8K_BootRefusedKey
	_LLM_MBW_InstallRefusedKey := _G8K_BootRefusedKey
	Scope.Stub(LLM_Deps_IsChecking, (*) => false)
	AssertEqual('{state:"available"}', _LLM_MBW_OllamaInstallJson("", false),
		"before any click the offer names no failure")
}
Test("g8kill browser: a fresh boot offers the install without a failure", BrowserMutRun.Bind(_G8K_BootInstallState))

_G8K_PayloadListsServers(Scope) {
	W := _BrowserMutWorld(Scope)
	W.Live := [Map("label", "Studio 🖥️ — localhost:1", "items", [Map("label", "m-one", "action", (*) => 1)])]
	AssertContains(W.Build(), '{backend:"api",name:"Studio/m-one",runtime_name:"m-one",provider:"Studio"')
}
Test("g8kill browser: the payload lists the live local servers", BrowserMutRun.Bind(_G8K_PayloadListsServers))

_G8K_Listed(Scope, Entry) {
	global _LLM_Menu, _LLM_MBW_ListingEpoch, _LLM_MBW_Listings
	Asked := []
	Scope.Stub(LLM_RemoteListModels_Async, (Item, Done) => Asked.Push(Item))
	_LLM_Menu := Map("api_entries", [Entry])
	_LLM_MBW_ListingEpoch := 0
	_LLM_MBW_StartListings(500)
	AssertEqual(Asked.Length, _LLM_MBW_Listings.Count)
	return Asked.Length
}

_G8K_ListingAdmission(Scope) {
	Url := "https://api.openai.com/v1"
	AssertEqual(1, _G8K_Listed(Scope, Map("Id", "e1", "Provider", "openai", "Token", "sk-test", "BaseUrl", Url)))
	AssertEqual(0, _G8K_Listed(Scope, Map("Provider", "openai", "Token", "sk-test", "BaseUrl", Url)),
		"an entry without an id is not asked")
	AssertEqual(0, _G8K_Listed(Scope, Map("Id", "e2", "Provider", "openai", "BaseUrl", Url)),
		"a remote entry without a key is not asked")
}
Test("g8kill browser: only an identified, keyed entry is listed", BrowserMutRun.Bind(_G8K_ListingAdmission))

_G8K_InstallLogs(Scope) {
	Scope.Spy(LLM_ModelBrowser_Refresh, "refresh")
	Scope.Spy(LLM_Deps_CheckAndInstall, "install")
	Scope.Spy(LoggerInfo, "info")
	Scope.Spy(LoggerError, "error")
	AssertTrue(_LLM_MBW_InstallOllama())
	AssertEqual(1, Scope.Of("info").Length)
	AssertEqual("Installing Ollama from the model selector page.", Scope.Of("info")[1].args[2])
	AssertEqual(0, Scope.Of("error").Length)
	Scope.Stub(LLM_Deps_CheckAndInstall, _BrowserMutThrow.Bind("no owner"))
	AssertFalse(_LLM_MBW_InstallOllama())
	AssertEqual(1, Scope.Of("error").Length)
	AssertEqual("The Ollama install from the page did not start: {1}.", Scope.Of("error")[1].args[2])
	AssertEqual("no owner", Scope.Of("error")[1].args[3])
}
Test("g8kill browser: the install click is logged, and so is its failure", BrowserMutRun.Bind(_G8K_InstallLogs))

_G8K_MessageWithoutAction(Scope) {
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "config.cause")
	Scope.Spy(_LLM_MBW_RepaintRefusal, "repaint")
	Scope.Spy(LoggerWarn, "warn")
	_LLM_MBW_OnWebMessage(500, 0, _BrowserMutMessage('{"other":1}'))
	AssertEqual(1, Scope.Of("warn").Length)
	AssertEqual("", Scope.Of("warn")[1].args[3], "a message without an action is logged as such")
}
Test("g8kill browser: a message without an action names none", BrowserMutRun.Bind(_G8K_MessageWithoutAction))

_G8K_AddWithoutName(Scope) {
	Scope.Spy(_LLM_Menu_PullModel, "pull")
	Scope.Spy(LoggerWarn, "warn")
	Scope.Stub(LLM_Deps_HasFailed, (*) => false)
	_LLM_MBW_RunAction(Map("action", "add_model", "backend", "ollama"), 500)
	AssertEqual(0, Scope.Of("pull").Length, "nothing is pulled without a name")
	AssertEqual(1, Scope.Of("warn").Length)
}
Test("g8kill browser: adding a model without a name pulls nothing", BrowserMutRun.Bind(_G8K_AddWithoutName))

_G8K_RowActionWithoutId(Scope) {
	global _LLM_MBW_Rows
	Ran := []
	Scope.Spy(LoggerError, "error")
	Scope.Stub(LLM_Deps_HasFailed, (*) => false)
	_LLM_MBW_Rows := Map("api`nx", Map("row_actions", Map("set_key", (*) => Ran.Push(1))))
	_LLM_MBW_RunAction(Map("action", "row_action", "backend", "api", "name", "x"), 500)
	AssertEqual(0, Ran.Length)
	AssertEqual(0, Scope.Of("error").Length, "a missing id is refused without a failure")
}
Test("g8kill browser: a row action without an id does nothing", BrowserMutRun.Bind(_G8K_RowActionWithoutId))

_G8K_UnavailableIndex(Scope) {
	Scope.Stub(LLM_GetModelIndex, (*) => 0)
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName("x"))
}
Test("g8kill browser: without a model index no name is in the catalogue", BrowserMutRun.Bind(_G8K_UnavailableIndex))
