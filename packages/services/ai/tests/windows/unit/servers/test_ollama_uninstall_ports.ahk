; tests/unit/ai/servers/test_ollama_uninstall_ports.ahk

; ==============================================================================
; MODULE: Managed Ollama Uninstall Ports
; DESCRIPTION:
; The uninstall sequence answered late, twice or not at all, then the shipped
; ports and menu action in a private child whose daemon, model client, dialogs
; and notifier are recording stand-ins. Nothing real is stopped or removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Sequence Answers =======
; ===================================
; ===================================

/** Ports that record each step and keep its answer for the case to give. */
class _LOUN_Ports {
	__New(Busy := false) {
		this.Events := [], this.Answers := [], this.Results := []
		this.Map := Map("busy", () => (this.Events.Push("busy"), Busy),
			"delete_models", (Done) => this.Step("models", Done), "stop", (Done) => this.Step("stop", Done),
			"remove_files", (Models, Done) => this.Step("files " . Models, Done))
	}
	Step(Name, Done) {
		this.Events.Push(Name)
		this.Answers.Push(Done)
		return "not the sequence's answer"
	}
	Run(RemoveModels) {
		return LLM_OllamaUninstallRun(RemoveModels, this.Map, (Result) => this.Results.Push(Result))
	}
	Told() {
		Text := ""
		for Result in this.Results
			Text .= Result["ok"] . " '" . Result["step"] . "' " . Result["message"] . " " . _OllamaUninstallJoin(Result["steps"])
				. " " . Result.Count . ";"
		return Text
	}
}

_LOUN_LateAnswers() {
	P := _LOUN_Ports()
	AssertEqual(true, P.Run(true), "a step that answers later leaves the sequence running")
	AssertEqual("busy,models", _OllamaUninstallJoin(P.Events), "the daemon is stopped only once the models are gone")
	AssertEqual(true, P.Answers[1].Call(true))
	AssertEqual("busy,models,stop", _OllamaUninstallJoin(P.Events))
	AssertEqual(false, P.Answers[1].Call(true), "a second answer of one step is ignored")
	AssertEqual(false, P.Answers[1].Call(false))
	AssertEqual("busy,models,stop", _OllamaUninstallJoin(P.Events))
	AssertEqual(true, P.Answers[2].Call(true))
	AssertEqual("busy,models,stop,files 1", _OllamaUninstallJoin(P.Events))
	AssertEqual("", P.Told(), "nothing is told before the last step")
	AssertEqual(true, P.Answers[3].Call(true))
	AssertEqual("1 '' ollama.uninstall.done_models models,stop,files 4;", P.Told())
	for Answer in P.Answers
		AssertEqual(false, Answer.Call(false), "an answer after the end is ignored")
	AssertEqual(1, P.Results.Length, "the outcome is told once")
	P := _LOUN_Ports()
	AssertEqual(true, P.Run(false))
	AssertEqual("busy,stop", _OllamaUninstallJoin(P.Events), "kept models are never deleted")
	P.Answers[1].Call(true)
	P.Answers[2].Call(true)
	AssertEqual("busy,stop,files 0", _OllamaUninstallJoin(P.Events))
	AssertEqual("1 '' ollama.uninstall.done stop,files 4;", P.Told())
}
Test("managed Ollama uninstall: late answers advance one step each (ollama-uninstall-order)", _LOUN_LateAnswers)

_LOUN_Refusals() {
	for Answer in [false, 0, "1", 1.0, 2, "true", ""] {
		for Row in [[1, "models", "ollama.uninstall.reason_models", "models"], [2, "stop", "ollama.uninstall.reason_stop", "models,stop"],
				[3, "files", "ollama.uninstall.reason_files", "models,stop,files"]] {
			P := _LOUN_Ports()
			P.Run(true)
			loop Row[1] - 1
				P.Answers[A_Index].Call(true)
			AssertEqual(false, P.Answers[Row[1]].Call(Answer), "only a Boolean success advances")
			AssertEqual("0 '" . Row[2] . "' " . Row[3] . " " . Row[4] . " 4;", P.Told())
			AssertEqual(Row[1], P.Answers.Length, "nothing runs after a refusal")
			AssertEqual(false, P.Answers[Row[1]].Call(true), "a refusal is final")
			AssertEqual(1, P.Results.Length)
		}
	}
	P := _LOUN_Ports(true)
	AssertEqual(false, P.Run(true), "a busy installation refuses")
	AssertEqual("busy", _OllamaUninstallJoin(P.Events))
	AssertEqual("0 'busy' ollama.uninstall.reason_busy  4;", P.Told())
	P := _LOUN_Ports()
	for Name in ["delete_models", "stop", "remove_files"]
		P.Map[Name] := (Values*) => Values[Values.Length].Call(true)
	AssertEqual(true, P.Run(true), "steps that answer at once end the sequence at once")
	P.Map["stop"] := (Done) => Done.Call(false)
	P.Run(false)
	AssertEqual("1 '' ollama.uninstall.done_models models,stop,files 4;0 'stop' ollama.uninstall.reason_stop stop 4;", P.Told())
}
Test("managed Ollama uninstall: the first refusal ends it and names its step (ollama-uninstall-order)", _LOUN_Refusals)

