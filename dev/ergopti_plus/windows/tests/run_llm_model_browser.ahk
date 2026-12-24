; apps/ergoptia/src/windows/tests/run_llm_model_browser.ahk
#Requires AutoHotkey v2.0+
SetWorkingDir(A_ScriptDir)
#Warn VarUnset, Off

; ==============================================================================
; MODULE: LLM Model Browser Tests
; DESCRIPTION:
; Loads ui/llm_model_browser.ahk with stubbed dependencies (so this also acts as a
; parse/load check of the new WebView2 code) and verifies the catalogue-injection
; path that feeds the shared web table: _LLM_MBW_InjectCatalogue() must build a
; well-formed injectModels({backend,active,models:[…]}) call, MoE-aware, with the
; installed flag resolved from the Ollama tag list. The numeric/JS-string helpers
; are checked too since they shape every cell value.
; ==============================================================================

#Include test_framework.ahk
#Include ../vendor/Promise.ahk
#Include ../core/ui/engine/webview/script.ahk
; Browser messages and JavaScript payloads share the actual native JSON owner.
#Include ../core/text/engine/json.ahk
#Include ../core/events/timer_scheduler.ahk
#Include ../platform/focus/window_manager.ahk

; --- Globals the browser module reads ---
global _LLM_Menu   := Map("model", "Qwen3.5-2B")
global _VendorDir  := A_ScriptDir
global _SharedDir  := A_ScriptDir
global _I18nLocale := "fr"

; --- Dependency stubs (must exist at load: AHK resolves calls then) ---
global _TestIndex := Map()
; Controls whether the install scan runs. The catalogue must list every model
; regardless; only the green dot needs Ollama, so the scan is gated on this.
global _MBW_DepsReady     := true
global _MBW_OllamaListHits := 0   ; counts the (blocking) /api/tags probe calls
t(key)                 => key
LoggerError(args*)     => ""
LoggerDebug(args*)     => ""
LoggerStart(args*)     => ""
LoggerWarn(args*)      => ""
global _MBW_SelectedModels := []
LLM_Menu_SetModel(n) {
	global _MBW_SelectedModels
	_MBW_SelectedModels.Push(n)
	; Recording the effect port does not create or tear down a native WebView.
	return false
}
LLM_Deps_IsReady()     => _MBW_DepsReady
LLM_OllamaListModels() {
	global _MBW_OllamaListHits
	_MBW_OllamaListHits += 1
	return ["qwen3.5:2b"]
}
; The browser stopped probing Ollama synchronously and now reads the async
; snapshot instead — opening a browser must never start blocking HTTP on the
; message thread. This runner still stubbed only the old entry point, so the
; catalogue test failed on an unassigned name. It went unnoticed because
; nothing invoked this file: the orphan-runner gate added alongside this fix is
; what stops a runner drifting out of the code again.
LLM_SetInstalledTagsCache(tags) => ""
global _MBW_Tags := ["qwen3.5:2b"]
_LLM_GetInstalledTagsCached()   => _MBW_Tags
LLM_GetModelIndex()    => _TestIndex
LLM_GetModelInfo(n)    => (_TestIndex.Has(n) ? _TestIndex[n] : Map())
; The selector payload (2026-10-27) also reads the menu's caption, port
; defaults, brands, API rows and local servers; none of them is under test here.
LoggerInfo(args*)      => ""
LLM_Deps_HasFailed()   => false
global _MBW_DepsChecking := false
LLM_Deps_IsChecking()  => _MBW_DepsChecking
; The owned install the page's button runs, and the backend it must leave alone.
global _MBW_Installs := [], _MBW_InstallThrows := false, _MBW_BackendSets := []
LLM_Deps_CheckAndInstall(Model, OnReady, OnFailed) {
	global _MBW_Installs, _MBW_InstallThrows
	if _MBW_InstallThrows
		throw Error("no bootstrap owner")
	_MBW_Installs.Push(Model)
}
LLM_Menu_SetBackend(Id) {
	global _MBW_BackendSets
	_MBW_BackendSets.Push(Id)
	return false
}
; No managed runtime is published under this folder on a test runner.
AppFoldersManagedOllamaRoot() => A_Temp . "\ErgoptiModelBrowserRunnerNoManagedOllama"
_LLM_Menu_ModelDisplayText() => ""
_LLM_DefaultFor(Key, Default := "") => (Key == "llm_ollama_owned_port" ? 11435 : Default)
_LLM_Menu_ApiEntryPageRows(Rows, Models, Listings := 0) => ""
LLM_Menu_LocalServersLiveRows() => []
_LLM_Menu_ConfigBlockReason() => ""
; The brands come from the shared backends.json itself, not a copy: a hand-kept
; table here missed the MTPLX backend the payload lists, and every catalogue
; test then failed on its absent brand.
LLM_GetBackendBrands() => JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\ai\data\backends.json", "UTF-8"))["backends"]

