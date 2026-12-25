; tests/unit/ai/ui_mutation/test_api3_page.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Model Selector Rows
; DESCRIPTION:
; The API rows of the model selector page, byte for byte, their order and
; actions, and what choosing a row or typing a model saves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Page Rows =======
; ============================
; ============================

; Runs Body with a small provider catalogue of its own and this menu.
_API3_WithPage(Menu, Body) {
	global _LLM_Menu, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS
	Saved := [_LLM_Menu, LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS]
	try {
		_LLM_Menu := Menu
		LLM_API_PROVIDERS := Map(
			"openai", Map("Label", "OpenAI", "BaseUrl", "https://api.invalid/v1", "DefaultModel", "base", "Format", "openai",
				"ModelExtras", Map("extra-b", Map(), "extra-a", Map())),
			"judge", Map("Label", "Judge", "BaseUrl", "https://judge.invalid/v1", "DefaultModel", "verdict", "Format", "decisions"))
		LLM_LOCAL_API_SERVERS := _API3_HeldEntries([])["servers"]
		Body.Call()
	} finally _LLM_Menu := Saved[1], LLM_API_PROVIDERS := Saved[2], LLM_LOCAL_API_SERVERS := Saved[3]
}

_API3_PageEntry(Id, Model, Provider := "openai", Token := "Key", BaseUrl := "https://api.invalid/v1") {
	return _API3_Entry(Id, Provider, BaseUrl, Token, Model)
}

_API3_Listed(Ids*) {
	return Map("state", "listed", "ids", Ids)
}

_API3_RowJson(Name, Model, Provider, Actions := "", Extra := "") {
	return '{backend:"api",name:"' . Name . '",runtime_name:"' . Model . '",provider:"' . Provider . '"' . Extra
		. ',installed:true,actions:[' . Actions . ']}'
}

_API3_ActionJson(Id, TextKey) {
	return '{id:"' . Id . '",text:' . JsonStringLiteral(t(TextKey)) . '}'
}

_API3_ActiveActions() {
	return _API3_ActionJson("test", "menu.llm.api_test_entry") . "," . _API3_ActionJson("edit", "menu.llm.api_edit_entry")
		. "," . _API3_ActionJson("remove", "menu.llm.api_remove_entry")
}

_API3_TypedJson(Name, Model, Provider, Reason) {
	return _API3_RowJson(Name, Model, Provider, _API3_ActionJson("other_model", "model_browser.api_other_model"),
		',available:false,typed:true,hint_key:"model_browser.hint_api_listing_' . Reason . '"')
}

; The rows of one page, checked against the expected JSON in order.
_API3_AssertRows(Expected, Listings, Why) {
	Rows := Map(), Models := []
	_LLM_Menu_ApiEntryPageRows(Rows, Models, Listings)
	AssertEqual(Expected.Length, Models.Length, Why . ": number of rows")
	AssertEqual(Expected.Length, Rows.Count, Why . ": every row is registered")
	for Index, Json in Expected
		AssertEqual(Json, Models[Index], Why . ": row " . Index)
	return Rows
}

_API3_NoRows() {
	for Menu in [Map(), Map("api_entries", "text"), Map("api_entries", [])]
		_API3_WithPage(Menu, () => _API3_AssertRows([], 0, "no entry"))
}
Test("api3 page: no entry gives no row", _API3_NoRows)

