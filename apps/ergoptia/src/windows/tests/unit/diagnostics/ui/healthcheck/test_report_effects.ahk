; tests/unit/diagnostics/ui/healthcheck/test_report_effects.ahk

; ==============================================================================
; MODULE: Diagnostics Report Buttons
; DESCRIPTION:
; Saving, revealing, reporting and opening: attachment names, refused effects
; and their order, the windowless HTML page and the outcome each page action
; answers.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCRE_Effects(Calls, Fail := "") {
	Note(Name, Result := true) {
		Calls.Push(Name)
		return Fail == Name ? false : Result
	}
	return Map(
		"copy", (Text) => Note("copy"),
		"save", (Dir, Name, Text) => Note("save", Dir . "\" . Name),
		"reveal", (Path) => Note("reveal"),
		"make_dir", (Dir) => Note("make_dir"),
		"exists", (Path) => Note("exists"),
		"open", (Path) => Note("open"),
		"open_url", (Url) => Note("open_url"),
		"notify", (Title, Body, Kind) => Note("notify"),
		"alert", (Title, Text) => Note("alert"),
		"identity", () => Map("home", "C:\Users\T", "user", "T"))
}

_HCRE_SaveNames() {
	Dir := A_Temp . "\hc-save-" . A_TickCount . "-" . Random(1, 99999)
	try {
		Seen := []
		Writer := (Path, Text) => (Seen.Push(Path), Seen.Length < 3 ? "exists" : 1)
		AssertEqual(Dir . "\a.b-2.md", _HCReport_Save(Dir, "a.b.md", "x", Writer))
		AssertEqual(Dir . "\a.b.md", Seen[1])
		AssertEqual(Dir . "\a.b-1.md", Seen[2])
		AssertTrue(DirExist(Dir), "the folder is created")
		AssertEqual(Dir . "\plain", _HCReport_Save(Dir, "plain", "x", (Path, Text) => 1))
		AssertThrows(() => _HCReport_Save(Dir, "a.md", "x", (Path, Text) => 0))
		AssertThrows(() => _HCReport_Save(Dir, "a.md", "x", (Path, Text) => "failed"))
		AssertThrows(() => _HCReport_Save(Dir, "a.md", "x", 5))
		AssertThrows(() => _HCReport_Save(Dir, "a.md", "x", "0"))
		Tries := []
		AssertThrows(() => _HCReport_Save(Dir, "a.md", "x", (Path, Text) => (Tries.Push(Path), "exists")))
		AssertEqual(1000, Tries.Length, "the search for a free name is bounded")
		AssertEqual(Dir . "\a-999.md", Tries[1000])
	} finally {
		try DirDelete(Dir, true)
	}
}
Test("diagnostics report buttons: a taken attachment name gets a numbered one (healthcheck-report-names)",
	_HCRE_SaveNames)

_HCRE_EffectsOverrides() {
	Effects := _HCReport_Effects()
	for Name in ["copy", "save", "reveal", "make_dir", "exists", "open", "open_url", "notify", "alert", "identity"]
		AssertTrue(HasMethod(Effects[Name], "Call"), Name)
	Marker := (*) => "mine"
	Changed := _HCReport_Effects(Map("copy", Marker))
	AssertEqual("mine", Changed["copy"].Call("x"))
	AssertTrue(Changed["save"] == Effects["save"], "the other effects stay")
	AssertTrue(Effects["make_dir"].Call(A_Temp))
	AssertTrue(Effects["exists"].Call(A_ComSpec))
	AssertFalse(Effects["exists"].Call(A_Temp . "\no-such-" . A_TickCount))
}
Test("diagnostics report buttons: a test replaces only the effects it names (healthcheck-report-effects)",
	_HCRE_EffectsOverrides)

_HCRE_Identity() {
	global _ConfigDir
	Had := IsSet(_ConfigDir), Saved := Had ? _ConfigDir : ""
	try {
		_ConfigDir := "D:\cfg\"
		Identity := _HCReport_Identity()
		AssertEqual(EnvGet("USERPROFILE"), Identity["home"])
		AssertEqual(A_UserName, Identity["user"])
		AssertEqual("D:\cfg", Identity["config_dir"])
		Context := HealthCheck_RedactionContext()
		AssertEqual("D:\cfg", Context["config_dir"])
		AssertEqual(1, Context["case_insensitive"])
		Bare := HealthCheck_RedactionContext(Map("identity", () => Map("home", "h", "user", "u")))
		AssertEqual("", Bare["config_dir"])
		AssertEqual("h", Bare["home"])
		AssertEqual("u", Bare["user"])
	} finally {
		if Had
			_ConfigDir := Saved
	}
}
Test("diagnostics report buttons: redaction knows the profile, account and configuration (healthcheck-redaction-context)",
	_HCRE_Identity)

_HCRE_SaveAndReveal() {
	Calls := []
	Effects := _HCRE_Effects(Calls)
	Paths := Map("diagnostics_dir", "D")
	AssertEqual("D\n.md", _HCReport_SaveAndReveal(Effects, Paths, "n.md", "t", Map("name", "l", "text", "x")))
	AssertEqual("save,save,reveal", _HC_Join(Calls, ","))
	Calls.Length := 0
	AssertEqual("D\n.md", _HCReport_SaveAndReveal(_HCRE_Effects(Calls, "reveal"), Paths, "n.md", "t"),
		"a refused reveal keeps the saved report")
	AssertEqual("save,reveal", _HC_Join(Calls, ","))
	AssertThrows(() => _HCReport_SaveAndReveal(Effects, Map(), "n.md", "t"))
}
Test("diagnostics report buttons: the report is saved then selected (healthcheck-report-reveal)",
	_HCRE_SaveAndReveal)

; Performs one action on a fixture snapshot, the text being the approved one.
_HCRE_Perform(Name, Calls, Fail := "", Paths := 0, Extra := 0) {
	Config := HealthCheck_Config()
	Snapshot := Map("schema_version", 2, "driver", "windows", "generated_at", "2026-01-02T03:04:05Z",
		"sections", Map())
	Action := Map("action", Name, "text", HealthCheck_ShareDocument(Snapshot, Config["schema"])["text"])
	if Extra is Map
		for Key, Value in Extra
			Action[Key] := Value
	return HealthCheck_PerformAction(Action, Paths is Map ? Paths : Map("diagnostics_dir", "D"), Config,
		_HCRE_Effects(Calls, Fail), Snapshot)
}

_HCRE_Actions() {
	Calls := []
	AssertEqual(1, _HCRE_Perform("copy", Calls)["ok"])
	AssertEqual("copy", _HC_Join(Calls, ","))
	AssertEqual(0, _HCRE_Perform("copy", [], "copy")["ok"])
	Saved := _HCRE_Perform("save", [])
	AssertEqual(1, Saved["ok"])
	AssertContains(Saved["path"], "D\")
	AssertFalse(_HCRE_Perform("copy", []).Has("path"))
	Calls := []
	Reported := _HCRE_Perform("report", Calls)
	AssertEqual(1, Reported["ok"])
	AssertEqual("copy,save,reveal,open_url", _HC_Join(Calls, ","))
	AssertContains(Reported["path"], "D\")
	Calls := []
	AssertEqual(0, _HCRE_Perform("report", Calls, "open_url")["ok"])
	Calls := []
	AssertEqual(0, _HCRE_Perform("report", Calls, "copy")["ok"])
	AssertEqual("copy", _HC_Join(Calls, ","))
	AssertEqual(0, _HCRE_Perform("copy", [], , , Map("day_log", true))["ok"])
	AssertEqual(0, _HCRE_Perform("copy", [], , , Map("text", "another preview"))["ok"])
	AssertEqual(0, _HCRE_Perform("dance", [])["ok"])
}
Test("diagnostics report buttons: copy, save and report answer their outcome (healthcheck-actions-outcome)",
	_HCRE_Actions)

_HCRE_OpenPath() {
	Paths := Map("logs_dir", "D:\logs", "errors_today", "D:\logs\e.log")
	Open(Id, Calls, Fail := "") => _HCRE_Perform("open_path", Calls, Fail, Paths, Map("id", Id))
	Calls := []
	AssertEqual(1, Open("logs_dir", Calls)["ok"])
	AssertEqual("make_dir,exists,open", _HC_Join(Calls, ","))
	Calls := []
	AssertEqual(1, Open("errors_today", Calls)["ok"])
	AssertEqual("exists,open", _HC_Join(Calls, ","), "a file is never created")
	Missing := Open("errors_today", [], "exists")
	AssertEqual(0, Missing["ok"])
	AssertEqual(1, Missing["missing"])
	Refused := Open("logs_dir", Calls := [], "exists")
	AssertEqual(0, Refused["ok"])
	AssertFalse(Refused.Has("missing"), "a folder that could not be created is a failure")
	AssertFalse(Open("errors_today", [], "open").Has("missing"))
	AssertEqual(0, Open("errors_today", [], "open")["ok"])
	Calls := []
	AssertEqual(0, Open("crash_dir", Calls)["ok"])
	AssertEqual(0, Calls.Length)
}
Test("diagnostics report buttons: open_path creates folders only and says a missing file (healthcheck-open-path)",
	_HCRE_OpenPath)

_HCRE_Suggest() {
	Calls := []
	AssertTrue(HealthCheck_SuggestFeature(_HCRE_Effects(Calls)))
	AssertEqual("open_url", _HC_Join(Calls, ","))
	Calls := []
	AssertFalse(HealthCheck_SuggestFeature(_HCRE_Effects(Calls, "open_url")))
	AssertEqual("open_url,notify", _HC_Join(Calls, ","))
	Line := "check=field_report verdict=pass request=a.b:1-2 steps=3"
	Calls := []
	AssertTrue(HealthCheck_ReportFieldRun(Line, "report", _HCRE_Effects(Calls)))
	AssertEqual("copy,open_url", _HC_Join(Calls, ","))
	Calls := []
	AssertFalse(HealthCheck_ReportFieldRun(Line, "report", _HCRE_Effects(Calls, "copy")))
	AssertEqual("copy", _HC_Join(Calls, ","), "no form without the report on the clipboard")
	AssertFalse(HealthCheck_ReportFieldRun(Line, "report", _HCRE_Effects([], "open_url")))
	for Bad in [5, "check=field_report verdict=pass request=a b\c", "x " . Line, Line . " C:\x",
		"check=field_report verdict= request=a"]
		AssertThrows(HealthCheck_ReportFieldRun.Bind(Bad, "report", _HCRE_Effects([])))
}
Test("diagnostics report buttons: the feature and field-report forms (healthcheck-report-forms)", _HCRE_Suggest)

_HCRE_Html() {
	AssertEqual("&amp;lt;&lt;&gt;&quot;&#39;", _HCReport_EscapeHtml("&lt;<>" . Chr(34) . Chr(39)))
	Page := HealthCheck_RenderHtml("T<", "L&", "R>", "body <b>", 'e"n')
	Lines := StrSplit(Page, "`n")
	AssertEqual(12, Lines.Length, "eleven lines and the final line feed")
	AssertEqual("", Lines[12])
	AssertEqual("<!doctype html>", Lines[1])
	AssertEqual('<html lang="e&quot;n">', Lines[2])
	AssertEqual("<title>T&lt;</title>", Lines[4])
	AssertEqual("</head><body>", Lines[6])
	AssertEqual("<h1>T&lt;</h1>", Lines[7])
	AssertEqual("<p>L&amp;</p>", Lines[8])
	AssertEqual("<p>R&gt;</p>", Lines[9])
	AssertEqual("<pre>body &lt;b&gt;</pre>", Lines[10])
	AssertEqual("</body></html>", Lines[11])
	AssertFalse(InStr(Page, "<script"))
}
Test("diagnostics report buttons: the windowless page escapes every text (healthcheck-report-html)", _HCRE_Html)
