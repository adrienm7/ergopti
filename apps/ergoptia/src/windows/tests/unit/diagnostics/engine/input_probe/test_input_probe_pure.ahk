; tests/unit/diagnostics/engine/input_probe/test_input_probe_pure.ahk

; ==============================================================================
; MODULE: Input Probe Value Tests
; DESCRIPTION:
; Exact classifications, rows, records, verdicts and dialog texts.
; ==============================================================================

#Requires AutoHotkey v2.0

_IPP_Sorting() {
	Input := [3, 1, 2, 1]
	Sorted := InputProbe_SortedCopy(Input)
	AssertEqual("1,1,2,3", Sorted[1] . "," . Sorted[2] . "," . Sorted[3] . "," . Sorted[4])
	AssertEqual(3, Input[1])
	AssertEqual(0, InputProbe_SortedCopy([]).Length)
	Five := [50, 40, 30, 20, 10]
	for Sample in [[0, 10], [20, 10], [21, 20], [40, 20], [41, 30], [80, 40], [81, 50], [200, 50], [-5, 10]]
		AssertEqual(Sample[2], InputProbe_Percentile(Five, Sample[1]), "percentile " . Sample[1])
}
Test("input probe pure: nearest rank and its clamps", _IPP_Sorting)

_IPP_Verdict(Expected, Actual, Rival := "") {
	Result := InputProbe_ClassifyText(Expected, Actual, Rival)
	return Result["kind"] . ":" . Result["lost"]
}

_IPP_Classes() {
	AssertEqual("garbled:0", _IPP_Verdict("abc", "ABC"), "case matters")
	AssertEqual("lost:1", _IPP_Verdict("abc", "xy"), "shorter counts as lost")
	AssertEqual("lost:3", _IPP_Verdict("abc", ""))
	AssertEqual("interleaved:0", _IPP_Verdict("abc", "a#bc", "#"))
	AssertEqual("lost:1", _IPP_Verdict("abc", "abc", "#"), "a rival that never landed is a lost key")
	AssertEqual("lost:2", _IPP_Verdict("abc", "ab", "#"), "it adds to the keys the burst lost")
	AssertEqual("garbled:0", _IPP_Verdict("abc", "abcc", "#"), "extra text is not a clean loss")
	AssertTrue(InputProbe_TextIsComplete("abc", "abc"))
	AssertTrue(InputProbe_TextIsComplete("abc", "#abc", "#"))
	AssertFalse(InputProbe_TextIsComplete("abc", "ab"))
	AssertFalse(InputProbe_TextIsComplete("abc", "abc", "#"), "the rival is still on its way")
	AssertFalse(InputProbe_TextIsComplete("abc", "abcd"))
}
Test("input probe pure: each way a text differs", _IPP_Classes)

_IPP_Rows() {
	Reps := []
	Loop 20
		Reps.Push(Map("kind", "ok", "lost", 0, "ret_us", A_Index * 2, "settle_us", A_Index * 10))
	Reps.Push(Map("kind", "garbled", "lost", 0, "ret_us", 0, "settle_us", -1),
		Map("kind", "lost", "lost", 2, "ret_us", 0, "settle_us", -1),
		Map("kind", "interleaved", "lost", 0, "ret_us", 0, "settle_us", 0))
	Row := InputProbe_SummarizeRow("paste", "Event", Reps)
	AssertEqual("paste|Event|23|20|2|1|1|2", Row["scenario"] . "|" . Row["mode"] . "|" . Row["n"] . "|"
		. Row["exact"] . "|" . Row["lost"] . "|" . Row["interleaved"] . "|" . Row["garbled"] . "|" . Row["timeout"])
	AssertEqual(100, Row["settle_med_us"])
	AssertEqual(190, Row["settle_p95_us"])
	AssertEqual(200, Row["settle_max_us"])
	AssertEqual(InputProbe_Percentile(_IPP_Returns(Reps), 50), Row["ret_med_us"])
	AssertEqual(18, Row["ret_med_us"])
	AssertEqual("send_compare scenario=paste mode=Event n=23 exact=20 lost=2 interleaved=1 garbled=1 timeout=2"
		. " return_med_us=18 settle_med_us=100 settle_p95_us=190 settle_max_us=200", InputProbe_RowRecord(Row))
	AssertFalse(InputProbe_RowPasses(Row))
	AssertTrue(InputProbe_RowPasses(Map("scenario", "x", "exact", 2, "n", 2)))
	AssertFalse(InputProbe_RowPasses(Map("scenario", "x", "exact", 1, "n", 2)))
}
Test("input probe pure: a row's counts, latencies and record", _IPP_Rows)