_API3_ListedRows() {
	Menu := Map("api_entry_id", "one", "api_entries", [_API3_PageEntry("one", "mid"), _API3_PageEntry("two", "last")])
	_API3_WithPage(Menu, _API3_ListedRowsBody)
}
_API3_ListedRowsBody() {
	Rows := _API3_AssertRows([_API3_RowJson("openai/mid", "mid", "openai", _API3_ActiveActions()),
		_API3_RowJson("openai/last", "last", "openai"),
		_API3_RowJson("openai/first", "first", "openai"),
		_API3_RowJson("openai/MID", "MID", "openai")],
		Map("one", _API3_Listed("first", "mid", "MID"), "two", _API3_Listed("last", "first")),
		"each entry's own model goes first, then the other models once")
	Active := Rows["api`nopenai/mid"], Other := Rows["api`nopenai/first"]
	AssertEqual("api", Active["backend"])
	AssertEqual("openai/mid", Active["name"])
	AssertEqual(true, Active["installed"])
	AssertEqual(3, Active["row_actions"].Count, "the active entry's model can be tested, edited and removed")
	for Id in ["test", "edit", "remove"]
		AssertTrue(HasMethod(Active["row_actions"][Id], "Call"), Id)
	AssertTrue(HasMethod(Active["select"], "Call") && HasMethod(Other["select"], "Call"))
	AssertEqual(0, Other["row_actions"].Count)
	AssertEqual(0, Rows["api`nopenai/last"]["row_actions"].Count, "another entry's own model has no action")
	AssertEqual(Rows["api`nopenai/last"]["json"], _API3_RowJson("openai/last", "last", "openai"))
}
Test("api3 page: listed models, the entries' own first", _API3_ListedRows)

_API3_KnownRows() {
	_API3_WithPage(Map("api_entry_id", "", "api_entries", [_API3_PageEntry("one", "mine")]), _API3_KnownRowsBody)
}
_API3_KnownRowsBody() {
	Known := [_API3_RowJson("openai/mine", "mine", "openai"), _API3_RowJson("openai/base", "base", "openai"),
		_API3_RowJson("openai/extra-a", "extra-a", "openai"), _API3_RowJson("openai/extra-b", "extra-b", "openai")]
	for Row in [[0, "unavailable"], [Map(), "unavailable"], [Map("other", _API3_Listed("x")), "unavailable"],
			[Map("one", Map("state", "pending")), "pending"], [Map("one", Map("state", "failed", "reason", "refused")), "refused"]] {
		Expected := Known.Clone()
		Expected.Push(_API3_TypedJson("openai", "mine", "openai", Row[2]))
		Rows := _API3_AssertRows(Expected, Row[1], "without a list: " . Row[2])
		Typed := Rows["api`nopenai"]
		AssertFalse(Typed.Has("select"), "the typed row chooses nothing by itself")
		AssertEqual(1, Typed["row_actions"].Count)
		AssertTrue(HasMethod(Typed["row_actions"]["other_model"], "Call"))
	}
	Rows := Map(), Models := []
	_LLM_Menu_ApiEntryPageRows(Rows, Models)
	AssertEqual(5, Models.Length, "listings are optional")
}
Test("api3 page: without a list, the known models and a row to type one", _API3_KnownRows)

_API3_KeyRows() {
	Entries := [_API3_PageEntry("empty", "m1", "openai", ""), _API3_PageEntry("sealed", "m2", "openai", "dpapi:AA=="),
		_API3_PageEntry("local", "m3", "openai", "", "http://127.0.0.1:9000/v1"), _API3_PageEntry("unlisted", "m4", "gone"),
		_API3_PageEntry("optional", "m5", "lmstudio", "", "http://127.0.0.1:1234/v1")]
	Entries.Push(Map("Id", "partial", "Token", "Key", "Model", "m6"), Map("Id", "bare", "Provider", "openai", "Model", "m7"))
	_API3_WithPage(Map("api_entry_id", "empty", "api_entries", Entries), _API3_KeyRowsBody)
}
_API3_KeyRowsBody() {
	Missing := (Name, Model, Provider) => _API3_RowJson(Name, Model, Provider, _API3_ActionJson("set_key", "menu.llm.api_edit_entry"),
		',available:false,hint_key:"model_browser.hint_api_no_key"')
	Listings := Map()
	for Entry in _LLM_Menu["api_entries"]
		Listings[Entry["Id"]] := _API3_Listed(Entry["Model"])
	Rows := _API3_AssertRows([Missing("openai/m1", "m1", "openai"), Missing("openai/m2", "m2", "openai"),
		_API3_RowJson("openai/m3", "m3", "openai"), _API3_RowJson("gone/m4", "m4", "gone"),
		_API3_RowJson("lmstudio/m5", "m5", "lmstudio"), Missing("/m6", "m6", ""), Missing("openai/m7", "m7", "openai")],
		Listings, "an entry without a usable key keeps one greyed row")
	Row := Rows["api`nopenai/m1"]
	AssertFalse(Row.Has("select"), "an entry without key cannot be chosen")
	AssertEqual(1, Row["row_actions"].Count, "not even the active entry is tested without key")
	AssertTrue(HasMethod(Row["row_actions"]["set_key"], "Call"))
}
Test("api3 page: an entry without a usable key only offers to set it", _API3_KeyRows)