; Minimal WebView2 stand-in so the class reference in the (never-called here)
; ShowWeb path loads. The tests never create a webview.
class WebView2 {
	static create(args*) {
		return { CoreWebView2: {} }
	}
}

#Include ../core/network/engine/external_url_policy.ahk
; The page asks the uninstall owner whether the managed runtime is published;
; the real lookup runs here against the stubbed empty managed root above.
#Include ../ai/engine/ollama/runtime_uninstall.ahk
#Include ../ai/ui/model_browser/init.ahk

; Isolated suite: bail if a stale lock ever hangs RunTests.
_LlmMbWatchdog(*) {
	try FileAppend("`n[WATCHDOG] run_llm_model_browser timed out`n", "*")
	ExitApp(2)
}
SetTimer(_LlmMbWatchdog, -60000)

; The scheduler's suspended re-queue and the browser's own delays read the real
; shared timing registry; _SharedDir above is a stub folder for the catalogue.
#Include ../core/text/engine/toml/helpers.ahk
#Include ../core/timing/engine/config.ahk
TimingsLoadShared(A_ScriptDir . "\..\..\_shared")




; =========================================================
; ======= 1/ Numeric + JS-string helpers ==================
; =========================================================

_MBNum_Integer() {
	AssertEqual("8", _LLM_MBW_Num(8))
	AssertEqual("8", _LLM_MBW_Num(8.0))
}
Test("LLM_MBW_Num: integer renders without decimals", _MBNum_Integer)

_MBNum_Float() {
	AssertEqual("4.22", _LLM_MBW_Num(4.22))
}
Test("LLM_MBW_Num: float keeps two decimals", _MBNum_Float)

_MBNum_NonNumber() {
	AssertEqual("0", _LLM_MBW_Num("abc"))
}
Test("LLM_MBW_Num: non-number defaults to 0", _MBNum_NonNumber)

; The page's own string helper is gone: every string goes through the shared
; JsonStringLiteral (core/text/engine/json.ahk), defined once.

class _MBSessionFakeWebView {
	Executed := []

	ExecuteScriptAsync(Js) {
		this.Executed.Push(Js)
		return Promise.resolve("null")
	}
}

_MBSession_DeferredScriptsStayWithOwner() {
	global _LLM_MBW_WebView, _LLM_MBW_SessionEpoch
	SavedEpoch := _LLM_MBW_SessionEpoch
	HadWebView := IsSet(_LLM_MBW_WebView)
	if HadWebView
		SavedWebView := _LLM_MBW_WebView
	try {
		OldView := _MBSessionFakeWebView()
		NewView := _MBSessionFakeWebView()
		_LLM_MBW_SessionEpoch := 40
		_LLM_MBW_WebView := OldView
		OldWork := [
			_LLM_MBW_RunScript.Bind("old-session-js-1", 40),
			_LLM_MBW_RunScript.Bind("old-session-js-2", 40)
		]

		; Model the close/reopen boundary before the queued timers drain.
		_LLM_MBW_SessionEpoch := 42
		_LLM_MBW_WebView := NewView
		for Work in OldWork
			Work.Call()
		AssertEqual(0, OldView.Executed.Length,
			"closed WebView must receive no deferred execution")
		AssertEqual(0, NewView.Executed.Length,
			"successor WebView must reject every old-session script")

		_LLM_MBW_RunScript("current-session-js", 42)
		AssertEqual(1, NewView.Executed.Length)
		AssertEqual("current-session-js", NewView.Executed[1])
	} finally {
		_LLM_MBW_SessionEpoch := SavedEpoch
		if HadWebView
			_LLM_MBW_WebView := SavedWebView
		else
			_LLM_MBW_WebView := unset
	}
}
Test("LLM_MBW session: deferred JavaScript cannot cross a reopened WebView",
	_MBSession_DeferredScriptsStayWithOwner)


