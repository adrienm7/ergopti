; tests/unit/ai/ui_mutation/test_browser_page_actions.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: model browser messages and actions
; DESCRIPTION:
; What the page's messages do: which ones are refused, which effect each action
; reaches, with which arguments, and what never happens on a refusal path.
; ==============================================================================

#Requires AutoHotkey v2.0

class _BrowserMutMessage {
	__New(Text) => this.Text := Text
	TryGetWebMessageAsString() {
		if this.Text == "<throw>"
			throw Error("not a string message")
		return this.Text
	}
}

/** Replaces every effect a page message can reach and records it. */
_BrowserMutEffects(Scope) {
	Scope.Spy(_LLM_MBW_OnPageReady, "page_ready")
	Scope.Spy(_LLM_MBW_OnClose, "close")
	Scope.Spy(_LLM_MBW_RunAction, "run")
	Scope.Spy(_LLM_MBW_ApplyModel, "apply")
	Scope.Spy(_LLM_MBW_RepaintRefusal, "repaint")
	Scope.Spy(ExternalUrl_OpenHttp, "open")
	Scope.Spy(LoggerWarn, "warn")
}

_BrowserMutDeferredCount(Scope) {
	return Scope.Of("run").Length + Scope.Of("apply").Length + Scope.Of("close").Length
}

/** Delivers one page message and lets what it deferred run. */
_BrowserMutSend(Scope, Text, Epoch := 500) {
	PreviousCritical := Critical("On")
	try {
		Before := _BrowserMutDeferredCount(Scope)
		_LLM_MBW_OnWebMessage(Epoch, 0, _BrowserMutMessage(Text))
		Scope.Immediate := _BrowserMutDeferredCount(Scope) - Before
	} finally Critical(PreviousCritical)
	BrowserMutDrain()
}





; =====================================
; =====================================
; ======= 1/ Message Admission ========
; =====================================
; =====================================

_BrowserMutDropped(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "")
	for Text in ["<throw>", "{", "[]", '"text"', "1", '{"action":5}', '{"action":{}}']
		_BrowserMutSend(Scope, Text)
	_BrowserMutSend(Scope, "ready", 499)
	_BrowserMutSend(Scope, '{"action":"close"}', 501)
	AssertEqual(0, Scope.Calls.Length, "a malformed or stale message reaches nothing")
}
Test("browser mutation: malformed and stale messages reach nothing", BrowserMutRun.Bind(_BrowserMutDropped))

_BrowserMutReady(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "blocked")
	WasSuspended := A_IsSuspended
	Suspend(true)
	try _BrowserMutSend(Scope, "ready")
	finally Suspend(WasSuspended)
	AssertEqual(1, Scope.Calls.Length, "ready is a page signal: no pause or config refusal")
	AssertEqual(500, Scope.Of("page_ready")[1].args[1])
}
Test("browser mutation: ready is honoured while paused and blocked", BrowserMutRun.Bind(_BrowserMutReady))

_BrowserMutCloseMessage(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "blocked")
	_BrowserMutSend(Scope, '{"action":"close"}')
	AssertEqual(0, Scope.Immediate, "the teardown leaves the COM callback")
	AssertEqual(1, Scope.Of("close").Length)
	AssertEqual(1, Scope.Calls.Length, "closing writes nothing, so nothing is refused")
}
Test("browser mutation: the page's Escape closes without a config check", BrowserMutRun.Bind(_BrowserMutCloseMessage))

_BrowserMutCloseStale(Scope) {
	global _LLM_MBW_SessionEpoch
	_BrowserMutEffects(Scope)
	PreviousCritical := Critical("On")
	try {
		_LLM_MBW_OnWebMessage(500, 0, _BrowserMutMessage('{"action":"close"}'))
		_LLM_MBW_SessionEpoch := 501
	} finally Critical(PreviousCritical)
	BrowserMutDrain()
	AssertEqual(0, Scope.Calls.Length, "a deferred close cannot close a successor window")
}
Test("browser mutation: a deferred close cannot reach a successor", BrowserMutRun.Bind(_BrowserMutCloseStale))

