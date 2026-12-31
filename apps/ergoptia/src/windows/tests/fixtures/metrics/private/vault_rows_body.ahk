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

t(Key) => Key == "dialog.backup.saved" ? "saved in {file}" : Key == "dialog.backup.restored" ? "{words} words" : Key == "dialog.backup.kept_in" ? "kept in {folder}" : Key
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
	for Port in ["confirm", "show_code", "copy", "ask", "inform", "refuse", "choose_save", "choose_open", "choose_folder", "changed", "opened", "busy"]
		Ports[Port] := Called.Bind(Port)
	Ports["ask_secret"] := (Title, Question) => (Called("ask_secret"), Child.answers["secrets"].RemoveAt(1))
	Ports["choose"] := (Title, Body, Yes, No, OnAnswer) => (Called("choose", Yes, No), Child.lastBody := Body, OnAnswer.Call(Child.answers.Get("yes", true)))
	Ports["choose_among"] := (Title, Body, Choices, Cancel, OnAnswer) =>
		(Called("choose_among", Body, Choices[1], Choices[2], Cancel), OnAnswer.Call(Child.answers.Get("among", 0)))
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

global PASSWORD := "a long password", TITLE := "dialog.backup.save_title", BRING := "dialog.backup.restore_title"

Case_FromOneToAnother() {
	Path := HOME . "\out.backup"
	Folder := AtMenu("old", Map("choose_save", Path, "secrets", [PASSWORD, PASSWORD]))
	Device(Folder, "own", "-- own`n"), Device(Folder, "second", "-- second`n")
	KL_Vault_Create()
	Same(true, BackupMenu_Save())
	Text := Calls()
	Same(1, InStr(Text, "ask_secret, ask_secret, enter, leave, choose dialog.backup.with_statistics dialog.backup.without_statistics, journal, choose_save " . TITLE . " " . StrLower(Identifiers.App.NAME) . "-"), Text)
	Same("inform " . TITLE . " saved in " . Path, SubStr(Text, InStr(Text, "inform")))
	Same(BACKUP_FAMILY, SubStr(FileRead(Path, "CP28591"), 1, StrLen(BACKUP_FAMILY)))

	Folder := AtMenu("new", Map("choose_open", Path, "secrets", [PASSWORD]))
	Device(Folder, "second", "-- already here`n")
	Same(true, BackupMenu_Restore())
	Text := Calls()
	Same(1, InStr(Text, "choose_open " . BRING . ", ask_secret, choose " . BRING . " common.cancel, busy "), Text)
	Same(true, InStr(Child.lastBody, "dialog.backup.has_words`n• dialog.backup.has_statistics`n`ndialog.backup.replaces") > 0)
	Same("inform " . BRING . " 7 words`n`nkept in D:\kept, reload", SubStr(Text, InStr(Text, "inform")), "it starts again once the message is read")
	Same("-- own`n -- already here`n", Read(Folder . "\by_device\own\data.sql") . " " . Read(Folder . "\by_device\second\data.sql"))
	Child.answers["secrets"] := [PASSWORD], Child.answers["reload"] := 0
	BackupMenu_Restore()
	Text := Calls()
	Same("reload, refuse " . BRING . " dialog.backup.restart_failed", SubStr(Text, InStr(Text, "reload")))
	; The code of the file comes only when the person says so
	CODE := "dialog.backup.asks_code", KEYS := "dialog.backup.asks_launchers", MORE := "`n`ndialog.backup.also_launchers"
	for Row in [[0, "", true, 0, CODE], [1, "code:0", true, 3, CODE . MORE], [2, "code:1", false, 2, KEYS]] {
		Child.answers["code"] := Map("code", Row[3], "elsewhere", [], "launchers", Row[4])
		Child.answers["secrets"] := [PASSWORD], Child.answers["among"] := Row[1]
		BackupMenu_Restore()
		Text := Calls(), Settings := InStr(Text, "settings to")
		Same(true, InStr(Text, "choose_among " . Row[5] . " dialog.backup.without_code dialog.backup.with_code common.cancel") > 0, Text)
		Same(Row[2] != "", Settings > 0 && InStr(Text, Row[2]) > 0, Text)
	}
}

