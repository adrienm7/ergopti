; tests/fixtures/metrics/transfer/copy_off_body.ahk

; ==============================================================================
; MODULE: Copy While Off Steps Child
; DESCRIPTION:
; With the metrics off: when the refresh a purge owes to the copy is armed, and what
; it opens first, one double per neighbor.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/transfer/backup.ahk

global KL_VAULT_State := "locked", KL_VAULT_FolderId := "a", KL_MIG_VAULT_POSTURE := "vault:"
global ARMED := "arm _KL_Backup_RefreshWhileOff 60000"

class KLMigration {
	static active := false
}

class Keystats {
	static initialized := false
}

AppFoldersRoot() => "C:\local\"
KL_JsonEncode(Value) => ""
FSWrite(Path, Text) => true
t(Key) => Key
NotifierSend(Message, Options) => Called("told")
TimerArmOneShotMs(Callback, DelayMs) => Called("arm", Callback, DelayMs)
KL_Mig_ReadMarker() => "vault:a"
KL_Vault_IsInitialized() => Child.answers["vault"]
KL_Vault_Load() => Called("load")
KL_LedgerPurge_WithJournal(Folder, Body) => Called("journal", Folder)

; A purge the copy was not told of, and a vault that stays locked: each try says so.
Reset() {
	global KL_VAULT_State := "locked"
	KLBackup.state := Map("folder", "C:\copy", "copied_at", 0, "purge_due", "own")
	KLBackup.told := false, KLBackup.running := false, KLBackup.metrics_dir := "C:\metrics"
	Keystats.initialized := false, Child.answers["vault"] := true
}

Case_Armed() {
	KL_Backup_ArmWhileOff("C:\other")
	Same(ARMED, Calls(), "after the shared wait")
	Same("C:\other", KLBackup.metrics_dir)
	KL_Backup_ArmWhileOff("C:\other", 5)
	Same("arm _KL_Backup_RefreshWhileOff 5", Calls())
	for State in [Map("folder", "C:\copy"), Map("folder", "", "purge_due", "own"), Map("folder", "")] {
		KLBackup.state := State
		KL_Backup_ArmWhileOff("C:\metrics")
		Same("", Calls(), "nothing is owed " . A_Index)
	}
}

Case_Opened() {
	global KL_VAULT_State
	_KL_Backup_RefreshWhileOff()
	Same("load, told, " . ARMED, Calls(), "a locked vault is tried first")
	Reset(), KL_VAULT_State := "unlocked", KLBackup.state["folder"] := A_Temp . "\no such folder"
	_KL_Backup_RefreshWhileOff()
	Same("told, " . ARMED, Calls(), "an open one is not opened again")
	Reset(), Child.answers["vault"] := false
	_KL_Backup_RefreshWhileOff()
	Same("journal C:\metrics, " . ARMED, Calls(), "a start with the metrics off opened nothing")
}

Case_Suspended() {
	Suspended(_KL_Backup_RefreshWhileOff)
	Same(ARMED, Calls(), "it waits for the end of the pause")
}

Case_BackOn() {
	Keystats.initialized := true
	_KL_Backup_RefreshWhileOff()
	Same("", Calls(), "the minute timer goes on from here")
}

Child_RunCases(Reset, Case_Armed, Case_Opened, Case_Suspended, Case_BackOn)
