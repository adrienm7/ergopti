; tests/unit/diagnostics/engine/test_issue_link_behaviour.ahk

; ==============================================================================
; MODULE: Issue Link Behaviour (Windows)
; DESCRIPTION:
; Exact boundaries of the GitHub issue link builder beyond the shared vectors:
; the unreserved set, the UTF-8 width switches, lone surrogates, inclusive URL,
; redirect and pasted-report budgets, and each refused input.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Percent-Encoding =======
; ===================================
; ===================================

_ILB_UnreservedBoundaries() {
	AssertEqual("AZaz09-._~", IssueLink_PercentEncode("AZaz09-._~"), "every unreserved edge stays literal")
	; The character just outside each unreserved range is encoded
	AssertEqual("%40%5B%60%7B%2F%3A", IssueLink_PercentEncode("@[``{/:"))
}
Test("issue link: only the unreserved ranges stay literal", _ILB_UnreservedBoundaries)

_ILB_Utf8Widths() {
	AssertEqual("%7F", IssueLink_PercentEncode(Chr(0x7F)), "last one-byte code point")
	AssertEqual("%C2%80", IssueLink_PercentEncode(Chr(0x80)), "first two-byte code point")
	AssertEqual("%DF%BF", IssueLink_PercentEncode(Chr(0x7FF)), "last two-byte code point")
	AssertEqual("%E0%A0%80", IssueLink_PercentEncode(Chr(0x800)), "first three-byte code point")
	AssertEqual("%EF%BF%BF", IssueLink_PercentEncode(Chr(0xFFFF)), "last three-byte code point")
	AssertEqual("%F0%90%80%80", IssueLink_PercentEncode(Chr(0xD800) . Chr(0xDC00)), "first surrogate pair")
	AssertEqual("%F4%8F%BF%BF", IssueLink_PercentEncode(Chr(0xDBFF) . Chr(0xDFFF)), "last surrogate pair")
	AssertEqual("12", IssueLink_PercentEncode(12), "a number is encoded as its text")
}
Test("issue link: each UTF-8 width switches at its exact boundary", _ILB_Utf8Widths)

_ILB_LoneSurrogates() {
	Bad := "%EF%BF%BD"
	AssertEqual(Bad, IssueLink_PercentEncode(Chr(0xD800)), "a high surrogate ending the string")
	AssertEqual(Bad . "A", IssueLink_PercentEncode(Chr(0xDBFF) . "A"), "a high surrogate before a plain letter keeps the letter")
	AssertEqual(Bad, IssueLink_PercentEncode(Chr(0xDC00)), "a lone low surrogate")
	AssertEqual(Bad, IssueLink_PercentEncode(Chr(0xDFFF)))
	AssertEqual(Bad . "%F0%90%80%80", IssueLink_PercentEncode(Chr(0xD800) . Chr(0xD800) . Chr(0xDC00)),
		"only the unpaired high surrogate is replaced")
	AssertEqual(Bad . "%EE%80%80", IssueLink_PercentEncode(Chr(0xD800) . Chr(0xE000)),
		"the code point after the low range is not a pair")
}
Test("issue link: a lone surrogate becomes U+FFFD", _ILB_LoneSurrogates)

_ILB_ReencodedGrowth() {
	AssertEqual(0, _IssueLink_ReencodedGrowth("AZaz09-._~"))
	AssertEqual(4, _IssueLink_ReencodedGrowth("%41-a="), "the percent sign and the equals sign each grow by two")
	AssertEqual(25, _IssueLink_RedirectLength("LOGIN=", "a/b?c%20d=1"),
		"prefix 6, url 11, four reserved characters grown by two")
}
Test("issue link: the login redirect grows by two bytes per reserved character", _ILB_ReencodedGrowth)





; ====================================
; ====================================
; ======= 2/ Cutting One Value =======
; ====================================
; ====================================

; "!" encodes to %21: three URL bytes, five once encoded again.
_ILB_CutAtTheBudget() {
	AssertEqual("ab!", _IssueLink_CutValue("abcdef", 5, 1000, "!"), "a character that exactly fits is kept")
	AssertEqual("a!", _IssueLink_CutValue("abcdef", 4, 1000, "!"))
	AssertEqual("", _IssueLink_CutValue("abcdef", 3, 1000, "!"), "a marker with no code point is no cut")
	AssertEqual("abcde!", _IssueLink_CutValue("abcdef", 100, 1000, "!"), "a cut never keeps the whole value")
	AssertEqual("", _IssueLink_CutValue("a", 100, 1000, "!"), "a single code point cannot be shortened")
}
Test("issue link: a value is cut at the exact URL budget", _ILB_CutAtTheBudget)

