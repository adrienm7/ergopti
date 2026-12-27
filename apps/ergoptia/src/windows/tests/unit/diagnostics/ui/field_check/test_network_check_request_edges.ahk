; tests/unit/diagnostics/ui/field_check/test_network_check_request_edges.ahk

; ==============================================================================
; MODULE: Network Check Request Edge Tests (Windows)
; DESCRIPTION:
; The request the check sends through the managed transport, what a refused
; dispatch reports, a missing PAC in both its steps and the logged refusal of a
; second run.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces the managed request's methods, then restores them.
_NCRE_Stubbed(Heard, Body) {
	Proto := CurlAsyncRequest.Prototype
	Saved := Map()
	Stubs := Map(
		"Open", (Self, Args*) => Heard.Push("open " . Args[1]),
		"SetRequestHeader", (Self, Name, Value) => Heard.Push("header " . Name . ": " . Value),
		"SetTimeouts", (Self, *) => 0,
		"SetManagedRouting", (Self, *) => 0,
		"SetDeadline", (Self, *) => 0,
		"Send", (Self, *) => false)
	for Name, Fn in Stubs {
		Saved[Name] := Proto.GetOwnPropDesc(Name)
		Proto.DefineProp(Name, { Call: Fn })
	}
	try Body.Call()
	finally {
		for Name, Desc in Saved
			Proto.DefineProp(Name, Desc)
	}
}

_NCRE_Refused() {
	Heard := [], Got := []
	_NCRE_Stubbed(Heard, () => _NetworkCheck_Request("https://feed.invalid/a", (Result) => Got.Push(Result)))
	AssertEqual("open GET", Heard[1])
	AssertEqual("header Accept: application/atom+xml", Heard[2])
	AssertEqual(1, Got.Length, "a refused dispatch settles at once")
	AssertFalse(Got[1]["ok"])
	AssertEqual(0, Got[1]["status"])
	AssertEqual("", Got[1]["stage"])
}
Test("network request: a refused dispatch is a failed request with no stage (network-request-edges)", _NCRE_Refused)

_NCRE_NoPac() {
	Report := _NCE_Run(Map())
	AssertEqual("skip:no_pac", _NCE_Step(Report, "pac_download"))
	AssertEqual("skip:no_pac", _NCE_Step(Report, "pac_script"))
}
Test("network check: without a PAC both PAC steps say so (network-request-edges)", _NCRE_NoPac)

_NCRE_Busy() {
	Held := [], Lines := []
	Deps := Map("settings", () => Map("kinds", "none", "pac_url", ""), "feed_url", () => "u",
		"route", (Url, Callback) => (Held.Push(Callback), true),
		"request", (Url, Callback) => Callback.Call(Map("ok", true, "status", 200)))
	try {
		AssertTrue(NetworkCheck_Run((*) => 0, Deps))
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertFalse(NetworkCheck_Run((*) => 0, Deps))
	} finally {
		LoggerClearTestSink()
		if Held.Length
			Held[1].Call(Map("ok", true, "source", "system_direct"))
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	AssertContains(Text, "Network check refused: another one is still running.")
}
Test("network check: a refused second run is logged (network-request-edges)", _NCRE_Busy)
