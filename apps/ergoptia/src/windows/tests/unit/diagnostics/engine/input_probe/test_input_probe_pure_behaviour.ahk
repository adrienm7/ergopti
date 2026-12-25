; tests/unit/diagnostics/engine/input_probe/test_input_probe_pure_behaviour.ahk

; ==============================================================================
; MODULE: Input Probe Boundary Tests
; DESCRIPTION:
; Exact outputs and both sides of every condition of the probe's pure helpers,
; and the state changes of its window-owner callbacks on recording doubles.
; ==============================================================================





; ===============================
; ===============================
; ======= 1/ Pure helpers =======
; ===============================
; ===============================

_IPPB_Phase(Seen, Fired) => Map("seen", Seen, "fired", Fired)

_IPPB_SortAndPercentile() {
	Source := [3, 1, 2, 1]
	Sorted := InputProbe_SortedCopy(Source)
	AssertEqual("1,1,2,3", Sorted[1] . "," . Sorted[2] . "," . Sorted[3] . "," . Sorted[4], "sorted with duplicates")
	AssertEqual(3, Source[1], "the source is untouched")
	Twenty := []
	Loop 20
		Twenty.Push(21 - A_Index)
	AssertEqual(1, InputProbe_Percentile(Twenty, 0), "percent 0 is the smallest")
	AssertEqual(1, InputProbe_Percentile(Twenty, 5), "rank 1")
	AssertEqual(2, InputProbe_Percentile(Twenty, 6), "rank rounds up")
	AssertEqual(19, InputProbe_Percentile(Twenty, 95), "95th of twenty")
	AssertEqual(20, InputProbe_Percentile(Twenty, 150), "a rank past the end is the maximum")
}
Test("input probe: sorting and percentile bounds (input-probe-pure)", _IPPB_SortAndPercentile)

_IPPB_Classify() {
	Cases := [
		["abc", "abc", "", "ok", 0], ["abc", "ab", "", "lost", 1], ["abc", "", "", "lost", 3],
		["abc", "abd", "", "garbled", 0],
		["abc", "abc#", "#", "ok", 0], ["abc", "a#bc", "#", "interleaved", 0],
		; Without its rival key the burst is whole but the rival never arrived: not exact.
		["abc", "abc", "#", "garbled", 0], ["abc", "ab", "#", "lost", 1], ["abc", "abcd#", "#", "garbled", 0]]
	for Sample in Cases {
		Judged := InputProbe_ClassifyText(Sample[1], Sample[2], Sample[3])
		AssertEqual(Sample[4], Judged["kind"], "<" . Sample[2] . "> rival <" . Sample[3] . ">")
		AssertEqual(Sample[5], Judged["lost"], "lost count of <" . Sample[2] . ">")
	}
	AssertTrue(InputProbe_TextIsComplete("abc", "abc"), "exact is complete")
	AssertTrue(InputProbe_TextIsComplete("abc", "a#bc", "#"), "interleaved is complete")
	AssertFalse(InputProbe_TextIsComplete("abc", "ab"), "lost is not complete")
	AssertFalse(InputProbe_TextIsComplete("abc", "abd"), "garbled is not complete")
}
Test("input probe: classification boundaries and completeness (input-probe-pure)", _IPPB_Classify)

_IPPB_Summary() {
	Reps := []
	Loop 20
		Reps.Push(Map("kind", "ok", "lost", 0, "ret_us", A_Index * 2, "settle_us", A_Index * 10))
	Reps.Push(Map("kind", "garbled", "lost", 0, "ret_us", 1000, "settle_us", 0))
	Reps.Push(Map("kind", "lost", "lost", 2, "ret_us", 1000, "settle_us", -1))
	Reps.Push(Map("kind", "lost", "lost", 5, "ret_us", 1000, "settle_us", -1))
	Row := InputProbe_SummarizeRow("expansion", "Event", Reps)
	Expected := Map("scenario", "expansion", "mode", "Event", "n", 23, "exact", 20, "lost", 7,
		"interleaved", 0, "garbled", 1, "timeout", 2, "settle_med_us", 100, "settle_p95_us", 190,
		"settle_max_us", 200, "ret_med_us", 24)
	for Key, Value in Expected
		AssertEqual(Value, Row[Key], "row " . Key)
	AssertEqual("send_compare scenario=expansion mode=Event n=23 exact=20 lost=7 interleaved=0 garbled=1"
		. " timeout=2 return_med_us=24 settle_med_us=100 settle_p95_us=190 settle_max_us=200",
		InputProbe_RowRecord(Row), "the whole record")
	AssertFalse(InputProbe_RowPasses(Map("scenario", "paste", "exact", 7, "n", 8)), "one inexact repetition fails")
	AssertTrue(InputProbe_RowPasses(Map("scenario", "paste", "exact", 8, "n", 8)), "all exact passes")
}
Test("input probe: a row's every figure and its record (input-probe-pure)", _IPPB_Summary)

