; tests/unit/diagnostics/ui/healthcheck/core/test_day_log_host.ahk

; ==============================================================================
; MODULE: Day Log Attachment Host
; DESCRIPTION:
; The opt-in copy of today's log: limit validation, preview cuts, head and tail
; choice, the size cap, the page's answer and the retained collection.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCDL_Limits(Max := 1000, Head := 2, Tail := 1, Width := 100) {
	return Map("max_bytes", Max, "preview_head_lines", Head, "preview_tail_lines", Tail,
		"preview_line_max_chars", Width, "name_prefix", "p-", "name_suffix", ".log")
}

_HCDL_Context() {
	return Map("home", "", "user", "", "config_dir", "", "case_insensitive", true)
}

_HCDL_Collect(Raw, Limits, Size := 0) {
	return DayLog_Collect(Raw, Size, HealthCheck_Config()["redaction"], _HCDL_Context(), Limits)
}

_HCDL_LimitsChecked() {
	AssertEqual(1, DayLog_CheckLimits(_HCDL_Limits(1, 1, 1, 1))["max_bytes"])
	AssertThrows(() => DayLog_CheckLimits("x"))
	for Key in ["max_bytes", "preview_head_lines", "preview_tail_lines", "preview_line_max_chars"] {
		for Bad in [0, -1, "5", 1.5] {
			Limits := _HCDL_Limits()
			Limits[Key] := Bad
			AssertThrows(DayLog_CheckLimits.Bind(Limits), Key . " " . Bad)
		}
		Missing := _HCDL_Limits()
		Missing.Delete(Key)
		AssertThrows(DayLog_CheckLimits.Bind(Missing), Key)
	}
	AssertEqual(256, _DayLog_BlockLines())
}
Test("day log: every limit is a positive integer (healthcheck-day-log-limits)", _HCDL_LimitsChecked)

_HCDL_Bounds() {
	Line := "abcdefghi"
	Got := _HCDL_Collect(Line, _HCDL_Limits(10), 10)
	AssertEqual(1, Got["ok"], "exactly the cap is accepted")
	AssertEqual(10, Got["bytes"])
	AssertEqual(Line . "`n", Got["text"])
	Over := _HCDL_Collect(Line, _HCDL_Limits(10), 11)
	AssertEqual("too_large", Over["reason"])
	AssertEqual(11, Over["bytes"])
	AssertEqual(10, Over["cap_bytes"])
	Grown := _HCDL_Collect(Line . "j", _HCDL_Limits(10), 10)
	AssertEqual("too_large", Grown["reason"], "the redacted text is capped too")
	AssertEqual(11, Grown["bytes"])
	Empty := _HCDL_Collect(Chr(0xFEFF), _HCDL_Limits())
	AssertEqual("empty", Empty["reason"])
	AssertEqual(0, Empty["bytes"])
	AssertEqual("a`n", _HCDL_Collect(Chr(0xFEFF) . "a`r`n", _HCDL_Limits())["text"])
	AssertThrows(() => _HCDL_Collect("a", _HCDL_Limits(), -1))
	AssertThrows(() => _HCDL_Collect("a", _HCDL_Limits(), "1"))
	AssertThrows(() => _HCDL_Collect(0, _HCDL_Limits()))
}
Test("day log: the cap applies to the file and to the redacted text (healthcheck-day-log-cap)", _HCDL_Bounds)

_HCDL_Preview() {
	Stamp := "2026-01-02 03:04:0"
	Raw := "first`n" . Stamp . "1 a`n" . Stamp . "2 b`nlast"
	Split := _HCDL_Collect(Raw, _HCDL_Limits(1000, 2, 1))
	AssertEqual(4, Split["lines"])
	AssertEqual("first|" . Stamp . "1 a", _HC_Join(Split["head"], "|"))
	AssertEqual("last", _HC_Join(Split["tail"], "|"))
	AssertEqual(Stamp . "1", Split["first_time"])
	AssertEqual(Stamp . "2", Split["last_time"])
	Whole := _HCDL_Collect(Raw, _HCDL_Limits(1000, 2, 2))
	AssertEqual(4, Whole["head"].Length, "head and tail covering the day show it once")
	AssertEqual(0, Whole["tail"].Length)
	Plain := _HCDL_Collect("x", _HCDL_Limits())
	AssertEqual("", Plain["first_time"])
	AssertEqual("", Plain["last_time"])
}
Test("day log: the preview is the head and the tail with the day's times (healthcheck-day-log-preview)",
	_HCDL_Preview)

_HCDL_Blocks() {
	Raw := ""
	Loop 600
		Raw .= "line " . A_Index . "`n"
	Got := _HCDL_Collect(Raw, _HCDL_Limits(100000, 1, 1))
	AssertEqual(600, Got["lines"])
	AssertEqual(Raw, Got["text"], "no line is lost or doubled between blocks")
	AssertEqual("line 600", Got["tail"][1])
}
Test("day log: a long day is redacted block by block without loss (healthcheck-day-log-blocks)", _HCDL_Blocks)

_HCDL_Cut() {
	AssertEqual("abc", _DayLog_Cut("abc", 3))
	AssertEqual("ab" . Chr(0x2026), _DayLog_Cut("abc", 2))
	Face := Chr(0x1F600)
	AssertEqual(Face . Face, _DayLog_Cut(Face . Face, 2))
	AssertEqual(Face . Chr(0x2026), _DayLog_Cut(Face . Face, 1))
}
Test("day log: a preview line is cut in characters (healthcheck-day-log-cut)", _HCDL_Cut)

