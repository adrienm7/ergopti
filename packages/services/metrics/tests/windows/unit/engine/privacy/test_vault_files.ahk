; tests/unit/metrics/engine/privacy/test_vault_files.ahk

; ==============================================================================
; MODULE: Vault File Tests (Windows)
; DESCRIPTION:
; The lines of vault.key, and the files the keyring keeps: a damaged file is
; refused whole, an unreadable one is never replaced, a write counts only once it
; reads back, and a key that cannot be stored is not used.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ==================================
; ==================================
; ======= 1/ Lines of a file =======
; ==================================
; ==================================

; A whole envelope that nothing has to open.
_KLVF_Envelope(Seed) {
	Key := Buffer(32, Seed)
	return KL_Vault_Wrap(KL_Vault_KeyId(Key), "000102030405060708090a0b0c0d0e0f", "AAECAwQFBgcICQoLDA0ODw==",
		KL_Vault_MacKey(Key))
}

; The lines of a valid file, by name; its keyed lines are not in alphabetical order.
_KLVF_Lines() {
	return Map("header", KL_VAULT_FILE_HEADER, "folder", "folder:00000000000000f0",
		"recovery", "recovery:000102030405060708090a0b0c0d0e0f:7:" . _KLVF_Envelope(1),
		"device_b", "device:00000000000000b0:" . _KLVF_Envelope(2), "device_a", "device:00000000000000a0:" . _KLVF_Envelope(3),
		"former_d", "former:00000000000000d0:" . _KLVF_Envelope(4), "former_c", "former:00000000000000c0:" . _KLVF_Envelope(5))
}

_KLVF_Join(Lines, Names) {
	Text := ""
	for Name in Names
		Text .= Lines.Get(Name, Name) . "`n"
	return Text
}

_KLVF_ParseWhole() {
	Lines := _KLVF_Lines(), Reason := "stale"
	Text := _KLVF_Join(Lines, ["header", "folder", "recovery", "device_b", "device_a", "former_d", "former_c"])
	Parsed := KL_Vault_ParseFile(Text, &Reason)
	AssertEqual("", Reason)
	AssertEqual("00000000000000f0", Parsed["folder_id"])
	AssertEqual("000102030405060708090a0b0c0d0e0f 7", Parsed["recovery"]["salt"] . " " . Parsed["recovery"]["iterations"])
	AssertEqual(_KLVF_Envelope(1), Parsed["recovery"]["envelope"])
	AssertEqual("00000000000000b0 00000000000000a0", Parsed["order"][1] . " " . Parsed["order"][2])
	AssertEqual(_KLVF_Envelope(3), Parsed["devices"]["00000000000000a0"])
	AssertEqual("00000000000000d0 00000000000000c0", Parsed["former_order"][1] . " " . Parsed["former_order"][2])
	AssertEqual(_KLVF_Envelope(4), Parsed["former"]["00000000000000d0"])
	AssertEqual(Text, KL_Vault_SerializeFile(Parsed), "it is written back as it was read")
	AssertEqual(Text, KL_Vault_SerializeFile(KL_Vault_ParseFile("`r`n" . StrReplace(Text, "`n", "`r`n`r`n"))),
		"a synchronizer's line endings and blank lines change nothing")
}
Test("Vault file: every line is read and written back in its order (vault-file-lines)", _KLVF_ParseWhole)

_KLVF_ParseRefused() {
	Lines := _KLVF_Lines(), Base := ["header", "folder", "recovery", "device_a", "former_c"]
	AssertTrue(KL_Vault_ParseFile(_KLVF_Join(Lines, Base)) is Map, "the lines the cases start from are valid")
	for Extra in ["folder", "recovery", "device_a", "former_c", "note:unknown", "device:00000000000000e0:cut",
		"former:00000000000000e0:cut", "device:e0:" . _KLVF_Envelope(6), "former:e0:" . _KLVF_Envelope(6)]
		_KLVF_AssertRefused(_KLVF_Join(Lines, Base) . Lines.Get(Extra, Extra) . "`n", "malformed", "one more line: " . Extra)
	for Names in [["header", "recovery"], ["header", "folder"], ["header"]]
		_KLVF_AssertRefused(_KLVF_Join(Lines, Names), "malformed", "missing line, case " . A_Index)
	_KLVF_AssertRefused(_KLVF_Join(Lines, ["header", "folder", SubStr(Lines["recovery"], 1, -4)]), "malformed", "a cut recovery")
	for Text in ["", "`n`n", "`r`n"]
		_KLVF_AssertRefused(Text, "malformed", "nothing in it")
	for Header in ["ergopti-vault-v2", StrUpper(KL_VAULT_FILE_HEADER), "folder:00000000000000f0"]
		_KLVF_AssertRefused(_KLVF_Join(Lines, [Header, "folder", "recovery"]), "unknown-format", Header)
}

