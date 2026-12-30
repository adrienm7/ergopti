; tests/unit/settings/engine/persistence/test_volume.ahk

; ==============================================================================
; MODULE: Configuration Folder Volume Check
; DESCRIPTION:
; Drives ConfigVolumeIsRemote and ConfigVolumeWarnIfRemote through their drive
; type and notifier seams: UNC and mapped network drives are remote, local and
; removable drives are not, and only a remote folder logs and notifies.
;
; ROOT CAUSE ENCODED (config-folder-network-warning):
; A tester's configuration folder sat on a Wi-Fi share and every file access
; the script thread made to it delayed his keystrokes, with nothing telling
; him why. The boot check must report UNC paths and DRIVE_REMOTE drives.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Detection ==============================
; ===================================================
; ===================================================

; Answers a fixed drive type per root and records the roots asked.
_TCV_Drives(Types, Asked) {
	return (Root) => (Asked.Push(Root), Types.Has(Root) ? Types[Root] : 3)
}

_TCV_UncIsRemote() {
	Asked := []
	Fn := _TCV_Drives(Map(), Asked)
	AssertTrue(ConfigVolumeIsRemote("\\nas\home\ergopti\", Fn), "a UNC share is remote")
	AssertTrue(ConfigVolumeIsRemote("//nas/home/ergopti", Fn), "a forward-slash UNC share is remote")
	AssertTrue(ConfigVolumeIsRemote("\\?\UNC\nas\home\ergopti", Fn), "a long-path UNC share is remote")
	AssertEqual(0, Asked.Length, "a UNC path is decided without the drive table")
}
Test("config volume: UNC paths are remote (config-folder-network-warning)", _TCV_UncIsRemote)

_TCV_DriveTypeDecides() {
	Asked := []
	Fn := _TCV_Drives(Map("Z:\", 4, "C:\", 3, "E:\", 2), Asked)
	AssertTrue(ConfigVolumeIsRemote("z:\Ergopti\config\", Fn), "a mapped network drive is remote")
	AssertFalse(ConfigVolumeIsRemote("C:\Users\me\AppData\Local\" . AppDirsFolderName() . "\config\", Fn), "a fixed drive is local")
	AssertFalse(ConfigVolumeIsRemote("E:\config", Fn), "a removable drive is local")
	AssertTrue(ConfigVolumeIsRemote("\\?\Z:\config", Fn), "a long-path drive letter asks the drive table")
	AssertEqual("Z:\", Asked[1], "the drive root is asked, upper-cased")
	AssertEqual("Z:\", Asked[4], "the long-path prefix is removed before asking")
}
Test("config volume: GetDriveTypeW's DRIVE_REMOTE decides drive letters (config-folder-network-warning)", _TCV_DriveTypeDecides)

_TCV_RelativeRefused() {
	AssertThrows(() => ConfigVolumeIsRemote("config\", _TCV_Drives(Map(), [])), "a folder that is not absolute is refused")
	AssertThrows(() => ConfigVolumeIsRemote("", _TCV_Drives(Map(), [])), "a folder that is not absolute is refused")
}
Test("config volume: a relative or empty folder is refused (config-folder-network-warning)", _TCV_RelativeRefused)

_TCV_RealLocalDrive() {
	AssertFalse(ConfigVolumeIsRemote(A_Temp), "the real temporary folder is on a local drive")
}
Test("config volume: the real GetDriveTypeW call answers local for the temp folder", _TCV_RealLocalDrive)




; ===================================================
; ===================================================
; ======= 2/ Warning ================================
; ===================================================
; ===================================================

_TCV_WarnsOnlyWhenRemote() {
	Sent := []
	Notify := (Message, Opts) => (Sent.Push(Map("message", Message, "opts", Opts)), true)
	Fn := _TCV_Drives(Map("Z:\", 4), [])
	AssertFalse(ConfigVolumeWarnIfRemote("C:\Ergopti\config\", Fn, Notify), "a local folder is not reported")
	AssertEqual(0, Sent.Length, "a local folder shows nothing")
	AssertTrue(ConfigVolumeWarnIfRemote("Z:\Ergopti\config\", Fn, Notify), "a network folder is reported")
	AssertEqual(1, Sent.Length, "one notice per check")
	AssertEqual("warning", Sent[1]["opts"]["level"], "the notice is a warning")
	AssertTrue(InStr(Sent[1]["message"], "Z:\Ergopti\config\") > 0, "the notice names the folder")
	AssertTrue(InStr(Sent[1]["message"], t("menu.global.config_folder")) > 0,
		"the notice names the menu row that changes the folder")
	AssertFalse(InStr(Sent[1]["message"], "{1}") || InStr(Sent[1]["message"], "{2}"), "every placeholder is filled")
}
Test("config volume: only a network folder logs and notifies (config-folder-network-warning)", _TCV_WarnsOnlyWhenRemote)

_TCV_Words() {
	Message := ""
	try ConfigVolumeIsRemote("")
	catch ValueError as Err
		Message := Err.Message
	AssertContains(Message, "folder path", "the refusal says what is missing")
	Sent := []
	ConfigVolumeWarnIfRemote("Z:\Ergopti\config\", _TCV_Drives(Map("Z:\", 4), []),
		(Text, Opts) => (Sent.Push(Opts), true))
	AssertEqual(t("notify.config_folder_network.title"), Sent[1]["title"], "the notice carries its title")
}
Test("config volume: the refusal and the notice are worded (config-folder-network-warning)", _TCV_Words)

; Runs Body with DEBUG on and returns the ConfigVolume log lines.
_TCV_Log(Body) {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED
	_LOGGER_DEBUG_ENABLED := true
	try
		Lines := _OBLOG_Capture(Body)
	finally _LOGGER_DEBUG_ENABLED := Saved
	Out := ""
	for Line in Lines
		if InStr(Line, "ConfigVolume")
			Out .= Line . "`n"
	return Out
}

_TCV_EveryAnswerIsLogged() {
	Fn := _TCV_Drives(Map("Z:\", 4), [])
	Notify := (Message, Opts) => true
	Answers := []
	Log := _TCV_Log(() => Answers.Push(ConfigVolumeWarnIfRemote("config\", Fn, Notify)))
	AssertFalse(Answers[1], "a folder that cannot be judged raises no notice")
	AssertContains(Log, "ERROR")
	AssertContains(Log, "Cannot tell whether the configuration folder is local: ")
	AssertContains(Log, "requires an absolute path, got 'config\'.", "the log names the refused folder")
	Log := _TCV_Log(() => ConfigVolumeWarnIfRemote("C:\Ergopti\config\", Fn, Notify))
	AssertContains(Log, "DEBUG")
	AssertContains(Log, "Configuration folder 'C:\Ergopti\config\' is on a local volume.")
	Log := _TCV_Log(() => ConfigVolumeWarnIfRemote("Z:\Ergopti\config\", Fn, Notify))
	AssertContains(Log, "WARN")
	AssertContains(Log, "Configuration folder 'Z:\Ergopti\config\' is on a network volume")
}
Test("config volume: every answer of the boot check is logged (config-folder-network-warning)",
	_TCV_EveryAnswerIsLogged)
