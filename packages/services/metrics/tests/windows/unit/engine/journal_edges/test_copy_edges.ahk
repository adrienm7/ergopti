; tests/unit/metrics/engine/journal_edges/test_copy_edges.ahk

; ==============================================================================
; MODULE: Dashboard Copy Edge Tests
; DESCRIPTION:
; The files a dashboard's reads leave and the copies kept in memory: whose they are,
; which of them a deletion of the history removes, and what the next read finds. The
; names on the keys of the heatmap are played on a keyboard of the test's own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk





; ===================================
; ===================================
; ======= 1/ Whose file it is =======
; ===================================
; ===================================

_CPE_Owners(Home) {
	Path := Home.Root . "blob.json", Mine := Path . "." . A_ScriptHwnd . "-7.tmp"
	FileAppend("typed words", Mine)
	AssertEqual("1 1", _KLPF_DropLeftWrites(Path) . " " . FSExists(Mine), "this driver's own write holds nothing back")
	; No process can have this number: it proves nothing about who owns the file
	Folder := Home.Root . "stages"
	DirCreate(Folder)
	Beyond := Folder . "\ergopti_studio_ngrams.stage.4294967296.01234567-0123-0123-0123-0123456789AB.1.json"
	FileAppend("typed words", Beyond)
	AssertEqual("1 1", KLPF_ReapOrphanPrivateReads(Folder) . " " . FSExists(Beyond))
}
Test("Copy edges: a file is removed only when its owner is known to be gone (copy-edge-owners)", PrefetchHome_Run.Bind(_CPE_Owners))

; The debts are read and settled in one piece each: a timer cannot come in between.
class _CPE_Debts extends Map {
	static Seen := ""
	Has(Key) {
		_CPE_Debts.Seen .= A_IsCritical ? "h" : "-"
		return super.Has(Key)
	}
	Count {
		get {
			_CPE_Debts.Seen .= A_IsCritical ? "c" : "-"
			return super.Count
		}
	}
}
_CPE_Whole(Home) {
	global _KLPF_CLEANUP_DEBTS
	Debts := _CPE_Debts(), _CPE_Debts.Seen := ""
	Debts["a"] := Map("path", "a", "delete", (*) => true)
	_KLPF_CLEANUP_DEBTS := Debts
	Previous := Critical("Off")
	try AssertEqual("1 hc 0", KLPF_RetryPrivateStageCleanup() . " " . _CPE_Debts.Seen . " " . A_IsCritical)
	finally Critical(Previous)
}
Test("Copy edges: a debt is settled in one piece (copy-edge-whole)", PrefetchHome_Run.Bind(_CPE_Whole))

_CPE_Writes(Home) {
	Path := Home.Root . "blob.json", Best := 1000
	loop 10 {
		Start := A_TickCount
		AssertEqual(1, KLPF_WriteAtomic(Path, "x" . A_Index))
		Best := Min(Best, A_TickCount - Start)
	}
	AssertTrue(Best < 45, "a write that works does not wait for a second try: " . Best)
	; Without a folder there is no file to look beside
	SplitPath(A_Temp, , , , , &Drive)
	Left := Drive . "\ergopti_copy_edge_" . A_ScriptHwnd . ".4294967280-1.tmp", Folder := A_WorkingDir
	try FileAppend("x", Left)
	catch OSError
		TestNotExecuted("This account may not write at the top of its drive.")
	try {
		FileSetTime("20200101", Left, "M")
		SetWorkingDir(A_Temp)
		_KLPF_ReapStaleTemps("ergopti_copy_edge_" . A_ScriptHwnd, 60000)
		AssertEqual(1, FSExists(Left), "a name alone names no folder")
	} finally {
		SetWorkingDir(Folder)
		FSDelete(Left)
	}
}
Test("Copy edges: a write is made at once, beside its own file (copy-edge-writes)", PrefetchHome_Run.Bind(_CPE_Writes))





; ===================================
; ===================================
; ======= 2/ What a read says =======
; ===================================
; ===================================

_CPE_Forgotten(Home) {
	global KLPF_LAST_JSON, KLPF_MANIFEST_CACHE
	Image := KLR_CachePath(Home.Root), Path := KLPF_PrefetchPath("typing", Home.Root)
	SplitPath(Image, , &Folder)
	DirCreate(Folder)
	try {
		for Keep in [false, true] {
			FileAppend("typed words", Image)
			KLPF_LAST_JSON[Path] := "typed words", KLPF_LAST_JSON["other"] := "kept", KLPF_MANIFEST_CACHE := Map("day", Map())
			AssertEqual(1, Keep ? KLPF_ForgetPurged(Home.Root, true) : KLPF_ForgetPurged(Home.Root))
			AssertEqual(Keep, FSExists(Image), "an image goes unless it applied the deletion")
			AssertEqual("0 kept 0", KLPF_LAST_JSON.Has(Path) . " " . KLPF_LAST_JSON["other"] . " " . IsSet(KLPF_MANIFEST_CACHE), "nor is it kept in memory")
			FSDelete(Image)
		}
	} finally FSDelete(Image)
}
Test("Copy edges: a deletion reaches the image and the memory (copy-edge-forgotten)", PrefetchHome_Run.Bind(_CPE_Forgotten))

