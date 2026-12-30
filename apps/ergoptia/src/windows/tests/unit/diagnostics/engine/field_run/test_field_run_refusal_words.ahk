; tests/unit/diagnostics/engine/field_run/test_field_run_refusal_words.ahk

; ==============================================================================
; MODULE: Field Run Refusal Words Tests (Windows)
; DESCRIPTION:
; What a broken declaration is refused with, word for word, a request that lacks
; a member or ends its name with a line break, and a check that cannot start.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ The Words Told =======
; =================================
; =================================

_FRW2_Protocol(Folder) {
	Told := (Change) => _LXO_Message(_FRD_Load.Bind(Folder, Change))
	AssertEqual("The field run protocol lacks files.", Told((S) => S.Delete("files")))
	AssertEqual("The field run reasons must be a nonempty list.", Told((S) => S["reasons"] := []))
	AssertEqual("The field run reasons hold an invalid or duplicate name.", Told((S) => S["reasons"].Push("busy")))
}

_FRW2_Steps(Folder) {
	Told := (Text) => _LXO_Message(_FRD_Steps.Bind(Folder, Text))
	One := '"kind":"field_check","check":"ok","deadline_seconds":1'
	for Text in ['[1]', _FRD_StepsText('"a"'), '{"deadline_seconds":{}}']
		AssertEqual("The field run steps must be a nonempty list.", Told(Text), Text)
	AssertEqual("The field run request deadline min must be a positive integer.",
		Told(_FRD_StepsText('[{"id":"a",' . One . '}]', '{"default":60,"min":0,"max":600}')))
	AssertEqual("The field run step identity  is invalid or repeated.", Told(_FRD_StepsText('[{' . One . '}]')),
		"a step without a name")
	AssertEqual("The field run step identity a`n is invalid or repeated.",
		Told(_FRD_StepsText('[{"id":"a\n",' . One . '}]')), "a name ending with a line break")
	AssertEqual("The field run step a has a kind this driver does not run.",
		Told(_FRD_StepsText('[{"id":"a","check":"ok","deadline_seconds":1}]')))
	AssertEqual("The field run step a names a check without a runner.",
		Told(_FRD_StepsText('[{"id":"a","kind":"field_check","deadline_seconds":1}]')))
	AssertEqual("The field run step a has no positive deadline.",
		Told(_FRD_StepsText('[{"id":"a","kind":"field_check","check":"ok"}]')))
}

_FRW2_InFolder(Body) {
	Folder := _FRD_Folder()
	try Body.Call(Folder)
	finally DirDelete(Folder, true)
}
Test("field run declaration: a broken protocol is told word for word (field-run-words-protocol)",
	_FRW2_InFolder.Bind(_FRW2_Protocol))
Test("field run declaration: a broken step is told word for word (field-run-words-steps)",
	_FRW2_InFolder.Bind(_FRW2_Steps))





; =======================================
; =======================================
; ======= 2/ Requests And Answers =======
; =======================================
; =======================================

_FRW2_Requests() {
	AssertEqual("0:malformed:", _FRD_Parse('{"schema":1,"steps":["a"]}'), "a request without a name")
	AssertEqual("0:malformed:", _FRD_Parse('{"schema":1,"request_id":"r-1\n","steps":["a"]}'))
	AssertEqual("0:malformed:r-1", _FRD_Parse('{"request_id":"r-1","steps":["a"]}'), "a request without a schema")
	AssertEqual("redacted", FieldRun_Code(_FRI_Spec(), "fine`n"), "a line break never reaches a result file")
}
Test("field run request: a missing or broken member is refused (field-run-words-request)", _FRW2_Requests)

; Starts one tray check through its runner; the check answers Started to the start.
_FRW2_Start(Check, Started) {
	Name := Check == "network" ? NetworkCheck_Run : ComposerCheck_Run
	Answers := []
	_LXO_With(Name, (*) => Started, () => FieldRun_Runners()[Check].Call(_FRI_Spec(),
		(Verdict, Codes) => Answers.Push(Verdict . ":" . Codes[1])))
	return _CWL_Join(Answers)
}

_FRW2_BusyChecks() {
	for Check in ["network", "composer"] {
		AssertEqual("fail:busy|", _FRW2_Start(Check, false), Check . " already runs")
		AssertEqual("", _FRW2_Start(Check, true), Check . " answers when it ends")
	}
}
Test("field run check: one that already runs fails as busy (field-run-words-busy)", _FRW2_BusyChecks)

_FRW2_ProbeNotice() {
	Told := [], Ran := [], Asked := [], Later := []
	Notify := (Self, Text, Options) => Told.Push(Text . " / " . Options["title"] . " / " . Options["level"])
	Wait := (Self, Names*) => (Asked.Push(_CWL_Join(Names)), 20)
	Probe := () => (Ran.Push(1), Map("state", "done", "reason", "", "pass", true))
	_LXO_With(NotifierSend, Notify, () => _LXO_With(TimingsGet, Wait, () =>
		_FieldRun_RunInputProbe(Probe, (Result) => ["code"], 0, (Args*) => Told.Push(Args[1]))))
	AssertEqual(t("field_check.all.input_probe_notice") . " / " . t("input_probe.title") . " / warning", Told[1])
	AssertEqual("ui|field_run_input_notice_ms|", Asked[1])
	AssertEqual(0, Ran.Length, "the person reads the notice before the probe types")
	Assert(_FRS_Wait(() => Ran.Length), "the probe runs after the notice")
	SetTimer(() => Later.Push(1), -200)
	Assert(_FRS_Wait(() => Later.Length))
	AssertEqual(1, Ran.Length, "one notice, one probe")
	AssertEqual("pass", Told[2])
}
Test("field run probe: a notice is shown first, then the probe runs once (field-run-words-notice)", _FRW2_ProbeNotice)

_FRW2_ProbeRaises() {
	Answers := []
	_FieldRun_InputProbeAfterNotice(_CWRU_Throw.Bind("no window"), 0, (Verdict, Codes) => Answers.Push(Verdict . Codes[1]))
	AssertEqual("failraised", Answers[1])
	AssertContains(_ENR_Logged(), "[FieldRun] Field run input probe raised: no window")
}
Test("field run probe: one that raises is logged with its reason (field-run-words-raise)",
	_LEX_Isolated.Bind(_FRW2_ProbeRaises))
