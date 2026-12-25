; tests/unit/hotstrings/engine/template/test_expansion_flow.ahk

; ==============================================================================
; MODULE: Hotstring Template Expansion Order (Windows)
; DESCRIPTION:
; A fired template entry (expansion.ahk) against fake ports, in the order of
; packages/features/hotstrings/docs/hotstring-templates.md: the secure-field gate before any source;
; the prefetch and the render before anything is typed; a refusal types
; nothing, keeps the trigger, logs one warning, shows the translated notice and
; types back an end key the expansion held; a change of input cancels; the
; counters are committed only after the last operation succeeded. The matcher
; hands a template spec to this run instead of typing its Replacement. In a
; browser the erase reads the field's inline completion first, as a plain
; replacement does (inline_completion.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; A fake source that records its use.
_TEF_Source(Log, Name, Result, Argument, Request, Answer) {
	Log.Push("source:" . Name)
	Answer.Call(Result)
}

_TEF_Ports(Log, Sources := 0) {
	Sink(IsPrivate, Capture, Generation) {
		Log.Private := IsPrivate
		return Map(
			"burst", (Keys) => (Log.Push("burst:" . Keys), true),
			"paste", (Text, Done) => (Log.Push("paste:" . Text), Done.Call(true, "")),
			"notify", (Text) => true,
			"beep", () => true,
			"open", (Url) => (Log.Push("open:" . Url), true),
			"workflow", (Id) => (Log.Push("workflow:" . Id), Log.WorkflowOk),
			"after", (Ms, Fn) => Fn.Call(),
			"current", () => true)
	}
	return Map(
		"deadline_ms", 1500, "poll_ms", 15,
		"now_ms", () => Log.Clock,
		"arm", (Fn, Ms) => (Log.Armed.Push(Fn), () => 0),
		"capture", () => (Log.Push("capture"), Map()),
		"same", (Capture) => Log.Same,
		"secure", () => (Log.Push("secure"), Log.Secure),
		"sources", (Sources is Map) ? Sources : Map(),
		"now", () => Map("year", 2026, "month", 12, "day", 3, "hour", 9, "min", 5, "sec", 0),
		"timestamp", () => 1796115907,
		"language", () => "en",
		"secure_random", (Low, High) => Low,
		"uuid", () => "123e4567-e89b-42d3-a456-426614174000",
		"random", (Low, High) => Low,
		"counter", (Name) => Log.Counter,
		"commit", (Commits) => (Log.Push("commit:" . Commits.Length), true),
		"reset", () => Log.Push("reset"),
		"sink", Sink,
		"inline", (Erase, Proceed) => false,
		"paste_text", () => false,
		"insertion_rule", () => InsertionPolicyRule("ordinary.exe"),
		"notice", (Text) => Log.Push("notice:" . Text),
		"translate", (Key) => "[" . Key . "] %1",
		"retype", (Text) => Log.Push("retype:" . Text))
}

_TEF_Log() {
	Log := []
	Log.Clock := 0, Log.Same := true, Log.Secure := false, Log.Counter := 1, Log.WorkflowOk := true
	Log.Armed := []
	Log.Private := ""
	return Log
}

_TEF_Join(Log) {
	Out := ""
	for Line in Log
		Out .= (A_Index > 1 ? "|" : "") . Line
	return Out
}

_TEF_Start(Template, Log, Ports, Held := "") {
	Expansion := HsTplExpansion(HsTplAdmitEntry(Template, 1, false), Map("erase", 4, "tail", " ", "held", Held,
		"private", false), Ports)
	Expansion.Run()
	return Expansion
}

_TEF_SuccessOrder() {
	Log := _TEF_Log()
	Sources := Map("clipboard", _TEF_Source.Bind(Log, "clipboard", Map("value", "ID42")))
	Expansion := _TEF_Start("N°{counter:inv} {clipboard}", Log, _TEF_Ports(Log, Sources))
	AssertEqual("capture|secure|source:clipboard|reset|burst:{Backspace 4}N°1 ID42 |commit:1", _TEF_Join(Log),
		"gate, prefetch, render, then the erasure and the text in one burst, then the counter")
	AssertEqual("done", Expansion.Outcome, "the run succeeds")
	AssertTrue(Log.Private, "a template that read a desktop value is private for the statistics")
}
Test("hotstring template expansion: gate, prefetch, render, output, then commit (template-expansion)",
	_TEF_SuccessOrder)

_TEF_RandomResult() {
	Compiled := HsTplAdmitEntry("one", 1, false, , Map("alternatives", ["two {clipboard}", "three"], "pick", "random"))
	Value := "ready"
	Type() {
		Log := _TEF_Log()
		Sources := Map("clipboard", (Argument, Request, Answer) => Answer.Call(Map("value", Value)))
		Expansion := HsTplExpansion(Compiled, Map("erase", 4, "tail", "", "held", "", "private", false),
			_TEF_Ports(Log, Sources))
		Expansion.Run()
		return [Expansion.Outcome, _TEF_Join(Log)]
	}
	; The random source answers its lower bound: the first result that is not the last.
	AssertTrue(InStr(Type()[2], "burst:{Backspace 4}one|") > 0, "the first draw")
	Value := ""
	AssertEqual("refused:empty_value", Type()[1], "the drawn result is refused as any template")
	Value := "ready"
	AssertTrue(InStr(Type()[2], "burst:{Backspace 4}two ready|") > 0, "a refused draw was not remembered")
	AssertTrue(InStr(Type()[2], "burst:{Backspace 4}one|") > 0, "never the same twice in a row")
}
Test("hotstring template expansion: one of several results, never the same twice in a row (template-expansion)",
	_TEF_RandomResult)

_TEF_PasswordIsPrivate() {
	Log := _TEF_Log()
	Expansion := _TEF_Start("{password:8}", Log, _TEF_Ports(Log))
	AssertEqual("done", Expansion.Outcome, "a password is typed")
	AssertTrue(Log.Private, "a drawn password is private for the statistics, though no desktop value is read")
	Log := _TEF_Log()
	_TEF_Start("{short_id}", Log, _TEF_Ports(Log))
	AssertFalse(Log.Private, "an identifier is not a secret")
	Log := _TEF_Log()
	Ports := _TEF_Ports(Log)
	Ports["secure_random"] := (Low, High) => ""
	Expansion := _TEF_Start("{password}", Log, Ports)
	AssertEqual("refused:provider_unavailable", Expansion.Outcome, "a silent generator types nothing")
}
Test("hotstring template expansion: a password is private and never comes from a weaker generator (template-expansion)",
	_TEF_PasswordIsPrivate)

_TEF_SecureFieldFirst() {
	Log := _TEF_Log()
	Log.Secure := true
	Sources := Map("clipboard", _TEF_Source.Bind(Log, "clipboard", Map("value", "x")))
	Ports := _TEF_Ports(Log, Sources)
	Expansion := _TEF_Start("{clipboard}", Log, Ports, "`n")
	AssertEqual(1, Log.Armed.Length, "an unclassified field is asked again within the deadline")
	Log.Clock := 2000
	Log.Armed[1].Call()
	AssertEqual("capture|secure|secure|notice:[hotstring_template.refusal.secure_field] |retype:`n", _TEF_Join(Log),
		"no source is read, nothing is erased, the notice is shown and the held end key typed back")
	AssertEqual("refused:secure_field", Expansion.Outcome, "the gate refuses")
	Log := _TEF_Log()
	Log.Secure := true
	Ports := _TEF_Ports(Log, Sources)
	_TEF_Start("{clipboard}", Log, Ports)
	Log.Secure := false
	Log.Armed[1].Call()
	AssertTrue(InStr(_TEF_Join(Log), "burst:{Backspace 4}x") > 0, "once the probe clears the field the template runs")
}
Test("hotstring template expansion: the secure-field gate comes before any source (template-expansion)",
	_TEF_SecureFieldFirst)

_TEF_RenderRefusalKeepsTheTrigger() {
	Log := _TEF_Log()
	Sources := Map("clipboard", _TEF_Source.Bind(Log, "clipboard", Map("value", "")))
	Expansion := _TEF_Start("<{clipboard}>{counter:inv}", Log, _TEF_Ports(Log, Sources))
	AssertEqual("capture|secure|source:clipboard|notice:[hotstring_template.refusal.empty_value] clipboard",
		_TEF_Join(Log), "an empty value types nothing, commits nothing, and names the variable in the notice")
	AssertEqual("refused:empty_value", Expansion.Outcome, "the render refuses")
	Log := _TEF_Log()
	Sources := Map("url", _TEF_Source.Bind(Log, "url", Map("reason", "no_browser_url")))
	Expansion := _TEF_Start("{url}", Log, _TEF_Ports(Log, Sources))
	AssertEqual("refused:no_browser_url", Expansion.Outcome, "a provider's honest reason is the refusal")
	Log := _TEF_Log()
	_HUI_With([[HsTplRender, (*) => Map("ok", false, "reason", "output_too_long")]], () => _TEF_Start("long", Log, _TEF_Ports(Log)))
	AssertContains(_TEF_Join(Log) . "|", "|notice:[hotstring_template.refusal.output_too_long] |", "a refusal of the whole text names no variable")
}
Test("hotstring template expansion: a refusal leaves the trigger and commits nothing (template-expansion)",
	_TEF_RenderRefusalKeepsTheTrigger)

_TEF_FailureCommitsNothing() {
	Log := _TEF_Log()
	Log.WorkflowOk := false
	Expansion := _TEF_Start("{counter:n}{workflow:wf_1}after", Log, _TEF_Ports(Log))
	AssertEqual("capture|secure|reset|burst:{Backspace 4}1|workflow:wf_1", _TEF_Join(Log),
		"the text before the failing operation stays typed, nothing after it")
	AssertEqual("failed", Expansion.Outcome, "the run fails")
	AssertFalse(InStr(_TEF_Join(Log), "commit") > 0, "and no counter is committed")
}
Test("hotstring template expansion: a failure in the middle commits no counter (template-expansion)",
	_TEF_FailureCommitsNothing)

_TEF_InputChangeCancels() {
	Log := _TEF_Log()
	Log.Same := false
	Expansion := _TEF_Start("{date}", Log, _TEF_Ports(Log))
	AssertEqual("capture", _TEF_Join(Log), "a key or a focus change before the output: nothing is typed")
	AssertEqual("cancelled", Expansion.Outcome, "the run is cancelled")
}
Test("hotstring template expansion: a change of input before the output cancels (template-expansion)",
	_TEF_InputChangeCancels)

_TEF_DispatchHandsTheSpecOver() {
	global _HsTplPortsOverride, HSE_TypoNbspStripped
	Log := _TEF_Log()
	Ports := _TEF_Ports(Log)
	Ports["arm"] := (Fn, Ms) => (Log.Push("armed"), Log.Armed.Push(Fn), () => 0)
	PreviousPorts := _HsTplPortsOverride
	PreviousNbsp := HSE_TypoNbspStripped
	_HsTplPortsOverride := Ports
	HSE_TypoNbspStripped := false
	try {
		Spec := {Trigger: "ab", Replacement: "{date}", EntryTemplate: HsTplAdmitEntry("{date:YYYY}", 1, false)}
		Verdict := HsTplDispatch(Spec, " ", false, true)
		AssertTrue((Verdict is Map) && Verdict.Has("Pending"), "the matcher's callback only schedules the run")
		AssertEqual("armed", _TEF_Join(Log), "nothing is typed or read in the key callback")
		Log.Armed[1].Call()
		AssertEqual("armed|capture|secure|reset|burst:{Backspace 3}2026 |commit:0", _TEF_Join(Log),
			"the trigger and its end character are erased, the end character typed after the text")
		Log := _TEF_Log()
		Ports := _TEF_Ports(Log)
		_HsTplPortsOverride := Ports
		Verdict := HsTplDispatch(Spec, "`n", false, false)
		Log.Armed[1].Call()
		AssertEqual("capture|secure|reset|burst:{Backspace 2}2026`n|commit:0", _TEF_Join(Log),
			"a held Enter is not on screen: only the trigger is erased, Enter follows the text")
		Log := _TEF_Log()
		_HsTplPortsOverride := _TEF_Ports(Log)
		HSE_TypoNbspStripped := true
		HsTplDispatch(Spec, "!", false, true)
		Log.Armed[1].Call()
		AssertContains(_TEF_Join(Log), "burst:{Backspace 4}2026{!}|", "the no-break space before the trigger goes too")
	} finally {
		_HsTplPortsOverride := PreviousPorts
		HSE_TypoNbspStripped := PreviousNbsp
	}
	Source := _DriverFuncBody("HSE_DispatchMatch")
	AssertTrue(Source != "", "HSE_DispatchMatch must exist")
	Gate := InStr(Source, "_HSE_PrepareDispatchDecision(")
	Hand := InStr(Source, "HsTplDispatch(Spec")
	AssertTrue(Gate > 0 && Hand > Gate, "the matcher decides a template entry like any entry, then hands it over")
	AssertTrue(Hand < InStr(Source, "_HSE_PlanCascade("), "before any cascade or typing")
}
Test("hotstring template expansion: the matcher schedules the run and types nothing itself (template-expansion)",
	_TEF_DispatchHandsTheSpecOver)

; The inline completion ports of a browser whose address bar selected Selected
; characters; the answer arrives on the next call of Log.Answer.
_TEF_InlinePorts(Log, Selected) {
	return Map(
		"ready", () => true,
		"ask", (Host, OnAnswer) => (Log.Push("ask:" . Host["Exe"]), Log.Answer := () => OnAnswer.Call(Selected, "ok"), true),
		"control_class", () => "Chrome_WidgetWin_1",
		"run", (Fn) => Fn.Call())
}

_TEF_InlineCompletionErase() {
	Log := _TEF_Log()
	Host := Map("Exe", "chrome.exe", "Hwnd", 0, "Title", "")
	Ports := _TEF_Ports(Log)
	Ports["inline"] := (Erase, Proceed) => _HsTplInlineCompletion(Erase, Proceed, Host)
	HSE_InlineCompletionConfigure(_TEF_InlinePorts(Log, 7))
	try {
		Expansion := _TEF_Start("salut {date:YYYY}", Log, Ports)
		AssertEqual("capture|secure|ask:chrome.exe", _TEF_Join(Log),
			"the selection is read before anything is erased")
		Log.Answer.Call()
		AssertEqual("capture|secure|ask:chrome.exe|reset|burst:{Backspace 5}salut 2026 |commit:0", _TEF_Join(Log),
			"one more Backspace clears the address bar's completion, so nothing of the trigger is left")
		AssertEqual("done", Expansion.Outcome, "the run succeeds")
		Log := _TEF_Log()
		Ports := _TEF_Ports(Log)
		Ports["inline"] := (Erase, Proceed) => _HsTplInlineCompletion(Erase, Proceed, Host)
		HSE_InlineCompletionConfigure(_TEF_InlinePorts(Log, 0))
		_TEF_Start("{date:YYYY}", Log, Ports)
		Log.Answer.Call()
		AssertEqual("capture|secure|ask:chrome.exe|reset|burst:{Backspace 4}2026 |commit:0", _TEF_Join(Log),
			"a field with nothing selected keeps the exact count")
		Log := _TEF_Log()
		Ports := _TEF_Ports(Log)
		Ports["inline"] := (Erase, Proceed) => _HsTplInlineCompletion(Erase, Proceed,
			Map("Exe", "notepad++.exe", "Hwnd", 0, "Title", ""))
		HSE_InlineCompletionConfigure(_TEF_InlinePorts(Log, 7))
		_TEF_Start("{date:YYYY}", Log, Ports)
		AssertEqual("capture|secure|reset|burst:{Backspace 4}2026 |commit:0", _TEF_Join(Log),
			"another application is not asked and types at once")
		Log := _TEF_Log()
		Ports := _TEF_Ports(Log)
		Ports["inline"] := (Erase, Proceed) => _HsTplInlineCompletion(Erase, Proceed, Host)
		HSE_InlineCompletionConfigure(_TEF_InlinePorts(Log, 7))
		Expansion := _TEF_Start("{date:YYYY}", Log, Ports)
		Log.Same := false
		Log.Answer.Call()
		AssertEqual("cancelled", Expansion.Outcome, "a key typed while the selection is read cancels the run")
		AssertFalse(InStr(_TEF_Join(Log), "burst") > 0, "and nothing is typed")
	} finally {
		HSE_InlineCompletionConfigure(0)
	}
	AssertTrue(HsTplDefaultPorts()["inline"] == _HsTplInlineCompletion,
		"the driver's template run reads the inline completion")
}
Test("hotstring template expansion: a browser's inline completion is cleared before the erase (inline-completion-erase)",
	_TEF_InlineCompletionErase)
