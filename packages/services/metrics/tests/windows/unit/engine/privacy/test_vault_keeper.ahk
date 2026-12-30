; tests/unit/metrics/engine/privacy/test_vault_keeper.ahk

; ==============================================================================
; MODULE: Vault Keeper Tests (Windows)
; DESCRIPTION:
; When the keeper creates, retries, reminds or stays quiet: a person hears once of
; a reason and once for each vault of a code to note, and only a code that was written
; down on this device ends the row of the menu.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ==============================
; ==============================
; ======= 1/ The harness =======
; ==============================
; ==============================

; Counts what the keeper asks for. Seen.Now is the clock.
_KLVK_Watch() {
	Seen := {Opened: 0, Reminded: 0, Now: 0}
	KLVaultKeeper.ports := Map("opened", () => Seen.Opened += 1, "remind", () => Seen.Reminded += 1, "now", () => Seen.Now)
	Keystats.initialized := true
	return Seen
}

_KLVK_Refusals(Home) {
	return JournalHome_Logged(Home, "[WARNING] [Keystats] The metrics vault is not open; it seals the statistics once it is (")
}





; ==================================
; ==================================
; ======= 2/ Its own effects =======
; ==================================
; ==================================

_KLVK_Defaults(Home) {
	global _NotifierDisplaySink
	SavedSink := _NotifierDisplaySink, SavedTimer := KLMigration.timer_fn
	SavedPending := KLMigration.syncPending, SavedPaused := KLMigration.paused
	Shown := [], Armed := []
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push(Message, Title, Flag & 3), 1))
		KLMigration.timer_fn := (Callback, Period) => (Armed.Push(Callback, Period), true)
		KLMigration.syncPending := false
		KL_Vault_Load()
		AssertTrue(KL_VaultKeeper_Create())
		AssertEqual(3, Shown.Length, "one notice")
		AssertEqual(t("dialog.metrics.vault_reminder"), Shown[1])
		AssertEqual(t("dialog.metrics.vault_title"), Shown[2])
		AssertEqual(2, Shown[3], "a warning")
		AssertEqual(2, Armed.Length, "the stored rows are sealed, soon and once")
		AssertEqual("KL_Mig_SyncToPosture -1", Armed[1].Name . " " . Armed[2])
		AssertTrue(KLMigration.syncPending)
	} finally {
		_NotifierDisplaySink := SavedSink, KLMigration.timer_fn := SavedTimer
		KLMigration.syncPending := SavedPending, KLMigration.paused := SavedPaused
	}
}
Test("Vault keeper: a new vault seals the stored rows and asks for its code to be noted (vault-keeper-effects)",
	VaultHome_Run.Bind(_KLVK_Defaults))

_KLVK_RefuseOnce(Home) {
	_KL_VaultKeeper_Refuse("store-corrupt")
	_KLVK_ForgetLastLine()
	_KL_VaultKeeper_Refuse("store-corrupt")
	AssertEqual(1, _KLVK_Refusals(Home), "one reason is logged once")
	_KL_VaultKeeper_Refuse("write-failed")
	AssertEqual(2, _KLVK_Refusals(Home))
	AssertEqual(1, JournalHome_Logged(Home, "once it is (write-failed)."))
	_KLVK_Watch()
	_KL_VaultKeeper_Opened()
	_KLVK_ForgetLastLine()
	_KL_VaultKeeper_Refuse("write-failed")
	AssertEqual(3, _KLVK_Refusals(Home), "and again after the vault was open")
}

; The logger's own memory of the last line must not answer for the keeper's.
_KLVK_ForgetLastLine() {
	global _LOGGER_DEDUP_KEY
	_LOGGER_DEDUP_KEY := ""
}
Test("Vault keeper: a reason is logged once until the vault opens (vault-keeper-refusal)",
	VaultHome_Run.Bind(_KLVK_RefuseOnce))





; ================================
; ================================
; ======= 3/ Create, retry =======
; ================================
; ================================

