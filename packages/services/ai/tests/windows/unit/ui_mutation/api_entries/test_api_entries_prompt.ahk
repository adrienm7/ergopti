; tests/unit/ai/ui_mutation/test_api_entries_prompt.ahk

; ==============================================================================
; MODULE: API Entry Mutation Tests: the add and edit dialog, the removal
; DESCRIPTION:
; Runs the real dialogs over the native private-source fixture: every question
; word for word, each refusal with its log line and its notice, the commit
; through each injected seam, and what follows a save. No answer reaches the
; network: the readiness and test calls are recorded ports.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include api_entries_support.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

/** The production form fixture, with its notices whole and its calls counted. */
class _APIENT_Form extends _WAA_Form {
	__New(Provider := "openai") {
		this.Told := [], this.Calls := Map(), this.InputCritical := []
		this.OnAsk := 0, this.OnReady := 0, this.ReadyArgs := []
		super.__New(Provider)
		for Key in ["acquire", "settle", "collect", "build_config", "serialize", "apply", "pause"] {
			this.Calls[Key] := 0
			this.Port["source_options"][Key] := ObjBindMethod(this, "Seam", Key, this.Port["source_options"][Key])
		}
	}
	Seam(Key, Target, Args*) {
		this.Calls[Key] += 1
		return Target.Call(Args*)
	}
	Input(Args*) {
		this.InputCritical.Push(A_IsCritical)
		return super.Input(Args*)
	}
	Notify(Body, Options) {
		this.Told.Push([Body, Options])
		return super.Notify(Body, Options)
	}
	Ask() {
		this.Offers += 1
		return HasMethod(this.OnAsk, "Call") ? this.OnAsk.Call() : this.OfferAnswer
	}
	TestEntry(Args*) {
		this.Tests.Push(Args)
		return true
	}
	ReadyPing(Entry, Callback, Owner) {
		this.ReadyArgs.Push([Entry, Callback, Owner])
		if HasMethod(this.OnReady, "Call")
			return this.OnReady.Call(Entry, Callback, Owner)
		return LLM_AuxFinish(Owner)
	}
	Open(EditId := "") => _LLM_Menu_PromptApiEntry(EditId, this.Port)
}

; Runs Body with a form, then puts everything back, even a pause.
_APIENT_WithForm(Provider, Body) {
	Form := _APIENT_Form(Provider)
	WasSuspended := A_IsSuspended
	try Body.Call(Form)
	finally {
		Suspend(WasSuspended)
		Form.Restore()
		Form.Port := 0
	}
}

; Adds a provider whose address has two account values.
_APIENT_AccountForm(Form) {
	global LLM_API_PROVIDERS
	Providers := LLM_Menu_DeepClone(LLM_API_PROVIDERS)
	Providers["account"] := Map("Label", "Account", "BaseUrl", "https://{project}.{location}.fixture.invalid/v1",
		"DefaultModel", "", "Format", "openai", "ModelExtras", Map(), "ThinkingDialect", Map())
	LLM_API_PROVIDERS := Providers
	Form.Answers := ["account", " proj ", " loc ", "key", " m "]
}

; Requires one refusal: its log line, its notice, and nothing saved.
_APIENT_AssertRefused(Form, Why, Context, Detail, EditId := "") {
	Lines := _APIENT_Lines(() => AssertEqual(false, Form.Open(EditId), Why))
	_APIENT_AssertLine(Lines, "ERROR", "Could not persist " . Context . ": " . Detail . ".")
	AssertEqual(1, Form.Told.Length, Why)
	AssertEqual(t("paths_editor.save_failed_title"), Form.Told[1][2]["title"], Why)
}

_APIENT_AssertInput(Asked, Prompt, Options, Default) {
	AssertEqual(Prompt, Asked["prompt"])
	AssertEqual(t("menu.llm.api_window_title"), Asked["title"])
	AssertEqual(Options, Asked["options"])
	AssertEqual(Default, Asked["default"])
}

; No validation owner may outlive its form.
_APIENT_AssertNoValidationOwner() {
	global _LLM_AuxOwners
	for Kind in _LLM_AuxOwners
		AssertFalse(InStr(Kind, "api_validation:") > 0, Kind . " is still owned")
}





; ============================
; ============================
; ======= 2/ Questions =======
; ============================
; ============================

