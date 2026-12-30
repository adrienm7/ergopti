; tests/fixtures/core/lifecycle/entry_probe_messages.ahk

; ==============================================================================
; MODULE: What Is Told About The Personal Shortcuts
; DESCRIPTION:
; Calls the same functions as entry_probe_files.ahk and records what the log says
; of each outcome, and which files are read, written and published on the way.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Work with the log recorded, and reports its result followed by its lines.
EntryProbe_Told(Name, Work) {
	Lines := ""
	Loggers := Map("info", LoggerInfo, "warn", LoggerWarn, "error", LoggerError)
	; A timer can speak meanwhile, since this function leaves Critical: the window of an
	; error the boot logged under Wine is the one that is due by then.
	Note := (Level, Source, Message, Values*) => Lines .= Source == "ErrorDialog"
		? "" : "|" . Level . " " . Format(Message, Values*)
	for Level, Logger in Loggers
		EntryReplace(Logger, Note.Bind(Level))
	try
		Outcome := EntryProbe_Outcome(Work)
	finally
		for , Logger in Loggers
			Logger.DeleteProp("Call")
	Lines := StrReplace(StrReplace(Lines, EntryProbe_Stub(), "<stub>"), EntryProbe_Data(), "<data>")
	EntryFact(Name, RegExReplace(Outcome . Lines, "\.\d{14}\.\d+\.\d+\.\d+\.stage", ".<stage>"))
}

EntryProbe_MessageChecks() {
	EntryProbe.Trap := true
	for Pair in [[2, 0], [0, 2]] {
		try
			_PersonalShortcutsBootAllowsReload(Pair[1], Pair[2])
		catch TypeError as Refused
			EntryFact("capability_refused", Refused.Message)
	}
	EntryProbe_CreationTold()
	EntryProbe_StubTold()
	EntryProbe_PublicationTold()
	EntryProbe_CompiledTold()
	EntryProbe.Trap := false
}

EntryProbe_CreationTold() {
	Refuse := (*) => 0
	EntryProbe_Told("told_empty_path", EnsurePersonalShortcutsFile.Bind(""))
	; At the root of the disk there is no folder to create.
	EntryProbe_Told("told_root", EnsurePersonalShortcutsFile.Bind("\ergopti_entry_probe.ahk", false, Refuse))
	Path := EntryProbe_Data() . "\told\mine.ahk"
	EntryProbe_Told("told_created", EnsurePersonalShortcutsFile.Bind(Path, false))
	EntryProbe_Told("told_unchanged", EnsurePersonalShortcutsFile.Bind(Path, false, Refuse))
	EntryFact("stub_exact", StrReplace(FileRead(EntryProbe_Stub(), "UTF-8"), Path, "<personal>"))
	; The file lost while its stub is right: the new file is what asks for the reload.
	FileDelete(Path)
	EntryProbe_Told("told_file_lost", EnsurePersonalShortcutsFile.Bind(Path))
}

EntryProbe_StubTold() {
	Path := EntryProbe_Data() . "\told\mine.ahk"
	; Only the bytes keep the mark: FileOpen drops it, even as UTF-8-RAW.
	Raw := (File) => StrGet(FileRead(File, "RAW"), "UTF-8")
	Unread := (File) => (Reads.Push(File), 0)
	Reads := [], Flags := ""
	; A reader that keeps the byte order mark finds the same stub.
	EntryProbe_Told("told_marked_stub", EnsurePersonalShortcutsFile.Bind(Path, false, (*) => 0, 0, Raw))
	EntryProbe_Told("told_stub_refused", EnsurePersonalShortcutsFile.Bind(Path, false, (*) => 0, 0, Unread))
	EntryFact("stub_reads", Reads.Length == 1 && Reads[1] == EntryProbe_Stub() ? 1 : 0)
	FileDelete(EntryProbe_Stub()), FileDelete(Path)
	Reads := []
	Move := (Stage, Target, Create) => (Flags .= Create, FileMove(Stage, Target), 1)
	Ensured := EntryOriginal(FSEnsureDirectoryStrict), Folders := ""
	EntryReplace(FSEnsureDirectoryStrict, (Folder) => (Folders .= Folder . ";", Ensured(Folder)))
	Seen := (File) => (Reads.Push(File), Raw(File))
	EntryProbe_Told("told_both", EnsurePersonalShortcutsFile.Bind(Path, false, 0, Move, Seen))
	FSEnsureDirectoryStrict.DeleteProp("Call")
	; Two stages are read back; the stub that does not exist is not.
	EntryFact("both_reads", Reads.Length)
	EntryFact("both_create_only", Flags)
	EntryFact("both_folders", StrReplace(Folders, A_ScriptDir, "<driver>"))
}

EntryProbe_PublicationTold() {
	Dir := EntryProbe_Data() . "\told_publish"
	DirCreate(Dir)
	Path := Dir . "\file.ahk", Kind := ""
	Keep := (Stage, Content) => (FileAppend(Content, Stage, "UTF-8-RAW"), 1)
	Look := (*) => (Kind := _ConfigWriteLeaseState().owners[_ConfigWriteLeaseKey(Path)].kind, 0)
	Tell := (Name, Writer, Replace := 0, Reader := 0)
		=> EntryProbe_Told(Name, _PersonalShortcutsPublishFile.Bind(Path, "body", Writer, Replace, Reader))
	Held := _ConfigWriteLeaseTryAcquire(Path, "test")
	Tell("told_held", Keep)
	_ConfigWriteLeaseRelease(Held)
	Tell("told_not_written", Look)
	EntryFact("lease_kind", Kind)
	Tell("told_other_text", Keep, 0, (*) => "Xy")
	Tell("told_no_text", Keep, 0, (*) => 0)
	Tell("told_empty_text", Keep, 0, (*) => "")
	Tell("told_not_moved", Keep, (*) => 0)
	Lose := (Stage, Content) => (Keep(Stage, Content),
		EntryReplace(_ConfigWriteLeaseOwns, (*) => (_ConfigWriteLeaseOwns.DeleteProp("Call"), false)), 1)
	Tell("told_lease_lost", Lose)
}

; A compiled driver has no folder of its own to write in: its stub goes to the user's.
EntryProbe_CompiledTold() {
	Path := EntryProbe_Data() . "\told\compiled.ahk"
	FileAppend("; mine`n", Path, "UTF-8")
	Before := FileRead(EntryProbe_Stub(), "RAW")
	AppData := EnvGet("LOCALAPPDATA"), Profile := EnvGet("USERPROFILE")
	EntryProbe_Told("told_compiled", EntryProbe_CompiledEnsure.Bind(Path, false))
	After := FileRead(EntryProbe_Stub(), "RAW")
	EntryFact("compiled_source_stub_kept", StrGet(Before, Before.Size, "CP0") == StrGet(After, After.Size, "CP0") ? 1 : 0)
	try {
		EnvSet("LOCALAPPDATA", ""), EnvSet("USERPROFILE", "")
		EntryProbe_Told("told_compiled_homeless", EntryProbe_CompiledEnsure.Bind(Path, false))
	} finally
		EnvSet("LOCALAPPDATA", AppData), EnvSet("USERPROFILE", Profile)
}
