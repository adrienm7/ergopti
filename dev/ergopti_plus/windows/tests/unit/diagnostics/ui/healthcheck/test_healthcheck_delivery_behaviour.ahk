; tests/unit/diagnostics/ui/healthcheck/test_healthcheck_delivery_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Delivery And Collector Behaviour Tests (Windows)
; DESCRIPTION:
; The report written to a file when no window can show it, the saved file's
; name, the closed formats of the shared report, the day log's retention, and
; the helpers that read the machine: each with its boundary.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_HCDB_Effects(Calls, Options := 0) {
	Options := (Options is Map) ? Options : Map()
	return Map(
		"save", (Dir, Name, Text) => _HCDB_Save(Calls, Options, Dir, Name, Text),
		"open", (Path) => (Calls.Push(["open", Path]), Options.Get("opens", true)),
		"notify", (Title, Body, Kind) => (Calls.Push(["notify", Title, Body, Kind]), true),
		"alert", (Title, Text) => (Calls.Push(["alert", Title, Text]), true))
}
_HCDB_Save(Calls, Options, Dir, Name, Text) {
	Calls.Push(["save", Dir, Name, Text])
	if Options.Get("refuse_save", false)
		throw Error("disk full")
	return Dir . "\" . Name
}

_HCDB_Folder() {
	static Serial := 0
	Serial += 1
	Folder := A_Temp . "\lw_hcdb_" . A_TickCount . "_" . Serial . "_" . Random(1000, 9999)
	DirCreate(Folder)
	return Folder
}





; ===================================
; ===================================
; ======= 2/ Without A Window =======
; ===================================
; ===================================

_HCDB_Html() {
	Html := HealthCheck_RenderHtml("T<&>", "L'ead", 'R "x"', "a</pre><script>&", "fr")
	AssertContains(Html, '<html lang="fr">')
	AssertContains(Html, "<title>T&lt;&amp;&gt;</title>")
	AssertContains(Html, "<h1>T&lt;&amp;&gt;</h1>")
	AssertContains(Html, "<p>L&#39;ead</p>")
	AssertContains(Html, "<p>R &quot;x&quot;</p>")
	AssertContains(Html, "<pre>a&lt;/pre&gt;&lt;script&gt;&amp;</pre>")
	AssertFalse(InStr(Html, "<script"), "the report text never becomes markup")
	AssertEqual("<!doctype html>`n", SubStr(Html, 1, 16))
	AssertEqual("</body></html>`n", SubStr(Html, -15), "the page ends with one line feed")
	AssertFalse(InStr(Html, "`r"))
	AssertEqual("&amp;lt;", _HCReport_EscapeHtml("&lt;"), "an ampersand is escaped before the rest")
}
Test("diagnostics file: the page escapes every text it carries (healthcheck-file-html)", _HCDB_Html)

_HCDB_Deliver() {
	Calls := []
	AssertTrue(HealthCheck_DeliverWithoutWindow("no runtime", _HCDB_Effects(Calls), () => "1.0.0.0"))
	AssertEqual("save", Calls[1][1])
	Name := Calls[1][3]
	AssertEqual(".html", SubStr(Name, -5), "the report name takes the html suffix")
	AssertContains(Name, "windows")
	AssertContains(Calls[1][4], "<pre># ")
	AssertContains(Calls[1][4], _HCReport_EscapeHtml(WebView_RecoveryText(() => "1.0.0.0")),
		"the page says how to get the window back")
	Path := Calls[1][2] . "\" . Name
	AssertEqual("open", Calls[2][1])
	AssertEqual(Path, Calls[2][2])
	AssertEqual(3, Calls.Length, "an opened report needs no message box")
	AssertEqual("info", Calls[3][4])
	AssertEqual(StrReplace(t("healthcheck.file_fallback.notice"), "{1}", Path), Calls[3][3])

	Calls := []
	AssertTrue(HealthCheck_DeliverWithoutWindow("no runtime", _HCDB_Effects(Calls, Map("opens", false))),
		"a written file is a delivery")
	AssertEqual("alert", Calls[3][1])
	Path := Calls[1][2] . "\" . Calls[1][3]
	AssertEqual(StrReplace(t("healthcheck.file_fallback.unopened"), "{1}", Path), Calls[3][3])
	AssertEqual(3, Calls.Length, "no notification claims it was shown")

	Calls := []
	AssertFalse(HealthCheck_DeliverWithoutWindow("no runtime", _HCDB_Effects(Calls, Map("refuse_save", true))))
	AssertEqual(1, Calls.Length, "nothing is opened after a refused write")
}
Test("diagnostics file: the report is saved, opened, and named when it cannot open (healthcheck-file-delivery)",
	_HCDB_Deliver)

