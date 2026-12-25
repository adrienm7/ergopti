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
KLR_StudioSnapshotRetire(Folder) => Called("studio", Folder)
KLR_StudioSnapshotPath(Folder) => Folder . "\studio.json"
KLPF_ForgetSnapshots(Folder) => Called("snapshots", Folder)
KLPF_InitializeCleanup() => Called("leftovers")
KeystatsQuery(Name, Values) => Name . " " . Values["path"]
SQLite_Exec(Db, Sql) => Called("copy", Sql)
SQLite_Query(Db, Sql) => [Map("n", Called("rows"))]
SQLite_Q(Text) => "'" . Text . "'"
GetKnownFolderDownloads(Env := 0, Relocated := false) => Relocated ? Child.answers.Get("downloads", A_ScriptDir) : "elsewhere"

Asked(Kind) {
	Child.calls := [], Child.logs := []
	Result := KL_RunMetricsMaintenance(Kind, "C:\store")
	return Result["ok"] . "|" . Result["path"]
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
	Same("journal metrics_purge, typed, read, build C:\store, rows, studio C:\store, snapshots C:\store, leftovers, close", Steps(),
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
		Same("0|", Asked(Kind))
		Same("error Keystats Metrics " . Kind . " refused; the store is unchanged: the reader image could not be built.", Child.logs[2])
		Same(0, InStr(Steps(), "close"))
	}
}

Case_WriterRefuses() {
	Child.answers["read"] := 0
	Same("0|", Asked("export"))
	Same("typed, read", Steps(), "nothing was opened, so nothing is closed")
	Same("error Keystats Metrics export refused; the store is unchanged: the writer did not settle.", Child.logs[3])
}

Case_CopiesThatStay() {
	for Name in ["studio", "snapshots", "leftovers"] {
		Child.answers := Map(Name, 0)
		Same("0|", Asked("purge"), Name)
		Same(2, Child.logs.Length)
		Same(1, InStr(Child.logs[2], Name == "studio"
			? "error Keystats Metrics purge applied, but the saved Ergopti Studio read C:\store\studio.json could not be removed."
			: "error Keystats Metrics purge applied, but a dashboard file of the temporary folder could not be removed yet."), Child.logs[2])
	}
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

Child_RunCases(() => KLRCache.db := 0, Case_Purge, Case_OneAtATime, Case_NoStore, Case_WriterRefuses, Case_CopiesThatStay, Case_Export, Case_NoDownloads, Case_CopyRefused)
