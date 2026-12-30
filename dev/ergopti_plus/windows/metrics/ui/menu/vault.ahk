; metrics/ui/menu/vault.ahk

; ==============================================================================
; MODULE: Tray Menu / Metrics Vault Rows
; DESCRIPTION:
; What the vault rows of the Metrics submenu do: say what is still to be done for
; the vault, show a new recovery code, transfer the statistics to a new
; computer, import them there, and keep a copy in a chosen folder. The mirror of
; _shared/metrics/engine/view/vault_commands.lua, which macOS and Linux run.
;
; FEATURES & RATIONALE:
; 1. The recovery code goes from the keyring to one dialog. It is never logged,
;    and it reaches the clipboard only when its « Copy the code » button is
;    pressed, marked for the clipboard history and the cloud clipboard to skip.
; 2. A refusal is shown as a translated sentence and its reason logged: the
;    reasons are codes, and an English code is no message.
; 3. « Import… » first opens the vault of a synced folder when this computer
;    cannot: the same code, and no file to choose.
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
			"choose_save", (Title, Name) => Ui_FileSelect("S16", A_MyDocuments . "\" . Name, Title, _KL_VaultMenu_Filter()),
			"choose_open", (Title) => Ui_FileSelect(3, A_MyDocuments, Title, _KL_VaultMenu_Filter()),
			"choose_folder", (Title) => Ui_DirSelect("", 3, "", Title, 0),
			"changed", () => RebuildTrayMenu(),
			"opened", () => KL_Mig_RequestPostureSync(1))
	}
}

; Runs one of the module's dialogs.
_KL_VaultMenu_Port(Name, Args*) {
	Ports := KLVaultMenu.ports is Map ? KLVaultMenu.ports : KLVaultMenu.Defaults()
	return Ports[Name].Call(Args*)
}

