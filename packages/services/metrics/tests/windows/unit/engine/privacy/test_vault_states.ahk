; tests/unit/metrics/engine/privacy/test_vault_states.ahk

; ==============================================================================
; MODULE: Vault State Tests (Windows)
; DESCRIPTION:
; What loading, creating and opening a vault leave behind when one file is lost,
; damaged or refused: the keys this device had stay known, a key is never
; overwritten by a file that lacks it, and each refusal says why.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ============================
; ============================
; ======= 1/ In memory =======
; ============================
; ============================

_KLVS_Lock(Home) {
	OpenVault_Attach()
	Id := KL_VAULT_FolderId
	AssertEqual("locked", _KL_Vault_Lock("store-corrupt"))
	AssertEqual("locked store-corrupt", KL_VAULT_State . " " . KL_VAULT_LockedReason)
	AssertEqual("", KL_VAULT_FolderKey, "no key stays in memory")
	AssertEqual("", KL_VAULT_FolderId . KL_Vault_KnownIds() . KL_Vault_KeyFor(Id) . KL_Vault_MacKeyFor(Id))
	AssertEqual("absent", _KL_Vault_Lock("absent"))
	AssertEqual("absent|", KL_VAULT_State . "|" . KL_VAULT_LockedReason, "a vault that never was has nothing to say")
	OpenVault_Attach()
	AssertEqual("unlocked|" . Id, KL_VAULT_State . KL_VAULT_LockedReason . "|" . KL_VAULT_FolderId)
}
Test("Vault state: a locked vault keeps no key in memory (vault-state-memory)", VaultHome_Run.Bind(_KLVS_Lock))

_KLVS_Unlock(Home) {
	Key := Buffer(32, 1), Former := Buffer(32, 2), Lost := Buffer(32, 3)
	VaultFile := _KL_Vault_NewFile(KL_Vault_KeyId(Key))
	_KL_Vault_AddLine(VaultFile, "former", "former_order", KL_Vault_KeyId(Lost), _KL_Vault_Seal(Buffer(32, 9), Lost))
	_KL_Vault_AddLine(VaultFile, "former", "former_order", KL_Vault_KeyId(Former),
		_KL_Vault_Seal(_KL_Vault_FormerKey(Key), Former))
	_KL_Vault_Learn(Buffer(32, 8))
	_KL_Vault_Unlock(Key, VaultFile)
	AssertEqual(KL_Vault_Hex(Key), KL_Vault_Hex(KL_VAULT_FolderKey))
	AssertEqual(KL_Vault_KeyId(Key), KL_VAULT_FolderId)
	AssertEqual(KL_Vault_Hex(Former), KL_Vault_Hex(KL_Vault_KeyFor(KL_Vault_KeyId(Former))))
	AssertEqual(KL_Vault_Hex(KL_Vault_MacKey(Former)), KL_Vault_Hex(KL_Vault_MacKeyFor(KL_Vault_KeyId(Former))))
	AssertEqual("", KL_Vault_KeyFor(KL_Vault_KeyId(Lost)))
	AssertEqual(1, JournalHome_Logged(Home, "The former folder key " . KL_Vault_KeyId(Lost) . " could not be opened (unknown-key)."))
	A := KL_Vault_KeyId(Key), B := KL_Vault_KeyId(Former)
	AssertEqual(StrCompare(A, B) < 0 ? A . "," . B : B . "," . A, KL_Vault_KnownIds(), "the keys of before are gone")
	_KL_Vault_Unlock(Key, _KL_Vault_NewFile(A))
	AssertEqual(A, KL_Vault_KnownIds())
}
Test("Vault state: an open vault knows its key and the former ones that open (vault-state-memory)",
	VaultHome_Run.Bind(_KLVS_Unlock))





; =======================
; =======================
; ======= 2/ Load =======
; =======================
; =======================

; Creates the vault of this device and returns its recovery code.
_KLVS_Create() {
	Reason := ""
	Code := KL_Vault_Create(&Reason)
	AssertTrue(Code != "", "the vault is created: " . Reason)
	return Code
}

_KLVS_LoadLocked(Home) {
	Code := _KLVS_Create(), Whole := VaultHome_Text(KL_VAULT_FilePath)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertFalse(FileExist(KL_VAULT_DeviceKeyPath), "loading makes no key")
	AssertFalse(FileExist(KL_VAULT_CopyPath), "nor a copy it could not open")
	Reason := ""
	_KL_Vault_DeviceKey(true, &Reason)
	AssertEqual("locked", KL_Vault_Load(), "a key without a line in the file opens nothing")
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_FilePath))
	VaultHome_Block(KL_VAULT_FilePath)
	AssertEqual("locked", VaultHome_Restart(Home))
	AssertContains(KL_VAULT_LockedReason, "unreadable: ")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault created."))
	AssertEqual(0, JournalHome_Logged(Home, "Metrics vault unlocked."))
}
Test("Vault load: a vault this device cannot open is left as it is (vault-state-load)", VaultHome_Run.Bind(_KLVS_LoadLocked))

