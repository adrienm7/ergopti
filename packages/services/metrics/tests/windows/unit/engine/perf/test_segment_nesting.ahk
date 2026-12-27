; tests/unit/metrics/engine/perf/test_segment_nesting.ahk

; ==============================================================================
; MODULE: Segment Nesting Tests
; DESCRIPTION:
; Which piece of work a slow keystroke is blamed on when one ran inside another,
; how often the log says so, and what is named when the driver was held.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/perf_home.ahk

; A tracker over milliseconds; Said() answers its reports since the last call,
; "segment<parent own/total detail@time".
_PHN_Tracker() {
	Reports := []
	Context := {Tracker: HotPathNesting((Report, Now) => Reports.Push(Report.Segment . "<" . Report.Parent . " " . Round(Report.OwnMs, 1) . "/" . Round(Report.TotalMs, 1) . " " . Report.Detail . "@" . Round(Now, 1)), 1)}
	Context.Said := (*) => _PHN_Take(Reports)
	return Context
}
_PHN_Take(Reports) {
	Text := ""
	for Report in Reports
		Text .= (A_Index > 1 ? "|" : "") . Report
	Reports.Length := 0
	return Text
}





; ============================
; ============================
; ======= 1/ The stack =======
; ============================
; ============================

_PHN_Blame() {
	Context := _PHN_Tracker(), Stack := Context.Tracker, Said := Context.Said
	AssertEqual("0 10 2", Stack.Open(0) . " " . Stack.Open(10) . " " . Stack.Depth)
	AssertEqual("1 1 ", Stack.Close("child", 10, 30, 5, "d") . " " . Stack.Depth . " " . Said(), "its parent is not known yet")
	AssertEqual("1 0 child<parent 20.0/20.0 d@40.0|parent<none 20.0/40.0 @40.0", Stack.Close("parent", 0, 40, 5) . " " . Stack.Depth . " " . Said())
	Stack.Open(0), Stack.Open(1)
	AssertEqual("1 0 child<parent 38.0/38.0 @40.0", Stack.Close("child", 1, 39, 5) . " " . Stack.Close("parent", 0, 40, 5) . " " . Said(), "a parent is not slow for its child's time")
	Stack.Open(0)
	AssertEqual("0  1 a<none 5.1/5.1 @5.1", Stack.Close("a", 0, 5, 5) . " " . Said() . " " . (Stack.Open(0), Stack.Close("a", 0, 5.1, 5)) . " " . Said(), "at its limit it is not slow")
	; Two children one after the other, and one within the other.
	Stack.Open(0), Stack.Open(1), Stack.Close("b", 1, 11, 50), Stack.Open(11), Stack.Close("c", 11, 21, 50)
	AssertEqual("1 a<none 10.0/30.0 @30.0", Stack.Close("a", 0, 30, 9) . " " . Said())
	Stack.Open(0), Stack.Open(1), Stack.Open(2)
	Stack.Close("c", 2, 12, 5), Stack.Close("b", 1, 22, 5)
	AssertEqual("c<b 10.0/10.0 @22.0", Said(), "a report goes out as soon as its parent is known")
	Stack.Close("a", 0, 23, 50)
	AssertEqual("b<a 11.0/21.0 @23.0", Said())
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		Stack.Open(0), Stack.Close("a", 0, 9, 5), First := A_IsCritical, Stack.Open(0), Stack.Sweep(), Second := A_IsCritical
		Critical(Previous)
		AssertEqual(Before . " " . Before, First . " " . Second)
	}
}
Test("Segment nesting: a slow part is blamed, not what waited for it (nesting-blame)", _PHN_Blame)

_PHN_Short() {
	Context := _PHN_Tracker(), Stack := Context.Tracker, Said := Context.Said
	Stack.Open(0), Stack.Open(1)
	AssertEqual("0 1 0", Stack.Close("child", 1, 1.9, 5) . " " . Stack.Depth . " " . Stack.Nested[1], "under a millisecond nobody is billed")
	Stack.Open(2)
	AssertEqual("0 1 1", Stack.Close("child", 2, 3, 5) . " " . Stack.Depth . " " . Stack.Nested[1])
	Stack.Open(3)
	AssertEqual("1 1.5", Stack.Close("child", 3, 3.5, 0.4) . " " . Stack.Nested[1], "but a short one can be slow")
	AssertEqual("0 child<parent 0.5/0.5 @0.6", Stack.Close("parent", 0, 0.6, 5) . " " . Said(), "a short parent still names it")
	AssertEqual("0 0", Stack.Close("alone", 0, 0.5, 5) . " " . Stack.Depth)
	Stack.Open(0)
	AssertEqual("0 1", Stack.Close("other", 5, 5.5, 5) . " " . Stack.Depth, "a segment that was not on top closes no other")
	AssertEqual("1 1 0.5", Stack.Close("other", 5, 15, 5) . " " . Stack.Depth . " " . Stack.Nested[1] - 10)
}
Test("Segment nesting: short parts cost and bill nothing (nesting-short)", _PHN_Short)