_HCDB_SaveNames() {
	Root := _HCDB_Folder()
	try {
		Tried := []
		Writer := (Path, Text) => (Tried.Push(Path), Tried.Length < 3 ? "exists" : 1)
		AssertEqual(Root . "\r-2.txt", _HCReport_Save(Root, "r.txt", "x", Writer))
		AssertEqual(Root . "\r.txt", Tried[1])
		AssertEqual(Root . "\r-1.txt", Tried[2])
		Tried := []
		Writer := (Path, Text) => (Tried.Push(Path), 1)
		AssertEqual(Root . "\bare", _HCReport_Save(Root, "bare", "x", Writer), "no extension adds no dot")
		AssertThrows(() => _HCReport_Save(Root, "r.txt", "x", (*) => 0), "a refused write raises")
		AssertThrows(() => _HCReport_Save(Root, "r.txt", "x", "not callable"))
		Tried := []
		AssertThrows(() => _HCReport_Save(Root, "r.txt", "x", (Path, Text) => (Tried.Push(Path), "exists")))
		AssertEqual(1000, Tried.Length, "the search for a free name is bounded")
		AssertEqual(Root . "\r-999.txt", Tried[1000])
		Path := _HCReport_Save(Root . "\made", "real.txt", "body")
		AssertEqual("body", FSReadStrict(Path), "the folder is created and the report written")
	} finally DirDelete(Root, true)
}
Test("diagnostics save: an existing report is never overwritten and the search is bounded (healthcheck-save-name)",
	_HCDB_SaveNames)





; =================================
; =================================
; ======= 3/ Closed Formats =======
; =================================
; =================================

_HCDB_Row(Kind, Text, Setting := "a.b") {
	return _HCShare_SettingRow(Map("setting", Setting, "type", Kind, "value", Text))
}

_HCDB_SettingRows() {
	Long := ""
	loop 96
		Long .= "a"
	AssertTrue(_HCDB_Row("boolean", "true", Long) is Map, "96 characters fit")
	AssertEqual(0, _HCDB_Row("boolean", "true", Long . "a"))
	for Setting in ["a..b", ".a", "a.", "a b", "C:\x"]
		AssertEqual(0, _HCDB_Row("boolean", "true", Setting), Setting)
	Forty := ""
	loop 40
		Forty .= "e"
	for Accepted in [["boolean", "false"], ["number", "-12"], ["number", "1.5e+10"], ["enum", Forty], ["enum", "a_B+-9"],
			["text", "999999"], ["list", "0"]] {
		Row := _HCDB_Row(Accepted[1], Accepted[2])
		AssertTrue(Row is Map, Accepted[1] . " " . Accepted[2])
		AssertEqual(Accepted[2], Row["value"])
		AssertEqual(Accepted[1], Row["type"])
		AssertEqual("a.b", Row["setting"])
	}
	for Refused in [["boolean", "1"], ["number", "1x"], ["number", "1234567890123456789012345"], ["number", "1e999"],
			["enum", Forty . "e"], ["enum", "two words"], ["text", "1234567"], ["list", "a"], ["path", "1"],
			["boolean", ""]]
		AssertEqual(0, _HCDB_Row(Refused[1], Refused[2]), Refused[1] . " " . Refused[2])
	AssertEqual(0, _HCShare_SettingRow("a.b"))
	AssertEqual(0, _HCShare_SettingRow(Map("setting", "a", "type", "boolean", "value", 1)), "a number is not its text")
}
Test("diagnostics sharing: a configuration row outside its type's grammar is dropped (healthcheck-share-row)",
	_HCDB_SettingRows)

