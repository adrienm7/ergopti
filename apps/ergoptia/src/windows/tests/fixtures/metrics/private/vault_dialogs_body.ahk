; tests/fixtures/metrics/private/vault_dialogs_body.ahk

; ==============================================================================
; MODULE: Vault Dialogs Child
; DESCRIPTION:
; What the vault rows ask Windows for when they choose a file or a folder, with
; the system's dialogs written down and answered by the case.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk

global KL_TRANSFER_EXTENSION := "transfer"

t(Key) => Key
Ui_FileSelect(Options, RootDir, Title, Filter) => Called("file", Options, RootDir, Title, Filter)
Ui_DirSelect(RootDir, Options, Prompt, Title, OwnerHwnd) => Called("folder", "<" . RootDir . ">", Options, "<" . Prompt . ">", Title, OwnerHwnd)

#Include ../../../../metrics/ui/menu/vault.ahk

global FILTER := "dialog.metrics.transfer_file (*.transfer)"

; S asks where to save, 16 asks before a file is replaced.
Case_Save() {
	Child.answers["file"] := "C:\chosen"
	Same("C:\chosen", _KL_VaultMenu_Port("choose_save", "A title", "statistics"))
	Same("file S16 " . A_MyDocuments . "\statistics A title " . FILTER, Calls(), "named in the documents, and no file is replaced unasked")
}

; 1 and 2: the file and its folder must exist.
Case_Open() {
	Child.answers["file"] := ""
	Same("", _KL_VaultMenu_Port("choose_open", "A title"), "a canceled choice is no path")
	Same("file 3 " . A_MyDocuments . " A title " . FILTER, Calls(), "only a file that is there")
}

; 1 and 2: a folder can be made, and its path typed.
Case_Folder() {
	Child.answers["folder"] := "D:\cloud"
	Same("D:\cloud", _KL_VaultMenu_Port("choose_folder", "A title"))
	Same("folder <> 3 <> A title 0", Calls(), "from any place, with its title alone")
}

Child_RunCases(() => 0, Case_Save, Case_Open, Case_Folder)