_PHN_Spans() {
	Context := _PHN_Tracker(), Stack := Context.Tracker, Said := Context.Said
	Stack.Open(0), Stack.Open(1), Stack.Open(2)
	Stack.Close("deep", 2, 12, 5)
	AssertEqual("0 1 10 ", Stack.Close("step", 1, 21, "") . " " . Stack.Depth . " " . Stack.Nested[1] . " " . Said())
	AssertEqual("1 deep<whole 10.0/10.0 @30.0|whole<none 20.0/30.0 @30.0", Stack.Close("whole", 0, 30, 5) . " " . Said(), "a step's time stays its whole's own")
	Stack.Open(0)
	AssertEqual("0 0 ", Stack.Close("step", 0, 0.5, "") . " " . Stack.Depth . " " . Said())
	Stack.Open(0), Stack.Open(1), Stack.Close("deep", 1, 11, 5)
	AssertEqual("0 deep<none 10.0/10.0 @20.0", Stack.Close("step", 0, 20, "") . " " . Said(), "a step alone has no name to give")
}
Test("Segment nesting: a step is part of what it belongs to (nesting-steps)", _PHN_Spans)

_PHN_Left() {
	Context := _PHN_Tracker(), Stack := Context.Tracker, Said := Context.Said
	Stack.Open(0), Stack.Open(5), Stack.Open(10), Stack.Close("deep", 10, 30, 5)
	AssertEqual("1 0 deep<whole 20.0/20.0 @50.0|whole<none 30.0/50.0 @50.0", Stack.Close("whole", 0, 50, 5) . " " . Stack.Depth . " " . Said(), "one left open by an error goes with the one around it")
	Stack.Open(0), Stack.Nested[1] := 0
	Stack.Close("whole", 0, 20, 5)
	AssertEqual("whole<none 20.0/20.0 @20.0", Said(), "and leaves no time behind")
	Stack.Open(3), Stack.Open(5), Stack.Open(6), Stack.Close("deep", 6, 26, 5)
	AssertEqual("2 0 0 deep<none 20.0/20.0 @5.0", Stack.Sweep() . " " . Stack.Depth . " " . Stack.Nested[1] . " " . Said())
	AssertEqual("0 ", Stack.Sweep() . " " . Said())
	Stack.Open(0), Stack.Open(1)
	AssertEqual("1 0 inner<outer 29.0/29.0 @30.0", Stack.Close("inner", 1, 30, 5) . " " . Stack.Close("outer", 0, 30, 5) . " " . Said(), "the next ones carry nothing of it")
	Halves := HotPathNesting((Report, Now) => AssertEqual("deep 20.0 5.0", Report.Segment . " " . Report.OwnMs . " " . Now), 0.5)
	Halves.Open(6), Halves.Open(10), Halves.Close("deep", 10, 50, 5)
	AssertEqual("6 1", Halves.Starts[1] . " " . Halves.Depth)
	Halves.Open(10)
	AssertEqual(2, Halves.Sweep(), "told in milliseconds, whatever the clock's own unit")
	loop 32
		Stack.Open(A_Index)
	AssertEqual("32 33 1 33", Stack.Depth . " " . Stack.Open(33) . " " . Stack.Depth . " " . Stack.Starts[1], "a stack that never closes starts over")
}
Test("Segment nesting: what was left open is forgotten, its reports are not (nesting-left)", _PHN_Left)





; ==========================
; ==========================
; ======= 2/ The log =======
; ==========================
; ==========================

