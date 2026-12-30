; tests/unit/onboarding/test_start_at_login_rules.ahk

; ==============================================================================
; MODULE: Login Startup Rule Tests
; DESCRIPTION:
; Which shortcuts belong to this driver and which are another command, what is
; kept of the user's own, and the reason each refusal gives to the log.
; Temporary folders only; no shortcut is ever launched.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

_SALR_Reason(Call) {
	try Call.Call()
	catch as Err
		return Type(Err) . " " . Err.Message
	return "accepted"
}

_SALR_InFolder(Folder, Body) {
	Before := A_WorkingDir
	SetWorkingDir(Folder)
	try return Body.Call()
	finally SetWorkingDir(Before)
}

_SALR_Reasons(Folder) {
	Script := Folder . "\driver.ahk", Host := Folder . "\host.exe", Link := Folder . "\mine.lnk"
	AssertTrue(SetStartupShortcut(true, Link, Host, "--ours", Folder))
	DirCreate(Folder . "\elsewhere")
	Absolute := "Error Startup command requires an absolute file path"
	Cases := [[StartupLaunchCommand.Bind(2, Script, Host), "ValueError Startup launch mode must be Boolean"],
		[() => _SALR_InFolder(Folder, StartupLaunchCommand.Bind(true, "driver.ahk", Host)), Absolute],
		[StartupLaunchCommand.Bind(true, Folder . "\*.ahk", Host), Absolute],
		[StartupLaunchCommand.Bind(true, Folder . "\drive?.ahk", Host), Absolute],
		[StartupLaunchCommand.Bind(true, Folder . "\gone.ahk", Host), "Error Startup command file cannot be resolved"],
		[StartupLaunchCommand.Bind(true, Folder . "\elsewhere", Host), "Error Startup command file cannot be resolved"],
		[StartupShortcutOwned.Bind(Link, Host, "--other"), "Error Startup shortcut belongs to a different command"],
		[StartupShortcutOwned.Bind(Link, Script, "--ours"), "Error Startup shortcut belongs to a different command"],
		[StartupShortcutOwned.Bind(Link, Host, "--ours", Folder . "\elsewhere"),
			"Error Startup shortcut belongs to a different working directory"],
		[StartupShortcutOwned.Bind(Link, Folder . "\*.exe", "--ours"), "Error Startup executable path contains a wildcard"],
		[StartupShortcutOwned.Bind(Link, Folder . "\hos?.exe", "--ours"), "Error Startup executable path contains a wildcard"],
		[StartupShortcutOwned.Bind(Link, Folder . "\elsewhere", "--ours"), "Error Startup executable cannot be resolved"],
		[StartupApprovalEnabled.Bind("02"), "Error Invalid startup approval state"],
		[StartupApprovalEnabled.Bind("080000000000000000000000"), "Error Unknown startup approval state"],
		[_StartAtLoginIsolate.Bind({ Folder: Folder }), "ValueError Login startup ports are Folder and Approval"]]
	for Row in Cases
		AssertEqual(Row[2], _SALR_Reason(Row[1]), "refusal " . A_Index)
}
Test("startup rules: each refusal names its reason (startup-rules)", _SALG_WithFolder.Bind(_SALR_Reasons))

; « C: » alone names the current folder of that drive, not its root.
_SALR_DriveRoot(Folder) {
	Root := SubStr(A_WinDir, 1, 3), Host := "", Made := ""
	loop files Root . "*", "F" {
		Host := A_LoopFileFullPath
		break
	}
	; Every Windows keeps a file there; a Wine desktop has none.
	if Host == "" {
		Host := Made := Root . "ergopti-start-" . A_TickCount . ".exe"
		FileAppend("", Made)
	}
	try _SALR_InFolder(A_WinDir, FromAnotherFolder)
	finally {
		if Made != ""
			FileDelete(Made)
	}
	FromAnotherFolder() {
		Link := Folder . "\root.lnk"
		AssertEqual(Root, StartupLaunchCommand(false, Host, Host)["directory"], "a driver at the root starts there")
		AssertTrue(SetStartupShortcut(true, Link, Host))
		FileGetShortcut(Link, , &Directory)
		AssertEqual(Root, Directory, "and so does its shortcut")
	}
}
Test("startup rules: a driver at the root of a drive starts at that root (startup-drive-root)",
	_SALG_WithFolder.Bind(_SALR_DriveRoot))

