; tests/unit/hotstrings/engine/template/output/test_operations_in_order.ahk

; ==============================================================================
; MODULE: Template Operations In Order
; DESCRIPTION:
; How the operations of a template reach the application in front: what is typed
; in one go, where a text is pasted, how a line breaks there, and what stops it.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Plan =======
; =======================
; =======================

_TOO_Rule(Fields := 0) {
	Rule := Map("id", "test", "paste_above", -1, "line_breaks", "text", "typed_break", "enter", "paced", false)
	if Fields is Map
		for Name, Value in Fields
			Rule[Name] := Value
	return Rule
}

_TOO_Show(Operations) {
	Text := ""
	for Operation in Operations {
		Text .= Text == "" ? "" : " | "
		for Name, Value in Operation
			Text .= Name . "=" . Value
	}
	return Text
}

_TOO_Plan() {
	LineBreak := Map("key", "enter", "line_break", true)
	Planned(Fields, Operations) => _TOO_Show(HsTplPlanOperations(Operations, _TOO_Rule(Fields)))
	AssertExact("text=a | key=ctrl+b | text=c", Planned(0, [Map("text", "a"), Map("key", "ctrl+b"), Map("text", "c")]))
	AssertExact("text=ab", Planned(0, [Map("text", "a"), Map("text", "b")]), "texts side by side are one")
	AssertExact("text=a | key=enter", Planned(0, [Map("text", "a"), LineBreak]), "a last line break is Enter")
	AssertExact("paste=a`r`nb", Planned(0, [Map("text", "a"), LineBreak, Map("text", "b")]), "a break between two texts is pasted")
	for Chord, Key in Map("enter", "enter", "shift_enter", "shift+enter", "alt_enter", "alt+enter", "ctrl_enter", "ctrl+enter")
		AssertExact("key=" . Key . " | wait=5", Planned(Map("line_breaks", "soft", "typed_break", Chord), [LineBreak, Map("wait", 5)]), "how a line breaks there")
	AssertExact("text=a | key=enter | text=b", Planned(Map("line_breaks", "enter"), [Map("text", "a"), LineBreak, Map("text", "b")]))
	AssertExact("paste=abc | paste=x", Planned(Map("paste_above", 2), [Map("text", "abc"), Map("paste", "x")]), "a long text is pasted")
	AssertExact("text=ab", Planned(Map("paste_above", 2), [Map("text", "ab")]))
	AssertExact("notify=n | beep=1 | open=u | workflow=w | send=k | after=xcursor=1", Planned(0, [Map("notify", "n"), Map("beep", 1), Map("open", "u"), Map("workflow", "w"), Map("send", "k"), Map("cursor", 1, "after", "x")]), "the others are left as they are")
	AssertExact("", Planned(0, []))
}
Test("template output: a text is typed or pasted, a line breaks as the application wants (template-operations-order)", _TOO_Plan)





; ======================
; ======================
; ======= 2/ Run =======
; ======================
; ======================

; Runs operations; the sink answers yes unless Answers says otherwise, and each
; call, log line and end is noted.
_TOO_Run(Operations, Options := 0, Answers := 0) {
	Calls := []
	Note := (Name) => (Args*) => (Calls.Push(Name . ":" . _HUI_Join(Args)), Answers is Map && Answers.Has(Name) ? Answers[Name] : true)
	Held := { Calls: Calls, Go: 0, Run: 0 }
	Later := (Name) => (What, Next) => (Calls.Push(Name . ":" . What), Held.Go := Next)
	Given := Map("sink", Map("burst", Note("type"), "paste", Later("paste"), "notify", Note("notify"), "beep", Note("beep"), "open", Note("open"), "workflow", Note("workflow"), "after", Later("wait"), "current", () => !(Answers is Map && Answers.Has("gone"))), "finished", Note("end"))
	if Options is Map
		for Name, Value in Options
			Given[Name] := Value
	Logs := [[LoggerError, Note("error")], [LoggerWarn, Note("warn")]]
	_HUI_With(Logs, () => Held.Run := HsTplRun(Operations, Given).Start())
	Held.Resume := (Args*) => _HUI_With(Logs, () => Held.Go.Call(Args*))
	Held.Text := () => _HUI_Join(Calls, " / ")
	return Held
}

