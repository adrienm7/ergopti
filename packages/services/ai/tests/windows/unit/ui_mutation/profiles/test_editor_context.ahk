; tests/unit/ai/ui_mutation/test_editor_context.ahk

; ==============================================================================
; MODULE: Prompt Editor Context And Bridge Mutation Tests
; DESCRIPTION:
; The display context, the init payload, the page message admission and the
; small string helpers of the prompt editor.
; ==============================================================================

#Requires AutoHotkey v2.0

_EdM_Context(State) {
	global _PromptEdWeb_IsEdit, _PromptEdWeb_EditId, _PromptEdWeb_InitName, _PromptEdWeb_InitPrompt
	global _PromptEdWeb_InitBatch, _PromptEdWeb_ContextEpoch, _PromptEdWeb_EpochSerial, _PromptEdWeb_OpeningSource
	_PromptEdWeb_EpochSerial := 6
	Context := _PromptEdWeb_BeginContext(Map("id", "p1", "label", "Name", "system_single", "Body", "batch", true), "src")
	AssertEqual("p1", Context.EditId)
	AssertEqual(7, Context.Epoch)
	AssertEqual(7, _PromptEdWeb_ContextEpoch)
	AssertEqual(7, _PromptEdWeb_EpochSerial)
	AssertEqual(1, _PromptEdWeb_IsEdit)
	AssertEqual("p1", _PromptEdWeb_EditId)
	AssertEqual("Name", _PromptEdWeb_InitName)
	AssertEqual("Body", _PromptEdWeb_InitPrompt)
	AssertEqual(1, _PromptEdWeb_InitBatch)
	AssertEqual("src", _PromptEdWeb_OpeningSource)

	Context := _PromptEdWeb_BeginContext(0)
	AssertEqual("", Context.EditId)
	AssertEqual(8, Context.Epoch)
	AssertEqual(0, _PromptEdWeb_IsEdit)
	AssertEqual("", _PromptEdWeb_InitName)
	AssertEqual("T:prompt_editor.placeholder_prompt", _PromptEdWeb_InitPrompt)
	AssertEqual(0, _PromptEdWeb_InitBatch)
	AssertEqual(0, _PromptEdWeb_OpeningSource)

	_PromptEdWeb_BeginContext(Map())
	AssertEqual(1, _PromptEdWeb_IsEdit, "an existing profile without fields is still an edit")
	AssertEqual("", _PromptEdWeb_EditId)
	AssertEqual("", _PromptEdWeb_InitName)
	AssertEqual("T:prompt_editor.placeholder_prompt", _PromptEdWeb_InitPrompt)
	AssertEqual(0, _PromptEdWeb_InitBatch)
	_PromptEdWeb_BeginContext(Map("batch", false, "system_single", ""))
	AssertEqual(0, _PromptEdWeb_InitBatch)
	AssertEqual("", _PromptEdWeb_InitPrompt, "a stored empty prompt is kept")
	_PromptEdWeb_BeginContext(Map("batch", 2))
	AssertEqual(0, _PromptEdWeb_InitBatch, "only true means batch")
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: a context projects the profile and advances the epoch",
	_EdM_Case.Bind(_EdM_Context))

_EdM_ContextRefusals(State) {
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_EpochSerial, _PromptEdWeb_EditId
	Bound := false
	_EdM_Stub(_LLM_Menu_ProfileSourceBound, (Source) => Bound)
	_PromptEdWeb_EpochSerial := 3, _PromptEdWeb_ContextEpoch := 2, _PromptEdWeb_EditId := "kept"
	AssertEqual(0, _PromptEdWeb_BeginContext(0, 0, {Serial: 2, Epoch: 2}), "serial moved")
	AssertEqual(0, _PromptEdWeb_BeginContext(0, 0, {Serial: 3, Epoch: 1}), "epoch moved")
	AssertEqual(0, _PromptEdWeb_BeginContext(0, Map()), "unbound source")
	AssertEqual("kept", _PromptEdWeb_EditId)
	AssertEqual(3, _PromptEdWeb_EpochSerial)
	AssertEqual(2, _PromptEdWeb_ContextEpoch)
	AssertEqual(0, A_IsCritical)
	Bound := true
	AssertEqual(4, _PromptEdWeb_BeginContext(0, Map(), {Serial: 3, Epoch: 2}).Epoch)
	Bound := false
	AssertEqual(5, _PromptEdWeb_BeginContext(0, "not-a-map").Epoch, "only a captured Map source is verified")
}
Test("prompt editor mutation: a moved context or unbound source changes nothing",
	_EdM_Case.Bind(_EdM_ContextRefusals))

