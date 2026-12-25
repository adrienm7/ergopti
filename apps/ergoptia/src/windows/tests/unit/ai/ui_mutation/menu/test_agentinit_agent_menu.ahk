; tests/unit/ai/ui_mutation/test_agentinit_agent_menu.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: agent submenu
; DESCRIPTION:
; Behaviour of the tray agent submenu: its System rows, apps row, command
; handlers and excluded-applications picker.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Captures every log line while Body runs, at DEBUG, then restores the logger.
_AIA_CaptureLog(Body) {
	global LOGGER_MIN_LEVEL, _LOGGER_DEDUP_KEY
	Saved := _TLOG_CaptureLoggerState()
	Lines := []
	try {
		LOGGER_MIN_LEVEL := "DEBUG"
		_LoggerRefreshFastFlags()
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Lines)
	} finally {
		LoggerClearTestSink()
		_TLOG_RestoreLoggerState(Saved)
	}
}

_AIA_CountLines(Lines, Needle) {
	Count := 0
	for Line in Lines {
		if InStr(Line, Needle, true)
			Count += 1
	}
	return Count
}

; Every backend a system offers, in menu order, with the caption its row shows.
_AIA_ExpectedChoices(Key) {
	global LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER
	Expected := [{Value: "local", Caption: t("llm.vision.local_backend"),
		Label: "local — " . t("llm.vision.local_backend")}]
	for Id in LLM_API_PROVIDER_ORDER {
		if (Key == "agent_system2" && !LLM_RemoteFormatServes(LLM_API_PROVIDERS[Id]["Format"], "chat"))
			continue
		Label := LLM_API_PROVIDERS[Id]["Label"]
		Expected.Push({Value: Id, Caption: Label, Label: Label})
	}
	return Expected
}

_AIA_SystemCaption(Key, Backend) {
	return StrReplace(t("menu.agent." . (Key == "agent_system1" ? "system1" : "system2")), "{1}", Backend)
}

_AIA_ModelCaption(Model) {
	return StrReplace(t("menu.agent.model"), "{1}", Model)
}





; ==============================
; ==============================
; ======= 2/ System rows =======
; ==============================
; ==============================

_AIA_SystemRowChoices(Key) {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, LLM_API_PROVIDERS
		Expected := _AIA_ExpectedChoices(Key)
		Cerebras := LLM_API_PROVIDERS["cerebras"]
		Row := _LLM_Agent_SystemRow(Key)
		AssertEqual(_AIA_SystemCaption(Key, Cerebras["Label"]), Row["label"],
			"the group is captioned with the current backend")
		Items := Row["items"]
		AssertEqual(Expected.Length + 3, Items.Length, "Off, every backend, a separator and the model")
		AssertEqual(t("menu.agent.off"), Items[1]["label"])
		AssertFalse(Items[1].Get("checked", false), "Off is unchecked while a backend runs")
		AssertFalse(Items[1].Get("disabled", false), "Off stays usable")
		for Index, Choice in Expected {
			Item := Items[Index + 1]
			AssertEqual(Choice.Label, Item["label"])
			AssertEqual(Choice.Value == "cerebras" ? 1 : 0, Item["checked"] ? 1 : 0, Choice.Value)
		}
		AssertTrue(Items[Items.Length - 1].Get("separator", false))
		ModelRow := Items[Items.Length]
		AssertEqual(_AIA_ModelCaption(Cerebras["DefaultModel"]), ModelRow["label"])
		AssertFalse(ModelRow.Get("disabled", false), "a chosen backend has an editable model")
		; Each row's command stores its own backend on its own system only.
		Other := Key == "agent_system1" ? "agent_system2" : "agent_system1"
		for Index, Choice in Expected {
			_LLM_Menu[Key] := "zzz"
			Items[Index + 1]["action"].Call()
			AssertEqual(Choice.Value, _LLM_Menu[Key])
			AssertEqual("cerebras", _LLM_Menu[Other])
		}
		Items[1]["action"].Call()
		AssertEqual("", _LLM_Menu[Key], "the Off row switches this system off")
		AssertEqual("cerebras", _LLM_Menu[Other])
		_LLM_Menu[Key] := "cerebras"
		Fx.PromptAnswers.Push(Map("ok", true, "value", "from-row"))
		ModelRow["action"].Call()
		AssertEqual("cerebras|from-row", _LLM_Menu[Key], "the model row edits this system")
		AssertEqual("cerebras", _LLM_Menu[Other])
	}
}
Test("agentinit: System 1 offers every backend with its own command", _AIA_SystemRowChoices.Bind("agent_system1"))
Test("agentinit: System 2 offers only chat backends with their own command",
	_AIA_SystemRowChoices.Bind("agent_system2"))

