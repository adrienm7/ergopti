; tests/unit/core/fs/test_storage_envelopes_and_private_store.ahk

; ==============================================================================
; MODULE: Storage Envelopes and Private Store
; DESCRIPTION:
; Pins the text each stored value becomes, since an older or newer version reads
; it back, and the private store of an isolated profile port by port. The registry
; is never reached: values go through the pure encoders or a file of the test.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\captured_log.ahk
#Include %A_LineFile%\..\scratch_folder.ahk





; ============================
; ============================
; ======= 1/ Envelopes =======
; ============================
; ============================

_StoEnv_Encodes() {
	Prefix := "__ERGOPTI_STORAGE_V1__:"
	for Row in [["", "s:"], ["a`nb", "s:a`nb"], ["5", "s:5"], [5, "i:5"], [-7, "i:-7"], [true, "i:1"], [1.5, "f:1.5"],
			["a" . Chr(0) . '"', 'q:"a\u0000\""'], [[], "j:[]"], [Map(), "j:{}"], [[1, "x", 2.5], 'j:[1,"x",2.5]'],
			[Map("a", 1, "b", [Map("c", "d")]), 'j:{"a":1,"b":[{"c":"d"}]}']]
		AssertEqual(Prefix . Row[2], _ST_EncodeValue(Row[1]), "value " . A_Index)
	for Value in [{}, Map(5, 1), [{}], Buffer(1)]
		AssertEqual("TypeError", CoreThrownType(_ST_EncodeValue, Value), "a value no version could read, case " . A_Index)
}
Test("storage envelope: each type has its own text", _StoEnv_Encodes)

_StoEnv_Decodes() {
	Prefix := "__ERGOPTI_STORAGE_V1__:"
	for Row in [["s:", "", "String"], ["s:i:5", "i:5", "String"], ["s: x ", " x ", "String"], ["i:5", 5, "Integer"],
			["i:-7", -7, "Integer"], ["f:1.5", 1.5, "Float"], ["f:2", 2.0, "Float"], ['q:"a\"b"', 'a"b', "String"]] {
		Value := _ST_DecodeValue(Prefix . Row[1])
		AssertEqual(Row[3], Type(Value), "the type of " . Row[1])
		AssertEqual(Row[2], Value, "the value of " . Row[1])
	}
	List := _ST_DecodeValue(Prefix . 'j:[1,"x"]')
	AssertTrue(List is Array && List.Length == 2 && List[1] == 1 && List[2] == "x")
	Table := _ST_DecodeValue(Prefix . 'j:{"a":2}')
	AssertTrue(Table is Map && Table.Count == 1 && Table["a"] == 2)
	AssertEqual("plain", _ST_DecodeValue("plain"), "a text of an older version")
	AssertEqual("__ERGOPTI_STORAGE_V2__:i:5", _ST_DecodeValue("__ERGOPTI_STORAGE_V2__:i:5"), "another prefix is a text")
	AssertEqual(5, _ST_DecodeValue(5), "a value that is no text")
	for Text in ["", "x:1", "S", "j:5", 'j:"a"', "q:5", "q:[]"]
		AssertEqual("ValueError", CoreThrownType(_ST_DecodeValue, Prefix . Text), "an unknown envelope: " . Text)
	for Text in ["i:x", "f:x", "j:{", "q:"]
		AssertTrue(CoreThrownType(_ST_DecodeValue, Prefix . Text) != "", "a damaged envelope: " . Text)
}
Test("storage envelope: each text gives its typed value back", _StoEnv_Decodes)

; A list nested Depth times.
_StoEnv_Nested(Depth) {
	Value := []
	loop Depth - 1
		Value := [Value]
	return Value
}

