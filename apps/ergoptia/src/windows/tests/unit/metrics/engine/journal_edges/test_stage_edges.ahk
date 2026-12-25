; tests/unit/metrics/engine/journal_edges/test_stage_edges.ahk

; ==============================================================================
; MODULE: Private Stage Edge Tests
; DESCRIPTION:
; What a worker leaves behind: the files of a dead one are removed at the next
; start, a folder that leads elsewhere is not followed, and a look for a finished
; read ends with it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../../support/metrics/walker_batch.ahk
#Include ../../../../support/metrics/prefetch_home.ahk

; No process has this number.
global _PXS_DEAD := 0xFFFFFFFF
_PXS_Range(Home) => KLPF_RequestRange("typing", Home.Root, Map("start_date", "", "end_date", "", "apps", []), 0, Home.Listen)

; The stage a request writes, as if a dead process had asked for it.
_PXS_Orphan(Home, Ask, Key) {
	AssertEqual(1, Ask())
	Stage := KLPFWorker.jobs[Key]["stage"]
	KLPF_CancelAll(), PrefetchHome_Heard(Home)
	return StrReplace(Stage, ".stage." . KLPFWorker.process_id . ".", ".stage." . _PXS_DEAD . ".")
}

_PXS_Start(Home) {
	Query := Map("start_date", "", "end_date", "", "apps", [])
	Range := _PXS_Orphan(Home, _PXS_Range.Bind(Home), "range:typing")
	Usage := _PXS_Orphan(Home, () => KLPF_RequestHotstringUsage(Home.Root, Query, Home.Listen), "usage:typing")
	Read := _PXS_Orphan(Home, () => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen), "apps")
	Mount := Range . ".mount"
	try {
		for Path in [Range, Usage, Read]
			FileAppend("x", Path)
		DirCreate(Mount), FileAppend("x", Mount . "\range.json")
		AssertEqual(1, KLPF_InitializeCleanup())
		AssertEqual("0 0 0 0", FSExists(Range) . " " . FSExists(Usage) . " " . FSExists(Read) . " " . (DirExist(Mount) ? 1 : 0), "each kind of file goes")
	} finally {
		for Path in [Range, Usage, Read]
			FSDelete(Path)
		if DirExist(Mount)
			DirDelete(Mount, true)
	}
}
Test("Stage edges: the next start removes what a dead driver left (stage-edge-start)", PrefetchHome_Run.Bind(_PXS_Start))

_PXS_Linked(Home) {
	Name := RegExReplace(_PXS_Orphan(Home, _PXS_Range.Bind(Home), "range:typing"), "^.*\\") . ".mount"
	Outside := Home.Root . "outside", Link := Home.Root . "in\" . Name
	DirCreate(Outside), DirCreate(Home.Root . "in"), FileAppend("mine", Outside . "\range.json")
	RunWait('"' . A_ComSpec . '" /D /C mklink /J "' . Link . '" "' . Outside . '"', , "Hide")
	; Wine answers a success without making one, so the link itself is looked at
	if !InStr(FileExist(Link), "L")
		TestNotExecuted("This host makes no folder that leads elsewhere.")
	try {
		AssertEqual(1, KLPF_ReapOrphanRangeMounts(Home.Root . "in"))
		AssertEqual("mine", FileRead(Outside . "\range.json"), "a file elsewhere stays")
	} finally DirDelete(Link)
}
Test("Stage edges: a folder that leads elsewhere is not followed (stage-edge-linked)", PrefetchHome_Run.Bind(_PXS_Linked))

_PXS_Temps(Home) {
	Path := Home.Root . "blob.json", Old := Path . ".4294967280-1.tmp"
	Aged(Seconds) {
		FileAppend("x", Old)
		FileSetTime(DateAdd(A_Now, -Seconds, "Seconds"), Old, "M")
	}
	Aged(200000)
	AssertEqual("1 0", KLPF_WriteAtomic(Path, "new") . " " . FSExists(Old), "a write removes what a dead one left")
	Aged(100000)
	_KLPF_ReapStaleTemps(Path, 100050000)
	AssertEqual(1, FSExists(Old), "too young by a part of a minute")
	FileSetTime(DateAdd(A_Now, -120, "Seconds"), Old, "M")
	_KLPF_ReapStaleTemps(Path, 60000)
	AssertEqual(0, FSExists(Old), "two minutes are more than one")
	; Someone who reads the file for a moment does not stop its replacement
	Guard := FSOpenExclusiveGuard(Path)
	SetTimer(() => FSCloseExclusiveGuard(Guard), -1)
	AssertEqual("1 newer", KLPF_WriteAtomic(Path, "newer") . " " . FileRead(Path))
}
Test("Stage edges: a write is tried twice and cleans up (stage-edge-temps)", PrefetchHome_Run.Bind(_PXS_Temps))

_PXS_Retry(Home) {
	global _KLPF_CLEANUP_TIMER
	Other := Map()
	KLPFWorker.cleanup_schedule_fn := (*) => (_KLPF_CLEANUP_TIMER := Other, false)
	AssertEqual("0 1", _KLPF_ArmCleanupRetry() . " " . (_KLPF_CLEANUP_TIMER == Other), "a later try planned meanwhile stays")
}
Test("Stage edges: a refused try leaves the next one planned (stage-edge-retry)", PrefetchHome_Run.Bind(_PXS_Retry))

; Waits until Ready answers, for as long as a real process may take.
_PXS_Until(Ready) {
	Start := A_TickCount
	while !Ready() && A_TickCount - Start < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(-1)
	return Ready()
}