_KLVF_AssertRefused(Text, Expected, Message) {
	Reason := ""
	AssertEqual("", KL_Vault_ParseFile(Text, &Reason), Message)
	AssertEqual(Expected, Reason, Message)
}
Test("Vault file: one doubled, cut, missing or unknown line refuses it whole (vault-file-lines)", _KLVF_ParseRefused)

_KLVF_Iterations() {
	Lines := _KLVF_Lines()
	With(Count) => _KLVF_Join(Lines, ["header", "folder", StrReplace(Lines["recovery"], ":7:", ":" . Count . ":")])
	for Count in [1, KL_VAULT_MAX_RECOVERY_ITERATIONS]
		AssertEqual(Count, KL_Vault_ParseFile(With(Count))["recovery"]["iterations"])
	for Count in [0, KL_VAULT_MAX_RECOVERY_ITERATIONS + 1]
		_KLVF_AssertRefused(With(Count), "malformed", Count . " iterations")
}
Test("Vault file: the derivation count stays between one and its bound (vault-file-lines)", _KLVF_Iterations)

_KLVF_AddLine() {
	VaultFile := _KL_Vault_NewFile("f0")
	for Pair in [["b", "one"], ["a", "two"], ["b", "three"]]
		_KL_Vault_AddLine(VaultFile, "devices", "order", Pair[1], Pair[2])
	AssertEqual("2 b a", VaultFile["order"].Length . " " . VaultFile["order"][1] . " " . VaultFile["order"][2])
	AssertEqual("three", VaultFile["devices"]["b"], "a device joined again has one line, the last one")
	AssertEqual("f0 0 0", VaultFile["folder_id"] . " " . VaultFile["former"].Count . " " . VaultFile["former_order"].Length)
}
Test("Vault file: a device joined twice keeps one line (vault-file-lines)", _KLVF_AddLine)





; ==================================
; ==================================
; ======= 2/ Where files are =======
; ==================================
; ==================================

