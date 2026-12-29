; tests/unit/diagnostics/engine/reports/test_issue_link_cut_points.ahk

; ==============================================================================
; MODULE: Issue Link Cut Point Tests (Windows)
; DESCRIPTION:
; What the issue link keeps when it cuts a value holding surrogates, how it
; fills the owner and repository of its base URL, the note it appends, the
; text its overflow errors carry and the type of a fitted report.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_ILCP_Templates(MaxUrl := 4000, Base := "https://x/{owner}/{repo}/new") {
	return Map("issue_new_url", Base, "max_url_bytes", MaxUrl, "truncation_marker", "~",
		"templates", Map("t", Map("file", "f.yml", "title_prefix", "P ", "fields", ["a"])))
}

_ILCP_Repo() {
	return Map("owner", "o", "repo", "r")
}

_ILCP_Error(Templates, Values) {
	try IssueLink_BuildUrl(Templates, _ILCP_Repo(), "t", Values)
	catch Error as Err
		return Err.Message
	return ""
}





; ==============================
; ==============================
; ======= 2/ Code Points =======
; ==============================
; ==============================

_ILCP_Surrogates() {
	Smile := Chr(0xD83D) . Chr(0xDE00)
	AssertEqual("%F0%9F%98%80a", IssueLink_PercentEncode(Smile . "a"), "the character after a pair is kept")
	Bad := "%EF%BF%BD"
	AssertEqual(Bad . Bad, IssueLink_PercentEncode(Chr(0xDC00) . Chr(0xDC00)),
		"two low surrogates are no pair")
	AssertEqual(Bad . Bad, IssueLink_PercentEncode(Chr(0xDC00) . Chr(0xDFFF)))
	AssertEqual("", IssueLink_PercentEncode(""), "an empty value encodes to nothing")
}
Test("issue link: only a high then a low surrogate make one code point", _ILCP_Surrogates)

_ILCP_CutKeepsWholeCodePoints() {
	Smile := Chr(0xD83D) . Chr(0xDE00)
	Prefix := "https://x/o/r/new?template=f.yml&a="
	Values := Map("a", Smile . "b" . Smile . "c" . Smile . "d")
	; The pair, the letter and the marker fill the fourteen bytes left
	Url := IssueLink_BuildUrl(_ILCP_Templates(StrLen(Prefix) + 14), _ILCP_Repo(), "t", Values)
	AssertEqual(Prefix . "%F0%9F%98%80b~", Url, "a cut keeps whole code points, each once")
	Lone := Map("a", Chr(0xD800) . "bcdefgh")
	Url := IssueLink_BuildUrl(_ILCP_Templates(StrLen(Prefix) + 11), _ILCP_Repo(), "t", Lone)
	AssertEqual(Prefix . "%EF%BF%BDb~", Url, "a lone surrogate is kept as its replacement character")
}
Test("issue link: a cut value keeps whole code points", _ILCP_CutKeepsWholeCodePoints)





; ==========================
; ==========================
; ======= 3/ The URL =======
; ==========================
; ==========================

_ILCP_BaseFilledOnce() {
	Url := IssueLink_BuildUrl(_ILCP_Templates(4000, "https://x/{OWNER}/{owner}/{REPO}/{repo}/{owner}/{repo}"),
		_ILCP_Repo(), "t", Map())
	AssertEqual("https://x/{OWNER}/o/{REPO}/r/{owner}/{repo}?template=f.yml", Url,
		"only the first exact spelling of each placeholder is filled")
}
Test("issue link: the base URL fills its first owner and repo placeholders", _ILCP_BaseFilledOnce)

_ILCP_NoteOfAnotherField() {
	Full := "https://x/o/r/new?template=f.yml&a=" . "aaaaaaaaaa"
	Url := IssueLink_BuildUrl(_ILCP_Templates(StrLen(Full) - 1), _ILCP_Repo(), "t", Map("a", "aaaaaaaaaa"),
		Map("b", "N"))
	AssertEqual("https://x/o/r/new?template=f.yml&a=aaaaaaaa~", Url, "a field without a note gets the marker alone")
}
Test("issue link: a cut field without a note of its own ends with the marker", _ILCP_NoteOfAnotherField)

_ILCP_OverflowMessages() {
	AssertEqual("issue_link: 32 bytes left after every cut, budget 10.",
		_ILCP_Error(_ILCP_Templates(10), Map("a", "aaaa")))
	Templates := _ILCP_Templates()
	Templates["login_redirect_prefix"] := "L="
	Templates["max_redirect_bytes"] := 10
	AssertEqual("issue_link: a 50-byte login redirect left after every cut, budget 10.",
		_ILCP_Error(Templates, Map()))
}
Test("issue link: an overflow names the length left and the budget", _ILCP_OverflowMessages)

_ILCP_FitReturnsText() {
	AssertEqual("String", Type(IssueLink_FitLines(123, 100, "~", "n")), "a number that fits comes back as text")
}
Test("issue link: a pasted report that fits is returned as text", _ILCP_FitReturnsText)
