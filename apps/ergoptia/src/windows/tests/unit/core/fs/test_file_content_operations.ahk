; tests/unit/core/fs/test_file_content_operations.ahk

; ==============================================================================
; MODULE: File Content Operations
; DESCRIPTION:
; What each read and write of the Windows file system adapter leaves on the disk,
; byte by byte, and what it answers when the path, the open, the write or the flush
; refuses. A partial write reported as a success is lost user data.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\scratch_folder.ahk

; A result compared with its type: a refusal is false or 0, never an empty text.
_FileCon_Refused(Value, Message) {
	AssertTrue(Value is Integer && Value == 0, Message . " - answers false")
}

_FileCon_Accepted(Value, Message) {
	AssertTrue(Value is Integer && Value == 1, Message . " - answers true")
}





; ========================
; ========================
; ======= 1/ Paths =======
; ========================
; ========================

_FileCon_Paths() {
	for Path in ["a", " ", "C:\x", "a" . Chr(1)]
		AssertTrue(FSPathIsAdmissible(Path), "a text without NUL")
	Bad := ["", 5, 0, [], "a" . Chr(0), Chr(0) . "a", "C:\a.txt" . Chr(0) . "b"]
	for Path in Bad {
		AssertFalse(FSPathIsAdmissible(Path), "no path, case " . A_Index)
		_FileCon_Refused(FSRead(Path), "read " . A_Index)
		_FileCon_Refused(FSWrite(Path, "x"), "write " . A_Index)
		_FileCon_Refused(FSWriteDurable(Path, "x"), "durable write " . A_Index)
		_FileCon_Refused(FSAppend(Path, "x"), "append " . A_Index)
		_FileCon_Refused(FSExists(Path), "exists " . A_Index)
		_FileCon_Refused(FSDelete(Path), "delete " . A_Index)
		_FileCon_Refused(FSWriteCreateDurable(Path, "x"), "create " . A_Index)
		_FileCon_Refused(FSWriteCreateNewDurable(Path, "x"), "create new " . A_Index)
		_FileCon_Refused(FSReadBounded(Path, 5), "bounded read " . A_Index)
		_FileCon_Refused(FSReadUtf8Exact(Path), "exact read " . A_Index)
		_FileCon_Refused(FSConfigReadUtf8Exact(Path), "configuration read " . A_Index)
		_FileCon_Refused(FSIsReparsePoint(Path), "link " . A_Index)
		_FileCon_Refused(FSSameBytes(Path, A_ScriptFullPath), "first of two files " . A_Index)
		_FileCon_Refused(FSSameBytes(A_ScriptFullPath, Path), "second of two files " . A_Index)
		AssertEqual(-1, FSSize(Path), "size " . A_Index)
		AssertEqual("", FSOpenRead(Path), "streamed read " . A_Index)
		AssertEqual("", FSOpenWrite(Path), "streamed write " . A_Index)
		AssertFalse(FSReadRange(Path, 0, 1)["ok"], "range " . A_Index)
		for Fn in [FSReadStrict, FSReadBytesStrict, FSOpenReadStrict, FSStrictExists, FSDeleteStrict, FSOpenExclusiveGuard,
				FSResolveAbsolutePath, FSCreateDirectoryExclusiveStrict, FSEnsureDirectoryStrict]
			AssertEqual("ValueError", CoreThrownType(Fn, Path), Fn.Name . " " . A_Index)
		AssertEqual("ValueError", CoreThrownType(FSOpenStrict, Path, "r"))
		AssertEqual("ValueError", CoreThrownType(FSWriteBytesStrict, Path, Buffer(1)))
	}
}
Test("file content: a path with a NUL, or that is no text, reaches no native call", _FileCon_Paths)





; ========================
; ========================
; ======= 2/ Reads =======
; ========================
; ========================

