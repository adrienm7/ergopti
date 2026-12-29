; tests/unit/metrics/engine/privacy/test_backup_rules.ahk

; ==============================================================================
; MODULE: Statistics Backup Rules Tests (Windows)
; DESCRIPTION:
; When the daily copy runs, what it refuses, and what a failure leaves: the
; former copy stays whole, the folder keeps no unfinished file, and the next
; copy is not blocked.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ====================================
; ====================================
; ======= 1/ Remembered folder =======
; ====================================
; ====================================

; Reads the remembered folder again, as after a restart: "folder|copied_at".
_KLBR_Remembered() {
	KLBackup.state := ""
	State := _KL_Backup_State()
	return State["folder"] . "|" . State["copied_at"]
}

_KLBR_State(Home) {
	Path := Home.Local . KL_BACKUP_STATE_FILE
	AssertEqual("|0", _KLBR_Remembered())
	for Row in [['{"folder":"C:\\copies","copied_at":12}', "C:\copies|12"], ['{"folder":"C:\\copies","copied_at":12.9}', "C:\copies|12"],
		['{"folder":"C:\\copies","copied_at":"12"}', "C:\copies|0"],
		['{"folder":7,"copied_at":12}', "|0"], ['{"copied_at":12}', "|12"], ["[1]", "|0"]] {
		VaultHome_Put(Path, Row[1])
		AssertEqual(Row[2], _KLBR_Remembered(), Row[1])
		AssertEqual(0, JournalHome_Logged(Home, "is unreadable"), Row[1])
	}
	VaultHome_Put(Path, "{cut")
	AssertEqual("|0", _KLBR_Remembered())
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The remembered copy folder is unreadable: "))
	VaultHome_Put(Path, '{"folder":"C:\\copies","copied_at":12}')
	AssertEqual("", _KL_Backup_State()["folder"], "it is read once a start")
}
Test("Backup folder: only a whole remembered folder is used (backup-state)", VaultHome_Run.Bind(_KLBR_State))

_KLBR_SetFolder(Home) {
	for Refused in ["", 12, Map()]
		AssertTrue(VaultHome_Thrown(KL_Backup_SetFolder.Bind(Refused)) is ValueError, "item " . A_Index)
	AssertTrue(_KL_Backup_Remember("C:\copies é", 5))
	AssertEqual("C:\copies é|5", _KLBR_Remembered())
	AssertTrue(KL_Backup_SetFolder("C:\others"))
	AssertEqual("C:\others|0", _KL_Backup_State()["folder"] . "|" . _KL_Backup_State()["copied_at"], "the next copy is due at once")
	AssertEqual("C:\others|0", _KLBR_Remembered(), "after a restart too")
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	KLBackup.state := Map("folder", "C:\others", "copied_at", 0)
	AssertFalse(KL_Backup_SetFolder("C:\lost"), "a choice that is not on disk is refused")
	AssertEqual("C:\others", _KL_Backup_State()["folder"])
}
Test("Backup folder: a choice counts once it is on disk (backup-state)", VaultHome_Run.Bind(_KLBR_SetFolder))