_APIENT_PromptContract() {
	for Port in ["0", 1, "text", 0.0, []]
		_APIENT_AssertThrows("TypeError", "API entry prompts require an optional native port Map.",
			_LLM_Menu_PromptApiEntry.Bind("", Port))
	_APIENT_AssertThrows("TypeError", "The API entry input port is not callable.",
		_LLM_Menu_PromptApiEntry.Bind("", Map("input", "text")))
	_APIENT_AssertThrows("TypeError", "API entry source options must be a native Map.",
		_LLM_Menu_PromptApiEntry.Bind("", Map("source_options", "text")))
	for Port in ["0", 1, "text", 0.0, []]
		_APIENT_AssertThrows("TypeError", "API entry removal requires an optional native port Map.",
			_LLM_Menu_RemoveActiveApiEntry.Bind(Port))
	_APIENT_AssertThrows("TypeError", "The API entry confirmation port is not callable.",
		_LLM_Menu_RemoveActiveApiEntry.Bind(Map("confirm", "text")))
	_APIENT_AssertThrows("TypeError", "API entry source options must be a native Map.",
		_LLM_Menu_RemoveActiveApiEntry.Bind(Map("source_options", "text")))
}
Test("api_entries mutation: the dialogs refuse a malformed port", _APIENT_PromptContract)

_APIENT_AddAsks() {
	_APIENT_WithForm("openai", _Local)
	_APIENT_WithForm("openai", _Remote)
	_Local(Form) {
		global _LLM_Menu, LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER
		Provider := LLM_API_PROVIDERS["openai"]
		Form.Answers := [" openai ", "  http://127.0.0.1:8000/v1  ", " key ", "  my-model  "]
		Previous := Critical(17)
		try {
			AssertEqual(true, Form.Open())
			AssertEqual(17, A_IsCritical, "the caller's Critical is put back")
		} finally Critical(Previous)
		AssertEqual(4, Form.Inputs.Length)
		for Seen in Form.InputCritical
			AssertEqual(0, Seen, "a question never blocks the keyboard")
		_APIENT_AssertInput(Form.Inputs[1], Format(t("menu.llm.api_prompt_provider"),
			_LLM_Menu_BuildApiProviderChoices(LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER)), "w520 h150", "openai")
		_APIENT_AssertInput(Form.Inputs[2], t("menu.llm.api_prompt_url"), "w520 h130", Provider["BaseUrl"])
		_APIENT_AssertInput(Form.Inputs[3], Format(t("dialog.local_servers.key_prompt"), Provider["Label"]),
			"w520 h130 Password", "")
		_APIENT_AssertInput(Form.Inputs[4], t("menu.llm.api_prompt_model"), "w420 h130", Provider["DefaultModel"])

		Saved := _LLM_Menu["api_entries"][3]
		AssertEqual(6, Saved.Count)
		AssertTrue(RegExMatch(Saved["Id"], "^api_\d+_\d+$") > 0, Saved["Id"])
		for Field, Value in Map("Name", "openai/my-model", "Provider", "openai", "BaseUrl", "http://127.0.0.1:8000/v1",
				"Token", " key ", "Model", "my-model")
			AssertEqual(Value, Saved[Field], Field)
		for Key, Count in Form.Calls
			AssertTrue(Count > 0, "the " . Key . " seam is the injected one")
		AssertEqual(0, Form.Told.Length)
		_APIENT_AssertNoValidationOwner()
	}
	_Remote(Form) {
		Form.Answers[2] := "https://remote.invalid/v1"
		AssertEqual(true, Form.Open())
		_APIENT_AssertInput(Form.Inputs[3], t("menu.llm.api_prompt_token"), "w520 h130 Password", "")
	}
}
Test("api_entries mutation: adding an entry asks four questions", _APIENT_AddAsks)

_APIENT_EditAsks() {
	_APIENT_WithForm("openai", _Edit)
	_APIENT_WithForm("openai", _Refused)
	_APIENT_WithForm("openai", _Unknown)
	_Edit(Form) {
		global _LLM_Menu
		Form.Answers := ["lmstudio", " http://127.0.0.1:1299/v1 ", "new-key", " new-model "]
		AssertEqual(true, Form.Open("native-first"))
		AssertEqual(4, Form.Inputs.Length)
		AssertEqual("lmstudio", Form.Inputs[1]["default"])
		_APIENT_AssertInput(Form.Inputs[2], t("menu.llm.api_prompt_url"), "w520 h130", "http://127.0.0.1:1234/v1")
		AssertEqual("private-first-sentinel", Form.Inputs[3]["default"])
		AssertEqual("independent-first", Form.Inputs[4]["default"])
		AssertEqual("native-first,native-active", _APIENT_Ids(_LLM_Menu["api_entries"]))
		Saved := _LLM_Menu["api_entries"][1]
		for Field, Value in Map("Name", "lmstudio/new-model", "Provider", "lmstudio", "BaseUrl", "http://127.0.0.1:1299/v1",
				"Token", "new-key", "Model", "new-model")
			AssertEqual(Value, Saved[Field], Field)
		AssertEqual("independent-active", _LLM_Menu["api_entries"][2]["Model"])
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
		AssertEqual(0, Form.Offers, "an edit offers no test")
		AssertEqual(1, Form.ReadyArgs.Length, "an edit is validated like a creation")
	}
	_Refused(Form) {
		Form.Answers := ["lmstudio", "http://127.0.0.1:1299/v1", "new-key", "new-model"]
		Form.Port["source_options"]["serialize"] := (*) => false
		_APIENT_AssertRefused(Form, "edit", "the LLM API-entry edit", "api_entries.json serialization was refused", "native-first")
		Form.AssertNoSave()
	}
	_Unknown(Form) {
		_APIENT_AssertRefused(Form, "unknown", "the LLM API-entry creation", "candidate construction was refused", "gone")
		Form.AssertNoSave()
	}
}
Test("api_entries mutation: editing an entry starts from its fields", _APIENT_EditAsks)

