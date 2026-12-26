; tests/unit/hotstrings/engine/template/run/test_run_steps.ahk

; ==============================================================================
; MODULE: Template Run Step By Step
; DESCRIPTION:
; One fired template from its trigger to its text: what each step asks, in which
; order and with what, what it writes in the log, and when it stops.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Bench =======
; ========================
; ========================

; A run over fake ports. Every call is noted in Box.Calls; Overrides replaces ports.
_TRN_Bench(Template, Overrides := 0, Fields := 0, Kind := HsTplExpansion) {
	Box := { Calls: [], Clock: 100, Same: true, Secure: false, Later: [], Run: 0 }
	Say := (Name, Result) => (Args*) => (Box.Calls.Push(Name . ":" . _HUI_Join(Args)), Result)
	Log := _TEF_Log()
	Ports := _TEF_Ports(Log)
	Sink := Map("burst", Say("type", true), "paste", (Text, Done) => (Box.Calls.Push("paste:" . Text), Box.Later.Push(Done)), "notify", Say("notify", true), "beep", Say("beep", true),
		"open", Say("open", true), "workflow", Say("workflow", false), "after", (Ms, Fn) => (Box.Calls.Push("wait:" . Ms), Box.Later.Push(Fn)), "current", () => true)
	Changes := Map("now_ms", () => Box.Clock, "arm", (Fn, Ms) => (Box.Calls.Push("again:" . Ms), Box.Later.Push(Fn), () => 0), "capture", () => (Box.Calls.Push("capture"), "field"), "same", (Capture) => (Box.Calls.Push("same:" . Capture), Box.Same),
		"secure", () => (Box.Calls.Push("secure"), Box.Secure), "reset", Say("reset", 0), "inline", (Erase, Next) => (Box.Calls.Push("inline:" . Erase), false), "commit", (Commits) => (Box.Calls.Push("commit:" . Commits.Length), true),
		"sink", (Private, Capture, Generation) => (Box.Calls.Push("sink:" . (Private ? "private " : "") . Capture), Box.Generation := Generation, Sink), "notice", Say("notice", 0), "retype", Say("retype", 0))
	for Set in [Changes, Overrides]
		if Set is Map
			for Name, Port in Set
				Ports[Name] := Port
	Options := Map("erase", 4, "tail", ".", "held", "", "private", false)
	if Fields is Map
		for Name, Value in Fields
			Options[Name] := Value
	Compiled := Template is Map ? Template : HsTplCompile(HsTplSharedRegistry(), Template, "windows")
	Box.Run := Kind(Compiled, Options, Ports)
	Box.Do := (Action) => _HUI_With([[LoggerWarn, Say("warn", 0)], [LoggerError, Say("error", 0)], [LoggerDebug, Say("debug", 0)]], Action)
	Box.Text := () => _HUI_Join(Box.Calls, " / ")
	Box.Start := () => Box.Do.Call(() => Box.Run.Run())
	Box.Next := (Args*) => Box.Do.Call(() => Box.Later.RemoveAt(1).Call(Args*))
	Box.DefineProp("Started", { Call: (This) => (Box.Start.Call(), Box) })
	return Box
}





; ========================
; ========================
; ======= 2/ Order =======
; ========================
; ========================

_TRN_Order() {
	global _HsTplGeneration
	Before := _HsTplGeneration
	Box := _TRN_Bench("a{counter:n}").Started()
	Open := "capture / same:field / secure / same:field / inline:4 / same:field / reset: / debug:HsTemplate|Running a template of {1} operation(s).|1 / sink:"
	AssertExact(Open . "field / type:{Backspace 4}a1. / commit:1 / debug:HsTemplate|The template ran {1} operation(s).|1", Box.Text.Call())
	AssertExact("done", Box.Run.Outcome)
	AssertTrue(Box.Run.Done == true)
	AssertExact(Before + 1, _HsTplGeneration, "a newer run than any before")
	AssertExact(Before + 1, Box.Generation, "and it tells its number")
	Box := _TRN_Bench("a", , Map("private", true)).Started()
	AssertContains(Box.Text.Call(), "sink:private field", "a private hotstring stays private")
	Box := _TRN_Bench("a", Map("commit", (Commits) => false)).Started()
	AssertContains(Box.Text.Call(), "type:{Backspace 4}a. / error:HsTemplate|The template ran but its counters were not saved. / debug:HsTemplate|The template ran")
	Box := _TRN_Bench("a{workflow:w}b").Started()
	AssertExact(Open . "field / type:{Backspace 4}a / workflow:w / error:HsTemplate|Template operation {1} failed: {2}.|2|the workflow did not run / error:HsTemplate|The template stopped at operation {1}; no counter was committed.|2",
		StrReplace(Box.Text.Call(), "operation(s).|3", "operation(s).|1"))
	AssertExact("failed", Box.Run.Outcome)
	AssertTrue(Box.Run.Done == true)
	Box := _TRN_Bench("a", Map("inline", (Erase, Next) => (Next.Call(Erase + 1), true))).Started()
	AssertContains(Box.Text.Call(), "type:{Backspace 5}a.", "a completion of the browser is erased too")
	AssertExact(1, StrSplit(Box.Text.Call(), "type:").Length - 1, "and the text is typed once")
}
Test("template run: each step in its order (template-run-steps)", _TRN_Order)

