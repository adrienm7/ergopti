; tests/unit/settings/engine/registry/test_registry_read_reports.ahk

; ==============================================================================
; MODULE: Registry Read Reports
; DESCRIPTION:
; A read that finds nothing tells the log which value was asked, and an
; inventory opens each root by the handle the Windows headers define.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reports =======
; ==========================
; ==========================

_RRR_AbsentValue(Key) {
	Read := "", Value := "before"
	Lines := _RRP_Lines(() => Read := Reg_Read(Key, "absent", "spare"))
	AssertEqual("spare", Read)
	_RRP_AssertLine(Lines, "DEBUG", "Reg_Read failed", Key . "\absent")
	Lines := _RRP_Lines(() => Read := Reg_TryRead(Key, "absent", &Value))
	AssertEqual(false, Read)
	AssertEqual("", Value)
	_RRP_AssertLine(Lines, "DEBUG", "Reg_TryRead failed", Key . "\absent")
}
Test("registry reports: a read that finds nothing says which value", _RRP_WithKey.Bind(_RRR_AbsentValue))





; ==========================
; ==========================
; ======= 2/ Handles =======
; ==========================
; ==========================

; winreg.h widens each predefined handle from a signed 32-bit number.
_RRR_RootHandles() {
	for Names, Expected in Map("HKCR HKEY_CLASSES_ROOT", 0xFFFFFFFF80000000,
			"HKCU HKEY_CURRENT_USER", 0xFFFFFFFF80000001, "HKLM HKEY_LOCAL_MACHINE", 0xFFFFFFFF80000002,
			"HKU HKEY_USERS", 0xFFFFFFFF80000003, "HKCC HKEY_CURRENT_CONFIG", 0xFFFFFFFF80000005) {
		for Given in StrSplit(Names, " ") {
			Name := Given, Asked := []
			Record(Native, KeyType, Root, *) => (Asked.Push(Root), 2)
			AssertEqual("1:", _RNV_WithNative("RegOpenKeyExW", Record, () => _RNV_Inventory(Name . "\absent")))
			AssertEqual(1, Asked.Length)
			AssertEqual(Expected, Asked[1], Name)
		}
	}
}
Test("registry inventory: each root is the handle Windows defines", _RRR_RootHandles)