_IPP_Returns(Reps) {
	Out := []
	for Rep in Reps
		Out.Push(Rep["ret_us"])
	return Out
}

_IPP_Phase(Seen, Fired) => Map("seen", Seen, "fired", Fired)

_IPP_Hook(Before, During, After, Control) {
	V := InputProbe_HookVerdict(_IPP_Phase(Before*), _IPP_Phase(During*), _IPP_Phase(After*), _IPP_Phase(Control*))
	return V["before"] . "," . V["after"] . "," . V["control"] . "," . V["changed"] . "," . V["rehook"] . ","
		. (V["conclusive"] ? 1 : 0)
}

_IPP_Verdicts() {
	AssertEqual("test_first,ahk_first,test_first,yes,yes,1", _IPP_Hook([1, 1], [0, 0], [0, 1], [2, 2]))
	AssertEqual("test_first,test_first,test_first,no,no,1", _IPP_Hook([1, 1], [0, 1], [1, 1], [1, 1]))
	AssertEqual("ahk_first,ahk_first,test_first,unknown,yes,0", _IPP_Hook([0, 1], [0, 0], [0, 1], [1, 1]))
	AssertEqual("ahk_first,test_first,test_first,unknown,yes,0", _IPP_Hook([0, 1], [0, 0], [1, 1], [1, 1]))
	AssertEqual("test_first,inconclusive,test_first,unknown,yes,0", _IPP_Hook([1, 1], [0, 0], [1, 0], [1, 1]))
	AssertEqual("inconclusive,ahk_first,test_first,unknown,yes,0", _IPP_Hook([1, 0], [0, 0], [0, 1], [1, 1]))
	AssertEqual("test_first,ahk_first,ahk_first,yes,yes,0", _IPP_Hook([1, 1], [0, 0], [0, 1], [0, 1]))
	Verdict := InputProbe_HookVerdict(_IPP_Phase(1, 2), _IPP_Phase(3, 4), _IPP_Phase(5, 6), _IPP_Phase(7, 0))
	AssertEqual("hook_order before=test_first(seen=1,fired=2) during_input(seen=3,fired=4) after=test_first(seen=5,fired=6)"
		. " control=inconclusive(seen=7,fired=0) changed=no rehook=no conclusive=0",
		InputProbe_HookRecord(_IPP_Phase(1, 2), _IPP_Phase(3, 4), _IPP_Phase(5, 6), _IPP_Phase(7, 0), Verdict))
}
Test("input probe pure: every hook verdict and its record", _IPP_Verdicts)

_IPP_DialogTexts() {
	AssertEqual(Format(t("input_probe.aborted"), t("input_probe.reason.paused")), _IP_AbortText("paused"))
	AssertEqual("1.5", _IP_Millis(1500))
	AssertEqual("0.0", _IP_Millis(0))
	Row := Map("scenario", "paste", "mode", "Input", "exact", 3, "n", 4, "lost", 5, "interleaved", 6,
		"settle_med_us", 1200, "settle_max_us", 3400)
	Line := Format(t("input_probe.send_line"), t("input_probe.scenario.paste"), "Input", 3, 4, 5, 6, "1.2", "3.4")
	Tail := "`n`n" . t("input_probe.evidence")
	AssertEqual(t("input_probe.pass") . "`n" . Line . Tail,
		InputProbe_SendComparisonText(Map("pass", true, "rows", [Row])))
	AssertEqual(t("input_probe.fail") . Tail, InputProbe_SendComparisonText(Map("pass", false, "rows", [])))
}
Test("input probe pure: the dialog texts of a send comparison", _IPP_DialogTexts)

