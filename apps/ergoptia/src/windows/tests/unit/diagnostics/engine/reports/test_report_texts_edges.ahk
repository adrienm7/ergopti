; tests/unit/diagnostics/engine/reports/test_report_texts_edges.ahk

; ==============================================================================
; MODULE: Report Text Edge Tests
; DESCRIPTION:
; What the issue link, the bug report, the error report and the error window
; policy answer at their boundaries, beyond the shared vectors: byte lengths of
; each character, the refusal of broken input, and the exact budgets.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================
; ===============================
; ======= 1/ Issue link =========
; ===============================
; ===============================

_TRT_Templates() {
	return Map("issue_new_url", "https://h/{owner}/{repo}/new", "max_url_bytes", 200,
		"truncation_marker", "~", "templates", Map("bug",
			Map("file", "f.yml", "title_prefix", "[B] ", "fields", ["version", "text"])))
}

_TRT_Url(Templates, Values, Notes := 0, Repository := 0) {
	Repository := Repository is Map ? Repository : Map("owner", "o", "repo", "r")
	return IssueLink_BuildUrl(Templates, Repository, "bug", Values, Notes)
}

_TRT_Encoding() {
	Kept := "azAZ09-._~"
	AssertEqual(Kept, IssueLink_PercentEncode(Kept), "the unreserved characters stay")
	for Pair in [["@", "%40"], ["[", "%5B"], [Chr(0x60), "%60"], ["{", "%7B"], ["/", "%2F"], [":", "%3A"],
		[" ", "%20"], [Chr(0x7F), "%7F"], [Chr(0x80), "%C2%80"], [Chr(0x7FF), "%DF%BF"],
		[Chr(0x800), "%E0%A0%80"], [Chr(0xFFFF), "%EF%BF%BF"], [Chr(0x10000), "%F0%90%80%80"],
		[Chr(0x10FFFF), "%F4%8F%BF%BF"]]
		AssertEqual(Pair[2], IssueLink_PercentEncode(Pair[1]), "encoding of U+" . Format("{:X}", Ord(Pair[1])))
	AssertEqual("12", IssueLink_PercentEncode(12), "a number is encoded as its text")
}
Test("issue link: each byte length of UTF-8 and the unreserved set", _TRT_Encoding)

_TRT_Surrogates() {
	Replacement := "%EF%BF%BD"
	AssertEqual(Replacement, IssueLink_PercentEncode(Chr(0xD800)), "a lone high surrogate")
	AssertEqual(Replacement, IssueLink_PercentEncode(Chr(0xDFFF)), "a lone low surrogate")
	AssertEqual(Replacement . "a", IssueLink_PercentEncode(Chr(0xDBFF) . "a"), "a high surrogate before a letter")
	AssertEqual(Replacement . "%EE%80%80", IssueLink_PercentEncode(Chr(0xDBFF) . Chr(0xE000)))
	AssertEqual("%F4%8F%B0%80", IssueLink_PercentEncode(Chr(0xDBFF) . Chr(0xDC00)))
	AssertEqual(2, _IssueLink_CodePoints("a" . Chr(0x1F600)).Length, "a pair is one code point")
}
Test("issue link: surrogates that have no UTF-8 form", _TRT_Surrogates)

_TRT_BuildRefusals() {
	Good := Map("owner", "o", "repo", "r")
	for Bad in [["not a map", Map("owner", "o")], ["no templates", Map()], ["no such", Map("templates", Map())]]
		AssertThrows(IssueLink_BuildUrl.Bind(Bad[2], Good, "bug", Map()), "templates " . Bad[1])
	for Repository in [Map("repo", "r"), Map("owner", "o"), Map("owner", "", "repo", "r"),
		Map("owner", "o", "repo", ""), ""]
		AssertThrows(IssueLink_BuildUrl.Bind(_TRT_Templates(), Repository, "bug", Map()), "broken repository")
	for Url in ["https://h/{repo}", "https://h/{owner}", "https://h/{Owner}/{repo}"] {
		Templates := _TRT_Templates()
		Templates["issue_new_url"] := Url
		AssertThrows(() => _TRT_Url(Templates, Map()), "url without both placeholders: " . Url)
	}
	Templates := _TRT_Templates()
	Templates["max_redirect_bytes"] := 500
	AssertThrows(() => _TRT_Url(Templates, Map()), "a redirect budget needs its login prefix")
}
Test("issue link: broken templates and repository are refused", _TRT_BuildRefusals)

