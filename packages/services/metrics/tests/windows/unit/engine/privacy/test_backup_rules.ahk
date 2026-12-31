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
	Named := '{"name":"a.backup","folder":"C:\\copies"'
	for Row in [[Named . ',"copied_at":12}', "C:\copies|12"], [Named . ',"copied_at":12.9}', "C:\copies|12"],
		[Named . ',"copied_at":"12"}', "C:\copies|0"], [Named . "}", "C:\copies|0"],
		['{"name":"a.backup","folder":7,"copied_at":12}', "|12"], ['{"name":5,"folder":"C:\\copies"}', "|0"],
		['{"folder":"C:\\copies","copied_at":12}', "|12"], ['{"copied_at":12}', "|12"], ["[1]", "|0"]] {
		VaultHome_Put(Path, Row[1])
		AssertEqual(Row[2], _KLBR_Remembered(), Row[1])
		AssertEqual(0, JournalHome_Logged(Home, "is unreadable"), Row[1])
	}
	VaultHome_Put(Path, "{cut")
	AssertEqual("|0", _KLBR_Remembered())
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The remembered copy folder is unreadable: "))
	VaultHome_Put(Path, Named . "}")
	AssertEqual("", _KL_Backup_State()["folder"], "it is read once a start")
}
Test("Backup folder: only a whole remembered folder is used (backup-state)", VaultHome_Run.Bind(_KLBR_State))

_KLBR_SetFolder(Home) {
	for Refused in ["", 12, Map()]
		AssertTrue(VaultHome_Thrown(KL_Backup_SetFolder.Bind(Refused)) is ValueError, "item " . A_Index)
	AssertTrue(KL_Backup_SetFolder("C:\copies é"))
	AssertEqual("C:\copies é|0", _KLBR_Remembered())
	Name := _KL_Backup_State()["name"]
	AssertTrue(RegExMatch(Name, "\A[a-z]+-windows-[0-9a-f]{8}\.backup\z") > 0, Name)
	AssertTrue(_KL_Backup_Record(Map("copied_at", 5)))
	AssertTrue(KL_Backup_SetFolder("C:\others"))
	AssertEqual(Name, _KL_Backup_State()["name"], "this computer keeps its file's name")
	AssertEqual("C:\others|0", _KL_Backup_State()["folder"] . "|" . _KL_Backup_State()["copied_at"], "the next copy is due at once")
	AssertEqual("C:\others|0", _KLBR_Remembered(), "after a restart too")
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	KLBackup.state := Map("folder", "C:\others", "copied_at", 0)
	AssertFalse(KL_Backup_SetFolder("C:\lost"), "a choice that is not on disk is refused")
	AssertFalse(KL_Backup_Stop(), "nor is its end")
	AssertEqual("C:\others", KL_Backup_Folder())
}
Test("Backup folder: a choice counts once it is on disk (backup-state)", VaultHome_Run.Bind(_KLBR_SetFolder))

_KLBR_Stop(Home) {
	AssertFalse(KL_Backup_WasOffered())
	AssertTrue(KL_Backup_SetOffered())
	AssertTrue(KL_Backup_SetFolder("C:\copies"))
	Name := _KL_Backup_State()["name"]
	AssertTrue(KL_Backup_Purged("own"))
	AssertTrue(KL_Backup_Stop())
	AssertEqual("|0", _KLBR_Remembered())
	AssertFalse(_KL_Backup_State().Has("purge_due"), "a copy nobody keeps is owed nothing")
	AssertTrue(KL_Backup_WasOffered(), "it is offered once, whatever became of it")
	AssertEqual(Name, _KL_Backup_State()["name"])
}
Test("Backup folder: a copy that is stopped is not offered again (backup-state)", VaultHome_Run.Bind(_KLBR_Stop))

