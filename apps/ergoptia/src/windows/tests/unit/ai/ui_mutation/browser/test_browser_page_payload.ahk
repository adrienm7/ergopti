; tests/unit/ai/ui_mutation/test_browser_page_payload.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: model browser payload
; DESCRIPTION:
; Exact values of the payload the model selector page receives: rows, group
; tools, backend entries, install states and local server rows.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Small Projections ========
; =====================================
; =====================================

_BrowserMutFamily(Scope) {
	for Row in [["Qwen3-Coder-30B", "Qwen"], ["Llama-3.2-1B", "Llama"], ["Gemma-3n-E4B", "Gemma"],
			["Mistral", "Mistral"], ["phi4", "phi"], ["3model", ""], ["Phi-", "Phi-"], ["a--2", "a"], ["", ""]]
		AssertEqual(Row[2], _LLM_ModelBrowser_GuessFamily(Row[1]), "family of " . Row[1])
}
Test("browser mutation: family is the name before the first digit run", BrowserMutRun.Bind(_BrowserMutFamily))

_BrowserMutNumbers(Scope) {
	for Row in [[8, "8"], [8.0, "8"], [0, "0"], [-3, "-3"], [4.22, "4.22"], [8.5, "8.50"], [2.999, "3.00"],
			["3", "3"], ["2.5", "2.50"], ["abc", "0"], ["", "0"], [Map(), "0"]]
		AssertEqual(Row[2], _LLM_MBW_Num(Row[1]))
}
Test("browser mutation: numeric literal keeps two decimals only when needed", BrowserMutRun.Bind(_BrowserMutNumbers))

_BrowserMutLocalRowRich(Scope) {
	Info := Map("params_b", 5.12, "active_b", 2, "ram_gb", 3.3, "disk_gb", 1.5, "type", "completion",
		"provider", "Alibaba")
	Row := _LLM_MBW_LocalRow("Qwen3.5-2B", "qwen3.5:2b", Info, true, true, false, true)
	AssertEqual('{backend:"ollama",name:"Qwen3.5-2B",runtime_name:"qwen3.5:2b",family:"Qwen",provider:"Alibaba"'
		. ',params_b:5.12,active_b:2,is_moe:true,ram_gb:3.30,disk_gb:1.50,type:"completion",installed:true'
		. ',is_default:true,custom:false,deletable:true,url:"https://ollama.com/library/qwen3.5:2b"}', Row["json"])
	AssertEqual("ollama", Row["backend"])
	AssertEqual("Qwen3.5-2B", Row["name"])
	AssertEqual("qwen3.5:2b", Row["tag"])
	AssertEqual(true, Row["installed"])
	AssertEqual(false, Row["custom"])
	AssertEqual("https://ollama.com/library/qwen3.5:2b", Row["url"])
	AssertEqual(0, Row["row_actions"].Count)
}
Test("browser mutation: a catalogue row carries every column exactly", BrowserMutRun.Bind(_BrowserMutLocalRowRich))

_BrowserMutLocalRowDefaults(Scope) {
	Row := _LLM_MBW_LocalRow("mine", "mine:7b", Map(), false, false, true, false)
	AssertEqual('{backend:"ollama",name:"mine",runtime_name:"mine:7b",family:"",provider:""'
		. ',params_b:0,active_b:0,is_moe:false,ram_gb:0,disk_gb:0,type:"chat",installed:false'
		. ',is_default:false,custom:true,deletable:false,url:""}', Row["json"])
	AssertEqual("", Row["url"])
	AssertEqual(false, Row["installed"])
	AssertEqual(true, Row["custom"])
	Listed := _LLM_MBW_LocalRow("Gemma-3n-E4B", "g:e4b", Map(), false, false, false, false)
	AssertContains(Listed["json"], ',family:"Gemma",provider:"",')
	Custom := _LLM_MBW_LocalRow("Gemma-3n-E4B", "g:e4b", Map("provider", "Google"), false, false, true, false)
	AssertContains(Custom["json"], ',family:"",provider:"",')
}
Test("browser mutation: a row without catalogue data takes the neutral defaults", BrowserMutRun.Bind(_BrowserMutLocalRowDefaults))

