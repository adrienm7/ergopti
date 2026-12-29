; tests/unit/settings/data/test_outdated_entry_reports.ahk

; ==============================================================================
; MODULE: Outdated File Entry Report Tests
; DESCRIPTION:
; An obsolete entry of a file config.toml cleanup does not own is warned about
; once per process for each exact file, entry path and reason. The report names
; all three, leaves the caller's Critical state as it was and logs outside its
; own critical section.
; ==============================================================================

#Requires AutoHotkey v2.0




; The warning port: keeps every format and argument, and the Critical state the
; logger was called under.
_TOER_Recorder(Calls) => (Args*) => Calls.Push(Map("args", Args, "critical", A_IsCritical))

_TOER_WarnsOnceForEachExactEntry() {
	Calls := []
	Warn := _TOER_Recorder(Calls)
	File := "C:\outdated-reports\once.toml"
	AssertTrue(ConfigOutdatedReportInFile(File, "a.b", "unknown key", Warn), "the first sighting is reported")
	AssertFalse(ConfigOutdatedReportInFile(File, "a.b", "unknown key", Warn), "the same entry is silent afterwards")
	AssertEqual(1, Calls.Length, "one warning for one entry")
	AssertTrue(ConfigOutdatedReportInFile(File, "a.c", "unknown key", Warn), "another entry of the file")
	AssertTrue(ConfigOutdatedReportInFile(File, "a.b", "retired slot", Warn), "another reason for the entry")
	AssertTrue(ConfigOutdatedReportInFile(File . ".other", "a.b", "unknown key", Warn), "the same entry of another file")
	AssertTrue(ConfigOutdatedReportInFile(File, "A.B", "unknown key", Warn), "entry paths are exact, case included")
	AssertTrue(ConfigOutdatedReportInFile(File, "a.b", "", Warn), "an empty reason is still a report")
	AssertEqual(6, Calls.Length, "one warning for each distinct report")
}
Test("outdated entry report: each file, path and reason is warned once", _TOER_WarnsOnceForEachExactEntry)

_TOER_WarningNamesEntryFileAndReason() {
	Calls := []
	ConfigOutdatedReportInFile("C:\outdated-reports\named.toml", "keys.old", "no such key", _TOER_Recorder(Calls))
	Args := Calls[1]["args"]
	Message := Format(Args*)
	AssertEqual("Outdated entry 'keys.old' in 'C:\outdated-reports\named.toml' ignored (no such key); the config "
		. "cleanup only covers config.toml, so fix or delete it in that file.", Message)
}
Test("outdated entry report: the warning names the entry, its file and why", _TOER_WarningNamesEntryFileAndReason)

_TOER_CallerCriticalStateIsKept() {
	Calls := []
	Warn := _TOER_Recorder(Calls)
	Saved := A_IsCritical
	try {
		for Index, State in ["Off", 33] {
			Critical(State)
			Expected := A_IsCritical
			ConfigOutdatedReportInFile("C:\outdated-reports\critical" . Index, "k", "r", Warn)
			AssertEqual(Expected, A_IsCritical, "a first report restores the caller's state")
			AssertEqual(Expected, Calls[Calls.Length]["critical"], "the logger runs under the caller's state")
			ConfigOutdatedReportInFile("C:\outdated-reports\critical" . Index, "k", "r", Warn)
			AssertEqual(Expected, A_IsCritical, "a repeated report restores it too")
		}
	} finally Critical(Saved)
}
Test("outdated entry report: the caller's Critical state survives a report", _TOER_CallerCriticalStateIsKept)

_TOER_IncompleteReportIsRefused() {
	Calls := []
	Warn := _TOER_Recorder(Calls)
	Rows := [
		["no file", "", "k", "r", Warn], ["file not text", 5, "k", "r", Warn],
		["no entry path", "f", "", "r", Warn], ["entry path not text", "f", 5, "r", Warn],
		["reason not text", "f", "k", 5, Warn], ["no warning owner", "f", "k", "r", "warn"],
	]
	for Row in Rows {
		AssertThrows(ConfigOutdatedReportInFile.Bind(Row[2], Row[3], Row[4], Row[5]), Row[1])
		try {
			ConfigOutdatedReportInFile(Row[2], Row[3], Row[4], Row[5])
		} catch as Err {
			AssertEqual("TypeError", Type(Err), Row[1])
		}
	}
	AssertEqual(0, Calls.Length, "a refused report warns nothing")
}
Test("outdated entry report: an incomplete report is refused", _TOER_IncompleteReportIsRefused)