_API3_DecisionRows() {
	_API3_WithPage(Map("api_entry_id", "one", "api_entries", [_API3_PageEntry("one", "", "judge"), _API3_PageEntry("two", "m", "gone")]),
		_API3_DecisionRowsBody)
}
_API3_DecisionRowsBody() {
	Rows := _API3_AssertRows([_API3_RowJson("judge/verdict", "verdict", "judge", _API3_ActiveActions()), _API3_RowJson("gone/m", "m", "gone"),
		_API3_TypedJson("gone", "m", "gone", "unavailable")], 0, "a decisions provider has one model; an unlisted provider has no known one")
	AssertFalse(Rows.Has("api`njudge"), "a decisions provider takes no typed model")
	AssertTrue(HasMethod(Rows["api`njudge/verdict"]["select"], "Call"), "its one model can be chosen")
}
Test("api3 page: a decisions provider shows its one model", _API3_DecisionRows)

; Two entries of one provider: the host tells them apart, in every row.
_API3_TwinRows() {
	_API3_WithPage(Map("api_entry_id", "two", "api_entries", [_API3_PageEntry("one", "m", "gone", "Key", "https://a.invalid/v1"),
		_API3_PageEntry("two", "m", "gone", "Key", "https://b.invalid/v1")]), _API3_TwinRowsBody)
}
_API3_TwinRowsBody() {
	Rows := _API3_AssertRows([_API3_RowJson("gone/m (a.invalid)", "m", "gone"),
		_API3_RowJson("gone/m (b.invalid)", "m", "gone", _API3_ActiveActions()),
		_API3_RowJson("gone/x (a.invalid)", "x", "gone"),
		_API3_TypedJson("gone (b.invalid)", "m", "gone", "unavailable")],
		Map("one", _API3_Listed("m", "x")), "each row keeps its entry's host")
	AssertEqual(0, Rows["api`ngone/m (a.invalid)"]["row_actions"].Count, "the twin entry has no action")
	AssertEqual(3, Rows["api`ngone/m (b.invalid)"]["row_actions"].Count, "the active one has its three")
}
Test("api3 page: rows of two entries of one provider keep their host", _API3_TwinRows)

_API3_RegisterRow() {
	Rows := Map(), Models := [], Choose := (*) => 1, Actions := Map("a", 1)
	_LLM_Menu_ApiPageRow(Rows, Models, 'n"1', "m", "p", Actions, "ACTIONS", Choose, ",extra:1")
	Row := Rows['api`nn"1']
	AssertEqual(6, Row.Count)
	AssertEqual("api", Row["backend"])
	AssertEqual('n"1', Row["name"])
	AssertEqual(true, Row["installed"])
	AssertTrue(Row["row_actions"] == Actions)
	AssertTrue(Row["select"] == Choose)
	AssertEqual('{backend:"api",name:"n\"1",runtime_name:"m",provider:"p",extra:1,installed:true,actions:[ACTIONS]}', Row["json"])
	AssertEqual(1, Models.Length)
	AssertEqual(Row["json"], Models[1])
	AssertEqual(false, _LLM_Menu_ApiPageRow(Rows, Models, 'n"1', "other", "p", Map(), "", 0, ""), "a name is taken once")
	AssertTrue(Rows['api`nn"1'] == Row, "the first row keeps its name")
	AssertEqual(1, Models.Length, "a refused row is not sent to the page")
}
Test("api3 page: a row is registered once under its name", _API3_RegisterRow)





; ==============================
; ==============================
; ======= 2/ Row Actions =======
; ==============================
; ==============================

