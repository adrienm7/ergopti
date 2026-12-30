; tests/unit/metrics/engine/perf/test_phase_summary.ahk

; ==============================================================================
; MODULE: Phase Summary Tests
; DESCRIPTION:
; What the log says of the driver's longer pieces of work: how often each ran,
; how long it took, which were running when the driver was held, and when the
; summary is due.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/perf_home.ahk

; A store over a clock the test moves, writing its lines into an Array.
_PST_Store() {
	Context := {Clock: 1000, Info: true, Lines: []}
	Context.Store := PhaseStatsStore(() => Context.Info, (Template, Args*) => Context.Lines.Push(Format(Template, Args*)), () => Context.Clock)
	return Context
}
_PST_Figures(Store, Name) {
	Figures := Store.Figures(Name)
	return Figures ? Figures.N . " " . Figures.TotalMs . " " . Figures.MaxMs : 0
}





; ==========================
; ==========================
; ======= 1/ Figures =======
; ==========================
; ==========================

_PST_Added() {
	Context := _PST_Store(), Store := Context.Store
	for Ms in [3, 7, 7, 5]
		Store.Add("a.b", Ms)
	Store.Add("A.b", 1), Store.Add("a.c", 0)
	AssertEqual("4 22 7|1 1 1|1 0 0|0", _PST_Figures(Store, "a.b") . "|" . _PST_Figures(Store, "A.b") . "|" . _PST_Figures(Store, "a.c") . "|" . _PST_Figures(Store, "a"))
	Context.Clock := 1250
	AssertEqual("1250 250 1 250 250", Store.Now() . " " . Store.Stop("s", 1000) . " " . _PST_Figures(Store, "s"))
	AssertEqual(0, Store.Counter("n"))
	Store.Count("n"), Store.Count("n", 4), Store.Count("m", 2)
	AssertEqual("5 2", Store.Counter("n") . " " . Store.Counter("m"))
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		Store.Add("a.b", 1), First := A_IsCritical, Store.Flush(1), Second := A_IsCritical
		Critical(Previous)
		AssertEqual(Before . " " . Before, First . " " . Second)
	}
	Store.Add("a.b", 9), Store.Count("n"), Store.Reset()
	AssertEqual("0 0 ", _PST_Figures(Store, "a.b") . " " . Store.Counter("n") . " " . Store.RecentSince(0))
}
Test("Phase summary: each piece of work is counted, added up and compared (phase-figures)", _PST_Added)

_PST_Recent() {
	Context := _PST_Store(), Store := Context.Store
	Store.Add("short", 1.99), Store.Add("edge", 2)
	AssertEqual("edge=2.0 ms", Store.RecentSince(1000), "from two milliseconds on, and from that very moment on")
	AssertEqual("", Store.RecentSince(1001))
	Context.Clock := 2000
	for Index, Ms in [4, 9, 4, 30, 6, 5, 3]
		Store.Add("p" . Index, Ms)
	AssertEqual("p4=30.0 ms, p2=9.0 ms, p5=6.0 ms, p6=5.0 ms, p1=4.0 ms", Store.RecentSince(1500), "the five longest, equal ones in their order")
	Store.Reset()
	loop 33
		Context.Clock := A_Index, Store.Add("q" . A_Index, A_Index = 1 ? 90 : A_Index = 2 ? 80 : A_Index = 32 ? 70 : 3)
	AssertEqual("q2=80.0 ms, ", SubStr(Store.RecentSince(0), 1, 12), "the last thirty-two are kept")
	AssertEqual("q33=3.0 ms", Store.RecentSince(33))
	loop 32
		Context.Clock := 100 + A_Index, Store.Add("r" . A_Index, 5)
	AssertFalse(InStr(Store.RecentSince(0), "q"), "a second round replaces them all, the last one too")
	AssertEqual("r32=5.0 ms", Store.RecentSince(132))
}
Test("Phase summary: a held driver names the long work of that time (phase-recent)", _PST_Recent)





; ==========================
; ==========================
; ======= 2/ Summary =======
; ==========================
; ==========================