_KLBR_Clock() {
	Ticks := 0
	DllCall("GetSystemTimeAsFileTime", "Int64*", &Ticks)
	AssertTrue(Abs(_KL_Backup_Now() - (Ticks // 10000000 - 11644473600)) <= 1, "seconds since 1970, as macOS and Linux count them")
}
Test("Backup clock: the three systems share one (backup-due)", _KLBR_Clock)

_KLBR_ResultJson() {
	Json := KL_Backup_ResultJson(Map("ok", true, "folder", 'C:\a "b"', "copied", ["metrics/vault.key"], "reason", ""))
	AssertEqual('{"ok":true,"folder":"C:\\a \"b\"","copied":["metrics/vault.key"],"reason":""}', Json)
}
Test("Backup result: the page reads a JSON boolean (backup-result)", _KLBR_ResultJson)





; ======================
; ======================
; ======= 2/ Due =======
; ======================
; ======================

_KLBR_IsDue() {
	Day := KL_BACKUP_INTERVAL_SECONDS
	for Row in [[0, 5, true], [100, 100, false], [100, 99, true], [100, 100 + Day - 1, false], [100, 100 + Day, true]]
		AssertEqual(Row[3], KL_Backup_IsDue(Row[1], Row[2]) ? true : false, "copied at " . Row[1] . ", now " . Row[2])
}
Test("Backup due: once a day, and when the clock went back (backup-due)", _KLBR_IsDue)

; Whether the daily call tried a copy, from what it remembers of its attempt.
_KLBR_Tried(Home, Folder, CopiedAt, TriedAt, Running := false) {
	KLBackup.state := Map("folder", Folder, "copied_at", CopiedAt), KLBackup.tried_at := TriedAt
	KLBackup.running := Running, Before := Home.Lines.Length
	KL_Backup_Daily(Home.Metrics, Home.Config)
	KLBackup.running := false
	AssertEqual(KLBackup.tried_at != TriedAt, Home.Lines.Length > Before, "an attempt is remembered, and only an attempt")
	return Home.Lines.Length > Before
}

_KLBR_Daily(Home) {
	global _LOGGER_DEDUP_KEY
	; The vault is locked: each attempt logs one refusal and copies nothing
	Tried(Args*) => (_LOGGER_DEDUP_KEY := "", _KLBR_Tried(Home, Args*))
	Now := _KL_Backup_Now()
	AssertTrue(Tried("C:\copies", 0, 0))
	AssertTrue(Abs(KLBackup.tried_at - Now) <= 1)
	AssertFalse(Tried("", 0, 0), "no folder was chosen")
	AssertFalse(Tried("C:\copies", 0, 0, true), "a copy is running")
	AssertFalse(Tried("C:\copies", Now - 60, 0), "today's copy is made")
	AssertFalse(Tried("C:\copies", 0, Now - KL_BACKUP_RETRY_SECONDS + 60), "it failed less than an hour ago")
	AssertTrue(Tried("C:\copies", 0, Now - KL_BACKUP_RETRY_SECONDS))
	AssertTrue(Tried("C:\copies", 0, Now + 600), "the clock went back since the attempt")
}
Test("Backup due: a failed copy is tried again an hour later (backup-due)", VaultHome_Run.Bind(_KLBR_Daily))





; =========================
; =========================
; ======= 3/ Copies =======
; =========================
; =========================

; A sealed ledger, a hotstring file and an empty folder for the copies.
_KLBR_Prepare(Home) {
	KL_Vault_Create()
	DirCreate(Home.Metrics . "\by_device\device-a"), DirCreate(Keystats.by_device_dir), DirCreate(Home.Root . "\cloud")
	VaultHome_Put(Home.Metrics . "\by_device\device-a\data.sql", "ledger 1")
	VaultHome_Put(Home.Metrics . "\by_device\device-a\device.json", "{}")
	VaultHome_Put(Home.Config . "\hotstrings\mine.toml", "[a]")
	VaultHome_Put(Home.Config . "\hotstrings\notes.txt", "not a hotstring file")
	AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
	AssertTrue(KL_Backup_SetFolder(Home.Root . "\cloud"))
}

_KLBR_Sealed(Home) {
	AssertFalse(KL_Backup_IsSealed())
	_KLBR_Prepare(Home)
	AssertTrue(KL_Backup_IsSealed())
	KLMigration.active := true
	try AssertFalse(KL_Backup_IsSealed(), "a pass is rewriting the ledger")
	finally KLMigration.active := false
	Id := KL_VAULT_FolderId
	_KL_Vault_Lock("needs-recovery")
	AssertFalse(KL_Backup_IsSealed(), "a locked vault seals nothing")
	OpenVault_Attach()
	AssertTrue(KL_VAULT_FolderId != Id)
	AssertFalse(KL_Backup_IsSealed(), "the rows are sealed under another vault")
}
Test("Backup copy: a row in clear never leaves (backup-copy)", VaultHome_Run.Bind(_KLBR_Sealed))

_KLBR_Copy(Home) {
	_KLBR_Prepare(Home)
	Cloud := Home.Root . "\cloud", Before := _KL_Backup_Now()
	Result := KL_Backup_Now(Home.Metrics, Home.Config . "\")
	AssertEqual("1||" . Cloud . "|3", Result["ok"] . "|" . Result["reason"] . "|" . Result["folder"] . "|" . Result["copied"].Length)
	AssertEqual("metrics/vault.key", Result["copied"][1], "the key goes first")
	AssertEqual(VaultHome_Text(KL_VAULT_FilePath), VaultHome_Text(Cloud . "\metrics\vault.key"))
	AssertEqual("ledger 1", VaultHome_Text(Cloud . "\metrics\by_device\device-a\data.sql"))
	AssertEqual("[a]", VaultHome_Text(Cloud . "\hotstrings\mine.toml"))
	AssertFalse(FileExist(Cloud . "\hotstrings\notes.txt"))
	AssertFalse(KLBackup.running, "the next copy is not blocked")
	Copied := StrSplit(_KLBR_Remembered(), "|")
	AssertTrue(Copied[1] == Cloud && Copied[2] >= Before && Copied[2] <= Before + 2, "the day's copy is remembered")
	AssertEqual(0, JournalHome_Logged(Home, "Statistics copy"))
	loop files Cloud . "\*.part", "R"
		AssertTrue(false, "an unfinished file is left: " . A_LoopFileName)
}
Test("Backup copy: the key, the ledgers and the hotstrings, then the date (backup-copy)", VaultHome_Run.Bind(_KLBR_Copy))

; What a copy that must fail answers and logs, the folder being ready again after it.
_KLBR_AssertFails(Home, Expected, Copied) {
	Result := KL_Backup_Now(Home.Metrics, Home.Config)
	AssertEqual("0|" . Expected . "|" . Copied, Result["ok"] . "|" . Result["reason"] . "|" . Result["copied"].Length)
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] Statistics copy refused: " . Expected . "."))
	AssertFalse(KLBackup.running, "the next copy is not blocked")
	AssertEqual(0, _KL_Backup_State()["copied_at"], "a copy that failed is still due")
}

_KLBR_CopyFails(Home) {
	_KLBR_Prepare(Home)
	Cloud := Home.Root . "\cloud", Ledger := Home.Metrics . "\by_device\device-a\data.sql"
	KL_Backup_Now(Home.Metrics, Home.Config)
	KL_Backup_SetFolder(Cloud)
	VaultHome_Put(Ledger, "ledger 2")
	Held := FileOpen(Ledger, "r-r")
	try _KLBR_AssertFails(Home, "copy-failed:metrics/by_device/device-a/data.sql", 1)
	finally Held.Close()
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] Statistics copy failed on metrics/by_device/device-a/data.sql: "))
	AssertEqual("ledger 1", VaultHome_Text(Cloud . "\metrics\by_device\device-a\data.sql"), "the former copy stays whole")
	AssertFalse(FileExist(Cloud . "\metrics\by_device\device-a\data.sql.part"))
	; The destination is held by the program that synchronizes the folder
	Held := FileOpen(Cloud . "\hotstrings\mine.toml", "r-d")
	try _KLBR_AssertFails(Home, "copy-failed:hotstrings/mine.toml", 2)
	finally Held.Close()
	AssertFalse(FileExist(Cloud . "\hotstrings\mine.toml.part"), "no unfinished file is left")
	VaultHome_Block(KL_VAULT_FilePath)
	_KLBR_AssertFails(Home, "copy-failed:metrics/vault.key", 0)
}
Test("Backup copy: a failure keeps the former copy and names the file (backup-copy)", VaultHome_Run.Bind(_KLBR_CopyFails))

_KLBR_UnreadableFolder(Home) {
	_KLBR_Prepare(Home)
	Hotstrings := Home.Config . "\hotstrings", Devices := Home.Metrics . "\by_device"
	DirDelete(Hotstrings, true)
	AssertTrue(KL_Backup_Now(Home.Metrics, Home.Config)["ok"], "a folder that does not exist holds nothing")
	AssertTrue(KL_Backup_SetFolder(Home.Root . "\cloud"))
	; What stands at the folder's place is there and cannot be listed
	VaultHome_Put(Hotstrings, "")
	_KLBR_AssertFails(Home, "copy-failed:unreadable-folder", 0)
	DirDelete(Devices, true)
	AssertEqual("", KL_Transfer_Export(Home.Metrics, Home.Root . "\moved", &Reason := ""))
	AssertEqual("nothing-to-transfer", Reason)
	VaultHome_Put(Devices, "")
	AssertEqual("", KL_Transfer_Export(Home.Metrics, Home.Root . "\moved", &Reason := ""))
	AssertEqual("unreadable-folder", Reason, "statistics are there")
}
Test("Backup copy: a folder that cannot be listed is no empty one (backup-copy)", VaultHome_Run.Bind(_KLBR_UnreadableFolder))

_KLBR_CopyRefused(Home) {
	_KLBR_Prepare(Home)
	KLBackup.running := true
	Result := KL_Backup_Now(Home.Metrics, Home.Config)
	AssertEqual("copy-failed:already-running", Result["reason"])
	AssertTrue(KLBackup.running, "the copy that runs is not declared over")
	KLBackup.running := false
	AssertFalse(DirExist(Home.Root . "\cloud\metrics"))
	Remembered := KLBackup.state
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	KLBackup.state := Remembered
	_KLBR_AssertFails(Home, "copy-failed:state", 3)
	KLBackup.state := Map("folder", Home.Config, "copied_at", 0)
	Ledger := VaultHome_Text(KL_VAULT_FilePath)
	_KLBR_AssertFails(Home, "copy-failed:same-folder", 0)
	AssertEqual(Ledger, VaultHome_Text(KL_VAULT_FilePath))
	AssertFalse(FileExist(KL_VAULT_FilePath . ".part"))
}
Test("Backup copy: never twice at once, nor over the live files (backup-copy)", VaultHome_Run.Bind(_KLBR_CopyRefused))
