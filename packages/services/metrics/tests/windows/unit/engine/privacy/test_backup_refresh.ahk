; tests/unit/metrics/engine/privacy/test_backup_refresh.ahk

; ==============================================================================
; MODULE: Statistics Copy After a Purge Tests (Windows)
; DESCRIPTION:
; Once a purge has cleaned this computer's data.sql, the copy in the chosen folder
; is written again from it. A folder that is away, a locked vault or a stop keeps
; that due, and the user is told once that the copy still holds the old history.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

global _KLBF_BEFORE := "-- ledger`nbefore the purge`n", _KLBF_AFTER := "-- ledger`n"

; Runs Body on a computer with two devices whose copy was made once, the notices counted.
; @param Body {Func} Called with a Home; Home.Cloud is the copy, Home.Told the notices.
_KLBF_Run(Body) => VaultHome_Run(_KLBF_In.Bind(Body))

_KLBF_In(Body, Home) {
	global _NotifierDisplaySink
	Sink := _NotifierDisplaySink
	Home.Cloud := Home.Root . "\cloud", Home.Told := 0
	_NotifierDisplaySink := (Message, *) => (Home.Told += Message == t("dialog.metrics.backup_purge_pending"), 1)
	try {
		KL_Vault_Create()
		for Id in ["own", "sibling"] {
			DirCreate(_KLBF_Folder(Home, Id))
			VaultHome_Put(_KLBF_Folder(Home, Id) . "\device.json", "{}")
			VaultHome_Put(_KLBF_Folder(Home, Id) . "\data.sql", _KLBF_BEFORE)
		}
		VaultHome_Put(Home.Config . "\hotstrings\mine.toml", "[a]")
		AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
		DirCreate(Home.Cloud)
		AssertTrue(KL_Backup_SetFolder(Home.Cloud))
		AssertTrue(KL_Backup_Now(Home.Metrics, Home.Config)["ok"])
		Body.Call(Home)
	} finally _NotifierDisplaySink := Sink
}
_KLBF_Folder(Home, Id) => Home.Metrics . "\by_device\" . Id

; This computer's file as a purge leaves it, and the copy told of it.
_KLBF_Purge(Home) {
	VaultHome_Put(_KLBF_Folder(Home, "own") . "\data.sql", _KLBF_AFTER)
	Recorded := KL_Backup_Purged("own")
	KL_Backup_Refresh(Home.Metrics)
	return Recorded
}
_KLBF_Copied(Home, Id := "own") {
	Path := Home.Cloud . "\metrics\by_device\" . Id . "\data.sql"
	return FileExist(Path) ? VaultHome_Text(Path) : "none"
}
_KLBF_State(Home) => VaultHome_Text(Home.Local . KL_BACKUP_STATE_FILE)
; The next tick of the minute timer, once the wait of a failed refresh is over.
_KLBF_Later(Home) {
	KLBackup.refreshed_at -= KL_BACKUP_PURGE_RETRY_SECONDS
	KL_Backup_Daily(Home.Metrics, Home.Config)
}
_KLBF_Unplug(Home) => DirMove(Home.Cloud, Home.Cloud . ".away", "R")
_KLBF_Plug(Home) => DirMove(Home.Cloud . ".away", Home.Cloud, "R")
; The driver starts again: only what is on disk is known.
_KLBF_Restart() {
	KLBackup.state := "", KLBackup.refreshed_at := 0, KLBackup.purges := 0, KLBackup.told := false
}





; ============================
; ============================
; ======= 1/ Reachable =======
; ============================
; ============================

_KLBF_NoFolder(Home) {
	AssertTrue(KL_Backup_Purged("own"), "nothing is owed to a copy nobody asked for")
	KL_Backup_Refresh(Home.Metrics)
	AssertEqual("no file", FileExist(Home.Local . KL_BACKUP_STATE_FILE) ? "a file" : "no file")
	AssertTrue(VaultHome_Thrown(KL_Backup_Purged.Bind("..\own")) is ValueError)
}
Test("Copy after a purge: nothing without a chosen folder (backup-purge)", VaultHome_Run.Bind(_KLBF_NoFolder))

