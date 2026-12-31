; tests/unit/core/network/refusals/test_system_proxy_exceptions.ahk

; ==============================================================================
; MODULE: The Exceptions Windows Keeps for Its Proxy
; DESCRIPTION:
; A list in Internet Options with « [::1] », « a:80 » or « 10.0.0.0/8 » stopped
; the requests. The driver replays here the cases its PowerShell workers replay
; too (tests/corpus/network/system_proxy_exception_vectors.json), and says once
; what it could not read.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\adapters\test_system_proxy_selection.ahk

; Runs Body as if nothing had been said yet of what is left out.
_ProxExc_Fresh(Body) {
	global _SYSTEM_PROXY_LEFT_OUT_SAID
	Saved := _SYSTEM_PROXY_LEFT_OUT_SAID
	try {
		_SYSTEM_PROXY_LEFT_OUT_SAID := 0
		return Body.Call()
	} finally _SYSTEM_PROXY_LEFT_OUT_SAID := Saved
}

_ProxExc_Said(Lines) {
	Said := ""
	for Line in Lines
		if InStr(Line, "[WARNING] [HttpClient]") && RegExMatch(Line, "(\d+) exception\(s\) of the Windows proxy settings", &Count)
			Said .= Count[1] . " "
	return Said
}

; One shared case: the relay chosen for the address, and what is said of the list.
_ProxExc_Vector(Row) {
	Named := Row["url"] . " less <" . Row["exceptions"] . ">"
	Answers := []
	Choose := () => Answers.Push(SystemProxy_SelectStatic(_ProxSel_Config("p:80", Row["exceptions"]), Row["url"], true)["proxy"])
	Lines := _ProxExc_Fresh(() => CoreCapturedLog(Choose))
	AssertEqual(Row["direct"] ? "" : "http://p:80", Answers[1], Named)
	AssertEqual(Row["left_out"] ? Row["left_out"] . " " : "", _ProxExc_Said(Lines), "said of " . Named)
}

_ProxExc_Vectors() {
	global _SharedDir
	Cases := JsonParse(FSReadStrict(_SharedDir . "\tests\corpus\network\system_proxy_exception_vectors.json"))["cases"]
	AssertTrue(Cases.Length > 50, "the shared cases are there")
	for Row in Cases
		_ProxExc_Vector(Row)
}
Test("proxy exceptions: every one that can be read is applied, and none stops a request (windows-proxy-exceptions)", _ProxExc_Vectors)

_ProxExc_Native() {
	Read(Exceptions, Url) {
		PacRun := { Urls: [Url], Config: _ProxSel_Config() }
		Receipt := '{"version":1,"status":"completed","results":[{"ok":true,"kind":"named_proxy","access_type":3,"proxy":"p:80","bypass":"'
			. Exceptions . '","native_error":0,"stage":"lookup"}]}'
		return _SystemProxy_ParseNativeAnswers(PacRun, Receipt, &Metadata)[Url] . " " . Metadata[Url]["source"]
	}
	Ask(Exceptions, Url) => _ProxExc_Fresh(() => Read(Exceptions, Url))
	AssertEqual("http://p:80 native_proxy", Ask("[::1];10.0.0.0/8", "https://a.example/"), "an answer of Windows with exceptions is followed")
	AssertEqual(" native_bypass", Ask("<x>;a.example:443", "https://a.example/"), "and its exceptions are applied, the port too")
	AssertEqual("http://p:80 native_proxy", Ask("a.example:80", "https://a.example/"), "for that port alone")
}
Test("proxy exceptions: those of a native answer are applied too (windows-proxy-exceptions)", _ProxExc_Native)

_ProxExc_Once() {
	Several() {
		for Exceptions in ["<x>", "<x>", "a.example", "<x>", "<x>;<y>", "<x>;<y>"]
			SystemProxy_IsBypassed(Exceptions, "h.example")
	}
	Lines := _ProxExc_Fresh(() => CoreCapturedLog(Several))
	AssertEqual("1 2 ", _ProxExc_Said(Lines), "said once, and again only when the number changed")
	AssertEqual(0, CoreCapturedLogCount(Lines, "<x>"), "without the text of the setting, which can name a private host")
}
Test("proxy exceptions: what is left out is said once (windows-proxy-exceptions)", _ProxExc_Once)