Case_SaveRefused() {
	Path := HOME . "\out.backup"
	Folder := AtMenu("own", Map("choose_save", Path))
	Device(Folder, "own", "-- own`n")
	Refused(Secrets, Sentence, Yes := true) {
		Child.answers["secrets"] := Secrets, Child.answers["yes"] := Yes
		BackupMenu_Save()
		Text := Calls()
		Same("refuse " . TITLE . " " . Sentence, SubStr(Text, InStr(Text, "refuse")))
		Same("no file", Read(Path))
	}
	Child.answers["words ready"] := false
	Refused([], "dialog.backup.words_not_ready")
	Child.answers["words ready"] := true
	Refused(["short"], "dialog.backup.short_password")
	Refused([PASSWORD, "another password"], "dialog.backup.mismatch")
	Refused([PASSWORD, PASSWORD], "dialog.metrics.vault_unavailable")
	KL_Vault_Create()
	Child.answers["marker"] := ""
	Refused([PASSWORD, PASSWORD], "dialog.metrics.vault_sealing")
	Child.answers.Delete("marker"), Child.answers["journal"] := 0
	Refused([PASSWORD, PASSWORD], "dialog.backup.save_failed")
	Child.answers.Delete("journal"), Child.answers["tar"] := 2
	Refused([PASSWORD, PASSWORD], "dialog.backup.save_failed")
	Child.answers.Delete("tar")
	for Secrets in [[""], [PASSWORD, ""]] {
		Child.answers["secrets"] := Secrets
		Same(false, BackupMenu_Save())
		Same(true, !InStr(Calls(), "refuse"), "a closed question is no mistake")
	}
	Child.answers["secrets"] := [PASSWORD, PASSWORD], Child.answers["yes"] := false
	Same(true, BackupMenu_Save(), "without the statistics nothing keeps the rest from leaving")
	Same("0", Backup_Open(Path, PASSWORD)["note"]["computers"] . "")
	Same(0, InStr(Logs(), PASSWORD), "no password is ever logged")
}

Case_RestoreRefused() {
	Path := HOME . "\out.backup"
	Folder := AtMenu("old", Map("choose_save", Path, "secrets", [PASSWORD, PASSWORD]))
	Device(Folder, "own", "-- own`n"), KL_Vault_Create(), BackupMenu_Save()
	Folder := AtMenu("new", Map("choose_open", Path, "secrets", ["another"]))
	Refused(Sentence) {
		Same(false, BackupMenu_Restore() && !InStr(Child.calls[-1], "refuse"))
		Text := Calls()
		Same("refuse " . BRING . " " . Sentence, SubStr(Text, InStr(Text, "refuse")))
		Same("", Below(Folder), "nothing came in")
	}
	Refused("dialog.backup.wrong_secret")
	Child.answers["secrets"] := [PASSWORD], Child.answers["tar"] := 2
	Refused("dialog.backup.restore_failed")
	Child.answers.Delete("tar"), Child.answers["yes"] := false, Child.answers["secrets"] := [PASSWORD]
	Same(true, BackupMenu_Restore())
	Same("", Below(Folder), "a refused question changes nothing")
	Child.answers["words ready"] := false
	Refused("dialog.backup.words_not_ready")
}

Case_OpenedHere() {
	AtMenu("one"), Code := KL_Vault_Create()
	; The same folder, synced to a computer that has no key for it
	_KL_Vault_Lock("needs-recovery")
	Child.answers["ask"] := Code
	Same(true, KL_VaultMenu_AnswerNotice())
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

Case_Copy() {
	Folder := AtMenu("own", Map("choose_folder", HOME . "\copy", "noted", true))
	Device(Folder, "own", "-- own`n"), DirCreate(HOME . "\copy"), KL_Vault_Create()
	Name := "dialog.backup.copy_title"
	Same(true, BackupMenu_KeepCopy())
	Text := Calls()
	Same("choose_folder " . Name, SubStr(Text, 1, 14 + StrLen(Name)))
	Same("changed, inform " . Name . " dialog.backup.copied", SubStr(Text, InStr(Text, "changed")))
	Same(_KL_Backup_State()["name"], Below(HOME . "\copy"))
	Same(false, BackupMenu_OfferCopy(), "who has a copy is offered none")
	Child.answers["yes"] := false
	BackupMenu_KeepCopy()
	Same(HOME . "\copy", KL_Backup_Folder())
	Child.answers["yes"] := true
	BackupMenu_KeepCopy()
	Same("choose dialog.backup.stop common.cancel, choose dialog.backup.stop common.cancel, changed", Calls())
	Same("", KL_Backup_Folder())
	Child.answers["yes"] := false
	Same(true, BackupMenu_OfferCopy())
	Same(false, BackupMenu_OfferCopy(), "offered once")
	Same("choose dialog.backup.choose_folder dialog.backup.no_thanks", Calls())
	Child.answers["choose_folder"] := HOME . "\missing"
	BackupMenu_KeepCopy()
	Text := Calls()
	Same("refuse " . Name . " dialog.metrics.backup_failed", SubStr(Text, InStr(Text, "refuse")))
	DirCreate(HOME . "\missing"), Child.answers["marker"] := "", KL_Backup_Stop()
	BackupMenu_KeepCopy()
	Text := Calls()
	Same("refuse " . Name . " dialog.metrics.vault_sealing", SubStr(Text, InStr(Text, "refuse")))
}

Case_Sizes() {
	Same("dialog.backup.size_mb dialog.backup.size_gb", _BackupMenu_Size(1) . " " . _BackupMenu_Size(1024 ** 3))
}

Case_Dialogs() {
	KLVaultMenu.Defaults()["show_code"].Call("title", "the code", "Copy", () => 0, () => 0)
	Same("typed", KLVaultMenu.Defaults()["ask"].Call("title", "question"))
	Same("question title the code common.close Copy, input question title w440 h140", Calls(), "a box wide enough for a code")
}

Child_RunCases(Reset, Case_FromOneToAnother, Case_SaveRefused, Case_RestoreRefused, Case_OpenedHere, Case_Notice, Case_Copy, Case_Sizes, Case_Dialogs)
