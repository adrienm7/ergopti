; tests/fixtures/metrics/journal/maintenance_steps_body.ahk

; ==============================================================================
; MODULE: Export and Purge Step Cases
; DESCRIPTION:
; What an export or a purge answers when one of its steps fails, which the real
; writer, the real store and the user's own Downloads folder never do in a test:
; they are doubles here.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/journal/maintenance.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class KeystatsConst {
	static MAINTENANCE_INGEST_PASSES := 3
}

class Keystats {
	static initialized := true
	static metrics_dir := "C:\store"
}

class KLRCache {
	static db := 0
}

KL_NowTimestamp() => "2030-01-02 03:04:05.678"
KL_AppendLog(Entry) => Called("journal", Entry["action"])
KL_FlushBuffer() => Called("typed")
KL_Roi_Forget() => Called("counts")
KL_LedgerPurge_Run() => Called("clean")
KL_LedgerPurge_Arm() => Called("clean-soon")
KL_LedgerPurge_CopiesLooked() => 1
KL_LedgerPurge_KeepForCopies(Tombstone, Looked) => Called("keep", Looked)
KL_LedgerPurge_WithJournal(Folder, Body) {
	if !Called("open", Folder)
		return 0
	Keystats.initialized := true
	try return Body.Call()
	finally Keystats.initialized := false, Called("shut")
}
KL_IngestOnce(Force) => (Called("read"), Map("ok", Child.answers.Get("read", 1), "eof", true))
KLR_BuildDatabase(Folder) => (KLRCache.db := Called("build", Folder))
KLR_ResetCache() => (Called("close"), KLRCache.db := 0)
KLPF_ForgetPurged(Folder, KeepImage := false) => Called(KeepImage ? "copies-but-the-image" : "copies", Folder)
KLWV_HistoryDeleted(Folder) => Called("pages", Folder)
KeystatsQuery(Name, Values) => Name . " " . Values["path"]
SQLite_Exec(Db, Sql) => Called("copy", Sql)
SQLite_Query(Db, Sql) => [Map("n", Called("rows"))]
SQLite_Q(Text) => "'" . Text . "'"
GetKnownFolderDownloads(Env := 0, Relocated := false) => Relocated ? Child.answers.Get("downloads", A_ScriptDir) : "elsewhere"

Asked(Kind) {
	Child.calls := [], Child.logs := []
	Result := KL_RunMetricsMaintenance(Kind, "C:\store")
	return Result["ok"] . Result["state"] . "|" . Result["path"]
}