_AIA_SystemRowLocal() {
	_LAG_Run(_LAG_Menu("action", "local", "local|qwen-x"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		Config := LLM_Agent_Config()
		Row := _LLM_Agent_SystemRow("agent_system1")
		AssertEqual(_AIA_SystemCaption("agent_system1", t("llm.vision.local_backend")), Row["label"],
			"the caption of the local server carries no id prefix")
		Items := Row["items"]
		AssertTrue(Items[2]["checked"])
		AssertEqual(_AIA_ModelCaption(Config["default_models"]["local"]), Items[Items.Length]["label"])
		Items := _LLM_Agent_SystemRow("agent_system2")["items"]
		AssertEqual(_AIA_ModelCaption("qwen-x"), Items[Items.Length]["label"], "an explicit model is shown")
	}
}
Test("agentinit: the local backend shows its plain name and its default or explicit model", _AIA_SystemRowLocal)

_AIA_SystemRowOff(Value) {
	_LAG_Run(_LAG_Menu("action", Value, "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		Row := _LLM_Agent_SystemRow("agent_system1")
		AssertEqual(_AIA_SystemCaption("agent_system1", t("menu.agent.off")), Row["label"])
		Items := Row["items"]
		AssertTrue(Items[1]["checked"], "Off is checked")
		Loop Items.Length - 3
			AssertFalse(Items[A_Index + 1]["checked"], "no backend is checked")
		ModelRow := Items[Items.Length]
		AssertTrue(ModelRow.Get("disabled", false), "without a backend there is no model to edit")
		AssertEqual(_AIA_ModelCaption(""), ModelRow["label"])
		AssertEqual(1, _LLM_Agent_MenuSystemIsOff("agent_system1") ? 1 : 0)
		AssertEqual(0, _LLM_Agent_MenuSystemIsOff("agent_system2") ? 1 : 0)
	}
}
Test("agentinit: an empty System setting reads as Off with no model", _AIA_SystemRowOff.Bind(""))
Test("agentinit: an invalid System setting reads as Off with no model", _AIA_SystemRowOff.Bind("Bad Backend!"))

; A refused Off or model declaration leaves a captioned group with no children.
_AIA_SystemRowRefusedDeclarations() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global LLM_API_PROVIDERS
		Root := _MR_GetManifestRoot()
		OffSection := Root["agent_system_controls"]
		ModelSection := Root["agent_system_model_controls"]
		try {
			Root["agent_system_controls"] := []
			Row := _LLM_Agent_SystemRow("agent_system1")
			AssertEqual(_AIA_SystemCaption("agent_system1", t("menu.agent.off")), Row["label"])
			AssertEqual(0, Row["items"].Length)
			Root["agent_system_controls"] := OffSection
			Root["agent_system_model_controls"] := []
			Row := _LLM_Agent_SystemRow("agent_system2")
			AssertEqual(_AIA_SystemCaption("agent_system2", LLM_API_PROVIDERS["cerebras"]["Label"]), Row["label"],
				"the current backend still captions the refused group")
			AssertEqual(0, Row["items"].Length)
		} finally {
			Root["agent_system_controls"] := OffSection
			Root["agent_system_model_controls"] := ModelSection
		}
	}
}
Test("agentinit: a refused Off or model declaration empties the System group", _AIA_SystemRowRefusedDeclarations)

