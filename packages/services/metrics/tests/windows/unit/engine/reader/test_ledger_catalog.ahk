; tests/unit/metrics/engine/reader/test_ledger_catalog.ahk

; ==============================================================================
; MODULE: Ledger Catalog Tests
; DESCRIPTION:
; Which device ledgers a metrics folder holds, and when the listing is refused
; instead of answered short: a short answer would discard a valid cache.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

; Runs a body over an empty metrics folder, given with its trailing separator.
_KLC_Run(Body) {
	Root := _FSWL_Path() . "-ledgers"
	DirCreate(Root)
	try Body.Call(Root . "\")
	finally DirDelete(Root, true)
}

_KLC_Ledger(Root, Device) {
	DirCreate(Root . "by_device\" . Device)
	FileAppend("-- ledger`n", Root . "by_device\" . Device . "\data.sql", "UTF-8-RAW")
}

; The Windows error number a listing is refused with; "" when it answered.
_KLC_Refusal(Callback) {
	try Callback()
	catch KLRLedgerListingError as Err
		return Err.Number
	return ""
}

_KLC_Listed(Root) {
	Names := ""
	for Path in KLR_ListLedgerPaths(Root) {
		AssertEqual(Root . "by_device\", SubStr(Path, 1, StrLen(Root) + 10), "a path keeps the folder it was asked with")
		Names .= SubStr(Path, StrLen(Root) + 11) . "|"
	}
	return Sort(Names, "D|")
}

_KLC_NoLedger(Root) {
	AssertEqual("", _KLC_Listed(Root . "missing\"), "a store that does not exist holds nothing")
	AssertEqual("", _KLC_Listed(Root), "nor does one without a device folder")
	DirCreate(Root . "by_device")
	AssertEqual("", _KLC_Listed(Root), "nor one without a device")
}
Test("Ledger catalog: a store without a ledger is empty, not refused (ledger-catalog-empty)", _KLC_Run.Bind(_KLC_NoLedger))

_KLC_Devices(Root) {
	_KLC_Ledger(Root, "desk")
	_KLC_Ledger(Root, "laptop é")
	DirCreate(Root . "by_device\never-wrote")
	FileAppend("note", Root . "by_device\readme.txt")
	; Older layouts kept a ledger beside the device folders; it is no device's.
	FileAppend("-- old`n", Root . "by_device\data.sql")
	FileAppend("-- old`n", Root . "data.sql")
	AssertEqual("desk\data.sql|laptop é\data.sql|", _KLC_Listed(Root))
	Dotted := Root . "..\" . SubStr(RTrim(Root, "\"), InStr(Root, "\", , -2) + 1) . "\"
	AssertEqual("desk\data.sql|laptop é\data.sql|", _KLC_Listed(Dotted), "a path is never rewritten to its short form")
}
Test("Ledger catalog: each device's ledger is listed once, under the folder asked for (ledger-catalog-devices)",
	_KLC_Run.Bind(_KLC_Devices))

_KLC_WrongKinds(Root) {
	FileAppend("not a folder", Root . "by_device")
	AssertEqual(267, _KLC_Refusal(() => KLR_ListLedgerPaths(Root)), "a file in place of the device folder is a refusal")
	FileDelete(Root . "by_device")
	_KLC_Ledger(Root, "desk")
	DirCreate(Root . "by_device\laptop\data.sql")
	AssertEqual(267, _KLC_Refusal(() => KLR_ListLedgerPaths(Root)), "a folder in place of a ledger is a refusal")
	DirDelete(Root . "by_device\laptop", true)
	AssertEqual("desk\data.sql|", _KLC_Listed(Root), "and the next listing answers again")
}
Test("Ledger catalog: a folder or file in the wrong place refuses the listing (ledger-catalog-wrong-kind)",
	_KLC_Run.Bind(_KLC_WrongKinds))

_KLC_Attributes(Root) {
	_KLC_Ledger(Root, "desk")
	AssertTrue(_KLR_LedgerAttributes(Root . "by_device") & 0x10, "a folder says it is one")
	AssertFalse(_KLR_LedgerAttributes(Root . "by_device\desk\data.sql") & 0x10)
	AssertEqual(-1, _KLR_LedgerAttributes(Root . "none"), "a missing file is absent")
	AssertEqual(-1, _KLR_LedgerAttributes(Root . "none\none"), "so is one in a missing folder")
	AssertEqual(123, _KLC_Refusal(() => _KLR_LedgerAttributes(Root . "a*b")), "any other answer is a refusal, with its number")
}
Test("Ledger catalog: only a missing path counts as absent (ledger-catalog-attributes)", _KLC_Run.Bind(_KLC_Attributes))

_KLC_HandlesClosed(Root) {
	Handles() {
		Count := 0
		AssertTrue(DllCall("Kernel32\GetProcessHandleCount", "Ptr", DllCall("Kernel32\GetCurrentProcess", "Ptr"), "UInt*", &Count))
		return Count
	}
	_KLC_Ledger(Root, "desk")
	KLR_ListLedgerPaths(Root)
	Before := Handles()
	loop 40
		KLR_ListLedgerPaths(Root)
	DirCreate(Root . "by_device\laptop\data.sql")
	loop 40
		_KLC_Refusal(() => KLR_ListLedgerPaths(Root))
	AssertTrue(Handles() - Before < 40, "eighty listings leave no search open: " . Before . " then " . Handles())
}
Test("Ledger catalog: a listing closes its search, refused or not (ledger-catalog-handles)", _KLC_Run.Bind(_KLC_HandlesClosed))