Steps() {
	Text := ""
	for Line in Child.calls
		Text .= Line . ", "
	return RTrim(Text, ", ")
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Case_Purge() {
	Same("1|", Asked("purge"))
	Same("journal metrics_purge, counts, typed, read, build C:\store, rows, clean, copies C:\store, close", Steps(),
		"the words typed a moment ago are written before they are removed")
	Same("start Keystats Metrics purge requested; waiting for the writer to settle.|success Keystats Metrics purge done.", Child.logs[1] . "|" . Child.logs[2])
	KLRCache.db := 9, Asked("purge")
	Same(0, InStr(Steps(), "close"), "a store that was open stays open")
	KLRCache.db := 0
}

Case_OneAtATime() {
	Inner := ""
	Child.answers["journal"] := (*) => (Inner := KL_RunMetricsMaintenance("export", "C:\store")["ok"], 1)
	Same("1|", Asked("purge"))
	Same(0, Inner, "an export asked for in the middle of a purge")
}

Case_NoStore() {
	Child.answers["build"] := 0
	for Kind in ["purge", "export"] {
		Same(Kind == "purge" ? "0recorded|" : "0|", Asked(Kind))
		Same("error Keystats Metrics " . (Kind == "purge"
			? "purge not finished: the reader image could not be built. Its row is in the journal and applies once it is stored."
			: "export refused; the store is unchanged: the reader image could not be built."), Child.logs[2])
		Same(0, InStr(Steps(), "close"))
		Same(Kind == "purge" ? 1 : 0, InStr(Steps(), "clean-soon") > 0, "a purge that was not tried yet is soon")
	}
}

Case_WriterRefuses() {
	Child.answers["read"] := 0
	Same("0|", Asked("export"))
	Same("typed, read", Steps(), "nothing was opened, so nothing is closed")
	Same("error Keystats Metrics export refused; the store is unchanged: the writer did not settle.", Child.logs[3])
}

; What was deleted is deleted, whatever becomes of its saved copies.
Case_CopiesThatStay() {
	Child.answers["copies"] := 0
	Same("1held|", Asked("purge"), "a copy in use")
	Same(1, InStr(Steps(), "keep 1") > 0, "a stop does not forget it")
	Same("warn Keystats Metrics purge applied; a saved copy is still in use and goes as soon as it is free.|success Keystats Metrics purge done.",
		Child.logs[2] . "|" . Child.logs[3])
	Child.answers["copies"] := (*) => Called("no such folder").Fail()
	Same("1held|", Asked("purge"), "a copy nobody could look for")
	Same(1, InStr(Steps(), "keep 0") > 0, "it is looked for again")
	Same(1, InStr(Child.logs[2], "error Keystats Metrics purge applied, but its saved copies could not all be looked for: "), Child.logs[2])
}

; A file that still holds the words is no purge that is done, though the copies go.
Case_FilesThatStay() {
	Child.answers["clean"] := 0
	Same("0recorded|", Asked("purge"))
	Same(1, InStr(Steps(), "clean, copies C:\store") > 0, Steps())
	Same(0, InStr(Steps(), "clean-soon"), "its own wait goes on")
	Same("error Keystats Metrics purge not finished: the history file still holds what it deletes. Its row is in the journal and applies once it is stored.",
		Child.logs[2])
}

; With the metrics off, the journal is opened for the request and closed again.
Case_MetricsOff() {
	Keystats.initialized := false
	Same("1|", Asked("purge"))
	Same("open C:\store, journal metrics_purge, counts, typed, read, build C:\store, rows, clean, copies C:\store, close, shut", Steps())
	Child.answers["open"] := 0
	Same("0|", Asked("purge"), "a journal that cannot be opened")
	Same("open C:\store", Steps())
}

; A purge the writer could not finish is stored by a later pass, or by the next start.
Case_StoredLater() {
	Later := [Map("type", "typing", "action", "metrics_purge"), Map("type", "system_event", "action", "lock"),
		Map("type", "system_event", "action", "metrics_purge")]
	Generation := KL_MetricsPurgeGeneration()
	Same(0, KL_FinishStoredPurge([Later[1], Later[2]]))
	Same("", Steps())
	Same(1, KL_FinishStoredPurge(Later))
	Same("counts, copies C:\store, pages C:\store, clean-soon", Steps(), "the copies saved meanwhile go then, and what the open pages show")
	Same(Generation + 1, KL_MetricsPurgeGeneration(), "and a read begun before is refused")
	Same("info Keystats A metrics purge that waited in the journal is applied.", Child.logs[1])
	Child.calls := [], KLMaintenance.active := true
	Same(0, KL_FinishStoredPurge(Later), "a purge that is running removes its own")
	KLMaintenance.active := false
	Same("", Steps())
}

Case_JournalRefuses() {
	Child.answers["journal"] := 0
	Same("0|", Asked("purge"))
	Same("error Keystats Metrics purge refused; the store is unchanged: the journal refused the tombstone.", Child.logs[2])
}

Case_Export() {
	Child.answers["downloads"] := A_ScriptDir . "\"
	Result := Asked("export")
	Name := "ergopti-metrics-\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d\.sqlite"
	Same(1, RegExMatch(Result, "^1\|\Q" . A_ScriptDir . "\E\\" . Name . "$"), Result)
	Same("typed, read, build C:\store, copy export.vacuum_into " . SubStr(Result, 3) . ", close", Steps())
}

Case_NoDownloads() {
	for Folder in ["", A_ScriptDir . "\no such folder"] {
		Child.answers["downloads"] := Folder
		Same("0|", Asked("export"))
		Same("error Keystats Metrics export refused; the store is unchanged: the Downloads folder does not exist.", Child.logs[2])
	}
}

Case_CopyRefused() {
	Child.answers["copy"] := 0
	Same("0|", Asked("export"))
	Same("error Keystats Metrics export refused; the store is unchanged: VACUUM INTO refused the copy.", Child.logs[2])
}

Child_RunCases(() => (KLRCache.db := 0, Keystats.initialized := true), Case_Purge, Case_OneAtATime, Case_NoStore, Case_WriterRefuses, Case_CopiesThatStay, Case_FilesThatStay, Case_MetricsOff, Case_JournalRefuses, Case_StoredLater, Case_Export, Case_NoDownloads, Case_CopyRefused)
