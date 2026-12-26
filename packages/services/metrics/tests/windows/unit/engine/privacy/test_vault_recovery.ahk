; tests/unit/metrics/engine/privacy/test_vault_recovery.ahk

; ==============================================================================
; MODULE: Vault Recovery and Adoption Tests (Windows)
; DESCRIPTION:
; Opening with a recovery code, renewing it, and what travels with a transfer: a
; refused step changes no file and no key, and says why.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ================================
; ================================
; ======= 1/ With the code =======
; ================================
; ================================

; Creates the vault of this device and returns its recovery code.
_KLVR_Create() {
	Reason := ""
	Code := KL_Vault_Create(&Reason)
	AssertTrue(Code != "", "the vault is created: " . Reason)
	return Code
}

; A code that reads well and opens nothing.
_KLVR_OtherCode() {
	return KL_Vault_RecoveryCode(Buffer(20, 0x33))
}

; That the code opens nothing for this reason, and that neither file changed.
_KLVR_AssertRefused(Code, Expected, Message) {
	Read() => FileExist(KL_VAULT_FilePath) ? VaultHome_Text(KL_VAULT_FilePath) : ""
	Reason := "stale", Before := Read()
	AssertFalse(KL_Vault_UnlockWithRecovery(Code, &Reason), Message)
	AssertTrue(InStr(Reason, Expected) == 1, Message . ": " . Reason)
	AssertEqual("locked", KL_VAULT_State, Message)
	AssertEqual(Before, Read(), Message)
}

_KLVR_UnlockRefused(Home) {
	Code := _KLVR_Create(), Whole := VaultHome_Text(KL_VAULT_FilePath)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	_KLVR_AssertRefused("typed", "malformed", "a text that is no code")
	_KLVR_AssertRefused(_KLVR_OtherCode(), "wrong-code", "the code of another vault")
	AssertFalse(FileExist(KL_VAULT_DeviceKeyPath), "a wrong code makes no key")
	; The code is right and the recovery line is not: the person did not mistype
	Line := RegExReplace(Whole, "s).*(recovery:[^\n]+)\n.*", "$1"), Last := SubStr(Line, -1)
	VaultHome_Put(KL_VAULT_FilePath, StrReplace(Whole, Line, SubStr(Line, 1, -1) . (Last == "0" ? "1" : "0")))
	_KLVR_AssertRefused(Code, "mac-mismatch", "a damaged recovery line")
	VaultHome_Put(KL_VAULT_FilePath, Whole)
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	_KLVR_AssertRefused(Code, "store-corrupt", "a damaged device key")
	FileDelete(KL_VAULT_DeviceKeyPath)
	VaultHome_Block(KL_VAULT_CopyPath)
	_KLVR_AssertRefused(Code, "unreadable: ", "a copy that may hold another vault's key")
	DirDelete(KL_VAULT_CopyPath)
	AssertEqual(0, JournalHome_Logged(Home, "opened with the recovery code"))
	Reason := "stale"
	AssertTrue(KL_Vault_UnlockWithRecovery(Code, &Reason), Reason)
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault opened with the recovery code."))
	FileDelete(KL_VAULT_FilePath), FileDelete(KL_VAULT_CopyPath)
	_KL_Vault_Lock("test")
	_KLVR_AssertRefused(Code, "absent", "no vault at all")
}
Test("Vault recovery: each refusal says why and changes no file (vault-recovery-refused)",
	VaultHome_Run.Bind(_KLVR_UnlockRefused))

_KLVR_UnlockCopies(Home) {
	Code := _KLVR_Create()
	VaultHome_Restart(Home, "other")
	VaultHome_Put(KL_VAULT_CopyPath, KL_VAULT_FILE_HEADER . "`ncut")
	Reason := ""
	AssertTrue(KL_Vault_UnlockWithRecovery(Code, &Reason), "a damaged copy holds nothing any more: " . Reason)
	AssertEqual(VaultHome_Text(KL_VAULT_FilePath), VaultHome_Text(KL_VAULT_CopyPath))
	AssertEqual("unlocked", VaultHome_Restart(Home, "other"), "the device has its own line")
	; Its key was lost with a new Windows account: the copy opens nothing, the code still does
	FileDelete(KL_VAULT_DeviceKeyPath)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	AssertTrue(KL_Vault_UnlockWithRecovery(Code, &Reason), Reason)
	AssertEqual("unlocked", VaultHome_Restart(Home, "other"))
}
Test("Vault recovery: a copy that opens nothing does not refuse the code (vault-recovery-copy)",
	VaultHome_Run.Bind(_KLVR_UnlockCopies))

