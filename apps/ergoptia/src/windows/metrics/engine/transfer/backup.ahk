; metrics/engine/transfer/backup.ahk

; ==============================================================================
; MODULE: Statistics Backup (Windows)
; DESCRIPTION:
; The Windows mirror of _shared/metrics/engine/transfer/backup_job.lua: copies
; vault.key, every device's data.sql and the personal hotstrings into the folder
; chosen in « Garder une copie de mes statistiques dans… ». The menu, the daily
; copy and the host action `metrics.backup_now` all run KL_Backup_Now.
;
; RESULT:
;   Map("ok", Boolean, "folder", String, "copied", Array, "reason", String)
;   reason: "", "no-backup-folder", "vault-locked" or "copy-failed:<detail>".
;
; AFTER A PURGE:
;   The copy still holds what was erased until this computer's data.sql in it is
;   written again from the purged file. That refresh is recorded before it is tried, so
;   it survives a restart, and stays due while it fails (KL_Backup_Refresh).
;
; FEATURES & RATIONALE:
; The rules are backup_job.lua's: nothing leaves while a stored row is in clear,
; the key goes first, each file is written beside its destination and moved over
; it, nothing is ever deleted there, and the chosen folder is a path of this
; computer, kept in the local app folder.
; ==============================================================================

#Requires AutoHotkey v2.0

; The KL_BACKUP_* and KL_TRANSFER_* constants.
#Include ../../../_generated/metrics_vault.ahk