_BrowserMutBlocked(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "config.cause")
	_BrowserMutSend(Scope, '{"action":"select_model","backend":"ollama","name":"a"}')
	AssertEqual(1, Scope.Of("repaint").Length)
	AssertEqual(500, Scope.Of("repaint")[1].args[1])
	AssertEqual(1, Scope.Of("warn").Length)
	Args := Scope.Of("warn")[1].args
	AssertEqual("select_model", Args[3])
	AssertEqual("config.cause", Args[4])
	AssertEqual(0, Scope.Of("run").Length)
	AssertEqual(0, Scope.Of("apply").Length)
}
Test("browser mutation: a config refusal repaints and runs nothing", BrowserMutRun.Bind(_BrowserMutBlocked))

_BrowserMutOpenUrl(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "config.cause")
	Scope.Stub(LLM_GetModelIndex, (*) => Map("A", Map("ollama", "a:1")))
	_BrowserMutSend(Scope, '{"action":"open_url","url":"https://ollama.com/library/a:1"}')
	AssertEqual(1, Scope.Of("open").Length, "opening a page writes nothing, so no config block applies")
	AssertEqual("https://ollama.com/library/a:1", Scope.Of("open")[1].args[1])
	_BrowserMutSend(Scope, '{"action":"open_url","url":"https://ollama.com/library/b:1"}')
	_BrowserMutSend(Scope, '{"action":"open_url"}')
	AssertEqual(1, Scope.Of("open").Length)
	AssertEqual(0, Scope.Of("repaint").Length)
	AssertEqual(0, Scope.Of("run").Length)
}
Test("browser mutation: only a catalogue page is opened", BrowserMutRun.Bind(_BrowserMutOpenUrl))

_BrowserMutRouting(Scope) {
	_BrowserMutEffects(Scope)
	Scope.Stub(_LLM_Menu_ConfigBlockReason, (*) => "")
	Scope.Stub(LLM_GetModelIndex, (*) => Map("A", Map("ollama", "a:1")))
	_BrowserMutSend(Scope, '{"action":"select_model","name":"A"}')
	AssertEqual(0, Scope.Immediate, "a selection leaves the COM callback first")
	AssertEqual(1, Scope.Of("apply").Length)
	AssertEqual("A", Scope.Of("apply")[1].args[1])
	AssertEqual(500, Scope.Of("apply")[1].args[2])
	AssertEqual(0, Scope.Of("run").Length)
	_BrowserMutSend(Scope, '{"action":"select_model","name":"Z"}')
	_BrowserMutSend(Scope, '{"action":"select_model"}')
	AssertEqual(1, Scope.Of("apply").Length)
	AssertEqual(0, Scope.Of("run").Length)
	_BrowserMutSend(Scope, '{"action":"select_model","backend":"ollama","name":"Z"}')
	AssertEqual(0, Scope.Immediate)
	AssertEqual(1, Scope.Of("run").Length)
	Args := Scope.Of("run")[1].args
	AssertEqual("Z", Args[1]["name"])
	AssertEqual(500, Args[2])
	_BrowserMutSend(Scope, '{"action":"download_model","name":"A"}')
	_BrowserMutSend(Scope, '{}')
	AssertEqual(3, Scope.Of("run").Length)
	AssertEqual("download_model", Scope.Of("run")[2].args[1]["action"])
	AssertEqual(1, Scope.Of("apply").Length)
}
Test("browser mutation: each action is deferred to its own handler", BrowserMutRun.Bind(_BrowserMutRouting))