_KLVR_UnlockKeepsTrace(Home) {
	Code := _KLVR_Create(), Whole := VaultHome_Text(KL_VAULT_FilePath)
	VaultHome_Restart(Home, "other")
	FileDelete(KL_VAULT_FilePath)
	KL_Vault_Load()
	_KLVR_Create()
	; This device's line of its former vault no longer opens
	Reason := "", Id := KL_Vault_KeyId(_KL_Vault_DeviceKey(false, &Reason))
	Copy := RegExReplace(VaultHome_Text(KL_VAULT_CopyPath), "device:[^\n]+", "device:" . Id . ":" . KL_Enc_Encrypt("x"))
	VaultHome_Put(KL_VAULT_CopyPath, Copy)
	VaultHome_Put(KL_VAULT_FilePath, Whole)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	_KLVR_AssertRefused(Code, "unknown-key", "a former key that would be lost")
	AssertEqual(Copy, VaultHome_Text(KL_VAULT_CopyPath))
}
Test("Vault recovery: the last trace of another vault is not lost for a code (vault-recovery-copy)",
	VaultHome_Run.Bind(_KLVR_UnlockKeepsTrace))

_KLVR_UnlockNotWritten(Home) {
	Code := _KLVR_Create()
	FileCopy(KL_VAULT_CopyPath, Home.Root . "\copy")
	KL_Vault_ResetForTest()
	DirCreate(Home.Root . "\other")
	KL_Vault_Init(Home.Root . "\unplugged", Home.Root . "\other")
	FileCopy(Home.Root . "\copy", KL_VAULT_CopyPath)
	AssertEqual("locked", KL_Vault_Load())
	_KLVR_AssertRefused(Code, "write-failed", "a folder that is not there")
}
Test("Vault recovery: a vault that cannot be written is not opened (vault-recovery-refused)",
	VaultHome_Run.Bind(_KLVR_UnlockNotWritten))

_KLVR_Renew(Home) {
	global KL_VAULT_FilePath
	Refused(Expected, Message) {
		Reason := "stale"
		AssertEqual("", KL_Vault_RenewRecovery(&Reason), Message)
		AssertEqual(Expected, Reason, Message)
	}
	KL_Vault_Load()
	Refused("locked", "no vault is open")
	_KLVR_Create()
	Path := KL_VAULT_FilePath, Whole := VaultHome_Text(Path), Copy := VaultHome_Text(KL_VAULT_CopyPath)
	KL_VAULT_FilePath := Home.Root . "\missing\vault.key"
	Refused("write-failed", "no code is shown that opens nothing")
	KL_VAULT_FilePath := Path
	FileDelete(Path), FileDelete(KL_VAULT_CopyPath)
	Refused("absent", "both files are gone")
	Other := KL_Vault_ParseFile(Whole)
	Other["folder_id"] := "00000000000000ff"
	VaultHome_Put(Path, KL_Vault_SerializeFile(Other))
	Refused("key-mismatch", "the file of another vault")
	AssertEqual(KL_Vault_SerializeFile(Other), VaultHome_Text(Path), "its recovery line is not replaced")
	AssertEqual(0, JournalHome_Logged(Home, "a new recovery code replaces"))
	VaultHome_Put(Path, Whole)
	Reason := ""
	Code := KL_Vault_RenewRecovery(&Reason)
	AssertTrue(KL_Vault_ParseRecoveryCode(Code) is Buffer, Reason)
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault: a new recovery code replaces the previous one."))
	AssertTrue(_KL_Vault_Recover(KL_Vault_ParseFile(VaultHome_Text(Path)), Code, &Reason) is Buffer, "it opens what is on disk")
}
Test("Vault recovery: a new code is shown only once it opens the file (vault-recovery-renew)", VaultHome_Run.Bind(_KLVR_Renew))