_PHN_Gate() {
	Gate := HotPathSlowGate()
	AssertEqual("0 -1 -1 2 0 -1 1", Gate.Admit("a", 0) . " " . Gate.Admit("a", 1) . " " . Gate.Admit("a", 9999) . " " . Gate.Admit("a", 10000) . " " . Gate.Admit("a", 20000) . " " . Gate.Admit("a", 20001) . " " . Gate.Admit("a", 30000))
	AssertEqual("0", Gate.Admit("b", 30000), "each segment has its own count")
	Gate.Admit("b", 30001), Gate.Reset()
	AssertEqual("0", Gate.Admit("b", 30002))
}
Test("Segment nesting: one line in ten seconds, with those left out (nesting-gate)", _PHN_Gate)

_PHN_Told(Home) {
	Report(Name, Own, Now, Detail := "") => _HotPathReportSlow({Segment: Name, Parent: "p", OwnMs: Own, TotalMs: Own + 1, Detail: Detail}, Now)
	Report("a", 6, 0, "x + y")
	AssertEqual("WARNING Slow a: 6.00 ms own, 7.00 ms total, parent p (0 similar since the last line).|WARNING Slow a detail: x + y.", PerfHome_Logged(Home))
	Report("a", 9, 5), Report("a", 8, 6)
	AssertEqual("", PerfHome_Logged(Home))
	Report("a", 7, 10000)
	AssertEqual("WARNING Slow a: 7.00 ms own, 8.00 ms total, parent p (2 similar since the last line).", PerfHome_Logged(Home))
	Held := HotPath_TakeStallCulprit()
	AssertEqual("a 9 10 p 0", Held.Segment . " " . Held.OwnMs . " " . Held.TotalMs . " " . Held.Parent . " " . HotPath_TakeStallCulprit(), "the slowest of all, told or not, once")
}
Test("Segment nesting: a slow part is told and remembered (nesting-told)", PerfHome_Run.Bind(_PHN_Told))

_PHN_Timers(Home) {
	Owner := _HotPathNestingOwner()
	for Wrong in [0, "x", {}]
		AssertThrows(HotPath_TimerSpan.Bind("t", Wrong))
	Held(Culprit) => IsObject(Culprit) ? Culprit.Segment . " " . Round(Culprit.OwnMs) . " " . Round(Culprit.TotalMs) . " " . Culprit.Parent : Culprit
	Lasting(Ms, More := (*) => 0) => (Args*) => (Owner.TimerSpan.Start := PerfHome_Ago(Ms), More(), Args.Length)
	AssertEqual("2 0 0", HotPath_TimerSpan("t", Lasting(4)).Call(1, 2) . " " . Held(HotPath_TakeStallCulprit()) . " " . Held(Owner.TimerSpan))
	AssertEqual("0 t 6 6 timer", HotPath_TimerSpan("t", Lasting(6)).Call() . " " . Held(HotPath_TakeStallCulprit()))
	Owner.Culprit := {Segment: "s", OwnMs: 7, TotalMs: 8, Parent: "p"}
	HotPath_TimerSpan("t", Lasting(6)).Call()
	AssertEqual("s 7 8 p", Held(Owner.Culprit))
	HotPath_TimerSpan("t", Lasting(9)).Call()
	AssertEqual("t 9 9 timer", Held(HotPath_TakeStallCulprit()))
	Seen := []
	HotPath_TimerSpan("out", Lasting(3, () => (HotPath_TimerSpan("in", Lasting(2, () => Seen.Push(Held(HotPath_TakeStallCulprit())))).Call(), Seen.Push(Owner.TimerSpan.Segment)))).Call()
	AssertEqual("in (still running) 2 2 timer out", Seen[1] . " " . Seen[2], "the one under way is named")
	HotPath_TimerSpan("t", Lasting(3, () => (Owner.Culprit := {Segment: "s", OwnMs: 7, TotalMs: 8, Parent: "p"}, Seen.Push(Held(HotPath_TakeStallCulprit()))))).Call()
	AssertEqual("s 7 8 p", Seen[3], "unless something slower ran")
	Failing(*) {
		Owner.TimerSpan.Start := PerfHome_Ago(8)
		throw Error("tick")
	}
	AssertThrows(HotPath_TimerSpan("t", Failing))
	AssertEqual("0 t 8 8 timer", Held(Owner.TimerSpan) . " " . Held(HotPath_TakeStallCulprit()), "a tick that fails is timed too")
	HotPath_NoteWinEvent(), HotPath_NoteWinEvent()
	AssertEqual("2 0", HotPath_TakeWinEvents() . " " . HotPath_TakeWinEvents())
}
Test("Segment nesting: a held driver names the timer that ran (nesting-timers)", PerfHome_Run.Bind(_PHN_Timers))