_ILB_CutAtTheRedirectBudget() {
	; A space costs 3 URL bytes and 5 redirect bytes
	AssertEqual(" !", _IssueLink_CutValue("  x", 1000, 10, "!"), "marker 5 plus one space 5")
	AssertEqual("", _IssueLink_CutValue("  x", 1000, 9, "!"), "one redirect byte short")
}
Test("issue link: a value is cut at the exact redirect budget", _ILB_CutAtTheRedirectBudget)





; ================================
; ================================
; ======= 3/ The Issue URL =======
; ================================
; ================================

_ILB_Templates(MaxUrl := 4000) {
	return Map("issue_new_url", "https://x/{owner}/{repo}/new", "max_url_bytes", MaxUrl, "truncation_marker", "~",
		"templates", Map("t", Map("file", "f.yml", "title_prefix", "P ", "fields", ["a", "b"])))
}

_ILB_Repo() {
	return Map("owner", "o", "repo", "r")
}

_ILB_ExactBudgetIsNotCut() {
	Values := Map("title", "T", "a", "aaaa", "b", "bbbbbbbbbb")
	Full := "https://x/o/r/new?template=f.yml&title=P%20T&a=aaaa&b=bbbbbbbbbb"
	AssertEqual(Full, IssueLink_BuildUrl(_ILB_Templates(StrLen(Full)), _ILB_Repo(), "t", Values),
		"a URL exactly at the budget is whole")
	AssertEqual("https://x/o/r/new?template=f.yml&title=P%20T&a=aaaa&b=bbbbbbbb~",
		IssueLink_BuildUrl(_ILB_Templates(StrLen(Full) - 1), _ILB_Repo(), "t", Values),
		"one byte over cuts the last field only")
}
Test("issue link: the URL budget is inclusive", _ILB_ExactBudgetIsNotCut)

_ILB_EmptyTitleAndNumbers() {
	AssertEqual("https://x/o/r/new?template=f.yml&b=5",
		IssueLink_BuildUrl(_ILB_Templates(), _ILB_Repo(), "t", Map("title", "", "a", "", "b", 5)))
}
Test("issue link: an empty title adds no parameter", _ILB_EmptyTitleAndNumbers)

_ILB_NoteFollowsTheMarker() {
	Full := "https://x/o/r/new?template=f.yml&a=" . "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	Url := IssueLink_BuildUrl(_ILB_Templates(StrLen(Full) - 1), _ILB_Repo(), "t",
		Map("a", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), Map("a", "N", "b", "other"))
	AssertTrue(RegExMatch(Url, "^https://x/o/r/new\?template=f\.yml&a=a+~%0A%0AN$") > 0,
		"marker, blank line and the note of the cut field: " . Url)
	AssertTrue(StrLen(Url) <= StrLen(Full) - 1, "the note is counted in the budget")
}
Test("issue link: the note of a cut field follows the marker", _ILB_NoteFollowsTheMarker)

_ILB_RedirectBudgetIsInclusive() {
	Full := "https://x/o/r/new?template=f.yml&a=aaaaaaaaaa"
	Templates := _ILB_Templates()
	Templates["login_redirect_prefix"] := "L="
	; Ten reserved characters in the URL, so the redirect is 2 + length + 20
	Templates["max_redirect_bytes"] := StrLen(Full) + 22
	AssertEqual(Full, IssueLink_BuildUrl(Templates, _ILB_Repo(), "t", Map("a", "aaaaaaaaaa")))
	Templates["max_redirect_bytes"] := StrLen(Full) + 21
	AssertEqual("https://x/o/r/new?template=f.yml&a=aaaaaaaa~",
		IssueLink_BuildUrl(Templates, _ILB_Repo(), "t", Map("a", "aaaaaaaaaa")),
		"the redirect alone is over budget while the URL fits")
}
Test("issue link: the login redirect budget is inclusive and binds on its own", _ILB_RedirectBudgetIsInclusive)

_ILB_Refusal(Templates, Repository, Id := "t") {
	try IssueLink_BuildUrl(Templates, Repository, Id, Map("a", "v"))
	catch ValueError as Err
		return Err.Message
	return ""
}

