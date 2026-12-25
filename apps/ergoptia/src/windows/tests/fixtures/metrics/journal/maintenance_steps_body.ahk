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

class KLRCache {
	static db := 0
}

KL_NowTimestamp() => "2030-01-02 03:04:05.678"
KL_AppendLog(Entry) => Called("journal", Entry["action"])
KL_FlushBuffer() => Called("typed")
KL_IngestOnce(Force) => (Called("read"), Map("ok", Child.answers.Get("read", 1), "eof", true))
KLR_BuildDatabase(Folder) => (KLRCache.db := Called("build", Folder))
KLR_ResetCache() => (Called("close"), KLRCache.db := 0)
KLPF_ForgetPurged(Folder) => Called("copies", Folder)
KeystatsQuery(Name, Values) => Name . " " . Values["path"]
SQLite_Exec(Db, Sql) => Called("copy", Sql)
SQLite_Query(Db, Sql) => [Map("n", Called("rows"))]
SQLite_Q(Text) => "'" . Text . "'"
GetKnownFolderDownloads(Env := 0, Relocated := false) => Relocated ? Child.answers.Get("downloads", A_ScriptDir) : "elsewhere"

Asked(Kind) {
	Child.calls := [], Child.logs := []
	Result := KL_RunMetricsMaintenance(Kind, "C:\store")
	return Result["ok"] . Result["held"] . "|" . Result["path"]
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
	Same("10|", Asked("purge"))
	Same("journal metrics_purge, typed, read, build C:\store, rows, copies C:\store, close", Steps(),
		"the words typed a moment ago are written before they are removed")
	Same("start Keystats Metrics purge requested; waiting for the writer to settle.|success Keystats Metrics purge done.", Child.logs[1] . "|" . Child.logs[2])
	KLRCache.db := 9, Asked("purge")
	Same(0, InStr(Steps(), "close"), "a store that was open stays open")
	KLRCache.db := 0
}

Case_OneAtATime() {
	Inner := ""
	Child.answers["journal"] := (*) => (Inner := KL_RunMetricsMaintenance("export", "C:\store")["ok"], 1)
	Same("10|", Asked("purge"))
	Same(0, Inner, "an export asked for in the middle of a purge")
}

Case_NoStore() {
	Child.answers["build"] := 0
	for Kind in ["purge", "export"] {
		Same("00|", Asked(Kind))
		Same("error Keystats Metrics " . (Kind == "purge"
			? "purge not finished: the reader image could not be built. Its row is in the journal and applies once it is read."
			: "export refused; the store is unchanged: the reader image could not be built."), Child.logs[2])
		Same(0, InStr(Steps(), "close"))
	}
}

Case_WriterRefuses() {
	Child.answers["read"] := 0
	Same("00|", Asked("export"))
	Same("typed, read", Steps(), "nothing was opened, so nothing is closed")
	Same("error Keystats Metrics export refused; the store is unchanged: the writer did not settle.", Child.logs[3])
}

; What was deleted is deleted, whatever becomes of its saved copies.
Case_CopiesThatStay() {
	Child.answers["copies"] := 0
	Same("11|", Asked("purge"), "a copy in use")
	Same("warn Keystats Metrics purge applied; a saved copy is still in use and goes as soon as it is free.|success Keystats Metrics purge done.",
		Child.logs[2] . "|" . Child.logs[3])
	Child.answers["copies"] := (*) => Called("no such folder").Fail()
	Same("11|", Asked("purge"), "a copy nobody could look for")
	Same(1, InStr(Child.logs[2], "error Keystats Metrics purge applied, but its saved copies could not all be looked for: "), Child.logs[2])
}

Case_JournalRefuses() {
	Child.answers["journal"] := 0
	Same("00|", Asked("purge"))
	Same("error Keystats Metrics purge refused; the store is unchanged: the journal refused the tombstone.", Child.logs[2])
}

Case_Export() {
	Child.answers["downloads"] := A_ScriptDir . "\"
	Result := Asked("export")
	Name := "ergopti-metrics-\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d\.sqlite"
	Same(1, RegExMatch(Result, "^10\|\Q" . A_ScriptDir . "\E\\" . Name . "$"), Result)
	Same("typed, read, build C:\store, copy export.vacuum_into " . SubStr(Result, 4) . ", close", Steps())
}

Case_NoDownloads() {
	for Folder in ["", A_ScriptDir . "\no such folder"] {
		Child.answers["downloads"] := Folder
		Same("00|", Asked("export"))
		Same("error Keystats Metrics export refused; the store is unchanged: the Downloads folder does not exist.", Child.logs[2])
	}
}

Case_CopyRefused() {
	Child.answers["copy"] := 0
	Same("00|", Asked("export"))
	Same("error Keystats Metrics export refused; the store is unchanged: VACUUM INTO refused the copy.", Child.logs[2])
}

Child_RunCases(() => KLRCache.db := 0, Case_Purge, Case_OneAtATime, Case_NoStore, Case_WriterRefuses, Case_CopiesThatStay, Case_JournalRefuses, Case_Export, Case_NoDownloads, Case_CopyRefused)
