; tests/unit/updater/engine/test_release_list_copy.ahk

; ==============================================================================
; MODULE: Stored Release List Tests
; DESCRIPTION:
; The copy of the release list a start reads back, so that its first check costs
; the server nothing: when it is written, when it is refused, and what the log
; says when the disk does not follow.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

_UpdCopy_Text(Etag := '"a"', Body := "[]", Url := "") {
	return UPDATER_LIST_CACHE_MAGIC . "`n" . (Url == "" ? Updater_ReleaseApiUrl() : Url) . "`n" . Etag . "`n" . Body
}

_UpdCopy_Write(Path, Text) {
	DirCreate(RegExReplace(Path, "\\[^\\]*$"))
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}





; ==============================
; ==============================
; ======= 1/ Its content =======
; ==============================
; ==============================

_UpdCopy_Parse() {
	Url := "test://list"
	Entry := _Updater_ParseListCache(_UpdCopy_Text('"a"', "[`n{}]`n", Url), Url)
	AssertEqual('"a"', Entry.Etag)
	AssertEqual("[`n{}]`n", Entry.Json, "the list keeps its own lines")
	Refused := [0, "", UPDATER_LIST_CACHE_MAGIC . "`n" . Url . '`n"a"', _UpdCopy_Text("", "[]", Url),
		_UpdCopy_Text('"a"', "{}", Url), _UpdCopy_Text('"a"', "[", Url), _UpdCopy_Text('"a"', "", Url),
		_UpdCopy_Text('"a"', "[]", "test://other"), "x" . _UpdCopy_Text('"a"', "[]", Url)]
	for Index, Text in Refused
		AssertEqual(0, _Updater_ParseListCache(Text, Url), "copy " . Index . " is not a whole list of this address")
	AssertEqual(0, _Updater_ParseListCache(UPDATER_LIST_CACHE_MAGIC . '`n`n"a"`n[]', ""), "no address is no address")
}
Test("Stored release list: only a whole copy of this address counts (release-list-copy)", _UpdCopy_Parse)