; An edited per-account entry keeps its filled address: no account question.
_APIENT_EditKeepsAddress() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global _LLM_Menu
		_APIENT_AccountForm(Form)
		Form.Answers := ["account", "https://p.l.fixture.invalid/v1", "key", "m"]
		AssertEqual(true, Form.Open("native-first"))
		AssertEqual(t("menu.llm.api_prompt_url"), Form.Inputs[2]["prompt"])
		AssertEqual("https://p.l.fixture.invalid/v1", _LLM_Menu["api_entries"][1]["BaseUrl"])
	}
}
Test("api_entries mutation: editing asks the address itself", _APIENT_EditKeepsAddress)

_APIENT_EditDashScope() {
	_APIENT_WithForm("dashscope", _Body)
	_Body(Form) {
		Form.Answers := ["dashscope", "https://typed.invalid/v1", "key", "m"]
		AssertEqual(true, Form.Open("native-first"))
		AssertEqual(t("menu.llm.api_prompt_url"), Form.Inputs[2]["prompt"], "the optional field is for a new entry")
	}
}
Test("api_entries mutation: editing skips the optional address field", _APIENT_EditDashScope)

_APIENT_AccountAddress() {
	_APIENT_WithForm("openai", _Filled)
	_APIENT_WithForm("azure", _One)
	_One(Form) {
		global _LLM_Menu
		Form.Answers := ["azure", "contoso", "key", "m"]
		AssertEqual(true, Form.Open())
		_APIENT_AssertInput(Form.Inputs[2], t("menu.llm.api_prompt_field.resource"), "w520 h130", "")
		AssertEqual("https://contoso.openai.azure.com/openai/v1", _LLM_Menu["api_entries"][3]["BaseUrl"])
	}
	_Filled(Form) {
		global _LLM_Menu
		_APIENT_AccountForm(Form)
		Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open()))
		AssertEqual(5, Form.Inputs.Length)
		_APIENT_AssertInput(Form.Inputs[2], t("menu.llm.api_prompt_field.project"), "w520 h130", "")
		_APIENT_AssertInput(Form.Inputs[3], t("menu.llm.api_prompt_field.location"), "w520 h130", "")
		AssertEqual("https://proj.loc.fixture.invalid/v1", _LLM_Menu["api_entries"][3]["BaseUrl"])
		_APIENT_AssertLine(Lines, "INFO", "[LLM.menu] API entry address filled for provider 'account' (2 account field(s)).")
	}
}
Test("api_entries mutation: a per-account address is asked value by value", _APIENT_AccountAddress)

_APIENT_OptionalAddress() {
	_APIENT_WithForm("dashscope", _Body.Bind(" ws.maas.aliyuncs.com ", "https://ws.maas.aliyuncs.com/compatible-mode/v1", "the optional field's"))
	_APIENT_WithForm("dashscope", _Body.Bind("  ", "", "the catalogue's"))
	_Body(Field, Url, Source, Form) {
		global _LLM_Menu, LLM_API_PROVIDERS
		Form.Answers := ["dashscope", Field, "key", "m"]
		Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open()))
		_APIENT_AssertInput(Form.Inputs[2], t("menu.llm.api_prompt_field.workspace_domain"), "w520 h130", "")
		AssertEqual(Url == "" ? LLM_API_PROVIDERS["dashscope"]["BaseUrl"] : Url, _LLM_Menu["api_entries"][3]["BaseUrl"])
		_APIENT_AssertLine(Lines, "INFO", "[LLM.menu] API entry address for provider 'dashscope': " . Source . ".")
	}
}
Test("api_entries mutation: the optional address field", _APIENT_OptionalAddress)

; Only a provider with an access-token exchange takes a key of several lines.
_APIENT_KeyLines() {
	_APIENT_WithForm("openai", _Plain)
	_APIENT_WithForm("openai", _Exchanged)
	_Plain(Form) {
		Form.Answers[3] := '{`n"a": 1}'
		_APIENT_AssertRefused(Form, "plain", "the LLM API-entry creation", "candidate construction was refused")
		Form.AssertNoSave()
	}
	_Exchanged(Form) {
		global _LLM_Menu, LLM_API_PROVIDERS
		_APIENT_AccountForm(Form)
		LLM_API_PROVIDERS["account"]["Auth"] := LLM_API_PROVIDERS["vertex"]["Auth"]
		Form.Answers[4] := '{`n"a": 1}'
		AssertEqual(true, Form.Open())
		AssertEqual('{"a": 1}', _LLM_Menu["api_entries"][3]["Token"])
	}
}
Test("api_entries mutation: a pasted key file fits on one line", _APIENT_KeyLines)





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_APIENT_PrepareForm(Kind, Form) {
	if Kind == "account"
		_APIENT_AccountForm(Form)
	else if Kind == "dashscope"
		Form.Answers := ["dashscope", "", "key", "m"]
}