_HCDL_Reply() {
	Refused := _DayLog_Reply(Map("ok", false, "reason", "missing"))
	AssertEqual("action", Refused["type"])
	AssertEqual("day_log", Refused["action"])
	AssertEqual(1, Refused["ok"])
	AssertEqual("missing", Refused["state"])
	AssertEqual(0, Refused["bytes"])
	AssertEqual(0, Refused["cap_bytes"])
	Sized := _DayLog_Reply(Map("ok", false, "reason", "too_large", "bytes", 7, "cap_bytes", 5))
	AssertEqual(7, Sized["bytes"])
	AssertEqual(5, Sized["cap_bytes"])
	Ready := _DayLog_Reply(Map("ok", true, "text", "secret", "bytes", 1, "lines", 2, "cap_bytes", 3,
		"first_time", "a", "last_time", "b", "head", [], "tail", []))
	AssertEqual("ready", Ready["state"])
	AssertEqual(2, Ready["lines"])
	AssertEqual("b", Ready["last_time"])
	AssertFalse(Ready.Has("text"), "the log text never goes to the page")
}
Test("day log: the page learns the state and sizes, never the text (healthcheck-day-log-reply)", _HCDL_Reply)

_HCDL_Retention() {
	Config := Map("day_log", _HCDL_Limits(), "redaction", HealthCheck_Config()["redaction"])
	Caps := []
	Reader := (Cap) => (Caps.Push(Cap), Map("found", true, "size", 2, "text", "a`n"))
	Snapshot := Map("driver", "windows")
	Reply := HealthCheck_DayLogPrepare(Snapshot, Config, _HCDL_Context(), Reader)
	AssertEqual("ready", Reply["state"])
	AssertEqual(1000, Caps[1], "the reader is bounded by the cap")
	AssertEqual(1, Snapshot["day_log_attachment"]["included"])
	AssertEqual(2, Snapshot["day_log_attachment"]["bytes"])
	AssertEqual(1, Snapshot["day_log_attachment"]["lines"])
	AssertEqual("a`n", HealthCheck_DayLogRetained(Snapshot)["text"])
	Other := Map("day_log_attachment", 1)
	AssertEqual(0, HealthCheck_DayLogRetained(Other), "the collection belongs to one snapshot")
	Snapshot.Delete("day_log_attachment")
	AssertEqual(0, HealthCheck_DayLogRetained(Snapshot))
	Snapshot["day_log_attachment"] := 1
	HealthCheck_DayLogDiscard(Snapshot)
	AssertFalse(Snapshot.Has("day_log_attachment"))
	Snapshot["day_log_attachment"] := 1
	AssertEqual(0, HealthCheck_DayLogRetained(Snapshot))
	HealthCheck_DayLogDiscard(0)
	Failed := HealthCheck_DayLogPrepare(Snapshot, Config, _HCDL_Context(),
		(Cap) => Map("found", false, "size", 0, "text", "", "reason", "failed"))
	AssertEqual("failed", Failed["state"])
}
Test("day log: the collection is retained for its own snapshot until discarded (healthcheck-day-log-retained)",
	_HCDL_Retention)

_HCDL_Name() {
	Config := Map("day_log", _HCDL_Limits())
	AssertEqual("p-linux-2026-01-02T03_04.log",
		HealthCheck_DayLogName(Config, Map("driver", "linux", "generated_at", "2026-01-02T03:04")))
	AssertEqual("p-windows-unknown.log", HealthCheck_DayLogName(Config, Map("driver", "windows")))
}
Test("day log: the attachment is named after the report (healthcheck-day-log-name)", _HCDL_Name)

_HCDL_ReadToday() {
	global _LogsDir, LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	SavedSinks := [LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS]
	Had := IsSet(_LogsDir), Saved := Had ? _LogsDir : ""
	Dir := A_Temp . "\hc-daylog-" . A_TickCount . "-" . Random(1, 99999)
	DirCreate(Dir)
	try {
		_LogsDir := Dir
		; The flush before the read must have somewhere real to write
		LOGGER_LOG_PATH := Dir . "\sink.log", LOGGER_ERRORS_LOG_PATH := ""
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		Missing := _DayLog_ReadToday(100)
		AssertEqual(0, Missing["found"])
		AssertFalse(Missing.Has("reason"), "an absent log is missing, not a failed delivery")
		AssertEqual(0, Missing["size"])
		AssertEqual("", Missing["text"])
		Path := LoggerTodayLogPath()
		FileAppend("12345", Path, "UTF-8-RAW")
		Exact := _DayLog_ReadToday(FileGetSize(Path))
		AssertEqual(1, Exact["found"])
		Over := _DayLog_ReadToday(1)
		AssertEqual(1, Over["found"])
		AssertEqual(FileGetSize(Path), Over["size"])
		AssertEqual("", Over["text"], "a file over the cap is measured, never read")
		AssertContains(Exact["text"], "12345")
	} finally {
		LOGGER_LOG_PATH := SavedSinks[1], LOGGER_ERRORS_LOG_PATH := SavedSinks[2]
		_LOGGER_PENDING := SavedSinks[3], _LOGGER_PENDING_ERRORS := SavedSinks[4]
		if Had
			_LogsDir := Saved
		else
			_LogsDir := ""
		try DirDelete(Dir, true)
	}
}
Test("day log: today's file is read only up to the cap (healthcheck-day-log-read)", _HCDL_ReadToday)
