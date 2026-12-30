; tests/unit/onboarding/test_first_boot.ahk

; ==============================================================================
; MODULE: First Boot Folder Tests
; DESCRIPTION:
; What a first start prepares on the disk: an empty folder for the user's own
; edits, said in the log, or the reason it could not be made. Private folders
; only.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk
#Include %A_LineFile%\..\..\..\..\onboarding\engine\first_boot.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body in a private configuration folder.
_FBT_WithFolder(Body) {
	global _ConfigDir
	static Serial := 0
	Saved := IsSet(_ConfigDir) ? [_ConfigDir] : []
	Folder := TestLongTemp() . "\ergopti-first-boot-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	DirCreate(Folder)
	try {
		_ConfigDir := Folder . "\"
		Body.Call(Folder)
	} finally {
		_ConfigDir := Saved.Length ? Saved[1] : unset
		DirDelete(Folder, true)
	}
}





; ==============================
; ==============================
; ======= 2/ First start =======
; ==============================
; ==============================

_FBT_Prepared(Folder) {
	Lines := _OBLOG_Capture(() => AssertEqual(1, EnsureUserConfigsExist(), "the folder is ready"))
	AssertTrue(DirExist(Folder . "\autohotkey") != "", "the user's edits have their folder")
	loop files Folder . "\*", "FR"
		Assert(false, "a first start chooses nothing for the user: " . A_LoopFileFullPath)
	AssertEqual(1, _OBLOG_Count(Lines, "[FirstBoot] Preparing user configuration directory…"))
	AssertEqual(1, _OBLOG_Count(Lines, "[FirstBoot] User configuration directory is ready."))
	Lines := _OBLOG_Capture(() => AssertEqual(1, EnsureUserConfigsExist(), "the next start finds it ready"))
	AssertEqual(0, _OBLOG_Count(Lines, "[FirstBoot]"), "and has nothing to prepare")
}
Test("first boot: an empty folder is prepared once and said so (first-boot-folder)", _FBT_WithFolder.Bind(_FBT_Prepared))

_FBT_Refused(Folder) {
	Said := ""
	; A file already takes the folder's name.
	FileAppend("a file", Folder . "\autohotkey")
	Attempt() {
		try EnsureUserConfigsExist()
		catch as Err
			Said := Err.Message
	}
	Lines := _OBLOG_Capture(Attempt)
	Assert(Said != "", "the start stops: later saves would have nowhere to go")
	AssertEqual(1, _OBLOG_Count(Lines, "[FirstBoot] User configuration directory creation failed: " . Said . "."),
		"the log keeps the reason")
	AssertEqual(0, _OBLOG_Count(Lines, "is ready"))
	AssertEqual("a file", FileRead(Folder . "\autohotkey"), "the file in the way is left alone")
}
Test("first boot: a folder that cannot be made stops the start with its reason (first-boot-folder)",
	_FBT_WithFolder.Bind(_FBT_Refused))
