; tests/unit/metrics/engine/journal/test_sealing.ahk

; ==============================================================================
; MODULE: Keystats Journal Sealing Tests
; DESCRIPTION:
; An encrypted data.sql went with typing rows written to today.log
; in clear, so the typed text and per-key events stayed readable on disk until
; the day's rollover (audit WM-002). These cases drive the real durable handoff
; into a real file, scan its bytes, then read it back through the real reader.
; ==============================================================================

#Requires AutoHotkey v2.0

_KJS_Path() {
	return A_Temp . "\ergopti_journal_sealing_" . A_ScriptHwnd . "_" . A_TickCount . ".log"
}

_KJS_Entry() {
	return Map("_event_id", 4242, "type", "typing", "timestamp", "2026-11-06 10:00:00",
		"app", "fixture.exe", "text", "zq-sealed-marker", "rich_text", "zq-sealed-marker",
		"events", [["z", 120, Map("k", "zq-per-key")]], "mouse_clicks", 0)
}

; Runs one real handoff of Entry into a fresh journal file.
; @returns {Map} The handoff receipt plus the file's text.
_KJS_Handoff(Path, Entry) {
	SavedPending := Keystats._pending_entries
	FileObject := 0
	try {
		FileObject := FileOpen(Path, "w", "UTF-8-RAW")
		Keystats._pending_entries := [Entry]
		Result := _KL_JournalPendingEntries(Map("owner", KL_JournalOwner(), "open", (*) => FileObject))
		Result["pending"] := Keystats._pending_entries.Length
		FileObject.Close(), FileObject := 0
		Result["disk"] := FileRead(Path, "UTF-8")
		return Result
	} finally {
		Keystats._pending_entries := SavedPending
		if IsObject(FileObject)
			FileObject.Close()
	}
}