_TRN_Environment() {
	Box := _TRN_Bench("{os} {date} {timestamp} {weekday} {random:3-9} {uuid} {short_id:4} {counter:n}", Map("language", () => "fr", "random", (Low, High) => High, "secure_random", (Low, High) => 1, "counter", (Name) => 41)).Started()
	AssertContains(Box.Text.Call(), "type:{Backspace 4}windows 2026-12-03 1796115907 jeudi 9 123e4567-e89b-42d3-a456-426614174000 2222 41.")
	Box := _TRN_Bench("a", Map("paste_text", () => true)).Started()
	AssertContains(Box.Text.Call(), "type:{Backspace 4} / paste:a", "an application that needs its text pasted")
	Box.Next.Call(true)
	AssertContains(Box.Text.Call(), "paste:a / type:. / commit:0")
	Box := _TRN_Bench("a{enter}b", Map("insertion_rule", () => _TOO_Rule(Map("line_breaks", "soft", "typed_break", "shift_enter", "paste_above", -1)))).Started()
	AssertContains(Box.Text.Call(), "paste:a`r`nb", "the rule of the application")
	Data := _TRC_Data()
	Data["limits"]["output_max_chars"] := 3
	Small := HsTplRegistry(Data)
	Box := _TRN_Bench("abcd", Map("registry", Small)).Started()
	AssertExact("refused:output_too_long", Box.Run.Outcome, "a registry of its own")
}
Test("template run: the values and the rules it types with (template-run-steps)", _TRN_Environment)





; =======================================
; =======================================
; ======= 3/ Waiting and stopping =======
; =======================================
; =======================================

_TRN_SecureField() {
	Box := _TRN_Bench("a", , Map("held", "`n"))
	Box.Secure := true
	Box.Start.Call()
	AssertExact("capture / same:field / secure / again:15", Box.Text.Call(), "an unknown field is asked again")
	Box.Clock := 1584
	Box.Next.Call()
	AssertExact("capture / same:field / secure / again:15 / same:field / secure / again:15", Box.Text.Call(), "while more than one turn is left")
	Box.Calls := []
	Box.Clock := 1585
	Box.Next.Call()
	AssertExact("same:field / secure / warn:HsTemplate|A template hotstring was not expanded: {1} (variable {2}, {3} character(s)).|secure_field|-|0 / notice:[hotstring_template.refusal.secure_field]  / retype:`n", Box.Text.Call())
	AssertExact("refused:secure_field", Box.Run.Outcome)
	AssertTrue(Box.Run.Done == true)
	Box.Calls := []
	Box.Do.Call(() => (Box.Run.Gate(), Box.Run.Render(Map()), Box.Run.Output(Map("ops", [], "commits", []), 0)))
	AssertExact("", Box.Text.Call(), "a run that ended does nothing more")
	Box := _TRN_Bench("{file:nope.txt}", Map("sources", Map("file", (Argument, Request, Answer) => Answer.Call(Map("reason", "not_found"))))).Started()
	AssertContains(Box.Text.Call(), "|provider_unavailable|file|4 / notice:[hotstring_template.refusal.provider_unavailable] file")
	AssertFalse(InStr(Box.Text.Call(), "retype") > 0, "no key was held")
}
Test("template run: a secure field is asked until the time is out (template-run-steps)", _TRN_SecureField)

_TRN_Cancelled() {
	Cancelled := "warn:HsTemplate|A template hotstring was cancelled: the input or the focus changed before its output."
	; The place where something changes: at the gate, at the render, at the output.
	for Row in [[1, "capture"], [2, "capture / same / secure"], [3, "capture / same / secure / same / inline:4"]] {
		Asked := [0], Limit := Row[1]
		Box := _TRN_Bench("a")
		Box.Run.Ports["same"] := _TRN_SameUntil.Bind(Asked, Limit, Box)
		Box.Start.Call()
		AssertExact(Row[2] . " / same / " . Cancelled, Box.Text.Call(), "change " . Limit)
		AssertExact("cancelled", Box.Run.Outcome)
		AssertTrue(Box.Run.Done == true)
	}
}

_TRN_SameUntil(Asked, Limit, Box, Capture) {
	Asked[1] += 1
	Box.Calls.Push("same")
	return Asked[1] < Limit
}
Test("template run: a key or another window at any step cancels it (template-run-steps)", _TRN_Cancelled)

_TRN_Prefetch() {
	Given := []
	Read(Argument, Request, Answer) {
		Given.Push(Request.Options["deadline_ms"] . " " . Request.Options["poll_ms"] . " " . Request.Options["limits"]["file_max_bytes"] . " " . Request.Remaining())
		Box.Clock += 300
		Given.Push(Request.Remaining())
		Answer.Call(Map("value", "v"))
	}
	Box := _TRN_Bench("{clipboard}", Map("sources", Map("clipboard", Read)))
	Box.Start.Call()
	AssertExact("1500 15 65536 1500 / 1200", _HUI_Join(Given, " / "), "the time, the turn and the limits of the reading")
	AssertContains(Box.Text.Call(), "secure / again:1500 / same:field")
	AssertContains(Box.Text.Call(), "sink:private field", "a value of the desktop is private")
	Given := []
	Slow := (*) => (Box.Clock := 9000, false)
	Box := _TRN_Bench("{clipboard}", Map("sources", Map("clipboard", Read), "secure", Slow))
	Box.Start.Call()
	AssertExact("1 15 65536 1", Given[1], "no time left is still one millisecond")
	Later := []
	Box := _TRN_Bench("{clipboard}", Map("sources", Map("clipboard", (Argument, Request, Answer) => Later.Push(Answer))))
	Box.Start.Call()
	Box.Next.Call()
	AssertExact("refused:cancelled", Box.Run.Outcome, "the time is out before the value is there")
	AssertExact(0, _TRN_Bench("{password}").Started().Later.Length, "a password is read nowhere")
	AssertContains(_TRN_Bench("{password}").Started().Text.Call(), "sink:private", "but it is private")
}
Test("template run: the values are read within one deadline (template-run-steps)", _TRN_Prefetch)