_AIA_SystemFrame() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		Children := [Map("label", "child")]
		for Key in ["agent_system1", "agent_system2"] {
			Frame := _LLM_Agent_MenuSystemFrame(Key, "Caption " . Key, Children)
			AssertEqual(_AIA_SystemCaption(Key, "Caption " . Key), Frame["label"])
			AssertTrue(Frame["items"] == Children)
			Provided := _LLM_Agent_MenuSystemRows(Key)
			AssertEqual(1, Provided.Length)
			AssertEqual(_LLM_Agent_SystemRow(Key)["label"], Provided[1]["label"])
		}
		AssertEqual(0, _LLM_Agent_MenuSystemFrame("agent_system3", "x", Children), "an unknown system is refused")
		Root := _MR_GetManifestRoot()
		Section := Root["agent_linux_system1_frame"]
		try {
			Root["agent_linux_system1_frame"] := [Section[1], Section[1]]
			AssertEqual(0, _LLM_Agent_MenuSystemFrame("agent_system1", "x", Children),
				"two declared frames are refused")
			Root["agent_linux_system1_frame"] := []
			AssertEqual(0, _LLM_Agent_MenuSystemFrame("agent_system1", "x", Children))
			AssertEqual(0, _LLM_Agent_MenuSystemRows("agent_system1").Length,
				"a refused frame provides no row")
			AssertEqual(1, _LLM_Agent_MenuSystemRows("agent_system2").Length, "the other system is independent")
		} finally {
			Root["agent_linux_system1_frame"] := Section
		}
	}
}
Test("agentinit: System frames accept exactly their own single declaration", _AIA_SystemFrame)





; =======================================
; =======================================
; ======= 3/ Submenu and apps row =======
; =======================================
; =======================================

_AIA_MenuModeRowIsEnabledAndRoutes() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _MenuDispatchCallbacks
		Built := LLM_Agent_MenuBuild()
		Owned := [Built]
		try {
			State := DllCall("GetMenuState", "ptr", Built.Handle, "uint", 0, "uint", 0x400, "uint")
			AssertEqual(0, State & 0x3, "the mode submenu is not greyed")
			Mode := _LAG_NativeModeRow(Owned)
			AssertEqual(StrReplace(t("menu.agent.mode_title"), "{1}", t("menu.agent.mode_action")), Mode["label"])
			Mode["items"][3]["action"].Call()
			AssertEqual("auto", _LLM_Menu["agent_mode"], "the automatic row sets the mode through its owner")
		} finally {
			for Item in Owned
				_CTC_ReleaseMenu(Item)
		}
	}
}
Test("agentinit: the mode submenu is enabled and sets the chosen mode", _AIA_MenuModeRowIsEnabledAndRoutes)

_AIA_AppsRowAndPicker() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Shown := []
		_LLM_Menu["agent_disabled_apps"] := ["a.exe", "b.exe", "c.exe"]
		Scope := _APDL_SetPort(AppPicker_Show, (This, Opts) => Shown.Push(Opts))
		try {
			Row := _LLM_Agent_AppsRow()
			AssertEqual(StrReplace(t("menu.agent.disabled_apps"), "{1}", 3), Row["label"])
			Row["action"].Call()
		} finally {
			_APDL_RestorePort(Scope)
		}
		AssertEqual(1, Shown.Length)
		Opts := Shown[1]
		AssertEqual("agent:disabled_apps", Opts["owner"])
		AssertEqual(1, Opts["durable"] ? 1 : 0, "the picker asks for a durable receipt")
		AssertEqual(StrReplace(t("menu.agent.disabled_apps"), "{1}", 3), Opts["title"])
		AssertEqual(t("dialog.llm.exclude_prompt"), Opts["prompt"])
		AssertEqual(t("dialog.llm.exclude_ok"), Opts["ok_label"])
		AssertTrue(Opts["initial"] == _LLM_Menu["agent_disabled_apps"])
		AssertTrue(Opts["on_save"] == LLM_Agent_OnAppPickerSave)
	}
}
Test("agentinit: the apps row counts the excluded apps and opens the picker on them", _AIA_AppsRowAndPicker)