_BrowserMutMoe(Scope) {
	for Entry in [
		[10, 10, "10", "false"], [10, 9, "9", "true"], [10, 11, "11", "false"],
		[10, 0, "10", "false"], [10, -1, "10", "false"], [10, 1, "1", "true"], [0, 0, "0", "false"],
		[0, 3, "3", "false"], [10, 0.5, "0.50", "true"]
	] {
		Row := _LLM_MBW_LocalRow("x", "x:1", Map("params_b", Entry[1], "active_b", Entry[2]), false, false, false, false)
		AssertContains(Row["json"], ",active_b:" . Entry[3] . ",is_moe:" . Entry[4] . ",",
			"params " . Entry[1] . " active " . Entry[2])
	}
}
Test("browser mutation: mixture of experts needs a positive active count below the total", BrowserMutRun.Bind(_BrowserMutMoe))

_BrowserMutRowPending(Scope) {
	global _LLM_MBW_PullPercents
	_LLM_MBW_PullPercents := Map("t:1", "41.9")
	Row := _LLM_MBW_LocalRow("x", "t:1", Map(), false, false, false, false)
	AssertContains(Row["json"], ',deletable:false,pending:"download",progress:41,url:')
	Other := _LLM_MBW_LocalRow("x", "t:2", Map(), false, false, false, false)
	AssertContains(Other["json"], ",deletable:false,url:")
	AssertFalse(InStr(Other["json"], "pending") > 0)
}
Test("browser mutation: a running pull shows on its own tag only", BrowserMutRun.Bind(_BrowserMutRowPending))

_BrowserMutToolAndUrl(Scope) {
	Tools := Map(), Action := (*) => 1
	AssertEqual('{id:"a\"b",text:"Label"}', _LLM_MBW_Tool(Tools, "api", 'a"b', "Label", Action))
	AssertEqual(1, Tools.Count)
	AssertTrue(Tools['api`na"b'] == Action)
	AssertEqual("https://ollama.com/library/q:7b", _LLM_ModelLibraryUrl("q:7b"))
}
Test("browser mutation: a group tool is registered under its backend and id", BrowserMutRun.Bind(_BrowserMutToolAndUrl))





; ======================================
; ======================================
; ======= 2/ Install And Backend =======
; ======================================
; ======================================

_BrowserMutInstallState(Scope) {
	Scope.Stub(LLM_Deps_IsChecking, (*) => false)
	AssertEqual("installed", _LLM_MBW_OllamaInstallState(true))
	AssertEqual("available", _LLM_MBW_OllamaInstallState(false))
	Scope.Stub(LLM_Deps_IsChecking, (*) => true)
	AssertEqual("running", _LLM_MBW_OllamaInstallState(true))
	AssertEqual("running", _LLM_MBW_OllamaInstallState(false))
}
Test("browser mutation: install state is running, installed or available", BrowserMutRun.Bind(_BrowserMutInstallState))

_BrowserMutInstallJson(Scope) {
	global _LLM_MBW_InstallRefusedKey
	Scope.Stub(LLM_Deps_IsChecking, (*) => false)
	AssertEqual('{state:"unsupported",reason_key:"config.bad"}', _LLM_MBW_OllamaInstallJson("config.bad", false))
	AssertEqual('{state:"available"}', _LLM_MBW_OllamaInstallJson("", false))
	AssertEqual('{state:"installed"}', _LLM_MBW_OllamaInstallJson("", true))
	_LLM_MBW_InstallRefusedKey := "why.not"
	AssertEqual('{state:"available",failed_key:"why.not"}', _LLM_MBW_OllamaInstallJson("", false))
	AssertEqual('{state:"installed"}', _LLM_MBW_OllamaInstallJson("", true))
	Scope.Stub(LLM_Deps_IsChecking, (*) => true)
	AssertEqual('{state:"running"}', _LLM_MBW_OllamaInstallJson("", false))
	Scope.Stub(LLM_Deps_IsChecking, (*) => false)
	WasSuspended := A_IsSuspended
	Suspend(true)
	try {
		AssertEqual('{state:"unsupported",reason_key:"model_browser.install_paused"}', _LLM_MBW_OllamaInstallJson("", false))
		AssertEqual('{state:"installed"}', _LLM_MBW_OllamaInstallJson("", true))
		AssertEqual('{state:"unsupported",reason_key:"config.bad"}', _LLM_MBW_OllamaInstallJson("config.bad", false))
	} finally Suspend(WasSuspended)
}
Test("browser mutation: the install button states its refusal, pause and last failure", BrowserMutRun.Bind(_BrowserMutInstallJson))

