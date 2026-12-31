; tests/unit/metrics/ui/test_vault_rows.ahk

; ==============================================================================
; MODULE: Metrics Vault Rows Tests
; DESCRIPTION:
; What each vault row of the Metrics submenu shows, asks and changes, with
; recorded dialogs: a refusal is always a sentence, the recovery code is in one
; dialog and never in the log, and a canceled question changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_rows.ahk





; The recovery code of the last dialog that showed one.
_KLVW_ShownCode(Seen) {
	RegExMatch(Seen.Args["show_code"][2], "[0-9A-Z]{4}(?:-[0-9A-Z]{4}){8}", &Found)
	return Found[0]
}

_KLVW_LogHolds(Home, Text) {
	return JournalHome_Logged(Home, Text) > 0
}





; ==========================
; ==========================
; ======= 1/ Dialogs =======
; ==========================
; ==========================

; The real dialogs, answered through the message box and input box of the suite.
_KLVW_Defaults(Home, Seen) {
	KLVaultMenu.ports := ""
	Asked := [], Answer := "OK"
	Respond(Text, Title, Options) {
		Asked := [Text, Title, Options]
		return Answer
	}
	TestMsgBoxResponder(Respond)
	try {
		AssertTrue(KL_VaultMenu_Port("confirm", "A title", "A question"))
		AssertEqual("A question", Asked[1])
		AssertContains(Asked[2], "A title")
		AssertContains(Asked[3], "OKCancel")
		AssertContains(Asked[3], "Default2", "Enter alone replaces nothing")
		Answer := "Cancel"
		AssertFalse(KL_VaultMenu_Port("confirm", "A title", "A question"))
		for Name, Icon in Map("inform", "Iconi", "refuse", "Icon!") {
			KL_VaultMenu_Port(Name, "A title", Name)
			AssertEqual(Name . " " . Icon, Asked[1] . " " . Asked[3])
			AssertContains(Asked[2], "A title")
		}
	} finally TestMsgBoxResponder("")
	Reply := {Result: "OK", Value: "typed"}
	TestInputBoxResponder((Prompt, Title, Options, *) => (Asked := [Prompt, Title, Options], Reply))
	try {
		AssertEqual("typed", KL_VaultMenu_Port("ask", "A title", "A question"))
		AssertEqual("A question", Asked[1])
		AssertContains(Asked[2], "A title")
		Reply := {Result: "Cancel", Value: "typed"}
		AssertEqual("", KL_VaultMenu_Port("ask", "A title", "A question"), "a canceled text is no code")
		AssertFalse(InStr(Asked[3], "Password"))
		AssertEqual("", KL_VaultMenu_Port("ask_secret", "A title", "A question"), "nor a password")
		AssertContains(Asked[3], "Password", "what is typed is hidden")
		Reply := {Result: "OK", Value: " kept "}
		AssertEqual(" kept ", KL_VaultMenu_Port("ask_secret", "A title", "A question"))
	} finally TestInputBoxResponder("")
	Armed := [], Timer := KLMigration.timer_fn, Pending := KLMigration.syncPending
	try {
		KLMigration.timer_fn := (Callback, Period) => (Armed.Push(Callback.Name . " " . Period), true)
		KL_VaultMenu_Port("opened")
		AssertEqual("KL_Mig_SyncToPosture -1", Armed[1])
	} finally KLMigration.timer_fn := Timer, KLMigration.syncPending := Pending
	for Name in ["show_code", "copy", "choose", "busy", "choose_save", "choose_open", "choose_folder", "changed"]
		AssertTrue(HasMethod(KLVaultMenu.Defaults()[Name], "Call"), Name)
	AssertEqual("Back up (*." . BACKUP_EXTENSION . ")", _KL_VaultMenu_Filter("Back up"))
}
Test("Vault rows: the dialogs ask what the row asks and read a cancel as one (vault-rows-dialogs)",
	VaultRows_Run.Bind(_KLVW_Defaults))

_KLVW_CodeAnswered(Home, Seen) {
	Order := ""
	Answer(Label) => (Order := "", _KL_VaultMenu_CodeAnswered("Copy", () => Order .= "copy ", () => Order .= "closed", Label), Order)
	AssertEqual("copy closed", Answer("Copy"))
	AssertEqual("closed", Answer("Close"))
	AssertEqual("closed", Answer(""), "a closed window copies nothing")
	AssertEqual("a{3}b", StrReplace(_KL_VaultMenu_Text("missing.a{3}b"), "dialog.metrics.missing."))
	AssertContains(_KL_VaultMenu_Text("vault_code", "one"), "one")
	AssertFalse(RegExMatch(_KL_VaultMenu_Text("vault_code", "one"), "\{\d\}"))
}
Test("Vault rows: the code is copied only by its button (vault-rows-dialogs)", VaultRows_Run.Bind(_KLVW_CodeAnswered))