; A file held open without sharing its deletion, as an antivirus scan holds it.
_SALR_Locked(Folder) {
	Link := Folder . "\mine.lnk", Host := Folder . "\host.exe"
	AssertTrue(SetStartupShortcut(true, Link, Host))
	Held := FileOpen(Link, "r -d")
	try AssertEqual("Error Startup shortcut removal failed", _SALR_Reason(SetStartupShortcut.Bind(false, Link, Host)))
	finally Held.Close()
	AssertTrue(FileExist(Link) != "")
	AssertTrue(SetStartupShortcut(false, Link, Host), "the next try removes it")
}
Test("startup rules: a shortcut that cannot be removed is a failure (startup-rules)", _SALG_WithFolder.Bind(_SALR_Locked))

; Another program rewrites the shortcut right after the driver recognized it:
; a shortcut is read before the command's target is compared with it.
class _SALR_Command extends Map {
	Reads := 0
	__Item[Key] {
		get {
			if Key == "target" && ++this.Reads == 1
				this.Meanwhile.Call()
			return super[Key]
		}
		set => super[Key] := Value
	}
}

_SALR_ChangedMeanwhile(Folder) {
	Links := Folder . "\links", Link := Links . "\Mine.lnk", Host := Folder . "\host.exe"
	DirCreate(Links)
	Command := _SALR_Command()
	for Key, Value in StartupLaunchCommand(false, Host, Host)
		Command[Key] := Value
	Command.Meanwhile := () => FileCreateShortcut(Host, Link, Folder, "--now-theirs")
	FileCreateShortcut(Host, Link, Folder)
	AssertEqual("Error Startup shortcut command changed before removal",
		_SALR_Reason(SetStartupFolder.Bind(false, Links, Command)))
	FileGetShortcut(Link, , , &Arguments)
	AssertEqual("--now-theirs", Arguments, "a shortcut someone else just changed is theirs")
}
Test("startup rules: a shortcut changed before its removal is kept (startup-rules)",
	_SALG_WithFolder.Bind(_SALR_ChangedMeanwhile))





; ============================
; ============================
; ======= 2/ Ownership =======
; ============================
; ============================

_SALR_Owned(Folder) {
	Links := Folder . "\links", Script := Folder . "\driver.ahk", Host := Folder . "\host.exe"
	DirCreate(Links)
	Built := StartupLaunchCommand(false, Host, Host), Source := StartupLaunchCommand(true, Script, Host)
	FileCreateShortcut(Host, Links . "\With arguments.lnk", Folder, "--minimized")
	FileCreateShortcut(Script, Links . "\Script with arguments.lnk", Folder, "--minimized")
	AssertEqual(0, StartupOwnedShortcuts(Links, Built).Length, "the same program with other arguments is another command")
	AssertEqual(0, StartupOwnedShortcuts(Links, Source).Length, "so is the same script")
	Link := Links . "\Mine.lnk"
	FileCreateShortcut(Host, Link, Folder)
	Owned := StartupOwnedShortcuts(Links, Built)
	AssertEqual(1, Owned.Length)
	for Key, Value in Map("link", Link, "name", "Mine.lnk", "target", Host, "arguments", "", "directory", Folder)
		AssertEqual(Value, Owned[1][Key], Key)
	AssertFalse(_SALR_InFolder(Folder, () => _StartupShortcutTargetMatches("host.exe", Host)),
		"a relative target is never this file, even from its folder")
	AssertFalse(_StartupShortcutTargetMatches(Folder . "\hos?.exe", Host))
}
Test("startup rules: arguments or a relative path make another command (startup-rules)",
	_SALG_WithFolder.Bind(_SALR_Owned))