_API3_ActiveGuard() {
	global _LLM_Menu
	Saved := _LLM_Menu, Calls := []
	Action := (Args*) => (Calls.Push(Args.Length), "done")
	try {
		_LLM_Menu := Map("api_entry_id", "one")
		AssertEqual("done", _LLM_Menu_ApiActiveEntryAction("one", Action, "ignored"), "the action's answer comes back")
		AssertEqual(1, Calls.Length)
		AssertEqual(0, Calls[1], "the menu's own arguments stop here")
		AssertEqual(false, _LLM_Menu_ApiActiveEntryAction("two", Action), "the page is older than the active entry")
		_LLM_Menu := Map()
		AssertEqual(false, _LLM_Menu_ApiActiveEntryAction("one", Action), "no entry is active")
		AssertEqual("done", _LLM_Menu_ApiActiveEntryAction("", Action))
		AssertEqual(2, Calls.Length, "a refused action does not run")
	} finally _LLM_Menu := Saved
}
Test("api3 page: an action of the active entry stops with it", _API3_ActiveGuard)

; Runs Body with the stubbed dialogs answered by the test.
_API3_WithDialogs(Input, Box, Body) {
	try {
		TestInputBoxResponder(Input)
		TestMsgBoxResponder(Box)
		Body.Call()
	} finally {
		TestInputBoxResponder("")
		TestMsgBoxResponder("")
	}
}

_API3_RowsOfWorld() {
	global _LLM_Menu
	Rows := Map(), Models := [], Listings := Map()
	for Entry in _LLM_Menu["api_entries"]
		Listings[Entry["Id"]] := _API3_Listed(Entry["Model"], "listed-model")
	_LLM_Menu_ApiEntryPageRows(Rows, Models, Listings)
	return Rows
}

; The row of the active entry of the private-file fixture.
_API3_ActiveRow() {
	for Name, Row in _API3_RowsOfWorld()
		if Row["row_actions"].Count > 1
			return Row
	throw Error("The active entry has no row.")
}

; Edit asks the entry's own provider and address; remove asks first; test
; answers without a request, because the shared request is emptied.
_API3_ActiveRowActions(World) {
	global _LLM_Menu, LLM_REMOTE_TEST_REQUEST
	Asked := [], Boxes := []
	Edit := (Prompt, Title, Options, Default) => (Asked.Push(Default), { Result: Asked.Length < 2 ? "OK" : "Cancel", Value: Default })
	Box := (Text, Title, Options) => (Boxes.Push(Text), "No")
	SavedRequest := LLM_REMOTE_TEST_REQUEST
	_API3_WithDialogs(Edit, Box, _API3_ActiveRowActionsBody.Bind(Asked, Boxes))
	LLM_REMOTE_TEST_REQUEST := SavedRequest
	World.AssertUnchanged()
}
_API3_ActiveRowActionsBody(Asked, Boxes) {
	global LLM_REMOTE_TEST_REQUEST
	Row := _API3_ActiveRow()
	AssertEqual(false, Row["row_actions"]["edit"].Call())
	AssertEqual(2, Asked.Length, "edit asks the provider, then the address")
	AssertEqual("lmstudio", Asked[1])
	AssertEqual("http://127.0.0.1:1235/v1", Asked[2], "edit opens the active entry")
	AssertEqual(0, Boxes.Length)
	AssertEqual(false, Row["row_actions"]["remove"].Call())
	AssertEqual(1, Boxes.Length)
	AssertEqual(t("menu.llm.api_remove_confirm_body"), Boxes[1], "remove asks first")
	Saved := LLM_REMOTE_TEST_REQUEST
	try {
		LLM_REMOTE_TEST_REQUEST := Map()
		AssertEqual(false, Row["row_actions"]["test"].Call())
	} finally LLM_REMOTE_TEST_REQUEST := Saved
	AssertEqual(2, Boxes.Length)
	AssertEqual(t("menu.llm.api_providers_unavailable"), Boxes[2], "test reaches the active entry's test")
}
Test("api3 page: the active row edits, removes and tests its own entry",
	(*) => _LSP_WithWorld(_API3_ActiveRowActions))

