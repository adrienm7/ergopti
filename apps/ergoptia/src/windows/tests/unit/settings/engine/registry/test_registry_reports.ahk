; tests/unit/settings/engine/registry/test_registry_reports.ahk

; ==============================================================================
; MODULE: Registry Reports
; DESCRIPTION:
; What each registry helper answers on data or a key it cannot use, and the log
; line that names the key and the value, against a private per-test key.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body on a private key path that is removed afterwards.
_RRP_WithKey(Body) {
	Key := "HKCU\Software\ErgoptiTests\Reports_" . ProcessExist() . "_" . A_TickCount . "_" . Random(1000, 9999)
	try Body.Call(Key)
	finally {
		if Reg_KeyExists(Key)
			RegDeleteKey(Key)
	}
}

; The registry lines written while Body runs, debug lines included.
_RRP_Lines(Body) {
	global LOGGER_MIN_LEVEL, _LOGGER_TEST_SINK
	Level := LOGGER_MIN_LEVEL, Sink := _LOGGER_TEST_SINK
	Lines := ""
	LOGGER_MIN_LEVEL := "DEBUG"
	_LoggerRefreshFastFlags()
	LoggerSetTestSink((Line) => InStr(Line, "[registry]") ? Lines .= Line . "`n" : 0)
	try Body.Call()
	finally {
		_LOGGER_TEST_SINK := Sink
		LOGGER_MIN_LEVEL := Level
		_LoggerRefreshFastFlags()
	}
	return Lines
}

; One line of the given level that names every part.
_RRP_AssertLine(Lines, Level, Parts*) {
	AssertEqual(1, StrSplit(RTrim(Lines, "`n"), "`n").Length, "one line reports one outcome: " . Lines)
	AssertContains(Lines, "[" . Level . "]")
	for Part in Parts
		AssertContains(Lines, Part)
}

; A key name over 255 characters: neither an absent key nor a usable one.
_RRP_UnusableKey() {
	Name := ""
	Loop 300
		Name .= "k"
	return "HKCU\Software\" . Name
}





; ========================
; ========================
; ======= 2/ Reads =======
; ========================
; ========================

_RRP_NumberRead(Key) {
	Read := ""
	Lines := _RRP_Lines(() => Read := Reg_ReadDword(Key, "absent"))
	AssertEqual(0, Read, "without a fallback, an absent number is zero")
	_RRP_AssertLine(Lines, "DEBUG", "Reg_ReadDword", Key, "absent")
}
Test("registry reports: an absent number is zero and says which value", _RRP_WithKey.Bind(_RRP_NumberRead))

_RRP_BinaryRead(Key) {
	for Given, Stored in Map("odd", "abc", "words", "wxyz", "line", "abc`n") {
		Name := Given
		RegWrite(Stored, "REG_SZ", Key, Name)
		Read := ""
		Lines := _RRP_Lines(() => Read := Reg_ReadBinary(Key, Name))
		AssertEqual(0, Read.Size, Name . " is not a run of whole bytes")
		_RRP_AssertLine(Lines, "DEBUG", "Reg_ReadBinary", Key, Name, "must be hexadecimal text")
	}
	RegWrite("0aFf", "REG_SZ", Key, "text")
	Read := Reg_ReadBinary(Key, "text")
	AssertEqual(2, Read.Size)
	AssertEqual(0x0A, NumGet(Read, 0, "UChar"))
	AssertEqual(0xFF, NumGet(Read, 1, "UChar"))
}
Test("registry reports: text that is not bytes is refused as such", _RRP_WithKey.Bind(_RRP_BinaryRead))





; =========================
; =========================
; ======= 3/ Writes =======
; =========================
; =========================

_RRP_Writes(Key) {
	for Name, Writer in Map("Reg_WriteDword", (Path) => Reg_WriteDword(Path, "v", 77),
			"Reg_WriteString", (Path) => Reg_WriteString(Path, "v", "77"),
			"Reg_WriteExpandString", (Path) => Reg_WriteExpandString(Path, "v", "77"),
			"Reg_WriteBinary", (Path) => Reg_WriteBinary(Path, "v", Buffer(77, 1))) {
		Write := Writer, Answer := ""
		Lines := _RRP_Lines(() => Answer := Write.Call(Key))
		AssertEqual(true, Answer)
		_RRP_AssertLine(Lines, "DEBUG", Name, Key . "\v")
		if Name != "Reg_WriteExpandString"
			AssertContains(Lines, "77", "the line tells what was written")
		Lines := _RRP_Lines(() => Answer := Write.Call(_RRP_UnusableKey()))
		AssertEqual(false, Answer)
		_RRP_AssertLine(Lines, "ERROR", Name, "kkkk\v")
	}
}
Test("registry reports: each write says what it did or could not do", _RRP_WithKey.Bind(_RRP_Writes))

