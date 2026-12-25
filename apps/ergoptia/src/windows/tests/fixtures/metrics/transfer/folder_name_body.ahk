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

Case_ExportOntoFolder() {
	Path := HOME . "\out.stats", Folder := Taken("out.stats"), Reason := ""
	Same("", KL_Transfer_Export(Folder, Path, &Reason), "an export without its file is no success")
	Same("failed", Reason)
	Same("error Keystats Statistics transfer refused (failed): '" . Path . "' is a folder.", Logs())
	Same("", Below(Path), "nothing goes into the folder")
	Same("no file", Read(Path . ".part"))
	Same("", Below(HOME . "\local"), "the work folder is gone")
	DirDelete(Path)
	Same(1, KL_Transfer_Export(Folder, Path, &Reason), "the name is free again")
	Same(KL_TRANSFER_HEADER, SubStr(FileRead(Path, "CP28591"), 1, StrLen(KL_TRANSFER_HEADER)))
}

Case_CopyOntoFolder() {
	Folder := Taken("copy\metrics\by_device\a\data.sql")
	KL_Backup_SetFolder(HOME . "\copy")
	Result := KL_Backup_Now(Folder, HOME . "\own")
	Same("0 copy-failed:metrics/by_device/a/data.sql", Result["ok"] . " " . Result["reason"])
	Same("metrics\vault.key", Below(HOME . "\copy"), "nothing goes into the folder")
}

; The unfinished file's own name can be a folder's too: that folder stays as it is.
Case_ExportOntoPartFolder() {
	Path := HOME . "\out.stats", Folder := Taken("out.stats.part"), Reason := ""
	FileAppend("mine", Path . ".part\kept")
	Same("", KL_Transfer_Export(Folder, Path, &Reason))
	Same("failed", Reason)
	Same("kept", Below(Path . ".part"))
	Same("no file", Read(Path))
}

Case_CopyOntoPartFolder() {
	Name := "copy\metrics\by_device\a\data.sql.part", Folder := Taken(Name)
	KL_Backup_SetFolder(HOME . "\copy")
	Result := KL_Backup_Now(Folder, HOME . "\own")
	Same("0 copy-failed:metrics/by_device/a/data.sql", Result["ok"] . " " . Result["reason"])
	Same("D", FileExist(HOME . "\" . Name))
	Same("metrics\vault.key", Below(HOME . "\copy"))
}

Child_RunCases(Reset, Case_ExportOntoFolder, Case_CopyOntoFolder, Case_ExportOntoPartFolder, Case_CopyOntoPartFolder)