_HCDB_Formats() {
	Schema := HealthCheck_Config()["schema"]
	for Pair in [[3, "3"], [3.0, "3"], [2.5, "2.5"], [2.456, "2.46"], [2.10, "2.1"], [-0.5, "-0.5"], [1.004, "1"]]
		AssertEqual(Pair[2], _HCShare_Number(Pair[1]), String(Pair[1]))
	AssertEqual("2 MB", _HCShare_FieldText(Schema, 1572864, "bytes"), "half a megabyte rounds up")
	AssertEqual("1 MB", _HCShare_FieldText(Schema, 1572863, "bytes"))
	AssertEqual("7.5 %", _HCShare_FieldText(Schema, 7.5, "percent"))
	AssertEqual("12 s", _HCShare_FieldText(Schema, 12, "seconds"))
	AssertEqual("12 ms", _HCShare_FieldText(Schema, 12, "ms"))
	AssertEqual("12", _HCShare_FieldText(Schema, 12, ""))
	AssertEqual("x64", _HCShare_FieldText(Schema, "x64", "bytes"))
	AssertEqual(Schema["export_strings"]["healthcheck.value.yes"], _HCShare_FieldText(Schema, 1, "bool"))
	AssertEqual(Schema["export_strings"]["healthcheck.value.no"], _HCShare_FieldText(Schema, 0, "bool"))
	AssertEqual(" (a=1, b=2.5)", _HCShare_Facts(Map("a", 1, "b", 2.5, "c", 3), ["a", "b", "z"]))
	AssertEqual("", _HCShare_Facts(Map("c", 3), ["a"]))
	Keys := _HCShare_SortedKeys(Map("b", 1, "a", 1, "A", 1))
	AssertEqual("A,a,b", Keys[1] . "," . Keys[2] . "," . Keys[3], "ordinal order")
}
Test("diagnostics sharing: numbers, units and facts print like the other ports (healthcheck-share-formats)",
	_HCDB_Formats)

_HCDB_FormFields() {
	Safe := Map("driver", "windows", "sections", Map("system", Map("os", "Windows 11", "desktop", "Explorer",
		"display_server", "wayland"), "hardware", Map("arch", "x64")))
	AssertEqual("Windows 11 (Explorer, Wayland, x64)", _HCShare_FormOs(Safe))
	Safe := Map("driver", "linux", "sections", Map("system", Map("display_server", "mir"),
		"hardware", Map("arch", "unknown")))
	AssertEqual("Linux (version unknown)", _HCShare_FormOs(Safe))
	Versioned := Map("sections", Map("versions", Map("ergopti_version", "2.1.0", "commit", "abc1234")))
	AssertEqual("2.1.0", _HCShare_FormVersion(Versioned, Map()))
	Bare := Map("sections", Map("versions", Map("commit", "abc1234")))
	Raw := (Version, Commit) => Map("sections", Map("versions", Map("ergopti_version", Version, "commit", Commit)))
	AssertEqual("dev source abc1234", _HCShare_FormVersion(Bare, Raw("local", "abc1234 (build)")))
	AssertEqual("dev source abc1234", _HCShare_FormVersion(Bare, Raw("", "abc1234 (git)")))
	AssertEqual("dev source", _HCShare_FormVersion(Map("sections", Map()), Raw("local", "x")))
	AssertEqual("unknown", _HCShare_FormVersion(Bare, Raw("", "abc1234 (build)")))
}
Test("diagnostics sharing: the issue form names the system and a source run truthfully (healthcheck-share-form)",
	_HCDB_FormFields)