class _AIA_AppList extends Array {
}

; A state map that shadows the setting reader's Call while it is being read.
class _AIA_ShadowingMap extends Map {
	Has(Key) {
		if Key == "agent_disabled_apps" && this.HasOwnProp("Armed")
			Object.Prototype.DefineProp.Call(LLM_Agent_Setting, "Call", {Call: (*) => []})
		return super.Has(Key)
	}
}

_AIA_DisabledAppsCount() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "cerebras"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		_LLM_Menu["agent_disabled_apps"] := []
		AssertTrue(_LLM_Agent_MenuDisabledAppsCount() == "0", "an empty list counts zero, as a string")
		_LLM_Menu["agent_disabled_apps"] := ["a.exe", "b.exe"]
		Count := _LLM_Agent_MenuDisabledAppsCount()
		AssertEqual("String", Type(Count))
		AssertEqual("2", Count)
		_LLM_Menu["agent_disabled_apps"] := Map("a.exe", true)
		AssertEqual(0, _LLM_Agent_MenuDisabledAppsCount(), "a non-array state is refused")
		_LLM_Menu["agent_disabled_apps"] := _AIA_AppList("a.exe")
		AssertEqual(0, _LLM_Agent_MenuDisabledAppsCount(), "an array subclass is refused")
		Decorated := ["a.exe"]
		Decorated.Extra := true
		_LLM_Menu["agent_disabled_apps"] := Decorated
		AssertEqual(0, _LLM_Agent_MenuDisabledAppsCount(), "an array with own properties is refused")
		_LLM_Menu["agent_disabled_apps"] := ["a.exe"]
		Reads := []
		Scope := _APDL_SetPort(LLM_Agent_Setting, (This, Key) => (Reads.Push(Key), ["x.exe"]))
		try AssertEqual(0, _LLM_Agent_MenuDisabledAppsCount(), "a replaced setting reader is refused")
		finally _APDL_RestorePort(Scope)
		AssertEqual(0, Reads.Length, "a replaced reader is never invoked")
		Saved := _LLM_Menu
		Shadowing := _AIA_ShadowingMap()
		for Key, Value in Saved
			Shadowing[Key] := Value
		Shadowing.Armed := true
		try {
			_LLM_Menu := Shadowing
			AssertEqual(0, _LLM_Agent_MenuDisabledAppsCount(),
				"a reader replaced during the read is refused")
		} finally {
			_LLM_Menu := Saved
			if Object.Prototype.HasOwnProp.Call(LLM_Agent_Setting, "Call")
				Object.Prototype.DeleteProp.Call(LLM_Agent_Setting, "Call")
		}
		AssertEqual("1", _LLM_Agent_MenuDisabledAppsCount(), "the repaired reader counts again")
	}
}
Test("agentinit: the excluded-app count accepts only a plain array from the genuine reader", _AIA_DisabledAppsCount)





; ===========================
; ===========================
; ======= 4/ Handlers =======
; ===========================
; ===========================