_APIENT_StaleDialog(Kind, Step) {
	_APIENT_WithForm(Kind == "account" ? "openai" : Kind, _Body)
	_Body(Form) {
		_APIENT_PrepareForm(Kind, Form)
		Form.ChangeAt := Step, Form.Change := "menu"
		_APIENT_AssertRefused(Form, Kind . " " . Step, "the LLM API-entry form",
			"the originating private configuration changed during a prompt")
		AssertEqual(Step, Form.Inputs.Length, "no question follows a stale one")
		Form.AssertNoSave()
	}
}
_APIENT_CancelledDialog(Kind, Step) {
	_APIENT_WithForm(Kind == "account" ? "openai" : Kind, _Body)
	_Body(Form) {
		_APIENT_PrepareForm(Kind, Form)
		Form.CancelAt := Step
		Lines := _APIENT_Lines(() => AssertEqual(false, Form.Open()))
		AssertEqual(Step, Form.Inputs.Length, "no question follows a canceled one")
		AssertEqual(0, Form.Told.Length, "a cancellation is silent")
		AssertEqual(0, _APIENT_CountLines(Lines, "[ERROR]"))
		Form.AssertNoSave()
	}
}
_APIENT_RegisterInterruptions() {
	for Kind, Steps in Map("openai", 4, "account", 5, "dashscope", 4)
		loop Steps {
			Test("api_entries mutation: " . Kind . " dialog gone stale at question " . A_Index, _APIENT_StaleDialog.Bind(Kind, A_Index))
			Test("api_entries mutation: " . Kind . " dialog canceled at question " . A_Index, _APIENT_CancelledDialog.Bind(Kind, A_Index))
		}
}
_APIENT_RegisterInterruptions()

; A refused address value: one log line and one notice, or a box without a port.
_APIENT_AddressRefused(Kind, Boxed) {
	_APIENT_WithForm(Kind == "account" ? "openai" : Kind, _Body)
	_Body(Form) {
		_APIENT_PrepareForm(Kind, Form)
		Step := Kind == "account" ? 3 : 2, Name := Kind == "account" ? "location" : "workspace_domain"
		Form.Answers[Step] := "evil.example/x"
		Text := t("menu.llm.api_prompt_field_invalid" . (Kind == "account" ? "" : ".workspace_domain"))
		Boxes := []
		if Boxed {
			Form.Port.Delete("notify"), Form.Port["source_options"].Delete("notify")
			TestMsgBoxResponder((Args*) => (Boxes.Push(Args), "OK"))
		}
		try Lines := _APIENT_Lines(() => AssertEqual(false, Form.Open()))
		finally TestMsgBoxResponder("")
		_APIENT_AssertLine(Lines, "ERROR", "[LLM.menu] API entry address refused: the '" . Name . "' value cannot fill it.")
		AssertEqual(Step, Form.Inputs.Length)
		AssertEqual(Boxed ? 0 : 1, Form.Told.Length)
		AssertEqual(Boxed ? 1 : 0, Boxes.Length)
		Told := Boxed ? Boxes[1] : Form.Told[1]
		AssertEqual(Text, Told[1])
		AssertEqual(Boxed ? WindowTitle(t("common.error_title")) : t("common.error_title"), Told[2])
		if Boxed
			AssertEqual("Icon!", Told[3])
		Form.AssertNoSave()
	}
}
for _APIENT_AddressKind in ["account", "dashscope"] {
	Test("api_entries mutation: a refused " . _APIENT_AddressKind . " address is told", _APIENT_AddressRefused.Bind(_APIENT_AddressKind, false))
	Test("api_entries mutation: a refused " . _APIENT_AddressKind . " address opens a box", _APIENT_AddressRefused.Bind(_APIENT_AddressKind, true))
}

; The dialog's own notice port comes first, then the source's.
_APIENT_NoticePorts() {
	_APIENT_WithForm("openai", _Body.Bind(1))
	_APIENT_WithForm("openai", _Body.Bind(4))
	_Body(Step, Form) {
		Form.Answers[Step] := " "
		Own := [], Source := []
		Form.Port["notify"] := (Args*) => Own.Push(Args)
		Form.Port["source_options"]["notify"] := (Args*) => Source.Push(Args)
		AssertEqual(false, Form.Open())
		AssertEqual(1, Own.Length)
		AssertEqual(0, Source.Length)
		AssertEqual(t("menu.llm.invalid_input"), Own[1][1])
		Form.Port.Delete("notify"), Form.Inputs := []
		AssertEqual(false, Form.Open())
		AssertEqual(1, Own.Length)
		AssertEqual(1, Source.Length)
		AssertEqual(Step, Form.Inputs.Length)
	}
}
Test("api_entries mutation: who is told of a refused answer", _APIENT_NoticePorts)