_UpdCopy_Location() {
	global _UpdaterListCacheDir, UPDATER_LIST_CACHE_FILE
	Saved := _UpdaterListCacheDir
	try {
		_UpdaterListCacheDir := ""
		AssertEqual(AppFoldersRoot() . "updater\" . UPDATER_LIST_CACHE_FILE, _Updater_ListCachePath())
		for Dir in ["C:\x", "C:\x\", "C:\x/"] {
			_UpdaterListCacheDir := Dir
			AssertEqual("C:\x\" . UPDATER_LIST_CACHE_FILE, _Updater_ListCachePath())
		}
	} finally _UpdaterListCacheDir := Saved
}
Test("Stored release list: it lives in the updater's own folder (release-list-copy)", _UpdCopy_Location)





; =============================
; =============================
; ======= 2/ Reading it =======
; =============================
; =============================

_UpdCopy_Read() {
	global _UpdaterFetchCache
	Body(Path) {
		Url := Updater_ReleaseApiUrl()
		Entry := 0
		Log() {
			UpdaterListCache_Restart()
			return UpdaterLog_Of(() => Entry := _Updater_FetchCacheEntry("main", Url))
		}
		AssertEqual("", Log(), "a first start has no copy and says nothing")
		AssertEqual(0, Entry)
		_UpdCopy_Write(Path, _UpdCopy_Text())
		AssertEqual(0, _Updater_FetchCacheEntry("main", Url), "the disk is read once per start")
		AssertEqual("[DEBUG] [Updater] Loaded the stored release list copy (2 bytes).`n", Log())
		AssertEqual('"a"', Entry.Etag)
		AssertEqual(ObjPtr(Entry), ObjPtr(_UpdaterFetchCache["main"]), "the session keeps it")
		AssertEqual(ObjPtr(Entry), ObjPtr(_Updater_FetchCacheEntry("dev", Url)), "every channel reads the same list")
		UpdaterListCache_Restart()
		AssertEqual(0, _Updater_FetchCacheEntry("main", "test://other"), "another address never reads the disk")
		AssertTrue(FileExist(Path) != "", "and leaves the copy where it is")
		_UpdCopy_Write(Path, "damaged")
		AssertEqual("[WARNING] [Updater] Discarded the corrupt or foreign release list copy '" . Path . "'.`n", Log())
		AssertEqual(0, Entry)
		AssertFalse(FileExist(Path), "a damaged copy goes away")
	}
	UpdaterListCache_With(Body)
}
Test("Stored release list: a start reads it once and drops a damaged one (release-list-copy)", _UpdCopy_Read)

_UpdCopy_ReadFailures() {
	Body(Path) {
		Url := Updater_ReleaseApiUrl()
		Entry := "unset"
		Log() {
			UpdaterListCache_Restart()
			return UpdaterLog_Of(() => Entry := _Updater_LoadListDiskEntry(Url))
		}
		_UpdCopy_Write(Path, "damaged")
		Text := UpdaterDouble_During([FSDelete, (*) => false], Log)
		AssertContains(Text, "[ERROR] [Updater] The corrupt release list copy '" . Path . "' could not be removed.`n")
		AssertEqual(0, Entry)
		Unreadable(*) {
			throw Error("the disk is busy")
		}
		Text := UpdaterDouble_During([FSReadStrict, Unreadable], Log)
		AssertEqual("[ERROR] [Updater] The stored release list copy could not be read: the disk is busy.`n", Text)
		AssertEqual(0, Entry)
		AssertTrue(FileExist(Path) != "", "an unreadable copy is left for a later start")
	}
	UpdaterListCache_With(Body)
}
Test("Stored release list: a disk that does not follow is told in the log (release-list-copy)", _UpdCopy_ReadFailures)





; =============================
; =============================
; ======= 3/ Writing it =======
; =============================
; =============================

_UpdCopy_Save() {
	Body(Path) {
		Url := Updater_ReleaseApiUrl()
		Saved := ""
		Log(Etag, Json := "[]", Address := Url, Clock := 0) => UpdaterLog_Of(
			() => Saved := _Updater_PersistListCache(Address, Etag, Json, Clock))
		AssertEqual("", Log('"a"', "[]", "test://other"))
		AssertFalse(Saved, "another address is not kept")
		AssertEqual("", Log('"a"', "{}"))
		AssertFalse(Saved, "a document that is no list is not kept")
		AssertFalse(FileExist(Path))
		AssertEqual("[DEBUG] [Updater] Saved the release list copy (2 bytes).`n", Log('"a"'))
		AssertTrue(Saved)
		AssertEqual(_UpdCopy_Text(), FileRead(Path, "UTF-8"))
		AssertEqual("", Log('"a"', "[{}]"), "the same validator is the same list")
		AssertTrue(Saved)
		AssertEqual(_UpdCopy_Text(), FileRead(Path, "UTF-8"))
		Refused := "[ERROR] [Updater] The release list copy could not be saved; this session keeps it: "
		AssertEqual(Refused . "The release-list stage clock must be callable or zero..`n", Log('"b"', , , "now"))
		AssertFalse(Saved)
		AssertEqual(Refused . "The release-list stage clock must be callable or zero..`n", Log('"b"', , , 1))
		for Tick in [-1, "7"]
			AssertEqual(Refused . "The release-list stage clock must return a nonnegative integer..`n",
				_UpdCopy_WithTick(Log, Tick))
		AssertEqual(_UpdCopy_Text(), FileRead(Path, "UTF-8"), "a refused save leaves the previous copy")
		_UpdCopy_WithTick(Log, 0)
		AssertTrue(Saved, "the clock may start at zero")
		AssertEqual(_UpdCopy_Text('"b"'), FileRead(Path, "UTF-8"))
		_UpdCopy_FullDisk(Log, Refused)
		AssertFalse(Saved)
	}
	UpdaterListCache_With(Body)
}

_UpdCopy_WithTick(Log, Tick) => Log('"b"', , , () => Tick)

; The stage another program holds stands for a disk that refuses the write.
_UpdCopy_FullDisk(Log, Refused) {
	Path := _Updater_ListCachePath() . ".5.tmp"
	FileAppend("other", Path)
	AssertContains(Log('"c"', , , () => 5), Refused . "the release-list stage could not be published: ")
	AssertEqual("other", FileRead(Path))
}
Test("Stored release list: it is rewritten when the server's list changed (release-list-copy)", _UpdCopy_Save)
