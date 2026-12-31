; tests/unit/metrics/engine/journal_edges/test_stage_edges.ahk

; ==============================================================================
; MODULE: Private Stage Edge Tests
; DESCRIPTION:
; What a worker leaves behind: the files of a dead one are removed at the next
; start, a folder that leads elsewhere is not followed, and a look for a finished
; read ends with it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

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

; Ten digits can say more than a process number holds: such a name proves nothing.
_PXS_NoSuchProcess(Home) {
	Folder := Home.Root . "in", Id := "12345678-1234-1234-1234-123456789abc"
	Mount(Pid) => Folder . "\ergopti_metrics_range_typing.stage." . Pid . "." . Id . ".1.json.mount"
	Stage(Pid) => Folder . "\ergopti_metrics_prefetch_v3_" . Format("{:064}", 1) . "_typing.json.stage." . Pid . "." . Id . ".1"
	Read(Pid) => Folder . "\ergopti_studio_ngrams.stage." . Pid . "." . Id . ".1.json"
	DirCreate(Folder)
	for Pid in [_PXS_DEAD, "4294967296", "9999999999"]
		DirCreate(Mount(Pid)), FileAppend("x", Mount(Pid) . "\range.json"), FileAppend("x", Stage(Pid)), FileAppend("x", Read(Pid))
	AssertEqual("1 1 1", KLPF_ReapOrphanRangeMounts(Folder) . " " . KLPF_ReapOrphanPrefetchStages(Folder) . " " . KLPF_ReapOrphanPrivateReads(Folder))
	Left(Pid) => (DirExist(Mount(Pid)) ? 1 : 0) . FSExists(Stage(Pid)) . FSExists(Read(Pid))
	AssertEqual("000 111 111", Left(_PXS_DEAD) . " " . Left("4294967296") . " " . Left("9999999999"))
}
Test("Stage edges: a file of no possible process is left alone (stage-edge-number)", PrefetchHome_Run.Bind(_PXS_NoSuchProcess))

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
	Plain := Home.Root . "mutated", Old := Plain . ".4294967280-1.tmp"
	Aged(120)
	_KLPF_ReapStaleTemps(Plain, 60000)
	AssertEqual(0, FSExists(Old), "whatever the name of the file")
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
; all: a file older than this computer's start is then no longer anyone's.
_PXS_Reused(Home) {
	Run('"' . A_ComSpec . '" /D /C pause', , "Hide", &Other)
	try {
		AssertEqual("1111 0000", _PXS_Kept(Home, Other), "a running program keeps its files, a number given again keeps none")
		AssertEqual("1111 0000", _PXS_Kept(Home, KLPFWorker.process_id, "FFFFFFFF"), "this driver has the number of one that died")
		; A clock set back makes this driver's own files look older than itself
		AssertEqual("1111 1111", _PXS_Kept(Home, KLPFWorker.process_id), "its own files stay whatever the clock says")
	} finally ProcessClose(Other)
}

; Which files of a driver stay, "range apps studio folder", written now then long ago.
; @param Start {String} Eight digits that replace the first ones of its identity.
_PXS_Kept(Home, Number, Start := "") {
	Kinds := [], Left := ""
	for Path in [_PXS_Orphan(Home, _PXS_Range.Bind(Home), "range:typing"),
			_PXS_Orphan(Home, () => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen), "apps"),
			_PXS_Orphan(Home, () => KLPF_RequestStudio(Home.Root, Home.Listen), "studio:typing")] {
		Path := StrReplace(Path, ".stage." . _PXS_DEAD . ".", ".stage." . Number . ".")
		Kinds.Push(Start = "" ? Path : RegExReplace(Path, "(\.stage\.\d+\.)[0-9A-Fa-f]{8}", "${1}" . Start))
	}
	Mount := Kinds[1] . ".mount"
	Clear() {
		for Path in Kinds
			FSDelete(Path)
		if DirExist(Mount)
			DirDelete(Mount, true)
	}
	try {
		for Old in [false, true] {
			for Path in Kinds
				FileAppend("typed words", Path)
			DirCreate(Mount), FileAppend("typed words", Mount . "\range.json")
			if Old {
				for Path in Kinds
					FileSetTime("20010101", Path, "M")
				FileSetTime("20010101", Mount, "M", "D")
			}
			KLPF_InitializeCleanup()
			for Path in Kinds
				Left .= FSExists(Path)
			Left .= (DirExist(Mount) ? 1 : 0) . (Old ? "" : " ")
			Clear()
		}
	} finally Clear()
	return Left
}
Test("Stage edges: a number given again keeps no file (stage-edge-reused)", PrefetchHome_Run.Bind(_PXS_Reused))

; Neither the clock nor a program that does not say when it started makes a file left.
_PXS_Untold(Home) {
	Path := Home.Root . "read.json", Me := ProcessExist(), Untold := (*) => 0, Younger := (*) => 0x7FFFFFFFFFFFFFFF
	FileAppend("x", Path)
	AssertEqual("0 0", KL_LeftFiles_OwnerIsGone(Path, Me, Untold) . " " . KL_LeftFiles_OwnerIsGone(Path, Me, Younger),
		"written since this computer started")
	FileSetTime("20010101", Path, "M")
	Older := (*) => KL_LeftFiles_Written(Path) - 1
	AssertEqual("1 1 0", KL_LeftFiles_OwnerIsGone(Path, Me, Untold) . " " . KL_LeftFiles_OwnerIsGone(Path, Me, Younger)
		. " " . KL_LeftFiles_OwnerIsGone(Path, Me, Older), "older than this computer's start, and than its program")
	AssertEqual("0 1", KL_LeftFiles_OwnerIsGone(Path . "x", Me) . " " . KL_LeftFiles_OwnerIsGone(Path . "x", _PXS_DEAD), "a file nobody can date")
	AssertTrue(KL_LeftFiles_Boot() < KL_LeftFiles_Started(Me), "a program starts after the computer")
	AssertEqual(0, KL_LeftFiles_Started(_PXS_DEAD))
}
Test("Stage edges: a clock that moved makes no file left (stage-edge-untold)", PrefetchHome_Run.Bind(_PXS_Untold))