_KLVW_Refusals(Home, Seen) {
	for Reason, Sentence in Map("malformed", "vault_code_typo", "check-mismatch", "vault_code_typo", "wrong-code", "vault_code_wrong",
		"write-failed", "vault_unavailable") {
		VaultRows_AssertRefused(Seen, _KL_VaultMenu_Refuse(Reason, "vault_unavailable"), Sentence)
		AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] Metrics vault command refused: " . Reason . "."))
	}
}
Test("Vault rows: each refusal has its sentence, its code is for the log (vault-rows-refusal)",
	VaultRows_Run.Bind(_KLVW_Refusals))





; ===========================
; ===========================
; ======= 2/ The code =======
; ===========================
; ===========================

_KLVW_FirstCode(Home, Seen) {
	AssertTrue(KL_VaultMenu_Absent())
	AssertTrue(KL_VaultMenu_ShowNewCode())
	AssertEqual("changed show_code", VaultRows_Take(Seen), "a first code needs no question")
	AssertFalse(KL_VaultMenu_Absent())
	Shown := Seen.Args["show_code"], Code := _KLVW_ShownCode(Seen)
	AssertEqual(VaultRows_Text("vault_title") . "|" . VaultRows_Text("vault_copy_code"), Shown[1] . "|" . Shown[3])
	AssertEqual(StrReplace(VaultRows_Text("vault_code"), "{1}", Code), Shown[2])
	Reason := ""
	AssertTrue(_KL_Vault_Recover(KL_Vault_ParseFile(VaultHome_Text(KL_VAULT_FilePath)), Code, &Reason) is Buffer, "it opens the vault")
	Shown[4].Call()
	AssertEqual("copy", VaultRows_Take(Seen))
	AssertEqual(Code, Seen.Args["copy"][1])
	AssertFalse(_KLVW_LogHolds(Home, "clipboard"))
	Seen.Answers["copy"] := false
	Shown[4].Call()
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] The recovery code could not be put on the clipboard."))
	VaultRows_Take(Seen)
	Seen.Answers["confirm"] := false
	Shown[5].Call()
	AssertEqual("confirm changed", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_title") . "|" . VaultRows_Text("vault_ask_noted"), Seen.Args["confirm"][1] . "|" . Seen.Args["confirm"][2])
	AssertEqual("code", KL_VaultMenu_Notice(), "the reminder stays")
	Seen.Answers["confirm"] := true
	Shown[5].Call()
	AssertEqual("confirm changed choose", VaultRows_Take(Seen), "and the copy each day is offered")
	AssertEqual("", KL_VaultMenu_Notice(), "until a person says it is noted")
	AssertFalse(_KLVW_LogHolds(Home, Code) || _KLVW_LogHolds(Home, SubStr(Code, 1, 9)), "no code is ever logged")
}
Test("Vault rows: a first code is shown, copied when asked, and noted (vault-rows-code)",
	VaultRows_Run.Bind(_KLVW_FirstCode))

_KLVW_Renew(Home, Seen) {
	KL_Vault_Create()
	Whole := VaultHome_Text(KL_VAULT_FilePath)
	AssertTrue(KL_VaultMenu_ShowNewCode())
	AssertEqual("show_code", VaultRows_Take(Seen), "nobody held the code that is replaced")
	AssertTrue(Whole !== VaultHome_Text(KL_VAULT_FilePath))
	KL_VaultKeeper_Note()
	Whole := VaultHome_Text(KL_VAULT_FilePath), Seen.Answers["confirm"] := false
	AssertFalse(KL_VaultMenu_ShowNewCode())
	AssertEqual("confirm", VaultRows_Take(Seen))
	AssertEqual(VaultRows_Text("vault_title") . "|" . VaultRows_Text("vault_renew"), Seen.Args["confirm"][1] . "|" . Seen.Args["confirm"][2])
	AssertEqual(Whole, VaultHome_Text(KL_VAULT_FilePath), "a code somebody holds is not replaced without a yes")
	Seen.Answers["confirm"] := true
	AssertTrue(KL_VaultMenu_ShowNewCode())
	AssertEqual("confirm show_code", VaultRows_Take(Seen))
	AssertTrue(Whole !== VaultHome_Text(KL_VAULT_FilePath))
	FileDelete(KL_VAULT_FilePath), FileDelete(KL_VAULT_CopyPath)
	VaultRows_AssertRefused(Seen, KL_VaultMenu_ShowNewCode(), "vault_unavailable", "confirm ")
}
Test("Vault rows: a noted code is replaced after a question only (vault-rows-code)", VaultRows_Run.Bind(_KLVW_Renew))

