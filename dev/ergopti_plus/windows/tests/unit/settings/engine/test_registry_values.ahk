; tests/unit/settings/engine/test_registry_values.ahk

; ==============================================================================
; MODULE: Registry Write, Delete and Inventory Answers
; DESCRIPTION:
; What each registry helper stores, returns and refuses, against a private
; per-test key that is removed afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_RGV_WithKey(Body) {
	Key := "HKCU\Software\RegistryValuesTest_" . A_ScriptHwnd . "_" . A_TickCount
	try Body.Call(Key)
	finally {
		try RegDeleteKey(Key)
	}
}





; ==========================
; ==========================
; ======= 2/ Answers =======
; ==========================
; ==========================

_RGV_WriteAndRead(Key) {
	AssertTrue(Reg_WriteString(Key, "s", "text"))
	AssertTrue(Reg_WriteExpandString(Key, "e", "%TEMP%\x"))
	AssertTrue(Reg_WriteDword(Key, "d", 42))
	AssertEqual("REG_SZ", _RGV_TypeOf(Key, "s"))
	AssertEqual("REG_EXPAND_SZ", _RGV_TypeOf(Key, "e"))
	AssertEqual("REG_DWORD", _RGV_TypeOf(Key, "d"))
	AssertEqual("text", Reg_Read(Key, "s", "fallback"))
	AssertEqual("%TEMP%\x", Reg_Read(Key, "e"))
	AssertEqual(42, Reg_ReadDword(Key, "d", 7))
	AssertEqual(7, Reg_ReadDword(Key, "s", 7), "text is not a number")
	Value := "before"
	AssertTrue(Reg_TryRead(Key, "s", &Value))
	AssertEqual("text", Value)
	AssertFalse(Reg_TryRead(Key, "missing", &Value))
	AssertEqual("", Value)
	AssertEqual(0, Reg_ReadBinary(Key, "s").Size, "text is not binary data")
	AssertFalse(Reg_WriteBinary(Key, "b", "0102"), "only a buffer is written")
	AssertEqual("", Reg_Read(Key, "b"))
	Bad := "HKNOPE\Software\x"
	AssertFalse(Reg_WriteString(Bad, "s", "v"))
	AssertFalse(Reg_WriteExpandString(Bad, "s", "v"))
	AssertFalse(Reg_WriteDword(Bad, "s", 1))
	AssertFalse(Reg_WriteBinary(Bad, "s", Buffer(1, 0)))
}
_RGV_TypeOf(Key, Name) {
	Loop Reg, Key, "V" {
		if A_LoopRegName == Name
			return A_LoopRegType
	}
	return ""
}
Test("registry helpers: each writer stores its own type (registry-write-types)",
	_RGV_WithKey.Bind(_RGV_WriteAndRead))

_RGV_Delete(Key) {
	AssertFalse(Reg_KeyExists(Key))
	AssertTrue(Reg_DeleteKey(Key), "an absent key is already deleted")
	AssertTrue(Reg_DeleteValue(Key, "v"))
	Reg_WriteString(Key, "v", "1")
	Reg_WriteString(Key, "kept", "2")
	Reg_WriteString(Key . "\child", "v", "3")
	AssertTrue(Reg_KeyExists(Key))
	AssertTrue(Reg_DeleteValue(Key, "v"))
	AssertEqual("gone", Reg_Read(Key, "v", "gone"))
	AssertEqual("2", Reg_Read(Key, "kept"))
	Subkeys := Reg_EnumSubKeys(Key)
	AssertEqual(1, Subkeys.Length)
	AssertEqual("child", Subkeys[1])
	Values := Reg_EnumValues(Key)
	AssertEqual(1, Values.Length)
	AssertEqual("kept", Values[1].name)
	AssertEqual("REG_SZ", Values[1].type)
	AssertEqual("2", Values[1].data)
	Reg_DeleteKey(Key . "\child")
	AssertTrue(Reg_DeleteKey(Key))
	AssertFalse(Reg_KeyExists(Key))
	AssertFalse(Reg_KeyExists("HKNOPE\x"))
}
Test("registry helpers: a delete succeeds when nothing is left to delete (registry-delete)",
	_RGV_WithKey.Bind(_RGV_Delete))

_RGV_Inventory(Key) {
	Names := ["stale"]
	AssertTrue(Reg_TryEnumValueNames(Key, &Names), "a missing key is an empty store")
	AssertEqual(0, Names.Length)
	for Bad in ["HKNOPE\Software", "", 5, "HKCU\Software" . Chr(0) . "x"] {
		Names := ["stale"]
		AssertFalse(Reg_TryEnumValueNames(Bad, &Names))
		AssertEqual(0, Names.Length)
	}
	Long := ""
	Loop 600
		Long .= "n"
	Reg_WriteString(Key, "short", "1")
	Reg_WriteString(Key, Long, "2")
	Reg_WriteString(Key, "", "default")
	AssertTrue(Reg_TryEnumValueNames(Key, &Names))
	AssertEqual(3, Names.Length)
	Seen := Map()
	for Name in Names
		Seen[Name] := true
	AssertTrue(Seen.Has("short") && Seen.Has(Long) && Seen.Has(""),
		"a name longer than the first buffer is read whole")
}
Test("registry helpers: the value inventory is complete or refused (registry-inventory)",
	_RGV_WithKey.Bind(_RGV_Inventory))