_SALR_KeptAndCreated(Folder) {
	Link := Folder . "\mine.lnk", Host := Folder . "\host.exe"
	FileCreateShortcut(Host, Link, Folder, "", "My own words")
	AssertTrue(SetStartupShortcut(true, Link, Host))
	FileGetShortcut(Link, , , , &Description)
	AssertEqual("My own words", Description, "a shortcut already there is not written again")
	Created := Folder . "\created.lnk"
	AssertTrue(_SALR_InFolder(Folder, SetStartupShortcut.Bind(true, Created, Host, "", ".")))
	FileGetShortcut(Created, , &Directory)
	AssertEqual(Folder, Directory, "the working folder is stored whole: a login starts from another one")
}
Test("startup rules: the user's shortcut is kept, a created one names its folder whole (startup-rules)",
	_SALG_WithFolder.Bind(_SALR_KeptAndCreated))





; ===================================
; ===================================
; ======= 3/ Another checkout =======
; ===================================
; ===================================

; A complete source checkout, its driver script returned.
_SALR_Checkout(Folder) {
	Sources := _SALG_Sources()
	DirCreate(Folder . "\windows\core\lifecycle\engine")
	DirCreate(Folder . "\_shared\updater\data")
	FileAppend(Sources["bundle"], Folder . "\windows\core\lifecycle\engine\bundle.ahk", "UTF-8")
	FileAppend(Sources["defaults"], Folder . "\_shared\updater\data\defaults.json", "UTF-8")
	Script := Folder . "\windows\" . Identifiers.App.AHK
	FileAppend(Sources["entry"], Script, "UTF-8")
	return Script
}

_SALR_Conflicts(Folder) {
	Links := Folder . "\links", Script := _SALR_Checkout(Folder), Host := Folder . "\host.exe"
	DirCreate(Links)
	FileAppend("not a shortcut", Links . "\notes.txt")
	Enabled := (*) => ""
	Configured(Command) => StartupOtherSourceConfigured(Links, Command, Enabled)
	Built := StartupLaunchCommand(false, Host, Host)
	AssertFalse(Configured(Built), "a file that is no shortcut starts nothing")
	FileCreateShortcut(Script, Links . "\Mine.lnk", Folder)
	AssertTrue(Configured(Built), "the checkout's shortcut starts another driver")
	AssertFalse(Configured(StartupLaunchCommand(false, Script, Host)), "a driver never conflicts with its own shortcut")
	FileDelete(Links . "\Mine.lnk")
	Gone := Folder . "\interpreter.exe"
	FileAppend("inert", Gone)
	FileCreateShortcut(Gone, Links . "\Old interpreter.lnk", Folder, '"' . Script . '"')
	AssertTrue(Configured(Built))
	FileDelete(Gone)
	AssertFalse(Configured(Built), "a shortcut whose program was uninstalled starts nothing")
}
Test("startup rules: only a shortcut that starts another checkout conflicts (startup-rules)",
	_SALG_WithFolder.Bind(_SALR_Conflicts))

_SALR_UnreadSources(Folder) {
	Script := Folder . "\" . Identifiers.App.AHK
	FileAppend("; inert", Script)
	for Key in ["entry", "bundle", "defaults"] {
		Sources := _SALG_Sources()
		Sources[Key] := Map()
		AssertFalse(_SALG_Identity(Script, Sources), "a reader that gives no text for " . Key . " proves nothing")
	}
}
Test("startup rules: a source that is not text proves nothing (startup-rules)", _SALG_WithFolder.Bind(_SALR_UnreadSources))





; ==========================
; ==========================
; ======= 4/ Reports =======
; ==========================
; ==========================

_SALR_Unreadable(Folder) {
	global _DriverStartupSmokeDir
	Had := IsSet(_DriverStartupSmokeDir) ? [_DriverStartupSmokeDir] : []
	try {
		_DriverStartupSmokeDir := Folder
		Lines := _OBLOG_Capture(() => AssertFalse(StartAtLoginEnabled()))
		AssertEqual(0, _OBLOG_Count(Lines, "Startup state could not be read"), "no folder yet means off, not a fault")
		FileAppend("a file", StartAtLoginPrivateFolder())
		Lines := _OBLOG_Capture(() => AssertEqual(0, StartAtLoginEnabled(), "an unreadable state is shown off"))
		AssertEqual(1, _OBLOG_Count(Lines, "Startup state could not be read: Directory enumeration requires a directory."))
	} finally _DriverStartupSmokeDir := Had.Length ? Had[1] : unset
}
Test("startup rules: an unreadable startup folder shows off and is logged (startup-rules)",
	_SALG_WithFolder.Bind(_SALR_Unreadable))