_FileCon_Reads(Folder) {
	Marked := Folder . "\marked.txt", Missing := Folder . "\none.txt"
	CoreWriteHex(Marked, "efbbbf61c3a9")
	AssertEqual("a" . Chr(0xE9), FSRead(Marked), "a plain read takes the mark away")
	AssertEqual("a" . Chr(0xE9), FSReadStrict(Marked), "a strict read takes the mark away")
	AssertEqual(Chr(0xFEFF) . "a" . Chr(0xE9), FSReadUtf8Exact(Marked), "an exact read keeps it")
	AssertEqual(6, FSReadBytesStrict(Marked).Size)
	AssertEqual(6, FSSize(Marked))
	AssertEqual(-1, FSSize(Missing), "an absent file has no size")
	_FileCon_Refused(FSRead(Missing), "an absent file")
	_FileCon_Refused(FSReadUtf8Exact(Missing), "an absent file, exactly")
	AssertEqual("OSError", CoreThrownType(FSReadStrict, Missing))
	AssertEqual("OSError", CoreThrownType(FSReadBytesStrict, Missing))
	AssertEqual("OSError", CoreThrownType(FSOpenStrict, Missing, "r"))
	_FileCon_Accepted(FSExists(Marked), "a file")
	_FileCon_Accepted(FSExists(Folder), "a folder")
	_FileCon_Refused(FSExists(Missing), "nothing")

	CoreWriteHex(Folder . "\plain.txt", "61c3a9")
	Stream := FSOpenRead(Folder . "\plain.txt")
	AssertEqual("a" . Chr(0xE9), Stream.Read(), "a stream reads UTF-8 without a mark")
	Stream.Close()
	AssertEqual("", FSOpenRead(Missing), "no stream of an absent file")
	Stream := FSOpenReadStrict(Marked)
	AssertEqual("a" . Chr(0xE9), Stream.Read(), "a strict reader is aware of it")
	Stream.Close()
	AssertEqual("OSError", CoreThrownType(FSOpenReadStrict, Missing))
	Stream := FSOpenStrict(Marked, "r", "UTF-8-RAW")
	AssertEqual("UTF-8", Stream.Encoding, "the asked encoding")
	Stream.Close()
	Stream := FSOpenStrict(Marked, "r")
	AssertEqual("UTF-8", Stream.Encoding, "without one, the mark decides")
	Stream.Close()
}
Test("file content: each reader treats the byte-order mark its own way", () => CoreScratchFolder(_FileCon_Reads))

_FileCon_ExactReads(Folder) {
	Path := Folder . "\a.txt"
	CoreWriteHex(Path, "")
	AssertEqual("", FSReadUtf8Exact(Path))
	AssertTrue(FSReadUtf8Exact(Path) is String, "an empty file is an empty text, not a refusal")
	for Hex in ["61ff", "c3", "c080", "eda080", "610062"] {
		CoreWriteHex(Path, Hex)
		_FileCon_Refused(FSReadUtf8Exact(Path), "bytes that no text gives back: " . Hex)
	}
	CoreWriteHex(Path, "61c3a90d0a")
	AssertEqual("a" . Chr(0xE9) . "`r`n", FSReadUtf8Exact(Path), "line ends included")
	_FileCon_Accepted(FSUtf8ExactMatches(Path, "a" . Chr(0xE9) . "`r`n"), "the same text")
	_FileCon_Refused(FSUtf8ExactMatches(Path, "A" . Chr(0xE9) . "`r`n"), "another case")
	_FileCon_Refused(FSUtf8ExactMatches(Path, 5), "a number")
	_FileCon_Refused(FSUtf8ExactMatches(Folder . "\none", ""), "an absent file is not an empty text")

	AssertEqual("a" . Chr(0xE9) . "`r`n", FSReadUtf8ExactBounded(Path, 5), "five bytes, exactly the bound")
	_FileCon_Refused(FSReadUtf8ExactBounded(Path, 4), "one byte above the bound")
	for Bound in [0, -1, "5", 5.0]
		_FileCon_Refused(FSReadUtf8ExactBounded(Path, Bound), "the bound " . Bound)

	; A writer still at work makes the read refuse instead of tearing.
	Writer := FileOpen(Path, "rw")
	_FileCon_Refused(FSReadUtf8Exact(Path), "a file open for writing")
	Writer.Close()
	AssertFalse(FileReadActivityBusy(Path), "no reader is left behind")
}
Test("file content: an exact read gives the bytes back or refuses", () => CoreScratchFolder(_FileCon_ExactReads))