_BrowserMutRepaint(Scope) {
	global _LLM_MBW_SessionEpoch
	Scope.Spy(LLM_ModelBrowser_Refresh, "refresh")
	PreviousCritical := Critical("On")
	try {
		_LLM_MBW_RepaintRefusal(500)
		AssertEqual(0, Scope.Calls.Length, "the repaint is deferred off the callback")
	} finally Critical(PreviousCritical)
	BrowserMutDrain()
	AssertEqual(1, Scope.Of("refresh").Length)
	_LLM_MBW_RepaintRefusal(499)
	BrowserMutDrain()
	AssertEqual(1, Scope.Of("refresh").Length, "a stale session repaints nothing")
}
Test("browser mutation: a refusal repaints only its own session", BrowserMutRun.Bind(_BrowserMutRepaint))





; =====================================
; =====================================
; ======= 2/ Action Effects ===========
; =====================================
; =====================================

class _BrowserMutActions {
	__New(Scope) {
		global _LLM_MBW_Rows, _LLM_MBW_Tools, _LLM_Menu
		this.Scope := Scope
		this.Failed := false
		this.SetModelResult := 1
		this.SetBackendResult := 1
		this.SelectResult := 1
		this.Selected := []
		this.Valid := true
		Scope.Stub(LLM_Deps_HasFailed, (*) => this.Failed)
		Scope.Stub(LLM_Menu_SetModel, ObjBindMethod(this, "SetModel"))
		Scope.Stub(LLM_Menu_SetBackend, ObjBindMethod(this, "SetBackend"))
		Scope.Stub(LLM_ValidModelIdentifier, ObjBindMethod(this, "Validate"))
		Scope.Spy(_LLM_Menu_PullModel, "pull")
		Scope.Spy(_LLM_Menu_PromptDeleteCachedModel, "delete")
		Scope.Spy(_LLM_MBW_OnClose, "close")
		Scope.Spy(LLM_ModelBrowser_Refresh, "refresh")
		Scope.Spy(LoggerWarn, "warn")
		Scope.Spy(LoggerError, "error")
		Scope.Spy(LoggerInfo, "info")
		this.ToolCalls := []
		this.RowCalls := []
		_LLM_MBW_Tools := Map("ollama`ninstall", (*) => this.ToolCalls.Push("install"),
			"api`nadd", (*) => this.ToolCalls.Push("add"))
		_LLM_MBW_Rows := Map(
			"ollama`nListed", this.Row("Listed", "listed:1", true, false),
			"ollama`nAbsent", this.Row("Absent", "absent:1", false, false),
			"ollama`nOwn", this.Row("Own", "own:1", true, true),
			"ollama`nOwnGone", this.Row("OwnGone", "gone:1", false, true),
			"api`nServed", Map("name", "Served", "select", ObjBindMethod(this, "Select"),
				"row_actions", Map("set_key", (*) => this.RowCalls.Push("key"))),
			"api`nKeyless", Map("name", "Keyless", "row_actions", Map()))
		_LLM_Menu := Map("backend", "ollama")
	}

	Row(Name, Tag, Installed, Custom) {
		return Map("name", Name, "tag", Tag, "installed", Installed, "custom", Custom,
			"row_actions", Map("address", (*) => this.RowCalls.Push("address:" . Name)))
	}

	SetModel(Name) {
		this.Scope.Calls.Push({name: "set_model", args: [Name]})
		return this.SetModelResult
	}

	SetBackend(Id) {
		this.Scope.Calls.Push({name: "set_backend", args: [Id]})
		return this.SetBackendResult
	}

	Validate(Backend, Name) {
		this.Scope.Calls.Push({name: "validate", args: [Backend, Name]})
		return this.Valid
	}

	Select() {
		this.Selected.Push("served")
		return this.SelectResult
	}

	/** Runs one payload in the current session. */
	Run(Action, Backend := unset, Name := unset, Id := unset) {
		Payload := Map("action", Action)
		if IsSet(Backend)
			Payload["backend"] := Backend
		if IsSet(Name)
			Payload["name"] := Name
		if IsSet(Id)
			Payload["id"] := Id
		this.Scope.Calls := []
		this.Selected := [], this.ToolCalls := [], this.RowCalls := []
		_LLM_MBW_RunAction(Payload, 500)
	}

