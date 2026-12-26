; tests/unit/ai/ui_mutation/test_panel_actions.ahk

; ==============================================================================
; MODULE: Local Server Panel Action Mutation Tests
; DESCRIPTION:
; Model choice, address and key prompts, the guarded native write, the rescan
; row and the report that follows an address or key change.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Model Choice And Write =======
; =========================================
; =========================================

_PNL_Select(World) {
	Owner := World.Owner()
	Panel := World.Panel
	Generation := Panel.Generation
	AssertTrue(_PNL_UnderCritical(() => Panel._Select(Owner, "alpha", "model-one")))
	AssertEqual(1, World.Native.Applied.Length)
	Applied := World.Native.Applied[1]
	AssertEqual("receipt-alpha", Applied[1])
	AssertEqual(1, Applied[2].Count)
	AssertEqual("model-one", Applied[2]["model"])
	AssertTrue(Applied[3], "writing is flagged while the native write runs")
	AssertEqual(0, Applied[4], "the native write runs outside Critical")
	AssertEqual("model-one", World.Native.IsCurrentCalls[1][2], "the receipt is checked for that model")
	AssertFalse(Panel.Writing)
	AssertFalse(Panel.View is Map, "the written view retires")
	AssertEqual(0, Panel.View)
	AssertEqual(Generation + 1, Panel.Generation)
	AssertEqual(1, World.Direct.Length)
	AssertEqual("local_servers_applied", World.Direct[1])
	AssertEqual(0, World.Native.RescanCalls.Length, "a model choice needs no sweep")
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a model choice writes once, retires the view and asks for a build",
	_PNL_With.Bind(_PNL_Select))

_PNL_ApplyResult(Result, Accepted, World) {
	Owner := World.Owner()
	World.Native.ApplyResult := Result
	Panel := World.Panel
	AssertEqual(Accepted, Panel._Apply(Owner, "alpha", Map("model", "m"), "m"))
	AssertEqual(Accepted ? 1 : 0, World.Direct.Length)
	AssertEqual(Accepted ? 1 : 0, Panel.Generation)
	AssertEqual(Accepted ? 0 : 1, Panel.View == Owner)
	AssertFalse(Panel.Writing)
}
_PNL_Index := 0
for _PNL_Case in [[Map("saved", 1), true], [Map("pending", 1), true], [Map("saved", 1, "pending", "x"), true],
	[Map("saved", 0), false], [Map("pending", 0), false], [Map("saved", "1"), false], [Map("saved", 2), false],
	[Map("pending", 2), false], [Map(), false], [0, false], ["saved", false]] {
	_PNL_Index += 1
	Test("panel mutation: write result " . _PNL_Index . " is acknowledged only as a strict saved or pending receipt",
		_PNL_With.Bind(_PNL_ApplyResult.Bind(_PNL_Case[1], _PNL_Case[2])))
}

_PNL_ApplyRefused(Kind, World) {
	Owner := World.Owner()
	Panel := World.Panel
	switch Kind {
		case "stale receipt": World.Native.CurrentOk := false
		case "writing": Panel.Writing := true
		case "retired view": Panel.View := 0
	}
	AssertFalse(Panel._Apply(Owner, "alpha", Map("model", "m"), "m"), Kind)
	AssertEqual(0, World.Native.Applied.Length, Kind)
	AssertEqual(0, World.Direct.Length)
}
for _PNL_Kind in ["stale receipt", "writing", "retired view"]
	Test("panel mutation: a write is refused on " . _PNL_Kind, _PNL_With.Bind(_PNL_ApplyRefused.Bind(_PNL_Kind)))

_PNL_ApplyThrows(World) {
	Owner := World.Owner()
	World.Native.ApplyThrows := true
	AssertThrows(() => World.Panel._Apply(Owner, "alpha", Map("model", "m"), "m"))
	AssertFalse(World.Panel.Writing, "a failed write releases the writing flag")
}
Test("panel mutation: a failing write releases the writing flag", _PNL_With.Bind(_PNL_ApplyThrows))





; ==========================
; ==========================
; ======= 2/ Prompts =======
; ==========================
; ==========================

/** Answers the suite's InputBox stub and records what the panel asked. */
_PNL_Answer(State, Result, Value, Prompt, Title, Options, Default) {
	State.Push({Prompt: Prompt, Title: Title, Options: Options, Default: Default, Critical: A_IsCritical})
	return {Result: Result, Value: Value}
}

_PNL_Box(State, Text, Title, Options) {
	State.Push({Text: Text, Title: Title, Options: Options})
	return "OK"
}

