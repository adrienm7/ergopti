; tests/unit/metrics/engine/privacy/test_transfer.ahk

; ==============================================================================
; MODULE: Archive Cipher, Daily Copy and Vault Rows Tests (Windows)
; DESCRIPTION:
; Encrypts files slice by slice, writes the copy each day through CNG, DPAPI and the
; system's tar, and plays the vault rows with scripted dialogs. The Lua drivers run the
; same cases in backup_refresh_contract.lua and vault_commands_contract.lua.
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
		KLVaultMenu.ports := "", KLBackup.state := "", KLBackup.tried_at := 0, KLBackup.save := _KL_Backup_Save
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
	KLVaultKeeper.next_attempt := 0, KLVaultKeeper.refused := "", KLVaultKeeper.noted := 0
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





; ==========================
; ==========================
; ======= 2/ Archive =======
; ==========================
; ==========================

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
Test("Backup archive: slices join into one encrypted file of any size (vault-transfer)", _KLT_Slices)





; ===========================
; ===========================
; ======= 3/ Backup =========
; ===========================
; ===========================

_KLT_Backup() {
	_KLT_With(_KLT_BackupBody)
}
_KLT_BackupBody(Root) {
	MetricsDir := Root . "\old\config\metrics", Cloud := Root . "\cloud é", Ports := _BkJ_Ports()
	Run := () => KL_Backup_Now(MetricsDir)
	AssertEqual("no-backup-folder", Run()["reason"])
	AssertTrue(KL_Backup_SetFolder(Cloud . "\"))
	AssertEqual("vault-locked", Run()["reason"])
	Code := KL_Vault_Create(&Reason)
	_KLT_AddDevice(MetricsDir, _KLT_DEVICE, _KLT_LEDGER, "host")
	_KLT_MarkSealed()
	DirCreate(Cloud)
	KLBackup.save := (Dir, Path) =>
		Backup_Save(Dir, Map("path", Path, "statistics", true, "password", ""), Ports, &Reason) is Map ? "" : Reason
	Result := Run()
	AssertTrue(Result["ok"], Result["reason"])
	Path := Cloud . "\" . _KL_Backup_State()["name"]
	AssertFalse(InStr(FileRead(Path, "CP28591"), "sealed"), "nothing leaves in clear")
	AssertEqual(1, Backup_Open(Path, Code, &Reason)["note"]["computers"], "the recovery code alone opens it")
	; One copy a day, remembered across a restart
	KLBackup.state := ""
	FileDelete(Path)
	KL_Backup_Daily(MetricsDir)
	AssertFalse(FileExist(Path), "today's copy is made")
	AssertTrue(KL_Backup_SetFolder(Cloud))
	KL_Backup_Daily(MetricsDir)
	AssertTrue(FileExist(Path), "a newly chosen folder is due")
}
Test("Daily copy: one encrypted file, once a day (metrics-backup)", _KLT_Backup)





; ===============================
; ===============================
; ======= 4/ Menu rows =========
; ===============================
; ===============================

; Scripts the dialogs: what they showed and what they answer.
_KLT_Script(Answers) {
	Seen := {shown: [], codes: [], clipboard: "", opened: 0, reminders: 0, now: 0, offers: 0}
	Show(Title, Body) => Seen.shown.Push(Body)
	ShowCode(Title, Body, CopyLabel, OnCopy, OnClosed) {
		RegExMatch(Body, "[0-9A-Z]{4}(?:-[0-9A-Z]{4}){8}", &Found)
		Seen.codes.Push(Found[0])
		if Answers.Get("copy", false)
			OnCopy.Call()
		OnClosed.Call()
	}
	Copy(Text) => (Seen.clipboard := Text, true)
	KLVaultKeeper.ports := Map("opened", () => Seen.opened += 1, "remind", () => Seen.reminders += 1, "now", () => Seen.now)
	KLVaultMenu.ports := Map(
		"confirm", (Title, Body) => (Seen.shown.Push(Body), Answers.Get("confirm", false)),
		"show_code", ShowCode, "copy", Copy, "ask", (*) => Answers.Get("code", ""),
		"inform", Show, "refuse", Show, "choose", (*) => Seen.offers += 1,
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
	AssertEqual(1, Seen.offers, "the copy each day is offered to whoever has the code")
	Answers["confirm"] := false
	AssertFalse(KL_VaultMenu_ShowNewCode())
	AssertEqual(2, Seen.codes.Length, "a refused question replaces nothing")

	; The same folder synced to a third computer opens with the code alone
	_KLT_Computer(Root, "third")
	FileCopy(Root . "\old\config\metrics\vault.key", Root . "\third\config\metrics\vault.key")
	KL_Vault_Load()
	AssertFalse(KL_VaultMenu_ShowNewCode())
	AssertEqual(_KL_VaultMenu_Text("vault_needs_code"), Seen.shown[Seen.shown.Length])
	AssertEqual("recovery", KL_VaultMenu_Notice())
	Answers["code"] := Seen.codes[1]
	AssertFalse(KL_VaultMenu_AnswerNotice())
	AssertEqual(_KL_VaultMenu_Text("vault_code_wrong"), Seen.shown[Seen.shown.Length])
	Answers["code"] := Seen.codes[2]
	AssertTrue(KL_VaultMenu_AnswerNotice())
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual("", KL_VaultMenu_Notice(), "whoever typed the code has it")
}
Test("Metrics vault rows: create, renew and open through the menu (vault-commands)", _KLT_Rows)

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
		KLVaultKeeper.noted := 0
		KL_VaultKeeper_Tick()
		AssertEqual(1, Seen.reminders, "once, after a restart too")
		AssertEqual("code", KL_VaultMenu_Notice(), "the menu goes on saying it")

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