_BrowserMutBackendJson(Scope) {
	Scope.Stub(LLM_GetBackendBrands, _BrowserMutBrands)
	AssertEqual('{id:"api",brand:"Remote",emoji:"W",kind:"cloud",available:true,actions:[]}',
		_LLM_MBW_BackendJson("api", true, "", [], false))
	AssertEqual('{id:"mlx",brand:"Mx",emoji:"M",kind:"local",available:false,reason_key:"r.k",add_model:true'
		. ',install:{x},actions:[{1},{2},{3}]}',
		_LLM_MBW_BackendJson("mlx", false, "r.k", ["{1}", "{2}", "{3}"], true, "{x}"))
}
Test("browser mutation: a backend entry lists only what it has", BrowserMutRun.Bind(_BrowserMutBackendJson))

_BrowserMutRuntime(Scope) {
	Scope.Spy(LLM_OllamaManagedRuntimePresent, "present", "yes")
	AssertEqual("yes", _LLM_MBW_OllamaRuntimePresent())
	AssertEqual(1, Scope.Of("present").Length)
}
Test("browser mutation: the runtime lookup asks the managed owner", BrowserMutRun.Bind(_BrowserMutRuntime))





; =====================================
; =====================================
; ======= 3/ Whole Payload ============
; =====================================
; =====================================

class _BrowserMutWorld {
	__New(Scope) {
		this.Scope := Scope
		this.Index := Map()
		this.Tags := []
		this.Failed := false
		this.Ready := false
		this.Checking := false
		this.Runtime := false
		this.Blocked := ""
		this.Live := []
		this.PortDefault := 11435
		this.ApiRows := 0
		this.SeenListings := false
		Scope.Stub(t, (Key) => " T:" . Key . " %s ")
		Scope.Stub(LLM_GetBackendBrands, _BrowserMutBrands)
		Scope.Stub(LLM_GetModelIndex, (*) => this.Index)
		Scope.Stub(_LLM_GetInstalledTagsCached, (*) => this.Tags)
		Scope.Stub(_LLM_Menu_ModelDisplayText, (*) => "Active text")
		Scope.Stub(LLM_Deps_HasFailed, (*) => this.Failed)
		Scope.Stub(LLM_Deps_IsReady, (*) => this.Ready)
		Scope.Stub(LLM_Deps_IsChecking, (*) => this.Checking)
		Scope.Stub(_LLM_DefaultFor, (Key, Default := "") => (Key == "llm_ollama_owned_port"
			? this.PortDefault : (Key == "llm_model" ? "Alpha-1" : Default)))
		Scope.Stub(_LLM_Menu_ApiEntryPageRows, ObjBindMethod(this, "Entries"))
		Scope.Stub(LLM_Menu_LocalServersLiveRows, (*) => this.Live)
		Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => this.Blocked)
		Scope.Stub(_LLM_MBW_OllamaRuntimePresent, (*) => this.Runtime)
	}

	Entries(Rows, Models, Listings := 0) {
		global _LLM_MBW_Listings
		this.ApiRows += 1
		this.SeenListings := Listings == _LLM_MBW_Listings
		Models.Push("{api}")
		Rows["api`nentry"] := Map("x", 1)
	}

	/** The payload as text. */
	Build() => _LLM_MBW_BuildPayload()

	/** One backend's slice of the payload text. */
	Backend(Id, Next) {
		Payload := this.Build()
		From := InStr(Payload, '{id:"' . Id . '",brand:')
		To := InStr(Payload, Next, , From + 1)
		return SubStr(Payload, From, To - From)
	}
}