_KLBF_AtOnce(Home) {
	VaultHome_Put(Home.Cloud . "\mine.metrics-transfer", "exported by hand")
	VaultHome_Put(_KLBF_Folder(Home, "sibling") . "\data.sql", "newer")
	VaultHome_Put(Home.Config . "\hotstrings\mine.toml", "[b]")
	CopiedAt := _KL_Backup_State()["copied_at"] -= 100
	AssertTrue(_KLBF_Purge(Home))
	AssertEqual(_KLBF_AFTER, _KLBF_Copied(Home))
	AssertEqual(_KLBF_BEFORE, _KLBF_Copied(Home, "sibling"), "the other computer's file is its own to write again")
	AssertEqual("[a] exported by hand", VaultHome_Text(Home.Cloud . "\hotstrings\mine.toml") . " "
		. VaultHome_Text(Home.Cloud . "\mine.metrics-transfer"), "nothing else is written")
	AssertEqual(CopiedAt, _KL_Backup_State()["copied_at"], "the day's copy keeps its own time")
	AssertEqual("0 0", Home.Told . " " . InStr(_KLBF_State(Home), "purge"), "nothing stays due")
	VaultHome_Put(Home.Cloud . "\metrics\by_device\own\data.sql", "left alone")
	_KLBF_Later(Home)
	AssertEqual("left alone", _KLBF_Copied(Home))
}
Test("Copy after a purge: this computer's file at once, and no other (backup-purge)", _KLBF_Run.Bind(_KLBF_AtOnce))

_KLBF_Running(Home) {
	KLBackup.running := true
	AssertTrue(_KLBF_Purge(Home))
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(_KLBF_BEFORE . "0", _KLBF_Copied(Home) . Home.Told, "one copy at a time, and that is no failure")
	KLBackup.running := false
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(_KLBF_AFTER . "0", _KLBF_Copied(Home) . Home.Told, "it follows at once")
}
Test("Copy after a purge: it follows a copy that is running (backup-purge)", _KLBF_Run.Bind(_KLBF_Running))

; Runs Act while the refreshed file is being put in place.
_KLBF_During(Act, Home) {
	Saved := FSWriteGate.Fn, Done := false
	FSWriteGate.Fn := (Path) => InStr(Path, Home.Cloud) == 1 && !Done ? (Done := true, Act.Call()) : 0
	try _KLBF_Purge(Home)
	finally FSWriteGate.Fn := Saved
	AssertTrue(Done, "the copy was being written")
	AssertTrue(InStr(_KLBF_State(Home), '"purge_due":"own"'), "it is still due")
}

_KLBF_Meanwhile(Home) {
	_KLBF_During(KL_Backup_Purged.Bind("own"), Home)
	VaultHome_Put(_KLBF_Folder(Home, "own") . "\data.sql", "purged again")
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual("purged again", _KLBF_Copied(Home), "the later purge is not taken for the one copied")
	Other := Home.Root . "\other"
	DirCopy(Home.Cloud, Other), VaultHome_Put(Other . "\metrics\by_device\own\data.sql", _KLBF_BEFORE)
	_KLBF_During(KL_Backup_SetFolder.Bind(Other), Home)
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(_KLBF_AFTER, VaultHome_Text(Other . "\metrics\by_device\own\data.sql"), "the folder chosen meanwhile gets its own")
	AssertEqual("0 0", Home.Told . " " . InStr(_KLBF_State(Home), "purge"))
}
Test("Copy after a purge: a purge or a folder that comes meanwhile keeps it due (backup-purge)", _KLBF_Run.Bind(_KLBF_Meanwhile))

; A folder chosen while the day's copy is being written has received nothing of it.
_KLBF_Chosen(Home) {
	Other := Home.Root . "\other", Saved := FSWriteGate.Fn, Done := false
	DirCreate(Other)
	FSWriteGate.Fn := (Path) => InStr(Path, Home.Cloud) == 1 && !Done ? (Done := true, KL_Backup_SetFolder(Other)) : 0
	try AssertTrue(KL_Backup_Now(Home.Metrics, Home.Config)["ok"])
	finally FSWriteGate.Fn := Saved
	AssertEqual(Other . " 0", _KL_Backup_State()["folder"] . " " . _KL_Backup_State()["copied_at"], "the choice stays, and its copy is due")
}
Test("Statistics copy: a folder chosen during a copy is kept (backup-chosen)", _KLBF_Run.Bind(_KLBF_Chosen))