_EdM_CurrentContext(State) {
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_EditId
	_PromptEdWeb_EditId := "Ab", _PromptEdWeb_ContextEpoch := 3
	AssertEqual(1, _PromptEdWeb_IsCurrentContext("Ab", 3))
	AssertEqual(0, _PromptEdWeb_IsCurrentContext("Ab", 2))
	AssertEqual(0, _PromptEdWeb_IsCurrentContext("Ab", 4))
	AssertEqual(0, _PromptEdWeb_IsCurrentContext("Ac", 3))
	AssertEqual(0, _PromptEdWeb_IsCurrentContext("Ab", "3"), "the epoch is an integer")
	_PromptEdWeb_EditId := "5"
	AssertEqual(0, _PromptEdWeb_IsCurrentContext(5, 3), "the id is a string")
	_PromptEdWeb_EditId := "", _PromptEdWeb_ContextEpoch := 0
	AssertEqual(0, _PromptEdWeb_IsCurrentContext("", 0), "epoch zero is never current")
}
Test("prompt editor mutation: currency needs the exact id and positive integer epoch",
	_EdM_Case.Bind(_EdM_CurrentContext))

_EdM_PushInitPayload(State) {
	Context := _PromptEdWeb_BeginContext(Map("id", "p1", "label", 'A "b"', "system_single", "l1`nl2", "batch", true))
	AssertEqual(1, _PromptEdWeb_PushInit(Context.EditId, Context.Epoch))
	AssertEqual('if(window.init)window.init({"edit_id":"p1","epoch":1,"title":"T:prompt_editor.title_edit",'
		. '"name":"A \"b\"","mode":"batch","prompt":"l1\nl2"})', State.Scripts[1])
	Context := _PromptEdWeb_BeginContext(0)
	_PromptEdWeb_PushInit("", Context.Epoch)
	AssertEqual('if(window.init)window.init({"edit_id":"","epoch":2,"title":"T:prompt_editor.title_new",'
		. '"name":"","mode":"parallel","prompt":"T:prompt_editor.placeholder_prompt"})', State.Scripts[2])
	AssertEqual(0, _PromptEdWeb_PushInit("p1", 1), "a stale init is discarded")
	AssertEqual(2, State.Scripts.Length)
	Debug := _EdM_LogsOf("debug")
	AssertEqual(1, Debug.Length)
	AssertEqual("Discarding stale init for profile '{1}' (epoch={2}, current={3}).", Debug[1].Text)
	AssertEqual("p1", Debug[1].Args[1])
	AssertEqual(1, Debug[1].Args[2])
	AssertEqual(2, Debug[1].Args[3])
}
Test("prompt editor mutation: the init payload is exact and only for the current context",
	_EdM_Case.Bind(_EdM_PushInitPayload))

