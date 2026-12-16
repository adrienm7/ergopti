; settings/engine/volume.ahk

; ==============================================================================
; MODULE: Configuration Folder Volume Check
; DESCRIPTION:
; Warns once per launch when the configuration folder lives on a network
; volume. AutoHotkey answers the keyboard hook's #HotIf queries on the script
; thread, so every file access that thread makes to a folder behind the network
; (the metrics journal, configuration writes) holds keystrokes for a network
; round trip. A tester's typing lag vanished when he moved that folder off a
; Wi-Fi share; the warning names the menu row that moves it.
;
; FEATURES & RATIONALE:
; 1. UNC paths (\\server\share, \\?\UNC\) are remote without asking the system.
; 2. A drive letter is remote when GetDriveTypeW answers DRIVE_REMOTE, which
;    covers mapped network drives. The call reads the local mount table only,
;    so the check itself never waits for the network.
; 3. Cloud-synchronised folders (OneDrive, Dropbox) are local NTFS folders and
;    are not reported: their files are written locally and uploaded later.
; 4. Changing the folder rewrites paths.toml and reloads the script, so the
;    boot check also covers a newly chosen folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\core\fs\adapters\drive_type.ahk




; ===================================================
; ===================================================
; ======= 1/ Detection ==============================
; ===================================================
; ===================================================

; GetDriveTypeW's answer for a network drive.
global CONFIG_VOLUME_DRIVE_REMOTE := 4

; Tells whether a folder lives on a network volume.
; @param Path {String} Absolute folder path (drive letter or UNC).
; @param DriveTypeFn {Func|Integer} Replaces GetDriveTypeW (tests only); called
;     with the drive root ("D:\") and answers the drive type.
; @returns {Boolean} True for a UNC path or a drive GetDriveTypeW calls remote.
; @throws {ValueError} A path that is neither UNC nor drive-letter absolute.
ConfigVolumeIsRemote(Path, DriveTypeFn := 0) {
	global CONFIG_VOLUME_DRIVE_REMOTE
	if !(Path is String) || Path == ""
		throw ValueError("ConfigVolumeIsRemote requires a folder path.")
	Normalized := StrReplace(Path, "/", "\")
	; Win32 namespace prefixes: \\?\UNC\server\share is a share, \\?\D:\ and
	; \\.\D:\ name a drive letter and fall through to the drive-type query.
	if RegExMatch(Normalized, "i)^\\\\[?.]\\UNC\\")
		return true
	if RegExMatch(Normalized, "^\\\\[?.]\\(.*)$", &Inner)
		Normalized := Inner[1]
	else if (SubStr(Normalized, 1, 2) == "\\")
		return true
	if !RegExMatch(Normalized, "^([A-Za-z]):", &Drive)
		throw ValueError("ConfigVolumeIsRemote requires an absolute path, got '" . Path . "'.")
	Root := StrUpper(Drive[1]) . ":\"
	DriveType := IsObject(DriveTypeFn)
		? DriveTypeFn.Call(Root)
		: FSDriveType(Root)
	return DriveType == CONFIG_VOLUME_DRIVE_REMOTE
}




; ===================================================
; ===================================================
; ======= 2/ Warning ================================
; ===================================================
; ===================================================

; Logs and shows the network-folder warning when the configuration folder is
; remote. Never blocks: the notice is a tray notification, and the folder is
; changed from the Configuration menu row it names.
; @param ConfigDir {String} The configuration folder in use.
; @param DriveTypeFn {Func|Integer} Replaces GetDriveTypeW (tests only).
; @param NotifyFn {Func|Integer} Replaces NotifierSend (tests only); called as
;     (Message, Opts).
; @returns {Boolean} True when the folder is remote and the warning was issued.
ConfigVolumeWarnIfRemote(ConfigDir, DriveTypeFn := 0, NotifyFn := 0) {
	try {
		Remote := ConfigVolumeIsRemote(ConfigDir, DriveTypeFn)
	} catch as Err {
		LoggerError("ConfigVolume", "Cannot tell whether the configuration folder is local: {1}", Err.Message)
		return false
	}
	if !Remote {
		LoggerDebug("ConfigVolume", "Configuration folder '{1}' is on a local volume.", ConfigDir)
		return false
	}
	LoggerWarn("ConfigVolume",
		"Configuration folder '{1}' is on a network volume: every metrics or settings write waits for the network and can delay keystrokes.",
		ConfigDir)
	Message := Format(t("notify.config_folder_network.body"), ConfigDir, t("menu.global.config_folder"))
	Opts := Map("title", t("notify.config_folder_network.title"), "level", "warning")
	return IsObject(NotifyFn) ? NotifyFn.Call(Message, Opts) : NotifierSend(Message, Opts)
}
