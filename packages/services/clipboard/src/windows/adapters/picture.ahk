; clipboard/adapters/picture.ahk

; ==============================================================================
; ADAPTER: Clipboard Picture (Windows)
; DESCRIPTION:
; Puts one picture on the clipboard, animated or not: the file it was brought to, as the
; Explorer copies a file. Discussion applications take a file and keep it moving; the
; picture alone would be one still.
; ==============================================================================

#Requires AutoHotkey v2.0

; CF_HDROP: a list of files.
global CB_PICTURE_FORMAT_FILES := 15 ; system-api: CF_HDROP
; GlobalAlloc's movable memory, filled with zeros, as the clipboard asks.
global CB_PICTURE_MOVEABLE := 0x42 ; system-api: GHND

/**
 * What a picture is, by its first bytes: a site may answer with a page instead.
 * @param {Buffer} Bytes The start of the file.
 * @param {Array} Pictures The kinds known, each a Map of its kind and of the patterns of its start, in hexadecimal.
 * @returns {String} "gif", "webp", "png", "jpeg", or "" for anything else.
 */
CB_PictureKind(Bytes, Pictures) {
	Start := ""
	Loop Bytes.Size
		Start .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	for Picture in Pictures {
		for Known in Picture["starts"] {
			if RegExMatch(Start, Known)
				return Picture["kind"]
		}
	}
	return ""
}

/**
 * Puts a file on the clipboard, for the next application that pastes.
 * @param {String} Path An existing file, which stays until the next picture.
 * @returns {Boolean}
 */
CB_WriteFile(Path) {
	if !_CB_ResolveRestoreDebtBeforeMutation()
		return false
	Handle := _CB_FileList(Path)
	if !Handle
		return false
	PreviousCritical := Critical("On")
	Opened := false, MutationId := 0
	try {
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened
			return false
		MutationId := _CB_BeginOwnedMutation()
		if !DllCall("User32\EmptyClipboard", "Int") {
			_CB_CancelOwnedMutation(MutationId)
			return false
		}
		if !DllCall("User32\SetClipboardData", "UInt", CB_PICTURE_FORMAT_FILES, "Ptr", Handle, "Ptr")
			return false
		; The clipboard owns the memory from now on.
		Handle := 0
		return true
	} finally {
		if Opened
			DllCall("User32\CloseClipboard")
		if Handle
			DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
		Critical(PreviousCritical)
	}
}

; The memory of a list of one file: the header, its name, and the zero that ends the list.
_CB_FileList(Path) {
	; DROPFILES starts with the offset of the names, which follow it; its last flag says they are UTF-16.
	static NAMES_AT := 20, WIDE_FLAG_AT := 16
	NameSize := StrPut(Path, "UTF-16") + StrPut("", "UTF-16")
	Handle := DllCall("Kernel32\GlobalAlloc", "UInt", CB_PICTURE_MOVEABLE,
		"UPtr", NAMES_AT + NameSize, "Ptr")
	Memory := Handle ? DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr") : 0
	if !Memory {
		if Handle
			DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
		return 0
	}
	NumPut("UInt", NAMES_AT, Memory)
	NumPut("Int", 1, Memory, WIDE_FLAG_AT)
	StrPut(Path, Memory + NAMES_AT, "UTF-16")
	DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
	return Handle
}