	Count(Name) => this.Scope.Of(Name).Length
}

_BrowserMutStaleAction(Scope) {
	A := _BrowserMutActions(Scope)
	for Epoch in [499, 501] {
		_LLM_MBW_RunAction(Map("action", "disable_model"), Epoch)
		_LLM_MBW_RunAction(Map("action", "group_action", "backend", "api", "id", "add"), Epoch)
	}
	AssertEqual(0, Scope.Calls.Length)
	AssertEqual(0, A.ToolCalls.Length)
}
Test("browser mutation: an action of another session runs nothing", BrowserMutRun.Bind(_BrowserMutStaleAction))

_BrowserMutDisable(Scope) {
	global _LLM_MBW_SessionEpoch
	A := _BrowserMutActions(Scope)
	A.Run("disable_model")
	AssertEqual(1, A.Count("set_model"))
	AssertEqual("", Scope.Of("set_model")[1].args[1])
	AssertEqual(1, A.Count("close"))
	for Result in [0, 2] {
		A.SetModelResult := Result
		A.Run("disable_model")
		AssertEqual(0, A.Count("close"), "only an applied change closes the page")
	}
	Scope.Stub(LLM_Menu_SetModel, (*) => (_LLM_MBW_SessionEpoch := 501, 1))
	A.Run("disable_model")
	AssertEqual(0, A.Count("close"), "a successor page stays open")
}
Test("browser mutation: disabling clears the model and closes only when applied", BrowserMutRun.Bind(_BrowserMutDisable))

_BrowserMutGroup(Scope) {
	A := _BrowserMutActions(Scope)
	A.Run("group_action", "ollama", , "install")
	AssertEqual(1, A.ToolCalls.Length)
	AssertEqual("install", A.ToolCalls[1])
	AssertEqual(0, A.Count("refresh"))
	AssertEqual(0, A.Count("warn"))
	A.Run("group_action", "api", , "add")
	AssertEqual("add", A.ToolCalls[1])
	for Case_ in [["api", "install"], ["ollama", "add"], ["ollama", "nope"]] {
		A.Run("group_action", Case_[1], , Case_[2])
		AssertEqual(0, A.ToolCalls.Length)
		AssertEqual(1, A.Count("warn"))
		AssertEqual(Case_[2], Scope.Of("warn")[1].args[3])
		AssertEqual(Case_[1], Scope.Of("warn")[1].args[4])
		AssertEqual(1, A.Count("refresh"), "a refused tool repaints the page")
	}
	A.Run("group_action", "api", , 7)
	AssertEqual(0, A.ToolCalls.Length)
	AssertEqual("", Scope.Of("warn")[1].args[3], "a non-string id is not read")
	A.Run("group_action", 7, , "add")
	AssertEqual("", Scope.Of("warn")[1].args[4], "a non-string backend is not read")
}
Test("browser mutation: a group action runs only a tool of the payload", BrowserMutRun.Bind(_BrowserMutGroup))

_BrowserMutAdd(Scope) {
	A := _BrowserMutActions(Scope)
	A.Run("add_model", "ollama", "new:1")
	AssertEqual(1, A.Count("pull"))
	AssertEqual("new:1", Scope.Of("pull")[1].args[1])
	AssertEqual(true, Scope.Of("pull")[1].args[2])
	AssertEqual("ollama", Scope.Of("validate")[1].args[1])
	AssertEqual("new:1", Scope.Of("validate")[1].args[2])
	AssertEqual(0, A.Count("warn"))
	AssertEqual(1, A.Count("info"))
	A.Run("add_model", "api", "new:1")
	AssertEqual(0, A.Count("pull"))
	AssertEqual(1, A.Count("warn"))
	A.Valid := false
	A.Run("add_model", "ollama", "bad name")
	AssertEqual(0, A.Count("pull"))
	AssertEqual(1, A.Count("warn"))
	AssertEqual("bad name", Scope.Of("warn")[1].args[3])
	A.Valid := true, A.Failed := true
	A.Run("add_model", "ollama", "new:1")
	AssertEqual(0, A.Count("pull"), "a failed Ollama pulls nothing")
}
Test("browser mutation: adding a model pulls a valid Ollama name only", BrowserMutRun.Bind(_BrowserMutAdd))

