; tests/unit/apps/test_encryptor_stopped.ahk

; ==============================================================================
; MODULE: Encryptor Stopped Halfway
; DESCRIPTION:
; A driver ended while it writes the converted bytes cannot erase them itself.
; While decrypting, they are the clear text of the user's file, beside it.
; ==============================================================================

#Requires AutoHotkey v2.0

; The source of a process that ends itself once its stage holds the clear text.
_ESD_ChildSource(Dir) {
	global _DriverDir, _SharedDir
	Source := "#Requires AutoHotkey v2.0+`n#Warn All, StdOut`n#SingleInstance Off`n#NoTrayIcon`n"
		. "OnError((Err, *) => (FileAppend(Err.Message . ' ' . Err.Extra, '" . Dir . "\error'), ExitApp(3)))`n"
		. 'LoggerError(Args*) => ""`nLoggerWarn(Args*) => ""`n'
	for File in ["core\text\engine\json.ahk", "core\crypto\crypto.ahk",
		"apps\adapters\bundled_apps_native.ahk", "apps\encryptor_core.ahk"]
		Source .= "#Include " . _DriverDir . "\" . File . "`n"
	return Source . "StopHalfway(Handle, Bytes) {`n"
		. "Handle.RawWrite(Bytes, Bytes.Size), Handle.Read(0)`n"
		. "FileAppend(FileExist('" . Dir . "\.note.*.tmp'), '" . Dir . "\seen')`n"
		. "DllCall('TerminateProcess', 'Ptr', -1, 'UInt', 9)`n}`n"
		. "Encryptor_ConvertFile(Encryptor_LoadFormat('" . _SharedDir . "'), 'decrypt', '"
		. Dir . "\note.enc', '" . Dir . "\note', 'pw', StopHalfway)`n"
}

_ESD_Stopped() {
	global _SharedDir
	Dir := A_Temp . "\ergopti_test_encryptor_stopped_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir)
	try {
		FileAppend("the user's plain text", Dir . "\plain", "UTF-8-RAW")
		AssertEqual("converted", Encryptor_ConvertFile(Encryptor_LoadFormat(_SharedDir), "encrypt",
			Dir . "\plain", Dir . "\note.enc", "pw"))
		FileAppend(_ESD_ChildSource(Dir), Dir . "\child.ahk", "UTF-8")
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Dir . '\child.ahk"', Dir, "Hide")
		AssertEqual(9, Code, "the process ended itself " . (FileExist(Dir . "\error") ? FileRead(Dir . "\error") : ""))
		AssertTrue(FileExist(Dir . "\seen") != "" && FileRead(Dir . "\seen") != "", "the stage was there")
		AssertEqual("", FileExist(Dir . "\.note.*.tmp"), "no clear text is left")
		AssertEqual("", FileExist(Dir . "\note"), "nothing is published")
	} finally DirDelete(Dir, true)
}
Test("encryptor: a process ended while it writes leaves no clear text (encryptor-stopped)", _ESD_Stopped)
