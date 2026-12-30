; tests/fixtures/metrics/private/vault_dialogs_body.ahk

; ==============================================================================
; MODULE: Vault Dialogs Child
; DESCRIPTION:
; Which window of the system each row of the vault opens by itself, what is
; written on it and what comes back, with the windows, the clipboard and the menu
; written down.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/ui/menu/vault.ahk

global KL_TRANSFER_EXTENSION := "stats"

t(Key) => "<" . Key . ">"
CB_WriteTextWithReceipt(Text) => Called("clipboard", Text)
RebuildTrayMenu() => Called("menu")
Ui_FileSelect(Options, Folder, Title, Filter) => Called("file", Options, Folder, Title, Filter)
Ui_DirSelect(Folder, Options, Prompt, Title, Owner) => Called("folder", "[" . Folder . "]", Options, "[" . Prompt . "]", Title, Owner)

Reset() {
	KLVaultMenu.ports := ""
}

Case_FileToWrite() {
	Child.answers["file"] := "D:\out.stats"
	Same("D:\out.stats", _KL_VaultMenu_Port("choose_save", "Export", "mine.stats"))
	Same("file S16 " . A_MyDocuments . "\mine.stats Export <dialog.metrics.transfer_file> (*.stats)", Calls(),
		"a file that exists is asked about before it is replaced")
}

Case_FileToRead() {
	Child.answers["file"] := ""
	Same("", _KL_VaultMenu_Port("choose_open", "Import"), "a canceled question names no file")
	Same("file 3 " . A_MyDocuments . " Import <dialog.metrics.transfer_file> (*.stats)", Calls(), "only a file that exists")
}

Case_Folder() {
	Child.answers["folder"] := "D:\cloud"
	Same("D:\cloud", _KL_VaultMenu_Port("choose_folder", "Copy"))
	Same("folder [] 3 [] Copy 0", Calls(), "a new folder can be made there")
}

Case_CopyAndMenu() {
	Child.answers["clipboard"] := false
	Same(false, _KL_VaultMenu_Port("copy", "the code"), "a refused copy is no copy")
	_KL_VaultMenu_Port("changed")
	Same("clipboard the code, menu", Calls())
}

Child_RunCases(Reset, Case_FileToWrite, Case_FileToRead, Case_Folder, Case_CopyAndMenu)