; ===========================
; ===========================
; ======= 2/ Transfer =======
; ===========================
; ===========================

_KLVR_TransferText(Home) {
	Refused(Expected, Message) {
		Reason := "stale"
		AssertEqual("", KL_Vault_TransferText(&Reason), Message)
		AssertEqual(Expected, Reason, Message)
	}
	KL_Vault_Load()
	Refused("locked", "no vault is open")
	_KLVR_Create()
	Whole := VaultHome_Text(KL_VAULT_FilePath)
	Text := KL_Vault_TransferText(&Reason)
	AssertEqual(RegExReplace(Whole, "device:[^\n]+\n"), Text, "everything but the device lines")
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_FilePath))
	Other := StrReplace(Whole, "folder:" . KL_VAULT_FolderId, "folder:00000000000000ff")
	VaultHome_Put(KL_VAULT_FilePath, Other)
	Refused("key-mismatch", "the file of another vault")
	FileDelete(KL_VAULT_FilePath), FileDelete(KL_VAULT_CopyPath)
	Refused("absent", "both files are gone")
}
Test("Vault transfer: the vault travels without its device lines (vault-transfer-key)", VaultHome_Run.Bind(_KLVR_TransferText))

_KLVR_OpenTransfer(Home) {
	KL_Vault_Load()
	Reason := "stale"
	AssertEqual("", KL_Vault_SealText("password", &Reason))
	AssertEqual("locked", Reason)
	Code := _KLVR_Create(), Key := KL_Vault_Hex(KL_VAULT_FolderKey)
	Text := KL_Vault_TransferText(), Sealed := KL_Vault_SealText("password é", &Reason)
	AssertTrue(KL_Vault_IsWholeEnvelope(Sealed))
	VaultHome_Restart(Home, "other")
	for Row in [["damaged", Code, "unknown-format"], [SubStr(Text, 1, -20), Code, "damaged"], [Text, _KLVR_OtherCode(), "wrong-code"],
		[Text, "typed", "malformed"]] {
		AssertEqual("", KL_Vault_OpenTransfer(Row[1], Row[2], &Reason))
		AssertEqual(Row[3], Reason)
	}
	Opened := KL_Vault_OpenTransfer(Text, Code, &Reason)
	AssertEqual("", Reason)
	AssertEqual(Key, KL_Vault_Hex(Opened["key"]))
	AssertEqual(Text, KL_Vault_SerializeFile(Opened["file"]))
	AssertEqual("password é", KL_Vault_OpenTransferText(Opened, Sealed, &Reason))
	AssertEqual("", KL_Vault_OpenTransferText(Opened, "typed", &Reason))
	AssertEqual("not-envelope", Reason)
	AssertEqual("locked", KL_VAULT_State, "opening a transfer changes nothing here")
}
Test("Vault transfer: only its own code opens it (vault-transfer-key)", VaultHome_Run.Bind(_KLVR_OpenTransfer))

; The transfer of a vault made on another computer, opened, and a row sealed there.
_KLVR_Foreign(Home) {
	KL_Vault_ResetForTest()
	for Folder in ["\away", "\away_local"]
		DirCreate(Home.Root . Folder)
	KL_Vault_Init(Home.Root . "\away", Home.Root . "\away_local")
	Code := _KLVR_Create(), Row := KL_Enc_Encrypt("typed away"), Id := KL_VAULT_FolderId
	Opened := KL_Vault_OpenTransfer(KL_Vault_TransferText(), Code)
	KL_Vault_ResetForTest()
	KL_Vault_Init(Home.Metrics, Home.Local)
	return {Transfer: Opened, Row: Row, Id: Id}
}

_KLVR_AssertNotAdopted(Transfer, Expected, Message) {
	Reason := "stale", Known := KL_Vault_KnownIds()
	AssertFalse(KL_Vault_Adopt(Transfer, &Reason), Message)
	AssertTrue(InStr(Reason, Expected) == 1, Message . ": " . Reason)
	AssertEqual(Known, KL_Vault_KnownIds(), Message)
}

