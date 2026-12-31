; metrics/ui/menu/vault.ahk

; ==============================================================================
; MODULE: Tray Menu / Metrics Vault Rows
; DESCRIPTION:
; What the vault rows of the Metrics submenu do: say what is still to be done for
; the vault, and show a new recovery code. The backup file has its own commands
; (settings/engine/backup/backup_commands.ahk), which open the same dialogs. The
; mirror of common/metrics/engine/view/vault_commands.lua, which macOS and Linux run.
;
; FEATURES & RATIONALE:
; 1. The recovery code goes from the keyring to one dialog. It is never logged,
;    and it reaches the clipboard only when its « Copy the code » button is
;    pressed, marked for the clipboard history and the cloud clipboard to skip.
; 2. A refusal is shown as a translated sentence and its reason logged: the
;    reasons are codes, and an English code is no message.
; 3. The copy each day opens with that code alone: it is offered once the code is
;    noted, and a person who asks for the copy gets a code first.
; ==============================================================================

#Requires AutoHotkey v2.0

; The dialogs of the rows; a test replaces them.
class KLVaultMenu {
	static ports := ""

	static Defaults() {
		return Map(
			"confirm", (Title, Body) => Ui_MsgBox(Body, Title, "OKCancel Icon? Default2") == "OK",
			"show_code", _KL_VaultMenu_ShowCode,
			"copy", (Text) => CB_WriteTextWithReceipt(Text),
			"ask", _KL_VaultMenu_Ask,
			"inform", (Title, Body) => Ui_MsgBox(Body, Title, "Iconi"),
			"refuse", (Title, Body) => Ui_MsgBox(Body, Title, "Icon!"),
			"ask_secret", _KL_VaultMenu_AskSecret,
			"choose", (Title, Body, Yes, No, OnAnswer) =>
				ChoiceQuestion_AskAmong(Title, Body, [Yes, No], (Label) => OnAnswer.Call(Label == Yes)),
			; OnAnswer receives 1 or 2, or 0 for neither; the first is the default
			"choose_among", (Title, Body, Choices, Cancel, OnAnswer) =>
				ChoiceQuestion_AskAmong(Title, Body, [Choices[1], Choices[2], Cancel],
					(Label) => OnAnswer.Call(Label == Choices[1] ? 1 : Label == Choices[2] ? 2 : 0)),
			"busy", (Title, Body) => NotifierSend(Body, Map("title", Title, "level", "info")),
			"choose_save", (Title, Name) => Ui_FileSelect("S16", A_MyDocuments . "\" . Name, Title, _KL_VaultMenu_Filter(Title)),
			"choose_open", (Title) => Ui_FileSelect(3, A_MyDocuments, Title, _KL_VaultMenu_Filter(Title)),
			"choose_folder", (Title) => Ui_DirSelect("", 3, "", Title, 0),
			"changed", () => RebuildTrayMenu(),
			"opened", () => KL_Mig_RequestPostureSync(1))
	}
}

; Runs one of the module's dialogs.
KL_VaultMenu_Port(Name, Args*) {
	Ports := KLVaultMenu.ports is Map ? KLVaultMenu.ports : KLVaultMenu.Defaults()
	return Ports[Name].Call(Args*)
}

_KL_VaultMenu_Filter(Title) {
	return Title . " (*." . BACKUP_EXTENSION . ")"
}

; Shows the code in a question that waits for no one: the menu's thread goes on.
_KL_VaultMenu_ShowCode(Title, Body, CopyLabel, OnCopy, OnClosed) {
	ChoiceQuestion_AskAmong(Title, Body, [t("common.close"), CopyLabel],
		_KL_VaultMenu_CodeAnswered.Bind(CopyLabel, OnCopy, OnClosed))
}

_KL_VaultMenu_CodeAnswered(CopyLabel, OnCopy, OnClosed, Label) {
	if Label == CopyLabel
		OnCopy.Call()
	OnClosed.Call()
}

; @returns {String} The typed text, "" when cancelled.
_KL_VaultMenu_Ask(Title, Question) {
	Answer := Ui_InputBox(Question, Title, "w440 h140")
	return Answer.Result == "OK" ? Answer.Value : ""
}

; The same, masked. The first question says what a backup holds: its window is tall enough.
_KL_VaultMenu_AskSecret(Title, Question) {
	Height := InStr(Question, "`n") ? 380 : 140
	Answer := Ui_InputBox(Question, Title, "w440 h" . Height . " Password")
	return Answer.Result == "OK" ? Answer.Value : ""
}

; A translated sentence with its {1} filled.
_KL_VaultMenu_Text(Name, First := "") {
	return StrReplace(t("dialog.metrics." . Name), "{1}", First)
}

; Logs a refusal's code and shows its sentence.
_KL_VaultMenu_Refuse(Reason, Fallback) {
	static SENTENCES := Map("malformed", "vault_code_typo", "check-mismatch", "vault_code_typo",
		"wrong-code", "vault_code_wrong")
	LoggerWarn("Keystats", "Metrics vault command refused: {1}.", Reason)
	KL_VaultMenu_Port("refuse", _KL_VaultMenu_Text("vault_title"),
		_KL_VaultMenu_Text(SENTENCES.Get(Reason, Fallback)))
	KL_VaultMenu_Port("changed")
	return false
}

; Whether the keyring can serve a command; false once the refusal is shown.
_KL_VaultMenu_Usable() {
	if KL_VAULT_State == "unlocked" || KL_VAULT_State == "absent"
		return true
	return _KL_VaultMenu_Refuse("locked: " . KL_VAULT_LockedReason,
		KL_VAULT_LockedReason == "needs-recovery" ? "vault_needs_code" : "vault_unavailable")
}

; Shows a code once, then asks whether it was noted.
; @param OnReady {Func|String} What follows; without one the copy each day is offered.
_KL_VaultMenu_Reveal(Code, OnReady) {
	KL_VaultMenu_Port("show_code", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_code", Code),
		_KL_VaultMenu_Text("vault_copy_code"), _KL_VaultMenu_Copy.Bind(Code), _KL_VaultMenu_AskNoted.Bind(OnReady))
	return true
}

; The reminder stays until a person says that the code is noted.
_KL_VaultMenu_AskNoted(OnReady) {
	Noted := KL_VaultMenu_Port("confirm", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_ask_noted"))
	if Noted
		KL_VaultKeeper_Note()
	KL_VaultMenu_Port("changed")
	if HasMethod(OnReady, "Call")
		OnReady.Call()
	else if Noted
		BackupMenu_OfferCopy()
}

_KL_VaultMenu_Copy(Code) {
	if !KL_VaultMenu_Port("copy", Code)
		LoggerError("Keystats", "The recovery code could not be put on the clipboard.")
}

; Creates the vault and shows its code.
_KL_VaultMenu_Create(OnReady := "") {
	if !KL_VaultKeeper_Create(&Reason)
		return _KL_VaultMenu_Refuse(Reason, KL_Enc_IsSealing() ? "vault_former" : "vault_clear")
	KL_VaultMenu_Port("changed")
	return _KL_VaultMenu_RevealNew(OnReady)
}

; Replaces the recovery code and shows the new one.
_KL_VaultMenu_RevealNew(OnReady := "") {
	Code := KL_Vault_RenewRecovery(&Reason)
	return Code == "" ? _KL_VaultMenu_Refuse(Reason, "vault_unavailable") : _KL_VaultMenu_Reveal(Code, OnReady)
}

; Whether this device's metrics have no vault yet.
KL_VaultMenu_Absent() {
	return KL_VAULT_State == "" || KL_VAULT_State == "absent"
}

; What is still to be done for the vault: "code" to note its recovery code,
; "recovery" to type it here, "clear" or "former" when the vault cannot open, or "".
KL_VaultMenu_Notice() {
	if KL_VAULT_State == "unlocked"
		return KL_VaultKeeper_IsNoted() ? "" : "code"
	return KL_VAULT_LockedReason == "needs-recovery" ? "recovery" : _KL_VaultMenu_Unsealed()
}

; What becomes of the statistics while the vault is not open: "former" when they are
; sealed under the former key, "clear" otherwise.
_KL_VaultMenu_Unsealed() {
	return KL_Enc_IsSealing() ? "former" : "clear"
}

; List provider: the row of that notice, or none.
KL_VaultMenu_NoticeRows() {
	Notice := KL_VaultMenu_Notice()
	if Notice == ""
		return []
	Rows := MenuRenderer_TemplateRows("metrics_vault_notice_rows", Map(MenuCommand.VAULT_NOTICE, KL_VaultMenu_AnswerNotice),
		Map("vault_notice_is_code", (*) => Notice == "code", "vault_notice_is_recovery", (*) => Notice == "recovery",
			"vault_notice_is_clear", (*) => Notice == "clear", "vault_notice_is_former", (*) => Notice == "former"), Map())
	return Rows is Array ? Rows : []
}

; What the notice's own row does.
KL_VaultMenu_AnswerNotice(*) {
	Notice := KL_VaultMenu_Notice()
	if Notice == "code"
		return KL_VaultMenu_ShowNewCode()
	if Notice == "recovery"
		return _KL_VaultMenu_Unlock()
	if Notice == ""
		return false
	KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text(Notice == "former" ? "vault_former" : "vault_clear"))
	KL_VaultKeeper_Retry()
	KL_VaultMenu_Port("changed")
	return true
}

; « Show a new recovery code… »
KL_VaultMenu_ShowNewCode(*) {
	if !_KL_VaultMenu_Usable()
		return false
	if KL_VaultMenu_Absent()
		return _KL_VaultMenu_Create()
	; Nobody holds a code that was never noted: replacing it needs no question
	if KL_VaultKeeper_IsNoted()
		&& !KL_VaultMenu_Port("confirm", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_renew"))
		return false
	return _KL_VaultMenu_RevealNew()
}

; Makes sure someone holds a recovery code before what only that code opens.
; @param OnReady {Func} What needs the code.
KL_VaultMenu_WithCode(OnReady) {
	if !_KL_VaultMenu_Usable()
		return false
	if KL_VaultMenu_Absent()
		return _KL_VaultMenu_Create(OnReady)
	if !KL_VaultKeeper_IsNoted()
		return _KL_VaultMenu_RevealNew(OnReady)
	OnReady.Call()
	return true
}

; Opens the vault of a synced folder that this computer has no key for.
_KL_VaultMenu_Unlock() {
	Code := KL_VaultMenu_Port("ask", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_ask_code"))
	if Code == ""
		return false
	if !KL_Vault_UnlockWithRecovery(Code, &Reason)
		return _KL_VaultMenu_Refuse(Reason, "vault_unavailable")
	; Whoever typed the code has it
	KL_VaultKeeper_Note()
	KL_VaultMenu_Port("opened")
	KL_VaultMenu_Port("changed")
	KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_opened"))
	return true
}