_StoEnv_Nesting() {
	Deepest := _ST_JsonEncode(_StoEnv_Nested(128))
	AssertEqual(256, StrLen(Deepest), "128 levels")
	AssertEqual("ValueError", CoreThrownType(_ST_JsonEncode, _StoEnv_Nested(129)), "one level more")
	Loop_ := []
	Loop_.Push(Loop_)
	Message := ""
	try _ST_JsonEncode(Loop_)
	catch as Err
		Message := Err.Message
	finally Loop_.Pop()
	AssertEqual("Storage values must not contain reference cycles.", Message)
	Shared := ["s"]
	AssertEqual('[["s"],["s"]]', _ST_JsonEncode([Shared, Shared]), "the same list twice is no cycle")
}
Test("storage envelope: nesting is bounded and cycles are refused", _StoEnv_Nesting)

_StoEnv_Names() {
	for Row in [["a", "a"], ["", ""], [5, "5"], [1.5, "1.5"]] {
		Accepted := _ST_TryNativeKeyName(Row[1], &Name)
		AssertTrue(Accepted is Integer && Accepted == 1, "name " . A_Index)
		AssertTrue(Name is String && Name == Row[2], "name " . A_Index . " as a text")
	}
	for Value in ["a" . Chr(0), Chr(0), [], Map()] {
		Name := "old"
		Refused := _ST_TryNativeKeyName(Value, &Name)
		AssertTrue(Refused is Integer && Refused == 0, "refused " . A_Index)
		AssertEqual("", Name, "and no name is given")
	}
}
Test("storage envelope: a name is a whole text", _StoEnv_Names)

; A public call over a refused name, without the registry.
_StoEnv_RefusedNames() {
	for Name in ["a" . Chr(0) . "b", []] {
		AssertFalse(ST_Set(Name, 1), "set")
		AssertEqual("default", ST_Get(Name, "default"), "get")
		AssertFalse(ST_Delete(Name), "delete")
		AssertFalse(ST_Has(Name), "has")
	}
	Written := []
	AssertFalse(_ST_SetWith("a", {}, (*) => (Written.Push(1), true)), "a value without a text")
	AssertEqual(0, Written.Length, "reaches no writer")
	AssertEqual(1, _ST_SetWith("name", 5, (Base, Name, Text) => (Written.Push(Base, Name, Text), 1)))
	AssertEqual(STORAGE_REG_BASE, Written[1])
	AssertEqual("name", Written[2])
	AssertEqual("__ERGOPTI_STORAGE_V1__:i:5", Written[3])
	AssertFalse(_ST_SetWith("name", 5, (*) => 0), "a writer that refuses")
}
Test("storage envelope: an unusable name or value writes nothing", _StoEnv_RefusedNames)

_StoEnv_Clear() {
	Deleted := []
	AssertEqual(1, _ST_ClearWith((*) => [{name: "a"}, {name: "b"}], (Name) => (Deleted.Push(Name), true)))
	AssertEqual(2, Deleted.Length)
	AssertEqual("a", Deleted[1])
	AssertEqual("b", Deleted[2])
	AssertEqual(0, _ST_ClearWith((*) => [{name: "a"}, {name: "b"}], (Name) => (Deleted.Push(Name), false)))
	AssertEqual(3, Deleted.Length, "a refusal stops the clear")
	Names := 0, Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(_ST_EnumerateKeys(&Names, (*) => [{}])))
	AssertEqual(0, Answers[1], "an inventory without names")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [storage]", "enumeration failed"))
}
Test("storage envelope: a clear deletes every name or stops", _StoEnv_Clear)





; ================================
; ================================
; ======= 2/ Private store =======
; ================================
; ================================