_KL_VaultMenu_Filter() {
	return t("dialog.metrics.transfer_file") . " (*." . KL_TRANSFER_EXTENSION . ")"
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

; A translated sentence with its {1} and {2} filled.
_KL_VaultMenu_Text(Name, First := "", Second := "") {
	return StrReplace(StrReplace(t("dialog.metrics." . Name), "{1}", First), "{2}", Second)
}

; Logs a refusal's code and shows its sentence.
_KL_VaultMenu_Refuse(Reason, Fallback) {
	static SENTENCES := Map("malformed", "vault_code_typo", "check-mismatch", "vault_code_typo",
		"wrong-code", "vault_code_wrong", "not-a-transfer", "import_not_transfer", "damaged", "import_damaged",
		"nothing-to-transfer", "transfer_empty")
	LoggerWarn("Keystats", "Metrics vault command refused: {1}.", Reason)
	_KL_VaultMenu_Port("refuse", _KL_VaultMenu_Text("vault_title"),
		_KL_VaultMenu_Text(SENTENCES.Get(Reason, Fallback)))
	_KL_VaultMenu_Port("changed")
	return false
}

; Whether the keyring can serve a command; false once the refusal is shown.
_KL_VaultMenu_Usable() {
	if KL_VAULT_State == "unlocked" || KL_VAULT_State == "absent"
		return true
	return _KL_VaultMenu_Refuse("locked: " . KL_VAULT_LockedReason,
		KL_VAULT_LockedReason == "needs-recovery" ? "vault_needs_code" : "vault_unavailable")
}

_KL_VaultMenu_Reveal(Code) {
	_KL_VaultMenu_Port("show_code", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_code", Code),
		_KL_VaultMenu_Text("vault_copy_code"), _KL_VaultMenu_Copy.Bind(Code), _KL_VaultMenu_AskNoted)
	return true
}

; The reminder stays until a person says that the code is noted.
_KL_VaultMenu_AskNoted() {
	if _KL_VaultMenu_Port("confirm", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_ask_noted"))
		KL_VaultKeeper_Note()
	_KL_VaultMenu_Port("changed")
}

_KL_VaultMenu_Copy(Code) {
	if !_KL_VaultMenu_Port("copy", Code)
		LoggerError("Keystats", "The recovery code could not be put on the clipboard.")
}

; Creates the vault and shows its code.
_KL_VaultMenu_Create() {
	if !KL_VaultKeeper_Create(&Reason)
		return _KL_VaultMenu_Refuse(Reason, KL_Enc_IsSealing() ? "vault_former" : "vault_clear")
	_KL_VaultMenu_Port("changed")
	return _KL_VaultMenu_RevealNew()
}

; Replaces the recovery code and shows the new one.
_KL_VaultMenu_RevealNew() {
	Code := KL_Vault_RenewRecovery(&Reason)
	return Code == "" ? _KL_VaultMenu_Refuse(Reason, "vault_unavailable") : _KL_VaultMenu_Reveal(Code)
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
	_KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text(Notice == "former" ? "vault_former" : "vault_clear"))
	KL_VaultKeeper_Retry()
	_KL_VaultMenu_Port("changed")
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
		&& !_KL_VaultMenu_Port("confirm", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_renew"))
		return false
	return _KL_VaultMenu_RevealNew()
}

; « Transfer my statistics to a new computer… »
KL_VaultMenu_Transfer(*) {
	global _ConfigDir
	if !_KL_VaultMenu_Usable()
		return false
	; Without a vault there is no code to open the file with: it is made first,
	; and the rows it seals take a while, so the transfer is asked for again
	if KL_VaultMenu_Absent()
		return _KL_VaultMenu_Create()
	if !KL_Backup_IsSealed()
		return _KL_VaultMenu_Refuse("not-sealed", "vault_sealing")
	Path := _KL_VaultMenu_Port("choose_save", _KL_VaultMenu_Text("transfer_file"),
		"statistics-" . FormatTime(, "yyyy-MM-dd") . "." . KL_TRANSFER_EXTENSION)
	if Path == ""
		return false
	if KL_Transfer_Export(KL_MetricsDirFor(_ConfigDir), Path, &Reason) == ""
		return _KL_VaultMenu_Refuse(Reason, "transfer_failed")
	_KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("transfer_done", Path))
	return true
}

; Opens the vault of a synced folder that this computer has no key for.
_KL_VaultMenu_Unlock() {
	Code := _KL_VaultMenu_Port("ask", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_ask_code"))
	if Code == ""
		return false
	if !KL_Vault_UnlockWithRecovery(Code, &Reason)
		return _KL_VaultMenu_Refuse(Reason, "vault_unavailable")
	; Whoever typed the code has it
	KL_VaultKeeper_Note()
	_KL_VaultMenu_Port("opened")
	_KL_VaultMenu_Port("changed")
	_KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_opened"))
	return true
}

; « Import… »
KL_VaultMenu_Import(*) {
	global _ConfigDir
	if KL_VAULT_State == "locked"
		return KL_VAULT_LockedReason == "needs-recovery" ? _KL_VaultMenu_Unlock()
			: _KL_VaultMenu_Refuse("locked: " . KL_VAULT_LockedReason, "vault_unavailable")
	Path := _KL_VaultMenu_Port("choose_open", _KL_VaultMenu_Text("transfer_file"))
	if Path == ""
		return false
	Code := _KL_VaultMenu_Port("ask", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("vault_ask_code"))
	if Code == ""
		return false
	Opened := KL_Transfer_Open(Path, Code, &Reason)
	if !(Opened is Map)
		return _KL_VaultMenu_Refuse(Reason, "import_failed")
	Result := KL_Transfer_Import(KL_MetricsDirFor(_ConfigDir), Opened, &Reason)
	if !(Result is Map)
		return _KL_VaultMenu_Refuse(Reason, "import_failed")
	_KL_VaultMenu_Port("opened")
	_KL_VaultMenu_Port("changed")
	_KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"),
		_KL_VaultMenu_Text("import_done", Result["added"], Result["kept"]))
	return true
}

; « Keep a copy of my statistics in… »
KL_VaultMenu_Backup(*) {
	global _ConfigDir
	if !_KL_VaultMenu_Usable()
		return false
	if KL_VaultMenu_Absent()
		return _KL_VaultMenu_Create()
	Path := _KL_VaultMenu_Port("choose_folder", _KL_VaultMenu_Text("vault_title"))
	if Path == ""
		return false
	if !KL_Backup_SetFolder(Path)
		return _KL_VaultMenu_Refuse("folder-not-saved", "backup_failed")
	Result := KL_Backup_Now(KL_MetricsDirFor(_ConfigDir), _ConfigDir)
	if !Result["ok"]
		return _KL_VaultMenu_Refuse(Result["reason"],
			Result["reason"] == KL_BACKUP_NOT_SEALED ? "vault_sealing" : "backup_failed")
	_KL_VaultMenu_Port("inform", _KL_VaultMenu_Text("vault_title"), _KL_VaultMenu_Text("backup_done", Result["folder"]))
	return true
}