_KLVR_AdoptFirst(Home) {
	global KL_VAULT_FilePath
	Away := _KLVR_Foreign(Home), Path := KL_VAULT_FilePath
	KL_Vault_Load()
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	_KLVR_AssertNotAdopted(Away.Transfer, "store-corrupt", "a key this device could not open again")
	FileDelete(KL_VAULT_DeviceKeyPath)
	KL_VAULT_FilePath := Home.Root . "\missing\vault.key"
	_KLVR_AssertNotAdopted(Away.Transfer, "write-failed", "a vault that is not on disk")
	AssertEqual("absent", KL_VAULT_State)
	KL_VAULT_FilePath := Path
	Reason := "stale"
	AssertTrue(KL_Vault_Adopt(Away.Transfer, &Reason), Reason)
	AssertEqual("", Reason)
	AssertEqual("unlocked " . Away.Id, KL_VAULT_State . " " . KL_VAULT_FolderId)
	AssertEqual("unlocked", VaultHome_Restart(Home), "it opens at the next start")
	AssertEqual("typed away", KL_Enc_Decrypt(Away.Row))
}
Test("Vault transfer: a computer without a vault takes the transferred one (vault-transfer-adopt)",
	VaultHome_Run.Bind(_KLVR_AdoptFirst))

_KLVR_AdoptBeside(Home) {
	Away := _KLVR_Foreign(Home)
	KL_Vault_Load()
	Code := _KLVR_Create(), Own := KL_VAULT_FolderId, Whole := VaultHome_Text(KL_VAULT_FilePath)
	VaultHome_Put(KL_VAULT_FilePath, StrReplace(Whole, "folder:" . Own, "folder:00000000000000ff"))
	_KLVR_AssertNotAdopted(Away.Transfer, "key-mismatch", "the file of another vault")
	FileDelete(KL_VAULT_CopyPath), FileDelete(KL_VAULT_FilePath)
	_KLVR_AssertNotAdopted(Away.Transfer, "absent", "this vault's file is gone")
	VaultHome_Put(KL_VAULT_FilePath, Whole)
	Reason := ""
	AssertTrue(KL_Vault_Adopt(Away.Transfer, &Reason), Reason)
	AssertEqual("unlocked " . Own, KL_VAULT_State . " " . KL_VAULT_FolderId, "this computer keeps its vault")
	AssertEqual("typed away", KL_Enc_Decrypt(Away.Row))
	Before := VaultHome_Identity(KL_VAULT_FilePath)
	AssertTrue(KL_Vault_Adopt(Away.Transfer, &Reason), Reason)
	AssertEqual(Before, VaultHome_Identity(KL_VAULT_FilePath), "a second import writes nothing")
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual("typed away", KL_Enc_Decrypt(Away.Row), "its rows read after a restart")
	AssertTrue(_KL_Vault_Recover(KL_Vault_ParseFile(VaultHome_Text(KL_VAULT_FilePath)), Code, &Reason) is Buffer,
		"and this computer's code still opens it")
}
Test("Vault transfer: a computer with a vault keeps it and reads the other's rows (vault-transfer-adopt)",
	VaultHome_Run.Bind(_KLVR_AdoptBeside))

_KLVR_AdoptRefused(Home) {
	Away := _KLVR_Foreign(Home)
	_KL_Vault_Lock("needs-recovery")
	_KLVR_AssertNotAdopted(Away.Transfer, "locked", "a locked vault")
	AssertFalse(FileExist(KL_VAULT_DeviceKeyPath), "nothing is written for it")
	_KL_Vault_Lock("absent")
	_KLVR_Create()
	Whole := VaultHome_Text(KL_VAULT_FilePath)
	; A former key of the transfer that does not open: its rows would be unreadable without a word
	_KL_Vault_AddLine(Away.Transfer["file"], "former", "former_order", "00000000000000ee",
		_KL_Vault_Seal(Buffer(32, 9), Buffer(32, 3)))
	_KLVR_AssertNotAdopted(Away.Transfer, "unknown-key", "a transfer with a damaged key")
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_FilePath))
}
Test("Vault transfer: a locked vault or a damaged key takes nothing in (vault-transfer-adopt)",
	VaultHome_Run.Bind(_KLVR_AdoptRefused))