_IPPB_Verdict() {
	AssertEqual("test_first", InputProbe_HookPhaseOrder(2, 2), "seen twice still test first")
	Late := InputProbe_HookVerdict(_IPPB_Phase(0, 1), _IPPB_Phase(0, 0), _IPPB_Phase(0, 1), _IPPB_Phase(1, 1))
	AssertEqual("unknown", Late["changed"], "without a test-first start no change can be told")
	AssertFalse(Late["conclusive"], "nor is it conclusive")
	Back := InputProbe_HookVerdict(_IPPB_Phase(0, 1), _IPPB_Phase(0, 0), _IPPB_Phase(1, 1), _IPPB_Phase(1, 1))
	AssertEqual("unknown", Back["changed"], "ahk first then test first is no 'no'")
	Silent := InputProbe_HookVerdict(_IPPB_Phase(1, 1), _IPPB_Phase(0, 0), _IPPB_Phase(1, 0), _IPPB_Phase(1, 1))
	AssertFalse(Silent["conclusive"], "a silent after-phase is inconclusive")
	AssertEqual("inconclusive", Silent["after"], "after phase")
	NoControl := InputProbe_HookVerdict(_IPPB_Phase(1, 1), _IPPB_Phase(0, 0), _IPPB_Phase(0, 1), _IPPB_Phase(1, 0))
	AssertEqual("inconclusive", NoControl["control"], "control phase")
	AssertFalse(NoControl["conclusive"], "a silent control is inconclusive")
	Same := InputProbe_HookVerdict(_IPPB_Phase(1, 1), _IPPB_Phase(2, 3), _IPPB_Phase(1, 1), _IPPB_Phase(1, 1))
	AssertEqual("no", Same["rehook"], "a hotkey during SendInput means no rehook")
	AssertEqual("hook_order before=test_first(seen=1,fired=1) during_input(seen=2,fired=3)"
		. " after=test_first(seen=4,fired=5) control=test_first(seen=6,fired=7) changed=no rehook=no conclusive=0",
		InputProbe_HookRecord(_IPPB_Phase(1, 1), _IPPB_Phase(2, 3), _IPPB_Phase(4, 5), _IPPB_Phase(6, 7),
			Map("before", "test_first", "after", "test_first", "control", "test_first",
				"changed", "no", "rehook", "no", "conclusive", false)), "every counter in its place")
}
Test("input probe: the verdict never claims a change it did not see (input-probe-pure)", _IPPB_Verdict)

_IPPB_Numbers() {
	AssertEqual(1500000, _IP_Micros(3, 2), "ticks to microseconds")
	AssertEqual(333333, _IP_Micros(1, 3), "truncated")
	AssertEqual("1.5", _IP_Millis(1500), "one decimal")
	AssertEqual("0.0", _IP_Millis(0), "zero")
	AssertEqual(3, _IP_AnnouncedSeconds(2001), "seconds round up")
	AssertEqual(2, _IP_AnnouncedSeconds(2000), "exact seconds")
}
Test("input probe: time conversions (input-probe-pure)", _IPPB_Numbers)

_IPPB_Texts() {
	Row := Map("scenario", "paste", "mode", "Input", "exact", 3, "n", 4, "lost", 1, "interleaved", 2,
		"settle_med_us", 1500, "settle_max_us", 2500)
	Line := Format(t("input_probe.send_line"), t("input_probe.scenario.paste"), "Input", 3, 4, 1, 2, "1.5", "2.5")
	AssertEqual(t("input_probe.fail") . "`n" . Line . "`n`n" . t("input_probe.evidence"),
		InputProbe_SendComparisonText(Map("pass", false, "rows", [Row])), "comparison dialog")
	AssertEqual(t("input_probe.pass") . "`n`n" . t("input_probe.evidence"),
		InputProbe_SendComparisonText(Map("pass", true, "rows", [])), "passing header")
	AssertEqual(Format(t("input_probe.aborted"), t("input_probe.reason.busy")), _IP_AbortText("busy"), "abort dialog")
	Before := Format(t("input_probe.hook_line"), t("input_probe.hook_phase_before"), t("input_probe.hook_test_first"))
	After := Format(t("input_probe.hook_line"), t("input_probe.hook_phase_after"), t("input_probe.hook_ahk_first"))
	Head := t("input_probe.pass") . "`n" . Before . "`n" . After
	Tail := "`n`n" . t("input_probe.evidence")
	Verdict := Map("before", "test_first", "after", "ahk_first", "rehook", "no", "changed", "yes")
	Result := Map("pass", true, "verdict", Verdict)
	AssertEqual(Head . "`n" . t("input_probe.hook_rehook_no") . Tail, InputProbe_HookOrderText(Result),
		"a fallback send is said instead of a change")
	Verdict["rehook"] := "yes"
	AssertEqual(Head . "`n" . t("input_probe.hook_changed_yes") . Tail, InputProbe_HookOrderText(Result), "changed")
	Verdict["changed"] := "unknown"
	AssertEqual(Head . Tail, InputProbe_HookOrderText(Result), "nothing claimed when unknown")
}
Test("input probe: the dialog texts (input-probe-pure)", _IPPB_Texts)