_LOUN_StepThrows() {
	for Row in [["delete_models", "models", 0], ["stop", "stop", 1], ["remove_files", "files", 2]] {
		P := _LOUN_Ports()
		Port := P.Map[Row[1]]
		P.Map[Row[1]] := (Values*) => _LOUN_Fail(Port, Values)
		Caught := 0
		try {
			P.Run(true)
			loop Row[3]
				P.Answers[A_Index].Call(true)
		} catch OSError as Err
			Caught := Err
		AssertTrue(IsObject(Caught), Row[2] . ": the failure is not hidden")
		AssertEqual("step failed", Caught.Message)
		AssertEqual("0 '" . Row[2] . "'", SubStr(P.Told(), 1, StrLen(Row[2]) + 4), "and the outcome names the step")
		AssertEqual(false, P.Answers[Row[3] + 1].Call(true), "the failed step's late answer is ignored")
		AssertEqual(1, P.Results.Length)
	}
}
Test("managed Ollama uninstall: a step that throws ends the sequence (ollama-uninstall-order)", _LOUN_StepThrows)

_LOUN_Fail(Port, Values) {
	Port.Call(Values*)
	throw OSError("step failed")
}

_LOUN_RunRefused() {
	Good := _LOUN_Ports().Map, Told := (*) => 0
	Expect(Body, Message) {
		Caught := 0
		try Body.Call()
		catch Any as Err
			Caught := Err
		AssertTrue(Caught is TypeError, Message)
		AssertEqual(Message, Caught.Message)
	}
	for Value in ["1", 2, -1, 1.0, "", {}]
		Expect(LLM_OllamaUninstallRun.Bind(Value, Good, Told), "The uninstall needs a Boolean model choice.")
	Expect(() => LLM_OllamaUninstallRun(true, {}, Told), "The uninstall needs its ports and its callback.")
	Expect(() => LLM_OllamaUninstallRun(true, Good, 0), "The uninstall needs its ports and its callback.")
	Expect(() => LLM_OllamaUninstallRun(false, Good, {}), "The uninstall needs its ports and its callback.")
	for Name in ["busy", "delete_models", "stop", "remove_files"]
		for Value in ["absent", 0, "", {}] {
			P := _LOUN_Ports()
			if Value == "absent"
				P.Map.Delete(Name)
			else
				P.Map[Name] := Value
			Expect(() => P.Run(false), "The uninstall is missing its " . Name . " port.")
			AssertEqual(0, P.Events.Length + P.Results.Length, "an incomplete uninstall asks nothing")
		}
	AssertEqual("models,stop,files", _OllamaUninstallJoin(LLM_OllamaUninstallPlan(true)))
	AssertEqual("stop,files", _OllamaUninstallJoin(LLM_OllamaUninstallPlan(false)))
}
Test("managed Ollama uninstall: a malformed request is refused by name (ollama-uninstall-order)", _LOUN_RunRefused)





; ================================
; ================================
; ======= 2/ Private Child =======
; ================================
; ================================

_LOCH_Complete(State, Code, Output, ErrorText) {
	State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
	State.Calls += 1
}

; What a child would load of Owner: its text and that of the files it includes.
_LOCH_Loaded(Owner) {
	SplitPath(Owner, , &Folder)
	Text := FileRead(Owner, "UTF-8"), Loaded := Text
	for Line in StrSplit(Text, "`n", "`r") {
		if !RegExMatch(Line, "^#Include ([^*<%].*)$", &Found)
			continue
		Path := Found[1] ~= "^\w:" ? Found[1] : Folder . "\" . Found[1]
		if FileExist(Path)
			Loaded .= "`n" . FileRead(Path, "UTF-8")
	}
	return Loaded
}

/**
 * Runs one production module with a fixture's stand-ins in a private child, once
 * for all its cases. The report is kept while the module stays the same: a
 * report of another version would answer for code that never ran.
 * @param {String} Symbol A function of the production module, its file below the driver, or a full path.
 * @param {String} Body The fixture below tests\fixtures\ai.
 * @param {String} Leading Source placed before the module.
 * @returns {Map} Each case's name and its "" or failure.
 */