class KLBackup {
	; The remembered Map("folder", String, "copied_at", Integer), "" before its first read;
	; "purge_due" names the device whose ledger the copy must drop, "purge_told" that the
	; user knows it still holds the old history.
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
		if (Value is Map) && Value.Get("folder", "") is String {
			KLBackup.state["folder"] := Value.Get("folder", "")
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

_KL_Backup_Remember(Folder, CopiedAt) => _KL_Backup_Record(Map("folder", Folder, "copied_at", CopiedAt))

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

; Chooses the folder. The next copy into it is due at once.
KL_Backup_SetFolder(Path) {
	if !(Path is String) || Path == ""
		throw ValueError("KL_Backup_SetFolder needs a folder.")
	return _KL_Backup_Remember(Path, 0)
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

; Puts files in the copy, one copy at a time.
; @param ListFn {Func} Answers an Array of [source, path in the copy, bytes or -1].
; @param Copied {Array} Receives each path once it is in place.
; @param ReplaceOnly {Boolean} True to write over files the copy already has, and no other.
; @param Detail {VarRef} What the failure said, "" when the reason says it all.
; @returns {String} The reason it stopped, "" when it did not.
_KL_Backup_Copy(Folder, ListFn, Copied, ReplaceOnly := false, &Detail := "") {
	KLBackup.running := true, Detail := ""
	Current := "metrics/vault.key"
	try {
		for Entry in ListFn.Call() {
			Current := Entry[2]
			Target := RTrim(Folder, "\/") . "\" . StrReplace(Current, "/", "\")
			; A drive that is away can leave an empty folder at its place
			if ReplaceOnly && !FileExist(Target)
				return KL_BACKUP_COPY_FAILED . "folder"
			; The configuration folder itself is no copy: the live ledger would be replaced
			if FileExist(Target) && KL_TransferFiles_Same(Entry[1], Target)
				return KL_BACKUP_COPY_FAILED . "same-folder"
			SplitPath(Target, , &Parent)
			DirCreate(Parent)
			try {
				KL_TransferFiles_Copy(Entry[1], Target . ".part", Entry[3])
				KL_TransferFiles_Publish(Target . ".part", Target)
			} catch as Err {
				KL_TransferFiles_Discard(Target . ".part")
				throw Err
			}
			Copied.Push(Current)
		}
	} catch as Err {
		Detail := Current . ": " . RTrim(Err.Message, ".")
		return KL_BACKUP_COPY_FAILED . (HasProp(Err, "Reason") ? Err.Reason : Current)
	} finally KLBackup.running := false
	return ""
}

; Everything a copy holds. The key first: a ledger copied without it could be opened by nobody.
_KL_Backup_AllFiles(MetricsDir, ConfigDir) {
	Files := [[KL_VAULT_FilePath, "metrics/vault.key", -1]]
	for Device in KL_Transfer_Devices(MetricsDir)
		Files.Push(_KL_Backup_Ledger(Device))
	Hotstrings := RTrim(ConfigDir, "\/") . "\hotstrings"
	for Name in KL_TransferFiles_Names(Hotstrings, "F", "*.toml")
		Files.Push([Hotstrings . "\" . Name, "hotstrings/" . Name, -1])
	return Files
}

_KL_Backup_Ledger(Device) {
	return [Device["folder"] . "\data.sql", "metrics/by_device/" . Device["id"] . "/data.sql", Device["bytes"]]
}

; Copies everything now.
; @returns {Map} See the header.
KL_Backup_Now(MetricsDir, ConfigDir) {
	Folder := _KL_Backup_State()["folder"], Copied := []
	Reason := _KL_Backup_Refusal(Folder)
	if Reason == "" {
		Reason := _KL_Backup_Copy(Folder, _KL_Backup_AllFiles.Bind(MetricsDir, ConfigDir), Copied, false, &Detail)
		if Detail != ""
			LoggerError("Keystats", "Statistics copy failed on {1}.", Detail)
		; A folder chosen meanwhile has not received this copy
		if Reason == "" && _KL_Backup_State()["folder"] == Folder && !_KL_Backup_Remember(Folder, _KL_Backup_Now())
			Reason := KL_BACKUP_COPY_FAILED . "state"
	}
	if Reason != ""
		LoggerWarn("Keystats", "Statistics copy refused: {1}.", Reason)
	return Map("ok", Reason == "", "folder", Folder, "copied", Copied, "reason", Reason)
}

; The result as the page of a host action reads it: ok is a JSON boolean, which a
; Map cannot hold as one.
KL_Backup_ResultJson(Result) {
	return '{"ok":' . (Result["ok"] ? "true" : "false") . ',"folder":' . KL_JsonEncode(Result["folder"])
		. ',"copied":' . KL_JsonEncode(Result["copied"]) . ',"reason":' . KL_JsonEncode(Result["reason"]) . "}"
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
KL_Backup_Daily(MetricsDir, ConfigDir) {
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
	KL_Backup_Now(MetricsDir, ConfigDir)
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

; Writes again in the copy the ledger a purge rewrote here, and nothing else. When it cannot,
; it stays due and the user is told once. A copy that runs is no failure: this follows it.
KL_Backup_Refresh(MetricsDir) {
	State := _KL_Backup_State(), Folder := State["folder"], DeviceId := State.Get("purge_due", "")
	if Folder == "" || DeviceId == "" || KLBackup.running
		return
	KLBackup.refreshed_at := _KL_Backup_Now(), Purges := KLBackup.purges
	Own() {
		for Device in KL_Transfer_Devices(MetricsDir)
			if Device["id"] == DeviceId
				return [_KL_Backup_Ledger(Device)]
		throw Error("this computer has no ledger")
	}
	Reason := _KL_Backup_Refusal(Folder), Detail := ""
	if Reason == ""
		Reason := _KL_Backup_Copy(Folder, Own, [], true, &Detail)
	if Reason != "" {
		_KL_Backup_TellStale(Detail != "" ? Detail : Reason)
		return
	}
	; What was just copied may not hold a purge made meanwhile, or went elsewhere
	if KLBackup.purges != Purges || _KL_Backup_State()["folder"] != Folder {
		KLBackup.refreshed_at := 0
		return
	}
	if _KL_Backup_Record(Map(), "purge_due", "purge_told")
		LoggerInfo("Keystats", "The statistics copy no longer holds what the purge deleted.")
}

; Says once, by a notice that waits for nobody, that the copy still holds the old history.
_KL_Backup_TellStale(Reason) {
	if KLBackup.told || _KL_Backup_State().Has("purge_told")
		return
	KLBackup.told := true
	LoggerWarn("Keystats", "The statistics copy still holds the history a purge erased: {1}.", Reason)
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
