; tests/support/metrics/vault_rows.ahk

; ==============================================================================
; MODULE: Vault Rows Fixture
; DESCRIPTION:
; Runs a test body on the computer of vault_home.ahk with the dialogs of the vault
; rows recorded and answered: no window opens.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include vault_home.ahk
#Include open_vault.ahk

; Runs Body(Home, Seen) with recorded dialogs. Seen.Calls holds "name" in order,
; Seen.Args the arguments of the last call of each name, Seen.Answers what they answer.
VaultRows_Run(Body) {
	VaultHome_Run(_VaultRows_Body.Bind(Body))
}

_VaultRows_Body(Body, Home) {
	global _ConfigDir
	Saved := {Dir: IsSet(_ConfigDir) ? _ConfigDir : "", Ports: KLVaultMenu.ports}
	Seen := {Calls: [], Args: Map(), Answers: Map("copy", true)}
	Ports := Map()
	for Name in ["confirm", "show_code", "copy", "ask", "inform", "refuse", "choose_save", "choose_open", "choose_folder",
		"changed", "opened", "ask_secret", "choose", "busy"]
		Ports[Name] := _VaultRows_Dialog.Bind(Seen, Name)
	try {
		_ConfigDir := Home.Config . "\"
		KLVaultMenu.ports := Ports
		KLVaultKeeper.ports := Map("opened", () => 0, "remind", () => 0, "now", () => 0)
		KL_Vault_Load()
		Body.Call(Home, Seen)
	} finally _ConfigDir := Saved.Dir, KLVaultMenu.ports := Saved.Ports
}

_VaultRows_Dialog(Seen, Name, Args*) {
	Seen.Calls.Push(Name)
	Seen.Args[Name] := Args
	return Seen.Answers.Get(Name, "")
}

; The dialogs shown since the last call, in order.
VaultRows_Take(Seen) {
	Text := ""
	for Name in Seen.Calls
		Text .= (A_Index > 1 ? " " : "") . Name
	Seen.Calls.Length := 0
	return Text
}

VaultRows_Text(Name) {
	return t("dialog.metrics." . Name)
}

; That a row was refused with this sentence, and that the menu was drawn again.
VaultRows_AssertRefused(Seen, Result, Sentence, Before := "") {
	AssertEqual(false, Result, Sentence)
	AssertEqual(Before . "refuse changed", VaultRows_Take(Seen), Sentence)
	AssertEqual(VaultRows_Text("vault_title"), Seen.Args["refuse"][1])
	AssertEqual(VaultRows_Text(Sentence), Seen.Args["refuse"][2])
}