_EdM_Navigation(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	Window := Gui(), Other := Gui()
	try {
		_PromptEdWeb_Gui := Window
		Context := _PromptEdWeb_BeginContext(Map("id", "p1"))
		AssertEqual(0, _PromptEdWeb_OnNavigationCompleted(Other, 0, 0), "another window")
		AssertEqual(0, _PromptEdWeb_OnNavigationCompleted({Hwnd: 1}, 0, 0))
		_PromptEdWeb_ResetDone := true
		AssertEqual(0, _PromptEdWeb_OnNavigationCompleted(Window, 0, 0))
		AssertEqual(0, State.Deferred.Length)
		_PromptEdWeb_ResetDone := false
		AssertEqual(1, _PromptEdWeb_OnNavigationCompleted(Window, 0, 0))
		AssertEqual(0, State.Scripts.Length, "the push is deferred out of the callback")
		State.Deferred[1].Call()
		AssertContains(State.Scripts[1], '"edit_id":"p1","epoch":1,')
		AssertEqual(0, A_IsCritical)
	} finally {
		Window.Destroy(), Other.Destroy()
	}
}
Test("prompt editor mutation: only the current native window initializes its page",
	_EdM_Case.Bind(_EdM_Navigation))

class _EdM_Message {
	__New(Text) {
		this.Text := Text
	}
	TryGetWebMessageAsString() {
		if this.Text == "<throw>"
			throw Error("not a string message")
		return this.Text
	}
}

_EdM_Warnings() {
	Out := []
	for Entry in _EdM_LogsOf("warn")
		Out.Push(Entry.Args.Length ? Format(Entry.Text, Entry.Args*) : Entry.Text)
	return Out
}

_EdM_Send(Text) => _PromptEdWeb_OnWebMessage(0, _EdM_Message(Text))

_EdM_MessageAdmission(State) {
	for Text in ["<throw>", "{not json", "[1]", '"text"', '{"action":"ready"}']
		_EdM_Send(Text)
	AssertEqual(0, State.Deferred.Length)
	AssertEqual(0, _EdM_Warnings().Length, "unreadable and ready messages are silent")
	_EdM_Send("{}")
	_EdM_Send('{"action":"Zap"}')
	_EdM_Send('{"action":5}')
	_EdM_Send('{"action":"cancel"}')
	_EdM_Send('{"action":"save","edit_id":"a"}')
	_EdM_Send('{"action":"save","edit_id":"a","epoch":1}')
	AssertEqual("Ignoring unknown prompt editor action ''.|Ignoring unknown prompt editor action 'Zap'.|"
		. "Ignoring unknown prompt editor action 'Integer'.|Ignoring 'cancel' without a valid editor context.|"
		. "Ignoring 'save' without a valid editor context.|Ignoring save with invalid scalar fields.",
		_EdM_Pipe(_EdM_Warnings()))
	AssertEqual(0, State.Deferred.Length)
}
_EdM_Pipe(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "|" : "") . Item
	return Text
}
Test("prompt editor mutation: the page messages that schedule nothing",
	_EdM_Case.Bind(_EdM_MessageAdmission))

_EdM_HandleExplicitAction(State) {
	Payload := Map("action", "ready", "edit_id", "a", "epoch", 2)
	_PromptEdWeb_HandlePayload(Payload, "cancel")
	AssertEqual(1, State.Deferred.Length, "an explicit action wins over the payload's")
	_PromptEdWeb_HandlePayload(Map("action", "cancel", "edit_id", "a", "epoch", 2))
	AssertEqual(2, State.Deferred.Length, "without one the payload's action is read")
}
Test("prompt editor mutation: an explicit action overrides the payload",
	_EdM_Case.Bind(_EdM_HandleExplicitAction))

_EdM_DeferredActions(State) {
	global _PromptEdWeb_CloseHook
	Closed := [], Saved := []
	_PromptEdWeb_CloseHook := (Id, Epoch) => Closed.Push(Id . "/" . Epoch)
	_EdM_Stub(_PromptEdWeb_Save, (Args*) => Saved.Push(Args))
	_EdM_Send('{"action":"cancel","edit_id":"p1","epoch":1}')
	_EdM_Send('{"action":"save","edit_id":"p1","epoch":1,"name":" N ","prompt":" P ","batch":true}')
	AssertEqual(2, State.Deferred.Length)
	AssertEqual(0, Saved.Length, "nothing runs inside the callback")
	Context := _PromptEdWeb_BeginContext(Map("id", "p1"))
	State.Deferred[1].Call()
	State.Deferred[2].Call()
	AssertEqual("p1/1", Closed[1])
	AssertEqual(5, Saved[1].Length)
	AssertEqual("p1", Saved[1][1])
	AssertEqual(1, Saved[1][2])
	AssertEqual("N", Saved[1][3])
	AssertEqual(1, Saved[1][4])
	AssertEqual(" P ", Saved[1][5])
}
Test("prompt editor mutation: cancel and save are deferred with their values",
	_EdM_Case.Bind(_EdM_DeferredActions))