_APIENT_SourceUnavailable() {
	_APIENT_WithForm("openai", _Add)
	_APIENT_WithForm("openai", _Remove)
	_Add(Form) {
		AssertTrue(FSWriteDurable(Form.World.ApiPath, "{}"))
		_APIENT_AssertRefused(Form, "add", "the LLM API-entry form", "the originating private configuration is unavailable")
		AssertEqual(0, Form.Inputs.Length, "nothing is asked over an unreadable configuration")
	}
	_Remove(Form) {
		AssertTrue(FSWriteDurable(Form.World.ApiPath, "{}"))
		Form.Port["confirm"] := (*) => _APIENT_Raise("a question was asked")
		Lines := _APIENT_Lines(() => AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Form.Port)))
		_APIENT_AssertLine(Lines, "ERROR",
			"Could not persist the LLM API-entry removal: the originating private configuration is unavailable.")
		AssertEqual(1, Form.Told.Length)
	}
}
Test("api_entries mutation: an unavailable source asks nothing", _APIENT_SourceUnavailable)

; Rewrites the fixture as a configuration that holds no entry.
_APIENT_EmptySource(World) {
	global _LLM_Menu
	World.ConfigImage := _LSP_CurrentConfigSource('[llm]`napi_entry_id = ""`n[llm.models]`nselected = "ollama"`n')
	World.ApiImage := "[]"
	AssertTrue(FSWriteDurable(World.ConfigPath, World.ConfigImage))
	AssertTrue(FSWriteDurable(World.ApiPath, World.ApiImage))
	_LLM_Menu["api_entries"] := [], _LLM_Menu["api_entry_id"] := ""
}

_APIENT_EmptyCatalogue() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER
		_APIENT_EmptySource(Form.World)
		LLM_API_PROVIDERS := Map(), LLM_API_PROVIDER_ORDER := []
		Boxes := []
		TestMsgBoxResponder((Args*) => (Boxes.Push(Args), "OK"))
		try Lines := _APIENT_Lines(() => AssertEqual(false, Form.Open()))
		finally TestMsgBoxResponder("")
		_APIENT_AssertLine(Lines, "ERROR",
			"[LLM.menu] Cannot add an API entry: the provider catalogue is empty (api_providers.json failed to load).")
		AssertEqual(1, Form.Inputs.Length)
		AssertEqual(1, Boxes.Length)
		AssertEqual(t("menu.llm.api_providers_unavailable"), Boxes[1][1])
		AssertEqual(WindowTitle(t("menu.llm.api_window_title")), Boxes[1][2])
		AssertEqual("Iconx", Boxes[1][3])
		AssertEqual(0, Form.Told.Length)

		Form.Inputs := [], Form.CancelAt := 1
		TestMsgBoxResponder((Args*) => (Boxes.Push(Args), "OK"))
		try AssertEqual(false, Form.Open())
		finally TestMsgBoxResponder("")
		AssertEqual(1, Boxes.Length, "a canceled dialog tells nothing")
	}
}
Test("api_entries mutation: an empty provider catalogue is named", _APIENT_EmptyCatalogue)

; Without a port, the native dialog asks over the production source.
_APIENT_NativeInput() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		Asked := []
		TestInputBoxResponder((Args*) => (Asked.Push(Args), {Result: "Cancel", Value: ""}))
		try {
			AssertEqual(false, _LLM_Menu_PromptApiEntry(""))
			AssertEqual(false, _LLM_Menu_PromptApiEntry("", Map()))
		} finally TestInputBoxResponder("")
		AssertEqual(2, Asked.Length)
		AssertEqual(WindowTitle(t("menu.llm.api_window_title")), Asked[1][2])
		AssertEqual("openai", Asked[1][4])
		Form.AssertNoSave()
	}
}
Test("api_entries mutation: the dialog opens the native box by default", _APIENT_NativeInput)





; ===============================
; ===============================
; ======= 4/ After a save =======
; ===============================
; ===============================

_APIENT_ReadyHandOff() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global _LLM_Menu
		Form.OnReady := (*) => true
		AssertEqual(true, Form.Open())
		AssertEqual(1, Form.ReadyArgs.Length)
		Entry := Form.ReadyArgs[1][1], Owner := Form.ReadyArgs[1][3]
		Saved := _LLM_Menu["api_entries"][3]
		for Field, Value in Saved
			AssertEqual(Value, Entry[Field], Field)
		AssertTrue(LLM_AuxIsCurrent(Owner), "the pending ping keeps its owner")
		AssertEqual("api_validation:" . Saved["Id"], Owner["kind"])
		AssertEqual("api", Owner["backend"])
		AssertEqual("http://127.0.0.1:8000/v1", Owner["endpoint"])
		AssertEqual(Saved["Id"], Owner["identity"])

		_LLM_Menu["backend"] := "api"
		Shown := _APIENT_Notices(() => AssertEqual(true, Form.ReadyArgs[1][2].Call(true)))
		AssertEqual(1, Shown.Length)
		AssertContains(Shown[1][1], "openai/Qwen/independent-model")
		_APIENT_AssertNoValidationOwner()
	}
}
Test("api_entries mutation: a save hands its owner to the ping", _APIENT_ReadyHandOff)

