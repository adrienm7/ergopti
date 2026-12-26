; tests/fixtures/metrics/journal/torn_tail_body.ahk

; ==============================================================================
; MODULE: Journal Torn Tail Cases
; DESCRIPTION:
; A power cut leaves the last line of today.log unfinished. The next start ends that
; line: what follows is recorded again, and the day can change.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

DEVICE := "01234567-89ab-cdef-0123-456789abcdef"

Line(Number) => KL_JsonEncode(Map("type", "system_event", "_event_id", Number, "timestamp", KL_NowTimestamp(), "action", "mark" . Number))

; Starts over a journal holding this text, read up to Offset, of this day.
Started(Text, Offset := 0, Day := KL_Today(), Encoding := "UTF-8-RAW") {
	Keystats.initialized := false, Keystats.today_log_offset := 0, Keystats.today_log_date := "", Keystats.next_event_id := 1
	if Keystats.HasOwnProp("_today_fh")
		KL_CloseTodayFh()
	Folder := Child.root . "\metrics", Own := Folder . "\by_device\" . DEVICE . "\"
	if DirExist(Folder)
		DirDelete(Folder, true)
	DirCreate(Own)
	FileAppend(KL_JsonEncode(Map("device_id", DEVICE, "host_signature", "this computer")), Own . "device.json", "UTF-8-RAW")
	FileAppend(KL_JsonEncode(Map("next_event_id", 40, "today_log_offset", Offset, "today_log_date", Day)), Own . "state.json", "UTF-8-RAW")
	if Text != ""
		FileAppend(Text, Own . "today.log", Encoding)
	Child.logs := []
	Same(true, KL_Init(Folder, true))
	KL_TimerGroupStop(Keystats, ["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"])
}

; The marks the ledger holds, in order.
Stored() {
	Text := "", Ledger := FileRead(Keystats.data_sql_path, "UTF-8"), At := 1
	while At := RegExMatch(Ledger, "'mark(\d+)'", &Found, At)
		Text .= Found[1] . " ", At += Found.Len
	return RTrim(Text)
}

Case_CutLine() {
	Started(Line(41) . "`n" . SubStr(Line(42), 1, 30))
	Same(1, Logged("warn Keystats today.log ended on an unfinished record"))
	KL_AppendLog(Map("type", "system_event", "action", "mark50"))
	Same(true, KL_IngestOnce(true)["ok"])
	Same("41 50", Stored(), "the cut line is lost, not what follows it")
	Same(0, Keystats._pending_entries.Length)
	Same(true, KL_IngestOnce(true)["ok"])
	Same("41 50", Stored(), "nothing twice")
}

Case_WholeLineWithoutItsEnd() {
	Started(Line(41) . "`n" . Line(42))
	KL_AppendLog(Map("type", "system_event", "action", "mark50"))
	Same(true, KL_IngestOnce(true)["ok"])
	Same("41 42 50", Stored(), "only the line end was missing: the event is kept")
}

Case_DayEndedOnACutLine() {
	First := Line(41) . "`n"
	Started(First . SubStr(Line(42), 1, 30), StrLen(First), "2030-01-01")
	KL_AppendLog(Map("type", "system_event", "action", "mark50"))
	Same("rotated", KL_IngestOnce(true)["reason"], "the day changes")
	Same(KL_Today(), Keystats.today_log_date)
	KL_AppendLog(Map("type", "system_event", "action", "mark51"))
	Same(true, KL_IngestOnce(true)["ok"])
	Same("50 51", Stored())
}

; A journal that ends well, none at all, and one of another program stay as they are.
Case_NothingToEnd() {
	Whole := Line(41) . "`n"
	Started(Whole)
	Same(Whole, FileRead(Keystats.today_log_path, "UTF-8"))
	Started("")
	Same("", FileExist(Keystats.today_log_path))
	Started("mine", , , "UTF-16")
	Same("mine", FileRead(Keystats.today_log_path, "UTF-16"))
	Same(0, Logged("unfinished record"))
}

; A file held by another program is ended at the next start.
Case_HeldFile() {
	Cut := Line(41) . "`n" . SubStr(Line(42), 1, 30)
	Started(Cut)
	Keystats.initialized := false
	KL_CloseTodayFh()
	FileOpen(Keystats.today_log_path, "w", "UTF-8-RAW").Write(Cut)
	Holder := FileOpen(Keystats.today_log_path, "r-w")
	Child.logs := []
	try {
		KL_EndTornRecord(Keystats.today_log_path)
		Same(1, Logged("error Keystats The unfinished record of today.log could not be ended: "))
		Same(Cut, FileRead(Keystats.today_log_path, "UTF-8"))
	} finally Holder.Close()
}

Child_Main([Case_CutLine, Case_WholeLineWithoutItsEnd, Case_DayEndedOnACutLine, Case_NothingToEnd, Case_HeldFile])
ExitApp(0)