_StoEnv_PrivatePorts(Folder) {
	Path := Folder . "\deep\store.txt", Base := STORAGE_REG_BASE, Value := "old", Names := 0
	AssertEqual(0, _ST_PrivateTryRead(Path, Base, "a", &Value), "a fresh profile holds nothing")
	AssertEqual("", Value)
	AssertEqual(1, _ST_PrivateEnumerate(Path, Base, &Names))
	AssertEqual(0, Names.Length)
	AssertEqual(1, _ST_PrivateDelete(Path, Base, "a"), "nothing to delete")
	AssertEqual("", FileExist(Path), "and nothing written")
	AssertEqual(1, _ST_PrivateWrite(Path, Base, "b", "two`nlines"))
	AssertEqual(1, _ST_PrivateWrite(Path, Base, "a", 5))
	AssertEqual("ergopti-storage-private 1`nbase " . Base . '`n{"a":"5","b":"two\nlines"}`n', FSReadStrict(Path),
		"the whole file")
	AssertEqual(1, _ST_PrivateTryRead(Path, Base, "B", &Value), "a name in any case")
	AssertEqual("two`nlines", Value)
	AssertEqual("5", _ST_PrivateRead(Path, Base, "a"))
	AssertEqual(1, _ST_PrivateEnumerate(Path, Base, &Names))
	AssertEqual(2, Names.Length)
	AssertEqual("a", Names[1])
	AssertEqual("b", Names[2])
	AssertEqual(1, _ST_PrivateDelete(Path, Base, "A"))
	AssertEqual("ergopti-storage-private 1`nbase " . Base . '`n{"b":"two\nlines"}`n', FSReadStrict(Path))
	Number := 0
	try _ST_PrivateRead(Path, Base, "a")
	catch OSError as Err
		Number := Err.Number
	AssertEqual(2, Number, "an absent value is not found, as in the registry")
}
Test("storage private store: each port keeps the registry's contract",
	() => CoreScratchFolder(_StoEnv_PrivatePorts))

; What each port answers over one broken store: write, read, delete, inventory.
_StoEnv_Broken(Path, Base) {
	Value := 0, Names := 0, Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(_ST_PrivateWrite(Path, Base, "a", "x"),
		_ST_PrivateTryRead(Path, Base, "a", &Value), _ST_PrivateDelete(Path, Base, "a"), _ST_PrivateEnumerate(Path, Base, &Names)))
	Text := ""
	for Answer in Answers
		Text .= Answer
	AssertEqual("0000", Text, "every port refuses")
	AssertEqual("", Value)
	AssertEqual(0, Names.Length)
	AssertEqual(4, CoreCapturedLogCount(Lines, "[ERROR] [storage]", "private store"), "and says so")
	AssertEqual("ValueError", CoreThrownType(_ST_PrivateRead, Path, Base, "a"))
}

_StoEnv_BrokenStores(Folder) {
	Path := Folder . "\store.txt", Base := STORAGE_REG_BASE
	Head := "ergopti-storage-private 1`nbase " . Base . "`n"
	for Text in ["", "ergopti-storage-private 2`nbase " . Base . "`n{}", "ergopti-storage-private 1`nbase other`n{}",
			SubStr(Head, 1, -1), Head . "[]", Head . '{"a":5}', Head . '{"a":"1","A":"2"}'] {
		FileOpen(Path, "w", "UTF-8-RAW").Write(Text)
		_StoEnv_Broken(Path, Base)
		AssertEqual(Text, FileRead(Path, "UTF-8"), "the file is left as found, case " . A_Index)
	}
	FileOpen(Path, "w", "UTF-8-RAW").Write(StrReplace(Head, "`n", "`r`n") . '{"a":"5"}`r`n')
	AssertEqual("5", _ST_PrivateRead(Path, Base, "a"), "line ends do not matter")
	AssertEqual("ValueError", CoreThrownType(_ST_PrivateRequireBase, Base . "\x"), "another key")
	AssertEqual("", CoreThrownType(_ST_PrivateRequireBase, Base))
	Lines := CoreCapturedLog(() => _ST_PrivateWrite(Path, Base . "\x", "a", "6"))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [storage]", "stands for"), "a write for another key is refused")
	AssertEqual("5", _ST_PrivateRead(Path, Base, "a"))
	; A folder that cannot be written.
	CoreWriteHex(Folder . "\file", "")
	AssertEqual(0, _ST_PrivateWrite(Folder . "\file\store.txt", Base, "a", "6"))
}
Test("storage private store: a damaged file is refused and kept",
	() => CoreScratchFolder(_StoEnv_BrokenStores))