_KLVK_CreateRefused(Home) {
	Seen := _KLVK_Watch(), Reason := "stale"
	KL_Vault_Load()
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	AssertFalse(KL_VaultKeeper_Create(&Reason))
	AssertEqual("store-corrupt", Reason)
	AssertEqual(1, _KLVK_Refusals(Home))
	AssertEqual("0 0", Seen.Opened . " " . Seen.Reminded, "nothing is sealed and nobody is told of a code")
	FileDelete(KL_VAULT_DeviceKeyPath)
	AssertTrue(KL_VaultKeeper_Create(&Reason))
	AssertEqual("1 1", Seen.Opened . " " . Seen.Reminded)
	KL_VaultKeeper_Tick()
	AssertEqual(1, Seen.Reminded, "the reminder of the creation is the only one")
}
Test("Vault keeper: a refused creation tells nobody of a code (vault-keeper-create)", VaultHome_Run.Bind(_KLVK_CreateRefused))

_KLVK_Retry(Home) {
	Seen := _KLVK_Watch()
	KL_Vault_Load()
	KL_VaultKeeper_Retry()
	AssertEqual("unlocked 1", KL_VAULT_State . " " . Seen.Opened, "an absent vault is created")
	Good := VaultHome_Text(KL_VAULT_DeviceKeyPath)
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	KL_VaultKeeper_Retry()
	AssertEqual("unlocked 1", KL_VAULT_State . " " . Seen.Opened, "an open vault is not read again")
	AssertEqual("locked", KL_Vault_Load())
	KL_VaultKeeper_Retry()
	AssertEqual("locked 1", KL_VAULT_State . " " . Seen.Opened)
	AssertEqual(1, JournalHome_Logged(Home, "once it is (store-corrupt)."))
	VaultHome_Put(KL_VAULT_DeviceKeyPath, Good)
	_KL_Vault_Lock("needs-recovery")
	KL_VaultKeeper_Retry()
	AssertEqual("locked 1", KL_VAULT_State . " " . Seen.Opened, "a code that only a person has is waited for")
	_KL_Vault_Lock("store-corrupt")
	KL_VaultKeeper_Retry()
	AssertEqual("unlocked 2", KL_VAULT_State . " " . Seen.Opened, "what was recorded meanwhile is sealed")
	AssertEqual("", KLVaultKeeper.refused)
	AssertEqual(1, Seen.Reminded, "a vault that opens again has no new code")
}
Test("Vault keeper: a person's retry creates, opens or waits (vault-keeper-retry)", VaultHome_Run.Bind(_KLVK_Retry))





; ============================
; ============================
; ======= 4/ The timer =======
; ============================
; ============================

_KLVK_TickQuiet(Home) {
	Seen := _KLVK_Watch()
	KL_VaultKeeper_Tick()
	AssertEqual("|0", KL_VAULT_State . "|" . KLVaultKeeper.next_attempt, "a vault that was not read yet is not created")
	KL_Vault_Load()
	Keystats.initialized := false
	KL_VaultKeeper_Tick()
	AssertEqual("absent|0", KL_VAULT_State . "|" . KLVaultKeeper.next_attempt, "nor one without statistics")
	Keystats.initialized := true
	_KL_Vault_Lock("needs-recovery")
	KL_VaultKeeper_Tick()
	AssertEqual("locked|0", KL_VAULT_State . "|" . KLVaultKeeper.next_attempt)
	AssertEqual(1, JournalHome_Logged(Home, "once it is (needs-recovery)."))
	AssertEqual("0 0", Seen.Opened . " " . Seen.Reminded)
}
Test("Vault keeper: the timer waits for the statistics, the first read and a person (vault-keeper-tick)",
	VaultHome_Run.Bind(_KLVK_TickQuiet))

_KLVK_TickInterval(Home) {
	Seen := _KLVK_Watch(), Interval := TimingsGet("keystats", "vault_retry_interval_ms")
	KL_Vault_Load()
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	Seen.Now := 1000
	KL_VaultKeeper_Tick()
	AssertEqual(1000 + Interval, KLVaultKeeper.next_attempt)
	FileDelete(KL_VAULT_DeviceKeyPath)
	Seen.Now := 999 + Interval
	KL_VaultKeeper_Tick()
	AssertEqual("absent", KL_VAULT_State, "not one millisecond before the interval")
	Seen.Now := 1000 + Interval
	KL_VaultKeeper_Tick()
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual(1000 + 2 * Interval, KLVaultKeeper.next_attempt)
}
Test("Vault keeper: the timer tries again at the interval, not before (vault-keeper-tick)",
	VaultHome_Run.Bind(_KLVK_TickInterval))

