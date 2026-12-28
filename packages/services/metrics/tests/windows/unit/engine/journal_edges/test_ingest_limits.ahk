; tests/unit/metrics/engine/journal_edges/test_ingest_limits.ahk

; ==============================================================================
; MODULE: Ingestion Limit Tests
; DESCRIPTION:
; What an ingestion pass takes for a pause of the keyboard: a driver that saw no key
; since its start is not typed on, however short a time the computer has been on, and a
; pause of exactly the limit is one. The state it starts from is UTF-8 text, whatever
; encoding the script reads other files in.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk
#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body with one limit longer than the computer has been on, as it is just after
; the computer starts.
_IGL_JustStarted(Limit, Body) {
	Usual := KeystatsConst.%Limit%
	KeystatsConst.%Limit% := A_TickCount * 2
	try Body.Call()
	finally KeystatsConst.%Limit% := Usual
}

_IGL_NothingTyped(Home) {
	Ask(LastTick) {
		Keystats._pending_entries := [JournalHome_Entry(Keystats.next_event_id++)]
		KLHook.last_tick := LastTick, Keystats._journal_handoff_tick := 0
		return KL_IngestOnce().Get("reason", "stored")
	}
	_IGL_JustStarted("INGEST_IDLE_MS", () => (
		AssertEqual("stored", Ask(0), "no key was struck: there is no pause to wait for"),
		AssertEqual("typing", Ask(A_TickCount), "a key makes it wait")))
}
Test("Ingestion limits: a driver that saw no key does not wait for a pause (ingest-limits)",
	JournalHome_Run.Bind(_IGL_NothingTyped))

; One pass that stores a row, over an open page that reads news when it is told to.
; @returns {String} The reads it started.
_IGL_Stored(Home) {
	KLPFWorker.jobs := Map()
	Dashboard_Window(Home, "apps", 1, "first_paint_done", true, "full_build_done", true)
	Keystats._pending_entries := [JournalHome_Entry(Keystats.next_event_id++)]
	AssertTrue(KL_IngestOnce(true)["ok"])
	return RegExReplace(PrefetchHome_Jobs(), ":\d+$")
}

_IGL_PageNews(Journal, Home) {
	KLWV.metrics_dir := Home.Root
	_IGL_JustStarted("INGEST_LIVE_PUSH_IDLE_MS", () => (
		AssertEqual("apps:prefetch:live", _IGL_Stored(Home), "no key was struck: the page reads the row at once"),
		KLHook.last_tick := A_TickCount,
		AssertEqual("", _IGL_Stored(Home), "a key puts the read off")))
	; The clock can move on between its two readings, which makes the pause look shorter
	Read := ""
	KLHook.DefineProp("last_tick", {Get: (*) => A_TickCount - KeystatsConst.INGEST_LIVE_PUSH_IDLE_MS})
	try loop 20
		Read := _IGL_Stored(Home)
	until Read != ""
	finally KLHook.DefineProp("last_tick", {Value: 0})
	AssertEqual("apps:prefetch:live", Read, "a pause of the limit is long enough")
}
Test("Ingestion limits: an open page reads the new rows once the keyboard rests (ingest-limits)",
	JournalHome_Run.Bind((Journal) => Dashboard_Run(_IGL_PageNews.Bind(Journal))))

_IGL_StateEncoding(Home) {
	Keystats.next_event_id := 42
	AssertTrue(KL_SaveState())
	Keystats.next_event_id := 1
	Usual := A_FileEncoding
	FileEncoding("UTF-16")
	try AssertTrue(KL_LoadState())
	finally FileEncoding(Usual)
	AssertEqual(42, Keystats.next_event_id)
}
Test("Ingestion limits: the saved state is read as UTF-8 whatever the script reads in (ingest-limits)",
	JournalHome_Run.Bind(_IGL_StateEncoding))