_PXS_Watched(Home) {
	AssertEqual(1, KLPF_RequestStudio(Home.Root, Home.Listen))
	Asked := Home.Watches.Length, Refused := []
	AssertEqual("1 " . Asked + 1, _KLPF_WatchStudioStage("studio:typing", 1) . " " . Home.Watches.Length)
	KLPFWorker.stage_watch_fn := (Callback, *) => (Refused.Push(Callback), false)
	AssertEqual("0 1", _KLPF_WatchStudioStage("studio:typing", 1) . " " . Refused.Length)
	KLPF_CancelAll(), PrefetchHome_Heard(Home), Refused[1].Call()
	AssertEqual(1, Refused.Length, "a watch that never began is not ended")
	; The system's own timer
	KLPFWorker.stage_watch_fn := 0
	AssertEqual(1, KLPF_RequestStudio(Home.Root, Home.Listen))
	FileAppend("read", KLPFWorker.jobs["studio:typing"]["stage"], "UTF-8-RAW")
	AssertTrue(_PXS_Until(() => Home.Heard.Length), "a finished read is found")
	AssertEqual("ok:read", PrefetchHome_Heard(Home))
	Ticks := 0, Passed := 0, Tick := () => Ticks += 1
	SetTimer(Tick, 1)
	AssertTrue(_PXS_Until(() => Ticks))
	AssertEqual(1, _KLPF_StopStudioStageWatch(Map("callback", Tick)))
	Ticks := 0, SetTimer(() => Passed := 1, -100)
	AssertTrue(_PXS_Until(() => Passed))
	AssertEqual(0, Ticks, "a watch that ended looks no more")
}
Test("Stage edges: a look for a read ends with it (stage-edge-watched)", PrefetchHome_Run.Bind(_PXS_Watched))

; A driver that is killed while a private read is on its way leaves the read's file
; in the temporary folder. The next start removes the dashboards' files, not these.
_PXS_LeftBehind(Home) {
	Studio := _PXS_Orphan(Home, () => KLPF_RequestStudio(Home.Root, Home.Listen), "studio:typing")
	Range := _PXS_Orphan(Home, _PXS_Range.Bind(Home), "range:typing") . ".123-4.tmp"
	Left := ""
	for Path in [Studio, Studio . ".123-4.tmp", Range] {
		FileAppend("typed words", Path)
		KLPF_InitializeCleanup()
		Left .= FSExists(Path) . " "
		FSDelete(Path)
	}
	AssertEqual("0 0 0 ", Left, "nothing a dead driver read stays")
}
Test("Stage edges: a dead driver's private reads go too (stage-edge-left)", PrefetchHome_Run.Bind(_PXS_LeftBehind))

; Windows gives the number of a dead driver to another program, after a restart above
; all: a file older than the program that has it now is no longer anyone's.
_PXS_Reused(Home) {
	Number := ".stage." . KLPFWorker.process_id . ".", Kinds := []
	for Path in [_PXS_Orphan(Home, _PXS_Range.Bind(Home), "range:typing"),
			_PXS_Orphan(Home, () => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen), "apps"),
			_PXS_Orphan(Home, () => KLPF_RequestStudio(Home.Root, Home.Listen), "studio:typing")]
		Kinds.Push(RegExReplace(StrReplace(Path, ".stage." . _PXS_DEAD . ".", Number), "(\.stage\.\d+\.)[0-9A-Fa-f]{8}", "$1FFFFFFFF"))
	Mount := Kinds[1] . ".mount", Left := ""
	try {
		for Old in [false, true] {
			for Path in Kinds
				FileAppend("typed words", Path)
			DirCreate(Mount), FileAppend("typed words", Mount . "\range.json")
			if Old
				for Path in Kinds
					FileSetTime("20010101", Path, "M")
			if Old
				FileSetTime("20010101", Mount, "M", "D")
			KLPF_InitializeCleanup()
			for Path in Kinds
				Left .= FSExists(Path)
			Left .= (DirExist(Mount) ? 1 : 0) . " "
			for Path in Kinds
				FSDelete(Path)
			if DirExist(Mount)
				DirDelete(Mount, true)
		}
	} finally {
		for Path in Kinds
			FSDelete(Path)
		if DirExist(Mount)
			DirDelete(Mount, true)
	}
	AssertEqual("1111 0000 ", Left, "a running driver keeps its files, a reused number keeps none")
}
Test("Stage edges: a number given again keeps no file (stage-edge-reused)", PrefetchHome_Run.Bind(_PXS_Reused))

; A program that belongs to someone else does not say when it started.
_PXS_Untold(Home) {
	Path := Home.Root . "read.json", Me := ProcessExist(), Untold := (*) => 0
	FileAppend("x", Path)
	AssertEqual(0, KL_LeftFiles_OwnerIsGone(Path, Me, Untold), "written since this computer started")
	FileSetTime("20010101", Path, "M")
	AssertEqual(1, KL_LeftFiles_OwnerIsGone(Path, Me, Untold), "older than this computer's start")
	AssertEqual("0 1", KL_LeftFiles_OwnerIsGone(Path . "x", Me) . " " . KL_LeftFiles_OwnerIsGone(Path . "x", _PXS_DEAD), "a file nobody can date")
	Now := KL_LeftFiles_Written(A_ScriptFullPath) && KL_LeftFiles_Started(Me)
	AssertTrue(KL_LeftFiles_Boot() < Now, "a program starts after the computer")
	AssertEqual(0, KL_LeftFiles_Started(_PXS_DEAD))
}
Test("Stage edges: a program that says nothing is judged by the computer's start (stage-edge-untold)", PrefetchHome_Run.Bind(_PXS_Untold))