_AIA_SetBackend() {
	_LAG_Run(_LAG_Menu("action", "cerebras|keep-me", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		_AIA_CaptureLog(_Run.Bind(Fx))
		_Run(Fx, Log) {
			global _LLM_Menu, _LLM_Agent_CommitFn
			AssertEqual(0, _LLM_Agent_MenuSetBackend("agent_system1", "cerebras") ? 1 : 0,
				"the chosen backend again changes nothing")
			AssertEqual("cerebras|keep-me", _LLM_Menu["agent_system1"], "its model is kept")
			AssertEqual(0, Fx.Commits.Length)
			Commit := _LLM_Agent_CommitFn
			try {
				_LLM_Agent_CommitFn := (*) => false
				AssertEqual(0, _LLM_Agent_MenuSetBackend("agent_system1", "local") ? 1 : 0)
				AssertEqual(0, _AIA_CountLines(Log, "AI agent agent_system1 set to"),
					"a refused commit is not announced")
			} finally {
				_LLM_Agent_CommitFn := Commit
			}
			AssertEqual(1, _LLM_Agent_MenuSetBackend("agent_system1", "local") ? 1 : 0)
			AssertEqual("local", _LLM_Menu["agent_system1"])
			AssertEqual(1, _AIA_CountLines(Log, "AI agent agent_system1 set to 'local'."))
			AssertEqual(1, _LLM_Agent_MenuSetBackend("agent_system1", "") ? 1 : 0)
			AssertEqual(1, _AIA_CountLines(Log, "AI agent agent_system1 set to 'off'."))
			AssertEqual(0, _LLM_Agent_MenuSetBackend("agent_system1", "") ? 1 : 0, "already off")
			AssertEqual(2, Fx.Commits.Length)
		}
	}
}
Test("agentinit: choosing a backend commits once and announces only a real change", _AIA_SetBackend)

_AIA_PromptModelInvalidSetting() {
	_LAG_Run(_LAG_Menu("action", "", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		AssertEqual(0, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
		AssertEqual(0, Fx.Prompts.Length, "without a backend there is nothing to ask")
		AssertEqual(0, Fx.Commits.Length)
	}
}
Test("agentinit: the model prompt stays closed while the system is off", _AIA_PromptModelInvalidSetting)

_AIA_PromptModel() {
	_LAG_Run(_LAG_Menu("action", "cerebras|m1", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, LLM_API_PROVIDERS
		Label := LLM_API_PROVIDERS["cerebras"]["Label"]
		Fx.PromptAnswers.Push(Map("ok", false, "value", "other"))
		AssertEqual(0, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0, "a cancelled prompt")
		AssertEqual(1, Fx.Prompts.Length)
		AssertEqual(t("menu.agent.title"), Fx.Prompts[1]["title"])
		AssertEqual(StrReplace(t("dialog.agent.model_prompt"), "{1}", Label), Fx.Prompts[1]["text"])
		AssertEqual("m1", Fx.Prompts[1]["default"])
		AssertEqual("cerebras|m1", _LLM_Menu["agent_system1"])
		Fx.PromptAnswers.Push(Map("ok", true, "value", "  m1  "))
		AssertEqual(0, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0, "the same model is no change")
		AssertEqual(0, Fx.Commits.Length)
		Fx.PromptAnswers.Push(Map("ok", true, "value", "  m2  "))
		AssertEqual(1, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
		AssertEqual("cerebras|m2", _LLM_Menu["agent_system1"], "the answer is trimmed")
		Fx.PromptAnswers.Push(Map("ok", true, "value", "   "))
		AssertEqual(1, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
		AssertEqual("cerebras", _LLM_Menu["agent_system1"], "an empty answer keeps the default model")
		Fx.PromptAnswers.Push(Map("ok", true, "value", ""))
		AssertEqual(0, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
		AssertEqual("", Fx.Prompts[Fx.Prompts.Length]["default"], "no explicit model, no default")
		AssertEqual(2, Fx.Commits.Length)
		AssertEqual("local", _LLM_Menu["agent_system2"])
	}
}
Test("agentinit: the model prompt trims, keeps the default on empty and skips no-ops", _AIA_PromptModel)

_AIA_PromptModelRefusedName() {
	_LAG_Run(_LAG_Menu("action", "cerebras|m1", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		_AIA_CaptureLog(_Run.Bind(Fx))
		_Run(Fx, Log) {
			global _LLM_Menu
			Fx.PromptAnswers.Push(Map("ok", true, "value", "bad|name"))
			AssertEqual(0, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
			AssertEqual("cerebras|m1", _LLM_Menu["agent_system1"])
			AssertEqual(0, Fx.Commits.Length)
			AssertEqual(t("dialog.gestures.param_err_llm_vision"), _LPP_PendingNotice())
			AssertEqual(1, _AIA_CountLines(Log, "AI agent agent_system1: the model name was refused."))
		}
	}
}
Test("agentinit: a refused model name warns, notifies and stores nothing", _AIA_PromptModelRefusedName)

_AIA_PromptModelNative() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Agent_PromptFn
		Asked := []
		Saved := _LLM_Agent_PromptFn
		Scope := _APDL_SetPort(_LLM_Agent_NativePrompt,
			(This, Title, Text, Default) => (Asked.Push(Title), Map("ok", true, "value", "native-model")))
		try {
			_LLM_Agent_PromptFn := 0
			AssertEqual(1, _LLM_Agent_MenuPromptModel("agent_system1") ? 1 : 0)
		} finally {
			_APDL_RestorePort(Scope)
			_LLM_Agent_PromptFn := Saved
		}
		AssertEqual(1, Asked.Length, "production asks through the native prompt")
		AssertEqual("cerebras|native-model", _LLM_Menu["agent_system1"])
	}
}
Test("agentinit: without an injected prompt the native dialog is asked", _AIA_PromptModelNative)





; ==================================
; ==================================
; ======= 5/ App picker save =======
; ==================================
; ==================================

_AIA_Receipt(Durable := true, Base := unset) {
	Receipt := AppPicker_IssueReceipt("agent:disabled_apps", IsSet(Base) ? Base : [])
	if Durable
		Receipt["durable_mode"] := true
	return Receipt
}

_AIA_ApplySelectionRefusals() {
	_LAG_Run(_LAG_Menu("action", "cerebras", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Receipt := _AIA_Receipt(false)
		Candidate := Map("agent_disabled_apps", [])
		AssertEqual(0, _LLM_Agent_ApplyPickerSelection(["a.exe"], Receipt, "candidate") ? 1 : 0)
		AssertEqual(0, _LLM_Agent_ApplyPickerSelection("a.exe", Receipt, Candidate) ? 1 : 0)
		AssertEqual("open", Receipt["state"], "a malformed call claims nothing")
		AssertEqual(0, Candidate["agent_disabled_apps"].Length)
		AssertEqual(0, _LLM_Agent_ApplyPickerSelection([Map()], Receipt, Candidate) ? 1 : 0,
			"a selection that cannot be normalized is refused")
		AssertEqual(0, Candidate["agent_disabled_apps"].Length)
		; The candidate's own list is the live one, not the published setting.
		Receipt := _AIA_Receipt(false, ["own.exe"])
		Candidate := Map("agent_disabled_apps", ["own.exe"])
		AssertEqual(1, _LLM_Agent_ApplyPickerSelection(["b.exe"], Receipt, Candidate) ? 1 : 0)
		AssertEqual("b.exe", Candidate["agent_disabled_apps"][1])
		AssertEqual("claimed", Receipt["state"])
		; A candidate without the list compares against the published setting.
		_LLM_Menu["agent_disabled_apps"] := ["live.exe"]
		Receipt := _AIA_Receipt(false, ["live.exe"])
		Candidate := Map()
		AssertEqual(1, _LLM_Agent_ApplyPickerSelection(["c.exe"], Receipt, Candidate) ? 1 : 0)
		AssertEqual(1, Candidate["agent_disabled_apps"].Length)
		AssertEqual("c.exe", Candidate["agent_disabled_apps"][1])
	}
}
Test("agentinit: the picker mutation refuses malformed or stale selections", _AIA_ApplySelectionRefusals)

; The injected commit port: its answer decides the result and the outcome.
_AIA_SaveInjected(Answer, Durable, Expected) {
	_LAG_Run(_LAG_Menu("action", "cerebras", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_CommitFn
		Calls := []
		Receipt := _AIA_Receipt(Durable)
		Commit(Context, Mutate, Apply) {
			Candidate := Map("agent_disabled_apps", [])
			Calls.Push({Context: Context, Status: Durable ? Receipt["durable_result"]["status"] : "",
				Mutated: Mutate.Call(Candidate), Applied: Apply.Call(Candidate), Candidate: Candidate})
			return Answer
		}
		Saved := _LLM_Agent_CommitFn
		try {
			_LLM_Agent_CommitFn := Commit
			Result := LLM_Agent_OnAppPickerSave(["Slack.EXE"], Receipt)
		} finally {
			_LLM_Agent_CommitFn := Saved
		}
		AssertEqual(Expected, Result ? 1 : 0)
		AssertEqual(Expected, Fx.Rebuilds, "the tray is rebuilt only after a committed save")
		AssertEqual(1, Calls.Length)
		AssertEqual("the AI agent excluded applications", Calls[1].Context)
		AssertEqual(1, Calls[1].Mutated ? 1 : 0)
		AssertEqual(1, Calls[1].Applied ? 1 : 0)
		AssertEqual("slack.exe", Calls[1].Candidate["agent_disabled_apps"][1])
		if !Durable {
			AssertFalse(Receipt.Has("durable_result"), "a plain receipt records no outcome")
			return
		}
		AssertEqual("unknown", Calls[1].Status, "the outcome is unknown while a custom port runs")
		Outcome := Receipt["durable_result"]
		AssertEqual(Expected ? "committed" : "unknown", Outcome["status"])
		AssertEqual(Expected, Outcome["committed"] ? 1 : 0)
		AssertEqual(Expected, Outcome["applied"] ? 1 : 0)
	}
}
Test("agentinit: an injected commit answering 1 commits a durable save", _AIA_SaveInjected.Bind(1, true, 1))
Test("agentinit: an injected commit answering 0 refuses the save", _AIA_SaveInjected.Bind(0, true, 0))
Test("agentinit: an injected commit answering the string 1 is no witness", _AIA_SaveInjected.Bind("1", true, 0))
Test("agentinit: an injected commit answering 2 is no witness", _AIA_SaveInjected.Bind(2, true, 0))
Test("agentinit: a plain receipt saves through the injected commit", _AIA_SaveInjected.Bind(1, false, 1))

_AIA_SaveThroughMenuTransaction(Answer, Durable, Expected) {
	_LAG_Run(_LAG_Menu("action", "cerebras", "local"), _LTN_Screen(""), _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_CommitFn
		Calls := []
		Receipt := _AIA_Receipt(Durable)
		Saved := _LLM_Agent_CommitFn
		Scope := _APDL_SetPort(LLM_Menu_CommitMutation, (This, Args*) => (Calls.Push(Args), Answer))
		try {
			_LLM_Agent_CommitFn := 0
			Result := LLM_Agent_OnAppPickerSave(["x.exe"], Receipt)
		} finally {
			_APDL_RestorePort(Scope)
			_LLM_Agent_CommitFn := Saved
		}
		AssertEqual(Expected, Result ? 1 : 0)
		AssertEqual(Expected, Fx.Rebuilds)
		AssertEqual(1, Calls.Length)
		Args := Calls[1]
		AssertEqual(11, Args.Length)
		AssertEqual("the AI agent excluded applications", Args[1])
		Candidate := Map("agent_disabled_apps", [])
		AssertEqual(1, Args[2].Call(Candidate) ? 1 : 0)
		AssertEqual("x.exe", Candidate["agent_disabled_apps"][1])
		AssertEqual(1, Args[3].Call(Candidate) ? 1 : 0)
		Loop 7
			AssertEqual(0, Args[A_Index + 3], "the writer ports keep their defaults")
		if Durable {
			AssertTrue(Args[11] == Receipt["durable_result"], "the writer owns the durable outcome")
			AssertEqual("not_started", Args[11]["status"])
		} else
			AssertEqual(0, Args[11])
	}
}
Test("agentinit: a durable save hands its outcome to the menu transaction",
	_AIA_SaveThroughMenuTransaction.Bind(1, true, 1))
Test("agentinit: a plain save passes no outcome to the menu transaction",
	_AIA_SaveThroughMenuTransaction.Bind(1, false, 1))
Test("agentinit: a refused menu transaction fails the save",
	_AIA_SaveThroughMenuTransaction.Bind(0, false, 0))
