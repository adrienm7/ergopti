; tests/unit/settings/engine/registry/test_registry_native_answers.ahk

; ==============================================================================
; MODULE: Registry Roots, Handles and Native Refusals
; DESCRIPTION:
; Which key each root name opens, that no handle is left open, and that a value
; inventory is refused whenever Windows does not confirm it whole.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_RNV_UniqueName() => "ErgoptiTests_" . ProcessExist() . "_" . A_TickCount . "_" . Random(1000, 9999)

; Runs Body on a private key that holds one value, removed afterwards.
_RNV_WithKey(Body) {
	Name := _RNV_UniqueName()
	Key := "HKCU\Software\" . Name
	RegWrite("1", "REG_SZ", Key, Name)
	try Body.Call(Key, Name)
	finally RegDeleteKey(Key)
}

; Runs Body while the advapi32 function Name is answered by Fake, which receives
; the native call as its first parameter and the arguments after it.
_RNV_WithNative(Name, Fake, Body) {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Module := DllCall("kernel32\GetModuleHandleW", "Str", "Advapi32", "Ptr")
	Address := DllCall("kernel32\GetProcAddress", "Ptr", Module, "AStr", Name, "Ptr")
	Port(Self, Target, Args*) => Target = Address || Target = "Advapi32\" . Name
		? Fake.Call(() => Native(Self, Target, Args*), Args*) : Native(Self, Target, Args*)
	try {
		DllCall.DefineProp("Call", { Call: Port })
		return Body.Call()
	} finally DllCall.DeleteProp("Call")
}

; The answer and the sorted names of one inventory, as « 1:a,b ».
_RNV_Inventory(Key) {
	Names := ["stale"]
	Answer := Reg_TryEnumValueNames(Key, &Names)
	return _RNV_Listed(Answer, Names)
}
_RNV_Listed(Answer, Names) {
	Text := ""
	for Name in Names
		Text .= (A_Index > 1 ? "`n" : "") . Name
	return Answer . ":" . StrReplace(Sort(Text), "`n", ",")
}

_RNV_Repeat(Char, Count) {
	Text := ""
	Loop Count
		Text .= Char
	return Text
}





; ========================
; ========================
; ======= 2/ Roots =======
; ========================
; ========================