_EdM_PayloadContext() {
	for Payload in [Map("epoch", 1), Map("edit_id", "a"), Map("edit_id", 4, "epoch", 1),
			Map("edit_id", "a", "epoch", "1"), Map("edit_id", "a", "epoch", 1.5),
			Map("edit_id", "a", "epoch", 0), Map("edit_id", "a", "epoch", -1)] {
		EditId := "old", Epoch := 9
		AssertEqual(0, _PromptEdWeb_ReadPayloadContext(Payload, &EditId, &Epoch))
		AssertEqual("", EditId)
		AssertEqual(0, Epoch)
	}
	AssertEqual(1, _PromptEdWeb_ReadPayloadContext(Map("edit_id", "", "epoch", 1), &EditId, &Epoch))
	AssertEqual("", EditId)
	AssertEqual(1, Epoch)
	_PromptEdWeb_ReadPayloadContext(Map("edit_id", "a", "epoch", 7), &EditId, &Epoch)
	AssertEqual("a", EditId)
	AssertEqual(7, Epoch)
}
Test("prompt editor mutation: the payload context is a string id and positive integer epoch",
	_EdM_PayloadContext)

_EdM_SavePayload() {
	Good := Map("name", " `tName`n ", "batch", 1, "prompt", " keep `n")
	AssertEqual(1, _PromptEdWeb_ReadSavePayload(Good, &Name, &Batch, &Prompt))
	AssertEqual("Name", Name)
	AssertEqual(1, Batch)
	AssertEqual(" keep `n", Prompt)
	Good["batch"] := 0
	AssertEqual(1, _PromptEdWeb_ReadSavePayload(Good, &Name, &Batch, &Prompt))
	AssertEqual(0, Batch)
	Bad := []
	for Key in ["name", "batch", "prompt"] {
		Missing := Good.Clone(), Missing.Delete(Key), Bad.Push(Missing)
	}
	for Key, Value in Map("name", 3, "batch", "1", "prompt", 3) {
		Wrong := Good.Clone(), Wrong[Key] := Value, Bad.Push(Wrong)
	}
	for Value in [2, -1] {
		Wrong := Good.Clone(), Wrong["batch"] := Value, Bad.Push(Wrong)
	}
	for Key in ["name", "prompt"] {
		Blank := Good.Clone(), Blank[Key] := " `t`r`n", Bad.Push(Blank)
	}
	for Payload in Bad {
		Name := "old", Batch := 5, Prompt := "old"
		AssertEqual(0, _PromptEdWeb_ReadSavePayload(Payload, &Name, &Batch, &Prompt))
		AssertEqual(0, Batch)
		AssertEqual("", Prompt)
		if !(Payload.Has("name") && Payload.Has("batch") && Payload.Has("prompt"))
			AssertEqual("", Name)
	}
}
Test("prompt editor mutation: the save payload admits only complete scalar fields",
	_EdM_SavePayload)

