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
	global _SharedDir
	; The real entry point of the app, whose own start is left out.
	Entry := _BAT_EntryPath("bundled_app_entry.ahk")
	SplitPath(Entry, , &Folder)
	Source := StrReplace(FileRead(Entry, "UTF-8"), "%A_ScriptDir%", Folder)
	Source := RegExReplace(Source, "m)^BundledApp_Main\(.*$", "", &Starts)
	AssertEqual(1, Starts, "the entry point starts the app once")
	Source .= "`n#Warn All, StdOut`n"
		. "OnError((Err, *) => (FileAppend(Err.Message . ' ' . Err.Extra, '" . Dir . "\error'), ExitApp(3)))`n"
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

; What the stage is while it is written, and what stays of it once published.
_ESD_HeldStage() {
	global _SharedDir
	Dir := A_Temp . "\ergopti_test_encryptor_held_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir)
	Read := "not tried"
	Look(Handle, Bytes) {
		Written := Handle.RawWrite(Bytes, Bytes.Size)
		loop files Dir . "\.sealed.*.tmp"
			try Read := FileOpen(A_LoopFileFullPath, "r").Length . " bytes"
			catch OSError as Err
				Read := Err.Number
		return Written
	}
	try {
		FileAppend("the user's plain text", Dir . "\plain", "UTF-8-RAW")
		AssertEqual("converted", Encryptor_ConvertFile(Encryptor_LoadFormat(_SharedDir), "encrypt",
			Dir . "\plain", Dir . "\sealed", "pw", Look))
		AssertEqual(32, Read, "another program cannot read an incomplete stage (sharing violation)")
		AssertEqual("", RegExReplace(FileGetAttrib(Dir . "\sealed"), "[AN]"), "the output is an ordinary file")
	} finally DirDelete(Dir, true)
}
Test("encryptor: the stage is held alone and published as an ordinary file (encryptor-stopped)", _ESD_HeldStage)

_ESD_NoStage() {
	Failure := ""
	try BundledAppsNative_OpenStage(A_Temp . "\ergopti_absent_" . A_TickCount . "\stage")
	catch OSError as Err
		Failure := Err
	AssertTrue(Failure is OSError, "a stage that cannot be created is an error")
	AssertEqual(3, Failure.Number, "the reason of the system: no such folder")
	AssertEqual("BundledAppsNative_OpenStage", Failure.What)
	AssertEqual("the stage of a conversion", Failure.Extra)
}
Test("encryptor: a stage that cannot be created names its reason (encryptor-stopped)", _ESD_NoStage)
