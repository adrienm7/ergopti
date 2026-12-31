; tests/fixtures/core/lifecycle/entry_probe_files.ahk

; ==============================================================================
; MODULE: The Personal Shortcuts The Entry Publishes
; DESCRIPTION:
; Calls, in a booted driver, the functions of the entry file that create the
; personal shortcuts file and its forwarding stub, on real files and with
; writers that refuse.
; ==============================================================================

#Requires AutoHotkey v2.0

EntryProbe_Data() => EnvGet("ENTRY_PROBE_DATA")

EntryProbe_FilesChecks() {
	EntryProbe.Trap := true
	EntryProbe_AllowReload()
	EntryProbe_Creation()
	EntryProbe_Refusals()
	EntryProbe_Publication()
	EntryProbe.Trap := false
}

EntryProbe_Outcome(Work) {
	try
		return String(Work())
	catch EntryProbeEnd as Ended
		return Ended.Kind . " " . Ended.Code
	catch TypeError
		return "type"
}

EntryProbe_AllowReload() {
	Table := ""
	for Compiled in [0, 1]
		for Smoke in [0, 1]
			Table .= EntryProbe_Outcome(_PersonalShortcutsBootAllowsReload.Bind(Compiled, Smoke))
	EntryFact("allow_reload", Table)
	Bad := ""
	for Pair in [[2, 0], [-1, 0], ["0", 0], [1.0, 0], [0, 2], [0, -1], [0, "1"], [0, 0.0]]
		Bad .= EntryProbe_Outcome(_PersonalShortcutsBootAllowsReload.Bind(Pair[1], Pair[2])) . ";"
	EntryFact("allow_reload_refused", Bad)
}

EntryProbe_Read(Path) => FileExist(Path) ? FileRead(Path, "UTF-8-RAW") : "absent"
EntryProbe_Stub() => A_ScriptDir . "\_generated\personal_shortcuts.ahk"

; A first call creates the file and the stub; a second finds both and changes nothing.
EntryProbe_Creation() {
	Path := EntryProbe_Data() . "\made\deeper\mine.ahk"
	EntryProbe.Said := []
	EntryFact("create_reloads", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path)))
	EntryFact("create_reload_said", EntryProbe.Said.Length)
	EntryFact("create_bom", EntryProbe_FirstBytes(Path))
	EntryFact("create_template", SubStr(FileRead(Path, "UTF-8"), 1) == PersonalShortcutsTemplate() ? 1 : 0)
	Stub := FileRead(EntryProbe_Stub(), "UTF-8")
	EntryFact("stub_bom", EntryProbe_FirstBytes(EntryProbe_Stub()))
	EntryFact("stub_text", StrReplace(Stub, Path, "<personal>"))
	Kept := FileGetTime(EntryProbe_Stub(), "M")
	EntryProbe.Said := []
	EntryFact("again", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path)))
	EntryFact("again_said", EntryProbe.Said.Length)
	; The stub lost, then edited: each is rewritten, and only a caller that allows it reloads.
	FileDelete(EntryProbe_Stub())
	EntryProbe.Said := []
	EntryFact("lost_stub_quiet", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path, false)))
	EntryFact("lost_stub_said", EntryProbe.Said.Length . " " . (FileExist(EntryProbe_Stub()) ? 1 : 0))
	FileDelete(EntryProbe_Stub()), FileAppend("; other`n", EntryProbe_Stub(), "UTF-8")
	EntryFact("edited_stub", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path)))
}

EntryProbe_FirstBytes(Path) {
	Raw := FileRead(Path, "RAW")
	return Raw.Size >= 3 ? NumGet(Raw, 0, "UChar") . " " . NumGet(Raw, 1, "UChar") . " " . NumGet(Raw, 2, "UChar") : "short"
}

EntryProbe_Refusals() {
	EntryFact("empty_path", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind("")))
	EntryFact("number_path", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(5)))
	Path := EntryProbe_Data() . "\refused.ahk"
	EntryFact("writer_refused", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path, false, (*) => 0)))
	EntryFact("writer_refused_file", FileExist(Path) ? 1 : 0)
	Stub := FileRead(EntryProbe_Stub(), "UTF-8-RAW")
	FileAppend("x", Path)
	FileDelete(EntryProbe_Stub())
	EntryFact("stub_refused", EntryProbe_Outcome(EnsurePersonalShortcutsFile.Bind(Path, false, (*) => 0)))
	EntryFact("stub_refused_file", FileExist(EntryProbe_Stub()) ? 1 : 0)
	; A caller that holds Critical gets it back, and the work runs without it.
	Seen := []
	Previous := Critical(30)
	EnsurePersonalShortcutsFile(EntryProbe_Data() . "\critical.ahk", false, (Stage, Content) => (Seen.Push(A_IsCritical), 0))
	After := A_IsCritical
	Critical(Previous)
	EntryFact("critical", (Seen.Length ? Seen[1] : "unseen") . " " . After)
}

