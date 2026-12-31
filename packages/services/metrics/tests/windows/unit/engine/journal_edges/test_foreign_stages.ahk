; tests/unit/metrics/engine/journal_edges/test_foreign_stages.ahk

; ==============================================================================
; MODULE: Foreign Stage Tests
; DESCRIPTION:
; The cleaning of the temporary folder removes the unfinished reads of dead
; drivers. A file whose name only begins like theirs belongs to someone else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_FST_Kept(Home) {
	; No process has this number: its owner is gone
	Ours := "ergopti_studio_ngrams.stage.4294967280.01234567-89ab-cdef-0123-456789abcdef.1.json"
	Theirs := ["ergopti_backup.stage.4294967280.json", "ergopti_studio_ngrams.stage.4294967280.notes.1.json", Ours . ".bak"]
	FileAppend("read", Home.Root . Ours)
	for Name in Theirs
		FileAppend("mine", Home.Root . Name)
	AssertEqual(1, KLPF_ReapOrphanPrivateReads(RTrim(Home.Root, "\")))
	AssertEqual(0, FSExists(Home.Root . Ours), "the read of a driver that is gone")
	for Name in Theirs
		AssertEqual("mine", FileRead(Home.Root . Name), Name)
}
Test("Foreign stages: a file that only looks like a private read stays (foreign-stage-kept)", PrefetchHome_Run.Bind(_FST_Kept))