_APIENT_ReadyFails() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		Cancelled := []
		Form.OnReady := (Entry, Callback, Owner) => (LLM_AuxBindResources(Owner, Map("cancel", (*) => (Cancelled.Push(1), true))),
			_APIENT_Raise("no transport"))
		Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open(), "the save stands"))
		_APIENT_AssertLine(Lines, "ERROR", "[LLM] Remote API validation dispatch failed: no transport.")
		AssertEqual(1, Cancelled.Length, "the work it had started is canceled")
		_APIENT_AssertToldUnchecked(Form)
		_APIENT_AssertNoValidationOwner()
	}
}
Test("api_entries mutation: a ping that cannot start is logged", _APIENT_ReadyFails)

; The user reads once that the saved entry gave no answer.
_APIENT_AssertToldUnchecked(Form) {
	AssertEqual(1, Form.Told.Length, "the user is told once")
	_APIENT_AssertUncheckedNotice(Form.Told[1])
}

_APIENT_AssertUncheckedNotice(Notice) {
	AssertEqual(StrReplace(t("menu.llm.api_unreachable_body"), "%s", "openai/Qwen/independent-model"), Notice[1])
	AssertEqual(3, Notice[2].Count)
	AssertEqual(t("menu.llm.api_unreachable_title"), Notice[2]["title"])
	AssertEqual("warning", Notice[2]["level"])
	AssertEqual(true, Notice[2]["sound"])
}

_APIENT_CheckWithoutOwner() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global _LLM_Menu
		Count := _LLM_Menu["api_entries"].Length
		LLM_AuxBegin.DefineProp("Call", {Call: (*) => _APIENT_Raise("no owner")})
		try Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open(), "the save stands"))
		finally LLM_AuxBegin.DeleteProp("Call")
		AssertEqual(Count + 1, _LLM_Menu["api_entries"].Length, "the entry is saved")
		_APIENT_AssertLine(Lines, "ERROR", "[LLM] Remote API validation owner acquisition failed: no owner.")
		AssertEqual(0, Form.ReadyArgs.Length, "nothing is sent")
		_APIENT_AssertToldUnchecked(Form)
		_APIENT_AssertNoValidationOwner()
	}
}
Test("api_entries mutation: a saved entry whose check cannot start is told (api-check-without-owner)",
	_APIENT_CheckWithoutOwner)

_APIENT_UncheckedByDefault() {
	Shown := _APIENT_Notices(() => _LLM_Menu_TellUncheckedApiEntry("openai/Qwen/independent-model", 0))
	AssertEqual(1, Shown.Length, "without a port the driver's own notice tells it")
	AssertContains(Shown[1][1], StrReplace(t("menu.llm.api_unreachable_body"), "%s", "openai/Qwen/independent-model"))
	AssertContains(Shown[1][2], t("menu.llm.api_unreachable_title"))
}
Test("api_entries mutation: an unchecked entry is told by the native notice", _APIENT_UncheckedByDefault)

_APIENT_OfferAnswers() {
	for Row in [[true, 1], [1, 1], [false, 0], [2, 0], ["1", 0], [1.0, 0]]
		_APIENT_WithForm("openai", _Body.Bind(Row[1], Row[2]))
	_Body(Answer, Tests, Form) {
		global _LLM_Menu
		Form.OfferAnswer := Answer
		AssertEqual(true, Form.Open())
		AssertEqual(1, Form.Offers)
		AssertEqual(Tests, Form.Tests.Length)
		if Tests {
			AssertEqual(2, Form.Tests[1].Length)
			AssertEqual(0, Form.Tests[1][1])
			AssertEqual(_LLM_Menu["api_entries"][3]["Id"], Form.Tests[1][2])
		}
		AssertEqual(1, Form.ReadyArgs.Length, "the ping does not depend on the answer")
	}
}
Test("api_entries mutation: only a Yes tests the new entry", _APIENT_OfferAnswers)