_TOO_Segments() {
	_TXP_AssertAll("the run", (Which) => _TOO_Cases()[Which], [[1, "type:ab / end:1||2"], [2, "type:{Backspace 2}a{+}^{b}{Left 1}. / end:1||5"], [3, "type:{Backspace 1}a / end:1||1"], [4, "type:a. / end:1||1"], [5, "type:a / end:1||2"], [6, "end:1||0"], [7, "type:<ctrl+b> / end:1||1"], [8, "type:. / end:1||0"], [9, "type:{Backspace 1} / notify:n / end:1||1"], [10, "type:^b / end:1||1"]])
}

_TOO_Cases() {
	A := Map("text", "a")
	return [_TOO_Run([A, Map("text", "b")]).Text.Call(), _TOO_Run([A, Map("text", "+"), Map("key", "ctrl+b"), Map("cursor", true, "after", "é"), Map("send", ".")], Map("erase", 2, "tail", "z")).Text.Call(),
		_TOO_Run([A], Map("erase", 1)).Text.Call(), _TOO_Run([A], Map("tail", ".")).Text.Call(), _TOO_Run([A, Map("cursor", true)], Map("tail", ".")).Text.Call(), _TOO_Run([]).Text.Call(),
		_TOO_Run([Map("key", "ctrl+b")], Map("sink", Map("burst", (*) => true))).Run.Ended ? _TOO_Chord() : "not ended", _TOO_Run([], Map("tail", ".")).Text.Call(), _TOO_Run([Map("notify", "n")], Map("erase", 1, "tail", ".")).Text.Call(), _TOO_Run([Map("send", "^b")]).Text.Call()]
}

; The sink may press the chords its own way.
_TOO_Chord() {
	Calls := []
	HsTplRun([Map("key", "ctrl+b")], Map("sink", Map("burst", (Keys) => (Calls.Push("type:" . Keys), true), "chord", (Chord) => "<" . Chord . ">"), "finished", (Args*) => Calls.Push("end:" . _HUI_Join(Args)))).Start()
	return _HUI_Join(Calls, " / ")
}
Test("template output: what is typed in one go, and the end character (template-operations-order)", _TOO_Segments)

_TOO_Waits() {
	Paused := _TOO_Run([Map("text", "a"), Map("wait", 5), Map("text", "b")], Map("erase", 1, "tail", "."))
	AssertExact("type:{Backspace 1}a / wait:5", Paused.Text.Call())
	Paused.Resume.Call()
	AssertExact("type:{Backspace 1}a / wait:5 / type:b / end:1||3", Paused.Text.Call(), "one erasure, and no end character after a wait")
	Paused.Resume.Call()
	AssertExact("type:{Backspace 1}a / wait:5 / type:b / end:1||3", Paused.Text.Call(), "a second answer is ignored")
	Pasted := _TOO_Run([Map("paste", "p"), Map("text", "b")])
	AssertExact("paste:p", Pasted.Text.Call(), "nothing to type before it")
	Pasted.Resume.Call(true, "")
	AssertExact("paste:p / type:b / end:1||2", Pasted.Text.Call())
	Refused := _TOO_Run([Map("text", "a"), Map("paste", "p"), Map("text", "b")])
	Refused.Resume.Call(false, "why")
	AssertExact("type:a / paste:p / error:HsTemplate|Template operation {1} failed: {2}.|2|the paste failed / end:0|the paste failed|2", Refused.Text.Call())
	Refused.Resume.Call(false, "why")
	AssertExact(5, StrSplit(Refused.Text.Call(), " / ").Length + 1, "a run ends once")
	Gone := _TOO_Run([Map("wait", 5), Map("text", "b")], , Map("gone", true))
	Gone.Resume.Call()
	AssertExact("wait:5 / warn:HsTemplate|A template was cancelled while waiting (operation {1}).|1 / error:HsTemplate|Template operation {1} failed: {2}.|1|cancelled / end:0|cancelled|1", Gone.Text.Call())
	Pasting := _TOO_Run([Map("text", "a"), Map("text", "b")], Map("paste_text", true, "tail", "."))
	Pasting.Resume.Call(true), Pasting.Resume.Call(true)
	AssertExact("paste:a / paste:b / type:. / end:1||2", Pasting.Text.Call(), "where a text must be pasted")
}
Test("template output: a wait or a paste holds the rest, once (template-operations-order)", _TOO_Waits)