_FileCon_BoundedReads(Folder) {
	Path := Folder . "\a.txt"
	CoreWriteHex(Path, "61c3a962")
	AssertEqual("a" . Chr(0xE9) . "b", FSReadBounded(Path, 4), "four bytes, exactly the bound")
	_FileCon_Refused(FSReadBounded(Path, 3), "three characters, but four bytes")
	for Bound in [0, -1, "x", ""]
		_FileCon_Refused(FSReadBounded(Path, Bound), "the bound <" . Bound . ">")
	_FileCon_Refused(FSReadBounded(Folder . "\none", 5), "an absent file")
	CoreWriteHex(Path, "")
	AssertTrue(FSReadBounded(Path, 1) is String, "an empty file is an empty text")
	FileDelete(Path)
	AssertEqual("", FileExist(Path), "the reader released the file")
}
Test("file content: a bounded read counts bytes", () => CoreScratchFolder(_FileCon_BoundedReads))

_FileCon_ConfigurationRead(Folder) {
	Path := Folder . "\a.txt", Error := 99
	CoreWriteHex(Path, "efbbbf61")
	AssertEqual(Chr(0xFEFF) . "a", FSConfigReadUtf8Exact(Path, &Error))
	AssertEqual(0, Error, "no opening error")
	_FileCon_Refused(FSConfigReadUtf8Exact(Folder . "\none", &Error), "an absent file")
	AssertEqual(2, Error, "is named by its Win32 error")
	_FileCon_Refused(FSConfigReadUtf8Exact(Folder . "\none\a", &Error), "an absent folder")
	AssertEqual(3, Error, "is named by its own")
	Writer := FileOpen(Path, "rw")
	_FileCon_Refused(FSConfigReadUtf8Exact(Path, &Error), "a file open for writing")
	AssertEqual(32, Error, "is a sharing violation")
	Writer.Close()
	CoreWriteHex(Path, "ff")
	_FileCon_Refused(FSConfigReadUtf8Exact(Path, &Error), "malformed bytes")
	AssertEqual(0, Error, "are no opening error")
	AssertFalse(FileReadActivityBusy(Path), "no reader is left behind")
}
Test("file content: a configuration read says why an opening failed",
	() => CoreScratchFolder(_FileCon_ConfigurationRead))

_FileCon_Classified(Folder) {
	Path := Folder . "\a.txt", Seen := []
	Report := (Category) => Seen.Push(Category)
	Absent := FSReadWithStatus(Path, Report)
	AssertEqual("absent", Absent["status"])
	AssertEqual("", Absent["content"] . Absent["detail"])
	AssertEqual("absent", FSReadWithStatus(Folder . "\none\a", Report)["status"], "an absent folder too")
	AssertEqual(0, Seen.Length, "absence is no failure")
	CoreWriteHex(Path, "61")
	Read := FSReadWithStatus(Path, Report)
	AssertEqual("ok", Read["status"])
	AssertEqual("a", Read["content"])
	AssertEqual("", Read["detail"])
	CoreWriteHex(Path, "ff")
	Broken := FSReadWithStatus(Path, Report)
	AssertEqual("error", Broken["status"])
	AssertEqual("", Broken["content"])
	AssertEqual("the source cannot be read", Broken["detail"])
	AssertEqual(1, Seen.Length)
	AssertEqual("the source cannot be read", Seen[1])
	AssertEqual("error", FSReadWithStatus(Path)["status"], "nobody needs to listen")
}
Test("file content: a classified read separates absent from unreadable",
	() => CoreScratchFolder(_FileCon_Classified))

_FileCon_Ranges(Folder) {
	Path := Folder . "\a.bin"
	CoreWriteHex(Path, "006100620000")
	Hex(Result) {
		Text := ""
		loop Result["buffer"].Size
			Text .= Format("{:02x}", NumGet(Result["buffer"], A_Index - 1, "UChar"))
		return Text
	}
	Middle := FSReadRange(Path, 1, 3)
	AssertTrue(Middle["ok"])
	AssertEqual("610062", Hex(Middle), "three bytes from the second")
	AssertEqual(0, Middle["nul_bytes"], "a NUL is kept unless asked")
	AssertEqual(6, Middle["snapshot"]["size"], "with the file they came from")
	Blanked := FSReadRange(Path, 0, 6, true)
	AssertEqual("206120622020", Hex(Blanked), "every NUL becomes a space")
	AssertEqual(4, Blanked["nul_bytes"])
	None := FSReadRange(Path, 6, 0, true)
	AssertTrue(None["ok"], "no byte is a range too")
	AssertEqual(0, None["nul_bytes"])
	Short := FSReadRange(Path, 4, 3)
	AssertFalse(Short["ok"], "a range past the end")
	AssertEqual(6, Short["snapshot"]["size"], "says of which file")
	FileDelete(Path)
	AssertEqual("", FileExist(Path), "the reader released the file")
	AssertEqual("OSError", CoreThrownType(FSReadRange, Path, 0, 1), "an absent file")
}
Test("file content: a byte range is exact", () => CoreScratchFolder(_FileCon_Ranges))