_RRP_OnlyBuffers(Key) {
	Bytes := Buffer(2, 0x41)
	for Given in ["0102", { Size: 0 }, { Ptr: Bytes.Ptr, Size: 2 }] {
		Value := Given, Name := "b" . A_Index, Answer := ""
		Lines := _RRP_Lines(() => Answer := Reg_WriteBinary(Key, Name, Value))
		AssertEqual(false, Answer)
		_RRP_AssertLine(Lines, "ERROR", "require a Buffer")
	}
	AssertFalse(Reg_KeyExists(Key), "nothing was written")
}
Test("registry reports: only a Buffer is written as bytes", _RRP_WithKey.Bind(_RRP_OnlyBuffers))





; ==========================
; ==========================
; ======= 4/ Deletes =======
; ==========================
; ==========================

_RRP_Deletes(Key) {
	RegWrite("1", "REG_SZ", Key, "v")
	Answer := ""
	Lines := _RRP_Lines(() => Answer := Reg_DeleteValue(Key, "v"))
	AssertEqual(true, Answer)
	_RRP_AssertLine(Lines, "DEBUG", "Reg_DeleteValue", Key . "\v")
	Lines := _RRP_Lines(() => Answer := Reg_DeleteKey(Key))
	AssertEqual(true, Answer)
	_RRP_AssertLine(Lines, "DEBUG", "Reg_DeleteKey", Key)
	for Given in [_RRP_UnusableKey(), "HKNOPE\Software\kkkk"] {
		Path := Given
		Lines := _RRP_Lines(() => Answer := Reg_DeleteValue(Path, "v"))
		AssertEqual(false, Answer, "a refused delete is not an absent value")
		_RRP_AssertLine(Lines, "ERROR", "Reg_DeleteValue", "kkkk\v")
		Lines := _RRP_Lines(() => Answer := Reg_DeleteKey(Path))
		AssertEqual(false, Answer, "a refused delete is not an absent key")
		_RRP_AssertLine(Lines, "ERROR", "Reg_DeleteKey", "kkkk")
	}
}
Test("registry reports: a refused delete is told apart from nothing to delete", _RRP_WithKey.Bind(_RRP_Deletes))





; ========================
; ========================
; ======= 5/ Lists =======
; ========================
; ========================

_RRP_UnreadableValueIsListed(Key) {
	RegWrite("1", "REG_SZ", Key, "text")
	Handle := 0
	AssertEqual(0, DllCall("Advapi32\RegOpenKeyExW", "Ptr", -2147483647, "Str", SubStr(Key, 6),
		"UInt", 0, "UInt", 2, "Ptr*", &Handle, "UInt"))
	try AssertEqual(0, DllCall("Advapi32\RegSetValueExW", "Ptr", Handle, "Str", "wide", "UInt", 0,
		"UInt", 11, "Int64*", 5, "UInt", 8, "UInt"), "a 64-bit number, which AutoHotkey cannot read")
	finally DllCall("Advapi32\RegCloseKey", "Ptr", Handle, "UInt")
	Values := Map()
	for Value in Reg_EnumValues(Key)
		Values[Value.name] := Value
	AssertEqual(2, Values.Count, "a value that cannot be read is still listed")
	AssertEqual("1", Values["text"].data)
	AssertEqual("", Values["wide"].data)
	AssertEqual("REG_QWORD", Values["wide"].type)
}
Test("registry reports: a value of an unreadable type is listed without data",
	_RRP_WithKey.Bind(_RRP_UnreadableValueIsListed))

_RRP_ListsOfAnUnknownRoot() {
	for Name, Lister in Map("Reg_EnumValues", Reg_EnumValues, "Reg_EnumSubKeys", Reg_EnumSubKeys) {
		List := Lister, Found := ""
		Lines := _RRP_Lines(() => Found := List.Call("HKNOPE\Software"))
		AssertEqual(0, Found.Length)
		_RRP_AssertLine(Lines, "DEBUG", Name, "HKNOPE\Software")
	}
}
Test("registry reports: a list that cannot start says so", _RRP_ListsOfAnUnknownRoot)