_BrowserMutUnknownRow(Scope) {
	A := _BrowserMutActions(Scope)
	for Case_ in [["ollama", "Nope"], ["api", "Listed"], ["ollama", "Served"], ["ollama", ""]] {
		A.Run("select_model", Case_[1], Case_[2])
		AssertEqual(1, A.Count("warn"))
		AssertEqual("select_model", Scope.Of("warn")[1].args[3])
		AssertEqual(0, A.Count("set_model"))
		AssertEqual(0, A.Count("pull"))
	}
	global _LLM_MBW_Rows
	_LLM_MBW_Rows["ollama`n5"] := A.Row("5", "five:1", true, false)
	A.Run("select_model", "ollama", 5)
	AssertEqual(0, A.Count("set_model"), "a non-string name names no row")
	A.Run("select_model", "ollama", "5")
	AssertEqual(1, A.Count("set_model"))
}
Test("browser mutation: an unknown row is refused", BrowserMutRun.Bind(_BrowserMutUnknownRow))

_BrowserMutRowAction(Scope) {
	A := _BrowserMutActions(Scope)
	A.Run("row_action", "ollama", "Listed", "address")
	AssertEqual(1, A.RowCalls.Length)
	AssertEqual("address:Listed", A.RowCalls[1])
	A.Run("row_action", "api", "Served", "set_key")
	AssertEqual("key", A.RowCalls[1])
	A.Failed := true
	A.Run("row_action", "ollama", "Listed", "address")
	AssertEqual(1, A.RowCalls.Length, "a row action does not need Ollama")
	A.Run("row_action", "api", "Served", "address")
	AssertEqual(0, A.RowCalls.Length)
	A.Run("row_action", "api", "Served", 3)
	AssertEqual(0, A.RowCalls.Length)
	AssertEqual(0, A.Count("error"), "an unknown row action is ignored, not attempted")
	AssertEqual(0, A.Selected.Length)
	AssertEqual(0, A.Count("close"))
}
Test("browser mutation: a row action runs only an action of that row", BrowserMutRun.Bind(_BrowserMutRowAction))

_BrowserMutSelect(Scope) {
	global _LLM_Menu, _LLM_MBW_SessionEpoch
	A := _BrowserMutActions(Scope)
	A.Run("select_model", "ollama", "Listed")
	AssertEqual("Listed", Scope.Of("set_model")[1].args[1], "a catalogue row selects by its name")
	AssertEqual(0, A.Count("set_backend"))
	AssertEqual(1, A.Count("close"))
	A.Run("select_model", "ollama", "Own")
	AssertEqual("own:1", Scope.Of("set_model")[1].args[1], "the user's own model selects by its tag")
	A.Run("select_model", "ollama", "Absent")
	AssertEqual(0, A.Count("set_model"))
	AssertEqual(0, A.Count("close"))
	_LLM_Menu := Map("backend", "api")
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(1, A.Count("set_backend"))
	AssertEqual("ollama", Scope.Of("set_backend")[1].args[1])
	AssertEqual(1, A.Count("close"))
	A.SetBackendResult := 0
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(0, A.Count("close"), "a refused backend switch keeps the page")
	A.SetModelResult := 0, A.SetBackendResult := 1
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(0, A.Count("set_backend"), "a refused model switches no backend")
	AssertEqual(0, A.Count("close"))
	_LLM_Menu := Map()
	A.SetModelResult := 1
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(1, A.Count("set_backend"), "an unset backend is not Ollama")
	A.Failed := true
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(0, A.Count("set_model"))
	A.Failed := false, _LLM_Menu := Map("backend", "ollama")
	Scope.Stub(LLM_Menu_SetModel, (*) => (_LLM_MBW_SessionEpoch := 501, 1))
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(0, A.Count("close"))
}
Test("browser mutation: selecting an installed Ollama row applies model then backend", BrowserMutRun.Bind(_BrowserMutSelect))