; ===============================
; ===============================
; ======= 2/ Window owner =======
; ===============================
; ===============================

class _IPPB_Window {
	__New() {
		this.Hidden := 0
		this.Destroyed := 0
		this.Events := []
		this.FailRemoval := false
	}
	Hide() => this.Hidden += 1
	Destroy() => this.Destroyed += 1
	OnEvent(Name, Callback, AddRemove := 1) {
		if this.FailRemoval
			throw Error("removal refused")
		this.Events.Push(Name . ":" . AddRemove)
	}
}

_IPPB_Close() {
	Window := _IPPB_Window()
	Owner := {Active: true, Retired: false, Gui: Window}
	AssertFalse(_IP_TargetClose(Owner, _IPPB_Window()), "a foreign window is ignored")
	AssertFalse(Owner.Retired, "and retires nothing")
	AssertTrue(_IP_TargetClose(Owner, Window), "its own window closes")
	AssertTrue(Owner.Retired, "authority is retired")
	AssertEqual(1, Window.Hidden, "and the window hidden")
	Owner.Active := false
	AssertFalse(_IP_TargetClose(Owner, Window), "a disposed owner ignores late events")
	AssertEqual(1, Window.Hidden, "without hiding again")
	AssertTrue(_IP_TargetOwnerCurrent({Active: true, Retired: false}), "live")
	AssertFalse(_IP_TargetOwnerCurrent({Active: false, Retired: false}), "disposed")
	AssertFalse(_IP_TargetOwnerCurrent({Active: true, Retired: true}), "retired")
}
Test("input probe: closing retires only its own window (input-probe-owner)", _IPPB_Close)

_IPPB_Skip() {
	Owner := {Active: false, Retired: false, Skipped: false}
	AssertFalse(_IP_TargetSkip(Owner), "a disposed owner cannot be skipped")
	AssertFalse(Owner.Skipped, "untouched")
	Owner := {Active: true, Retired: true, Skipped: false}
	AssertFalse(_IP_TargetSkip(Owner), "a closed window cannot be skipped")
	AssertFalse(Owner.Skipped, "untouched")
	Owner := {Active: true, Retired: false, Skipped: false}
	AssertTrue(_IP_TargetSkip(Owner), "skip accepted")
	AssertTrue(Owner.Skipped && Owner.Retired, "skipped and retired")
	Target := Map("owner", Owner)
	Result := Map("state", "aborted", "reason", "foreground", "pass", true)
	_IP_SkippedReason(Target, Result)
	AssertEqual("skipped", Result["reason"], "an unfinished run reports the skip")
	AssertFalse(Result["pass"], "and does not pass")
	Result := Map("state", "done", "reason", "", "pass", true)
	_IP_SkippedReason(Target, Result)
	AssertEqual("", Result["reason"], "a finished run keeps its result")
	AssertTrue(Result["pass"], "and its pass")
	Result := Map("state", "aborted", "reason", "paused", "pass", false)
	_IP_SkippedReason(Map("owner", {Skipped: false}), Result)
	AssertEqual("paused", Result["reason"], "no skip, no rewrite")
	_IP_SkippedReason(0, Result)
	AssertEqual("paused", Result["reason"], "no window, no rewrite")
}
Test("input probe: skipping is reported only for an unfinished run (input-probe-owner)", _IPPB_Skip)

_IPPB_Destroy() {
	Window := _IPPB_Window(), Skip := _IPPB_Window()
	Owner := {Active: true, Retired: false, CloseCallback: (*) => 0, SkipCallback: (*) => 0}
	_IP_DestroyTarget(Map("owner", Owner, "gui", Window, "skip", Skip))
	AssertFalse(Owner.Active, "authority ends")
	AssertEqual(0, Owner.CloseCallback, "close cycle broken")
	AssertEqual(0, Owner.SkipCallback, "skip cycle broken")
	AssertEqual("Close:0", Window.Events[1], "close handler removed")
	AssertEqual("Click:0", Skip.Events[1], "skip handler removed")
	AssertEqual(1, Window.Destroyed, "destroyed")
	Window := _IPPB_Window()
	Window.FailRemoval := true
	Owner := {Active: true, Retired: false, CloseCallback: (*) => 0, SkipCallback: 0}
	AssertThrows(() => _IP_DestroyTarget(Map("owner", Owner, "gui", Window)), "a removal failure surfaces")
	AssertEqual(1, Window.Destroyed, "the window is destroyed anyway")
}
Test("input probe: disposal breaks the callbacks and always destroys (input-probe-owner)", _IPPB_Destroy)