_HCDB_CaptureChecks() {
	Snapshot := Map("generated_at", "g", "export_revision", 3)
	AssertTrue(HealthCheck_CapturePageChecks(Snapshot, Map("action", "copy")))
	Action := Map("generated_at", "other", "snapshot_revision", 3, "page_check_observations", "obs")
	AssertFalse(HealthCheck_CapturePageChecks(Snapshot, Action), "another report's observations")
	Action["generated_at"] := "g", Action["snapshot_revision"] := 2
	AssertFalse(HealthCheck_CapturePageChecks(Snapshot, Action), "a stale revision")
	AssertFalse(Snapshot.Has("page_check_observations"))
	Action["snapshot_revision"] := 3
	AssertTrue(HealthCheck_CapturePageChecks(Snapshot, Action))
	AssertEqual("obs", Snapshot["page_check_observations"])
}
Test("diagnostics sharing: page observations stick to the exact report generation (healthcheck-share-checks)",
	_HCDB_CaptureChecks)





; ==========================
; ==========================
; ======= 4/ Day Log =======
; ==========================
; ==========================

_HCDB_DayLogCut() {
	AssertEqual("abc", _DayLog_Cut("abc", 3))
	AssertEqual("ab" . Chr(0x2026), _DayLog_Cut("abc", 2))
	Smile := Chr(0x1F600)
	AssertEqual("a" . Smile . Chr(0x2026), _DayLog_Cut("a" . Smile . "b", 2), "a surrogate pair is one character")
	AssertEqual("a" . Smile, _DayLog_Cut("a" . Smile, 2))
	AssertThrows(() => DayLog_CheckLimits("x"))
	for Key in ["max_bytes", "preview_head_lines", "preview_tail_lines", "preview_line_max_chars"] {
		Good := Map("max_bytes", 1, "preview_head_lines", 1, "preview_tail_lines", 1, "preview_line_max_chars", 1)
		AssertTrue(DayLog_CheckLimits(Good) == Good)
		for Bad in [0, "1", 1.5] {
			Good[Key] := Bad
			AssertThrows(DayLog_CheckLimits.Bind(Good), Key . " " . Bad)
		}
		Good.Delete(Key)
		AssertThrows(DayLog_CheckLimits.Bind(Good), Key . " missing")
	}
}
Test("day log: lines are cut in characters and limits are positive integers (healthcheck-daylog-limits)",
	_HCDB_DayLogCut)

_HCDB_DayLogRetention() {
	_LEX_Isolated(_HCDB_DayLogRetentionBody)
}
_HCDB_DayLogRetentionBody() {
	Config := HealthCheck_Config()
	Context := Map("home", "C:\Users\JDoe", "user", "JDoe", "config_dir", "", "case_insensitive", true)
	Snapshot := Map(), Other := Map()
	Cap := Config["day_log"]["max_bytes"]
	Text := "2026-01-02 03:04:05:000 [INFO] one`n2026-01-02 03:04:09:000 [INFO] two`n"
	Seen := []
	Reader := (Limit) => (Seen.Push(Limit), Map("found", true, "size", StrLen(Text), "text", Text))
	try {
		Reply := HealthCheck_DayLogPrepare(Snapshot, Config, Context, Reader)
		AssertEqual(Cap, Seen[1], "the reader is given the refusal cap")
		AssertEqual("ready", Reply["state"])
		AssertEqual("day_log", Reply["action"])
		AssertTrue(Reply["ok"])
		AssertEqual(2, Reply["lines"])
		AssertEqual("2026-01-02 03:04:05", Reply["first_time"])
		AssertEqual("2026-01-02 03:04:09", Reply["last_time"])
		AssertFalse(Reply.Has("text"), "the page never receives the whole log")
		AssertEqual(2, Snapshot["day_log_attachment"]["lines"])
		AssertTrue(Snapshot["day_log_attachment"]["included"])
		AssertEqual(Reply["bytes"], Snapshot["day_log_attachment"]["bytes"])
		AssertTrue(HealthCheck_DayLogRetained(Snapshot) is Map)
		AssertContains(HealthCheck_DayLogRetained(Snapshot)["text"], "one")
		AssertEqual(0, HealthCheck_DayLogRetained(Other), "another snapshot never gets this log")
		HealthCheck_DayLogDiscard(Snapshot)
		AssertFalse(Snapshot.Has("day_log_attachment"))
		AssertEqual(0, HealthCheck_DayLogRetained(Snapshot))

		HealthCheck_DayLogPrepare(Snapshot, Config, Context, Reader)
		Missing := HealthCheck_DayLogPrepare(Snapshot, Config, Context, (*) => Map("found", false, "size", 0, "text", ""))
		AssertEqual("missing", Missing["state"])
		AssertEqual(0, Missing["bytes"])
		AssertEqual(0, HealthCheck_DayLogRetained(Snapshot), "a failed preparation drops the previous log")
		AssertFalse(Snapshot.Has("day_log_attachment"))
		Failed := HealthCheck_DayLogPrepare(Snapshot, Config, Context,
			(*) => Map("found", false, "size", 0, "text", "", "reason", "failed"))
		AssertEqual("failed", Failed["state"])
		Large := HealthCheck_DayLogPrepare(Snapshot, Config, Context,
			(*) => Map("found", true, "size", Cap + 1, "text", ""))
		AssertEqual("too_large", Large["state"])
		AssertEqual(Cap + 1, Large["bytes"])
		AssertEqual(Cap, Large["cap_bytes"])
		AssertEqual(0, HealthCheck_DayLogRetained(Snapshot))
	} finally HealthCheck_DayLogDiscard(Snapshot)
}
Test("day log: the collection is retained for one snapshot and dropped on failure (healthcheck-daylog-retention)",
	_HCDB_DayLogRetention)