_KLVF_Init(Home) {
	KL_Vault_ResetForTest()
	AssertFalse(KL_Vault_IsInitialized())
	AssertThrows(() => KL_Vault_Load(), "a keyring without files is not loaded")
	KL_Vault_Init(Home.Root . "\synced\/", Home.Root . "\own\")
	AssertTrue(KL_Vault_IsInitialized())
	AssertEqual(Home.Root . "\synced\" . KL_VAULT_FILE_NAME, KL_VAULT_FilePath)
	AssertEqual(Home.Root . "\own\" . KL_VAULT_DEVICE_FILE_NAME, KL_VAULT_DeviceKeyPath)
	AssertEqual(Home.Root . "\own\" . KL_VAULT_COPY_FILE_NAME, KL_VAULT_CopyPath)
	AssertEqual(Home.Root . "\own\" . KL_VAULT_NOTED_FILE_NAME, KL_VAULT_NotedPath)
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault: file " . KL_VAULT_FilePath . "."))
	AssertThrows(() => KL_Vault_Init(Home.Root . "\other", Home.Root . "\other"), "its files are named once")
	AssertEqual(Home.Root . "\synced\" . KL_VAULT_FILE_NAME, KL_VAULT_FilePath, "and never change")
	KL_Vault_ResetForTest()
	AssertEqual("", KL_VAULT_State . KL_VAULT_FilePath . KL_VAULT_DeviceKeyPath . KL_VAULT_CopyPath . KL_VAULT_NotedPath)
}
Test("Vault files: only vault.key is in the synced folder (vault-file-places)", VaultHome_Run.Bind(_KLVF_Init))

_KLVF_ReadText(Home) {
	Path := Home.Root . "\text", Status := ""
	AssertEqual("", _KL_Vault_ReadText(Path, &Status))
	AssertEqual("absent", Status)
	VaultHome_Put(Path, "é`n")
	AssertEqual("é`n", _KL_Vault_ReadText(Path, &Status))
	AssertEqual("ok", Status)
	VaultHome_Block(Path)
	AssertEqual("", _KL_Vault_ReadText(Path, &Status))
	AssertTrue(RegExMatch(Status, "\Aunreadable: .+") > 0, "what is there and cannot be read is not absent: " . Status)
}
Test("Vault files: a file that cannot be read is told from none (vault-file-read)", VaultHome_Run.Bind(_KLVF_ReadText))

; The file the keyring uses, as "reason|lost|folder".
_KLVF_Current() {
	Reason := "stale", Lost := "stale"
	VaultFile := _KL_Vault_CurrentFile(&Reason, &Lost)
	return Reason . "|" . Lost . "|" . ((VaultFile is Map) ? VaultFile["folder_id"] : "none")
}

_KLVF_CurrentFile(Home) {
	Own := _KLVF_Join(_KLVF_Lines(), ["header", "folder", "recovery"]), Copy := StrReplace(Own, "f0`n", "c0`n")
	AssertEqual("absent|0|none", _KLVF_Current())
	VaultHome_Put(KL_VAULT_FilePath, "cut")
	AssertEqual("unknown-format|0|none", _KLVF_Current())
	VaultHome_Put(KL_VAULT_FilePath, "")
	AssertEqual("malformed|0|none", _KLVF_Current())
	VaultHome_Put(KL_VAULT_CopyPath, Copy)
	AssertEqual("|1|00000000000000c0", _KLVF_Current(), "this device's copy answers for a damaged file")
	VaultHome_Put(KL_VAULT_FilePath, KL_VAULT_FILE_HEADER . "9`n")
	AssertEqual("unknown-format|0|none", _KLVF_Current(), "and never for the file of a later version")
	FileDelete(KL_VAULT_FilePath)
	AssertEqual("|1|00000000000000c0", _KLVF_Current())
	VaultHome_Put(KL_VAULT_FilePath, Own)
	AssertTrue(RegExMatch(_KLVF_Current(), "\A[^|]*\|0\|00000000000000f0\z") > 0, "a good file needs no copy")
	VaultHome_Block(KL_VAULT_FilePath)
	AssertTrue(RegExMatch(_KLVF_Current(), "\Aunreadable: .+\|0\|none\z") > 0, "nor does one that cannot be read now")
	DirDelete(KL_VAULT_FilePath)
	VaultHome_Put(KL_VAULT_CopyPath, KL_VAULT_FILE_HEADER . "`ncut")
	AssertEqual("malformed|0|none", _KLVF_Current(), "a damaged copy is not an absent vault")
	VaultHome_Block(KL_VAULT_CopyPath)
	AssertTrue(RegExMatch(_KLVF_Current(), "\Aunreadable: .+\|0\|none\z") > 0)
}
Test("Vault files: the copy answers for a lost or cut file only (vault-file-read)", VaultHome_Run.Bind(_KLVF_CurrentFile))





; =========================
; =========================
; ======= 3/ Writes =======
; =========================
; =========================

; A file of one folder key, with nothing sealed for a device.
_KLVF_NewFile(FolderId := "00000000000000f0") {
	return KL_Vault_ParseFile(StrReplace(_KLVF_Join(_KLVF_Lines(), ["header", "folder", "recovery"]), "00000000000000f0", FolderId))
}

_KLVF_Publish(Home) {
	VaultFile := _KLVF_NewFile(), Text := KL_Vault_SerializeFile(VaultFile), Reason := ""
	AssertTrue(_KL_Vault_Publish(VaultFile, &Reason))
	AssertEqual("", Reason)
	AssertEqual(Text, VaultHome_Text(KL_VAULT_FilePath))
	AssertEqual(Text, VaultHome_Text(KL_VAULT_CopyPath), "this device keeps its copy")
	; Half a surrogate pair has no UTF-8 form, so what is on disk differs from what was meant
	VaultFile["folder_id"] := Chr(0xD800)
	AssertFalse(_KL_Vault_Publish(VaultFile, &Reason))
	AssertEqual("write-not-verified", Reason)
	AssertEqual(Text, VaultHome_Text(KL_VAULT_CopyPath), "a write that does not read back never reaches the copy")
	VaultHome_Block(KL_VAULT_FilePath)
	AssertFalse(_KL_Vault_Publish(_KLVF_NewFile("00000000000000f1"), &Reason))
	AssertEqual("write-failed", Reason)
	AssertEqual(1, JournalHome_Logged(Home, "The vault file could not be written ("))
	AssertEqual(Text, VaultHome_Text(KL_VAULT_CopyPath))
	loop files Home.Metrics . "\*.tmp"
		AssertTrue(false, "a refused write leaves its stage: " . A_LoopFileName)
}
Test("Vault files: a write counts only once it reads back (vault-file-write)", VaultHome_Run.Bind(_KLVF_Publish))

_KLVF_KeepCopy(Home) {
	_KL_Vault_KeepCopy("text a")
	AssertEqual("text a", VaultHome_Text(KL_VAULT_CopyPath))
	Before := VaultHome_Identity(KL_VAULT_CopyPath)
	_KL_Vault_KeepCopy("text a")
	AssertEqual(Before, VaultHome_Identity(KL_VAULT_CopyPath), "an equal copy is not written again")
	_KL_Vault_KeepCopy("text A")
	AssertEqual("text A", VaultHome_Text(KL_VAULT_CopyPath), "a difference of case is one")
	AssertEqual(0, JournalHome_Logged(Home, "could not be written"))
	VaultHome_Block(KL_VAULT_CopyPath)
	_KL_Vault_KeepCopy("text b")
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] This device's copy of the vault file could not be written ("))
}
Test("Vault files: the copy is written when it differs, and a refusal is logged (vault-file-write)",
	VaultHome_Run.Bind(_KLVF_KeepCopy))





; =============================
; =============================
; ======= 4/ Device key =======
; =============================
; =============================

_KLVF_DeviceKey(Home) {
	Reason := ""
	AssertEqual("", _KL_Vault_DeviceKey(false, &Reason))
	AssertEqual("needs-recovery", Reason)
	AssertFalse(FileExist(KL_VAULT_DeviceKeyPath), "reading makes no key")
	Key := _KL_Vault_DeviceKey(true, &Reason)
	AssertEqual(32, Key.Size)
	AssertEqual("", Reason)
	Stored := VaultHome_Text(KL_VAULT_DeviceKeyPath)
	AssertFalse(InStr(Stored, CryptoBase64Encode(Key)), "the key is not on disk as it is")
	for Create in [false, true]
		AssertEqual(KL_Vault_Hex(Key), KL_Vault_Hex(_KL_Vault_DeviceKey(Create, &Reason)), "the same key each time")
	VaultHome_Put(KL_VAULT_DeviceKeyPath, " `t" . Stored . "`r`n")
	AssertEqual(KL_Vault_Hex(Key), KL_Vault_Hex(_KL_Vault_DeviceKey(false, &Reason)))
}
Test("Vault device key: made once, sealed by the account and read back (vault-device-key)",
	VaultHome_Run.Bind(_KLVF_DeviceKey))

_KLVF_DeviceKeyDamaged(Home) {
	Short := CryptoBase64Encode(CryptoDpapiProtect(Buffer(16, 1), KL_VAULT_DPAPI_ENTROPY))
	Foreign := CryptoBase64Encode(CryptoDpapiProtect(Buffer(32, 1), "another purpose"))
	for Damaged in ["damaged", "", Short, Foreign] {
		Reason := ""
		VaultHome_Put(KL_VAULT_DeviceKeyPath, Damaged)
		AssertEqual("", _KL_Vault_DeviceKey(true, &Reason))
		AssertEqual("store-corrupt", Reason, "case " . A_Index)
		AssertEqual(Damaged, VaultHome_Text(KL_VAULT_DeviceKeyPath), "what may still be recovered is never replaced")
	}
	VaultHome_Block(KL_VAULT_DeviceKeyPath)
	AssertEqual("", _KL_Vault_DeviceKey(true, &Reason))
	AssertContains(Reason, "unreadable: ")
}
Test("Vault device key: a damaged one is refused and left as it is (vault-device-key)",
	VaultHome_Run.Bind(_KLVF_DeviceKeyDamaged))

_KLVF_DeviceKeyNotStored(Home) {
	global KL_VAULT_DeviceKeyPath
	KL_VAULT_DeviceKeyPath := Home.Root . "\missing\device.key"
	Reason := ""
	AssertEqual("", _KL_Vault_DeviceKey(true, &Reason), "a key that would be lost at the next start is not used")
	AssertEqual("store-failed", Reason)
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] This device's vault key could not be stored ("))
}
Test("Vault device key: one that cannot be stored is not used (vault-device-key)",
	VaultHome_Run.Bind(_KLVF_DeviceKeyNotStored))