_StoEnv_Isolation(Folder) {
	global _DriverStartupSmokeDir
	Had := IsSet(_DriverStartupSmokeDir), Saved := Had ? _DriverStartupSmokeDir : ""
	Ports := Map("write", 1, "read", 2)
	try {
		_DriverStartupSmokeDir := ""
		AssertTrue(_ST_Isolate(Ports) == Ports, "a real profile keeps its ports")
		_DriverStartupSmokeDir := Folder
		AssertEqual(Folder . "\storage_private.txt", ST_PrivatePath())
		Lines := CoreCapturedLog(() => _ST_Isolate(Ports))
		AssertEqual(0, Lines.Length, "a read announces nothing")
		Lines := CoreCapturedLog(() => (_ST_Isolate(Ports, true), _ST_Isolate(Ports, true)))
		AssertEqual(1, CoreCapturedLogCount(Lines, "[INFO] [storage]", Folder . "\storage_private.txt"), "the store is told once")
		Isolated := _ST_Isolate(Ports)
		AssertEqual(2, Isolated.Count, "the asked ports only")
		AssertEqual(1, Isolated["write"].Call(STORAGE_REG_BASE, "a", "x"))
		AssertEqual("x", Isolated["read"].Call(STORAGE_REG_BASE, "a"))
		AssertEqual("ValueError", CoreThrownType(_ST_Isolate, Map("other", 1)), "a port without a private one")
	} finally
		_DriverStartupSmokeDir := Had ? Saved : unset
}
Test("storage private store: an isolated profile has no other port",
	() => CoreScratchFolder(_StoEnv_Isolation))





; ===================================
; ===================================
; ======= 3/ The port's shape =======
; ===================================
; ===================================

_StoEnv_PortChecks() {
	for Fn in [FSPortsCheck, FSPortsCheckCapabilities, FSPortsCheckOwner]
		for Value in [0, [], "x"]
			AssertEqual("TypeError", CoreThrownType(Fn, Value), Fn.Name . " over no map")
	Owner := Map()
	for Name in ["append", "configuration_ports", "delete", "exists", "read", "read_with_status", "write",
			"write_if_unchanged", "write_if_unchanged_admitted"]
		Owner[Name] := (*) => 0
	AssertTrue(FSPortsCheck(Owner) == Owner, "a complete owner is handed back")
	Broken := Owner.Clone(), Broken.Delete("append"), Broken["read"] := 5
	Message := ""
	try FSPortsCheck(Broken)
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("FileSystem lacks: append, read", Message)
	AssertEqual(0, FSPortsCheckCapabilities(Owner).Length, "no capability is needed")
	Owner["acquire_write_locks"] := (*) => 0
	try FSPortsCheckCapabilities(Owner)
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("WriteLease is offered by halves, it lacks: release_write_locks", Message)
	Owner["release_write_locks"] := (*) => 0
	Owner["publication_receipt_view"] := (*) => 0, Owner["publication_receipt_chain_restore"] := (*) => 0
	Offered := FSPortsCheckOwner(Owner)
	AssertEqual(2, Offered.Length)
	AssertEqual("PublicationReceipts", Offered[1], "in the order of their names")
	AssertEqual("WriteLease", Offered[2])
}
Test("file system port: an incomplete owner is refused by name", _StoEnv_PortChecks)

_StoEnv_ConfigurationOwner() {
	Ports := FSConfigurationPorts()
	AssertEqual(8, Ports.Count)
	for Name in ["remover", "admitted_remover", "exact_remover"]
		AssertEqual(0, Ports[Name], "Windows offers no " . Name)
}
Test("file system port: Windows offers no conditional removal", _StoEnv_ConfigurationOwner)
