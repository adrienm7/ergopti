; metrics/engine/privacy/vault_keeper.ahk

; ==============================================================================
; MODULE: Metrics Vault Keeper (Windows)
; DESCRIPTION:
; Gives a vault to whoever has statistics on, without a question (maintainer
; decision, 2026-12-24). The mirror of the shared vault_keeper.lua, which macOS
; and Linux run.
;
; FEATURES & RATIONALE:
; 1. KL_MidnightCheck calls it: it creates the vault when there is none, and reads
;    one that could not be opened again, [keystats] vault_retry_interval_ms after
;    the last attempt.
; 2. A refusal loses nothing: the rows are recorded in clear meanwhile, and the
;    posture pass seals them once the vault is open. Each reason is logged once.
; 3. A vault another computer sealed waits for its recovery code: only a person
;    has it, so nothing is tried again.
; 4. No dialog opens by itself: a code must not appear on a screen being shared.
;    The code of a new vault is dropped, and the menu shows a new one. A person is
;    told so at the creation, then once a start, until the code is noted. It counts
;    as noted for one folder key: the mark is a file of this device, never of the
;    synced folder.
; ==============================================================================

#Requires AutoHotkey v2.0

class KLVaultKeeper {
	; Tick of the next allowed attempt, 0 when none was made.
	static next_attempt := 0
	; The last refusal that was logged.
	static refused := ""
	; The folder key whose code was noted, 0 until the mark is read.
	static noted := 0
	static reminded := false
	; Replaces what a test cannot do: "remind", "opened" and "now".
	static ports := Map()
}

_KL_VaultKeeper_Port(Name, DefaultFn) {
	return KLVaultKeeper.ports.Get(Name, DefaultFn).Call()
}

_KL_VaultKeeper_Remind() {
	NotifierSend(t("dialog.metrics.vault_reminder"), Map("title", t("dialog.metrics.vault_title"), "level", "warning"))
}

; Says once why the vault is not open.
_KL_VaultKeeper_Refuse(Reason) {
	if Reason == KLVaultKeeper.refused
		return
	KLVaultKeeper.refused := Reason
	LoggerWarn("Keystats", "The metrics vault is not open; it seals the statistics once it is ({1}).", Reason)
}

; The vault was just created or opened: the stored rows are sealed.
_KL_VaultKeeper_Opened() {
	KLVaultKeeper.refused := ""
	_KL_VaultKeeper_Port("opened", () => KL_Mig_RequestPostureSync(1))
}

; Creates the vault, seals the stored rows and says that its code is to be noted.
; @returns {Boolean} False with a Reason when there is none.
KL_VaultKeeper_Create(&Reason := "") {
	if KL_Vault_Create(&Reason) == "" {
		_KL_VaultKeeper_Refuse(Reason)
		return false
	}
	KLVaultKeeper.reminded := true
	_KL_VaultKeeper_Opened()
	_KL_VaultKeeper_Port("remind", _KL_VaultKeeper_Remind)
	return true
}

; Tries at once, for a person who read that the statistics are in clear.
KL_VaultKeeper_Retry() {
	if KL_VAULT_State == "unlocked" || KL_VAULT_LockedReason == "needs-recovery"
		return
	if KL_VAULT_State == "absent" {
		KL_VaultKeeper_Create()
		return
	}
	if KL_Vault_Load() == "unlocked"
		_KL_VaultKeeper_Opened()
	else
		_KL_VaultKeeper_Refuse(KL_VAULT_LockedReason)
}

; One step, from the keystats' minute timer.
KL_VaultKeeper_Tick() {
	if !Keystats.initialized || KL_VAULT_State == ""
		return
	if KL_VAULT_State == "unlocked" {
		if !KLVaultKeeper.reminded && !KL_VaultKeeper_IsNoted()
			_KL_VaultKeeper_Port("remind", _KL_VaultKeeper_Remind)
		KLVaultKeeper.reminded := true
		return
	}
	if KL_VAULT_LockedReason == "needs-recovery" {
		_KL_VaultKeeper_Refuse(KL_VAULT_LockedReason)
		return
	}
	Now := _KL_VaultKeeper_Port("now", () => A_TickCount)
	if KLVaultKeeper.next_attempt && Now < KLVaultKeeper.next_attempt
		return
	KLVaultKeeper.next_attempt := Now + TimingsGet("keystats", "vault_retry_interval_ms")
	KL_VaultKeeper_Retry()
}

; Whether the recovery code of the open vault was noted.
KL_VaultKeeper_IsNoted() {
	if KL_VAULT_State != "unlocked"
		return false
	if !(KLVaultKeeper.noted is String)
		KLVaultKeeper.noted := Trim(_KL_Vault_ReadText(KL_VAULT_NotedPath, &Status), " `t`r`n")
	return KLVaultKeeper.noted == KL_VAULT_FolderId
}

; Records that the code of the open vault was noted.
; @returns {Boolean} Whether it is recorded.
KL_VaultKeeper_Note() {
	if KL_VAULT_State != "unlocked"
		return false
	if !_KL_Vault_Replace(KL_VAULT_NotedPath, KL_VAULT_FolderId, &Detail) {
		LoggerWarn("Keystats", "The note about the recovery code could not be written ({1}).", Detail)
		return false
	}
	KLVaultKeeper.noted := KL_VAULT_FolderId
	return true
}
