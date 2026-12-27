; tests/unit/gestures/adapters/test_touchpad_registry_reading.ahk

; ==============================================================================
; MODULE: Touchpad Registry Reading Tests
; DESCRIPTION:
; How gestures/adapters/touchpad_registry.ahk reads: a snapshot of a disposable
; test key of HKEY_CURRENT_USER, which is deleted afterwards, and the backup
; text it parses back. The machine's touchpad key is never opened.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Snapshot of a test key ==========
; ============================================
; ============================================

_TRR_TestKey() => "HKEY_CURRENT_USER\Software\ErgoptiTests\touchpad_" . DriverPid . "_" . A_TickCount

_TRR_SnapshotReadsTheNamedValues() {
	Key := _TRR_TestKey()
	try {
		RegWrite(1234, "REG_DWORD", Key, "ThreeFingerUp")
		RegWrite("words", "REG_SZ", Key, "FourFingerUp")
		RegWrite(9, "REG_DWORD", Key, "Unasked")
		Values := TouchpadRegistrySnapshot(Key, ["threefingerup", "FourFingerUp", "Missing"])
		AssertEqual(2, Values.Count, "the asked values that exist")
		AssertEqual("REG_DWORD", Values["threefingerup"]["type"], "under the caller's spelling")
		AssertEqual(1234, Values["threefingerup"]["value"], "with its number")
		AssertEqual("REG_SZ", Values["FourFingerUp"]["type"], "another type is named")
		AssertEqual("", Values["FourFingerUp"]["value"], "and its content left unread")
	} finally {
		try RegDeleteKey(Key)
	}
	AssertEqual(0, TouchpadRegistrySnapshot(Key, ["ThreeFingerUp"]).Count, "a key that does not exist is empty")
	try {
		TouchpadRegistrySnapshot("HKEY_LOCAL_MACHINE\Software", [])
		AssertTrue(false, "another hive is refused")
	} catch ValueError as Err
		AssertEqual("The touchpad key must live under HKEY_CURRENT_USER\", Err.Message)
}
Test("touchpad registry: a snapshot reads the named values of the key (touchpad-snapshot)",
	_TRR_SnapshotReadsTheNamedValues)





; ============================================
; ============================================
; ======= 2/ The backup text =================
; ============================================
; ============================================

; A table of two values in a key of its own.
_TRR_Data() => Map("key", "HKEY_CURRENT_USER\Test", "values", [Map("name", "A"), Map("name", "B")],
	"factory_defaults", Map("B", 3))

_TRR_Head() => TouchpadRegistryBackupHeader() . "`nkey HKEY_CURRENT_USER\Test`n"

_TRR_Refusal(Text) {
	try _TouchpadRegistryParseBackup(Text, _TRR_Data())
	catch ValueError as Err
		return Err.Message
	return ""
}

_TRR_BackupReadsBackInTableOrder() {
	; Windows line ends, any order in the file, the largest DWORD.
	Entries := _TouchpadRegistryParseBackup(StrReplace(_TRR_Head() . "B dword 4294967295`nA absent`n`n",
		"`n", "`r`n"), _TRR_Data())
	AssertEqual(2, Entries.Length)
	AssertEqual("A", Entries[1]["name"])
	AssertTrue(Entries[1]["absent"])
	AssertEqual(0, Entries[1]["value"])
	AssertEqual("B", Entries[2]["name"])
	AssertFalse(Entries[2]["absent"])
	AssertEqual(4294967295, Entries[2]["value"])
}
Test("touchpad registry: a backup reads back in the table's order (touchpad-backup-text)",
	_TRR_BackupReadsBackInTableOrder)

; The first line of both files is what an earlier release wrote: a format name
; and its version, never empty.
_TRR_FilesNameTheirFormat() {
	AssertTrue(RegExMatch(TouchpadRegistryBackupHeader(), "^\S+-touchpad-registry-backup 1$"),
		"the backup's format line")
	AssertTrue(RegExMatch(TouchpadRegistryPrivateHeader(), "^\S+-touchpad-private-key 1$"),
		"the private key's format line")
}
Test("touchpad registry: each file starts with its format and version (touchpad-backup-text)",
	_TRR_FilesNameTheirFormat)

_TRR_DoubtfulBackupsAreRefused() {
	Header := "the backup header is not " . TouchpadRegistryBackupHeader()
	AssertEqual(Header, _TRR_Refusal(""), "empty")
	AssertEqual(Header, _TRR_Refusal(TouchpadRegistryBackupHeader()), "no key line")
	AssertEqual(Header, _TRR_Refusal("another`nkey HKEY_CURRENT_USER\Test"), "another header")
	AssertEqual("the backup names another registry key",
		_TRR_Refusal(TouchpadRegistryBackupHeader() . "`nkey HKEY_CURRENT_USER\Other"))
	for Line in ["A", "A gone", "A dword", "A dword 1 2", "A word 1", "A dword x", "A dword -1",
		"A dword 12345678901", "A dword 4294967296"]
		AssertEqual("malformed backup line 3", _TRR_Refusal(_TRR_Head() . Line . "`nB absent"), Line)
	AssertEqual("malformed backup line 4", _TRR_Refusal(_TRR_Head() . "A absent`nB"), "the second line")
	AssertEqual("the backup records A twice", _TRR_Refusal(_TRR_Head() . "A absent`nA absent`nB absent"))
	AssertEqual("the backup does not record B", _TRR_Refusal(_TRR_Head() . "A absent"))
	AssertEqual("the backup does not record A", _TRR_Refusal(_TRR_Head()))
	AssertEqual("the backup records C, which Ergopti never writes",
		_TRR_Refusal(_TRR_Head() . "A absent`nB absent`nC absent"))
}
Test("touchpad registry: a backup that proves nothing is refused (touchpad-backup-text)", _TRR_DoubtfulBackupsAreRefused)

_TRR_TextAndFactoryFollowTheTable() {
	Text := _TouchpadRegistryBackupText(_TRR_Data(), Map("B", Map("type", "REG_DWORD", "value", "7")))
	AssertEqual(_TRR_Head() . "A absent`nB dword 7`n", Text)
	try {
		_TouchpadRegistryBackupText(_TRR_Data(), Map("A", Map("type", "REG_SZ", "value", "")))
		AssertTrue(false, "another type cannot be backed up")
	} catch ValueError as Err
		AssertEqual("Touchpad value A is a REG_SZ, not a REG_DWORD, so it could not be restored faithfully.",
			Err.Message)
	Entries := _TouchpadRegistryFactoryEntries(_TRR_Data())
	AssertEqual(2, Entries.Length)
	AssertTrue(Entries[1]["absent"], "a value Windows does not ship is deleted")
	AssertEqual(0, Entries[1]["value"])
	AssertFalse(Entries[2]["absent"])
	AssertEqual(3, Entries[2]["value"])
	AssertEqual("B", Entries[2]["name"])
}
Test("touchpad registry: the backup text and the factory values follow the table (touchpad-backup-text)",
	_TRR_TextAndFactoryFollowTheTable)