_EdM_CloseForContextCase(State) {
	global _PromptEdWeb_CloseHook
	Closes := 0
	_EdM_Stub(_PromptEdWeb_Close, (Args*) => (Closes += 1))
	Context := _PromptEdWeb_BeginContext(Map("id", "p1"))
	AssertEqual(0, _PromptEdWeb_CloseForContext("p1", Context.Epoch + 1))
	AssertEqual(0, Closes)
	Debug := _EdM_LogsOf("debug")
	AssertEqual("Discarding stale close for profile '{1}' (epoch={2}, current={3}).", Debug[1].Text)
	AssertEqual("p1", Debug[1].Args[1])
	AssertEqual(Context.Epoch + 1, Debug[1].Args[2])
	AssertEqual(Context.Epoch, Debug[1].Args[3])
	AssertEqual(1, _PromptEdWeb_CloseForContext("p1", Context.Epoch))
	AssertEqual(1, Closes, "without a hook the real close runs")
	Hooked := []
	_PromptEdWeb_CloseHook := (Id, Epoch) => Hooked.Push(Id . "/" . Epoch)
	AssertEqual(1, _PromptEdWeb_CloseForContext("p1", Context.Epoch))
	AssertEqual("p1/1", Hooked[1])
	AssertEqual(1, Closes, "the hook replaces the close")
}
Test("prompt editor mutation: a close acts only for the current context",
	_EdM_Case.Bind(_EdM_CloseForContextCase))

_EdM_DeferTimer(State) {
	global _PromptEdWeb_DeferHook
	_PromptEdWeb_DeferHook := 0
	Ran := []
	Callback := () => Ran.Push(1)
	_PromptEdWeb_Defer(Callback)
	try {
		AssertEqual(0, Ran.Length, "never synchronous")
		Started := A_TickCount
		while !Ran.Length && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		Sleep(60) ; host-bound: « exactly once » needs a real window in which a repeating timer would fire again.
		AssertEqual(1, Ran.Length, "exactly once")
	} finally SetTimer(Callback, 0)
}
Test("prompt editor mutation: without a hook a callback runs once on a timer",
	_EdM_Case.Bind(_EdM_DeferTimer))

_EdM_Strings(State) {
	global _I18nLocale, PROMPTED_VHOST
	AssertEqual('"a\"b"', _PromptEdWeb_JsStr('a"b'))
	AssertEqual('"k":"v\\"', _PromptEdWeb_Kv("k", "v\"))
	_EdM_Stub(ReadingPrefs_SeedScript, () => "READING;")
	_I18nLocale := "fr"
	AssertEqual("window.__i18n_base='https://ergopti.prompteditor/core/i18n/data/locales/';"
		. "window._i18n_locale='fr';READING;", _PromptEdWeb_I18nSeed())
	_I18nLocale := unset
	AssertContains(_PromptEdWeb_I18nSeed(), "window._i18n_locale='en';")
	Before := A_TickCount
	Url := _PromptEdWeb_HtmlUrl()
	AssertTrue(RegExMatch(Url, "^https://ergopti\.prompteditor/ui/prompt_editor/index\.html\?cb=(\d+)$", &Match) == 1, Url)
	AssertTrue(Integer(Match[1]) >= Before && Integer(Match[1]) <= A_TickCount)
}
Test("prompt editor mutation: the page seed, address and JSON strings",
	_EdM_Case.Bind(_EdM_Strings))

_EdM_EvalCase(State) {
	global _PromptEdWeb_EvalHook, _PromptEdWeb_WebView
	Ran := []
	_PromptEdWeb_EvalHook := (Js) => (Ran.Push(Js), 0)
	AssertEqual(1, _PromptEdWeb_Eval("a()"))
	AssertEqual("a()", Ran[1])
	_PromptEdWeb_EvalHook := 0
	Submitted := []
	_EdM_Stub(WebView_RunScriptAsync, (Args*) => (Submitted.Push(Args), "submitted"))
	AssertEqual(0, _PromptEdWeb_Eval("b()"), "no browser yet")
	AssertEqual(0, Submitted.Length)
	_PromptEdWeb_WebView := "view"
	AssertEqual("submitted", _PromptEdWeb_Eval("c()"))
	AssertEqual("view", Submitted[1][1])
	AssertEqual("c()", Submitted[1][2])
	AssertEqual("PromptEditor", Submitted[1][3])
}
Test("prompt editor mutation: a script goes to the hook or the live browser",
	_EdM_Case.Bind(_EdM_EvalCase))