_TRT_BuildBudgets() {
	Templates := _TRT_Templates()
	Full := "https://h/o/r/new?template=f.yml&title=%5BB%5D%20t&version=1&text=ab"
	AssertEqual(Full, _TRT_Url(Templates, Map("title", "t", "version", "1", "text", "ab")))
	AssertEqual("https://h/o/r/new?template=f.yml", _TRT_Url(Templates, Map()), "empty values add nothing")
	Templates["max_url_bytes"] := StrLen(Full)
	AssertEqual(Full, _TRT_Url(Templates, Map("title", "t", "version", "1", "text", "ab")),
		"a URL at the budget is not cut")
	Templates["max_url_bytes"] := StrLen(Full) - 1
	Cut := _TRT_Url(Templates, Map("title", "t", "version", "1", "text", "abcdef"), Map("text", "n"))
	Assert(StrLen(Cut) <= Templates["max_url_bytes"], "the cut URL fits")
	Templates["max_url_bytes"] := 66
	AssertEqual("https://h/o/r/new?template=f.yml&version=1&text=abcdefghijklmnopq~",
		_TRT_Url(Templates, Map("version", "1", "text", "abcdefghijklmnopqrstuvwxyz")), "cut at the last parameter")
	Templates["max_url_bytes"] := 30
	AssertThrows(() => _TRT_Url(Templates, Map("text", "ab")), "a URL no cut can fit")
}
Test("issue link: the URL budget at its boundary", _TRT_BuildBudgets)

_TRT_ErrorTexts() {
	for Repository in [Map("repo", "r"), Map("owner", "o")]
		_TRT_Says(IssueLink_BuildUrl.Bind(_TRT_Templates(), Repository, "bug", Map()), "needs an owner and a repo")
	Templates := _TRT_Templates()
	Templates["max_redirect_bytes"] := 10
	Templates["login_redirect_prefix"] := "https://h/login?return_to="
	_TRT_Says(() => _TRT_Url(Templates, Map()), "-byte login redirect left after every cut, budget 10.")
	_TRT_Says(() => IssueLink_FitLines("aa`nbbbbbbbbbb", 6, "~", "n"), "not one line fits 6 bytes with its ending.")
}

; The message a refused call raises.
_TRT_Says(Call, Part) {
	Message := "(accepted)"
	try
		Call.Call()
	catch as Err
		Message := Err.Message
	AssertContains(Message, Part)
}
Test("issue link: each refusal says what is wrong", _TRT_ErrorTexts)

_TRT_DroppedThenCut() {
	Templates := _TRT_Templates()
	Templates["max_url_bytes"] := 46
	AssertEqual("https://h/o/r/new?template=f.yml&version=abcd~",
		_TRT_Url(Templates, Map("version", "abcdefghijklmnop", "text", "zz")),
		"a parameter that keeps nothing is dropped, then the one before it is cut")
}
Test("issue link: a dropped parameter hands the cut to the one before", _TRT_DroppedThenCut)

_TRT_OpenFenceCost() {
	Fence := Chr(96) . Chr(96) . Chr(96)
	Block := Fence . "`nx`nyyyyyyyyyyyyyyyyyyyyyyyy"
	AssertEqual(Fence . "`nx`n" . Fence . "`n~`n`nn", IssueLink_FitLines(Block, 14, "~", "n"),
		"the closing fence counts in the budget, and an exact fit is kept")
	AssertThrows(() => IssueLink_FitLines(Block, 13, "~", "n"), "one byte less leaves no line")
}
Test("issue link: a block closed by the cut is counted", _TRT_OpenFenceCost)

_TRT_Cut() {
	AssertEqual("ab~", _IssueLink_CutValue("abcd", 3, 99, "~"), "room for two plus the marker")
	AssertEqual("", _IssueLink_CutValue("abcd", 1, 99, "~"), "no code point fits")
	AssertEqual("abc~", _IssueLink_CutValue("abcd", 99, 99, "~"), "a cut always drops at least one")
	AssertEqual("a~", _IssueLink_CutValue("a ", 99, 99, "~"))
	AssertEqual("a~", _IssueLink_CutValue("a b c", 4, 99, "~"), "the space costs three bytes")
	AssertEqual("a ~", _IssueLink_CutValue("a b c", 5, 99, "~"))
	AssertEqual("a~", _IssueLink_CutValue("a b", 99, 4, "~"), "the redirect budget bounds too")
	AssertEqual("a ~", _IssueLink_CutValue("a b", 99, 8, "~"))
	AssertEqual(0, _IssueLink_ReencodedGrowth("az09-._~"))
	AssertEqual(6, _IssueLink_ReencodedGrowth("%20=&"))
	AssertEqual(10, _IssueLink_RedirectLength("abc", "de%20"), "prefix, url and the growth of the percent")
}
Test("issue link: a value is cut at a whole character in both budgets", _TRT_Cut)