/** Runs Body with answered dialogs; returns the input and message records. */
_PNL_WithDialogs(Result, Value, Body) {
	Inputs := [], Boxes := []
	TestInputBoxResponder(_PNL_Answer.Bind(Inputs, Result, Value))
	TestMsgBoxResponder(_PNL_Box.Bind(Boxes))
	try Accepted := Body.Call()
	finally {
		TestInputBoxResponder("")
		TestMsgBoxResponder("")
	}
	return {Accepted: Accepted, Inputs: Inputs, Boxes: Boxes}
}

_PNL_AddressAccepted(Typed, Stored, World) {
	Owner := World.Owner()
	Outcome := _PNL_WithDialogs("OK", Typed, () => _PNL_UnderCritical(() => World.Panel._Address(Owner, "alpha")))
	AssertTrue(Outcome.Accepted)
	AssertEqual(0, Outcome.Boxes.Length)
	AssertEqual(1, Outcome.Inputs.Length)
	Asked := Outcome.Inputs[1]
	AssertEqual("dialog.local_servers.address_prompt|Alpha|http://127.0.0.1:1111/v1", Asked.Prompt)
	AssertEqual(WindowTitle(t("menu.llm.local_servers.header")), Asked.Title)
	AssertEqual("w560 h160", Asked.Options)
	AssertEqual("http://127.0.0.1:4321/v1", Asked.Default, "the prompt starts from the current target")
	AssertEqual(0, Asked.Critical)
	Applied := World.Native.Applied[1]
	AssertEqual(1, Applied[2].Count)
	AssertEqual(Stored, Applied[2]["base_url"])
	AssertEqual("receipt-alpha", Applied[1])
	AssertEqual(1, World.Native.RescanCalls.Length, "a new address is swept")
	AssertTrue(HasMethod(World.Native.RescanCalls[1], "Call"))
}
for _PNL_Case in [["  http://host.example:8080/v1  ", "http://host.example:8080/v1"],
	["https://secure.example/v1", "https://secure.example/v1"], ["HTTP://Upper.example", "HTTP://Upper.example"],
	["", "http://127.0.0.1:1111/v1"], ["   ", "http://127.0.0.1:1111/v1"]]
	Test("panel mutation: address " . Trim(_PNL_Case[1]) . "[" . StrLen(_PNL_Case[1]) . "] is stored",
		_PNL_With.Bind(_PNL_AddressAccepted.Bind(_PNL_Case[1], _PNL_Case[2])))

_PNL_AddressInvalid(Typed, World) {
	Owner := World.Owner()
	Outcome := _PNL_WithDialogs("OK", Typed, () => World.Panel._Address(Owner, "alpha"))
	AssertFalse(Outcome.Accepted)
	AssertEqual(1, Outcome.Boxes.Length, "an invalid address is explained once")
	AssertEqual("llm.local_servers.invalid_address|http://127.0.0.1:1111/v1", Outcome.Boxes[1].Text)
	AssertEqual(WindowTitle("Alpha"), Outcome.Boxes[1].Title)
	AssertEqual("Iconx", Outcome.Boxes[1].Options)
	AssertEqual(0, World.Native.Applied.Length)
}
_PNL_Index := 0
for _PNL_Case in ["ftp://host/v1", "host.example/v1", "http://", "http://a b", "xhttp://host", "http://host" . Chr(1) . "x"] {
	_PNL_Index += 1
	Test("panel mutation: invalid address " . _PNL_Index . " is refused with a message",
		_PNL_With.Bind(_PNL_AddressInvalid.Bind(_PNL_Case)))
}

_PNL_AddressAbandoned(Kind, World) {
	Owner := World.Owner()
	Result := Kind == "cancelled" ? "Cancel" : "OK"
	switch Kind {
		case "stale before": World.Native.CurrentOk := false
		case "no target": World.Native.TargetResult := 0
		case "stale after target": World.Native.OnTarget := () => World.Native.ViewGeneration += 1
	}
	if Kind == "stale after prompt"
		TestAfter := () => World.Native.ViewGeneration += 1
	else
		TestAfter := 0
	Inputs := []
	TestInputBoxResponder(Answer)
	try Accepted := World.Panel._Address(Owner, "alpha")
	finally TestInputBoxResponder("")
	AssertFalse(Accepted, Kind)
	AssertEqual(Kind == "cancelled" || Kind == "stale after prompt" ? 1 : 0, Inputs.Length, Kind)
	AssertEqual(0, World.Native.Applied.Length)

	Answer(*) {
		Inputs.Push(1)
		if HasMethod(TestAfter, "Call")
			TestAfter.Call()
		return {Result: Result, Value: "http://new.example/v1"}
	}
}
for _PNL_Kind in ["cancelled", "stale before", "no target", "stale after target", "stale after prompt"]
	Test("panel mutation: the address prompt writes nothing when " . _PNL_Kind,
		_PNL_With.Bind(_PNL_AddressAbandoned.Bind(_PNL_Kind)))