_BrowserMutDownload(Scope) {
	A := _BrowserMutActions(Scope)
	A.Run("download_model", "ollama", "Absent")
	AssertEqual(1, A.Count("pull"))
	AssertEqual("Absent", Scope.Of("pull")[1].args[1])
	AssertEqual(false, Scope.Of("pull")[1].args[2])
	A.Run("download_model", "ollama", "OwnGone")
	AssertEqual("gone:1", Scope.Of("pull")[1].args[1])
	AssertEqual(true, Scope.Of("pull")[1].args[2])
	A.Run("download_model", "ollama", "Listed")
	AssertEqual(0, A.Count("pull"), "an installed model is not downloaded")
	AssertEqual(0, A.Count("delete"))
	AssertEqual(0, A.Count("close"))
	A.Failed := true
	A.Run("download_model", "ollama", "Absent")
	AssertEqual(0, A.Count("pull"))
}
Test("browser mutation: download pulls only an absent model", BrowserMutRun.Bind(_BrowserMutDownload))

_BrowserMutDelete(Scope) {
	A := _BrowserMutActions(Scope)
	for Action in ["delete_model", "remove_custom_model"] {
		A.Run(Action, "ollama", "Listed")
		AssertEqual(1, A.Count("delete"), Action)
		AssertEqual("Listed", Scope.Of("delete")[1].args[1])
		A.Run(Action, "ollama", "Own")
		AssertEqual("own:1", Scope.Of("delete")[1].args[1])
		A.Run(Action, "ollama", "Absent")
		AssertEqual(0, A.Count("delete"), "nothing installed, nothing to delete")
		AssertEqual(0, A.Count("pull"))
		AssertEqual(0, A.Count("set_model"))
	}
	A.Run("other_action", "ollama", "Listed")
	AssertEqual(0, A.Count("delete"))
	AssertEqual(0, A.Count("set_model"))
	AssertEqual(0, A.Count("pull"))
}
Test("browser mutation: delete asks only for an installed model", BrowserMutRun.Bind(_BrowserMutDelete))

_BrowserMutApiSelect(Scope) {
	global _LLM_MBW_SessionEpoch
	A := _BrowserMutActions(Scope)
	A.Run("select_model", "api", "Served")
	AssertEqual(1, A.Selected.Length)
	AssertEqual(1, A.Count("close"))
	AssertEqual(0, A.Count("set_model"))
	A.Failed := true
	A.Run("select_model", "api", "Served")
	AssertEqual(1, A.Selected.Length, "an API row does not need Ollama")
	A.SelectResult := 0
	A.Run("select_model", "api", "Served")
	AssertEqual(1, A.Selected.Length)
	AssertEqual(0, A.Count("close"))
	A.Run("delete_model", "api", "Served")
	AssertEqual(0, A.Selected.Length)
	A.Run("select_model", "api", "Keyless")
	AssertEqual(0, A.Count("close"))
	AssertEqual(0, A.Count("error"), "a row without a selection is silently ignored")
	A.SelectResult := 1
	_LLM_MBW_Rows_Replace := Map("name", "S", "row_actions", Map(), "select", (*) => (_LLM_MBW_SessionEpoch := 501, 1))
	global _LLM_MBW_Rows
	_LLM_MBW_Rows["api`nS"] := _LLM_MBW_Rows_Replace
	A.Run("select_model", "api", "S")
	AssertEqual(0, A.Count("close"))
}
Test("browser mutation: an API row runs its own selection", BrowserMutRun.Bind(_BrowserMutApiSelect))