_IPP_HookText(Pass, Before, After, Rehook, Changed) {
	return InputProbe_HookOrderText(Map("pass", Pass, "verdict", Map("before", Before, "after", After,
		"rehook", Rehook, "changed", Changed)))
}

_IPP_HookDialog() {
	Lines := (Head, Before, After) => t(Head) . "`n"
		. Format(t("input_probe.hook_line"), t("input_probe.hook_phase_before"), t("input_probe.hook_" . Before))
		. "`n" . Format(t("input_probe.hook_line"), t("input_probe.hook_phase_after"), t("input_probe.hook_" . After))
	Tail := "`n`n" . t("input_probe.evidence")
	AssertEqual(Lines("input_probe.pass", "test_first", "ahk_first") . "`n" . t("input_probe.hook_changed_yes") . Tail,
		_IPP_HookText(true, "test_first", "ahk_first", "yes", "yes"))
	AssertEqual(Lines("input_probe.fail", "ahk_first", "test_first") . "`n" . t("input_probe.hook_rehook_no") . Tail,
		_IPP_HookText(false, "ahk_first", "test_first", "no", "no"))
	AssertEqual(Lines("input_probe.pass", "inconclusive", "ahk_first") . Tail,
		_IPP_HookText(true, "inconclusive", "ahk_first", "yes", "unknown"))
}
Test("input probe pure: the dialog of a hook check names only what it established", _IPP_HookDialog)

_IPP_Scenarios() {
	List := _IP_Scenarios()
	Ids := ""
	for Scenario in List
		Ids .= Scenario["id"] . ","
	AssertEqual("expansion,paste,prediction,rival,", Ids)
	Replacement := "d" . Chr(0xE9) . "j" . Chr(0xE0) . " vu" . Chr(0x202F) . "ab" . Chr(0x20AC) . "cdefghij"
	AssertEqual(Replacement, List[1]["spec"]["expected"])
	AssertEqual("xxxxx", List[1]["spec"]["prefill"], "the five characters the burst erases")
	AssertEqual("", List[1]["spec"]["rival"])
	AssertFalse(List[1]["spec"].Has("clipboard"))
	AssertEqual("", List[2]["spec"]["prefill"])
	AssertEqual(List[2]["spec"]["expected"], List[2]["spec"]["clipboard"], "the paste expects what it publishes")
	AssertContains(List[2]["spec"]["expected"], Chr(0x20AC) . "12 " . Chr(0x2014))
	AssertEqual("Bonjour, " . Chr(0xE7) . "a marche " . Chr(0xE0) . " merveille" . Chr(0x2019) . "s test.",
		List[3]["spec"]["expected"])
	AssertEqual("", List[3]["spec"]["prefill"])
	AssertEqual("#", List[4]["spec"]["rival"])
	AssertEqual("xxxxx", List[4]["spec"]["prefill"])
	AssertEqual(Replacement, List[4]["spec"]["expected"])
}
Test("input probe pure: the four scenarios and what each must leave", _IPP_Scenarios)

_IPP_Progress() {
	Target := Map("status", {Value: ""})
	Progress := _IP_ProgressStart(Target, 3000, 3)
	AssertEqual(3, Progress.Plan.Length)
	AssertEqual(1000, Progress.Plan[1])
	Progress.StepStart := A_TickCount - 100000
	Before := A_TickCount
	_IP_ProgressStep(Progress, 9)
	AssertEqual(3, Progress.Done, "never past the plan")
	AssertTrue(Progress.StepStart >= Before, "a new step restarts its clock")
	AssertEqual(Format(t("test_progress.step_left"), 3, 3, 0), Target["status"].Value)
	AssertFalse(_IP_ProgressStep(Progress), "nothing changed to redraw")
	for Sample in [[0, 1], [1, 1], [1000, 1], [1001, 2], [2500.9, 3]]
		AssertEqual(Sample[2], _IP_AnnouncedSeconds(Sample[1]), String(Sample[1]))
	AssertEqual(1500000, _IP_Micros(15, 10))
	AssertEqual(333333, _IP_Micros(1, 3), "whole microseconds")
}
Test("input probe pure: progress counts and announced seconds", _IPP_Progress)
