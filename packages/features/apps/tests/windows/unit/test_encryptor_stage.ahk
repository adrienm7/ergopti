; tests/unit/apps/test_encryptor_stage.ahk

; ==============================================================================
; MODULE: Encryptor Stage File (Windows)
; DESCRIPTION:
; Where Encryptor_ConvertFile (apps/encryptor_core.ahk) writes a result before it
; publishes it, and what stays on the disk and is said when a step fails. The
; files are real ones in a folder of each test's own.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

_EST_Format() {
	global _SharedDir
	Envelope := Encryptor_LoadFormat(_SharedDir)
	Envelope["iterations"] := 1000
	return Envelope
}

; Runs Body(Dir) in a folder holding « doc », and removes it.
_EST_With(Body) {
	static Serial := 0
	Dir := TestLongTemp() . "\est_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	try {
		FileAppend("plain text", Dir . "\doc", "UTF-8-RAW")
		Body.Call(Dir)
	} finally DirDelete(Dir, true)
}

_EST_Names(Dir) {
	Names := ""
	loop files Dir . "\*", "F"
		Names .= A_LoopFileName . "`n"
	return Sort(Names)
}

_EST_Error(Body) {
	try Body.Call()
	catch as Err
		return Err
	return Error("no error")
}

; Writes « doc » in the former, untagged container as Path.
_EST_Legacy(Envelope, Dir, Path) {
	Plain := FileRead(Dir . "\doc", "RAW")
	Sealed := Encryptor_Seal(Envelope, Plain, "pw")
	Skipped := _Encryptor_Header(Envelope).Size
	Handle := FileOpen(Path, "w")
	Handle.RawWrite(Sealed.Ptr + Skipped, Sealed.Size - Skipped - Envelope["mac_bytes"])
	Handle.Close()
}

; The result is complete under a name of its own, beside its destination, before
; the destination changes.
TestEncryptorStage_Place(Dir) {
	Envelope := _EST_Format()
	DirCreate(Dir . "\to")
	FileAppend("earlier", Dir . "\to\out", "UTF-8-RAW")
	During := []
	Write(Handle, Bytes) {
		Written := Handle.RawWrite(Bytes, Bytes.Size)
		During.Push(_EST_Names(Dir . "\to") . FileRead(Dir . "\to\out", "UTF-8"))
		return Written
	}
	AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\doc", Dir . "\to\out", "pw", Write))
	Assert(RegExMatch(During[1], "^\.out\.\d+\.tmp\nout\nearlier$"), "while it is written: " . During[1])
	AssertEqual("out`n", _EST_Names(Dir . "\to"))
	AssertEqual("current", Encryptor_Kind(Envelope, FileRead(Dir . "\to\out", "RAW")))
	; A destination without a folder is in the working one.
	Before := A_WorkingDir
	SetWorkingDir(Dir)
	try AssertEqual("converted", Encryptor_ConvertFile(Envelope, "decrypt", "to\out", "back", "pw",
		(Handle, Bytes) => (During.Push(_EST_Names(Dir)), Handle.RawWrite(Bytes, Bytes.Size))))
	finally SetWorkingDir(Before)
	Assert(RegExMatch(During[2], "^\.back\.\d+\.tmp\ndoc\n$"), "in the working folder: " . During[2])
	AssertEqual("plain text", FileRead(Dir . "\back", "UTF-8"))
}
Test("encryptor stage: a result is complete beside its destination first (bundled-apps)",
	() => _EST_With(TestEncryptorStage_Place))

; Only a decryption is held back by an existing file: encrypting a former
; container again is how the user moves it to the current one.
TestEncryptorStage_LegacySource(Dir) {
	Envelope := _EST_Format()
	_EST_Legacy(Envelope, Dir, Dir . "\old.enc")
	Bytes := FileRead(Dir . "\old.enc", "RAW")
	FileAppend("earlier", Dir . "\old.enc.enc", "UTF-8-RAW")
	AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\old.enc", Dir . "\old.enc.enc", "pw"))
	Opened := Encryptor_Open(Envelope, FileRead(Dir . "\old.enc.enc", "RAW"), "pw")
	AssertTrue(Opened is Buffer && Opened.Size == Bytes.Size
		&& _Encryptor_Matches(Opened.Ptr, Opened.Size, Bytes), "the former container is the text that was sealed")
	AssertEqual("doc`nold.enc`nold.enc.enc`n", _EST_Names(Dir))
}
Test("encryptor stage: a former container is encrypted like any file (bundled-apps)",
	() => _EST_With(TestEncryptorStage_LegacySource))