_BrowserMutActionError(Scope) {
	A := _BrowserMutActions(Scope)
	Scope.Stub(LLM_Menu_SetModel, _BrowserMutThrow.Bind("boom"))
	A.Run("select_model", "ollama", "Listed")
	AssertEqual(1, A.Count("error"))
	Args := Scope.Of("error")[1].args
	AssertEqual("select_model", Args[3])
	AssertEqual("boom", Args[4])
	AssertEqual(0, A.Count("close"))
}
Test("browser mutation: a failing action is logged with its name", BrowserMutRun.Bind(_BrowserMutActionError))





; =====================================
; =====================================
; ======= 3/ Catalogue Guards =========
; =====================================
; =====================================

_BrowserMutNames(Scope) {
	Scope.Stub(LLM_GetModelIndex, (*) => Map("A", Map("ollama", "a:1")))
	AssertEqual(true, _LLM_MBW_IsCatalogueModelName("A"))
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName("B"))
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName(""))
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName(1))
	Scope.Stub(LLM_GetModelIndex, (*) => Map("", Map(), 1, Map()))
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName(""), "an empty name is never a model")
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName(1), "a number is never a model name")
	Scope.Stub(LLM_GetModelIndex, (*) => ["A"])
	AssertEqual(false, _LLM_MBW_IsCatalogueModelName("A"))
}
Test("browser mutation: only a catalogue name is selectable", BrowserMutRun.Bind(_BrowserMutNames))

_BrowserMutUrls(Scope) {
	Url := "https://ollama.com/library/"
	Scope.Stub(LLM_GetModelIndex, (*) => Map("0", "junk", "1", Map(), "2", Map("ollama", ""),
		"3", Map("ollama", 5), "4", Map("ollama", "a:1")))
	AssertEqual(true, _LLM_MBW_IsCatalogueSourceUrl(Url . "a:1"))
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(Url), "an empty tag builds no link")
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(Url . "5"), "a non-string tag builds no link")
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(Url . "b:1"))
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(""))
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(1))
	Scope.Stub(LLM_GetModelIndex, (*) => [Map("ollama", "a:1")])
	AssertEqual(false, _LLM_MBW_IsCatalogueSourceUrl(Url . "a:1"))
}
Test("browser mutation: only a catalogue library link is launchable", BrowserMutRun.Bind(_BrowserMutUrls))

_BrowserMutApply(Scope) {
	global _LLM_MBW_SessionEpoch
	Answer := [1]
	Scope.Stub(LLM_Menu_SetModel, (Name) => (Scope.Calls.Push({name: "set_model", args: [Name]}), Answer[1]))
	Scope.Spy(_LLM_MBW_OnClose, "close")
	Scope.Spy(LoggerError, "error")
	_LLM_MBW_ApplyModel("A", 499)
	AssertEqual(0, Scope.Calls.Length)
	_LLM_MBW_ApplyModel("A", 500)
	AssertEqual("A", Scope.Of("set_model")[1].args[1])
	AssertEqual(1, Scope.Of("close").Length)
	for Result in [0, 2, "1", 1.0, ""] {
		Answer[1] := Result, Scope.Calls := []
		_LLM_MBW_ApplyModel("A", 500)
		AssertEqual(1, Scope.Of("set_model").Length)
		AssertEqual(0, Scope.Of("close").Length, "only the integer 1 closes the page")
	}
	Scope.Calls := []
	Scope.Stub(LLM_Menu_SetModel, _BrowserMutThrow.Bind("nope"))
	_LLM_MBW_ApplyModel("A", 500)
	AssertEqual(1, Scope.Of("error").Length)
	AssertEqual("nope", Scope.Of("error")[1].args[3])
	AssertEqual(0, Scope.Of("close").Length)
	Scope.Calls := []
	Scope.Stub(LLM_Menu_SetModel, (*) => (_LLM_MBW_SessionEpoch := 501, 1))
	_LLM_MBW_ApplyModel("A", 500)
	AssertEqual(0, Scope.Of("close").Length)
}
Test("browser mutation: a selection closes only the page that asked", BrowserMutRun.Bind(_BrowserMutApply))