_API3_SetKeyAction(World) {
	global _LLM_Menu
	_LLM_Menu["api_entries"][1]["Provider"] := "openai"
	_LLM_Menu["api_entries"][1]["BaseUrl"] := "https://keyless.invalid/v1"
	_LLM_Menu["api_entries"][1]["Token"] := ""
	World.ApiImage := _LLM_Menu_SerializeApiEntries(_LLM_Menu)
	AssertTrue(FSWriteDurable(World.ApiPath, World.ApiImage))
	Asked := []
	Input := (Prompt, Title, Options, Default) => (Asked.Push(Default), { Result: Asked.Length < 2 ? "OK" : "Cancel", Value: Default })
	_API3_WithDialogs(Input, "", () => AssertEqual(false, _API3_RowsOfWorld()["api`nopenai/independent-first"]["row_actions"]["set_key"].Call()))
	AssertEqual(2, Asked.Length)
	AssertEqual("openai", Asked[1])
	AssertEqual("https://keyless.invalid/v1", Asked[2], "the greyed row opens its own entry, not the active one")
}
Test("api3 page: setting a key opens the entry of its row", (*) => _LSP_WithWorld(_API3_SetKeyAction))





; ===================================
; ===================================
; ======= 3/ Choosing A Model =======
; ===================================
; ===================================

_API3_ModelCandidate() {
	Build := () => Map("api_entries", [_API3_Entry("one"), _API3_Entry("two")], "api_entry_id", "one")
	Candidate := Build(), Old := Candidate["api_entries"][2]
	AssertEqual(true, _LLM_Menu_SetApiEntryModelCandidate(Candidate, "two", "next"))
	AssertEqual("two", Candidate["api_entry_id"])
	AssertEqual("next", Candidate["api_entries"][2]["Model"])
	AssertEqual("Key", Candidate["api_entries"][2]["Token"], "the other fields stay")
	AssertEqual("model-a", Old["Model"], "the entry is replaced, not edited")
	AssertEqual("model-a", Candidate["api_entries"][1]["Model"], "the other entry keeps its model")
	Candidate := Build()
	AssertEqual(false, _LLM_Menu_SetApiEntryModelCandidate(Candidate, "gone", "next"), "an entry that is gone takes no model")
	AssertEqual("one", Candidate["api_entry_id"])
	Candidate := Build()
	AssertEqual(false, _LLM_Menu_SetApiEntryModelCandidate(Candidate, "two", "bad`nmodel"), "an unsafe model is refused")
	AssertEqual("model-a", Candidate["api_entries"][2]["Model"])
	Candidate := Map("api_entries", [{ Id: "one", Model: "m" }], "api_entry_id", "")
	AssertEqual(false, _LLM_Menu_SetApiEntryModelCandidate(Candidate, "one", "next"), "an entry that is no Map is refused")
}
Test("api3 page: the candidate replaces the model of one entry", _API3_ModelCandidate)

_API3_PromptAnswers() {
	Seen := []
	Input := (Answer, Args*) => (Seen.Push(Args), Answer)
	AssertEqual(false, _LLM_Menu_PromptApiPageModel("one", "mine", Input.Bind("closed")), "no dialog answer is a refusal")
	AssertEqual(4, Seen[1].Length)
	AssertEqual(t("menu.llm.api_prompt_model"), Seen[1][1])
	AssertEqual(t("menu.llm.api_window_title"), Seen[1][2])
	AssertEqual("w420 h130", Seen[1][3])
	AssertEqual("mine", Seen[1][4], "the prompt starts from the entry's model")
	Log := _API3_Logged(() => AssertEqual(false, _LLM_Menu_PromptApiPageModel("one", "mine", Input.Bind({ Result: "Cancel", Value: "bad id" }))))
	AssertEqual("", Log, "a cancelled prompt saves nothing, so nothing is judged")
	Log := _API3_Logged(() => AssertEqual(false, _LLM_Menu_PromptApiPageModel("one", "mine", Input.Bind({ Result: "OK", Value: "bad id" }))))
	AssertContains(Log, "Refused an API model id", "a wrong id is refused by name")
}
Test("api3 page: the typed-model prompt saves only a confirmed answer", _API3_PromptAnswers)