_MBW_BridgeValuesMustBelongToInjectedCatalogue() {
	global _TestIndex
	_TestIndex := Map(
		"Qwen3.5-2B", Map("ollama", "qwen3.5:2b"),
		"NoSource", Map("ollama", "")
	)
	try ValidModel := _LLM_MBW_IsCatalogueModelName("Qwen3.5-2B")
	catch as Err
		throw Error("catalogue bridge validation raised: " . Err.Message
			. " [" . Err.File . ":" . Err.Line . "]")
	AssertTrue(ValidModel,
		"the model name injected into the page must remain selectable")
	AssertFalse(_LLM_MBW_IsCatalogueModelName("unknown-model"),
		"a bridge message must not persist a model that was never injected")
	AssertFalse(_LLM_MBW_IsCatalogueModelName(1),
		"a bridge message must not coerce a non-string model value")
	AssertTrue(_LLM_MBW_IsCatalogueSourceUrl(
		"https://ollama.com/library/qwen3.5:2b"),
		"the exact source URL injected for a catalogue model must remain launchable")
	AssertFalse(_LLM_MBW_IsCatalogueSourceUrl("cmd.exe /c calc"),
		"a bridge message must never pass a command line to Run")
	AssertFalse(_LLM_MBW_IsCatalogueSourceUrl(
		"https://ollama.com/library/unknown"),
		"a bridge message must not launch a source URL absent from the catalogue")
}
Test("LLM model browser: bridge values are restricted to its catalogue (AHK-148)",
	_MBW_BridgeValuesMustBelongToInjectedCatalogue)




; =========================================================
; ======= 2/ Catalogue injection ==========================
; =========================================================

_MBInject_BuildsCatalogue() {
	global _TestIndex, _LLM_MBW_Queue, _LLM_MBW_Ready, _MBW_DepsReady
	; One installed dense model + one MoE model.
	_TestIndex := Map(
		"Qwen3.5-2B", Map("params_b", 2.0, "ram_gb", 1.8, "speed_tok_s", 90, "type", "chat", "ollama", "qwen3.5:2b"),
		"gemma-4-E2B-it", Map("params_b", 5.12, "active_b", 2.0, "ram_gb", 3.3, "speed_tok_s", 40, "type", "chat", "ollama", "gemma:e2b")
	)
	; Daemon ready -> the install scan runs and Qwen is flagged installed.
	_MBW_DepsReady := true
	; No webview is set, so _LLM_MBW_Eval queues the JS instead of executing it.
	_LLM_MBW_Ready := false
	_LLM_MBW_Queue := []
	_LLM_MBW_InjectCatalogue()

	AssertEqual(1, _LLM_MBW_Queue.Length, "catalogue injection should queue exactly one JS call")
	js := _LLM_MBW_Queue[1].Js
	AssertContains(js, 'injectModels({backend:"ollama"')
	AssertContains(js, '"Qwen3.5-2B"')
	AssertContains(js, "params_b:5.12")     ; gemma total
	AssertContains(js, "active_b:2")        ; gemma active
	AssertContains(js, "is_moe:true")       ; gemma is MoE
	AssertContains(js, "installed:true")    ; Qwen tag qwen3.5:2b is in the installed list
	; model-selector-install-button: an installed Ollama greys its install; MLX cannot run here.
	AssertContains(js, 'install:{state:"installed"}')
	AssertContains(js, 'install:{state:"unsupported",reason_key:"model_browser.reason_mlx_unsupported_os"}')
}
Test("LLM_MBW_InjectCatalogue: builds the injectModels() payload", _MBInject_BuildsCatalogue)

