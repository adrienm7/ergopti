; tests/unit/metrics/engine/privacy/test_held_transfer_file.ahk

; ==============================================================================
; MODULE: Held Transfer File Tests
; DESCRIPTION:
; Importing statistics from a file another program holds says the file cannot be
; read, and a remembered copy folder without a date is no damaged one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

_KHT_Held(Home) {
	Path := Home.Root . "\statistics.transfer"
	VaultHome_Put(Path, KL_TRANSFER_HEADER . "`n")
	Lock := FileOpen(Path, "r-rwd"), Reason := ""
	try Opened := KL_Transfer_Open(Path, "code", &Reason)
	finally Lock.Close()
	AssertEqual("", Opened)
	AssertEqual("unreadable", Reason)
}
Test("Statistics transfer: a file another program holds is refused with its reason (held-transfer-file)",
	VaultHome_Run.Bind(_KHT_Held))

; A drive that goes away gives fewer bytes than the file had.
_KHT_CutShort(Home) {
	Path := Home.Root . "\statistics.transfer", Reason := ""
	VaultHome_Put(Path, KL_TRANSFER_HEADER . "`n")
	Opened := StandIns_Run([FSReadRange, (*) => Map("ok", false)], () => KL_Transfer_Open(Path, "code", &Reason))
	AssertEqual("", Opened)
	AssertEqual("unreadable", Reason, "it is not called damaged: the file may be whole")
}
Test("Statistics transfer: a file read in part is refused with its reason (held-transfer-file)",
	VaultHome_Run.Bind(_KHT_CutShort))

_KHT_FolderAlone(Home) {
	VaultHome_Put(_KL_Backup_StatePath(), '{"folder":"C:\\copies"}')
	State := _KL_Backup_State()
	AssertEqual("C:\copies", State["folder"])
	AssertEqual(0, State["copied_at"])
	for Line in Home.Lines
		AssertFalse(InStr(Line, "copy folder"), "a folder nothing was copied to yet is not damage")
}
Test("Statistics copy: a folder nothing was copied to yet is no warning (held-transfer-file)",
	VaultHome_Run.Bind(_KHT_FolderAlone))