; =========================
; =========================
; ======= 3/ Writes =======
; =========================
; =========================

_FileCon_Writes(Folder) {
	for Name, Write in Map("plain", FSWrite, "durable", FSWriteDurable) {
		Path := Folder . "\" . Name
		_FileCon_Accepted(Write(Path, "a" . Chr(0xE9) . "`n"), Name)
		AssertEqual("61c3a90a", CoreFileHex(Path), Name . ": UTF-8, without a mark, the line end as given")
		_FileCon_Accepted(Write(Path, "b"), Name)
		AssertEqual("62", CoreFileHex(Path), Name . ": the former content is gone")
		_FileCon_Accepted(Write(Path, ""), Name)
		AssertEqual("", CoreFileHex(Path), Name . ": an empty text")
		CoreWriteHex(Path, "61")
		_FileCon_Accepted(Write(Path, 5), Name)
		AssertEqual("", CoreFileHex(Path), Name . ": a value that is no text writes none")
		_FileCon_Refused(Write(Folder . "\none\a", "x"), Name . ": an absent folder")
	}
	Path := Folder . "\log"
	_FileCon_Accepted(FSAppend(Path, "a"), "a new file")
	_FileCon_Accepted(FSAppend(Path, Chr(0xE9)), "an existing file")
	AssertEqual("61c3a9", CoreFileHex(Path), "keeps what it held")
	_FileCon_Accepted(FSAppend(Path, 5), "a value that is no text")
	AssertEqual("61c3a9", CoreFileHex(Path), "adds nothing")
	_FileCon_Refused(FSAppend(Folder . "\none\a", "x"), "an absent folder")
}
Test("file content: a write leaves exactly the text's UTF-8 bytes", () => CoreScratchFolder(_FileCon_Writes))

_FileCon_FailedWrites(Folder) {
	Path := Folder . "\a.txt"
	Failing := Map("refused", (Handle, Bytes, Count, &Written) => (Written := Count, false),
		"short", (Handle, Bytes, Count, &Written) => (Written := Count - 1, true),
		"thrown", (*) => _FileCon_Raise())
	for Name, WriteFn in Failing {
		for Kind, Write in Map("plain", (P, W) => FSWrite(P, "abc", 0, 0, W), "durable", (P, W) => FSWriteDurable(P, "abc", 0, 0, 0, W)) {
			CoreWriteHex(Path, "61")
			_FileCon_Refused(Write(Path, WriteFn), Kind . " write, " . Name)
			AssertEqual("", FileExist(Path), Kind . ": the partial file is removed, " . Name)
		}
		CoreWriteHex(Path, "61")
		_FileCon_Refused(_FSAppendComplete(Path, "abc", FileOpen, WriteFn), "append, " . Name)
		AssertEqual("61", CoreFileHex(Path), "an append never removes the user's file, " . Name)
	}
	Deleted := []
	Record := (Target) => Deleted.Push(Target)
	_FileCon_Refused(FSWrite(Path, "x", (*) => 0, Record), "an open that answers nothing")
	_FileCon_Refused(FSWriteDurable(Path, "x", (*) => 0, Record), "a durable open that answers nothing")
	_FileCon_Refused(FSWrite(Path, "x", (*) => _FileCon_Raise(), Record), "an open that throws")
	_FileCon_Refused(_FSAppendComplete(Path, "x", (*) => 0), "an append that opens nothing")
	AssertEqual(0, Deleted.Length, "a file this write did not open is not removed")
	AssertEqual("61", CoreFileHex(Path), "and keeps its bytes")
	for Flush in [(*) => false, (*) => "done", (*) => _FileCon_Raise()] {
		_FileCon_Refused(FSWriteDurable(Path, "x", 0, Record, Flush), "a flush that is not acknowledged, case " . A_Index)
		AssertEqual(A_Index, Deleted.Length, "removes the file, case " . A_Index)
		AssertEqual(Path, Deleted[A_Index])
	}
	; The handle is released before the removal: another writer can take the name.
	_FileCon_Accepted(FSWrite(Path, "y"), "after the failures")
}
_FileCon_Raise() {
	throw Error("disk")
}
Test("file content: a write the disk refuses is reported and leaves no partial file",
	() => CoreScratchFolder(_FileCon_FailedWrites))

