; tests/unit/core/fs/edges/test_folder_close_raises.ahk

; ==============================================================================
; MODULE: A Folder Whose Close Raises
; DESCRIPTION:
; An owned publication closes the new file, then its folder. When the second close
; raises, the good answer of the first one is not taken for it: the publication is
; reported as written, not as durable.
; ==============================================================================

#Requires AutoHotkey v2.0

_FCR_Raises() {
	Dir := A_Temp . "\test_folder_close_raises_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	Path := Dir . "\settings.toml", Kinds := ""
	Close(_This, Handle, Kind) {
		Kinds .= Kind . " "
		Closed := DllCall("kernel32\CloseHandle", "Ptr", Handle, "Int") != 0
		if Kind == "folder"
			throw Error("close raised")
		return Closed
	}
	try {
		_FSCloseOwnedText.DefineProp("Call", { Call: Close })
		try Saved := FSWriteReplaceOwned(Path, "new", ".stage", &Detail, , , , , &Publication)
		finally _FSCloseOwnedText.DeleteProp("Call")
		AssertEqual("stage folder ", Kinds, "both are closed, the new file first")
		AssertExact(0, Saved, "the publication is not acknowledged")
		AssertExact("; owned text folder close was not acknowledged", Detail)
		AssertTrue(Publication.renamed == true && Publication.durable == false, "written, but not known as durable")
		AssertEqual("new", FileRead(Path, "UTF-8-RAW"))
	} finally DirDelete(Dir, true)
}
Test("owned publication: a folder whose close raises is not durable (folder-close-raises)", _FCR_Raises)