_TRT_Fit() {
	Fence := Chr(96) . Chr(96) . Chr(96)
	AssertEqual("abc", IssueLink_FitLines("abc", 3, "~", "n"), "a text at the budget is unchanged")
	AssertEqual("12", IssueLink_FitLines(12, 3, "~", "n"), "a number is kept as text")
	AssertEqual("aa`n~`n`nn", IssueLink_FitLines("aa`nbbbbbbbbbb`ncc", 8, "~", "n"), "whole lines only")
	AssertEqual("aa`n~`n`nn", IssueLink_FitLines("aa`nbbbbbbbbbb", 7, "~", "n"), "an exact fit")
	AssertThrows(() => IssueLink_FitLines("aa`nbbbbbbbbbb", 6, "~", "n"), "not one line fits")
	AssertThrows(() => IssueLink_FitLines("aaaaaaaaaaaaaaaaaaaa", 8, "~", "n"), "a single long line")
	Block := Fence . "`nx`nyyyyyyyyyyyyyyyyyyyyyyyy"
	AssertEqual(Fence . "`nx`n" . Fence . "`n~`n`nn", IssueLink_FitLines(Block, 16, "~", "n"),
		"a block left open is closed")
	Opening := "a`n" . Fence . "`nxxxxxxxxxxxxxxxxxxxx"
	AssertEqual("a`n~`n`nn", IssueLink_FitLines(Opening, 16, "~", "n"), "an opening line alone is dropped")
	Closed := Fence . "`nx`n" . Fence . "`nyyyyyyyyyyyyyyyyyyyyyyyy"
	AssertEqual(Fence . "`nx`n" . Fence . "`n~`n`nn", IssueLink_FitLines(Closed, 16, "~", "n"),
		"a closed block gets no extra fence")
	AssertEqual(2, _IssueLink_Utf8Bytes("é"))
	AssertEqual(0, _IssueLink_Utf8Bytes(""))
}
Test("issue link: the pasted report keeps whole lines under its budget", _TRT_Fit)





; ===============================
; ===============================
; ======= 2/ Report text ========
; ===============================
; ===============================

_TRT_Dump() {
	Snapshot := Map("b", 2.5, "a", 3.0, "A", "", "d", [], "c", Map(), "e", ["x", Map("k", "1`r`n2")])
	Expected := "A: (empty)`na: 3`nb: 2.50`nc: (none)`nd: (none)`ne:`n  - x`n  -`n    k: 1`n      2"
	AssertEqual(Expected, IssueReport_Dump(Snapshot))
	AssertEqual("", IssueReport_Dump(Map()))
	AssertThrows(() => IssueReport_Dump("x"), "a snapshot must be a Map")
}
Test("issue report: every value of a snapshot, keys sorted", _TRT_Dump)

_TRT_DumpFoldedMap() {
	; A Map that ignores case enumerates a, b, C: the report sorts by code unit
	Snapshot := Map()
	Snapshot.CaseSense := false
	for Key in ["a", "b", "C"]
		Snapshot[Key] := 1
	AssertEqual("C: 1`na: 1`nb: 1", IssueReport_Dump(Snapshot))
}
Test("issue report: keys are ordered by code unit whatever the Map folds", _TRT_DumpFoldedMap)

_TRT_Markdown() {
	Info := Map("version", "1|2", "commit", "c`r`nd", "os", "o", "driver", "d", "generated_utc", "t",
		"warn_count", 3, "err_count", 4)
	Fence := Chr(96) . Chr(96) . Chr(96)
	Text := IssueReport_Markdown(Info, "body")
	Head := "# " . Identifiers.App.DISPLAY_NAME . " diagnostics`n`n| Field | Value |`n| --- | --- |`n"
	Rows := "| Version | 1\|2 |`n| Commit | c d |`n| OS | o |`n| Driver | d |`n| Generated (UTC) | t |`n"
		. "| Warnings / errors this session | 3 / 4 |`n`n" . Fence . "text`nbody`n" . Fence . "`n"
	AssertEqual(Head . Rows, Text)
	Info.Delete("commit")
	AssertContains(IssueReport_Markdown(Info, "body"), "| Commit |  |")
	AssertContains(IssueReport_Markdown(Info, Fence), Chr(96) . Fence . "text`n" . Fence,
		"the fence is longer than the body's backticks")
	AssertEqual(StrReplace(Format("{:5}", ""), " ", Chr(96)), _IssueReport_Fence("x" . Fence . "`n" . Chr(96) . Chr(96) . Chr(96) . Chr(96)))
}
Test("issue report: the Markdown document and its fence", _TRT_Markdown)