_KLVS_LoadCopy(Home) {
	_KLVS_Create()
	Whole := VaultHome_Text(KL_VAULT_FilePath)
	VaultHome_Put(KL_VAULT_CopyPath, KL_VAULT_FILE_HEADER . "`ncut")
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] This device's copy of the vault file is unusable (malformed)."))
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault unlocked."))
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_CopyPath), "a damaged copy is made again")
	FileDelete(KL_VAULT_CopyPath)
	AssertEqual("unlocked", VaultHome_Restart(Home, , true))
	AssertFalse(FileExist(KL_VAULT_CopyPath), "the dashboard's process writes nothing")
	Before := VaultHome_Identity(KL_VAULT_FilePath)
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_CopyPath))
	AssertEqual(Before, VaultHome_Identity(KL_VAULT_FilePath), "a whole file is not written again")
	AssertEqual(1, JournalHome_Logged(Home, "is unusable"), "no copy is no damage")
	AssertEqual(0, JournalHome_Logged(Home, "restored from its copy"))
}
Test("Vault load: a lost or damaged copy is made again from the file (vault-state-load)", VaultHome_Run.Bind(_KLVS_LoadCopy))

_KLVS_LoadHeals(Home) {
	_KLVS_Create()
	Whole := VaultHome_Text(KL_VAULT_FilePath), Id := KL_VAULT_FolderId
	VaultHome_Put(KL_VAULT_FilePath, RegExReplace(Whole, "device:[^\n]+\n"))
	AssertEqual("unlocked", VaultHome_Restart(Home), "its own line comes back from the copy")
	AssertEqual(Id, KL_VAULT_FolderId)
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_FilePath))
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The vault file had lost entries of this device; they were restored"))
	; The synced folder is not there: the vault opens from the copy, and says it could not heal
	KL_Vault_ResetForTest()
	KL_Vault_Init(Home.Root . "\unplugged", Home.Local)
	AssertEqual("unlocked", KL_Vault_Load())
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The vault file could not be healed (write-failed)."))
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_CopyPath))
}
Test("Vault load: a line that a sync lost comes back from the copy (vault-state-load)", VaultHome_Run.Bind(_KLVS_LoadHeals))

; A vault file whose folder key opens on this device, and nothing else in common
; with the vault the device had.
_KLVS_FileFor(Key) {
	Reason := ""
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	VaultFile := _KL_Vault_NewFile(KL_Vault_KeyId(Key))
	VaultFile["recovery"] := _KL_Vault_NewRecovery(Key)[1]
	_KL_Vault_AddLine(VaultFile, "devices", "order", KL_Vault_KeyId(Wrapping), _KL_Vault_Seal(Wrapping, Key))
	return VaultFile
}

_KLVS_LoadCarries(Home) {
	_KLVS_Create()
	Row := KL_Enc_Encrypt("typed before"), FormerId := KL_VAULT_FolderId, Key := Buffer(32, 7)
	VaultHome_Put(KL_VAULT_FilePath, KL_Vault_SerializeFile(_KLVS_FileFor(Key)))
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual(KL_Vault_KeyId(Key), KL_VAULT_FolderId)
	AssertEqual("typed before", KL_Enc_Decrypt(Row))
	AssertContains(VaultHome_Text(KL_VAULT_FilePath), "`nformer:" . FormerId . ":", "the other devices get the former key")
	AssertEqual(VaultHome_Text(KL_VAULT_FilePath), VaultHome_Text(KL_VAULT_CopyPath))
	; The same vault again, without the former line
	VaultHome_Put(KL_VAULT_FilePath, KL_Vault_SerializeFile(_KLVS_FileFor(Key)))
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual("typed before", KL_Enc_Decrypt(Row))
	AssertContains(VaultHome_Text(KL_VAULT_FilePath), "`nformer:" . FormerId . ":", "a former key a sync dropped comes back")
}
Test("Vault load: the key of a replaced vault joins the new one (vault-state-former)", VaultHome_Run.Bind(_KLVS_LoadCarries))

_KLVS_LoadKeepsTrace(Home) {
	_KLVS_Create()
	; This device's line of the copy opens nothing: its key could only come from elsewhere
	Copy := RegExReplace(VaultHome_Text(KL_VAULT_CopyPath), "device:\w+:[^\n]+", "device:00000000000000aa:" . KL_Enc_Encrypt("x"))
	VaultHome_Put(KL_VAULT_CopyPath, Copy)
	VaultHome_Put(KL_VAULT_FilePath, KL_Vault_SerializeFile(_KLVS_FileFor(Buffer(32, 7))))
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual(1, JournalHome_Logged(Home,
		"[WARNING] [Keystats] The former vault of this device could not be carried over (needs-recovery)."))
	AssertEqual(Copy, VaultHome_Text(KL_VAULT_CopyPath), "the last trace of a key is never overwritten")
}
Test("Vault load: the last trace of a key is never overwritten (vault-state-former)", VaultHome_Run.Bind(_KLVS_LoadKeepsTrace))