_KLVK_Clock(Home) {
	KL_Vault_Load()
	KLVaultKeeper.ports := Map("opened", () => 0, "remind", () => 0)
	Keystats.initialized := true
	Before := A_TickCount
	KL_VaultKeeper_Tick()
	Waited := KLVaultKeeper.next_attempt - TimingsGet("keystats", "vault_retry_interval_ms")
	AssertTrue(Waited >= Before && Waited <= A_TickCount, "the interval counts from now")
}
Test("Vault keeper: the interval counts from the system's clock (vault-keeper-tick)", VaultHome_Run.Bind(_KLVK_Clock))





; ===========================
; ===========================
; ======= 5/ The note =======
; ===========================
; ===========================

_KLVK_Note(Home) {
	global KL_VAULT_NotedPath
	Seen := _KLVK_Watch()
	AssertFalse(KL_VaultKeeper_IsNoted())
	AssertFalse(KL_VaultKeeper_Note(), "a vault that is not open has no code to note")
	AssertFalse(FileExist(KL_VAULT_NotedPath))
	KL_Vault_Load()
	KL_Vault_Create()
	AssertFalse(KL_VaultKeeper_IsNoted())
	Path := KL_VAULT_NotedPath
	KL_VAULT_NotedPath := Home.Root . "\missing\noted"
	AssertFalse(KL_VaultKeeper_Note())
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The note about the recovery code could not be written ("))
	AssertFalse(KL_VaultKeeper_IsNoted(), "a mark that is not on disk ends no reminder")
	KL_VAULT_NotedPath := Path
	AssertTrue(KL_VaultKeeper_Note())
	AssertTrue(KL_VaultKeeper_IsNoted())
	AssertEqual(KL_VAULT_FolderId, VaultHome_Text(Path), "the mark names the vault, never its code")
	KL_VaultKeeper_Tick()
	AssertEqual(0, Seen.Reminded, "a noted code is not asked for")
	; After a restart the mark is read from the disk
	KLVaultKeeper.noted := 0
	VaultHome_Put(Path, " " . KL_VAULT_FolderId . "`r`n")
	AssertTrue(KL_VaultKeeper_IsNoted())
	FileDelete(Path)
	AssertTrue(KL_VaultKeeper_IsNoted(), "and once")
	Id := KL_VAULT_FolderId
	_KL_Vault_Lock("needs-recovery")
	AssertFalse(KL_VaultKeeper_IsNoted(), "a locked vault is not said to be noted")
	OpenVault_Attach()
	AssertTrue(KL_VAULT_FolderId != Id)
	AssertFalse(KL_VaultKeeper_IsNoted(), "the mark of one vault says nothing of another")
}
Test("Vault keeper: only a mark on this device ends the reminder (vault-keeper-note)", VaultHome_Run.Bind(_KLVK_Note))

_KLVK_RemindOnce(Home) {
	global KL_VAULT_NotedPath
	Seen := _KLVK_Watch()
	OpenVault_Attach()
	Path := KL_VAULT_NotedPath, KL_VAULT_NotedPath := Home.Root . "\missing\noted"
	KL_VaultKeeper_Tick()
	KL_VaultKeeper_Tick()
	AssertEqual("1 0", Seen.Reminded . " " . Seen.Opened, "a mark that cannot be written repeats nothing before the next start")
	KL_VAULT_NotedPath := Path, KLVaultKeeper.noted := 0
	KL_VaultKeeper_Tick()
	AssertEqual("2 told:" . KL_VAULT_FolderId, Seen.Reminded . " " . VaultHome_Text(Path))
	KLVaultKeeper.noted := 0
	KL_VaultKeeper_Tick()
	AssertEqual(2, Seen.Reminded, "a restart does not nag")
	AssertFalse(KL_VaultKeeper_IsNoted(), "told is not noted: the menu goes on saying it")
	AssertEqual(0, KLVaultKeeper.next_attempt, "an open vault is not tried again")
	Key := Buffer(KL_VAULT_KEY_BYTES, 0xAB)
	_KL_Vault_Unlock(Key, _KL_Vault_NewFile(KL_Vault_KeyId(Key)))
	KL_VaultKeeper_Tick()
	AssertEqual(3, Seen.Reminded, "another vault has another code")
}
Test("Vault keeper: a person is told once for each vault of a code to note (vault-keeper-note)",
	VaultHome_Run.Bind(_KLVK_RemindOnce))
