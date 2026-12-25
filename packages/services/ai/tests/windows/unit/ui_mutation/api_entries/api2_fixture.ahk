; tests/unit/ai/ui_mutation/api2_fixture.ahk

; ==============================================================================
; MODULE: API Entry Probe and Storage Fixture
; DESCRIPTION:
; Private world for the tests of the API entry probe and of api_entries.json:
; fixed providers and probe specifications, an empty request registry, and
; recorders in place of the seams that would log, open a window or send a
; request. AP2_Run puts every global and every seam back, whatever the test did.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recorders and seams =======
; ======================================
; ======================================

; One test's recorders. Stub replaces a production function until AP2_Run ends.
class AP2_World {
	Lines := []       ; "LEVEL text" of every line logged under the LLM tag
	Boxes := []       ; [text, title, options] of every message box
	Notices := []     ; [ok, details] of every NotifyFn call
	Shown := []       ; [entry id, name, owner] of every progress opened
	Sent := []        ; arguments of every request sent
	Cancelled := []   ; ids of the requests cancelled
	RequestId := 41   ; what the request seams answer
	OnShow := 0       ; runs with the progress state just published
	OnSend := 0       ; runs with the arguments of a request
	Stubbed := []

	__New() {
		this.Notify := (Ok, Details) => this.Notices.Push([Ok, Details])
	}

	; @param {Func} Target Production function to replace.
	; @param {Func} Replacement Receives the caller's arguments.
	Stub(Target, Replacement) {
		if Target.HasOwnProp("Call")
			throw Error("The seam " . Target.Name . " is already replaced.")
		Target.DefineProp("Call", {Call: (Self, Args*) => Replacement.Call(Args*)})
		this.Stubbed.Push(Target)
	}

	Unstub(Target) {
		for Index, Stubbed in this.Stubbed {
			if ObjPtr(Stubbed) == ObjPtr(Target) {
				Target.DeleteProp("Call")
				this.Stubbed.RemoveAt(Index)
				return
			}
		}
		throw Error("The seam " . Target.Name . " is not replaced.")
	}

	UnstubAll() {
		while this.Stubbed.Length
			this.Stubbed.Pop().DeleteProp("Call")
	}

	Log(Level, Tag, Message, Args*) {
		if Tag == "LLM"
			this.Lines.Push(Level . " " . Format(Message, Args*))
	}

	Send(Args*) {
		this.Sent.Push(Args)
		if this.OnSend
			this.OnSend.Call(Args)
		return this.RequestId
	}
}

; The six fields of one stored entry, with some replaced.
AP2_Entry(Id := "prod", Set := 0) {
	Entry := Map("Id", Id, "Name", "Stored " . Id, "Provider", "openai",
		"BaseUrl", "https://" . Id . ".invalid/v1", "Token", "token-" . Id, "Model", "model-" . Id)
	if Set is Map
		for Field, Value in Set
			Entry[Field] := Value
	return Entry
}

AP2_Providers() {
	return Map(
		"openai", Map("Format", "openai", "BaseUrl", "https://openai.invalid/v1", "DefaultModel", "default-model"),
		"typesafe", Map("Format", "decisions", "BaseUrl", "https://typesafe.invalid/v1", "DefaultModel", "jev"))
}