; ======================
; ======================
; ======= 2/ Due =======
; ======================
; ======================

_KLBF_Away(Home) {
	_KLBF_Unplug(Home)
	AssertTrue(_KLBF_Purge(Home), "it is recorded all the same")
	AssertEqual(1, Home.Told)
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The statistics copy still holds the history a purge erased: copy-failed:folder."))
	_KLBF_Plug(Home)
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(_KLBF_BEFORE, _KLBF_Copied(Home), "it is not tried again at once")
	_KLBF_Unplug(Home)
	; A drive that is away can leave an empty folder at its place
	DirCreate(Home.Cloud)
	_KLBF_Later(Home)
	AssertEqual("none 1", _KLBF_Copied(Home) . " " . Home.Told, "an empty folder is not the copy; it was said once")
	DirDelete(Home.Cloud)
	_KLBF_Plug(Home)
	_KLBF_Later(Home)
	AssertEqual(_KLBF_AFTER . "1 0", _KLBF_Copied(Home) . Home.Told . " " . InStr(_KLBF_State(Home), "purge"))
	_KLBF_Unplug(Home), _KLBF_Purge(Home)
	AssertEqual(2, Home.Told, "a later purge is another history the copy still holds")
}
Test("Copy after a purge: it waits for a folder that is away, said once (backup-purge)", _KLBF_Run.Bind(_KLBF_Away))

_KLBF_AfterRestart(Home) {
	_KLBF_Unplug(Home), _KLBF_Purge(Home), _KLBF_Restart()
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(1, Home.Told, "said once, after a restart too")
	_KLBF_Plug(Home), _KLBF_Restart()
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual(_KLBF_AFTER . "1", _KLBF_Copied(Home) . Home.Told)
	; A stop between the record and the copy
	VaultHome_Put(_KLBF_Folder(Home, "own") . "\data.sql", "purged again")
	AssertTrue(KL_Backup_Purged("own")), _KLBF_Restart()
	KL_Backup_Daily(Home.Metrics, Home.Config)
	AssertEqual("purged again", _KLBF_Copied(Home))
}
Test("Copy after a purge: a restart forgets nothing (backup-purge)", _KLBF_Run.Bind(_KLBF_AfterRestart))

_KLBF_Locked(Home) {
	_KL_Vault_Lock("needs-recovery")
	_KLBF_Purge(Home)
	AssertEqual(_KLBF_BEFORE . "1", _KLBF_Copied(Home) . Home.Told, "nothing leaves while the vault is locked")
	AssertEqual("unlocked", KL_Vault_Load())
	Held := FileOpen(Home.Cloud . "\metrics\by_device\own\data.sql", "r-wd")
	try _KLBF_Later(Home)
	finally Held.Close()
	AssertEqual(_KLBF_BEFORE . "1", _KLBF_Copied(Home) . Home.Told, "a file held by another program stays whole")
	AssertFalse(FileExist(Home.Cloud . "\metrics\by_device\own\data.sql.part"))
	_KLBF_Later(Home)
	AssertEqual(_KLBF_AFTER . "1", _KLBF_Copied(Home) . Home.Told)
}
Test("Copy after a purge: it waits for the vault and for a held file (backup-purge)", _KLBF_Run.Bind(_KLBF_Locked))

_KLBF_Unrecorded(Home) {
	Remembered := _KL_Backup_State()
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	KLBackup.state := Remembered
	AssertFalse(KL_Backup_Purged("own"), "the purge is not over: its copy would be forgotten by a stop")
	DirDelete(Home.Local . KL_BACKUP_STATE_FILE)
	_KLBF_Unplug(Home)
	AssertTrue(_KLBF_Purge(Home))
	Remembered := _KL_Backup_State(), Remembered.Delete("purge_told"), KLBackup.told := false
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	_KLBF_Later(Home), _KLBF_Later(Home)
	AssertEqual(2, Home.Told, "said once more only, though it cannot be remembered")
}
Test("Copy after a purge: what cannot be recorded is not called done (backup-purge)", _KLBF_Run.Bind(_KLBF_Unrecorded))