_KLBR_Clock() {
	Ticks := 0
	DllCall("GetSystemTimeAsFileTime", "Int64*", &Ticks)
	AssertTrue(Abs(_KL_Backup_Now() - (Ticks // 10000000 - 11644473600)) <= 1, "seconds since 1970, as macOS and Linux count them")
}
Test("Backup clock: the three systems share one (backup-due)", _KLBR_Clock)

_KLBR_ResultJson() {
	Json := KL_Backup_ResultJson(Map("ok", true, "folder", 'C:\a "b"', "reason", ""))
	AssertEqual('{"ok":true,"folder":"C:\\a \"b\"","reason":""}', Json)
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
	KL_Backup_Daily(Home.Metrics)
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

; A sealed ledger and an empty folder for the copy.
_KLBR_Prepare(Home) {
	KL_Vault_Create()
	DirCreate(Home.Metrics . "\by_device\device-a"), DirCreate(Keystats.by_device_dir), DirCreate(Home.Root . "\cloud")
	VaultHome_Put(Home.Metrics . "\by_device\device-a\data.sql", "ledger 1")
	VaultHome_Put(Home.Metrics . "\by_device\device-a\device.json", "{}")
	AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
	AssertTrue(KL_Backup_SetFolder(Home.Root . "\cloud"))
	KLBackup.save := VaultHome_SaveCopy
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
	AssertEqual("copy-failed:ledger-not-sealed", KL_Backup_Now(Home.Metrics)["reason"])
}
Test("Backup copy: a row in clear never leaves (backup-copy)", VaultHome_Run.Bind(_KLBR_Sealed))

_KLBR_Copy(Home) {
	_KLBR_Prepare(Home)
	Cloud := Home.Root . "\cloud", Before := _KL_Backup_Now(), Running := false
	KLBackup.save := (Args*) => (Running := KLBackup.running, VaultHome_SaveCopy(Args*))
	Result := KL_Backup_Now(Home.Metrics)
	AssertEqual("1||" . Cloud . "|3", Result["ok"] . "|" . Result["reason"] . "|" . Result["folder"] . "|" . Result.Count)
	AssertEqual("ledger 1", VaultHome_Copied("device-a"))
	AssertTrue(Running, "no second copy starts meanwhile")
	AssertFalse(KLBackup.running, "the next copy is not blocked")
	Copied := StrSplit(_KLBR_Remembered(), "|")
	AssertTrue(Copied[1] == Cloud && Copied[2] >= Before && Copied[2] <= Before + 2, "the day's copy is remembered")
	AssertEqual(0, JournalHome_Logged(Home, "Daily copy"))
	Count := 0
	loop files Cloud . "\*", "FR"
		Count += 1
	AssertEqual(1, Count, "one file, and none unfinished")
}
Test("Backup copy: one file of this computer, then the date (backup-copy)", VaultHome_Run.Bind(_KLBR_Copy))

; What a copy that must fail answers and logs, the folder being ready again after it.
_KLBR_AssertFails(Home, Expected) {
	Result := KL_Backup_Now(Home.Metrics)
	AssertEqual("0|" . Expected, Result["ok"] . "|" . Result["reason"])
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] Daily copy refused: " . Expected . "."))
	AssertFalse(KLBackup.running, "the next copy is not blocked")
	AssertEqual(0, _KL_Backup_State()["copied_at"], "a copy that failed is still due")
}

_KLBR_CopyFails(Home) {
	_KLBR_Prepare(Home)
	KL_Backup_Now(Home.Metrics)
	KL_Backup_SetFolder(Home.Root . "\cloud")
	VaultHome_Put(Home.Metrics . "\by_device\device-a\data.sql", "ledger 2")
	; The destination is held by the program that synchronizes the folder
	Path := _KL_Backup_Path(_KL_Backup_State()), Held := FileOpen(Path, "r-d")
	try _KLBR_AssertFails(Home, "copy-failed:failed")
	finally Held.Close()
	AssertEqual("ledger 1", VaultHome_Copied("device-a"), "the former copy stays whole")
	AssertFalse(FileExist(Path . ".part"), "no unfinished file is left")
	KLBackup.save := (*) => "words-not-ready"
	_KLBR_AssertFails(Home, "copy-failed:words-not-ready")
}
Test("Backup copy: a failure keeps the former copy and says why (backup-copy)", VaultHome_Run.Bind(_KLBR_CopyFails))

_KLBR_CopyRefused(Home) {
	_KLBR_Prepare(Home)
	KLBackup.running := true
	AssertEqual("copy-failed:already-running", KL_Backup_Now(Home.Metrics)["reason"])
	AssertTrue(KLBackup.running, "the copy that runs is not declared over")
	KLBackup.running := false
	AssertEqual("none", VaultHome_Copied("device-a"))
	Remembered := KLBackup.state
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	KLBackup.state := Remembered
	_KLBR_AssertFails(Home, "copy-failed:state")
	KLBackup.state["folder"] := Home.Root . "\missing"
	_KLBR_AssertFails(Home, "copy-failed:folder")
	AssertFalse(DirExist(Home.Root . "\missing"), "a folder that is not there is not made")
}
Test("Backup copy: never twice at once, nor in a folder that is away (backup-copy)", VaultHome_Run.Bind(_KLBR_CopyRefused))

; What cannot be listed is there: no archive is written without it.
_KLBR_UnreadableFolder(Home) {
	_KLBR_Prepare(Home)
	Devices := Home.Metrics . "\by_device"
	DirDelete(Devices, true)
	AssertEqual(0, KL_Transfer_Size(Home.Metrics), "a folder that does not exist holds nothing")
	VaultHome_Put(Devices, "")
	AssertEqual("unreadable-folder", VaultHome_Thrown(() => KL_Transfer_Size(Home.Metrics)).Reason, "statistics are there")
}
Test("Backup copy: a folder that cannot be listed is no empty one (backup-copy)", VaultHome_Run.Bind(_KLBR_UnreadableFolder))