; A key below Root that holds a named value, found by AutoHotkey itself.
_RNV_KeyWithValues(Root, Depth := 3) {
	Loop Reg, Root, "V"
		if A_LoopRegName != ""
			return Root
	if !Depth
		return ""
	Children := []
	Loop Reg, Root, "K"
		Children.Push(Root . "\" . A_LoopRegName)
	for Child in Children
		if Found := _RNV_KeyWithValues(Child, Depth - 1)
			return Found
	return ""
}

_RNV_NativeInventory(Key) {
	Names := []
	Loop Reg, Key, "V"
		Names.Push(A_LoopRegName)
	return _RNV_Listed(1, Names)
}

_RNV_EachRootOpensItsOwnTree() {
	for Pair in [["HKLM", "HKEY_LOCAL_MACHINE", "\SOFTWARE\Microsoft\Windows NT\CurrentVersion"],
			["HKCR", "HKEY_CLASSES_ROOT", ""], ["HKU", "HKEY_USERS", ""], ["HKCC", "HKEY_CURRENT_CONFIG", ""]] {
		Tail := Pair[3] != "" ? Pair[3] : SubStr(_RNV_KeyWithValues(Pair[1], 8), StrLen(Pair[1]) + 1)
		AssertTrue(Tail != "", "this machine has a value below " . Pair[1])
		Expected := _RNV_NativeInventory(Pair[1] . Tail)
		for Root in [Pair[1], Pair[2]] {
			AssertEqual(Expected, _RNV_Inventory(Root . Tail), Root . Tail)
			AssertTrue(Reg_KeyExists(Root . Tail), Root . Tail)
		}
	}
}
Test("registry roots: both names of a root open its own tree", _RNV_EachRootOpensItsOwnTree)

_RNV_CurrentUserRoots(Key, Name) {
	Tail := SubStr(Key, StrLen("HKCU") + 1)
	for Root in ["HKCU", "HKEY_CURRENT_USER"] {
		AssertEqual("1:" . Name, _RNV_Inventory(Root . Tail))
		AssertTrue(Reg_KeyExists(Root . Tail), Root)
	}
	for Root in ["HKLM", "HKCR", "HKU", "HKCC"]
		AssertFalse(Reg_KeyExists(Root . Tail), "the key of one user is not in " . Root)
	AssertEqual("0:", _RNV_Inventory("HKNOPE" . Tail))
}
Test("registry roots: a key of the current user is found there only", _RNV_WithKey.Bind(_RNV_CurrentUserRoots))

; A root named alone is that root itself, not a key below it.
_RNV_BareRoot() {
	Name := _RNV_UniqueName()
	RegWrite("1", "REG_SZ", "HKCU", Name)
	try AssertContains("," . SubStr(_RNV_Inventory("HKCU"), 3) . ",", "," . Name . ",")
	finally RegDelete("HKCU", Name)
}
Test("registry roots: the values of a bare root are listed", _RNV_BareRoot)

_RNV_UnknownRootIsNamed() {
	for Given, Root in Map("HKNOPE\x", "HKNOPE", "HKNONE", "HKNONE", "\Software", "") {
		Path := Given
		Lines := _Reg_Warnings(() => AssertFalse(Reg_KeyExists(Path)))
		AssertEqual(1, Lines.Length, "an unknown root is a mistake of the caller")
		AssertContains(Lines[1], "root: " . Root . ".")
	}
}
Test("registry roots: an unknown root is reported by its name", _RNV_UnknownRootIsNamed)





; ====================================
; ====================================
; ======= 3/ Probes of one key =======
; ====================================
; ====================================

; Reading a key asks only for the right to read it.
_RNV_ReadOnlyKeyExists(Key, Name) {
	Handle := 0, Rule := 0
	AssertEqual(0, DllCall("Advapi32\RegOpenKeyExW", "Ptr", -2147483647, "Str", SubStr(Key, 6),
		"UInt", 0, "UInt", 0xF003F, "Ptr*", &Handle, "UInt"))
	try {
		_RNV_Restrict(Handle, "D:(D;;0x2;;;WD)(A;;KA;;;WD)")
		AssertFalse(Reg_WriteString(Key, "other", "1"), "the fixture key refuses writes")
		AssertTrue(Reg_KeyExists(Key), "a key that can only be read exists")
	} finally {
		_RNV_Restrict(Handle, "D:(A;;KA;;;WD)")
		DllCall("Advapi32\RegCloseKey", "Ptr", Handle, "UInt")
	}
}
_RNV_Restrict(Handle, Rights) {
	Rule := 0
	AssertTrue(DllCall("Advapi32\ConvertStringSecurityDescriptorToSecurityDescriptorW",
		"Str", Rights, "UInt", 1, "Ptr*", &Rule, "Ptr", 0))
	try AssertEqual(0, DllCall("Advapi32\RegSetKeySecurity", "Ptr", Handle, "UInt", 4, "Ptr", Rule, "UInt"))
	finally DllCall("Kernel32\LocalFree", "Ptr", Rule, "Ptr")
}
Test("registry probe: a key the user may only read exists", _RNV_WithKey.Bind(_RNV_ReadOnlyKeyExists))

_RNV_HandleCount() {
	Count := 0
	DllCall("Kernel32\GetProcessHandleCount", "Ptr", -1, "UInt*", &Count, "Int")
	return Count
}

_RNV_NoHandleIsLeft(Key, Name) {
	Reg_KeyExists(Key)
	Before := _RNV_HandleCount()
	Loop 100
		Reg_KeyExists(Key)
	AssertTrue(_RNV_HandleCount() - Before < 50, "a probe closes the key it opened")
}
Test("registry probe: probing a key leaves no handle open", _RNV_WithKey.Bind(_RNV_NoHandleIsLeft))

; ERROR_PATH_NOT_FOUND: a missing parent is as absent as a missing key.
_RNV_MissingParent(Key, Name) {
	Missing(*) => 3
	Lines := _Reg_Warnings(() => _RNV_WithNative("RegOpenKeyExW", Missing, () => (
		AssertFalse(Reg_KeyExists(Key)),
		AssertEqual("1:", _RNV_Inventory(Key), "an absent store is a complete empty one"))))
	AssertEqual(0, Lines.Length, "absence is an ordinary answer")
}
Test("registry probe: a missing parent key is an absence", _RNV_WithKey.Bind(_RNV_MissingParent))





; ==============================
; ==============================
; ======= 4/ Inventories =======
; ==============================
; ==============================

_RNV_LongNames(Key, Name) {
	RegDelete(Key, Name)
	Expected := Map()
	for Length in [127, 128, 200, 255, 256, 257, 511, 512, 5000, 16383] {
		Long := _RNV_Repeat(Chr(0x60 + A_Index), Length)
		Expected[Long] := true
		RegWrite("1", "REG_SZ", Key, Long)
	}
	Calls := { count: 0 }
	Counted(Native, *) => (Calls.count += 1, Native.Call())
	Names := []
	AssertTrue(_RNV_WithNative("RegEnumValueW", Counted, () => Reg_TryEnumValueNames(Key, &Names)))
	AssertEqual(Expected.Count, Names.Length)
	for Found in Names
		AssertTrue(Expected.Has(Found), "a name of " . StrLen(Found) . " characters is whole")
	AssertTrue(Calls.count <= 2 * Expected.Count, "a long name takes a few tries, not one for each character")
}
Test("registry inventory: names up to the longest are read whole and quickly",
	_RNV_WithKey.Bind(_RNV_LongNames))

; A counted name that holds a NUL, which no Win32 call can address.
_RNV_WriteCounted(Key, Text) {
	Handle := 0
	Value := Buffer(4, 0), Counted := Buffer(2 * A_PtrSize, 0)
	NumPut("UShort", StrLen(Text) * 2, "UShort", StrLen(Text) * 2, Counted)
	NumPut("Ptr", StrPtr(Text), Counted, A_PtrSize)
	AssertEqual(0, DllCall("Advapi32\RegOpenKeyExW", "Ptr", -2147483647, "Str", SubStr(Key, 6),
		"UInt", 0, "UInt", 2, "Ptr*", &Handle, "UInt"))
	try AssertEqual(0, DllCall("ntdll\NtSetValueKey", "Ptr", Handle, "Ptr", Counted, "UInt", 0,
		"UInt", 1, "Ptr", Value, "UInt", Value.Size, "UInt"))
	finally DllCall("Advapi32\RegCloseKey", "Ptr", Handle, "UInt")
}

_RNV_NulAnywhere() {
	for Given in [Chr(0) . "ab", "a" . Chr(0) . "b", "ab" . Chr(0)] {
		Text := Given, Position := A_Index
		_RNV_WithKey((Key, Name) => (_RNV_WriteCounted(Key, Text),
			AssertEqual("0:", _RNV_Inventory(Key), "a NUL as character " . Position)))
	}
}
Test("registry inventory: a name with a NUL anywhere refuses the list", _RNV_NulAnywhere)

; Windows stopping before the end: the names already seen are not an inventory.
_RNV_InterruptedList(Key, Name) {
	RegWrite("1", "REG_SZ", Key, "second")
	Calls := { count: 0 }
	Told(Native, HandleKind, Handle, IndexKind, Index, NameKind, Text, CountKind, Count, Rest*) =>
		++Calls.count > 50 ? 259 : Index ? (%Count% := 0, 1018) : Native.Call()
	Broken(*) => _RNV_Fail()
	for Fake in [Told, Broken]
		AssertEqual("0:", _RNV_WithNative("RegEnumValueW", Fake, () => _RNV_Inventory(Key)))
	AssertEqual("0:", _RNV_WithNative("RegCloseKey", (Native, *) => (Native.Call(), _RNV_Fail()),
		() => _RNV_Inventory(Key)), "a key that cannot be closed confirms nothing")
	AssertEqual("0:", _RNV_WithNative("RegOpenKeyExW", Broken, () => _RNV_Inventory(Key)))
	AssertEqual(2, StrSplit(_RNV_Inventory(Key), ",").Length, "the same key is listed once Windows answers")
}
_RNV_Fail() {
	throw OSError(1018)
}
Test("registry inventory: an interrupted list is refused", _RNV_WithKey.Bind(_RNV_InterruptedList))

; A registry that keeps asking for more room than its longest name can take.
_RNV_EndlessGrowth(Key, Name) {
	Calls := { count: 0 }
	Greedy(*) => ++Calls.count > 50 ? _RNV_Fail() : 234
	AssertEqual("0:", _RNV_WithNative("RegEnumValueW", Greedy, () => _RNV_Inventory(Key)))
	AssertTrue(Calls.count < 50, "the longest possible name ends the growth")
}
Test("registry inventory: a buffer never grows without end", _RNV_WithKey.Bind(_RNV_EndlessGrowth))