; The publication itself: every refusal leaves neither the target nor its stage.
EntryProbe_Publication() {
	Dir := EntryProbe_Data() . "\publish"
	DirCreate(Dir)
	Path := Dir . "\file.ahk"
	Stages := []
	Keep := (Stage, Content) => (Stages.Push(Stage), FileAppend(Content, Stage, "UTF-8-RAW"), 1)
	Read := (File) => FileRead(File, "UTF-8-RAW")
	Publish := (Writer, Replace := 0, Reader := Read, Create := false, Text := "body")
		=> EntryProbe_Outcome(_PersonalShortcutsPublishFile.Bind(Path, Text, Writer, Replace, Reader, Create))
	Left := () => (FileExist(Path) ? 1 : 0) . " " . EntryProbe_Count(Dir)
	EntryFact("publish_two", Publish.Call((*) => 2) . " " . Left.Call())
	EntryFact("publish_text", Publish.Call((*) => "1") . " " . Left.Call())
	EntryFact("publish_mismatch", Publish.Call(Keep, , (*) => "bod") . " " . Left.Call())
	EntryFact("publish_unread", Publish.Call(Keep, , (*) => 0) . " " . Left.Call())
	EntryFact("publish_replace_refused", Publish.Call(Keep, (*) => 0) . " " . Left.Call())
	EntryFact("publish_replace_text", Publish.Call(Keep, (*) => "1") . " " . Left.Call())
	EntryProbe_Leases(Path, Publish, Keep, Left)
	EntryProbe_Races(Path, Publish, Keep, Left, Stages)
}

EntryProbe_Races(Path, Publish, Keep, Left, Stages) {
	Seen := []
	EntryFact("publish_done", Publish.Call(Keep, (Stage, Target, Create) => (Seen.Push(Create), FileMove(Stage, Target, 1), 1)) . " " . Left.Call())
	EntryFact("publish_create_flag", Seen[1])
	EntryFact("publish_replaced", Publish.Call(Keep, , , false, "newer") . " " . FileRead(Path, "UTF-8"))
	FileDelete(Path)
	EntryFact("publish_real", _PersonalShortcutsPublishFile(Path, "own") . " " . FileRead(Path, "UTF-8"))
	; Another process created it first: its file is kept and counts as done.
	EntryFact("publish_lost_race", Publish.Call(Keep, (*) => 0, , true) . " " . FileRead(Path, "UTF-8") . " " . Left.Call())
	EntryFact("publish_over_existing", _PersonalShortcutsPublishFile(Path, "late", , , , true) . " " . FileRead(Path, "UTF-8"))
	FileDelete(Path)
	EntryFact("publish_no_file_after_race", Publish.Call(Keep, (*) => 0, , true) . " " . Left.Call())
	Two := Stages[Stages.Length] != Stages[Stages.Length - 1] ? 1 : 0
	EntryFact("publish_stage_unique", Two)
	Shape := RegExMatch(Stages[1], "\\file\.ahk\.\d{14}\." . A_ScriptHwnd . "\.\d+\.\d+\.stage$") ? 1 : 0
	EntryFact("publish_stage_shape", Shape)
}

EntryProbe_Leases(Path, Publish, Keep, Left) {
	Held := _ConfigWriteLeaseTryAcquire(Path, "test")
	EntryFact("publish_held", Publish.Call(Keep) . " " . Left.Call())
	_ConfigWriteLeaseRelease(Held)
	; The lease is lost while the stage is written.
	Lose := (Stage, Content) => (FileAppend(Content, Stage, "UTF-8-RAW"),
		EntryReplace(_ConfigWriteLeaseOwns, (*) => (_ConfigWriteLeaseOwns.DeleteProp("Call"), false)), 1)
	EntryFact("publish_lease_lost", Publish.Call(Lose) . " " . Left.Call())
	Again := _ConfigWriteLeaseTryAcquire(Path, "test")
	EntryFact("publish_lease_free", IsObject(Again) ? 1 : 0)
	if IsObject(Again)
		_ConfigWriteLeaseRelease(Again)
}

EntryProbe_Count(Dir) {
	Count := 0
	Loop Files Dir . "\*.stage"
		Count += 1
	return Count
}
