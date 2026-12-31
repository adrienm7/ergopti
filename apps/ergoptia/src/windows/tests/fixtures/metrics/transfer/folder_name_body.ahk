; tests/fixtures/metrics/transfer/folder_name_body.ahk

; ==============================================================================
; MODULE: Statistics Transfer Folder Name Child
; DESCRIPTION:
; The chosen name already belongs to a folder: no file can take it, and the person
; must not be told that their statistics were written.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transfer_doubles.ahk

; An open vault, one device, and folders of the destination's names.
Taken(Names*) {
	Folder := Computer("own")
	Device(Folder, "a", "-- a`n")
	KL_Vault_Create()
	for Name in Names
		DirCreate(HOME . "\" . Name)
	Logs()
	return Folder
}

; "computers reason" of a backup saved at Path.
Saved(Folder, Path) {
	Result := Backup_Save(Folder, Map("path", Path, "password", "a long password", "statistics", true), BackupDriver(), &Reason)
	return (Result is Map ? Result["computers"] : "") . " " . Reason
}

Case_SaveOntoFolder() {
	Path := HOME . "\out.backup", Folder := Taken("out.backup")
	Same(" failed", Saved(Folder, Path), "a backup without its file is no success")
	Same("error Keystats Backup refused (failed): '" . Path . "' is a folder.", Logs())
	Same("", Below(Path), "nothing goes into the folder")
	Same("no file", Read(Path . ".part"))
	Same("", Below(HOME . "\local"), "the work folder is gone")
	DirDelete(Path)
	Same("1 ", Saved(Folder, Path), "the name is free again")
	Same(BACKUP_FAMILY, SubStr(FileRead(Path, "CP28591"), 1, StrLen(BACKUP_FAMILY)))
}

; The unfinished file's own name can be a folder's too: that folder stays as it is.
Case_SaveOntoPartFolder() {
	Path := HOME . "\out.backup", Folder := Taken("out.backup.part")
	FileAppend("mine", Path . ".part\kept")
	Same(" failed", Saved(Folder, Path))
	Same("kept", Below(Path . ".part"))
	Same("no file", Read(Path))
}

Case_CopyOntoFolder() {
	Folder := Taken("copy")
	KL_Backup_SetFolder(HOME . "\copy")
	Name := HOME . "\copy\" . _KL_Backup_State()["name"]
	DirCreate(Name)
	Same("copy-failed:failed ", KL_Backup_Now(Folder)["reason"] . " " . Below(HOME . "\copy"), "nothing goes into the folder")
	DirDelete(Name), DirCreate(Name . ".part")
	Same("copy-failed:failed D", KL_Backup_Now(Folder)["reason"] . " " . FileExist(Name . ".part"))
}

Child_RunCases(Reset, Case_SaveOntoFolder, Case_SaveOntoPartFolder, Case_CopyOntoFolder)