_ILB_InvalidInputs() {
	AssertContains(_ILB_Refusal("x", _ILB_Repo()), "unknown template 't'")
	AssertContains(_ILB_Refusal(Map(), _ILB_Repo()), "unknown template")
	AssertContains(_ILB_Refusal(_ILB_Templates(), _ILB_Repo(), "nope"), "unknown template 'nope'")
	for Repository in ["x", Map("repo", "r"), Map("owner", "o"), Map("owner", "", "repo", "r"), Map("owner", "o", "repo", "")]
		AssertContains(_ILB_Refusal(_ILB_Templates(), Repository), "needs an owner and a repo")
	for Base in ["https://x/{repo}", "https://x/{owner}", "https://x/{Owner}/{repo}", "https://x/{owner}/{Repo}"] {
		Templates := _ILB_Templates()
		Templates["issue_new_url"] := Base
		AssertContains(_ILB_Refusal(Templates, _ILB_Repo()), "must contain {owner} and {repo}")
	}
	for Prefix in ["", 7] {
		Templates := _ILB_Templates()
		Templates["max_redirect_bytes"] := 5000
		Templates["login_redirect_prefix"] := Prefix
		AssertContains(_ILB_Refusal(Templates, _ILB_Repo()), "needs login_redirect_prefix")
	}
}
Test("issue link: each malformed input is refused with its reason", _ILB_InvalidInputs)

_ILB_NothingFits() {
	Bare := "https://x/o/r/new?template=f.yml"
	AssertEqual(Bare, IssueLink_BuildUrl(_ILB_Templates(StrLen(Bare)), _ILB_Repo(), "t", Map("a", "aaaa")),
		"every field is dropped, the template never")
	AssertThrows(IssueLink_BuildUrl.Bind(_ILB_Templates(StrLen(Bare) - 1), _ILB_Repo(), "t", Map("a", "aaaa")))
	Templates := _ILB_Templates()
	Templates["login_redirect_prefix"] := "L="
	Templates["max_redirect_bytes"] := 10
	AssertThrows(IssueLink_BuildUrl.Bind(Templates, _ILB_Repo(), "t", Map()),
		"a template alone over the redirect budget is an error, not a silent success")
}
Test("issue link: a URL that cannot fit is an error", _ILB_NothingFits)





; ====================================
; ====================================
; ======= 4/ The Pasted Report =======
; ====================================
; ====================================

_ILB_FitBoundaries() {
	Text := "aaaa`nbbbb`ncccccccccc"
	; The ending "M`n`nN" is 4 bytes
	AssertEqual(Text, IssueLink_FitLines(Text, 20, "M", "N"), "a text exactly at the budget is unchanged")
	AssertEqual("aaaa`nbbbb`nM`n`nN", IssueLink_FitLines(Text, 19, "M", "N"))
	AssertEqual("aaaa`nbbbb`nM`n`nN", IssueLink_FitLines(Text, 14, "M", "N"), "a prefix exactly at the budget is kept")
	AssertEqual("aaaa`nM`n`nN", IssueLink_FitLines(Text, 13, "M", "N"))
	AssertEqual("aaaa`nM`n`nN", IssueLink_FitLines(Text, 9, "M", "N"))
	AssertThrows(IssueLink_FitLines.Bind(Text, 8, "M", "N"), "not even one line fits")
	AssertThrows(IssueLink_FitLines.Bind("aaaaaaaaaaaaaaaaaaaa", 10, "M", "N"), "a single line is never kept whole by a cut")
}
Test("issue link: the pasted report keeps whole lines up to the exact byte", _ILB_FitBoundaries)

_ILB_FitOpenBlock() {
	Fence := '``````'
	Text := "intro`n" . Fence . "text`nbbbb`ncccccccccccccccccccc`n" . Fence
	AssertEqual("intro`n" . Fence . "text`nbbbb`n" . Fence . "`nM`n`nN", IssueLink_FitLines(Text, 27, "M", "N"),
		"the block cut open is closed, its closing line counted")
	AssertEqual("intro`nM`n`nN", IssueLink_FitLines(Text, 26, "M", "N"),
		"one byte short of the closing line, the bare opening line is dropped too")
	Closed := Fence . "`na`n" . Fence . "`nzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
	AssertEqual(Fence . "`na`n" . Fence . "`nM`n`nN", IssueLink_FitLines(Closed, 14, "M", "N"),
		"a closed block gets no second closing line")
	AssertThrows(IssueLink_FitLines.Bind(Fence . "`n" . "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", 12, "M", "N"),
		"an opening line alone keeps nothing")
}
Test("issue link: a cut code block is closed or not opened", _ILB_FitOpenBlock)