; Regression: with the feature OFF the Ollama daemon is down, so the install
; scan must be skipped — otherwise its synchronous /api/tags probe stalls the
; WebView2 message callback and injectModels() never fires (empty table). The
; full catalogue must STILL be injected; only the installed dot is dropped.
_MBInject_DisabledStillListsAllModels() {
	global _TestIndex, _LLM_MBW_Queue, _LLM_MBW_Ready, _MBW_DepsReady, _MBW_OllamaListHits
	_TestIndex := Map(
		"Qwen3.5-2B", Map("params_b", 2.0, "ram_gb", 1.8, "speed_tok_s", 90, "type", "chat", "ollama", "qwen3.5:2b"),
		"gemma-4-E2B-it", Map("params_b", 5.12, "active_b", 2.0, "ram_gb", 3.3, "speed_tok_s", 40, "type", "chat", "ollama", "gemma:e2b")
	)
	_MBW_DepsReady     := false   ; feature disabled / daemon not reachable
	_MBW_OllamaListHits := 0
	_LLM_MBW_Ready := false
	_LLM_MBW_Queue := []
	_LLM_MBW_InjectCatalogue()

	AssertEqual(1, _LLM_MBW_Queue.Length, "catalogue must still be injected when the daemon is not ready")
	js := _LLM_MBW_Queue[1].Js
	AssertContains(js, '"Qwen3.5-2B"')        ; every model is still listed…
	AssertContains(js, '"gemma-4-E2B-it"')
	AssertContains(js, "installed:false")     ; …gemma from the async snapshot
	AssertEqual(0, _MBW_OllamaListHits, "the blocking /api/tags probe must NOT run when the daemon is not ready")
}
Test("LLM_MBW_InjectCatalogue: lists all models without probing when the feature is off", _MBInject_DisabledStillListsAllModels)


; These independent literals exercise the browser adapter rather than a second
; quote-only encoder. A valid JavaScript string must retain every source unit.
_MBW_JsonEscaping(Value, Expected) {
	Row := _LLM_MBW_LocalRow(Value, "fixture-tag", Map(), false, false, true, false)
	AssertTrue(Row is Map, "the actual row builder must retain its structured result")
	AssertEqual(Value, Row["name"], "serialization must retain the original model identity")
	AssertContains(Row["json"], ",name:" . Expected . ",runtime_name:",
		"the production browser row must encode every model-name code unit")
}
for Fixture in [
	["plain", "model", '"model"'],
	["quote", 'a"b', '"a\"b"'],
	["unicode", "é" . Chr(0x1F600), '"é' . Chr(0x1F600) . '"'],
	["backslash", 'a\b', '"a\\b"'],
	["line feed", "a`nb", '"a\nb"'],
	["carriage return", "a`rb", '"a\rb"'],
	["tab", "a`tb", '"a\tb"'],
	["backspace", "a" . Chr(8) . "b", '"a\bb"'],
	["form feed", "a" . Chr(12) . "b", '"a\fb"']
]
	Test("model browser JSON: " . Fixture[1] . " uses the real codec (model-browser-native-json)",
		_MBW_JsonEscaping.Bind(Fixture[2], Fixture[3]))

class _MBW_MessageArgs {
	__New(Text) => this.Text := Text
	TryGetWebMessageAsString() => this.Text
}