_KLVS_LoadReplaced(Home) {
	_KLVS_Create()
	Row := KL_Enc_Encrypt("typed before"), Own := KL_VAULT_FolderId, Copy := VaultHome_Text(KL_VAULT_CopyPath)
	Other := _KLVS_FileFor(Buffer(32, 7))
	Other["devices"] := Map(), Other["order"] := []
	VaultHome_Put(KL_VAULT_FilePath, KL_Vault_SerializeFile(Other))
	AssertEqual("locked", VaultHome_Restart(Home), "another vault took its place")
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertEqual(Own, KL_Vault_KnownIds())
	AssertEqual("typed before", KL_Enc_Decrypt(Row), "what this device sealed stays readable")
	AssertEqual(Copy, VaultHome_Text(KL_VAULT_CopyPath))
	FileDelete(KL_VAULT_CopyPath)
	AssertEqual("locked", VaultHome_Restart(Home), "without a copy too")
	AssertEqual("", KL_Vault_KnownIds())
}
Test("Vault load: a replaced vault leaves this device's rows readable (vault-state-former)",
	VaultHome_Run.Bind(_KLVS_LoadReplaced))

; What _KL_Vault_KeepFormer answers, as "result|changed|reason".
_KLVS_Keep(VaultFile, Key, Copy, Wrapping) {
	Changed := "stale", Reason := "stale"
	Kept := _KL_Vault_KeepFormer(VaultFile, Key, Copy, Wrapping, &Changed, &Reason)
	return Kept . "|" . Changed . "|" . Reason
}

_KLVS_KeepFormer(Home) {
	Key := Buffer(32, 1), Other := Buffer(32, 2), Reason := ""
	Wrapping := _KL_Vault_DeviceKey(true, &Reason)
	Mine := _KLVS_FileFor(Key), Theirs := _KLVS_FileFor(Other)
	AssertEqual("1|0|", _KLVS_Keep(Mine, Key, "", Wrapping), "without a copy there is nothing to carry")
	AssertEqual("1|0|", _KLVS_Keep(Mine, Key, _KLVS_FileFor(Key), Wrapping))
	; The other vault holds this vault's own key as a former one: only its folder key is new
	_KL_Vault_AddLine(Theirs, "former", "former_order", KL_Vault_KeyId(Key), _KL_Vault_Seal(_KL_Vault_FormerKey(Other), Key))
	AssertEqual("1|1|", _KLVS_Keep(Mine, Key, Theirs, Wrapping))
	AssertEqual(1, Mine["former_order"].Length)
	AssertEqual(KL_Vault_KeyId(Other), Mine["former_order"][1])
	AssertEqual("1|0|", _KLVS_Keep(Mine, Key, Theirs, Wrapping), "a key is carried once")
	; One former key of the other vault does not open: nothing of it is taken for whole
	Fresh := _KLVS_FileFor(Key)
	_KL_Vault_AddLine(Theirs, "former", "former_order", "00000000000000ee", _KL_Vault_Seal(Buffer(32, 9), Buffer(32, 3)))
	AssertEqual("0|0|unknown-key", _KLVS_Keep(Fresh, Key, Theirs, Wrapping))
	AssertEqual(0, Fresh["former_order"].Length)
}
Test("Vault load: each former key is carried once, or the refusal is told (vault-state-former)",
	VaultHome_Run.Bind(_KLVS_KeepFormer))





; =========================
; =========================
; ======= 3/ Create =======
; =========================
; =========================

; What KL_Vault_Create answers when it must refuse, and that nothing was made.
_KLVS_AssertNotCreated(Expected, Message) {
	Reason := "stale", Before := KL_VAULT_State
	AssertEqual("", KL_Vault_Create(&Reason), Message)
	AssertTrue(InStr(Reason, Expected) == 1, Message . ": " . Reason)
	AssertEqual(Before, KL_VAULT_State, Message)
}

_KLVS_CreateRefused(Home) {
	KL_Vault_Load()
	VaultHome_Block(KL_VAULT_FilePath)
	_KLVS_AssertNotCreated("unreadable: ", "a file that cannot be read now may be a vault")
	DirDelete(KL_VAULT_FilePath)
	VaultHome_Put(KL_VAULT_CopyPath, KL_VAULT_FILE_HEADER . "`ncut")
	_KLVS_AssertNotCreated("malformed", "a damaged copy may be the last trace of one")
	FileDelete(KL_VAULT_CopyPath)
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	_KLVS_AssertNotCreated("store-corrupt", "this device could not open it again")
	AssertFalse(FileExist(KL_VAULT_FilePath), "no refused vault is on disk")
	FileDelete(KL_VAULT_DeviceKeyPath)
	_KLVS_Create()
	_KLVS_AssertNotCreated("exists", "there is one")
	FileDelete(KL_VAULT_FilePath)
	_KLVS_AssertNotCreated("exists", "its copy still opens it")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault created."))
}
Test("Vault create: never beside a vault, a trace of one or a damaged key (vault-state-create)",
	VaultHome_Run.Bind(_KLVS_CreateRefused))
