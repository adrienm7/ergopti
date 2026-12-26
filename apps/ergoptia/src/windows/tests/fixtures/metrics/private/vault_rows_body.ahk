; tests/fixtures/metrics/private/vault_rows_body.ahk

; ==============================================================================
; MODULE: Metrics Vault Rows Child
; DESCRIPTION:
; What a person reads and gets when statistics leave one computer and arrive on
; another through the menu, with the archive of transfer_doubles.ahk: this way the
; rows run to their end on a computer without the system's tar.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../transfer/transfer_doubles.ahk
#Include ../../../../metrics/ui/menu/vault.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global _ConfigDir := ""

t(Key) => Key == "dialog.metrics.transfer_done" ? "saved in {1}" : Key == "dialog.metrics.import_done" ? "{1} new, {2} kept" : Key
KL_MetricsDirFor(Folder) => Folder . "\metrics"
KL_Enc_IsSealing() => Child.answers.Get("sealing", false)
KL_VaultKeeper_Create(&Reason := "") => (Called("create"), KL_Vault_Create(&Reason) != "")
KL_VaultKeeper_IsNoted() => Child.answers.Get("noted", false)
KL_VaultKeeper_Note() => Called("note")
KL_VaultKeeper_Retry() => Called("retry")
ChoiceQuestion_AskAmong(Title, Body, Labels, OnAnswer) => Called("question", Title, Body, Labels[1], Labels[2])
Ui_InputBox(Question, Title, Options) => (Called("input", Question, Title, Options), {Result: "OK", Value: "typed"})

; Goes to a computer whose menu answers with Answers and records the rest.
AtMenu(Name, Answers := Map()) {
	global _ConfigDir := HOME . "\" . Name
	Folder := Computer(Name), Ports := Map()
	for Port in ["confirm", "show_code", "copy", "ask", "inform", "refuse", "choose_save", "choose_open", "choose_folder", "changed", "opened"]
		Ports[Port] := Called.Bind(Port)
	KLVaultMenu.ports := Ports
	for Port, Answer in Answers
		Child.answers[Port] := Answer
	return Folder
}

; The vault's state, as a start on that computer finds it.
StateIs(State, Reason) {
	global KL_VAULT_State := State, KL_VAULT_LockedReason := Reason
}





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

Case_FromOneToAnother() {
	Path := HOME . "\out.stats"
	Folder := AtMenu("old", Map("choose_save", Path))
	Device(Folder, "own", "-- own`n"), Device(Folder, "second", "-- second`n")
	Code := KL_Vault_Create()
	Same(true, KL_VaultMenu_Transfer())
	Text := Calls()
	Same(1, InStr(Text, "choose_save dialog.metrics.transfer_file statistics-"))
	Same("inform dialog.metrics.vault_title saved in " . Path, SubStr(Text, InStr(Text, "inform")))
	Same(KL_TRANSFER_HEADER, SubStr(FileRead(Path, "CP28591"), 1, StrLen(KL_TRANSFER_HEADER)))

	Folder := AtMenu("new", Map("choose_open", Path, "ask", Code))
	Device(Folder, "second", "-- already here`n")
	Same(true, KL_VaultMenu_Import())
	Text := Calls()
	Same(1, InStr(Text, "choose_open dialog.metrics.transfer_file, ask dialog.metrics.vault_title dialog.metrics.vault_ask_code, "))
	Same("opened, changed, inform dialog.metrics.vault_title 1 new, 1 kept", SubStr(Text, InStr(Text, "opened")))
	Same("-- own`n -- already here`n", Read(Folder . "\by_device\own\data.sql") . " " . Read(Folder . "\by_device\second\data.sql"))
}

Case_ImportRefused() {
	Path := HOME . "\out.stats"
	Folder := AtMenu("old", Map("choose_save", Path))
	Device(Folder, "own", "-- own`n")
	Code := KL_Vault_Create()
	KL_VaultMenu_Transfer()
	Folder := AtMenu("new", Map("choose_open", Path, "ask", Code, "tar", 2))
	Same(false, KL_VaultMenu_Import())
	Text := Calls()
	Same("refuse dialog.metrics.vault_title dialog.metrics.import_failed, changed", SubStr(Text, InStr(Text, "refuse")))
	Same(true, InStr(Logs(), "warn Keystats Metrics vault command refused: failed.") > 0)
	Same("", Below(Folder), "nothing came in")
	StateIs("locked", "not-this-device")
	Same(false, KL_VaultMenu_Import())
	Same("refuse dialog.metrics.vault_title dialog.metrics.vault_unavailable, changed", Calls())
	Same("warn Keystats Metrics vault command refused: locked: not-this-device.", Logs())
}

Case_OpenedHere() {
	AtMenu("one"), Code := KL_Vault_Create()
	; The same folder, synced to a computer that has no key for it
	_KL_Vault_Lock("needs-recovery")
	Child.answers["ask"] := Code
	Same(true, KL_VaultMenu_Import())
	Same("ask dialog.metrics.vault_title dialog.metrics.vault_ask_code, note, opened, changed, "
		. "inform dialog.metrics.vault_title dialog.metrics.vault_opened", Calls())
	Same("unlocked", KL_VAULT_State)
	Child.answers["noted"] := true
	Same(true, KL_VaultMenu_ShowNewCode())
	Child.answers["confirm"] := false
	Same(false, KL_VaultMenu_ShowNewCode())
}

Case_Notice() {
	AtMenu("one")
	StateIs("locked", "damaged")
	for Sealing, Sentence in Map(true, "vault_former", false, "vault_clear") {
		Child.answers["sealing"] := Sealing
		Same(true, KL_VaultMenu_AnswerNotice())
		Same("inform dialog.metrics.vault_title dialog.metrics." . Sentence . ", retry, changed", Calls())
	}
	StateIs("unlocked", ""), Child.answers["noted"] := true
	Same(false, KL_VaultMenu_AnswerNotice())
}

Case_Backup() {
	Folder := AtMenu("own", Map("choose_folder", HOME . "\copy"))
	Device(Folder, "own", "-- own`n"), DirCreate(HOME . "\copy"), KL_Vault_Create()
	Same(true, KL_VaultMenu_Backup())
	Same("choose_folder dialog.metrics.vault_title, enter, leave, inform dialog.metrics.vault_title dialog.metrics.backup_done", Calls())
	Same("metrics\vault.key metrics\by_device\own\data.sql", Below(HOME . "\copy"))
}

Case_Dialogs() {
	KLVaultMenu.Defaults()["show_code"].Call("title", "the code", "Copy", () => 0, () => 0)
	Same("typed", KLVaultMenu.Defaults()["ask"].Call("title", "question"))
	Same("question title the code common.close Copy, input question title w440 h140", Calls(), "a box wide enough for a code")
}

Child_RunCases(Reset, Case_FromOneToAnother, Case_ImportRefused, Case_OpenedHere, Case_Notice, Case_Backup, Case_Dialogs)