_FileCon_Creations(Folder) {
	for Name, Create in Map("durable", FSWriteCreateDurable, "new", FSWriteCreateNewDurable) {
		Path := Folder . "\" . Name
		_FileCon_Accepted(Create(Path, "a" . Chr(0xE9)), Name)
		AssertEqual("61c3a9", CoreFileHex(Path), Name . ": the UTF-8 bytes, without a NUL")
		Again := Create(Path, "b")
		if Name == "new"
			AssertEqual("exists", Again, "a taken name is told")
		else
			_FileCon_Refused(Again, "a taken name")
		AssertEqual("61c3a9", CoreFileHex(Path), Name . ": the existing file is untouched")
		_FileCon_Accepted(Create(Path . "2", ""), Name . ": an empty file")
		AssertEqual("", CoreFileHex(Path . "2"))
		_FileCon_Refused(Create(Path . "3", 5), Name . ": a value that is no text")
		AssertEqual("", FileExist(Path . "3"), "creates nothing")
		_FileCon_Refused(Create(Folder . "\none\a", "x"), Name . ": an absent folder is no taken name")
	}
	AssertEqual("exists", FSWriteCreateNewDurable(Folder . "\durable", "x"))
}
Test("file content: a creation never replaces a file", () => CoreScratchFolder(_FileCon_Creations))

_FileCon_RawWrites(Folder) {
	Path := Folder . "\a.bin", Bytes := Buffer(3)
	NumPut("UChar", 0, "UChar", 10, "UChar", 255, Bytes)
	CoreWriteHex(Path, "6161616161")
	FSWriteBytesStrict(Path, Bytes)
	AssertEqual("000aff", CoreFileHex(Path), "every byte as given, nothing of the former file")
	AssertEqual("OSError", CoreThrownType(FSWriteBytesStrict, Folder . "\none\a", Bytes), "an absent folder")
	Stream := FSOpenWrite(Path)
	Stream.Write("a`n" . Chr(0xE9))
	Stream.Close()
	AssertEqual("610ac3a9", CoreFileHex(Path), "a stream writes UTF-8 without a mark")
	AssertEqual("", FSOpenWrite(Folder . "\none\a"), "no stream in an absent folder")
	Encoded := FSUtf8Bytes("a" . Chr(0x20AC))
	AssertEqual(4, Encoded.Size, "without the NUL")
	AssertEqual(0x61, NumGet(Encoded, 0, "UChar"))
	AssertEqual(0xAC, NumGet(Encoded, 3, "UChar"))
	AssertEqual(0, FSUtf8Bytes("").Size)
}
Test("file content: raw bytes and streams", () => CoreScratchFolder(_FileCon_RawWrites))

_FileCon_Encoding(Folder) {
	Path := Folder . "\a.txt", Calls := 0
	Wide := FileOpen(Path, "w", "UTF-16-RAW")
	_FileCon_Refused(_FSWriteUtf8Bytes(Wide, "a", (*) => (Calls += 1, true)), "a file of another encoding")
	Wide.Close()
	Narrow := FileOpen(Path, "w", "UTF-8-RAW")
	_FileCon_Accepted(_FSWriteUtf8Bytes(Narrow, "", (*) => (Calls += 1, false)), "an empty text")
	AssertEqual(0, Calls, "neither asks for a native write")
	Narrow.Close()
}
Test("file content: a write needs a UTF-8 file and skips an empty text",
	() => CoreScratchFolder(_FileCon_Encoding))

_FileCon_Flush(Folder) {
	Writer := FileOpen(Folder . "\a", "w"), Reader := 0
	_FileCon_Accepted(FSFlushFileBuffers(Writer), "a writable file")
	Writer.Close()
	for Value in [0, "text", {}]
		_FileCon_Refused(FSFlushFileBuffers(Value), "no file, case " . A_Index)
}
Test("file content: a flush needs an open file", () => CoreScratchFolder(_FileCon_Flush))