_PNL_KeyAccepted(World) {
	Owner := World.Owner()
	Outcome := _PNL_WithDialogs("OK", "  secret key  ", () => _PNL_UnderCritical(() => World.Panel._Key(Owner, "alpha")))
	AssertTrue(Outcome.Accepted)
	Asked := Outcome.Inputs[1]
	AssertEqual("dialog.local_servers.key_prompt|Alpha", Asked.Prompt)
	AssertEqual(WindowTitle(t("menu.llm.local_servers.header")), Asked.Title)
	AssertEqual("Password w560 h160", Asked.Options, "the key is masked")
	AssertEqual("", Asked.Default)
	AssertEqual(0, Asked.Critical)
	AssertEqual("  secret key  ", World.Native.Applied[1][2]["token"], "the key is stored exactly as typed")
	AssertEqual(1, World.Native.Applied[1][2].Count)
	AssertEqual(1, World.Native.RescanCalls.Length)
}
Test("panel mutation: an entered key is stored exactly and swept", _PNL_With.Bind(_PNL_KeyAccepted))

_PNL_KeyAbandoned(Kind, World) {
	Owner := World.Owner()
	Result := Kind == "cancelled" ? "Cancel" : "OK"
	if Kind == "stale before"
		World.Native.CurrentOk := false
	Inputs := []
	TestInputBoxResponder(Answer)
	try Accepted := World.Panel._Key(Owner, "alpha")
	finally TestInputBoxResponder("")
	AssertFalse(Accepted, Kind)
	AssertEqual(Kind == "stale before" ? 0 : 1, Inputs.Length)
	AssertEqual(0, World.Native.Applied.Length)

	Answer(*) {
		Inputs.Push(1)
		if Kind == "stale after prompt"
			World.Native.ViewGeneration += 1
		return {Result: Result, Value: "key"}
	}
}
for _PNL_Kind in ["cancelled", "stale before", "stale after prompt"]
	Test("panel mutation: the key prompt writes nothing when " . _PNL_Kind,
		_PNL_With.Bind(_PNL_KeyAbandoned.Bind(_PNL_Kind)))

_PNL_PausedWrite(World) {
	Owner := World.Owner()
	Suspend(true)
	Outcome := _PNL_WithDialogs("OK", "k", () => World.Panel._Key(Owner, "alpha"))
	AssertTrue(Outcome.Accepted, "a pause does not block configuration")
	AssertEqual(0, World.Native.RescanCalls.Length, "but no sweep leaves a paused driver")
}
Test("panel mutation: a paused write sweeps nothing", _PNL_With.Bind(_PNL_PausedWrite))

_PNL_RenderedActions(World) {
	Owner := World.Owner()
	Rows := World.Panel._Render(World.Snapshot(), false, Owner)
	Alpha := _PNL_ServerRow(Rows)
	Alpha["items"][1]["action"].Call()
	AssertEqual("model-one", World.Native.Applied[1][2]["model"])
	Owner := World.Owner()
	Rows := World.Panel._Render(World.Snapshot(), false, Owner)
	Alpha := _PNL_ServerRow(Rows)
	Outcome := _PNL_WithDialogs("OK", "typed-key", () => Alpha["items"][5]["action"].Call())
	AssertContains(Outcome.Inputs[1].Options, "Password", "the key row opens the key prompt")
	AssertEqual("typed-key", World.Native.Applied[2][2]["token"])
	Owner := World.Owner()
	Alpha := _PNL_ServerRow(World.Panel._Render(World.Snapshot(), false, Owner))
	Outcome := _PNL_WithDialogs("OK", "http://menu.example/v1", () => Alpha["items"][4]["action"].Call())
	AssertEqual("http://menu.example/v1", World.Native.Applied[3][2]["base_url"], "the address row prompts an address")
	Owner := World.Owner()
	Rescans := World.Native.RescanCalls.Length
	_PNL_RescanRow(World.Panel._Render(World.Snapshot(), false, Owner))["action"].Call()
	AssertEqual(Rescans + 1, World.Native.RescanCalls.Length)
}
Test("panel mutation: each rendered row drives its own action on the rendered view",
	_PNL_With.Bind(_PNL_RenderedActions))





