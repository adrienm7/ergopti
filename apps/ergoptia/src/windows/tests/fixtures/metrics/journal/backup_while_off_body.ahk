; tests/fixtures/metrics/journal/backup_while_off_body.ahk

; ==============================================================================
; MODULE: Copy After a Purge While Off Cases
; DESCRIPTION:
; With the metrics off no minute timer runs, and the copy in the chosen folder still
; follows a purge: at once, when the folder comes back, and after a restart.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk
#Include ../../../../metrics/engine/journal/purge_receipts.ahk
#Include ../../../../_generated/identifiers.ahk

global WORD := "zqprivatezq"

KL_Roi_Forget() => Called("counts")
KLWV_HistoryDeleted(Folder) => Called("pages")
KLPF_ForgetPurged(Folder, KeepImage := false) => Called("copies")
KLPF_CopiesHeld() => false
KLPF_PrefetchPath(Which, Folder) => Child.root . "\app\x_" . Which . ".json"
KLPF_WriteAtomic(Path, Text) => (KL_WriteAtomic(Path, Text), true)
NotifierSend(Message, Options) => Called("told", Message)
t(Key) => Key

Cloud() => Child.root . "\cloud"
Copy() => FileRead(_KL_Backup_Path(_KL_Backup_State()), "UTF-8-RAW")
; The copy holds data.sql as it is: no archive is made here
SaveCopy(Folder, Path) => (FileCopy(Keystats.data_sql_path, Path, true), "")
Ledger() => FileRead(Keystats.data_sql_path, "UTF-8-RAW")

; A history of this device that was copied, with the metrics turned off after it.
Off() {
	global KL_MIG_BOOT_DELAY_MS := 10, KL_BACKUP_PURGE_RETRY_SECONDS := 0.02, KL_VAULT_RECOVERY_ITERATIONS := 4
	KL_Vault_ResetForTest()
	KLBackup.state := "", KLBackup.save := SaveCopy
	Keystats.initialized := false, Keystats.device_id := "", Keystats.next_event_id := 1, Keystats.today_log_date := ""
	Folder := Child.root . "\metrics"
	Same(true, KL_Init(Folder, true))
	KL_Vault_Create()
	Keystats._pending_entries.Push(Map("type", "typing", "timestamp", "2026-01-01 10:00:00.000", "text", WORD, "app", "editor.exe",
		"events", [], "_event_id", Keystats.next_event_id++))
	Same(true, KL_IngestOnce(true)["ok"])
	Same(true, KL_LedgerPurge_Run())
	; What was typed is sealed: no pass is left to seal the rows
	KL_Mig_Cancel()
	Same(true, KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
	DirCreate(Cloud())
	Same(true, KL_Backup_SetFolder(Cloud()))
	Same("", KL_Backup_Now(Folder)["reason"])
	Same(true, KL_LiveStop())
	Same(Ledger(), Copy())
	return Folder
}

; Another device's purge was read while the metrics are off; Over says when the work is over.
Purge(Folder, Over) {
	KLPF_WriteAtomic(KLPF_PurgeListPath(Folder, "read"), "other 3 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000`n")
	Before := Ledger()
	Same(true, KL_FinishForeignPurges(Folder . "\"))
	Wait(() => Ledger() != Before && Over.Call())
	Same(true, Ledger() != Before, "this computer's file is clean")
}
Wait(Over) {
	loop 150
		if !Over.Call() || Keystats.initialized
			Sleep(20) ; host-bound: the driver's own timer does the work
	Same("1 0", (Over.Call() ? 1 : 0) . " " . Keystats.initialized, "it ends with the journal closed")
}
IsDue() => _KL_Backup_State().Has("purge_due")

Case_AtOnce() {
	Purge(Off(), () => Copy() == Ledger())
	Same("0", Calls("told") . IsDue())
}

; The folder is away, then back.
Case_Back() {
	Folder := Off()
	DirMove(Cloud(), Child.root . "\away", "R")
	Purge(Folder, IsDue)
	Tried := KLBackup.refreshed_at := 1
	Wait(() => KLBackup.refreshed_at != Tried)
	Same("told dialog.metrics.backup_purge_pending", Calls("told"), "said once")
	DirMove(Child.root . "\away", Cloud(), "R")
	Wait(() => !IsDue())
	Same(Ledger(), Copy())
	Same("", Calls("told"))
}

; It was away until the driver stopped; the next start has the metrics off as well.
Case_Restart() {
	Folder := Off()
	DirMove(Cloud(), Child.root . "\away", "R")
	Purge(Folder, IsDue)
	SetTimer(_KL_Backup_RefreshWhileOff, 0)
	DirMove(Child.root . "\away", Cloud(), "R")
	KL_Vault_ResetForTest()
	KLBackup.state := "", KLBackup.refreshed_at := 0, KLBackup.told := false
	KL_CleanWhileOff(Folder)
	Wait(() => !IsDue())
	Same(Ledger(), Copy())
}

Child_Main([Case_AtOnce, Case_Back, Case_Restart])
ExitApp(0)