; Every answer of the system to a former container's no-replace move.
TestEncryptorStage_LegacyAnswers(Code, Kept, Dir) {
	Envelope := _EST_Format()
	_EST_Legacy(Envelope, Dir, Dir . "\old.enc")
	Refuse(Stage, Target) {
		AssertTrue(FileExist(Stage) != "", "the stage is complete before the move")
		DllCall("Kernel32\SetLastError", "UInt", Code)
		return false
	}
	Seams := _TXM_Seams()
	Said := ""
	try {
		Seams.Stub(BundledAppsNative_PublishNew, Refuse)
		Convert := () => (Said := Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\out", "pw"))
		Failure := _EST_Error(Convert)
	} finally Seams.Restore()
	if Kept
		AssertEqual("legacy_keeps_destination", Said)
	else
		AssertEqual("Cannot publish the converted file: " . OSError(Code).Message, Failure.Message)
	AssertEqual("doc`nold.enc`n", _EST_Names(Dir), "no decrypted text is left behind")
}
for _EST_Row in [[80, true], [183, true], [5, false], [112, false]]
	Test("encryptor stage: a former container's move answered " . _EST_Row[1] . " (bundled-apps)",
		_EST_With.Bind(TestEncryptorStage_LegacyAnswers.Bind(_EST_Row*)))

; Whether every byte of the decrypted text was erased from memory.
_EST_Erased(Bytes) {
	loop Bytes.Size
		if NumGet(Bytes, A_Index - 1, "UChar")
			return false
	return Bytes.Size > 0
}

; The decrypted text leaves the memory whatever becomes of the file.
TestEncryptorStage_Erased(Dir) {
	Envelope := _EST_Format()
	FileOpen(Dir . "\doc.enc", "w").RawWrite(Encryptor_Seal(Envelope, FileRead(Dir . "\doc", "RAW"), "pw"))
	DirCreate(Dir . "\taken")
	Seen := []
	Keep(Handle, Bytes) => (Seen.Push(Bytes), Handle.RawWrite(Bytes, Bytes.Size))
	Cut(Handle, Bytes) => (Seen.Push(Bytes), Handle.RawWrite(Bytes, 3))
	for Row in [[Dir . "\out", Keep, "converted"], [Dir . "\taken", Keep, "Cannot publish"], [Dir . "\cut", Cut, "Only 3 of"]] {
		Said := ""
		try Said := Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\doc.enc", Row[1], "pw", Row[2])
		catch as Err
			Said := Err.Message
		AssertContains(Said, Row[3])
		AssertEqual(10, Seen[A_Index].Size, "the whole text was in memory")
		AssertTrue(_EST_Erased(Seen[A_Index]), "erased after « " . Said . " »")
	}
}
Test("encryptor stage: the decrypted text is erased from memory, a failed file included (encryptor-wipe)",
	() => _EST_With(TestEncryptorStage_Erased))

TestEncryptorStage_Failures(Dir) {
	Envelope := _EST_Format()
	Convert(Mode, Output, Write := unset) =>
		_EST_Error(() => Encryptor_ConvertFile(Envelope, Mode, Dir . "\doc", Output, "pw", Write?))
	AssertEqual("Unknown Encryptor mode: Encode", Convert("Encode", Dir . "\out").Message)
	Size := Encryptor_Seal(Envelope, FileRead(Dir . "\doc", "RAW"), "pw").Size
	AssertEqual("Only 3 of " . Size . " bytes were written.",
		Convert("encrypt", Dir . "\out", (Handle, Bytes) => Handle.RawWrite(Bytes, 3)).Message)
	AssertEqual("FileOpen", Convert("encrypt", Dir . "\absent\out").What, "the first failure is the one reported")
	DirCreate(Dir . "\taken")
	AssertEqual("Cannot publish the converted file: " . OSError(5).Message,
		Convert("encrypt", Dir . "\taken").Message)
	AssertEqual("doc`n", _EST_Names(Dir), "a failure leaves the folder as it was")
	AssertEqual("plain text", FileRead(Dir . "\doc", "UTF-8"))
}
Test("encryptor stage: each failure is named and leaves nothing (bundled-apps)",
	() => _EST_With(TestEncryptorStage_Failures))
