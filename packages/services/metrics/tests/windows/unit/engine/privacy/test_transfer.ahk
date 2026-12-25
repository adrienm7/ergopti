; tests/unit/metrics/engine/privacy/test_transfer.ahk

; ==============================================================================
; MODULE: Statistics Transfer, Backup and Vault Rows Tests (Windows)
; DESCRIPTION:
; Opens the transfer file of _shared/tests/corpus/keystats/vault_vectors.json,
; made by Node, tar and gzip as macOS and Linux make theirs, then exports,
; imports and copies real folders through CNG, DPAPI and the system's tar, and
; plays the menu rows with scripted dialogs. The Lua drivers run the same cases
; in transfer_job_contract.lua and vault_commands_contract.lua.
; ==============================================================================





; ============================
; ============================
; ======= 1/ Harness =========
; ============================
; ============================

global _KLT_DEVICE := "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
global _KLT_LEDGER := "-- ledger`nINSERT INTO t VALUES ('sealed é');`nCOMMIT;`n"

; Runs Body(Root) with a short derivation, the keyring of the computer « old »
; and no remembered copy folder, then puts everything back.
_KLT_With(Body) {
	global KL_VAULT_RECOVERY_ITERATIONS, _ConfigDir
	Root := A_Temp . "\ergopti_transfer_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	SavedIterations := KL_VAULT_RECOVERY_ITERATIONS, SavedConfig := IsSet(_ConfigDir) ? _ConfigDir : ""
	SavedDevice := Keystats.by_device_dir, SavedRoot := EnvGet(AppDirsWindowsSupportBaseEnv())
	KL_VAULT_RECOVERY_ITERATIONS := 4
	DirCreate(Root)
	try {
		_KLT_Computer(Root, "old")
		Body(Root)
	} finally {
		KL_Vault_ResetForTest()
		KLVaultKeeper.ports := Map()
		KLVaultMenu.ports := "", KLBackup.state := "", KLBackup.tried_at := 0
		KL_VAULT_RECOVERY_ITERATIONS := SavedIterations, _ConfigDir := SavedConfig
		Keystats.by_device_dir := SavedDevice
		EnvSet(AppDirsWindowsSupportBaseEnv(), SavedRoot)
		AssertTrue(KL_TransferFiles_RemoveFolder(Root), "the test folder is removed")
	}
}

; Becomes the computer Name: its configuration folder, local folder and vault.
_KLT_Computer(Root, Name) {
	global _ConfigDir
	Home := Root . "\" . Name
	EnvSet(AppDirsWindowsSupportBaseEnv(), Home . "\local")
	DirCreate(AppFoldersRoot())
	DirCreate(Home . "\config\metrics\by_device")
	DirCreate(Home . "\config\hotstrings")
	_ConfigDir := Home . "\config\"
	Keystats.by_device_dir := Home . "\config\metrics\by_device\own\"
	KLBackup.state := "", KLBackup.tried_at := 0
	KL_Vault_ResetForTest()
	KL_Vault_Init(Home . "\config\metrics", AppFoldersRoot())
	KLVaultKeeper.next_attempt := 0, KLVaultKeeper.refused := "", KLVaultKeeper.noted := 0, KLVaultKeeper.reminded := false
	KL_Vault_Load()
	return Home . "\config\metrics"
}