; Runs Body(World) in the private world, then restores the suite's own.
AP2_Run(Body) {
	global _LLM_Menu, LLM_API_PROVIDERS, LLM_REMOTE_TEST_REQUEST, LLM_REMOTE_DECISIONS_TEST
	global _LLM_Menu_ApiTestProgress, _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration
	global ConfigurationFile
	Saved := {Menu: _LLM_Menu, Providers: LLM_API_PROVIDERS, Request: LLM_REMOTE_TEST_REQUEST,
		Decisions: LLM_REMOTE_DECISIONS_TEST, Progress: _LLM_Menu_ApiTestProgress,
		Epoch: _LLM_Menu_ApiFailureEpoch, Authority: _LLM_Menu_ApiPrivateAuthorityGeneration,
		Config: ConfigurationFile, Owners: ManagedNetworkTerminalFailure.Owners,
		Intents: ManagedNetworkTerminalFailure.Intents, Critical: A_IsCritical}
	SavedAux := _LAT_ResetOwners()
	World := AP2_World()
	try {
		LLM_API_PROVIDERS := AP2_Providers()
		LLM_REMOTE_TEST_REQUEST := Map("system_prompt", "Probe prompt", "user_text", "Probe text",
			"temperature", 0.25, "max_tokens", 17)
		LLM_REMOTE_DECISIONS_TEST := Map("state", "Probe state", "questions", Map("ok", Map("type", "noul")))
		_LLM_Menu := Map("enabled", true, "backend", "api", "api_entry_id", "prod", "api_entries", [AP2_Entry()])
		_LLM_Menu_ApiTestProgress := Map()
		_LLM_Menu_ApiFailureEpoch := 5
		_LLM_Menu_ApiPrivateAuthorityGeneration := 9
		ManagedNetworkTerminalFailure.Owners := Map()
		ManagedNetworkTerminalFailure.Intents := Map()
		World.Stub(LoggerInfo, ObjBindMethod(World, "Log", "INFO"))
		World.Stub(LoggerWarn, ObjBindMethod(World, "Log", "WARNING"))
		World.Stub(LoggerError, ObjBindMethod(World, "Log", "ERROR"))
		TestMsgBoxResponder((Text, Title, Options) => (World.Boxes.Push([Text, Title, Options]), ""))
		Body.Call(World)
	} finally {
		World.UnstubAll()
		TestMsgBoxResponder("")
		_LAT_RestoreOwners(SavedAux)
		_LLM_Menu := Saved.Menu
		LLM_API_PROVIDERS := Saved.Providers
		LLM_REMOTE_TEST_REQUEST := Saved.Request
		LLM_REMOTE_DECISIONS_TEST := Saved.Decisions
		_LLM_Menu_ApiTestProgress := Saved.Progress
		_LLM_Menu_ApiFailureEpoch := Saved.Epoch
		_LLM_Menu_ApiPrivateAuthorityGeneration := Saved.Authority
		ConfigurationFile := Saved.Config
		ManagedNetworkTerminalFailure.Owners := Saved.Owners
		ManagedNetworkTerminalFailure.Intents := Saved.Intents
		Critical(Saved.Critical)
	}
}

; AP2_Run with the canonical managed-network policy loaded.
AP2_RunWithNetworkPolicy(Body) {
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := {Contract: _ManagedNetworkWindowsContract, Ports: _ManagedNetworkWindowsPorts,
		Initializing: _ManagedNetworkWindowsInitializing}
	_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0, _ManagedNetworkWindowsInitializing := false
	try {
		AssertTrue(ManagedNetworkFailureWindows_Init(), "the canonical managed-network policy loads")
		AP2_Run(Body)
	} finally {
		_ManagedNetworkWindowsContract := Saved.Contract
		_ManagedNetworkWindowsPorts := Saved.Ports
		_ManagedNetworkWindowsInitializing := Saved.Initializing
	}
}

; A canonical network report: its cause, that cause's locale key and kind.
AP2_Report(Cause, Kind) {
	return Map("cause", Cause, "message_key", "network.failure." . Cause, "kind", Kind)
}

; Runs Body(Dir) with a new private folder, deleted afterwards.
AP2_WithFolder(Body) {
	static Sequence := 0
	Dir := A_Temp . "\ergopti-api2-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Sequence
	DirCreate(Dir)
	try Body.Call(Dir)
	finally DirDelete(Dir, true)
}

; Asserts a list of strings item by item.
AP2_AssertList(Expected, Actual, Message) {
	AssertEqual(AP2_Join(Expected), AP2_Join(Actual), Message)
	AssertEqual(Expected.Length, Actual.Length, Message . " (count)")
}

AP2_Join(Items) {
	Text := ""
	for Item in Items
		Text .= Item . "`n"
	return Text
}

; Asserts that Actual holds exactly the keys and scalar values of Expected.
AP2_AssertMap(Expected, Actual, Message) {
	AssertTrue(Actual is Map, Message . " is a map")
	AssertEqual(Expected.Count, Actual.Count, Message . " (count)")
	for Key, Value in Expected
		AssertEqual(Value, Actual.Get(Key, "<absent>"), Message . ", " . Key)
}