_CPE_Default(Home) {
	global KLPF_LAST_JSON, _SharedDir
	Day := FormatTime(, "yyyy-MM-dd")
	ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch(Day, ReaderLedger_Typing(1, Day, "a.exe", "ab")))
	Said := []
	for Mode in ["full", ""] {
		Path := Home.Root . "read" . A_Index . ".json", KLPF_LAST_JSON := Map()
		AssertEqual(1, Mode = "" ? KLPF_BuildAndWriteToPath("typing", Home.Root, Path, Home.Log) : KLPF_BuildAndWriteToPath("typing", Home.Root, Path, Home.Log, Mode))
		Said.Push(KLPF_LAST_JSON.Count . " " . FileRead(Path, "UTF-8"))
	}
	AssertEqual(Said[1], Said[2], "a read is whole unless less is asked for")
	Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db)
		ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", 3)
		AssertContains(KLPF_BuildPartialJson("apps", Db, Map()), '"metrics_manifest":' . KLR_BuildManifestJson(Db), "a preview says what the whole read says")
	} finally SQLite_Close(Db)
	; A store that cannot be built saves nothing of what came before
	KLR_ResetCache()
	Saved := _SharedDir, Privacy := _LoggerPrivacyState(), Admitted := Privacy["root"]
	try {
		_SharedDir := Home.Root . "nothing", Privacy["root"] := _SharedDir
		KLRCache.deferred_save := Map("md", Home.Root)
		AssertEqual("0 0", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Root . "read.json", Home.Log) . " " . IsObject(KLRCache.deferred_save))
	} finally _SharedDir := Saved, Privacy["root"] := Admitted
}
Test("Copy edges: a read is whole, or saves nothing (copy-edge-default)", PrefetchHome_Run.Bind(_CPE_Default))





; =============================
; =============================
; ======= 3/ Key labels =======
; =============================
; =============================

; A keyboard whose every key has a number and types what Typed gives for it: a character,
; with the high bit for a dead key.
_CPE_Labels(Typed) {
	Said := Map()
	for Code, Label in KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? Code : Kind = 2 ? Typed.Call(Code) : 0)
		Said[Code] := Label
	return Said
}
_CPE_Keys() {
	; What the page draws itself: Escape, Backspace, Tab, Enter, the modifiers, the
	; space bar, Caps Lock and the function keys
	Drawn := Map()
	for Code in [1, 14, 15, 28, 29, 42, 54, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 87]
		Drawn[Code] := true
	Labels := _CPE_Labels((Code) => 0x100 + Code)
	loop 88 {
		Named := Labels.Has(String(A_Index))
		AssertEqual(Drawn.Has(A_Index) || A_Index = 88 ? 0 : 1, Named, "key " . A_Index)
		if Named
			AssertEqual(Chr(0x100 + A_Index), Labels[String(A_Index)])
	}
	Label(Raw) => _CPE_Labels((*) => Raw).Get("16", "none")
	AssertEqual("é", Label(0xE9))
	AssertEqual("¨", Label(0x800000A8), "a dead key shows its accent")
	AssertEqual("¨", Label(0x800080A8), "whatever its class")
	AssertEqual(Chr(0xAC01), Label(0xAC01), "a Korean letter is no dead key")
	AssertEqual(Chr(1), Label(1))
	AssertEqual(0, KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? 0 : 97).Count, "a key the layout does not have")
	AssertEqual(0, KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? 0 : 97).Count, "a key the layout does not have")
	AssertEqual(0, KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? 0 : 97).Count, "a key the layout does not have")
	AssertEqual(0, KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? 0 : 97).Count, "a key the layout does not have")
	AssertEqual(0, KLPF_SystemKeycodeLayout((Code, Kind, *) => Kind = 3 ? 0 : 97).Count, "a key the layout does not have")
	AssertEqual("none none", Label(0) . " " . Label(0x80000000), "a key that types nothing has no label")
}
Test("Copy edges: every key of the heatmap has its label (copy-edge-keys)", _CPE_Keys)
