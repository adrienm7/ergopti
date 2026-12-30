; tests/unit/onboarding/test_start_at_login_commands.ahk

; ==============================================================================
; MODULE: Login Startup Command Tests
; DESCRIPTION:
; The exact command a login shortcut holds: only a whole absolute path is ever
; stored, and a shortcut that passes the program something is not the driver's
; own. Temporary folders only; no shortcut is ever launched.
; ==============================================================================

#Requires AutoHotkey v2.0

_SALC_RelativeTarget(Folder) {
	Link := Folder . "\mine.lnk"
	AssertEqual("Error Startup command requires an absolute file path",
		_SALR_InFolder(Folder, () => _SALR_Reason(SetStartupShortcut.Bind(true, Link, "host.exe", "", Folder))),
		"a login starts from another folder, where this name is nothing")
	AssertFalse(FileExist(Link), "no shortcut is left behind")
}
Test("startup command: a program named without its folder gets no shortcut (startup-command)",
	_SALG_WithFolder.Bind(_SALC_RelativeTarget))

; The same program, but asked to open a file: a different command line.
_SALC_OwnPathAsArgument(Folder) {
	Links := Folder . "\links", Host := Folder . "\host.exe", Link := Links . "\Opened with itself.lnk"
	DirCreate(Links)
	FileCreateShortcut(Host, Link, Folder, '"' . Host . '"')
	Built := StartupLaunchCommand(false, Host, Host)
	AssertEqual(0, StartupOwnedShortcuts(Links, Built).Length, "the installed program takes no argument, not even itself")
	AssertEqual(0, _StartupShortcutReceipt(Link, Built), "a foreign shortcut has no receipt")
	AssertTrue(SetStartupFolder(false, Links, Built))
	AssertTrue(FileExist(Link) != "", "so turning the login start off keeps it")
}
Test("startup command: the program opened with its own path is another command (startup-command)",
	_SALG_WithFolder.Bind(_SALC_OwnPathAsArgument))

_SALC_ParentFolder() {
	AssertEqual("C:\", _StartupParentFolder("C:\driver.exe"), "« C: » alone would be that drive's current folder")
	AssertEqual("C:\apps\driver", _StartupParentFolder("C:\apps\driver\driver.exe"))
	AssertEqual("\\server\share", _StartupParentFolder("\\server\share\driver.exe"))
}
Test("startup command: only the root of a drive keeps its backslash (startup-command)", _SALC_ParentFolder)