; Without any injected seam, both dialogs save through the production ones.
_APIENT_ProductionSeams() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global _LLM_Menu
		for Key in Form.Calls
			Form.Port["source_options"].Delete(Key)
		AssertEqual(true, Form.Open())
		AssertEqual(3, JsonParse(FSReadUtf8Exact(Form.World.ApiPath)).Length)
		Saved := _LLM_Menu["api_entries"][3]["Id"]
		AssertEqual(Saved, TOML_ParseFreshFileTyped(Form.World.ConfigPath)["llm"]["api_entry_id"])
		Form.Port["confirm"] := (*) => "Yes"
		AssertEqual(true, _LLM_Menu_RemoveActiveApiEntry(Form.Port))
		AssertEqual("native-first,native-active", _APIENT_Ids(JsonParse(FSReadUtf8Exact(Form.World.ApiPath))))
		AssertEqual("native-first", TOML_ParseFreshFileTyped(Form.World.ConfigPath)["llm"]["api_entry_id"])
		for Key, Count in Form.Calls
			AssertEqual(0, Count, Key)
	}
}
Test("api_entries mutation: the dialogs save through the production seams", _APIENT_ProductionSeams)

_APIENT_OfferFails() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		Form.OnAsk := () => _APIENT_Raise("no desktop")
		Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open()))
		_APIENT_AssertLine(Lines, "WARNING", "[LLM] Post-creation API test skipped: no desktop.")
		AssertEqual(1, Form.ReadyArgs.Length)
	}
}
Test("api_entries mutation: an offer that fails is logged", _APIENT_OfferFails)

; A pause retires what follows the save, at each step of it.
_APIENT_PausedAfterSave() {
	_APIENT_WithForm("openai", _DuringApply)
	_APIENT_WithForm("openai", _DuringOffer)
	_APIENT_WithForm("openai", _DuringTest)
	_DuringApply(Form) {
		Apply := Form.Port["source_options"]["apply"]
		Form.Port["source_options"]["apply"] := (Args*) => (Suspend(true), Apply.Call(Args*))
		AssertEqual(true, Form.Open(), "the save stands")
		AssertEqual(0, Form.Offers)
		AssertEqual(0, Form.ReadyArgs.Length)
		_APIENT_AssertNoValidationOwner()
	}
	_DuringOffer(Form) {
		Form.OnAsk := () => (Suspend(true), true)
		AssertEqual(true, Form.Open())
		AssertEqual(0, Form.Tests.Length)
		AssertEqual(0, Form.ReadyArgs.Length)
		_APIENT_AssertNoValidationOwner()
	}
	_DuringTest(Form) {
		Form.OfferAnswer := true
		Form.Port["test_entry"] := (*) => Suspend(true)
		AssertEqual(true, Form.Open())
		AssertEqual(0, Form.ReadyArgs.Length)
		_APIENT_AssertNoValidationOwner()
	}
}
Test("api_entries mutation: a pause retires the post-save steps", _APIENT_PausedAfterSave)

; The native offer tests the saved entry itself, which a decisions entry shows:
; it is not the active one, and only it needs the decisions probe.
_APIENT_NativeOffer() {
	_APIENT_WithForm("typesafe", _Body)
	_Body(Form) {
		global _LLM_Menu, LLM_REMOTE_DECISIONS_TEST
		Form.Answers := ["typesafe", "https://judge.invalid/v1", "key", "jev-model"]
		Form.Port.Delete("ask_test"), Form.Port.Delete("test_entry")
		Saved := LLM_REMOTE_DECISIONS_TEST
		LLM_REMOTE_DECISIONS_TEST := Map()
		Boxes := []
		TestMsgBoxResponder((Args*) => (Boxes.Push(Args), "Yes"))
		try Lines := _APIENT_Lines(() => AssertEqual(true, Form.Open()))
		finally {
			TestMsgBoxResponder("")
			LLM_REMOTE_DECISIONS_TEST := Saved
		}
		AssertEqual("native-active", _LLM_Menu["api_entry_id"])
		AssertEqual(2, Boxes.Length, "the offer, then the refusal of the probe")
		AssertEqual(t("menu.llm.api_test_entry"), Boxes[1][1])
		_APIENT_AssertLine(Lines, "ERROR", "API test refused: shared decisions probe unavailable.")
		_APIENT_AssertLine(Lines, "INFO",
			"[LLM] API entry 'typesafe/jev-model' saved: typesafe has no reachability ping, the Test action probes it.")
		AssertEqual(0, Form.ReadyArgs.Length)
		_APIENT_AssertNoValidationOwner()
	}
}
Test("api_entries mutation: the native offer tests the saved entry", _APIENT_NativeOffer)





; ==========================
; ==========================
; ======= 5/ Removal =======
; ==========================
; ==========================