_HCDB_DayLogName() {
	Config := Map("day_log", Map("name_prefix", "p-", "name_suffix", ".log"))
	AssertEqual("p-windows-2026-01-02T03_04_05Z.log", HealthCheck_DayLogName(Config,
		Map("driver", "windows", "generated_at", "2026-01-02T03:04:05Z")))
	AssertEqual("p-linux-unknown.log", HealthCheck_DayLogName(Config, Map("driver", "linux")))
}
Test("day log: the attachment's name is a plain file name (healthcheck-daylog-name)", _HCDB_DayLogName)

_HCDB_ReadToday() {
	_LEX_Isolated(_HCDB_ReadTodayBody)
}
_HCDB_ReadTodayBody() {
	global _LogsDir
	Saved := _LogsDir
	Root := _HCDB_Folder()
	try {
		_LogsDir := Root . "\"
		Absent := _DayLog_ReadToday(100)
		AssertFalse(Absent["found"])
		AssertEqual("", Absent["text"])
		AssertFalse(Absent.Has("reason"), "a day with no log is missing, not failed")
		FileAppend("abcd", LoggerTodayLogPath(), "UTF-8-RAW")
		AtCap := _DayLog_ReadToday(4)
		AssertTrue(AtCap["found"])
		AssertEqual(4, AtCap["size"])
		AssertEqual("abcd", AtCap["text"], "a file at the cap is read")
		Over := _DayLog_ReadToday(3)
		AssertEqual(4, Over["size"])
		AssertEqual("", Over["text"], "a file over the cap is measured, never read")
	} finally {
		_LogsDir := Saved
		DirDelete(Root, true)
	}
}
Test("day log: today's file is read up to the cap and measured beyond it (healthcheck-daylog-read)", _HCDB_ReadToday)





; ==================================
; ==================================
; ======= 5/ Machine Readers =======
; ==================================
; ==================================

_HCDB_DeviceBus() {
	for Pair in [["\\?\HID#{00001124-0000-1000-8000-00805f9b34fb}_VID_046D", "bluetooth"],
			["\\?\BTHENUM#dev", "bluetooth"], ["\\?\HID#bthle#x", "bluetooth"], ["\\?\HID#vid_046d&pid_c52b", "usb"],
			["\\?\ACPI#PNP0303#4", "internal"], ["\\?\HID#ELAN0001#5", "internal"], ["\\?\HID#SYNA7813#5", "internal"],
			["\\?\HID#MSFT0001#5", "internal"], ["\\?\HID#ConvertedDevice&Col01", "internal"],
			["\\?\HID#VIRTUAL#5", "other"], ["\\?\ROOT#RDP_KBD", "other"]]
		AssertEqual(Pair[2], _HealthCheck_DeviceBus(Pair[1]), Pair[1])
}
Test("diagnostics devices: the bus is read from the interface path (healthcheck-device-bus)", _HCDB_DeviceBus)