_LOCH_Report(Symbol, Body, Leading := "") {
	global _DriverDir
	static Reports := Map()
	; The AI-off port repeats the runtime's names, so the census leaves it out: it is named by its file.
	Owner := Symbol ~= "^\w:\\" ? Symbol : Symbol ~= "\.ahk$" ? _DriverDir . "\" . Symbol : _DriverProductionFileForSymbol(Symbol)
	Loaded := Owner != "" ? _LOCH_Loaded(Owner) : ""
	if Reports.Has(Body) && StrCompare(Reports[Body]["loaded"], Loaded, true) == 0
		return Reports[Body]["report"]
	Fixtures := _DriverDir . "\tests\fixtures\ai\"
	AssertTrue(Owner != "" && FileExist(Fixtures . Body) != "", "the child needs its module and fixture: " . Body)
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, Off`n" . Leading
		. "#Include " . Fixtures . "ollama_case_child.ahk`n#Include " . Owner . "`n#Include " . Fixtures . Body . "`n"
	Directory := A_Temp . "\ergopti_ollama_cases_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	FSCreateDirectoryExclusiveStrict(Directory)
	; Named in full: the temporary folder of a long user name is a short one (RUNNER~1).
	Loop Files, Directory, "D"
		Directory := A_LoopFileFullPath
	State := {Code: -1, Output: "", ErrorText: "", Calls: 0}
	Handle := 0
	PreviousCritical := Critical("Off")
	try {
		AssertTrue(FSWriteCreateDurable(Directory . "\subject.ahk", Chr(0xFEFF) . Source) != 0)
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8", Directory . "\subject.ahk", Directory],
			_LOCH_Complete.Bind(State))
		AssertTrue(Handle.start(), "the private child starts")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
	} finally {
		Retired := IsObject(Handle) ? Handle.terminate() : 1
		Critical(PreviousCritical)
		if Retired == 1
			DirDelete(Directory, true)
	}
	AssertTrue(Retired == 1, "the private child is retired")
	Report := Map("", State.Code . " " . State.ErrorText . State.Output)
	for Line in StrSplit(State.Output, "`n", "`r")
		if RegExMatch(Line, "^(PASS|FAIL) (\S+)(?: :: (.*))?$", &Match)
			Report[Match[2]] := Match[1] == "PASS" ? "" : "failed: " . Match[3]
	Reports[Body] := Map("loaded", Loaded, "report", Report)
	return Report
}

; A module changed between two cases runs again, and says what it does now.
_LOCH_KeepsNoOldReport() {
	Folder := A_Temp . "\ai_graph_again_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	FSCreateDirectoryExclusiveStrict(Folder)
	try {
		Module := Folder . "\graph.ahk", Part := Folder . "\part.ahk"
		FileAppend("#Include part.ahk`nAiGraph_IsOff() => PartAnswer()`n", Module, "UTF-8")
		Told := []
		for Answer in ["true", "true", "false"] {
			if FileExist(Part)
				FileDelete(Part)
			FileAppend("PartAnswer() => " . Answer . "`n", Part, "UTF-8")
			Told.Push(_LOCH_Report(Module, "ai_graph_start_body.ahk"))
		}
		AssertEqual(ObjPtr(Told[1]), ObjPtr(Told[2]), "the same files run once")
		AssertFalse(ObjPtr(Told[2]) == ObjPtr(Told[3]), "an included file that changed runs again")
	} finally DirDelete(Folder, true)
}
Test("private child cases: a report never outlives the files it ran", _LOCH_KeepsNoOldReport)

/** The child ran this case to its end without a failure. */
_LOCH_Verdict(Name, Symbol, Body, Leading := "") {
	Report := _LOCH_Report(Symbol, Body, Leading)
	AssertTrue(Report.Has(Name), "the child reports " . Name . ": " . Report[""])
	AssertEqual("", Report[Name], Name)
	AssertEqual("0", SubStr(Report[""], 1, 1), "the child ends normally")
}

for _LOUN_Row in [["present", "a published runtime is found by its version folder"], ["linked", "a linked managed folder is refused"], ["busy", "a running download is busy"],
	["models", "every listed model is deleted in order"], ["stop", "only a settled cancellation stops"],
	["files", "the app's managed folder is removed"], ["menu", "the menu asks, runs and tells the outcome"]]
	Test("managed Ollama uninstall: " . _LOUN_Row[2] . " (ollama-uninstall-ports)",
		_LOCH_Verdict.Bind(_LOUN_Row[1], "LLM_OllamaUninstallRun", "ollama_uninstall_ports_body.ahk"))