_BrowserMutWholePayload(Scope) {
	global _LLM_MBW_Rows, _LLM_MBW_Tools, _LLM_Menu
	W := _BrowserMutWorld(Scope)
	W.Index := Map("Alpha-1", Map("ollama", "alpha:1"), "Beta-2", Map("ollama", "Beta:2"),
		"NoTag-3", Map("ollama", ""), "NotAMap-4", "text", "Missing-5", Map())
	W.Tags := ["beta:2", "Zed:9"]
	_LLM_Menu := Map("backend", "ollama", "ollama_port", 11435)
	Payload := W.Build()
	AssertEqual(1, W.ApiRows)
	AssertTrue(W.SeenListings, "the entry rows read the page's listings")
	Alpha := _LLM_MBW_LocalRow("Alpha-1", "alpha:1", W.Index["Alpha-1"], false, true, false, true)["json"]
	Beta := _LLM_MBW_LocalRow("Beta-2", "Beta:2", W.Index["Beta-2"], true, false, false, true)["json"]
	Zed := _LLM_MBW_LocalRow("Zed:9", "Zed:9", Map(), true, false, true, true)["json"]
	PortTool := '{id:"ollama_port",text:" T:menu.llm.ollama_port_label 11435 "}'
	AddTool := '{id:"add_api",text:" T:menu.llm.api_add_entry %s "}'
	Expected := '{backend:"ollama",active:"Active text",capabilities:{disable:true},backends:['
		. '{id:"ollama",brand:"Llama",emoji:"L",kind:"local",available:true,add_model:true,install:{state:"installed"}'
		. ',actions:[' . PortTool . ']},'
		. '{id:"mlx",brand:"Mx",emoji:"M",kind:"local",available:false,reason_key:"model_browser.reason_mlx_unsupported_os"'
		. ',install:{state:"unsupported",reason_key:"model_browser.reason_mlx_unsupported_os"},actions:[]},'
		. '{id:"mtplx",brand:"Tp",emoji:"T",kind:"local",available:false,reason_key:"model_browser.reason_mtplx_unsupported_os"'
		. ',install:{state:"unsupported",reason_key:"model_browser.reason_mtplx_unsupported_os"},actions:[]},'
		. '{id:"api",brand:"Remote",emoji:"W",kind:"cloud",available:true,actions:[' . AddTool . ']}'
		. '],models:[' . Alpha . "," . Beta . "," . Zed . ",{api}]}"
	AssertEqual(Expected, Payload)
	Keys := ""
	for Key in _LLM_MBW_Rows
		Keys .= Key . ";"
	AssertEqual("api`nentry;ollama`nAlpha-1;ollama`nBeta-2;ollama`nZed:9;", Keys)
	AssertEqual(true, _LLM_MBW_Rows["ollama`nBeta-2"]["installed"])
	AssertEqual(false, _LLM_MBW_Rows["ollama`nAlpha-1"]["installed"])
	Names := ""
	for Key in _LLM_MBW_Tools
		Names .= Key . ";"
	AssertEqual("api`nadd_api;ollama`ninstall;ollama`nollama_port;", Names)
}
Test("browser mutation: the whole payload lists catalogue, own and API rows with their tools", BrowserMutRun.Bind(_BrowserMutWholePayload))

_BrowserMutPortTools(Scope) {
	global _LLM_MBW_Tools, _LLM_Menu
	W := _BrowserMutWorld(Scope)
	Scope.Spy(LLM_Menu_PromptOllamaPort, "prompt")
	Scope.Spy(LLM_Menu_ResetOllamaPort, "reset")
	Scope.Spy(_LLM_Menu_PromptApiEntry, "add")
	Scope.Spy(_LLM_MBW_InstallOllama, "install")
	_LLM_Menu := Map("ollama_port", 12000)
	Payload := W.Build()
	AssertContains(Payload, 'actions:[{id:"ollama_port",text:" T:menu.llm.ollama_port_label 12000 "},'
		. '{id:"ollama_port_reset",text:"T:menu.llm.reset_label 11435"}]')
	AssertContains(Payload, '{backend:"ollama",')
	_LLM_MBW_Tools["ollama`nollama_port"].Call()
	_LLM_MBW_Tools["ollama`nollama_port_reset"].Call()
	_LLM_MBW_Tools["api`nadd_api"].Call()
	_LLM_MBW_Tools["ollama`ninstall"].Call()
	AssertEqual(1, Scope.Of("prompt").Length)
	AssertEqual(0, Scope.Of("prompt")[1].args.Length)
	AssertEqual(1, Scope.Of("reset").Length)
	AssertEqual(11435, Scope.Of("reset")[1].args[1])
	AssertEqual(1, Scope.Of("add").Length)
	AssertEqual("", Scope.Of("add")[1].args[1])
	AssertEqual(1, Scope.Of("install").Length)
	_LLM_Menu := Map()
	Plain := W.Build()
	AssertContains(Plain, 'text:" T:menu.llm.ollama_port_label 11435 "')
	AssertFalse(InStr(Plain, "ollama_port_reset") > 0, "the default port offers no reset")
	AssertFalse(_LLM_MBW_Tools.Has("ollama`nollama_port_reset"))
}
Test("browser mutation: port tools show the port and offer a reset only away from the default", BrowserMutRun.Bind(_BrowserMutPortTools))

