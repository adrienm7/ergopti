; metrics/engine/transfer/backup.ahk

; ==============================================================================
; MODULE: Daily Copy (Windows)
; DESCRIPTION:
; The Windows mirror of common/metrics/engine/transfer/backup_job.lua: writes a backup
; file (settings/engine/backup/backup_job.ahk) in the folder chosen in « Garder une copie
; chaque jour dans un dossier… », once a day. The menu, the daily copy and the host
; action `metrics.backup_now` all run KL_Backup_Now.
;
; RESULT:
;   Map("ok", Boolean, "folder", String, "reason", String)
;   reason: "", "no-backup-folder", "vault-locked" or "copy-failed:<detail>".
;
; AFTER A PURGE:
;   The copy still holds what was erased until it is written again. That refresh is
;   recorded before it is tried, so it survives a restart, and stays due while it fails
;   (KL_Backup_Refresh).
;
; FEATURES & RATIONALE:
; The rules are backup_job.lua's: nothing leaves in clear, the file is written beside its
; destination and moved over it, each computer writes a file of its own name, and the
; chosen folder is a path of this computer, kept in the local app folder.
; ==============================================================================

#Requires AutoHotkey v2.0

; The KL_BACKUP_* and KL_TRANSFER_* constants.
#Include ../../../_generated/metrics_vault.ahk

class KLBackup {
	; The remembered Map("folder", String, "copied_at", Integer), "" before its first read;
	; "name" is this computer's file, "offered" that the copy was offered, "purge_due" the
	; device whose ledger the copy must drop, "purge_told" that the user knows it still
	; holds the old history.
	static state := ""
	static running := false
	; Time of the last automatic attempt, 0 when none.
	static tried_at := 0
	; Time of the last attempt to refresh the copy after a purge, 0 to try at once.
	static refreshed_at := 0
	; Purges since the start: one that arrives during a refresh is not in it.
	static purges := 0
	; Said in this process, should the state file refuse to remember it.
	static told := false
	; The metrics folder to refresh from with the metrics off.
	static metrics_dir := ""
	; Writes the file; a test replaces it. Called with the metrics folder and the file's
	; path, it answers why it could not, or "".
	static save := _KL_Backup_Save
}

; Seconds since 1970, the clock of the two other drivers' state file.
_KL_Backup_Now() {
	return DateDiff(A_NowUTC, "19700101000000", "Seconds")
}

_KL_Backup_StatePath() {
	return AppFoldersRoot() . KL_BACKUP_STATE_FILE
}

_KL_Backup_State() {
	if KLBackup.state is Map
		return KLBackup.state
	KLBackup.state := Map("folder", "", "copied_at", 0)
	if !FileExist(_KL_Backup_StatePath())
		return KLBackup.state
	try {
		Value := JsonParse(FSReadStrict(_KL_Backup_StatePath()))
		if (Value is Map) {
			; Without its name the copy of this computer could not be told from another's
			if (Value.Get("name", 0) is String) && Value["name"] != "" {
				KLBackup.state["name"] := Value["name"]
				if Value.Get("folder", 0) is String
					KLBackup.state["folder"] := Value["folder"]
			}
			if Value.Get("offered", "") == 1
				KLBackup.state["offered"] := 1
			CopiedAt := Value.Get("copied_at", 0)
			if CopiedAt is Number
				KLBackup.state["copied_at"] := Integer(CopiedAt)
			if KL_Transfer_IsDeviceFolder(Value.Get("purge_due", ""))
				KLBackup.state["purge_due"] := Value["purge_due"]
			if Value.Get("purge_told", "") == 1
				KLBackup.state["purge_told"] := 1
		}
	} catch as Err {
		LoggerWarn("Keystats", "The remembered copy folder is unreadable: {1}.", Err.Message)
	}
	return KLBackup.state
}

; Records these fields and keeps the others.
; @param Forgotten {String} Names of fields to take away.
; @returns {Boolean} False when they are not on disk: what was remembered stays.
_KL_Backup_Record(Changes, Forgotten*) {
	State := _KL_Backup_State().Clone()
	for Name in Forgotten
		if State.Has(Name)
			State.Delete(Name)
	for Name, Value in Changes
		State[Name] := Value
	if !FSWrite(_KL_Backup_StatePath(), KL_JsonEncode(State) . "`n")
		return false
	KLBackup.state := State
	return true
}

; The chosen folder, or "".
KL_Backup_Folder() {
	return _KL_Backup_State()["folder"]
}