_MBW_BridgeRoutesRealMessages(Message, Expected) {
	global _TestIndex, _MBW_SelectedModels, _LLM_MBW_SessionEpoch
	SavedIndex := _TestIndex, SavedSelections := _MBW_SelectedModels
	SavedEpoch := _LLM_MBW_SessionEpoch
	PreviousCritical := Critical("On")
	Fence := {Done: false}
	MarkFence := (*) => Fence.Done := true
	try {
		_TestIndex := Map("Qwen3.5-2B", Map(), 'model\path', Map())
		_MBW_SelectedModels := []
		_LLM_MBW_SessionEpoch += 1
		_LLM_MBW_OnWebMessage(_LLM_MBW_SessionEpoch, 0, _MBW_MessageArgs(Message))
		AssertEqual(0, _MBW_SelectedModels.Length, "the actual COM callback must defer model application")
		; Admit timers only after checking that the COM callback did no inline work.
		Critical("Off")
		SetTimer(MarkFence, -50)
		Started := A_TickCount
		while !Fence.Done && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertTrue(Fence.Done, "the actual native deferred queue must progress")
		AssertEqual(Expected == "" ? 0 : 1, _MBW_SelectedModels.Length,
			"only actual catalogue selection messages reach the model effect port")
		if Expected != ""
			AssertEqual(Expected, _MBW_SelectedModels[1], "decoded JSON must retain the exact catalogue identity")
	} finally {
		SetTimer(MarkFence, 0)
		_TestIndex := SavedIndex
		_MBW_SelectedModels := SavedSelections
		_LLM_MBW_SessionEpoch := SavedEpoch
		Critical(PreviousCritical)
	}
}
for Fixture in [
	["valid ASCII", '{"action":"select_model","name":"Qwen3.5-2B"}', "Qwen3.5-2B"],
	["valid escaped identity", '{"action":"select_model","name":"model\\path"}', 'model\path'],
	["unknown model", '{"action":"select_model","name":"absent"}', ""],
	["numeric model", '{"action":"select_model","name":1}', ""],
	["array message", '[]', ""],
	["malformed message", '{"action":', ""],
	["unknown action", '{"action":"unknown","name":"Qwen3.5-2B"}', ""]
]
	Test("model browser JSON: " . Fixture[1] . " reaches the actual bridge (model-browser-native-json)",
		_MBW_BridgeRoutesRealMessages.Bind(Fixture[2], Fixture[3]))
; model-selector-install-flow: a fresh machine (no owned runtime, no answering
; server, no model) greys every Ollama row and offers the install; a running
; bootstrap shows it running.
_MBInject_FreshMachineOffersInstall() {
	global _TestIndex, _LLM_MBW_Queue, _LLM_MBW_Ready, _MBW_DepsReady, _MBW_Tags, _MBW_DepsChecking
	_TestIndex := Map("Qwen3.5-2B", Map("params_b", 2.0, "ram_gb", 1.8, "type", "chat", "ollama", "qwen3.5:2b"))
	_MBW_DepsReady := false
	_MBW_Tags := []
	try {
		_LLM_MBW_Ready := false
		_LLM_MBW_Queue := []
		_LLM_MBW_InjectCatalogue()
		js := _LLM_MBW_Queue[1].Js
		AssertContains(js, 'id:"ollama"')
		AssertContains(js, 'available:false,reason_key:"model_browser.reason_ollama_missing"')
		AssertContains(js, 'install:{state:"available"}')
		_MBW_DepsChecking := true
		_LLM_MBW_Queue := []
		_LLM_MBW_InjectCatalogue()
		AssertContains(_LLM_MBW_Queue[1].Js, 'install:{state:"running"}')
	} finally {
		_MBW_DepsChecking := false
		_MBW_Tags := ["qwen3.5:2b"]
		_MBW_DepsReady := true
	}
}
Test("LLM_MBW_InjectCatalogue: a fresh machine greys Ollama and offers its install", _MBInject_FreshMachineOffersInstall)

; Sends one page message through the real COM callback and drains its deferral.
_MBW_SendAndDrain(Message) {
	global _LLM_MBW_SessionEpoch
	PreviousCritical := Critical("Off")
	Fence := {Done: false}
	MarkFence := (*) => Fence.Done := true
	try {
		_LLM_MBW_OnWebMessage(_LLM_MBW_SessionEpoch, 0, _MBW_MessageArgs(Message))
		SetTimer(MarkFence, -50)
		Started := A_TickCount
		while !Fence.Done && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertTrue(Fence.Done, "the deferred page action must have run")
	} finally {
		SetTimer(MarkFence, 0)
		Critical(PreviousCritical)
	}
}

_MBW_InstallPayload() {
	global _LLM_MBW_Queue, _LLM_MBW_Ready
	_LLM_MBW_Ready := false
	_LLM_MBW_Queue := []
	_LLM_MBW_InjectCatalogue()
	return _LLM_MBW_Queue[_LLM_MBW_Queue.Length].Js
}