; ===============================
; ===============================
; ======= 3/ Error report =======
; ===============================
; ===============================

_TRT_Error() {
	return Map("kind", "error", "module", "Mod", "message", "first`rsecond", "time", "12:00", "recent", [])
}

_TRT_Identity() {
	return Map("version", "v", "commit", "c", "os", "o", "driver", "d", "generated_utc", "g",
		"warn_count", 0, "err_count", 1)
}

_TRT_Compose() {
	Report := ErrorReport_Compose(_TRT_Error(), _TRT_Identity())
	AssertEqual("Mod: first", Report["fields"]["title"])
	AssertEqual("v|o|d", Report["fields"]["version"] . "|" . Report["fields"]["os"] . "|" . Report["fields"]["driver"])
	AssertContains(Report["text"], "error:`n  kind: error`n  message: first")
	Assert(!InStr(Report["text"], "recent_issues"), "no recent issue, no section")
	Error := _TRT_Error()
	Error["recent"] := ["old warning"]
	AssertContains(ErrorReport_Compose(Error, _TRT_Identity())["text"], "recent_issues:`n  - old warning")
	for Field in ["kind", "module", "message", "time", "recent"] {
		Error := _TRT_Error()
		Error.Delete(Field)
		AssertThrows(ErrorReport_Compose.Bind(Error, _TRT_Identity()), "an error without " . Field)
		Error[Field] := 7
		AssertThrows(ErrorReport_Compose.Bind(Error, _TRT_Identity()), "a wrong " . Field)
	}
	AssertThrows(() => ErrorReport_Compose("x", _TRT_Identity()), "an error that is no Map")
	AssertThrows(() => ErrorReport_Compose(_TRT_Error(), "x"), "an identity that is no Map")
}
Test("error report: title, fields, recent issues and refusals", _TRT_Compose)





; ===============================
; ===============================
; ======= 4/ Error policy =======
; ===============================
; ===============================

_TRT_Policy() {
	return Map("signature_separator", "|", "max_dialogs", 1, "window_sec", 10, "present_delay_ms", 0)
}

_TRT_Validate() {
	Policy := _TRT_Policy()
	Assert(ErrorPolicy_Validate(Policy) == Policy, "a good policy is returned")
	for Bad in [["signature_separator", ""], ["signature_separator", 1], ["max_dialogs", 0],
		["max_dialogs", 1.5], ["max_dialogs", "1"], ["window_sec", 0], ["window_sec", -1],
		["window_sec", "10"], ["present_delay_ms", -1], ["present_delay_ms", 0.5]] {
		Policy := _TRT_Policy()
		Policy[Bad[1]] := Bad[2]
		AssertThrows(ErrorPolicy_Validate.Bind(Policy), Bad[1] . " = " . Bad[2])
	}
	for Field in ["signature_separator", "max_dialogs", "window_sec", "present_delay_ms"] {
		Policy := _TRT_Policy()
		Policy.Delete(Field)
		AssertThrows(ErrorPolicy_Validate.Bind(Policy), "no " . Field)
	}
	Policy := _TRT_Policy()
	Policy["window_sec"] := 0.5
	ErrorPolicy_Validate(Policy)
	AssertThrows(() => ErrorPolicy_Validate("x"), "no Map")
	AssertEqual("m|t", ErrorPolicy_Signature(_TRT_Policy(), "m", "t"))
}
Test("error policy: only a complete policy is accepted", _TRT_Validate)

_TRT_Decide(State, At, Template, Enabled := true, Open := false) {
	return ErrorPolicy_Decide(State, _TRT_Policy(),
		Map("module", "m", "template", Template, "at", At, "enabled", Enabled, "open", Open))["verdict"]
}

_TRT_Window() {
	State := ErrorPolicy_NewState()
	AssertEqual("disabled", _TRT_Decide(State, 0, "a", false))
	AssertEqual("show", _TRT_Decide(State, 100, "a"), "a disabled error was not recorded")
	AssertEqual("duplicate", _TRT_Decide(State, 200, "a"))
	AssertEqual("folded", _TRT_Decide(State, 101, "b", true, true))
	AssertEqual("duplicate", _TRT_Decide(State, 300, "b"), "a folded error is seen")
	AssertEqual("rate_limited", _TRT_Decide(State, 109, "c"), "the window still counts")
	AssertEqual("show", _TRT_Decide(State, 110, "c"), "a window as old as the period no longer counts")
	AssertEqual(1, State["shown"].Length)
}
Test("error policy: once per signature, within the budget of the window", _TRT_Window)