; Chooses the folder. The next copy into it is due at once.
KL_Backup_SetFolder(Path) {
	if !(Path is String) || Path == ""
		throw ValueError("KL_Backup_SetFolder needs a folder.")
	Name := _KL_Backup_State().Get("name", "")
	if Name == ""
		Name := StrLower(Identifiers.App.NAME) . "-windows-" . KL_Vault_Hex(CryptoRandomBytes(KL_BACKUP_NAME_BYTES)) . "." . BACKUP_EXTENSION
	return _KL_Backup_Record(Map("folder", Path, "name", Name, "copied_at", 0))
}

; Makes no copy any more. The last one stays where it is.
KL_Backup_Stop() {
	return _KL_Backup_Record(Map("folder", "", "copied_at", 0), "purge_due", "purge_told")
}

; Whether the copy was already offered to this person on this computer.
KL_Backup_WasOffered() {
	return _KL_Backup_State().Has("offered")
}

KL_Backup_SetOffered() {
	return _KL_Backup_Record(Map("offered", 1))
}

; Whether no stored row of this device is left outside the open vault.
KL_Backup_IsSealed() {
	return KL_VAULT_State == "unlocked" && !KLMigration.active
		&& KL_Mig_ReadMarker() == KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId
}

; Why nothing may be copied now, or "".
_KL_Backup_Refusal(Folder) {
	if Folder == ""
		return KL_BACKUP_NO_FOLDER
	if KL_VAULT_State != "unlocked"
		return KL_BACKUP_VAULT_LOCKED
	if !KL_Backup_IsSealed()
		return KL_BACKUP_NOT_SEALED
	if KLBackup.running
		return KL_BACKUP_COPY_FAILED . "already-running"
	return DirExist(Folder) ? "" : KL_BACKUP_COPY_FAILED . "folder"
}

; This computer's file in the chosen folder.
_KL_Backup_Path(State) {
	return RTrim(State["folder"], "\/") . "\" . State["name"]
}

; Without a password: the recovery code alone opens it.
_KL_Backup_Save(MetricsDir, Path) {
	Saved := Backup_Save(MetricsDir, Map("path", Path, "statistics", true, "password", ""), BackupDriver(), &Reason)
	return Saved is Map ? "" : Reason
}

; Writes the copy, one at a time.
; @returns {String} The reason it stopped, "" when it did not.
_KL_Backup_Write(MetricsDir, State) {
	WriteCopy := KLBackup.save, KLBackup.running := true
	try Reason := WriteCopy(MetricsDir, _KL_Backup_Path(State))
	finally KLBackup.running := false
	return Reason == "" ? "" : KL_BACKUP_COPY_FAILED . Reason
}

; Writes the copy now.
; @returns {Map} See the header.
KL_Backup_Now(MetricsDir) {
	State := _KL_Backup_State(), Folder := State["folder"]
	Reason := _KL_Backup_Refusal(Folder)
	if Reason == "" {
		Reason := _KL_Backup_Write(MetricsDir, State)
		; A folder chosen meanwhile has not received this copy
		if Reason == "" && KL_Backup_Folder() == Folder && !_KL_Backup_Record(Map("copied_at", _KL_Backup_Now()))
			Reason := KL_BACKUP_COPY_FAILED . "state"
	}
	if Reason != ""
		LoggerWarn("Keystats", "Daily copy refused: {1}.", Reason)
	return Map("ok", Reason == "", "folder", Folder, "reason", Reason)
}

; The result as the page of a host action reads it: ok is a JSON boolean, which a
; Map cannot hold as one.
KL_Backup_ResultJson(Result) {
	return '{"ok":' . (Result["ok"] ? "true" : "false") . ',"folder":' . KL_JsonEncode(Result["folder"])
		. ',"reason":' . KL_JsonEncode(Result["reason"]) . "}"
}

; Whether an automatic copy is due.
KL_Backup_IsDue(CopiedAt, Now) {
	return !CopiedAt || Now < CopiedAt || Now - CopiedAt >= KL_BACKUP_INTERVAL_SECONDS
}

; Whether a wait since an attempt is over, also when the clock went back.
_KL_Backup_IsOver(TriedAt, Seconds, Now) {
	return !TriedAt || Now < TriedAt || Now - TriedAt >= Seconds
}

