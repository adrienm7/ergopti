; tests/unit/core/fs/refusals/test_storage_and_folder_refusals.ahk

; ==============================================================================
; MODULE: Storage And Folder Refusals
; DESCRIPTION:
; What the storage, folder, port and drive adapters say when they refuse: the
; value, the store or the variable at fault is named in the error or in the log.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\scratch_folder.ahk
#Include %A_LineFile%\..\..\captured_log.ahk

_StoRef_Said(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}
_StoRef_Expect(Rows) {
	for Row in Rows
		AssertEqual(Row[1], _StoRef_Said(Row[2], Row[3]*))
}





; =============================
; =============================
; ======= 1/ The values =======
; =============================
; =============================

_StoRef_Values() {
	Envelope := StrReplace(_ST_EncodeValue(1), "i:1")
	Cycle := [], Cycle.Push(Cycle)
	_StoRef_Expect([
		["TypeError: Storage values must be strings, numbers, Maps, or Arrays.", _ST_EncodeValue, [{}]],
		["TypeError: Nested Storage values must be strings, numbers, Maps, or Arrays.", _ST_EncodeValue, [[{}]]],
		["TypeError: Storage object keys must be strings.", _ST_EncodeValue, [Map(1, "a")]],
		["ValueError: Storage values must not contain reference cycles.", _ST_EncodeValue, [Cycle]],
		["ValueError: Storage quoted scalar envelope must contain a JSON String.", _ST_DecodeValue, [Envelope . "q:1"]],
		["ValueError: Storage JSON envelope must contain an object or array.", _ST_DecodeValue, [Envelope . "j:1"]],
		["ValueError: Unknown Storage value envelope.", _ST_DecodeValue, [Envelope . "z:1"]]
	])
	Cycle.Pop()
}
Test("storage refusals: a value that cannot be kept says why (storage-refusals)", _StoRef_Values)

_StoRef_Nested(Depth, Named) {
	Value := "leaf"
	loop Depth
		Value := Named ? Map("k", Value) : [Value]
	return Value
}
_StoRef_Depth() {
	for Named in [false, true] {
		AssertEqual("accepted", _StoRef_Said(_ST_EncodeValue, _StoRef_Nested(128, Named)), "128 levels are kept")
		AssertEqual("ValueError: Storage value exceeds the JSON nesting limit.",
			_StoRef_Said(_ST_EncodeValue, _StoRef_Nested(129, Named)), "one more could not be read again")
	}
}
Test("storage refusals: 128 levels are kept, 129 refused (storage-refusals)", _StoRef_Depth)





; ============================
; ============================
; ======= 2/ The store =======
; ============================
; ============================

; Runs Body(Folder) in a profile whose store is a file of a scratch folder.
_StoRef_Isolated(Body, Folder) {
	global _DriverStartupSmokeDir
	Had := IsSet(_DriverStartupSmokeDir), Saved := Had ? _DriverStartupSmokeDir : ""
	try {
		_DriverStartupSmokeDir := Folder
		return Body.Call(Folder)
	} finally
		_DriverStartupSmokeDir := Had ? Saved : unset
}

_StoRef_Ports(Folder) {
	Path := ST_PrivatePath()
	Lines := CoreCapturedLog(() => (ST_Set("a", 5), ST_Set("a", 6)))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[INFO] [storage]", Path), "the first write alone tells where it goes")
	AssertEqual(6, ST_Get("a", 0))
	AssertEqual(1, _ST_PrivateWrite(Path, STORAGE_REG_BASE, "odd", StrReplace(_ST_EncodeValue(1), "i:1", "z:1")))
	Odd := ST_ReadExact("odd")
	AssertTrue(IsObject(Odd) && !Odd.Ok, "a value of no known kind is unreadable")
	AssertEqual(1, ST_Delete("odd"))
	Port := ADAPTER_STORAGE
	AssertEqual(1, Port["set"].Call("b", "x"))
	AssertEqual("x", Port["get"].Call("b", 0))
	AssertEqual(1, Port["has"].Call("b"))
	AssertEqual("a,b", Port["keys"].Call()[1] . "," . Port["keys"].Call()[2])
	AssertEqual(1, Port["delete"].Call("b"))
	AssertEqual(0, Port["has"].Call("b"))
	AssertEqual(1, Port["clear"].Call())
	AssertEqual(0, Port["keys"].Call().Length)
	Missing := ST_ReadExact("b")
	AssertTrue(Missing.Ok && Missing.Value == "", "an absent value is no failure")
}
Test("storage refusals: every port of an isolated profile works on its own store (storage-refusals)",
	() => CoreScratchFolder(_StoRef_Isolated.Bind(_StoRef_Ports)))

_StoRef_DeletionFirst(Folder) {
	Lines := CoreCapturedLog(() => ST_Delete("a"))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[INFO] [storage]", ST_PrivatePath()), "a deletion changes the store as a write does")
}
Test("storage refusals: a deletion tells which store it reaches too (storage-refusals)",
	() => CoreScratchFolder(_StoRef_Isolated.Bind(_StoRef_DeletionFirst)))