_KLT_AddDevice(MetricsDir, Id, Ledger, Host) {
	DirCreate(MetricsDir . "\by_device\" . Id)
	FileAppend(Ledger, MetricsDir . "\by_device\" . Id . "\data.sql", "UTF-8-RAW")
	FileAppend('{"device_id":"' . Id . '","name":"Vieil ordinateur","host_signature":"' . Host . '"}',
		MetricsDir . "\by_device\" . Id . "\device.json", "UTF-8-RAW")
}

; Marks every stored row as sealed by the open vault.
_KLT_MarkSealed() {
	DirCreate(Keystats.by_device_dir)
	AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
}

_KLT_Text(Path) {
	return FileRead(Path, "UTF-8-RAW")
}





; =============================
; =============================
; ======= 2/ Transfer =========
; =============================
; =============================

_KLT_Corpus() {
	_KLT_With(_KLT_CorpusBody)
}
_KLT_CorpusBody(Root) {
	Vector := _KLV_Vectors()["transfer"]
	Path := Root . "\corpus file"
	FSWriteBytesStrict(Path, CryptoBase64Decode(Vector["file_base64"]))
	Opened := KL_Transfer_Open(Path, Vector["recovery_code"], &Reason)
	AssertTrue(Opened is Map, "the corpus transfer opens (" . Reason . ")")
	MetricsDir := _KLT_Computer(Root, "corpus")
	Result := KL_Transfer_Import(MetricsDir, Opened, &Reason)
	AssertTrue(Result is Map, "the corpus transfer is imported (" . Reason . ")")
	AssertEqual(1, Result["added"])
	AssertEqual(Vector["data_sql"], _KLT_Text(MetricsDir . "\by_device\" . Vector["device"] . "\data.sql"))
}
Test("Statistics transfer: a file made as macOS and Linux do is imported (vault-transfer)", _KLT_Corpus)

_KLT_RoundTrip() {
	_KLT_With(_KLT_RoundTripBody)
}
_KLT_RoundTripBody(Root) {
	MetricsDir := Root . "\old\config\metrics", Path := Root . "\transfer file"
	AssertEqual("", KL_Transfer_Export(MetricsDir, Path, &Reason))
	AssertEqual("locked", Reason)
	Code := KL_Vault_Create(&Reason)
	AssertEqual("", KL_Transfer_Export(MetricsDir, Path, &Reason))
	AssertEqual("nothing-to-transfer", Reason)
	_KLT_AddDevice(MetricsDir, _KLT_DEVICE, _KLT_LEDGER, "old-host")
	_KLT_AddDevice(MetricsDir, "linux-tour", _KLT_LEDGER, "other-host")
	AssertEqual(2, KL_Transfer_Export(MetricsDir, Path, &Reason), Reason)
	FolderId := KL_VAULT_FolderId
	loop files AppFoldersRoot() . "transfer-*", "D"
		AssertTrue(false, "no work folder is left")

	New := _KLT_Computer(Root, "new")
	Last := SubStr(Code, -1)
	AssertEqual("", KL_Transfer_Open(Path, SubStr(Code, 1, -1) . (Last == "0" ? "1" : "0"), &Reason))
	AssertEqual("check-mismatch", Reason)
	Result := KL_Transfer_Import(New, KL_Transfer_Open(Path, Code, &Reason), &Reason)
	AssertTrue(Result is Map, Reason)
	AssertEqual(2, Result["added"])
	AssertEqual(_KLT_LEDGER, _KLT_Text(New . "\by_device\" . _KLT_DEVICE . "\data.sql"))
	Device := JsonParse(_KLT_Text(New . "\by_device\" . _KLT_DEVICE . "\device.json"))
	AssertEqual("transferred:old-host", Device["host_signature"], "the folder claims no host any more")
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual(FolderId, KL_VAULT_FolderId)
	Result := KL_Transfer_Import(New, KL_Transfer_Open(Path, Code, &Reason), &Reason)
	AssertEqual(0, Result["added"])
	AssertEqual(2, Result["kept"], "what is there is never replaced")
}
Test("Statistics transfer: every ledger comes back on another computer with the code alone (vault-transfer)",
	_KLT_RoundTrip)

_KLT_Damaged() {
	_KLT_With(_KLT_DamagedBody)
}
_KLT_DamagedBody(Root) {
	Path := Root . "\file"
	Code := KL_Vault_Create(&Reason)
	_KLT_AddDevice(Root . "\old\config\metrics", _KLT_DEVICE, _KLT_LEDGER, "host")
	KL_Transfer_Export(Root . "\old\config\metrics", Path, &Reason)
	Bytes := FileRead(Path, "RAW")
	NumPut("UChar", NumGet(Bytes, Bytes.Size - 1, "UChar") ^ 1, Bytes, Bytes.Size - 1)
	FSWriteBytesStrict(Path, Bytes)
	New := _KLT_Computer(Root, "new")
	Opened := KL_Transfer_Open(Path, Code, &Reason)
	AssertEqual("", KL_Transfer_Import(New, Opened, &Reason))
	AssertEqual("damaged", Reason)
	AssertEqual("absent", KL_VAULT_State, "nothing changed on the new computer")
	AssertEqual(0, KL_TransferFiles_Names(New . "\by_device", "D").Length)
	_KLV_Put(Path, "SQLite format 3")
	AssertEqual("", KL_Transfer_Open(Path, Code, &Reason))
	AssertEqual("not-a-transfer", Reason)
}
Test("Statistics transfer: a changed file is refused before anything is written (vault-transfer)", _KLT_Damaged)

; The cipher works slice by slice; its slices must join as one message.
_KLT_Slices() {
	_KLT_With(_KLT_SlicesBody)
}
_KLT_SlicesBody(Root) {
	for Size in [0, 15, 16, KL_TRANSFER_SLICE_BYTES, KL_TRANSFER_SLICE_BYTES + 5, KL_TRANSFER_SLICE_BYTES * 2] {
		if Size
			FSWriteBytesStrict(Root . "\plain", CryptoRandomBytes(Size))
		else
			FileAppend("", Root . "\plain", "UTF-8-RAW")
		Password := KL_Vault_Hex(CryptoRandomBytes(32))
		_KL_Transfer_Encrypt(Root . "\plain", Root . "\sealed", Password)
		AssertEqual(16 + (Size // 16 + 1) * 16, FileGetSize(Root . "\sealed"), "one padding block for " . Size)
		_KL_Transfer_Decrypt(Root . "\sealed", 0, Root . "\back", Password)
		AssertEqual(Size, FileGetSize(Root . "\back"))
		AssertEqual(KL_Vault_Hex(CryptoSha256File(Root . "\plain", 0, KL_TRANSFER_SLICE_BYTES)),
			KL_Vault_Hex(CryptoSha256File(Root . "\back", 0, 4096)), "the bytes of " . Size . " come back")
	}
	AssertEqual("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		(_KLV_Put(Root . "\abc", "xabc"), KL_Vault_Hex(CryptoSha256File(Root . "\abc", 1, 2))))
}
Test("Statistics transfer: slices join into one encrypted file of any size (vault-transfer)", _KLT_Slices)





; ===========================
; ===========================
; ======= 3/ Backup =========
; ===========================
; ===========================

_KLT_Backup() {
	_KLT_With(_KLT_BackupBody)
}
_KLT_BackupBody(Root) {
	global _ConfigDir
	MetricsDir := Root . "\old\config\metrics", Cloud := Root . "\cloud é"
	Run := () => KL_Backup_Now(MetricsDir, _ConfigDir)
	AssertEqual("no-backup-folder", Run()["reason"])
	AssertEqual('{"ok":false,"folder":"","copied":[],"reason":"no-backup-folder"}', KL_Backup_ResultJson(Run()))
	AssertTrue(KL_Backup_SetFolder(Cloud . "\"))
	AssertEqual("vault-locked", Run()["reason"])
	KL_Vault_Create(&Reason)
	_KLT_AddDevice(MetricsDir, _KLT_DEVICE, _KLT_LEDGER, "host")
	FileAppend("[a]`n", _ConfigDir . "hotstrings\perso é.toml", "UTF-8-RAW")
	AssertEqual("copy-failed:ledger-not-sealed", Run()["reason"], "clear rows never leave")
	_KLT_MarkSealed()
	AssertEqual("copy-failed:folder", Run()["reason"], "a folder that is not there is not made")
	DirCreate(Cloud)
	Result := Run()
	AssertTrue(Result["ok"], Result["reason"])
	AssertEqual("metrics/vault.key|metrics/by_device/" . _KLT_DEVICE . "/data.sql|hotstrings/perso é.toml",
		Result["copied"][1] . "|" . Result["copied"][2] . "|" . Result["copied"][3])
	AssertEqual(_KLT_LEDGER, _KLT_Text(Cloud . "\metrics\by_device\" . _KLT_DEVICE . "\data.sql"))
	; One copy a day, remembered across a restart
	KLBackup.state := ""
	FileDelete(Cloud . "\metrics\vault.key")
	KL_Backup_Daily(MetricsDir, _ConfigDir)
	AssertFalse(FileExist(Cloud . "\metrics\vault.key"), "today's copy is made")
	AssertTrue(KL_Backup_SetFolder(Cloud))
	KL_Backup_Daily(MetricsDir, _ConfigDir)
	AssertTrue(FileExist(Cloud . "\metrics\vault.key"), "a newly chosen folder is due")
	; The live files are never replaced by their own copy
	KL_Backup_SetFolder(_ConfigDir)
	AssertEqual("copy-failed:same-folder", Run()["reason"])
}
Test("Statistics backup: copies the key, the ledgers and the hotstrings, once a day (metrics-backup)", _KLT_Backup)





; ===============================
; ===============================
; ======= 4/ Menu rows =========
; ===============================
; ===============================

; Scripts the dialogs: what they showed and what they answer.
_KLT_Script(Answers) {
	Seen := {shown: [], codes: [], clipboard: "", opened: 0, reminders: 0, now: 0, name: ""}
	Show(Title, Body) => Seen.shown.Push(Body)
	ShowCode(Title, Body, CopyLabel, OnCopy, OnClosed) {
		RegExMatch(Body, "[0-9A-Z]{4}(?:-[0-9A-Z]{4}){8}", &Found)
		Seen.codes.Push(Found[0])
		if Answers.Get("copy", false)
			OnCopy.Call()
		OnClosed.Call()
	}
	Copy(Text) => (Seen.clipboard := Text, true)
	Save(Title, Name) => (Seen.name := Name, Answers.Get("path", ""))
	KLVaultKeeper.ports := Map("opened", () => Seen.opened += 1, "remind", () => Seen.reminders += 1, "now", () => Seen.now)
	KLVaultMenu.ports := Map(
		"confirm", (Title, Body) => (Seen.shown.Push(Body), Answers.Get("confirm", false)),
		"show_code", ShowCode, "copy", Copy, "ask", (*) => Answers.Get("code", ""),
		"inform", Show, "refuse", Show, "choose_save", Save,
		"choose_open", (*) => Answers.Get("path", ""), "choose_folder", (*) => Answers.Get("folder", ""),
		"changed", () => 0, "opened", () => Seen.opened += 1)
	return Seen
}

_KLT_Rows() {
	_KLT_With(_KLT_RowsBody)
}
_KLT_RowsBody(Root) {
	Answers := Map(), Seen := _KLT_Script(Answers)
	KL_Vault_Load()
	AssertTrue(KL_VaultMenu_Absent())
	AssertTrue(KL_VaultMenu_ShowNewCode())
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual(1, Seen.opened, "the stored rows are sealed")
	AssertEqual("", Seen.clipboard, "nothing reaches the clipboard unasked")
	AssertEqual("code", KL_VaultMenu_Notice(), "the code was not noted")
	AssertEqual(t("menu.metrics.vault_notice_code"), KL_VaultMenu_NoticeRows()[1]["label"])
	Answers["copy"] := true, Answers["confirm"] := true
	AssertTrue(KL_VaultMenu_AnswerNotice())
	AssertEqual(2, Seen.codes.Length, "nobody held the first code: no question before the second")
	AssertTrue(Seen.codes[1] != Seen.codes[2])
	AssertEqual(Seen.codes[2], Seen.clipboard)
	AssertEqual(0, KL_VaultMenu_NoticeRows().Length, "it is noted")
	Answers["confirm"] := false
	AssertFalse(KL_VaultMenu_ShowNewCode())
	AssertEqual(2, Seen.codes.Length, "a refused question replaces nothing")

	_KLT_AddDevice(Root . "\old\config\metrics", _KLT_DEVICE, _KLT_LEDGER, "host")
	Answers["path"] := Root . "\file"
	AssertFalse(KL_VaultMenu_Transfer())
	AssertEqual(_KL_VaultMenu_Text("vault_sealing"), Seen.shown[Seen.shown.Length])
	_KLT_MarkSealed()
	AssertTrue(KL_VaultMenu_Transfer())
	AssertTrue(RegExMatch(Seen.name, "\Astatistics-\d{4}-\d\d-\d\d\.metrics-transfer\z") > 0, Seen.name)
	Answers["folder"] := Root . "\cloud"
	DirCreate(Root . "\cloud")
	AssertTrue(KL_VaultMenu_Backup())

	_KLT_Computer(Root, "new")
	KL_Vault_Load()
	Answers["code"] := Seen.codes[1]
	AssertFalse(KL_VaultMenu_Import())
	AssertEqual(_KL_VaultMenu_Text("vault_code_wrong"), Seen.shown[Seen.shown.Length])
	Answers["code"] := Seen.codes[2]
	AssertTrue(KL_VaultMenu_Import())
	AssertEqual(_KL_VaultMenu_Text("import_done", 1, 0), Seen.shown[Seen.shown.Length])

	; The same folder synced to a third computer opens with the code alone
	_KLT_Computer(Root, "third")
	FileCopy(Root . "\old\config\metrics\vault.key", Root . "\third\config\metrics\vault.key")
	KL_Vault_Load()
	AssertFalse(KL_VaultMenu_Transfer())
	AssertEqual(_KL_VaultMenu_Text("vault_needs_code"), Seen.shown[Seen.shown.Length])
	AssertEqual("recovery", KL_VaultMenu_Notice())
	AssertTrue(KL_VaultMenu_AnswerNotice())
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual("", KL_VaultMenu_Notice(), "whoever typed the code has it")
}
Test("Metrics vault rows: create, renew, transfer, copy and import through the menu (vault-commands)", _KLT_Rows)

; The vault nobody has to ask for (vault_keeper.ahk).
_KLT_Keeper() {
	_KLT_With(_KLT_KeeperBody)
}
_KLT_KeeperBody(Root) {
	SavedInitialized := Keystats.initialized
	Seen := _KLT_Script(Map())
	KL_Vault_Load()
	try {
		Keystats.initialized := false
		KL_VaultKeeper_Tick()
		AssertEqual("absent", KL_VAULT_State, "nothing is made while statistics are off")
		Keystats.initialized := true
		KL_VaultKeeper_Tick()
		AssertEqual("unlocked", KL_VAULT_State, "statistics on, the vault is there without a question")
		AssertEqual("1 1 0 0", Seen.opened . " " . Seen.reminders . " " . Seen.codes.Length . " " . Seen.shown.Length)
		KL_VaultKeeper_Tick()
		AssertEqual(1, Seen.reminders, "once a start")
		KLVaultKeeper.reminded := false, KLVaultKeeper.noted := 0
		KL_VaultKeeper_Tick()
		AssertEqual(2, Seen.reminders, "and again at the next one")
		AssertTrue(KL_VaultKeeper_Note())
		KLVaultKeeper.reminded := false, KLVaultKeeper.noted := 0
		KL_VaultKeeper_Tick()
		AssertEqual(2, Seen.reminders, "until the code is noted")

		; This account's key is damaged: recorded in clear, tried again a minute apart
		Good := FileRead(KL_VAULT_DeviceKeyPath, "UTF-8")
		FileDelete(KL_VAULT_DeviceKeyPath), FileAppend("damaged", KL_VAULT_DeviceKeyPath, "UTF-8-RAW")
		KL_Vault_Load()
		AssertEqual("locked store-corrupt", KL_VAULT_State . " " . KL_VAULT_LockedReason)
		AssertEqual("clear", KL_VaultMenu_Notice())
		Seen.now := 1000
		KL_VaultKeeper_Tick()
		FileDelete(KL_VAULT_DeviceKeyPath), FileAppend(Good, KL_VAULT_DeviceKeyPath, "UTF-8-RAW")
		KL_VaultKeeper_Tick()
		AssertEqual("locked", KL_VAULT_State, "not before the interval")
		Seen.now += TimingsGet("keystats", "vault_retry_interval_ms")
		KL_VaultKeeper_Tick()
		AssertEqual("unlocked", KL_VAULT_State)
		AssertEqual(2, Seen.opened, "what was recorded meanwhile is sealed")

		; A folder another computer sealed waits for a person
		FileCopy(KL_VAULT_FilePath, Root . "\sealed.key")
		_KLT_Computer(Root, "second")
		FileCopy(Root . "\sealed.key", KL_VAULT_FilePath)
		KL_Vault_Load()
		KL_VaultKeeper_Tick()
		AssertEqual("needs-recovery", KL_VAULT_LockedReason)
		AssertEqual(FileRead(Root . "\sealed.key", "UTF-8"), FileRead(KL_VAULT_FilePath, "UTF-8"),
			"the other computer's vault is never replaced")
	} finally Keystats.initialized := SavedInitialized
}
Test("Metrics vault keeper: gives a vault without a question, and tries again (vault-always)", _KLT_Keeper)
