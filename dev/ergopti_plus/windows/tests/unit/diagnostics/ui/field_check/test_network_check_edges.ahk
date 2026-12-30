; tests/unit/diagnostics/ui/field_check/test_network_check_edges.ahk

; ==============================================================================
; MODULE: Network Check Edge Tests (Windows)
; DESCRIPTION:
; Route tokens, settle-once, status boundaries and what a failure keeps out of
; the report.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs the network check with scripted collaborators; returns its report.
_NCE_Run(Overrides) {
	Deps := Map(
		"settings", () => Map("kinds", "none", "pac_url", ""),
		"override_routes", () => false,
		"fetch_pac", (Url, Callback) => Callback.Call(200, ""),
		"feed_url", () => "https://feed.invalid/a",
		"route", (Url, Callback) => (Callback.Call(Map("ok", true, "source", "system_static")), true),
		"request", (Url, Callback) => Callback.Call(Map("ok", true, "status", 200)))
	for Key, Value in Overrides
		Deps[Key] := Value
	Box := {Report: 0, Count: 0}
	NetworkCheck_Run((Report) => (Box.Report := Report, Box.Count += 1), Deps)
	Assert(Box.Count == 1, "one report, once")
	return Box.Report
}

_NCE_Step(Report, Id) {
	for Step in Report["steps"]
		if Step["id"] == Id
			return Step["state"] . ":" . Step["value"]
	return "absent"
}

_NCE_Raise(*) {
	throw Error("private C:\Users\me")
}

_NCE_Sources() {
	Cases := [["system_direct", "", "selected_direct"], ["system_static", "", "selected_proxy"],
		["environment", "", "selected_environment"], ["loopback", "", "selected_direct"],
		["override", "", "selected_direct"], ["override", "h:1", "selected_proxy"], ["new", "", "selected"],
		["", "", "selected"]]
	for Sample in Cases {
		Route := Map("ok", true, "source", Sample[1], "proxy", Sample[2])
		Report := _NCE_Run(Map("route", ((R, Url, Callback) => (Callback.Call(R), true)).Bind(Route)))
		AssertEqual("pass:" . Sample[3], _NCE_Step(Report, "route_lookup"), Sample[1])
	}
	Refused := _NCE_Run(Map("route", (Url, Callback) => (Callback.Call(Map("ok", false, "source", "override_refused")), true)))
	AssertEqual("fail:override_refused", _NCE_Step(Refused, "route_lookup"))
	Other := _NCE_Run(Map("route", (Url, Callback) => (Callback.Call(Map("ok", false, "source", "h:1")), true)))
	AssertEqual("fail:native_refused", _NCE_Step(Other, "route_lookup"), "an unknown source is not echoed")
}
Test("network edges: each route source has its closed token", _NCE_Sources)

_NCE_RouteStarts() {
	Silent := _NCE_Run(Map("route", (Url, Callback) => false))
	AssertEqual("fail:native_refused", _NCE_Step(Silent, "route_lookup"), "a lookup that could not start")
	AssertEqual("pass:http_200", _NCE_Step(Silent, "transfer"))
	Late := _NCE_Run(Map("route", (Url, Callback) => (Callback.Call(Map("ok", true, "source", "environment")),
		Callback.Call(Map("ok", false)), false)))
	AssertEqual("pass:selected_environment", _NCE_Step(Late, "route_lookup"), "the first answer stands")
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Raised := _NCE_Run(Map("route", _NCE_Raise))
	} finally
		LoggerClearTestSink()
	AssertEqual("fail:native_refused", _NCE_Step(Raised, "route_lookup"))
	AssertEqual("absent", _NCE_Step(Raised, "internal_error"))
	All := ""
	for Line in Lines
		All .= Line . "`n"
	AssertContains(All, "The route lookup could not start:")
	AssertContains(All, "Network check finished: fail.")
	NoFeed := _NCE_Run(Map("feed_url", _NCE_Raise))
	AssertEqual("fail:no_target", _NCE_Step(NoFeed, "route_lookup"))
	AssertEqual("skip:not_reached", _NCE_Step(NoFeed, "tls"))
	AssertEqual("fail:no_target", _NCE_Step(NoFeed, "transfer"))
	AssertEqual("skip:get_only", _NCE_Step(NoFeed, "digest"))
}
Test("network edges: a lookup that does not answer still settles once", _NCE_RouteStarts)