_StoRef_Unreadable(Folder) {
	Path := ST_PrivatePath()
	Head := ST_PrivateHeader() . "`nbase " . STORAGE_REG_BASE . "`n", Name := "the private store '" . Path . "' "
	for Row in [["x", "has no valid header"], [Head . "[]", "holds no object"], [Head . '{"a":5}', "holds an invalid value a"]] {
		FileOpen(Path, "w", "UTF-8-RAW").Write(Row[1])
		AssertEqual("ValueError: " . Name . Row[2], _StoRef_Said(_ST_PrivateLoad, Path))
		Exact := ST_ReadExact("a")
		AssertTrue(IsObject(Exact) && !Exact.Ok, "an unreadable store is not an absent value")
	}
	Lines := CoreCapturedLog(() => ST_Keys())
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [storage]", "The native registry value-name inventory could not be completely read."))
	AssertEqual("ValueError: The storage adapter has no private port named other.", _StoRef_Said(_ST_Isolate, Map("other", 1)))
	FileDelete(Path)
	; A folder stands where the file should be: it can be neither read nor replaced.
	DirCreate(Path)
	AssertContains(_StoRef_Said(_ST_PrivateSave, Path, Map()), Name . "could not be written")
}
Test("storage refusals: a damaged store is named with its fault (storage-refusals)",
	() => CoreScratchFolder(_StoRef_Isolated.Bind(_StoRef_Unreadable)))

_StoRef_OtherBase(Folder) {
	Path := ST_PrivatePath()
	Other := STORAGE_REG_BASE . "\x", Said := "The private store stands for " . STORAGE_REG_BASE . " only."
	AssertEqual("\Storage", SubStr(STORAGE_REG_BASE, -8))
	AssertEqual(1, _ST_PrivateWrite(Path, STORAGE_REG_BASE, "a", "1"))
	AssertEqual("ValueError: " . Said, _StoRef_Said(_ST_PrivateRead, Path, Other, "a"))
	for Work in [(*) => _ST_PrivateTryRead(Path, Other, "a", &Value), (*) => _ST_PrivateDelete(Path, Other, "a"),
			(*) => _ST_PrivateEnumerate(Path, Other, &Names)] {
		Answers := []
		Lines := CoreCapturedLog(((Port, Into) => Into.Push(Port.Call())).Bind(Work, Answers))
		AssertEqual(0, Answers[1], "case " . A_Index)
		AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [storage]", Said), "case " . A_Index)
	}
	AssertEqual("1", _ST_PrivateRead(Path, STORAGE_REG_BASE, "a"), "nothing was deleted")
}
Test("storage refusals: the store of one key answers for no other (storage-refusals)",
	() => CoreScratchFolder(_StoRef_Isolated.Bind(_StoRef_OtherBase)))

; A profile whose folder is no text: every port raises, no caller may.
_StoRef_Raises() {
	Answers := []
	Lines := CoreCapturedLog(() => _StoRef_Isolated((*) => Answers.Push(ST_Delete("a"), ST_Has("a"), ST_Set("a", 1), ST_Get("a", "d")), {}))
	AssertEqual("000d", Answers[1] . Answers[2] . Answers[3] . Answers[4])
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [storage]", "ST_Delete failed for 'a': "))
}
Test("storage refusals: a store that cannot even be named answers for nothing (storage-refusals)", _StoRef_Raises)





; ==============================
; ==============================
; ======= 3/ The folders =======
; ==============================
; ==============================

_StoRef_Folders() {
	Name := "ERGO_TEST_FOLDER_BASE"
	EnvSet(Name, "")
	AssertTrue(RegExMatch(_StoRef_Said(AppFoldersBase, Name), "^Error: %" . Name . "% is empty: the \w+ folders cannot be resolved\.\z") > 0)
	try {
		for Text in ["C:\base", "C:\base\", "C:\base/", "C:\base\/\"] {
			EnvSet(Name, Text)
			AssertEqual("C:\base", AppFoldersBase(Name), Text)
		}
	} finally
		EnvSet(Name, "")
	Root := EnvGet(AppDirsWindowsCacheBaseEnv())
	AssertEqual(RTrim(Root, "\") . "\" . AppDirsWindowsCacheRelative() . "\", AppFoldersCacheDir())
	Root := EnvGet(AppDirsWindowsConfigBaseEnv())
	AssertEqual(RTrim(Root, "\") . "\" . AppDirsWindowsConfigRelative() . "\", AppFoldersDefaultConfigDir())
}
Test("folder refusals: a folder follows its variable, and an empty one is named (folder-refusals)", _StoRef_Folders)

_StoRef_Owners() {
	_StoRef_Expect([
		["TypeError: FileSystem must be a Map", FSPortsCheck, [[]]],
		["TypeError: FileSystem must be a Map", FSPortsCheckCapabilities, [[]]],
		["ValueError: A drive type query requires a drive root.", FSDriveType, [""]],
		["ValueError: A drive type query requires a drive root.", FSDriveType, [5]]
	])
}
Test("folder refusals: a port owner or a drive root of another type is refused (folder-refusals)", _StoRef_Owners)