_TOO_Failures() {
	Stopped := (Index, Why) => "error:HsTemplate|Template operation {1} failed: {2}.|" . Index . "|" . Why . " / end:0|" . Why . "|" . Index
	A := Map("text", "a")
	for Row in [["type:a / " . Stopped(1, "the output was refused"), [A], Map("type", false)], ["type:a / " . Stopped(2, "the output was refused"), [A, Map("beep", true)], Map("type", false)],
		["open:https://a / " . Stopped(1, "the address could not be opened"), [Map("open", "https://a"), A], Map("open", false)], [Stopped(1, "the address could not be opened"), [Map("open", "file:x"), A], 0], ["workflow:w / " . Stopped(1, "the workflow did not run"), [Map("workflow", "w"), A], Map("workflow", false)],
		[Stopped(2, "a chord cannot be pressed"), [A, Map("key", "nope+a"), A], 0], ["notify:n / warn:HsTemplate|The notice of template operation {1} was not shown.|1 / type:a / end:1||2", [Map("notify", "n"), A], Map("notify", false)],
		["beep: / warn:HsTemplate|The beep of template operation {1} was not played.|1 / type:a / end:1||2", [Map("beep", true), A], Map("beep", false)], ["notify:n / beep: / open:https://a / workflow:w / end:1||4", [Map("notify", "n"), Map("beep", true), Map("open", "https://a"), Map("workflow", "w")], 0]]
		AssertExact(Row[1], _TOO_Run(Row[2], , Row[3]).Text.Call(), "row " . A_Index)
	AssertExact("ValueError: a rendered template operation has no known kind", _TRF_Raised(() => HsTplRun([Map("dance", 1)], Map("sink", Map()))))
	Kinds := ""
	for Kind in ["text", "key", "send", "cursor", "paste", "wait", "notify", "beep", "open", "workflow"]
		Kinds .= _HsTplOperationKind(Map(Kind, 1)) . " "
	AssertExact("text key send cursor paste wait notify beep open workflow ", Kinds)
	Alone := HsTplRun([A], Map("sink", Map("burst", (*) => true))).Start()
	AssertTrue(Alone.Ended, "nobody has to be told")
	Broken := _TOO_Run([A, Map("key", "enter", "line_break", true), A], Map("insertion_rule", _TOO_Rule(Map("line_breaks", "soft", "typed_break", "shift_enter", "paste_above", 9))))
	AssertExact("paste:a`r`na", Broken.Text.Call(), "the application's rule is followed")
}
Test("template output: a refusal stops the rest, a missing notice or beep does not (template-operations-order)", _TOO_Failures)





; =======================
; =======================
; ======= 3/ Keys =======
; =======================
; =======================

_TOO_Keys() {
	_TXP_AssertAll("the key", HsTplKeyName, [["a", "a"], ["7", "7"], ["f1", "F1"], ["f24", "F24"], ["minus", "-"], ["equal", "="], ["comma", ","], ["period", "."], ["slash", "/"], ["backslash", "\"], ["semicolon", Chr(59)], ["quote", "'"], ["bracket_left", "["], ["bracket_right", "]"], ["backquote", Chr(96)],
		["enter", "Enter"], ["page_up", "PgUp"], ["left", "Left"], ["space", "Space"]])
	_TXP_AssertAll("the chord", HsTplChordKeys, [["a", "{a}"], ["ctrl+alt+shift+super+a", "^!+#{a}"], ["cmd+super+a", "#{a}"], ["cmd+a", "#{a}"], ["ctrl+ctrl+a", "^{a}"], ["alt+f4", "!{F4}"]])
	for Row in [["ValueError: template chord has an unknown modifier: hyper", "hyper+a"], ["ValueError: template chord has an unknown key: nokey", "ctrl+nokey"], ["ValueError: a template chord names a key", ""], ["ValueError: a template chord names a key", "ctrl+"], ["ValueError: template chord has an unknown key: ab", "ab"]]
		AssertExact(Row[1], _TRF_Raised(HsTplChordKeys.Bind(Row[2])), Row[2])
	_TXP_AssertAll("the text", HsTplLiteralKeys, [["a`r`nb`rc`nd", "a`nb`nc`nd"], ["^+!#{}", "{Asc 94}{+}{!}{#}{{}{}}"], ["", ""]])
	_TXP_AssertAll("the caret", HsTplCaretKeys, [["", ""], ["a", "{Left 1}"], ["abc", "{Left 3}"], ["😀", "{Left 1}"]])
}
Test("template output: the name Windows gives each key (template-operations-order)", _TOO_Keys)