; =============================
; =============================
; ======= 3/ Rescan Row =======
; =============================
; =============================

_PNL_Rescan(Started, World) {
	Owner := World.Owner()
	World.Native.RescanResult := Started
	AssertEqual(Started, _PNL_UnderCritical(() => World.Panel._Rescan(Owner)))
	AssertEqual(1, World.Native.RescanCalls.Length)
	AssertEqual(0, World.Native.RescanCalls[1], "the menu rescan passes no observer")
	AssertEqual(Started ? 1 : 0, World.Direct.Length)
	if Started
		AssertEqual("local_servers_rescan", World.Direct[1])
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: an accepted rescan asks for a build", _PNL_With.Bind(_PNL_Rescan.Bind(true)))
Test("panel mutation: a refused rescan asks for none", _PNL_With.Bind(_PNL_Rescan.Bind(false)))

_PNL_RescanStaleView(World) {
	Owner := World.Owner()
	World.Panel.Writing := true
	AssertFalse(World.Panel._Rescan(Owner))
	AssertEqual(0, World.Native.RescanCalls.Length)
}
Test("panel mutation: a stale view starts no rescan", _PNL_With.Bind(_PNL_RescanStaleView))

_PNL_PausedRescan(World) {
	Sent := [], Shown := []
	Owner := World.Owner()
	World.Panel.Options["paused_send"] := (Text, Opts) => (Sent.Push(Text), true)
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push(Message), 1))
		; The notice is folded when the same one was shown moments ago.
		Sleep(TimingsGet("ui", "paused_refusal_repeat_ms") + 100)
		Suspend(true)
		AssertFalse(World.Panel._Rescan(Owner))
		AssertEqual(0, World.Native.RescanCalls.Length)
		AssertTrue(World.Logged("The local server rescan was refused while paused.") != "")
		AssertEqual(1, Sent.Length, "the refusal is told through the panel's sender")
		AssertEqual(t("notify.paused_refused"), Sent[1])
		AssertEqual(0, Shown.Length)
		Sleep(TimingsGet("ui", "paused_refusal_repeat_ms") + 100)
	} finally NotifierSetDisplaySink(Saved)
}
Test("panel mutation: a paused rescan is refused aloud", _PNL_With.Bind(_PNL_PausedRescan))





; ===============================
; ===============================
; ======= 4/ Sweep Report =======
; ===============================
; ===============================

_PNL_ReportSetup(World, Status := "up") {
	World.Native.Receipts["alpha"] := {name: "report-receipt"}
	World.Native.ResultOf["alpha"] := _PNL_Verdict(Status)
}

_PNL_Report(Status, Body, Icon, World) {
	_PNL_ReportSetup(World, Status)
	AssertTrue(_PNL_UnderCritical(() => World.Panel._ReportSweep("alpha", false)))
	AssertEqual(1, World.Notices.Length)
	AssertEqual(Body, World.Notices[1][1])
	AssertEqual("Alpha", World.Notices[1][2])
	AssertEqual(Icon, World.Notices[1][3])
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a found server is reported with its model count",
	_PNL_With.Bind(_PNL_Report.Bind("up", "llm.local_servers.found_body|2", "Iconi")))
Test("panel mutation: a server needing a key is reported as such",
	_PNL_With.Bind(_PNL_Report.Bind("needs_key", "menu.llm.local_servers.needs_key|Alpha", "Icon!")))
Test("panel mutation: a silent server is reported as not found at its host",
	_PNL_With.Bind(_PNL_Report.Bind("down", "menu.llm.local_servers.none|127.0.0.1:1111", "Icon!")))

_PNL_ReportFingerprinted(World) {
	_PNL_ReportSetup(World)
	World.Native.ResultOf["alpha"]["server"] := "beta"
	AssertTrue(World.Panel._ReportSweep("alpha", false))
	AssertEqual("Beta", World.Notices[1][2], "the report names the server that answered")
}
Test("panel mutation: the report names the fingerprinted server", _PNL_With.Bind(_PNL_ReportFingerprinted))

