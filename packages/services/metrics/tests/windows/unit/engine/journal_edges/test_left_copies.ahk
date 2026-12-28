; tests/unit/metrics/engine/journal_edges/test_left_copies.ahk

; ==============================================================================
; MODULE: Copies a Killed Driver Left Tests
; DESCRIPTION:
; A driver that is killed while it writes leaves files that hold typed words under a
; name nobody reads again. The next start removes them, and so does a deletion of the
; history; what a running program is still writing stays until it ends.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

; No process and no window has this number.
global _KLC_DEAD := 0xFFFFFFFF

; Which of these are still there, one digit each.
_KLC_Left(Paths) {
	Left := ""
	for Path in Paths
		Left .= FileExist(Path) ? 1 : 0
	return Left
}

_KLC_Work(Home) {
	Folder(Name) => AppFoldersRoot() . "transfer-" . Name
	Id := "0123456789abcdef"
	Paths := [Folder(_KLC_DEAD . "-" . Id), Folder(Id), Folder(ProcessExist() . "-" . Id), Folder(_KLC_DEAD . "-mine"), Folder("notes")]
	try {
		for Path in Paths
			DirCreate(Path . "\files"), FileAppend("typed words", Path . "\files\data.sql")
		AssertEqual(1, KLPF_InitializeCleanup())
		AssertEqual("00111", _KLC_Left(Paths), "a dead driver's go, this driver's and other names stay")
		FileSetTime("20010101", Paths[3], "M", "D")
		KLPF_InitializeCleanup()
		AssertEqual("0", _KLC_Left([Paths[3]]), "a number given again owns nothing older than the computer's start")
		; Held by another program: tried again until it goes
		DirCreate(Paths[1]), FileAppend("typed words", Paths[1] . "\payload")
		Guard := FSOpenExclusiveGuard(Paths[1] . "\payload")
		try {
			KLPF_InitializeCleanup()
			AssertEqual("1", _KLC_Left([Paths[1] . "\payload"]))
		} finally FSCloseExclusiveGuard(Guard)
		KLPF_RetryPrivateStageCleanup()
		AssertEqual("0", _KLC_Left([Paths[1]]))
	} finally {
		for Path in Paths
			if DirExist(Path)
				DirDelete(Path, true)
	}
}
Test("Left copies: the work folder of a transfer that was cut goes at the next start (left-transfer)",
	PrefetchHome_Run.Bind(_KLC_Work))

; Every copy of the store, under the names an unfinished write gives it.
_KLC_Names(Home, Window) {
	Names := []
	for Path in [KLR_StudioSnapshotPath(Home.Root), KLPF_RebuildProgressPath(Home.Root), KLPF_PrefetchPath("typing", Home.Root),
		KLPF_PrefetchPath("apps", Home.Root), KLPF_PartialSnapshotPath("typing", Home.Root), KLPF_PartialSnapshotPath("apps", Home.Root)]
		Names.Push(Path . "." . Window . "-7.tmp")
	Stage := KLR_CachePath(Home.Root) . ".stage." . Window . ".88"
	Names.Push(Stage, Stage . "-journal")
	return Names
}

_KLC_Write(Paths) {
	for Path in Paths {
		SplitPath(Path, , &Folder)
		DirCreate(Folder), FSDelete(Path)
		FileAppend("typed words", Path)
	}
}

_KLC_Unfinished(Home) {
	Dead := _KLC_Names(Home, _KLC_DEAD), Mine := _KLC_Names(Home, A_ScriptHwnd)
	Other := [Dead[1] . ".x", KLPF_PrefetchPath("typing", Home.Root . "other") . "." . _KLC_DEAD . "-7.tmp"]
	try {
		for Remove in [() => KLPF_ReapLeftCopies(Home.Root), () => KLPF_ForgetPurged(Home.Root), () => KLPF_ForgetPurged(Home.Root, true)] {
			_KLC_Write(Dead), _KLC_Write(Mine), _KLC_Write(Other)
			Remove.Call()
			AssertEqual("00000000 11111111 11", _KLC_Left(Dead) . " " . _KLC_Left(Mine) . " " . _KLC_Left(Other), "way " . A_Index)
		}
	} finally {
		for Paths in [Dead, Mine, Other]
			for Path in Paths
				FSDelete(Path)
	}
}
Test("Left copies: an unfinished write goes at the start and with the history (left-unfinished)",
	PrefetchHome_Run.Bind(_KLC_Unfinished))

; A worker that is still ending may finish its write: the deletion waits for it.
_KLC_StillWriting(Home) {
	Worker := Gui()
	Living := _KLC_Names(Home, Worker.Hwnd)
	try {
		_KLC_Write(Living)
		KLPF_ReapLeftCopies(Home.Root)
		AssertEqual("0 11111111", KLPF_ForgetPurged(Home.Root) . " " . _KLC_Left(Living), "it is not done yet")
		Worker.Destroy()
		KLPF_RetryPrivateStageCleanup()
		AssertEqual("00000000", _KLC_Left(Living))
	} finally {
		for Path in Living
			FSDelete(Path)
	}
}
Test("Left copies: a deletion waits for a write that is not over (left-still-writing)",
	PrefetchHome_Run.Bind(_KLC_StillWriting))