; model-selector-install-click: the button went through the backend selection,
; which with another backend active restarts Ollama silently or, with the AI off,
; does nothing: the click must reach the visible owned install either way, and
; change no backend.
_MBClick_ReachesTheInstallOnEveryBackend(Backend) {
	global _TestIndex, _MBW_DepsReady, _MBW_Tags, _MBW_Installs, _MBW_BackendSets, _LLM_Menu
	_TestIndex := Map("Qwen3.5-2B", Map("ollama", "qwen3.5:2b"))
	_MBW_DepsReady := false, _MBW_Tags := [], _MBW_Installs := [], _MBW_BackendSets := []
	_LLM_Menu["backend"] := Backend
	try {
		_MBW_InstallPayload()
		_MBW_SendAndDrain('{"action":"group_action","backend":"ollama","id":"install"}')
		AssertEqual(1, _MBW_Installs.Length, "the click must reach the owned install")
		AssertEqual(0, _MBW_BackendSets.Length, "an install selects no backend")
	} finally {
		_LLM_Menu.Delete("backend")
		_MBW_Tags := ["qwen3.5:2b"], _MBW_DepsReady := true
	}
}
for Backend in ["ollama", "api"]
	Test("model browser: an install click reaches the owned install with backend " . Backend,
		_MBClick_ReachesTheInstallOnEveryBackend.Bind(Backend))

; model-selector-install-refusal: a click that did not start says so in words.
_MBClick_RefusalIsStatedAndForgotten() {
	global _TestIndex, _MBW_DepsReady, _MBW_Tags, _MBW_Installs, _MBW_InstallThrows
	_TestIndex := Map("Qwen3.5-2B", Map("ollama", "qwen3.5:2b"))
	_MBW_DepsReady := false, _MBW_Tags := [], _MBW_Installs := [], _MBW_InstallThrows := true
	try {
		_MBW_InstallPayload()
		_MBW_SendAndDrain('{"action":"group_action","backend":"ollama","id":"install"}')
		AssertContains(_MBW_InstallPayload(),
			'install:{state:"available",failed_key:"model_browser.install_not_started"}')
		_MBW_InstallThrows := false
		_MBW_SendAndDrain('{"action":"group_action","backend":"ollama","id":"install"}')
		AssertEqual(1, _MBW_Installs.Length)
		AssertContains(_MBW_InstallPayload(), 'install:{state:"available"}')
	} finally {
		_MBW_InstallThrows := false, _MBW_Tags := ["qwen3.5:2b"], _MBW_DepsReady := true
	}
}
Test("model browser: an install that did not start is offered again with its reason", _MBClick_RefusalIsStatedAndForgotten)

; A paused driver greys the install with that reason and installs nothing; an
; installed runtime keeps stating that it is installed.
_MBClick_PausedDriverStatesThePause() {
	global _TestIndex, _MBW_DepsReady, _MBW_Tags, _MBW_Installs
	_TestIndex := Map("Qwen3.5-2B", Map("ollama", "qwen3.5:2b"))
	_MBW_DepsReady := false, _MBW_Tags := [], _MBW_Installs := []
	Suspend(true)
	try {
		AssertContains(_MBW_InstallPayload(),
			'install:{state:"unsupported",reason_key:"model_browser.install_paused"}')
		_MBW_SendAndDrain('{"action":"group_action","backend":"ollama","id":"install"}')
		AssertEqual(0, _MBW_Installs.Length, "a paused driver installs nothing")
		_MBW_DepsReady := true
		AssertContains(_MBW_InstallPayload(), 'install:{state:"installed"}')
	} finally {
		Suspend(false)
		_MBW_Tags := ["qwen3.5:2b"], _MBW_DepsReady := true
	}
}
Test("model browser: a paused driver states the pause on the install button", _MBClick_PausedDriverStatesThePause)

; model-selector-provider-sections: the page groups Ollama rows by the catalogue
; provider, as the Lua drivers send it; the user's own model carries none.
_MBInject_RowsNameTheirProvider() {
	Listed := _LLM_MBW_LocalRow("Qwen3.5-2B", "qwen3.5:2b", Map("provider", "Alibaba"), false, false, false, false)
	AssertContains(Listed["json"], ',provider:"Alibaba",')
	Own := _LLM_MBW_LocalRow("my-tag", "my-tag", Map(), true, false, true, false)
	AssertContains(Own["json"], ',provider:"",')
}
Test("model browser: a catalogue row names its provider, a custom one none", _MBInject_RowsNameTheirProvider)

RunTests()
