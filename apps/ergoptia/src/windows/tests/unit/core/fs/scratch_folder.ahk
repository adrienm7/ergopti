; tests/unit/core/fs/scratch_folder.ahk

; ==============================================================================
; MODULE: Scratch Folder Fixture
; DESCRIPTION:
; Gives one body of the core/fs behaviour tests its own empty folder below A_Temp
; and removes it with everything in it, on every path. A_ScriptHwnd and a random
; number keep two runners of the same machine apart.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Body {Func} Receives the absolute folder path, without a final separator.
; @returns {Any} What the body returns.
CoreScratchFolder(Body) {
	Folder := A_Temp . "\ergopti_corefs_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(100000, 999999)
	DirCreate(Folder)
	; Named in full: the temporary folder of a long user name is a short one (RUNNER~1).
	Loop Files, Folder, "D"
		Folder := A_LoopFileFullPath
	try return Body.Call(Folder)
	finally {
		; A read-only file of a test must not outlive it.
		Loop Files, Folder . "\*", "FR"
			FileSetAttrib("-R", A_LoopFileFullPath)
		DirDelete(Folder, true)
	}
}

; The type of what Fn throws over these arguments, or "" when it returns.
CoreThrownType(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err)
	return ""
}

; Lower-case hexadecimal text of a file's bytes.
CoreFileHex(Path) {
	Bytes := FileRead(Path, "RAW"), Text := ""
	loop Bytes.Size
		Text .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Text
}

; Writes a file of exactly these bytes, given in hexadecimal.
CoreWriteHex(Path, Hex) {
	Bytes := Buffer(StrLen(Hex) // 2)
	loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, 2 * A_Index - 1, 2)), Bytes, A_Index - 1)
	File := FileOpen(Path, "w")
	; An empty Buffer has no address to write from.
	if Bytes.Size
		File.RawWrite(Bytes)
	File.Close()
}

; The names below a folder, sorted, folders with a final separator.
CoreFolderNames(Folder) {
	Names := ""
	Loop Files, Folder . "\*", "FD"
		Names .= A_LoopFileName . (InStr(A_LoopFileAttrib, "D") ? "\" : "") . "`n"
	return StrReplace(Trim(Sort(Names), "`n"), "`n", ",")
}
