; tests/unit/metrics/ui/test_vault_rows_transfer.ahk

; ==============================================================================
; MODULE: Metrics Transfer, Import and Copy Rows Tests
; DESCRIPTION:
; The three rows that move the statistics, with recorded dialogs: each cancel
; stops there, each refusal is told, and a locked vault is opened by its code
; before a file is asked for.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_rows.ahk





; =================================
; =================================
; ======= 1/ A locked vault =======
; =================================
; =================================

_KLVX_Locked(Home, Seen) {
	for Reason, Sentence in Map("needs-recovery", "vault_needs_code", "store-corrupt", "vault_unavailable") {
		_KL_Vault_Lock(Reason)
		for Row in [KL_VaultMenu_ShowNewCode, KL_VaultMenu_Transfer, KL_VaultMenu_Backup] {
			JournalHome_ForgetLines(Home)
			VaultRows_AssertRefused(Seen, Row.Call(), Sentence)
			AssertEqual(1, JournalHome_Logged(Home, "Metrics vault command refused: locked: " . Reason . "."))
		}
	}
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "vault_unavailable")
	_KL_Vault_Lock("needs-recovery")
	AssertFalse(KL_VaultMenu_Import())
	AssertEqual("ask", VaultRows_Take(Seen), "a synced folder asks for its code, not for a file")
}
Test("Transfer rows: a locked vault is told before any file is asked for (vault-rows-locked)",
	VaultRows_Run.Bind(_KLVX_Locked))

_KLVX_Unlock(Home, Seen) {
	Code := KL_Vault_Create(), Id := KL_VAULT_FolderId
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	Seen.Answers["ask"] := "typed"
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "vault_code_typo", "ask ")
	AssertEqual(VaultRows_Text("vault_title") . "|" . VaultRows_Text("vault_ask_code"), Seen.Args["ask"][1] . "|" . Seen.Args["ask"][2])
	Seen.Answers["ask"] := Code
	VaultHome_Block(KL_VAULT_CopyPath)
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "vault_unavailable", "ask ")
	DirDelete(KL_VAULT_CopyPath)
	AssertTrue(KL_VaultMenu_Import())
	AssertEqual("ask opened changed inform", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_title") . "|" . VaultRows_Text("vault_opened"), Seen.Args["inform"][1] . "|" . Seen.Args["inform"][2])
	AssertEqual(Id, KL_VAULT_FolderId)
	AssertTrue(KL_VaultKeeper_IsNoted(), "whoever typed the code has it")
}
Test("Transfer rows: a synced folder opens with its code alone (vault-rows-locked)", VaultRows_Run.Bind(_KLVX_Unlock))





; ===========================
; ===========================
; ======= 2/ Transfer =======
; ===========================
; ===========================

; Says that every stored row is sealed by the open vault.
_KLVX_MarkSealed() {
	DirCreate(Keystats.by_device_dir)
	AssertTrue(KL_Mig_WriteMarker(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId))
}

_KLVX_Transfer(Home, Seen) {
	KL_Vault_Create()
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Transfer(), "vault_sealing")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault command refused: not-sealed."))
	_KLVX_MarkSealed()
	AssertFalse(KL_VaultMenu_Transfer())
	AssertEqual("choose_save", VaultRows_Take(Seen), "a canceled choice ends it")
	AssertEqual(VaultRows_Text("transfer_file"), Seen.Args["choose_save"][1])
	AssertEqual("statistics-" . FormatTime(, "yyyy-MM-dd") . ".metrics-transfer", Seen.Args["choose_save"][2])
	Seen.Answers["choose_save"] := Home.Root . "\file"
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Transfer(), "transfer_empty", "choose_save ")
	Scope := _KL_JournalEnter()
	try VaultRows_AssertRefused(Seen, KL_VaultMenu_Transfer(), "transfer_failed", "choose_save ")
	finally _KL_JournalLeave(Scope)
	AssertFalse(FileExist(Home.Root . "\file"))
}
Test("Transfer rows: nothing leaves before every row is sealed (vault-rows-transfer)", VaultRows_Run.Bind(_KLVX_Transfer))

_KLVX_Import(Home, Seen) {
	AssertFalse(KL_VaultMenu_Import())
	AssertEqual("choose_open", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("transfer_file"), Seen.Args["choose_open"][1])
	Path := Home.Root . "\file", Code := KL_Vault_Create()
	Head := KL_TRANSFER_HEADER . "`n" . KL_Vault_TransferText()
	Password := Format("{:064}", 7)
	VaultHome_Put(Path, Head . "payload:" . KL_Vault_SealText(Password . ":" . Password . ":4") . "`n`nabcd")
	Seen.Answers["choose_open"] := Path
	AssertFalse(KL_VaultMenu_Import())
	AssertEqual("choose_open ask", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_ask_code"), Seen.Args["ask"][2])
	Seen.Answers["ask"] := KL_Vault_RecoveryCode(Buffer(20, 0x33))
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "vault_code_wrong", "choose_open ask ")
	Seen.Answers["ask"] := Code
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "import_damaged", "choose_open ask ")
	VaultHome_Put(Path, "another file")
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "import_not_transfer", "choose_open ask ")
	FileDelete(Path)
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Import(), "import_failed", "choose_open ask ")
}
Test("Transfer rows: an import says what is wrong with the file or the code (vault-rows-transfer)",
	VaultRows_Run.Bind(_KLVX_Import))





; =======================
; =======================
; ======= 3/ Copy =======
; =======================
; =======================

_KLVX_Backup(Home, Seen) {
	KL_Vault_Create()
	AssertFalse(KL_VaultMenu_Backup())
	AssertEqual("choose_folder", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_title"), Seen.Args["choose_folder"][1])
	AssertEqual("", _KL_Backup_State()["folder"])
	Seen.Answers["choose_folder"] := Home.Root . "\cloud"
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Backup(), "vault_sealing", "choose_folder ")
	_KLVX_MarkSealed()
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Backup(), "backup_failed", "choose_folder ")
	DirCreate(Home.Root . "\cloud")
	AssertTrue(KL_VaultMenu_Backup())
	AssertEqual("choose_folder inform", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_title"), Seen.Args["inform"][1])
	AssertEqual(StrReplace(VaultRows_Text("backup_done"), "{1}", Home.Root . "\cloud"), Seen.Args["inform"][2])
	AssertTrue(FileExist(Home.Root . "\cloud\metrics\vault.key") != "")
	VaultHome_Block(Home.Local . KL_BACKUP_STATE_FILE)
	VaultRows_AssertRefused(Seen, KL_VaultMenu_Backup(), "backup_failed", "choose_folder ")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics vault command refused: folder-not-saved."))
}
Test("Transfer rows: a copy is made at once in the folder that was chosen (vault-rows-copy)",
	VaultRows_Run.Bind(_KLVX_Backup))