_HCDB_SmallReaders() {
	Section := Map()
	_HealthCheck_Put(Section, "empty", "")
	_HealthCheck_Put(Section, "zero", 0)
	_HealthCheck_Put(Section, "text", "x")
	AssertFalse(Section.Has("empty"), "an unknown value is not a field")
	AssertEqual(0, Section["zero"])
	AssertEqual("x", Section["text"])
	AssertEqual("C:\a", _HealthCheck_Dirname("C:\a\b.log"))
	AssertEqual("", _HealthCheck_Dirname(""))
	AssertEqual("", _HealthCheck_DecodeTail(Buffer(4, 0), 0))
}
Test("diagnostics helpers: unknown values are omitted (healthcheck-helpers)", _HCDB_SmallReaders)

_HCDB_Tail() {
	Root := _HCDB_Folder()
	try {
		AssertEqual(0, _HealthCheck_ReadTail(Root . "\absent", 10))
		Path := Root . "\t.log"
		FileAppend("0123456789", Path, "UTF-8-RAW")
		Whole := _HealthCheck_ReadTail(Path, 10)
		AssertEqual("0123456789", Whole["chunk"])
		AssertTrue(Whole["at_file_start"], "a file at the bound is read from its start")
		Cut := _HealthCheck_ReadTail(Path, 9)
		AssertEqual("123456789", Cut["chunk"])
		AssertFalse(Cut["at_file_start"])
		AssertEqual("789", _HealthCheck_ReadTail(Path, 3)["chunk"])
	} finally DirDelete(Root, true)
}
Test("diagnostics issues: only the bounded tail of the errors file is read (healthcheck-tail)", _HCDB_Tail)

_HCDB_Ring() {
	_LEX_Isolated(_HCDB_RingBody)
}
_HCDB_RingBody() {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	Saved := LOGGER_RING_BUFFER, SavedCursor := LOGGER_RING_CURSOR
	try {
		LOGGER_RING_BUFFER := ["a [INFO] x", "b [WARNING] w", "c [ERROR] e", "d [DEBUG] y", "e [ERROR] f"]
		All := _HealthCheck_RingIssues(3)
		AssertEqual(3, All.Length)
		AssertEqual("b [WARNING] w", All[1])
		AssertEqual("e [ERROR] f", All[3])
		Last := _HealthCheck_RingIssues(2)
		AssertEqual(2, Last.Length, "the newest entries are kept")
		AssertEqual("c [ERROR] e", Last[1])
		AssertEqual("e [ERROR] f", Last[2])
	} finally {
		LOGGER_RING_BUFFER := Saved, LOGGER_RING_CURSOR := SavedCursor
	}
}
Test("diagnostics issues: the ring fallback keeps warnings and errors, newest last (healthcheck-ring)", _HCDB_Ring)

_HCDB_Owner(Fields*) {
	Owner := Map("available", true, "enabled", false, "backend", "llamacpp", "profile_id", "p", "model", "")
	return () => Owner
}

_HCDB_LlmOwner() {
	Ai := _HealthCheck_Ai(_HCDB_Owner())
	AssertFalse(Ai["ai_enabled"])
	AssertEqual("llamacpp", Ai["ai_backend"])
	AssertEqual("p", Ai["ai_profile"])
	AssertFalse(Ai.Has("ai_model"), "an empty model is no field")
	AssertEqual(0, _HealthCheck_LlmOwner(() => 0))
	AssertEqual(0, _HealthCheck_LlmOwner(() => Map("available", false)))
	AssertEqual(0, _HealthCheck_Ai(() => Map("available", false)).Count)
	Partial := Map("available", true, "enabled", true, "backend", "b", "profile_id", "p")
	AssertThrows(() => _HealthCheck_LlmOwner(() => Partial), "an incomplete owner snapshot is a bug")
}
Test("diagnostics AI: only a complete, available owner is reported (healthcheck-llm-owner)", _HCDB_LlmOwner)
