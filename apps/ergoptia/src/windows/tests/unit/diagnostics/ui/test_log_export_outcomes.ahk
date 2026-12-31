; tests/unit/diagnostics/ui/test_log_export_outcomes.ahk

; ==============================================================================
; MODULE: Log Export Outcome Tests (Windows)
; DESCRIPTION:
; What an export says and leaves behind when it ends early, the folder it falls
; back to, and the driver's own Downloads and Explorer calls when none is given.
; ==============================================================================

#Requires AutoHotkey v2.0

_LXO_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	throw Error("nothing was refused")
}

_LXO_Refusals() {
	AssertEqual("Log export path cannot be quoted: C:\s\",
		_LXO_Message(() => LogExport_BuildTarCommand("C:\o.zip", "C:\s\", ["a"])))
	AssertEqual("Log export has no entry to archive.",
		_LXO_Message(() => LogExport_BuildTarCommand("C:\o.zip", "C:\s", [])))
	AssertEqual("Log export entry cannot be quoted: ../a",
		_LXO_Message(() => LogExport_BuildTarCommand("C:\o.zip", "C:\s", ["../a"])))
}
Test("log export: a refused argument is named (log-export-refused-argument)", _LXO_Refusals)

; An unknown folder must not become the working directory's own files.
_LXO_NoFolder() {
	Folder := _LEX_Folder("cwd"), Working := A_WorkingDir
	try {
		FileAppend("private", Folder . "private.txt")
		SetWorkingDir(Folder)
		AssertEqual(0, _LogExport_RegularFiles("").Length)
	} finally {
		SetWorkingDir(Working)
		DirDelete(Folder, true)
	}
}
Test("log export: a folder without a name lists nothing (log-export-no-folder)", _LXO_NoFolder)

_LXO_RefuseFolder() {
	throw Error("no known folder")
}

_LXO_DestinationBody() {
	Root := _LEX_Folder("fallback")
	try {
		Desktop := RTrim(Root, "\")
		AssertEqual(Desktop, _LogExport_Destination(() => Root . "absent", Root), "the Desktop loses its backslash")
		AssertContains(_LEXF_Logged(), "The Downloads folder does not exist; the archive goes to the Desktop.")
		AssertEqual(Desktop, _LogExport_Destination(_LXO_RefuseFolder, Desktop))
		AssertContains(_LEXF_Logged(),
			"The Downloads folder could not be resolved (no known folder); the archive goes to the Desktop.")
		for Missing in [Root . "absent", ""]
			AssertEqual("Neither the Downloads folder nor the Desktop exists.",
				_LXO_Message(_LogExport_Destination.Bind(() => "", Missing)), "<" . Missing . ">")
	} finally DirDelete(Root, true)
}
Test("log export: the Desktop fallback is logged, and refused when it is missing (log-export-fallback)",
	_LEX_Isolated.Bind(_LXO_DestinationBody))

; Runs one export that must fail with Reason; it owes no leftover warning.
_LXO_Fails(Change, Reason, State, LogsDir, DefaultDir, Destination) {
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Change.Call(Seams, State, Destination)
	Working := A_WorkingDir
	SetWorkingDir(State.Temp)
	try {
		FileAppend("mine", State.Temp . "mutated")
		AssertFalse(LogExport_Command(Seams), Reason)
		AssertTrue(FileExist(State.Temp . "mutated") != "", "a file the export did not write stays")
	} finally SetWorkingDir(Working)
	AssertContains(_LEXF_Logged(), "The logs could not be exported: " . Reason)
	AssertFalse(InStr(_LEXF_Logged(), "could not be removed"), "nothing was left, so nothing is missed: " . Reason)
}

_LXO_AlreadyThere(Seams, State, Destination) {
	FileAppend("older", Destination . LogExport_ArchiveName("20261125103000"))
}
_LXO_ArchiveExists(State, LogsDir, DefaultDir, Destination) {
	Final := RTrim(Destination, "\") . "\" . LogExport_ArchiveName("20261125103000")
	_LXO_Fails(_LXO_AlreadyThere, "an archive named '" . Final . "' already exists.",
		State, LogsDir, DefaultDir, Destination)
	AssertEqual("older", FileRead(Final), "the older archive is untouched")
}
Test("log export: an archive of the same name is kept and named (log-export-exists)",
	_LEXF_Run.Bind(_LXO_ArchiveExists))

_LXO_SilentTar(Code, Seams, State, Destination) {
	Seams["run_wait"] := (Command) => Code
}
Test("log export: a tar that fails before writing leaves only its code (log-export-tar-code)",
	_LEXF_Run.Bind(_LXO_Fails.Bind(_LXO_SilentTar.Bind(7), "tar.exe exited with code 7.")))
Test("log export: a tar that writes nothing is said so (log-export-tar-nothing)",
	_LEXF_Run.Bind(_LXO_Fails.Bind(_LXO_SilentTar.Bind(0), "tar.exe wrote no archive.")))

_LXO_BadClock(Seams, State, Destination) {
	Seams["now"] := () => Map()
}
Test("log export: a failure before the staging folder leaves nothing to remove (log-export-early)",
	_LEXF_Run.Bind(_LXO_Fails.Bind(_LXO_BadClock, "")))

_LXO_BlockedTemp(Seams, State, Destination) {
	FileAppend("a file", State.Temp . "blocked")
	Seams["temp_dir"] := State.Temp . "blocked\"
}
Test("log export: a staging folder that cannot be made is no leftover (log-export-staging-blocked)",
	_LEXF_Run.Bind(_LXO_Fails.Bind(_LXO_BlockedTemp, "")))

; A temporary folder that cannot be written is the reason given, even when the
; redaction could not be prepared either.
_LXO_NoStagingBody(State, LogsDir, DefaultDir, Destination) {
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	Asked := []
	_LXO_BlockedTemp(Seams, State, Destination)
	Seams["redaction_context"] := () => Asked.Push(1)
	AssertFalse(LogExport_Command(Seams))
	AssertEqual(0, Asked.Length, "no log is prepared without a folder to stage it in")
}
Test("log export: nothing is prepared before the staging folder exists (log-export-staging-first)",
	_LEXF_Run.Bind(_LXO_NoStagingBody))

_LXO_EmptyBody(State, LogsDir, DefaultDir, Destination) {
	loop files, LogsDir . "*"
		FileDelete(A_LoopFileFullPath)
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, RTrim(Destination, "\"))
	AssertTrue(LogExport_Command(Seams) != false)
	AssertContains(_LEXF_Logged(), "No log to export in '" . LogsDir . "'; the user is told.")
	AssertFalse(InStr(_LEXF_Logged(), "could not be removed"), "no staging folder was made")
}
Test("log export: an empty logs folder ends the export in the log too (log-export-empty-log)",
	_LEXF_Run.Bind(_LXO_EmptyBody))

; Replaces a function of the driver while Body runs.
_LXO_With(Fn, Double, Body) {
	Fn.DefineProp("Call", { Call: Double })
	try return Body.Call()
	finally Fn.DeleteProp("Call")
}

_LXO_DownloadsBody(State, LogsDir, DefaultDir, Destination) {
	Seams := _LEX_Seams(State, LogsDir, DefaultDir, "")
	Seams.Delete("downloads")
	Create := []
	Resolve := (Self, Reader := 0, MayCreate := false) => (Create.Push(MayCreate), RTrim(Destination, "\"))
	AssertTrue(_LXO_With(GetKnownFolderDownloads, Resolve, LogExport_Command.Bind(Seams)))
	AssertEqual(1, Create.Length)
	AssertEqual(true, Create[1], "a configured Downloads folder that is missing is made")
	AssertContains(State.Staging, State.Temp, "the copies are staged in the given folder")
	AssertTrue(FileExist(Destination . LogExport_ArchiveName("20261125103000")) != "")
}
Test("log export: the user's own Downloads folder is asked for (log-export-downloads)",
	_LEXF_Run.Bind(_LXO_DownloadsBody))

_LXO_RevealBody() {
	Shown := []
	AssertEqual(true, _LXO_With(LogExportFiles_SelectInExplorer, (Self, Path) => Shown.Push(Path),
		_LogExport_Reveal.Bind("C:\a.zip")))
	AssertEqual("C:\a.zip", Shown[1])
	Refuse(*) {
		throw Error("explorer refused")
	}
	AssertEqual(false, _LXO_With(LogExportFiles_SelectInExplorer, Refuse, _LogExport_Reveal.Bind("C:\a.zip")))
	AssertContains(_LEXF_Logged(), "Explorer could not be started: explorer refused.")
}
Test("log export: Explorer is shown the archive, and its refusal is logged (log-export-reveal)",
	_LEX_Isolated.Bind(_LXO_RevealBody))