_NCE_Statuses() {
	for Sample in [[399, "pass:http_399"], [400, "fail:http_400"], [100, "pass:http_100"]] {
		Report := _NCE_Run(Map("request", ((S, Url, Callback) => Callback.Call(Map("ok", true, "status", S))).Bind(Sample[1])))
		AssertEqual(Sample[2], _NCE_Step(Report, "transfer"))
		AssertEqual("pass:trusted", _NCE_Step(Report, "tls"))
	}
	Pac := _NCE_Run(Map("settings", () => Map("kinds", "pac", "pac_url", "u"),
		"fetch_pac", (Url, Callback) => Callback.Call(304, "")))
	AssertEqual("fail:http_304", _NCE_Step(Pac, "pac_download"))
	AssertEqual("fail:invalid", _NCE_Step(Pac, "pac_script"))
	AssertEqual("info:pac", _NCE_Step(Pac, "proxy_settings"))
	One := _NCE_Run(Map("settings", () => Map("kinds", "pac", "pac_url", "u"),
		"fetch_pac", (Url, Callback) => Callback.Call(1, "")))
	AssertEqual("fail:http_1", _NCE_Step(One, "pac_download"))
	AssertEqual("http_1", NetworkCheck_FailureToken(Map("status", 1, "stage", "other")))
	AssertEqual("failed", NetworkCheck_FailureToken(Map("status", 0)))
}
Test("network edges: the status boundaries", _NCE_Statuses)

_NCE_InternalError() {
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Report := _NCE_Run(Map("settings", () => Map("kinds", "pac", "pac_url", "u"), "override_routes", _NCE_Raise))
	} finally
		LoggerClearTestSink()
	AssertEqual("fail:raised", _NCE_Step(Report, "internal_error"))
	AssertFalse(ComposerCheck_Passed(Report))
	AssertFalse(InStr(ComposerCheck_LogLine(Report, "network"), "Users"), "the report never carries the error text")
	Settled := {Count: 0}
	Run := NetworkCheckRun((R) => Settled.Count += 1, Map())
	_NetworkCheck_Finish(Run)
	_NetworkCheck_Finish(Run)
	AssertEqual(1, Settled.Count)
	All := ""
	for Line in Lines
		All .= Line . "`n"
	AssertContains(All, "Network check result: " . ComposerCheck_LogLine(Report, "network"))
}
Test("network edges: a raising collaborator closes the run once", _NCE_InternalError)

_NCE_Overrides() {
	global _ProxyOverridePublished, _TNC_PacUrl
	Saved := _ProxyOverridePublished
	Config := Map("auto_detect", true, "pac_url", "p", "proxy", "x")
	try {
		_ProxyOverridePublished := "direct"
		AssertEqual("override+pac+discovery+fixed", NetworkCheck_ProxyKinds(Config, (Name) => ""))
		AssertTrue(NetworkCheck_OverrideRoutes())
		_ProxyOverridePublished := "not a relay at all"
		AssertEqual("override", NetworkCheck_ProxyKinds(Map(), (Name) => ""))
		AssertTrue(NetworkCheck_OverrideRoutes(), "a refused override still decides the route")
		_ProxyOverridePublished := ""
		AssertFalse(NetworkCheck_OverrideRoutes())
		for Name in ["https_proxy", "http_proxy", "all_proxy"]
			AssertEqual("env", NetworkCheck_ProxyKinds(Map(), ((N, V) => V == N ? "set" : "").Bind(Name)), Name)
		AssertEqual("env", NetworkCheck_ProxyKinds(Map(), (Name) => "set"), "once")
		AssertEqual("discovery", NetworkCheck_ProxyKinds(Map("auto_detect", true), (Name) => ""))
	} finally
		_ProxyOverridePublished := Saved
}
Test("network edges: an override and each proxy variable are named", _NCE_Overrides)

_NCE_Utf8() {
	Bytes := Buffer(2)
	NumPut("UChar", 0xC0, Bytes), NumPut("UChar", 0x80, Bytes, 1)
	AssertTrue(_NetworkCheck_IsStrictUtf8(Bytes, 0), "nothing is valid")
	AssertFalse(_NetworkCheck_IsStrictUtf8(Bytes, 2))
}
Test("network edges: an empty span is valid text", _NCE_Utf8)

_NCE_Defaults() {
	Deps := _NetworkCheck_DefaultDeps()
	AssertTrue(Deps["settings"] == _NetworkCheck_ReadSettings)
	AssertTrue(Deps["override_routes"] == NetworkCheck_OverrideRoutes)
	AssertTrue(Deps["fetch_pac"] == _NetworkCheck_FetchPac)
	AssertTrue(Deps["request"] == _NetworkCheck_Request)
	AssertEqual(_CLW_SourceUrl("feed"), Deps["feed_url"].Call())
	Read := _NetworkCheck_ReadSettings()
	Config := SystemProxy_ReadIEConfig()
	AssertEqual(NetworkCheck_ProxyKinds(Config), Read["kinds"])
	AssertEqual(Config["pac_url"], Read["pac_url"])
	Shown := []
	Report := ComposerCheck_NewReport()
	NetworkCheck_ShowReport(Report, (Title, Text) => Shown.Push(Title, Text))
	AssertEqual(t("menu.debug.field_check_network"), Shown[1])
	AssertEqual(ComposerCheck_Text(Report, t), Shown[2])
}
Test("network edges: the production collaborators and the window title", _NCE_Defaults)