_APIENT_RemoveAsks() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		global _LLM_Menu
		Asked := []
		Form.Port["confirm"] := (Args*) => (Asked.Push(Args), Asked.Push(A_IsCritical), "Yes")
		Name := _LLM_Menu_ApiEntryDisplayName(_LLM_Menu["api_entries"][2])
		AssertEqual("lmstudio/independent-active", Name)
		Previous := Critical(17)
		try {
			AssertEqual(true, _LLM_Menu_RemoveActiveApiEntry(Form.Port))
			AssertEqual(17, A_IsCritical, "the caller's Critical is put back")
		} finally Critical(Previous)
		AssertEqual(2, Asked.Length)
		AssertEqual(0, Asked[2], "the question never blocks the keyboard")
		AssertEqual(3, Asked[1].Length)
		AssertEqual(t("menu.llm.api_remove_confirm_body"), Asked[1][1])
		AssertEqual(StrReplace(t("menu.llm.api_remove_confirm_title"), "%s", Name), Asked[1][2])
		AssertContains(Asked[1][2], Name)
		AssertEqual("4 48", Asked[1][3])
		AssertEqual("native-first", _APIENT_Ids(_LLM_Menu["api_entries"]))
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
		for Key, Count in Form.Calls
			AssertTrue(Count > 0, "the " . Key . " seam is the injected one")
		AssertEqual(0, Form.Told.Length)
	}
}
Test("api_entries mutation: a removal asks, then removes", _APIENT_RemoveAsks)

_APIENT_RemoveNothing() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		_APIENT_EmptySource(Form.World)
		Form.Port["confirm"] := (*) => _APIENT_Raise("a question was asked")
		Lines := _APIENT_Lines(() => AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Form.Port)))
		AssertEqual(0, _APIENT_CountLines(Lines, "Could not persist"), "nothing to remove is no failure")
		AssertEqual(0, Form.Told.Length)
	}
}
Test("api_entries mutation: without an active entry nothing is asked", _APIENT_RemoveNothing)

_APIENT_RemoveStale() {
	_APIENT_WithForm("openai", _Before)
	_APIENT_WithForm("openai", _During)
	_APIENT_WithForm("openai", _Saving)
	_Remove(Form, Detail) {
		Lines := _APIENT_Lines(() => AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Form.Port)))
		_APIENT_AssertLine(Lines, "ERROR", "Could not persist the LLM API-entry removal: " . Detail . ".")
		AssertEqual(1, Form.Told.Length)
		AssertEqual(0, Form.World.ApplyCalls)
	}
	_Before(Form) {
		global _LLM_Menu
		Watched := _APIENT_WatchedMap()
		for Key, Value in _LLM_Menu
			Watched[Key] := Value
		_LLM_Menu := Watched
		State := {Reads: 0}, Foreign := StrReplace(Form.World.ApiImage, "independent-first", "written-elsewhere")
		; The capture reads the list once; the removal then looks the entry up.
		Watched.OnRead := (Key) => Key == "api_entries" && ++State.Reads == 2
			? AssertTrue(FSWriteDurable(Form.World.ApiPath, Foreign)) : 0
		Form.Port["confirm"] := (*) => _APIENT_Raise("a question was asked")
		_Remove(Form, "the originating private configuration changed before confirmation")
		AssertEqual(Foreign, FSReadUtf8Exact(Form.World.ApiPath))
	}
	_During(Form) {
		global _LLM_Menu
		Form.Port["confirm"] := (*) => (_Replace(), "Yes")
		_Remove(Form, "the originating private configuration changed during confirmation")
		AssertEqual(Form.World.ApiImage, FSReadUtf8Exact(Form.World.ApiPath))
	}
	_Replace() {
		global _LLM_Menu
		_LLM_Menu := LLM_Menu_DeepClone(_LLM_Menu)
	}
	_Saving(Form) {
		Form.Port["confirm"] := (*) => "Yes"
		Form.Port["source_options"]["serialize"] := (*) => false
		_Remove(Form, "api_entries.json serialization was refused")
		AssertEqual(Form.World.ApiImage, FSReadUtf8Exact(Form.World.ApiPath))
	}
}
Test("api_entries mutation: a removal over a changed source is refused", _APIENT_RemoveStale)

; Without a port, the native box asks; No keeps the entry.
_APIENT_RemoveNative() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		Asked := []
		TestMsgBoxResponder((Args*) => (Asked.Push(Args), "No"))
		try {
			AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry())
			AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Map()))
		} finally TestMsgBoxResponder("")
		AssertEqual(2, Asked.Length)
		AssertEqual(t("menu.llm.api_remove_confirm_body"), Asked[1][1])
		Form.AssertNoSave()
	}
}
Test("api_entries mutation: the removal opens the native box by default", _APIENT_RemoveNative)

_APIENT_RemoveNoticePorts() {
	_APIENT_WithForm("openai", _Body)
	_Body(Form) {
		Own := [], Source := []
		AssertTrue(FSWriteDurable(Form.World.ApiPath, "{}"))
		Form.Port["notify"] := (Args*) => Own.Push(Args)
		Form.Port["source_options"]["notify"] := (Args*) => Source.Push(Args)
		AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Form.Port))
		AssertEqual("1/0", Own.Length . "/" . Source.Length)
		Form.Port.Delete("notify")
		AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Form.Port))
		AssertEqual("1/1", Own.Length . "/" . Source.Length)
	}
}
Test("api_entries mutation: who is told of a refused removal", _APIENT_RemoveNoticePorts)
