; tests/unit/core/logger/edges/test_append_refusals.ahk

; ==============================================================================
; MODULE: Log Append Refusal Tests
; DESCRIPTION:
; An append that cannot even begin: a file whose end cannot be read keeps every line
; it holds, and a path another append owns is named as the reason of the refusal.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\isolated_logger.ahk

_LgEd_InFolder(Body) {
	_LogIso_Run(_LgEd_WithFolder.Bind(Body))
}
_LgEd_WithFolder(Body, Probe) {
	Folder := _LgQs_Folder()
	try Body.Call(Folder, Probe)
	finally DirDelete(Folder, true)
}

_LgEd_UnreadPosition(Folder, Probe) {
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_OWNERS, _LOGGER_LAST_APPEND_FAILURE
	Path := Folder . "Sink.log", Position := File.Prototype.GetOwnPropDesc("Pos")
	FileAppend("prior", Path, "UTF-8-RAW")
	Reads := 0
	; The disk answers late: the first question about the end of the file fails.
	Ask(This) {
		if (++Reads == 1)
			throw OSError("not ready")
		return Position.Get.Call(This)
	}
	Open(Values*) {
		Opened := FileOpen(Values*)
		Opened.DefineProp("Pos", { get: Ask, set: Position.Set })
		return Opened
	}
	AssertEqual(false, _LoggerAppendComplete(Path, "new", false, Open))
	AssertEqual(1, Reads)
	AssertEqual("prior", FileRead(Path, "UTF-8"), "the lines already there are never erased")
	AssertEqual("write", _LOGGER_LAST_APPEND_FAILURE)
	AssertEqual(0, _LOGGER_APPEND_DEBTS.Count, "nothing was written, nothing is owed")
	AssertEqual(0, _LOGGER_APPEND_OWNERS.Count)
	AssertEqual(true, _LoggerAppendComplete(Path, "new"), "the file was closed: the next append gets it")
	AssertEqual("priornew", FileRead(Path, "UTF-8"))
}
Test("logger append: a file whose end cannot be read keeps its lines (append-refusals)", () => _LgEd_InFolder(_LgEd_UnreadPosition))

_LgEd_OwnedPath(Folder, Probe) {
	global _LOGGER_APPEND_OWNERS, _LOGGER_LAST_APPEND_FAILURE
	Path := Folder . "Sink.log"
	_LOGGER_APPEND_OWNERS[StrLower(Path)] := true
	AssertEqual(false, _LoggerAppendComplete(Path, "x"))
	AssertEqual("owner", _LOGGER_LAST_APPEND_FAILURE, "the refusal says another append has the file")
	AssertEqual("", FileExist(Path))
}
Test("logger append: a path another append owns is named as such (append-refusals)", () => _LgEd_InFolder(_LgEd_OwnedPath))
