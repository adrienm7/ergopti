; tests/unit/metrics/engine/privacy/test_held_transfer_file.ahk

; ==============================================================================
; MODULE: Held Transfer File Tests
; DESCRIPTION:
; Opening a backup that another program holds says the file cannot be read, and a remembered copy folder without a date is no damaged one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk

_KHT_Held(Home) {
	Path := Home.Root . "\mine.backup"
	VaultHome_Put(Path, BACKUP_FAMILY . BACKUP_VERSION . "`n")
	Lock := FileOpen(Path, "r-rwd"), Reason := ""
	try Opened := Backup_Open(Path, "a password", &Reason)
	finally Lock.Close()
	AssertEqual("", Opened)
	AssertEqual("unreadable", Reason)
}
Test("Backup file: a file another program holds is refused with its reason (held-transfer-file)",
	VaultHome_Run.Bind(_KHT_Held))

_KHT_FolderAlone(Home) {
	VaultHome_Put(_KL_Backup_StatePath(), '{"name":"a.backup","folder":"C:\\copies"}')
	State := _KL_Backup_State()
	AssertEqual("C:\copies", State["folder"])
	AssertEqual(0, State["copied_at"])
	for Line in Home.Lines
		AssertFalse(InStr(Line, "copy folder"), "a folder nothing was copied to yet is not damage")
}
Test("Daily copy: a folder nothing was copied to yet is no warning (held-transfer-file)",
	VaultHome_Run.Bind(_KHT_FolderAlone))