_BrowserMutDeletable(Scope) {
	global _LLM_Menu
	W := _BrowserMutWorld(Scope)
	W.Index := Map("Alpha-1", Map("ollama", "alpha:1"))
	W.Tags := ["own:1"]
	_LLM_Menu := Map("backend", "api")
	Payload := W.Build()
	AssertContains(Payload, '{backend:"api",')
	AssertEqual(2, _BrowserMutCount(Payload, "deletable:false"))
	AssertEqual(0, _BrowserMutCount(Payload, "deletable:true"))
	_LLM_Menu := Map("backend", "ollama")
	Payload := W.Build()
	AssertEqual(2, _BrowserMutCount(Payload, "deletable:true"))
}
Test("browser mutation: delete is offered on the Ollama backend only", BrowserMutRun.Bind(_BrowserMutDeletable))

_BrowserMutAvailability(Scope) {
	W := _BrowserMutWorld(Scope)
	Missing := 'available:false,reason_key:"model_browser.reason_ollama_missing",install:{state:"available"}'
	Ok := 'available:true,add_model:true,install:{state:"installed"}'
	Read := () => W.Backend("ollama", '{id:"mlx"')
	AssertContains(Read(), Missing)
	W.Ready := true
	AssertContains(Read(), Ok)
	W.Ready := false, W.Tags := ["a:1"]
	AssertContains(Read(), Ok)
	W.Tags := [], W.Runtime := true
	AssertContains(Read(), Ok)
	W.Failed := true, W.Ready := true, W.Tags := ["a:1"]
	AssertContains(Read(), Missing, "a failed bootstrap overrides every sign of an install")
	W.Failed := false, W.Blocked := "config.cause"
	AssertContains(Read(), 'available:false,reason_key:"config.cause",install:{state:"unsupported",reason_key:"config.cause"}')
	AssertContains(W.Build(), '{id:"api",brand:"Remote",emoji:"W",kind:"cloud",available:false,reason_key:"config.cause",actions:[')
}
Test("browser mutation: Ollama is greyed until installed and every backend by a config refusal", BrowserMutRun.Bind(_BrowserMutAvailability))





; =====================================
; =====================================
; ======= 4/ Local Server Rows ========
; =====================================
; =====================================

_BrowserMutServers(Scope) {
	Scope.Stub(t, (Key) => "T:" . Key)
	Select := (*) => "selected", KeyAction := (*) => "key", AddressAction := (*) => "addr"
	Rescan := (*) => "rescan", First := (*) => 1, Third := (*) => 3
	Live := [
		"not a map",
		Map("separator", true),
		Map("label", "T:menu.llm.local_servers.header", "disabled", true),
		Map("label", "T:menu.llm.local_servers.rescan", "disabled", true),
		Map("label", "T:menu.llm.local_servers.rescan", "action", Rescan),
		Map("label", "ignored", "items", "not an array"),
		Map("label", "Studio 🖥️ — localhost:1", "items", [
			"text",
			Map("label", "no models", "disabled", true),
			Map("label", "m-one", "action", Select),
			Map("label", "m-two", "action", Select),
			Map("separator", true),
			Map("label", "addr row", "action", AddressAction),
			Map("label", "T:menu.llm.local_servers.api_key", "action", KeyAction)]),
		Map("label", "Keyed 🖥️ — localhost:2", "items", [
			Map("label", "T:menu.llm.local_servers.api_key", "action", KeyAction),
			Map("separator", true),
			Map("label", "addr2", "action", AddressAction)]),
		Map("label", "T:menu.llm.local_servers.other_address", "items", [
			Map("label", "Studio", "action", First), Map("label", "none"), "junk",
			Map("label", "Keyed", "action", Third)])
	]
	Scope.Stub(LLM_Menu_LocalServersLiveRows, (*) => Live)
	Rows := Map(), Tools := Map(), Models := [], ApiTools := []
	_LLM_MBW_LocalServerRows(Rows, Tools, Models, ApiTools)

	AssertEqual(3, ApiTools.Length)
	AssertEqual('{id:"rescan",text:"T:menu.llm.local_servers.rescan"}', ApiTools[1])
	AssertEqual('{id:"address_1",text:"T:menu.llm.local_servers.other_address — Studio"}', ApiTools[2])
	AssertEqual('{id:"address_4",text:"T:menu.llm.local_servers.other_address — Keyed"}', ApiTools[3])
	AssertEqual(3, Tools.Count)
	AssertTrue(Tools["api`nrescan"] == Rescan)
	AssertTrue(Tools["api`naddress_1"] == First)
	AssertTrue(Tools["api`naddress_4"] == Third)

	Actions := '[{id:"address",text:"addr row"},{id:"set_key",text:"T:menu.llm.local_servers.api_key"}]'
	AssertEqual(3, Models.Length)
	AssertEqual('{backend:"api",name:"Studio/m-one",runtime_name:"m-one",provider:"Studio",installed:true,actions:'
		. Actions . "}", Models[1])
	AssertEqual('{backend:"api",name:"Studio/m-two",runtime_name:"m-two",provider:"Studio",installed:true,actions:'
		. Actions . "}", Models[2])
	AssertEqual('{backend:"api",name:"Keyed",provider:"Keyed",installed:true,available:false'
		. ',hint_key:"model_browser.hint_api_no_key",actions:[{id:"set_key",text:"T:menu.llm.local_servers.api_key"},'
		. '{id:"address",text:"addr2"}]}', Models[3])
	AssertEqual(3, Rows.Count)
	One := Rows["api`nStudio/m-one"]
	AssertEqual("api", One["backend"])
	AssertEqual("Studio/m-one", One["name"])
	AssertEqual(true, One["installed"])
	AssertTrue(One["select"] == Select)
	AssertEqual(2, One["row_actions"].Count)
	AssertTrue(One["row_actions"]["set_key"] == KeyAction)
	AssertTrue(One["row_actions"]["address"] == AddressAction)
	AssertEqual(Models[1], One["json"])
	Keyed := Rows["api`nKeyed"]
	AssertFalse(Keyed.Has("select"))
	AssertEqual("api", Keyed["backend"])
	AssertEqual("Keyed", Keyed["name"])
	AssertEqual(true, Keyed["installed"])
	AssertEqual(Models[3], Keyed["json"])
	AssertEqual(2, Keyed["row_actions"].Count)
}
Test("browser mutation: live server rows become API rows, row actions and group tools", BrowserMutRun.Bind(_BrowserMutServers))