_IPPB_Authority() {
	Window := {Hwnd: 5}, Field := {Hwnd: 6}
	Owner := {Active: true, Retired: false, Gui: Window, Edit: Field, Hwnd: 5}
	Make() => {Active: true, HasParent: true, Parent: Owner, Target: Map("gui", Window, "edit", Field),
		Hwnd: 5, EditHwnd: 6, Refusal: "", Failure: 0}
	AssertEqual("", _IP_RepAuthority(Make()), "a matching live owner")
	Work := Make(), Work.Active := false
	AssertEqual("foreground", _IP_RepAuthority(Work), "a retired repetition")
	AssertEqual("foreground", Work.Refusal, "is remembered")
	Work := Make(), Work.Refusal := "paused"
	AssertEqual("paused", _IP_RepAuthority(Work), "a refusal is sticky")
	Work := Make(), Work.Failure := Error("rival boom")
	AssertThrows(() => _IP_RepAuthority(Work), "a rival failure is rethrown")
	for Name, Value in Map("Gui", {Hwnd: 5}, "Edit", {Hwnd: 6}, "Hwnd", 7, "Retired", true, "Active", false) {
		Saved := Owner.%Name%
		Owner.%Name% := Value
		AssertEqual("foreground", _IP_RepAuthority(Make()), "owner changed: " . Name)
		Owner.%Name% := Saved
	}
	Work := Make(), Work.Parent := {Active: true}
	AssertEqual("foreground", _IP_RepAuthority(Work), "a malformed owner")
	Work := Make(), Work.Parent := 0
	AssertEqual("foreground", _IP_RepAuthority(Work), "no owner")
	Work := Make(), Work.HasParent := false, Work.Parent := 0
	AssertEqual("", _IP_RepAuthority(Work), "a repetition without a parent needs none")
	Abort := _IP_RepAbort("paused")
	AssertEqual("paused", Abort["kind"], "abort kind")
	AssertEqual(0, Abort["lost"], "abort lost")
	AssertEqual(0, Abort["ret_us"], "abort return")
	AssertEqual(-1, Abort["settle_us"], "abort settle")
}
Test("input probe: repetition authority (input-probe-owner)", _IPPB_Authority)

_IPPB_RivalRefusals() {
	AssertFalse(_IP_RivalFire(), "a timer with no work does nothing")
	Failure := Error("first")
	Work := {Active: true, HasParent: false, Refusal: "", Failure: Failure}
	AssertFalse(_IP_RivalFire(Work), "a failed repetition sends nothing")
	AssertTrue(Work.Failure == Failure, "and keeps its first failure")
	Work := {Active: true, HasParent: false, Refusal: "foreground", Failure: 0}
	AssertFalse(_IP_RivalFire(Work), "a refused repetition sends nothing")
	AssertEqual(0, Work.Failure, "a refusal is not a failure")
	Work := {Active: true, HasParent: false, Refusal: "", Failure: 0, Hwnd: 1}
	AssertFalse(_IP_RivalFire(Work), "a timer failure is contained")
	AssertTrue(Work.Failure is Error, "and recorded for the repetition to rethrow")
}
Test("input probe: the rival key is withheld and failures are kept (input-probe-owner)", _IPPB_RivalRefusals)

_IPPB_SendRestores() {
	global _AHK_SendBatch
	PreviousLevel := A_SendLevel, PreviousCritical := A_IsCritical, PreviousBatch := _AHK_SendBatch
	Sentinel := (Keys) => 0
	try {
		SendLevel(3)
		_AHK_SendBatch := Sentinel
		; An empty payload reaches the primitives and types nothing.
		AssertTrue(_IP_Send("", "Event", true), "sent")
		AssertEqual(3, A_SendLevel, "send level restored")
		AssertEqual(PreviousCritical, A_IsCritical, "thread mode restored")
		AssertTrue(_IP_SendThroughFunnel("", "Event"), "funnel acknowledged")
		AssertTrue(_AHK_SendBatch == Sentinel, "the funnel primitive is restored")
		AssertEqual(PreviousCritical, A_IsCritical, "thread mode restored after the funnel")
	} finally {
		SendLevel(PreviousLevel)
		_AHK_SendBatch := PreviousBatch
		Critical(PreviousCritical)
	}
}
Test("input probe: sending restores the thread and the primitive (input-probe-owner)", _IPPB_SendRestores)