_KLVW_CreateRefused(Home, Seen) {
	VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
	Ran := 0, WithCode := () => KL_VaultMenu_WithCode(() => Ran += 1)
	for Row in [KL_VaultMenu_ShowNewCode, WithCode]
		VaultRows_AssertRefused(Seen, Row.Call(), "vault_clear")
	MetricsFilters.never_clear := true
	VaultRows_AssertRefused(Seen, KL_VaultMenu_ShowNewCode(), "vault_former")
	FileDelete(KL_VAULT_DeviceKeyPath)
	_KL_Vault_Lock("absent")
	AssertTrue(WithCode())
	AssertEqual("changed show_code 0", VaultRows_Take(Seen) . " " . Ran, "the vault and its code come first")
	AssertEqual("unlocked", KL_VAULT_State)
	Seen.Args["show_code"][5].Call()
	AssertEqual("confirm changed 1", VaultRows_Take(Seen) . " " . Ran, "then what needs them")
	Seen.Answers["confirm"] := false
	AssertTrue(WithCode())
	Seen.Args["show_code"][5].Call()
	AssertEqual("show_code confirm changed 2", VaultRows_Take(Seen) . " " . Ran, "nobody held the first code")
	KL_VaultKeeper_Note()
	AssertTrue(WithCode())
	AssertEqual(" 3", VaultRows_Take(Seen) . " " . Ran, "a noted code is not shown again")
	_KL_Vault_Lock("needs-recovery")
	VaultRows_AssertRefused(Seen, WithCode(), "vault_needs_code")
	AssertEqual(3, Ran)
}
Test("Vault rows: a row that needs a vault makes it first (vault-rows-code)", VaultRows_Run.Bind(_KLVW_CreateRefused))





; =============================
; =============================
; ======= 3/ The notice =======
; =============================
; =============================

; The label of the notice's row, "none" without one.
_KLVW_NoticeLabel() {
	Rows := KL_VaultMenu_NoticeRows()
	AssertTrue(Rows is Array && Rows.Length <= 1)
	return Rows.Length ? Rows[1]["label"] : "none"
}

_KLVW_Notices(Home, Seen) {
	AssertEqual("clear", KL_VaultMenu_Notice())
	AssertEqual(t("menu.metrics.vault_notice_clear"), _KLVW_NoticeLabel())
	MetricsFilters.never_clear := true
	AssertEqual("former", KL_VaultMenu_Notice())
	AssertEqual(t("menu.metrics.vault_notice_former"), _KLVW_NoticeLabel())
	_KL_Vault_Lock("needs-recovery")
	AssertEqual("recovery", KL_VaultMenu_Notice())
	AssertEqual(t("menu.metrics.vault_notice_recovery"), _KLVW_NoticeLabel())
	_KL_Vault_Lock("store-corrupt")
	AssertEqual("former", KL_VaultMenu_Notice())
	OpenVault_Attach()
	AssertEqual("code", KL_VaultMenu_Notice())
	AssertEqual(t("menu.metrics.vault_notice_code"), _KLVW_NoticeLabel())
	KL_VaultKeeper_Note()
	AssertEqual("", KL_VaultMenu_Notice())
	AssertEqual("none", _KLVW_NoticeLabel())
	OpenVault_Detach()
	AssertTrue(KL_VaultMenu_Absent(), "a vault that was not read yet is not there")
	_KL_Vault_Lock("store-corrupt")
	AssertFalse(KL_VaultMenu_Absent())
}
Test("Vault rows: the notice says the one thing still to do (vault-rows-notice)", VaultRows_Run.Bind(_KLVW_Notices))

_KLVW_AnswerNotice(Home, Seen) {
	for Former in [false, true] {
		_KL_Vault_Lock("needs-another-start")
		VaultHome_Put(KL_VAULT_DeviceKeyPath, "damaged")
		MetricsFilters.never_clear := Former
		AssertTrue(KL_VaultMenu_AnswerNotice())
		AssertEqual("inform changed", VaultRows_Take(Seen))
		AssertEqual(VaultRows_Text("vault_title"), Seen.Args["inform"][1])
		AssertEqual(VaultRows_Text(Former ? "vault_former" : "vault_clear"), Seen.Args["inform"][2])
		FileDelete(KL_VAULT_DeviceKeyPath)
	}
	_KL_Vault_Lock("absent")
	KL_VaultMenu_AnswerNotice()
	AssertEqual("unlocked", KL_VAULT_State, "whoever read it does not wait for the next try")
	VaultRows_Take(Seen)
	AssertTrue(KL_VaultMenu_AnswerNotice())
	AssertEqual("show_code", VaultRows_Take(Seen))
	KL_VaultKeeper_Note()
	AssertFalse(KL_VaultMenu_AnswerNotice(), "there is nothing left to do")
	_KL_Vault_Lock("needs-recovery")
	AssertFalse(KL_VaultMenu_AnswerNotice())
	AssertEqual("ask", VaultRows_Take(Seen))
}
Test("Vault rows: the notice's own row does what it says (vault-rows-notice)", VaultRows_Run.Bind(_KLVW_AnswerNotice))