; Makes the day's copy when it is due, or first the refresh a purge asked for. Cheap when
; neither is.
KL_Backup_Daily(MetricsDir) {
	State := _KL_Backup_State(), Now := _KL_Backup_Now()
	if State["folder"] == "" || KLBackup.running
		return
	if State.Has("purge_due") && _KL_Backup_IsOver(KLBackup.refreshed_at, KL_BACKUP_PURGE_RETRY_SECONDS, Now) {
		KL_Backup_Refresh(MetricsDir)
		return
	}
	if !KL_Backup_IsDue(State["copied_at"], Now) || !_KL_Backup_IsOver(KLBackup.tried_at, KL_BACKUP_RETRY_SECONDS, Now)
		return
	KLBackup.tried_at := Now
	KL_Backup_Now(MetricsDir)
}





; ================================
; ================================
; ======= 2/ After a purge =======
; ================================
; ================================

; To call once this computer's data.sql no longer holds what a purge erased, and before the
; purge is called done: a stop in between tells it again. KL_Backup_Refresh follows.
; @param DeviceId {String} This computer's device folder.
; @returns {Boolean} False when the refresh the copy is owed could not be recorded.
KL_Backup_Purged(DeviceId) {
	if !KL_Transfer_IsDeviceFolder(DeviceId)
		throw ValueError("KL_Backup_Purged needs a device folder.")
	if _KL_Backup_State()["folder"] == ""
		return true
	KLBackup.purges += 1, KLBackup.refreshed_at := 0, KLBackup.told := false
	return _KL_Backup_Record(Map("purge_due", DeviceId), "purge_told")
}

; Writes again the copy a purge made too old. When it cannot, it stays due and the user is
; told once. A copy that runs is no failure: this follows it.
KL_Backup_Refresh(MetricsDir) {
	State := _KL_Backup_State(), Folder := State["folder"]
	if Folder == "" || !State.Has("purge_due") || KLBackup.running
		return
	KLBackup.refreshed_at := _KL_Backup_Now(), Purges := KLBackup.purges
	Reason := _KL_Backup_Refusal(Folder)
	; A drive that is away can leave an empty folder at its place
	if Reason == "" && !FileExist(_KL_Backup_Path(State))
		Reason := KL_BACKUP_COPY_FAILED . "folder"
	if Reason == ""
		Reason := _KL_Backup_Write(MetricsDir, State)
	if Reason != "" {
		_KL_Backup_TellStale(Reason)
		return
	}
	; What was just copied may not hold a purge made meanwhile, or went elsewhere
	if KLBackup.purges != Purges || _KL_Backup_State()["folder"] != Folder {
		KLBackup.refreshed_at := 0
		return
	}
	if _KL_Backup_Record(Map(), "purge_due", "purge_told")
		LoggerInfo("Keystats", "The daily copy no longer holds what the purge deleted.")
}

; Says once, by a notice that waits for nobody, that the copy still holds the old history.
_KL_Backup_TellStale(Reason) {
	if KLBackup.told || _KL_Backup_State().Has("purge_told")
		return
	KLBackup.told := true
	LoggerWarn("Keystats", "The daily copy still holds the history a purge erased: {1}.", Reason)
	_KL_Backup_Record(Map("purge_told", 1))
	NotifierSend(t("dialog.metrics.backup_purge_pending"), Map("title", t("dialog.metrics.vault_title"), "level", "warning"))
}

; With the metrics off no minute timer runs: a refresh that is due has one of its own.
; @param DelayMs {Integer} When to try, the shared interval when omitted.
KL_Backup_ArmWhileOff(MetricsDir, DelayMs := KL_BACKUP_PURGE_RETRY_SECONDS * 1000) {
	State := _KL_Backup_State()
	if State["folder"] == "" || !State.Has("purge_due")
		return
	KLBackup.metrics_dir := MetricsDir
	TimerArmOneShotMs(_KL_Backup_RefreshWhileOff, DelayMs)
}

_KL_Backup_RefreshWhileOff() {
	; The metrics came back on: KL_Backup_Daily goes on
	if Keystats.initialized
		return
	Folder := KLBackup.metrics_dir
	if !A_IsSuspended {
		if KL_Vault_IsInitialized() {
			if KL_VAULT_State != "unlocked"
				KL_Vault_Load()
			KL_Backup_Refresh(Folder)
		} else
			; A start with the metrics off opened nothing yet
			KL_LedgerPurge_WithJournal(Folder, KL_Backup_Refresh.Bind(Folder))
	}
	KL_Backup_ArmWhileOff(Folder)
}