; Saves through the production collector and apply step, on the private files.
_API3_SavedModel(World) {
	global _LLM_Menu, _LLM_Engine
	SavedEngine := _LLM_Engine
	Saved := Map()
	try {
		_API3_WithDialogs((Args*) => { Result: "OK", Value: "  typed-model " }, "",
			() => Saved["answer"] := _LLM_Menu_PromptApiPageModel("native-first", "independent-first"))
		TestTimerTurn()
		AssertTrue(Saved["answer"], "the typed model is saved")
		AssertEqual("typed-model", _LLM_Menu["api_entries"][1]["Model"], "without the spaces around it")
		AssertEqual("independent-active", _LLM_Menu["api_entries"][2]["Model"])
		AssertEqual("native-first", _LLM_Menu["api_entry_id"], "its entry becomes the active one")
		AssertEqual("api", _LLM_Menu["backend"], "and the API backend is chosen")
		Stored := _LLM_Menu_ParseAndValidateApiEntries(FSReadUtf8Exact(World.ApiPath))
		AssertEqual("typed-model", Stored["entries"][1]["Model"])
		Document := TOML_ParseDocument(FSReadUtf8Exact(World.ConfigPath))
		AssertEqual("native-first", Document["llm"]["api_entry_id"])
		AssertEqual("api", Document["llm"]["models"]["selected"])
	} finally _LLM_Engine := SavedEngine
}
Test("api3 page: a typed model is saved with its entry and the API backend",
	(*) => _LSP_WithWorld(_API3_SavedModel))

_API3_ChosenRows(World) {
	global _LLM_Menu, _LLM_Engine
	SavedEngine := _LLM_Engine
	try {
		Rows := _API3_RowsOfWorld()
		Own := "", Listed := ""
		for Name, Row in Rows {
			if InStr(Name, "independent-first")
				Own := Row
			if InStr(Name, "listed-model") && Listed == ""
				Listed := Row
		}
		AssertTrue(Own is Map && Listed is Map)
		AssertTrue(Own["select"].Call("ItemName", 1, "menu"), "choosing an entry's own model selects the entry")
		TestTimerTurn()
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
		AssertEqual("api", _LLM_Menu["backend"], "the API backend follows")
		AssertEqual("independent-first", _LLM_Menu["api_entries"][1]["Model"])
		AssertTrue(Listed["select"].Call("ItemName", 1, "menu"), "choosing a listed model gives it to the entry")
		TestTimerTurn()
		AssertEqual("listed-model", _LLM_Menu["api_entries"][1]["Model"])
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
		AssertEqual("api", _LLM_Menu["backend"])
	} finally _LLM_Engine := SavedEngine
}
Test("api3 page: choosing a row selects its entry, or gives it the model",
	(*) => _LSP_WithWorld(_API3_ChosenRows))

; A refused save never changes the backend.
_API3_RefusedChoices(World) {
	global _LLM_Menu
	Token := _ConfigWriteLeaseTryAcquire(World.ConfigPath)
	Outcome := []
	try {
		Log := _API3_Logged(() => Outcome.Push(_LLM_Menu_SetApiEntryModel("native-first", "next")))
		AssertContains(Log, "the LLM API-entry model", "the log names what could not be saved")
		AssertContains(Log, "the originating private configuration is unavailable")
		Outcome.Push(_LLM_Menu_ApiPageSelect(_LLM_Menu["api_entries"][1]))
	} finally _ConfigWriteLeaseRelease(Token)
	Outcome.Push(_LLM_Menu_ApiPageSelect(Map()))
	Outcome.Push(_LLM_Menu_SetApiEntryModel("gone", "next"))
	Outcome.Push(_LLM_Menu_SetApiEntryModel("native-first", "bad id"))
	AssertEqual(5, Outcome.Length)
	for Index, Answer in Outcome
		AssertEqual(false, Answer, "refused choice " . Index)
	AssertEqual("ollama", _LLM_Menu["backend"])
	AssertEqual("native-active", _LLM_Menu["api_entry_id"])
	World.AssertUnchanged()
}
Test("api3 page: a refused choice keeps the entry, the model and the backend",
	(*) => _LSP_WithWorld(_API3_RefusedChoices))
