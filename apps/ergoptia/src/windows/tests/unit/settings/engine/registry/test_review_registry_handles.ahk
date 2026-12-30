; tests/unit/settings/engine/registry/test_review_registry_handles.ahk

; ==============================================================================
; MODULE: Registry Native Contract
; DESCRIPTION:
; A probe opens a key with the options Windows documents and closes it with a
; call Windows accepts, and an inventory never trusts a name whose length
; Windows did not report.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Probes =======
; =========================
; =========================

; The status of every native close is read here, since the probe ignores it.
_RRH_ProbesClose(Key, Name) {
	Closed := 0
	Close(Run, *) {
		Status := Run()
		Closed += Status == 0
		return Status
	}
	_RNV_WithNative("RegCloseKey", Close, Probe)
	Probe() {
		Loop 3
			AssertTrue(Reg_KeyExists(Key))
	}
	AssertEqual(3, Closed, "Windows confirms one close for each probe")
}
Test("registry probe: Windows confirms the close of every probed key", _RNV_WithKey.Bind(_RRH_ProbesClose))

; Windows documents two values for ulOptions: 0 and REG_OPTION_OPEN_LINK. A
; stricter version may refuse any other one with ERROR_INVALID_PARAMETER.
_RRH_DocumentedOptions(Key, Name) {
	Strict(Run, KeyType, Root, NameType, SubKey, OptionsType, Options, *) =>
		Options == 0 || Options == 8 ? Run() : 87
	Lines := _Reg_Warnings(() => _RNV_WithNative("RegOpenKeyExW", Strict, () => (
		AssertTrue(Reg_KeyExists(Key), "the probe finds the key"),
		AssertEqual("1:" . Name, _RNV_Inventory(Key), "the inventory reads it"))))
	AssertEqual(0, Lines.Length, "a present key is no incident")
}
Test("registry probe: a key is opened with documented options only", _RNV_WithKey.Bind(_RRH_DocumentedOptions))





; ==============================
; ==============================
; ======= 2/ Inventories =======
; ==============================
; ==============================

; A success that leaves the announced capacity in place reports no length: the
; buffer holds text, but nothing says where the name ends.
_RRH_NoLength(Key, Name) {
	Unmeasured(Run, HandleType, Handle, IndexType, Index, NameType, Buf, *) {
		if Index > 0
			return 259
		Loop Buf.Size // 2
			NumPut("UShort", 0x61, Buf, (A_Index - 1) * 2)
		return 0
	}
	AssertEqual("0:", _RNV_WithNative("RegEnumValueW", Unmeasured, () => _RNV_Inventory(Key)))
}
Test("registry inventory: a name without its length refuses the list", _RNV_WithKey.Bind(_RRH_NoLength))