_KJS_SealedOnDisk() {
	Path := _KJS_Path()
	try {
		OpenVault_Attach()
		Entry := _KJS_Entry()
		Result := _KJS_Handoff(Path, Entry)
		AssertTrue(Result["ok"] && Result["journaled"] = 1, "the sealed row must be journaled")
		AssertFalse(InStr(Result["disk"], "zq-sealed-marker"), "typed text must not reach today.log in clear")
		AssertFalse(InStr(Result["disk"], "zq-per-key"), "per-key events must not reach today.log in clear")
		AssertContains(Result["disk"], KL_VAULT_MARKER . ":", "the literal fields must be envelopes")
		AssertEqual("zq-sealed-marker", Entry["text"], "the accepted RAM entry stays in clear for SQL")
		AssertFalse(Entry.Has("_sealed"), "sealing works on a clone")

		Read := _KL_ReadJournalEvents(Path, 0, 100)
		AssertTrue(Read["ok"] && Read["entries"].Length = 1, "the sealed row must read back")
		Back := Read["entries"][1]
		AssertEqual("zq-sealed-marker", Back["text"])
		AssertEqual("zq-sealed-marker", Back["rich_text"])
		AssertEqual("zq-per-key", Back["events"][1][3]["k"], "per-key events must decode back")
		AssertEqual(4242, Back["_event_id"])
		AssertFalse(Back.Has("_sealed"), "the reader returns the ordinary journal form")
	} finally {
		OpenVault_Detach()
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("keystats journal: encryption seals typed text and events in today.log (keystats-journal-sealing)",
	_KJS_SealedOnDisk)

; Control: the byte scan above can see the marker, so its absence means sealing.
_KJS_ClearWhenDisabled() {
	Path := _KJS_Path()
	try {
		OpenVault_Detach()
		Result := _KJS_Handoff(Path, _KJS_Entry())
		AssertTrue(Result["ok"])
		AssertContains(Result["disk"], "zq-sealed-marker", "without encryption the journal stays plain")
		AssertFalse(InStr(Result["disk"], "_sealed"))
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("keystats journal: encryption off keeps the plain journal (keystats-journal-sealing)",
	_KJS_ClearWhenDisabled)

; A row sealed before the vault closed must not hold back the ones after it, and
; comes back once the vault opens.
_KJS_UnreadableRowIsSetAside() {
	Path := _KJS_Path()
	SavedPending := Keystats._pending_entries, SavedNext := Keystats.next_event_id
	try {
		OpenVault_Attach()
		AssertTrue(_KJS_Handoff(Path, _KJS_Entry())["ok"])
		Sealed := FileRead(Path, "UTF-8")
		_KL_Vault_Lock("store-corrupt")
		FileAppend('{"type":"typing","_event_id":4243,"text":"after"}`n', Path, "UTF-8-RAW")
		loop 2 {
			Read := _KL_ReadJournalEvents(Path, 0, 100)
			AssertTrue(Read["ok"] && Read["eof"], "the journal is not held")
			AssertEqual(1, Read["entries"].Length)
			AssertEqual("after", Read["entries"][1]["text"])
		}
		AssertEqual(Sealed, FileRead(Path . KL_SET_ASIDE_SUFFIX, "UTF-8"), "its exact line is kept, once")
		Calls := 0
		KL_SetAside_TakeBack(Path, () => (Calls += 1, Map("ok", true)))
		AssertEqual(0, Calls, "nothing goes back while the vault is closed")

		OpenVault_Attach()
		Keystats._pending_entries := [], Keystats.next_event_id := 9000
		KL_SetAside_TakeBack(Path, () => Map("ok", false))
		AssertEqual(0, Keystats._pending_entries.Length, "a refused journal leaves them in the file alone")
		AssertEqual(Sealed, FileRead(Path . KL_SET_ASIDE_SUFFIX, "UTF-8"))
		KL_SetAside_TakeBack(Path, () => (Calls += 1, Map("ok", true)))
		AssertEqual(1, Calls)
		Back := Keystats._pending_entries[1]
		AssertEqual("zq-sealed-marker", Back["text"])
		AssertEqual("2026-11-06 10:00:00", Back["timestamp"])
		AssertTrue(Back["_event_id"] >= 9000, "its former identity may have been given again")
		AssertEqual("", FileRead(Path . KL_SET_ASIDE_SUFFIX, "UTF-8"))
		KL_SetAside_TakeBack(Path, () => (Calls += 1, Map("ok", true)))
		AssertEqual(1, Calls, "a finished pass is not repeated")
	} finally {
		Keystats._pending_entries := SavedPending, Keystats.next_event_id := SavedNext
		KLSetAside.settled := ""
		OpenVault_Detach()
		for File in [Path, Path . KL_SET_ASIDE_SUFFIX]
			if FileExist(File)
				FileDelete(File)
	}
}
Test("keystats journal: a sealed row a closed vault cannot open is set aside and given back (vault-always)",
	_KJS_UnreadableRowIsSetAside)

_KJS_UnkeptRowHoldsCheckpoint() {
	Path := _KJS_Path()
	try {
		OpenVault_Attach()
		AssertTrue(_KJS_Handoff(Path, _KJS_Entry())["ok"])
		_KL_Vault_Lock("store-corrupt")
		DirCreate(Path . KL_SET_ASIDE_SUFFIX)
		Lines := []
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try Read := _KL_ReadJournalEvents(Path, 0, 100)
		finally LoggerClearTestSink()
		AssertContains(Lines[Lines.Length], "Checkpoint unchanged.", "the reason is said")
		AssertFalse(Read["ok"], "a sealed row that is kept nowhere must not be acknowledged")
		AssertEqual(0, Read["offset"], "the checkpoint stays before the unreadable row")
	} finally {
		OpenVault_Detach()
		DirDelete(Path . KL_SET_ASIDE_SUFFIX)
		FileDelete(Path)
	}
}
Test("keystats journal: a row that cannot be set aside keeps the checkpoint (keystats-journal-sealing)",
	_KJS_UnkeptRowHoldsCheckpoint)
