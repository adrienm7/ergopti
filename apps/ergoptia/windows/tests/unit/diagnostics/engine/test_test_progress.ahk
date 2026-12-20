; tests/unit/diagnostics/engine/test_test_progress.ahk

; ==============================================================================
; MODULE: Test Progress Line
; DESCRIPTION:
; Replays _shared/tests/corpus/diagnostics/test_progress_vectors.json against
; the AutoHotkey twin of the shared progress line (macOS and Linux replay the
; same file), then checks the input probes use it: the SendEvent/SendInput
; check announced « about 10 s » and showed nothing until its result
; (maintainer, 2026-12-03). Each probe now announces its time from the
; timings registry and counts down from the same time in its own window.
; ==============================================================================

#Requires AutoHotkey v2.0





; The shared vectors.
_TPR_Corpus() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\diagnostics\test_progress_vectors.json"
	return JsonParse(FileRead(Path, "UTF-8"))
}

_TPR_ReplayPlans() {
	for Vector in _TPR_Corpus()["even_plans"] {
		Plan := TestProgress_EvenPlan(Vector["total_ms"], Vector["count"])
		AssertEqual(Vector["plan_ms"].Length, Plan.Length, Vector["id"])
		for Index, Step in Vector["plan_ms"]
			AssertEqual(Step, Plan[Index], Vector["id"] . " step " . Index)
	}
}
Test("Test progress: an announced time splits into its planned steps (test-progress-left)", _TPR_ReplayPlans)

_TPR_ReplayCases() {
	for Vector in _TPR_Corpus()["cases"] {
		AssertEqual(Vector["remaining_ms"], TestProgress_RemainingMs(Vector["plan_ms"], Vector["done"], Vector["elapsed_ms"]),
			Vector["id"] . ": time left")
		AssertEqual(Vector["seconds"], TestProgress_SecondsLeft(Vector["plan_ms"], Vector["done"], Vector["elapsed_ms"]),
			Vector["id"] . ": seconds shown")
	}
}
Test("Test progress: the time left counts down from the plan (test-progress-left)", _TPR_ReplayCases)

_TPR_ReplayTexts() {
	for Vector in _TPR_Corpus()["texts"] {
		Values := Vector["values"]
		Expected := Values.Length == 3 ? Format(t(Vector["key"]), Values[1], Values[2], Values[3])
			: Format(t(Vector["key"]), Values[1])
		AssertTrue(t(Vector["key"]) != Vector["key"], Vector["key"] . " is translated")
		AssertEqual(Expected, TestProgress_Text(Vector["plan_ms"], Vector["done"], Vector["elapsed_ms"]), Vector["id"])
	}
	Failed := false
	try TestProgress_RemainingMs([], 0, 0)
	catch ValueError
		Failed := true
	AssertTrue(Failed, "an empty plan is refused")
}
Test("Test progress: the line names the step only for a plan of several (test-progress-left)", _TPR_ReplayTexts)

; The probe's progress line, on a stand-in for its static text.
_TPR_ProbeProgressLine() {
	Status := {Value: ""}
	Target := Map("status", Status)
	Estimate := Integer(TimingsGet("adapters", "input_probe_send_estimate_ms"))
	Progress := _IP_ProgressStart(Target, Estimate, 8)
	Plan := TestProgress_EvenPlan(Estimate, 8)
	AssertEqual(Format(t("test_progress.step_left"), 1, 8, TestProgress_SecondsLeft(Plan, 0, 0)), Status.Value,
		"the line opens on the first step and the announced time")
	AssertFalse(_IP_ProgressShow(Progress), "an unchanged line is not redrawn")
	_IP_ProgressStep(Progress)
	AssertEqual(Format(t("test_progress.step_left"), 2, 8, TestProgress_SecondsLeft(Plan, 1, 0)), Status.Value,
		"a finished step moves the line on")
	_IP_ProgressStep(Progress, 2)
	AssertEqual(3, Progress.Done, "a skipped scenario finishes all of its steps")
}
Test("Input probe: the check's window counts down from its announced time (test-progress-left)", _TPR_ProbeProgressLine)

; The announcement and the countdown read one registry value; no literal.
_TPR_ProbeAnnouncesFromTheRegistry() {
	for Name, Key in Map("InputProbe_SendComparisonCommand", "input_probe_send_estimate_ms",
			"InputProbe_HookOrderCommand", "input_probe_hook_estimate_ms") {
		Body := _DriverFuncBody(Name)
		Assert(Body != "", Name . " must exist")
		AssertContains(Body, '_IP_AnnouncedSeconds(TimingsGet("adapters", "' . Key . '"))', Name . " announces the registry time")
		AssertFalse(RegExMatch(Body, 'input_probe\.confirm"\), \d'), Name . " announces no literal time")
	}
	for Name, Key in Map("InputProbe_RunSendComparison", "input_probe_send_estimate_ms",
			"InputProbe_RunHookOrder", "input_probe_hook_estimate_ms") {
		Body := _DriverFuncBody(Name)
		Assert(Body != "", Name . " must exist")
		AssertContains(Body, '_IP_ProgressStart(Target, TimingsGet("adapters", "' . Key . '")', Name . " counts down from the same time")
		AssertContains(Body, "_IP_ProgressStep(Progress", Name . " moves the line on")
	}
	AssertEqual(10, _IP_AnnouncedSeconds(TimingsGet("adapters", "input_probe_send_estimate_ms")), "the send check still announces 10 s")
	AssertEqual(5, _IP_AnnouncedSeconds(TimingsGet("adapters", "input_probe_hook_estimate_ms")), "the hook check still announces 5 s")
	Opener := _DriverFuncBody("_IP_OpenTarget")
	Assert(Opener != "", "_IP_OpenTarget must exist")
	AssertContains(Opener, 'Window.AddText("w560", "")', "the line is a static text, which never takes the focus")
}
Test("Input probe: the announcement and the countdown share the registry time (test-progress-left)",
	_TPR_ProbeAnnouncesFromTheRegistry)