_PNL_ReportRefused(Kind, World) {
	_PNL_ReportSetup(World)
	Panel := World.Panel
	Id := "alpha"
	switch Kind {
		case "paused": Suspend(true)
		case "writing": Panel.Writing := true
		case "admission": World.Source.Admitted := false
		case "unknown server": Id := "gamma"
		case "no source": World.Source.CaptureOk := false
		case "no receipt": World.Native.Receipts.Delete("alpha")
		case "no verdict": World.Native.ResultOf.Delete("alpha")
		case "source before": World.Source.CurrentAnswers := [false, true, true, true]
		case "source after receipt": World.Source.CurrentAnswers := [true, false, true, true]
		case "stale receipt": World.Native.CurrentOk := false
		case "stale after format": World.OnFormat := () => World.Native.ViewGeneration += 1
	}
	AssertFalse(Panel._ReportSweep(Id, false), Kind)
	AssertEqual(0, World.Notices.Length, Kind)
	switch Kind {
		case "paused", "writing", "admission", "unknown server":
			AssertEqual(0, World.Source.CaptureCalls, Kind . " captures nothing")
		case "no source", "no receipt":
			AssertEqual(0, World.Source.CurrentCalls, Kind)
		case "no verdict", "source before", "source after receipt", "stale receipt":
			AssertEqual(0, World.Formats.Length, Kind . " formats nothing")
	}
}
for _PNL_Kind in ["paused", "writing", "admission", "unknown server", "no source", "no receipt", "no verdict",
	"source before", "source after receipt", "stale receipt", "stale after format"]
	Test("panel mutation: no report on " . _PNL_Kind, _PNL_With.Bind(_PNL_ReportRefused.Bind(_PNL_Kind)))

_PNL_ReportCurrentGenerations(World) {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	; Every fence away from its fixture default: a stamp must read them, not assume them.
	_PNL_AdvanceGenerations(World)
	_PNL_ReportSetup(World)
	AssertTrue(World.Panel._ReportSweep("alpha", false))
	AssertEqual(1, World.Notices.Length)
}
Test("panel mutation: a report is stamped with the generations current at that time",
	_PNL_With.Bind(_PNL_ReportCurrentGenerations))

_PNL_ReportStamp(Kind, World) {
	_PNL_ReportSetup(World)
	World.Native.OnResult := Change
	AssertFalse(World.Panel._ReportSweep("alpha", false), Kind)
	AssertEqual(0, World.Formats.Length, Kind . " is refused before formatting")

	Change() {
		global _LLM_Menu_ApiPrivateAuthorityGeneration
		switch Kind {
			case "generation": World.Panel.Generation += 1
			case "view": World.Native.ViewGeneration += 1
			case "models": World.Native.ModelGeneration += 1
			case "configuration": World.Native.ConfigurationGeneration += 1
			case "cache": World.Native.Cache := {name: "replacement"}
			case "rescan": World.Native.RescanGeneration += 1
			case "controller": World.Native.Controller.Generation += 1
			case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration += 1
			case "epoch": World.State["generation"] += 1
			case "shutdown attempt": World.State["attempt"] := 1
			case "closed": World.Native.Closed := true
			case "writing": World.Panel.Writing := true
			case "suspended": Suspend(true)
		}
	}
}
for _PNL_Kind in ["generation", "view", "models", "configuration", "cache", "rescan", "controller", "authority",
	"epoch", "shutdown attempt", "closed", "writing", "suspended"]
	Test("panel mutation: a report is dropped when " . _PNL_Kind . " changes after its stamp",
		_PNL_With.Bind(_PNL_ReportStamp.Bind(_PNL_Kind)))

_PNL_ReportFormatType(World) {
	_PNL_ReportSetup(World)
	World.FormatReturn := 5
	Failure := 0
	try World.Panel._ReportSweep("alpha", false)
	catch as Err
		Failure := Err
	AssertTrue(Failure is TypeError)
	AssertEqual("Local server report formatting must return text.", Failure.Message)
	AssertEqual(0, World.Notices.Length)
}
Test("panel mutation: a report body that is not text is refused", _PNL_With.Bind(_PNL_ReportFormatType))

_PNL_ReportThroughNotifier(Status, Level, World) {
	global _NotifierDisplaySink
	_PNL_ReportSetup(World, Status)
	World.Panel.Options.Delete("notify")
	Shown := []
	Saved := _NotifierDisplaySink
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push([Message, Title, Flag, A_IsCritical]), 1))
		AssertTrue(World.Panel._ReportSweep("alpha", false))
	} finally NotifierSetDisplaySink(Saved)
	AssertEqual(1, Shown.Length)
	AssertEqual("Alpha", Shown[1][2])
	AssertEqual(_NotifierKindToFlag(Level), Shown[1][3], "the level, with its sound")
	AssertTrue(Shown[1][4] != 0, "production publication is claimed atomically")
}
Test("panel mutation: a found server is notified as information with sound",
	_PNL_With.Bind(_PNL_ReportThroughNotifier.Bind("up", "info")))
Test("panel mutation: a missing server is notified as a warning with sound",
	_PNL_With.Bind(_PNL_ReportThroughNotifier.Bind("down", "warning")))