_PST_Lines() {
	Context := _PST_Store(), Store := Context.Store
	Flush(Seconds := 60.9) {
		Count := Store.Flush(Seconds), Text := Count
		for Line in Context.Lines
			Text .= "|" . Line
		Context.Lines := []
		return Text
	}
	AssertEqual("0", Flush())
	Store.Add("b.x", 1), Store.Add("b.x", 2), Store.Add("b.y", 9), Store.Add("alone", 4), Store.Add("a.b.c", 5), Store.Count("b.n", 2), Store.Count("b.m", 3), Store.Count("z.k")
	AssertEqual("4|Phase summary [a] over 60 s: b.c n=1 mean=5.00 max=5.00 total=5.0 ms.|Phase summary [b] over 60 s: y n=1 mean=9.00 max=9.00 total=9.0 ms | x n=2 mean=1.50 max=2.00 total=3.0 ms | #m=3 | #n=2."
		. "|Phase summary [misc] over 60 s: alone n=1 mean=4.00 max=4.00 total=4.0 ms.|Phase summary [z] over 60 s: #k=1.", Flush())
	AssertEqual("0", Flush(), "said once")
	loop 25
		Store.Add("f." . A_Index, 100 - A_Index)
	Text := Flush()
	AssertTrue(InStr(Text, " 24 n=1") && !InStr(Text, " 25 n=1"), "the twenty-four busiest")
	Context.Info := false, Store.Add("b.x", 1), Store.Count("b.n")
	AssertEqual("0 0 0", Flush() . " " . _PST_Figures(Store, "b.x") . " " . Store.Counter("b.n"))
}
Test("Phase summary: one line a family, its busiest work first (phase-lines)", _PST_Lines)

_PST_Names() {
	AssertEqual("a misc misc", _PhaseStatsFamily("a.b.c") . " " . _PhaseStatsFamily("ab") . " " . _PhaseStatsFamily(""))
	AssertEqual("b.c ab", _PhaseStatsLeaf("a.b.c") . " " . _PhaseStatsLeaf("ab"))
	Items := [{V: 1, K: "a"}, {V: 3, K: "b"}, {V: 2, K: "c"}, {V: 3, K: "d"}]
	_PhaseStatsSortDescending(Items, "V"), Text := ""
	for Item in Items
		Text .= Item.K
	AssertEqual("bdca", Text)
}
Test("Phase summary: a name's family is what precedes its first dot (phase-names)", _PST_Names)

_PST_Due(Home) {
	; Kept, so that no later store takes its place in memory
	static Stores := []
	Context := _PST_Store(), Store := Context.Store
	Stores.Push(Store)
	Store.Add("a.b", 1)
	AssertEqual("0 0 1", PhaseStats_MaybeFlush(Store, 500000) . " " . PhaseStats_MaybeFlush(Store, 799999) . " " . PhaseStats_MaybeFlush(Store, 800999))
	AssertEqual("Phase summary [a] over 300 s: b n=1 mean=1.00 max=1.00 total=1.0 ms.", Context.Lines[1])
	AssertEqual("0 1", PhaseStats_MaybeFlush(Store, 1100998) . " " . PhaseStats_MaybeFlush(Store, 1100999), "counted from the last one")
	Context.Clock := 1400999
	AssertEqual("1 0", PhaseStats_MaybeFlush(Store) . " " . PhaseStats_MaybeFlush(Store), "by the store's own clock")
	Other := _PST_Store(), Stores.Push(Other.Store)
	AssertEqual(0, PhaseStats_MaybeFlush(Other.Store, 9000000), "each store has its own time")
}
Test("Phase summary: due every five minutes (phase-due)", PerfHome_Run.Bind(_PST_Due))

_PST_Own(Home) {
	global _LOGGER_INFO_ENABLED
	Store := PhaseStats(), Saved := [Store.Phases, Store.Counters, Store.Ring, Store.RingHead]
	AssertTrue(PhaseStats() == Store, "one for the driver")
	try {
		Store.Reset()
		Before := BootClockWallMs(), Start := PhaseStats_Now()
		Took := PhaseStats_Stop("perf_home.stop", Start - 50), After := BootClockWallMs()
		AssertTrue(Start >= Before && Took >= 50 && Took <= After - Start + 50, "timed by the computer's own clock")
		AssertEqual(Took, Store.Figures("perf_home.stop").TotalMs)
		PhaseStats_AddMs("perf_home.add", 7)
		AssertEqual("1 7 7", _PST_Figures(Store, "perf_home.add"))
		Store.Reset(), Store.Add("perf_home.add", 7)
		AssertEqual("1 INFO Phase summary [perf_home] over 9 s: add n=1 mean=7.00 max=7.00 total=7.0 ms.", Store.Flush(9) . " " . PerfHome_Logged(Home))
		Store.Add("perf_home.add", 7), _LOGGER_INFO_ENABLED := false
		AssertEqual("0 ", Store.Flush(9) . " " . PerfHome_Logged(Home))
	} finally Store.Phases := Saved[1], Store.Counters := Saved[2], Store.Ring := Saved[3], Store.RingHead := Saved[4]
}
Test("Phase summary: the driver's own figures reach its log (phase-own)", PerfHome_Run.Bind(_PST_Own))