; ========================
; ========================
; ======= 3/ Whole =======
; ========================
; ========================

; Runs Body over the real journal of a device whose history was copied, vault open.
_KLBF_Journal(Body) => _KLBF_Run((Vault) => JournalHome_Run(_PGFL_Run.Bind(_KLBF_JournalIn.Bind(Body, Vault))))

_KLBF_JournalIn(Body, Vault, Home) {
	Keystats.by_device_dir := RegExReplace(Keystats.data_sql_path, "[^\\]+$")
	FileAppend("{}", Keystats.by_device_dir . "device.json")
	AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	AssertTrue(KL_Backup_Now(Home.Root, Vault.Config)["ok"])
	Home.Vault := Vault, Home.Copy := Vault.Cloud . "\metrics\by_device\" . Keystats.device_id . "\data.sql"
	Home.Old := VaultHome_Text(Home.Copy)
	Body.Call(Home)
}
_KLBF_Follows(Home, Label) {
	AssertEqual(FileRead(Keystats.data_sql_path, "UTF-8-RAW"), VaultHome_Text(Home.Copy), Label)
	AssertTrue(VaultHome_Text(Home.Copy) != Home.Old, Label)
}

_KLBF_Asked(Home) {
	Result := KL_RunMetricsMaintenance("purge", Home.Root)
	AssertEqual("1 ", Result["ok"] . " " . Result["state"])
	_KLBF_Follows(Home, "a purge asked here")
	AssertEqual(0, Home.Vault.Told)
	_PGFL_Type("2026-01-02 10:00:00.000", _PGFL_WORD)
	KL_LedgerPurge_Ask("2026-06-01 10:00:00.000|2026-06-01 12:00:00.000")
	AssertTrue(KL_LedgerPurge_Run())
	_KLBF_Follows(Home, "a purge of another device")
	_KLBF_Unplug(Home.Vault)
	AssertTrue(KL_RunMetricsMaintenance("purge", Home.Root)["ok"], "the copy does not make the purge fail")
	AssertEqual(1, Home.Vault.Told)
}
Test("Copy after a purge: it follows a purge of this computer or another (backup-purge)", _KLBF_Journal.Bind(_KLBF_Asked))

; The purge is over only once both state files say what is left to do.
_KLBF_Order(Home) {
	State := Home.Vault.Local . KL_BACKUP_STATE_FILE, Remembered := _KL_Backup_State()
	VaultHome_Block(State), KLBackup.state := Remembered
	Result := KL_RunMetricsMaintenance("purge", Home.Root)
	SetTimer(KL_LedgerPurge_Tick, 0)
	AssertEqual("0 recorded", Result["ok"] . " " . Result["state"], "not called done")
	AssertTrue(Keystats.ledger_purge != "", "it is taken up again")
	AssertEqual(Home.Old, VaultHome_Text(Home.Copy))
	DirDelete(State)
	; The driver cannot say that the purge is over, from the moment the new file is in place
	Saved := FSWriteGate.Fn
	FSWriteGate.Fn := (Path) => Path == Keystats.data_sql_path && KLLedgerPurge.active ? VaultHome_Block(Keystats.state_json_path) : 0
	try AssertFalse(KL_LedgerPurge_Run())
	finally FSWriteGate.Fn := Saved, SetTimer(KL_LedgerPurge_Tick, 0)
	AssertTrue(InStr(VaultHome_Text(State), '"purge_due"'), "the copy is owed its refresh before the purge is called done")
	DirDelete(Keystats.state_json_path)
	AssertTrue(KL_LedgerPurge_Run())
	_KLBF_Follows(Home, "taken up again")
}
Test("Copy after a purge: it is recorded before the purge is over (backup-purge)", _KLBF_Journal.Bind(_KLBF_Order))

Test("Copy after a purge: with the metrics off too (backup-purge)", ChildCases_Run.Bind("journal\backup_while_off_body.ahk", 3))