; =====================================
; =====================================
; ======= 5/ Owned Install ============
; =====================================
; =====================================

_BrowserMutInstall(Scope) {
	global _LLM_MBW_InstallRefusedKey, _LLM_Menu
	_LLM_Menu := Map("model", "M-1")
	Scope.Spy(LLM_ModelBrowser_Refresh, "refresh")
	Scope.Spy(NotifyPausedRefusal, "paused")
	Scope.Spy(LLM_Deps_CheckAndInstall, "install")
	_LLM_MBW_InstallRefusedKey := "old"
	AssertEqual(true, _LLM_MBW_InstallOllama())
	AssertEqual("", _LLM_MBW_InstallRefusedKey)
	AssertEqual(1, Scope.Of("install").Length)
	Args := Scope.Of("install")[1].args
	AssertEqual("M-1", Args[1])
	AssertEqual(1, Scope.Of("refresh").Length)
	Args[2].Call(), Args[3].Call()
	AssertEqual(3, Scope.Of("refresh").Length, "both outcomes repaint the page")
	AssertEqual(0, Scope.Of("paused").Length)
	_LLM_Menu := Map()
	Scope.Calls := []
	_LLM_MBW_InstallOllama()
	AssertEqual("", Scope.Of("install")[1].args[1])
	Scope.Calls := []
	Scope.Stub(LLM_Deps_CheckAndInstall, _BrowserMutThrow.Bind("no owner"))
	AssertEqual(false, _LLM_MBW_InstallOllama())
	AssertEqual("model_browser.install_not_started", _LLM_MBW_InstallRefusedKey)
	AssertEqual(1, Scope.Of("refresh").Length)
	Scope.Calls := []
	WasSuspended := A_IsSuspended
	Suspend(true)
	try {
		AssertEqual(false, _LLM_MBW_InstallOllama())
		AssertEqual(1, Scope.Of("paused").Length)
		AssertEqual("An Ollama install", Scope.Of("paused")[1].args[1])
		AssertEqual(1, Scope.Of("refresh").Length)
		AssertEqual(0, Scope.Of("install").Length)
		AssertEqual("model_browser.install_not_started", _LLM_MBW_InstallRefusedKey, "a refused pause keeps the reason")
	} finally Suspend(WasSuspended)
}
Test("browser mutation: the install click runs the owned bootstrap or says why not", BrowserMutRun.Bind(_BrowserMutInstall))
