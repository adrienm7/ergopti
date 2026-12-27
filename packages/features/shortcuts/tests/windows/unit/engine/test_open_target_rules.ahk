; tests/unit/shortcuts/engine/test_open_target_rules.ahk

; ==============================================================================
; MODULE: Open Target Classification Rules (Windows)
; DESCRIPTION:
; What a selected text is taken to name, one boundary at a time: the shared
; corpus proves the three drivers agree, this file proves that each rule of the
; Windows classifier answers on both sides of its limit, so a malformed address,
; path or key is never opened as if it were one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_OTRL_Env(Name) {
	static Values := Map("USERPROFILE", "C:\Users\ada", "A", "one", "B_2", "two",
		"ProgramFiles(x86)", "C:\PF86")
	return Values.Get(Name, "")
}

; @param Cases {Array} [text, kind, target] triples.
_OTRL_Check(Cases) {
	for _, Row in Cases {
		Got := OpenTarget_Classify(Row[1], _OTRL_Env)
		Label := "<" . Row[1] . ">"
		AssertEqual(Row[2], Got["kind"], Label . " kind")
		AssertEqual(Row[3], Got["target"], Label . " target")
		AssertEqual("", Got["reason"], Label . " reason")
	}
}

; @param Texts {Array} Selections that name nothing and are searched as written.
_OTRL_Searched(Texts) {
	for _, Text in Texts
		_OTRL_Check([[Text, "search", Text]])
}





; =====================================
; =====================================
; ======= 2/ Selection envelope =======
; =====================================
; =====================================

_OTRL_NothingSelected() {
	for _, Value in ["", "   ", 5, Map(), 0]
		_OTRL_CheckEmpty(Value)
	for _, Space in [" ", "`t", "`r", "`n", "`v", "`f", Chr(0xA0), Chr(0x202F), Chr(0x200B), Chr(0xFEFF)] {
		_OTRL_CheckEmpty(Space . Space)
		_OTRL_Check([[Space . "example.org" . Space, "url", "https://example.org"]])
	}
	_OTRL_Check([["  hello world  ", "search", "hello world"]])
}

_OTRL_CheckEmpty(Value) {
	Got := OpenTarget_Classify(Value, _OTRL_Env)
	AssertEqual("empty", Got["kind"])
	AssertEqual("", Got["target"])
	AssertEqual("", Got["reason"])
}
Test("copy_selected_path: a blank selection names nothing, whatever space it is made of", _OTRL_NothingSelected)

_OTRL_SeveralLinesAreSearched() {
	for _, Text in ["C:\a`nb", "C:\a`rb", "https://a.org`nhttps://b.org"]
		AssertEqual("search", OpenTarget_Classify(Text, _OTRL_Env)["kind"], Text)
	_OTRL_Searched(["C:\a`nb"])
}
Test("copy_selected_path: a selection of several lines is searched, never opened", _OTRL_SeveralLinesAreSearched)

_OTRL_Kinds() {
	global OPEN_TARGET_KINDS
	Expected := ["url", "path", "registry", "search", "file_name", "unsupported", "empty"]
	AssertEqual(Expected.Length, OPEN_TARGET_KINDS.Length)
	for Index, Kind in Expected
		AssertEqual(Kind, OPEN_TARGET_KINDS[Index])
}
Test("copy_selected_path: the classifier publishes the kinds it can answer", _OTRL_Kinds)





; ===========================================
; ===========================================
; ======= 3/ Wrappers and punctuation =======
; ===========================================
; ===========================================

_OTRL_Unwrap() {
	Pairs := [
		['"', '"'], ["'", "'"], [Chr(96), Chr(96)], ["<", ">"], ["(", ")"], ["[", "]"],
		[Chr(0x201C), Chr(0x201D)], [Chr(0x2018), Chr(0x2019)], [Chr(0x201E), Chr(0x201C)],
		[Chr(0xAB), Chr(0xBB)]
	]
	for _, Pair in Pairs {
		AssertEqual("abc", _OpenTarget_Unwrap(Pair[1] . "abc" . Pair[2]), "pair " . Pair[1])
		AssertEqual("a", _OpenTarget_Unwrap(Pair[1] . "a" . Pair[2]), "one character " . Pair[1])
		; An empty pair is not a wrapper around something.
		AssertEqual(Pair[1] . Pair[2], _OpenTarget_Unwrap(Pair[1] . Pair[2]))
		AssertEqual(Pair[1] . "abc", _OpenTarget_Unwrap(Pair[1] . "abc"), "only opened " . Pair[1])
		AssertEqual("abc" . Pair[2], _OpenTarget_Unwrap("abc" . Pair[2]), "only closed " . Pair[1])
	}
	AssertEqual("", _OpenTarget_Unwrap(""))
	AssertEqual('"', _OpenTarget_Unwrap('"'))
	AssertEqual("x", _OpenTarget_Unwrap("( x )"), "the inner text is trimmed")
	AssertEqual("x", _OpenTarget_Unwrap('<"(x)">'), "nested wrappers all go")
	AssertEqual("a(b)c", _OpenTarget_Unwrap("(a(b)c)"))
	AssertEqual("a[b]", _OpenTarget_Unwrap("[a[b]]"))
	AssertEqual("(a) (b)", _OpenTarget_Unwrap("(a) (b)"), "two groups are not one wrapper")
	AssertEqual("[a] [b]", _OpenTarget_Unwrap("[a] [b]"))
	AssertEqual('"a" "b"', _OpenTarget_Unwrap('"a" "b"'))
	Open := Chr(0x201C), Close := Chr(0x201D)
	AssertEqual(Open . "a" . Open . "b" . Close, _OpenTarget_Unwrap(Open . "a" . Open . "b" . Close),
		"a second opening quote refuses the wrapper")
	AssertEqual(Open . "a" . Close . "b" . Close, _OpenTarget_Unwrap(Open . "a" . Close . "b" . Close),
		"an early closing quote refuses the wrapper")
	; A paired quote or angle bracket nested inside is a second quotation.
	for _, Text in [Open . "x " . Open . "y" . Close . " z" . Close, "<a<b>c>",
			Chr(0xAB) . "a" . Chr(0xAB) . "b" . Chr(0xBB) . "c" . Chr(0xBB)]
		AssertEqual(Text, _OpenTarget_Unwrap(Text), "nested quotes are kept whole")
}
Test("copy_selected_path: quotes and brackets around the whole selection are removed", _OTRL_Unwrap)

_OTRL_Balance() {
	for _, Text in ["", "abc", "()", "a(b(c)d)e", "()()"]
		AssertTrue(_OpenTarget_Balanced(Text, "(", ")"), Text)
	for _, Text in ["(", ")", ")(", "(()", "())", "a)b(c"]
		AssertFalse(_OpenTarget_Balanced(Text, "(", ")"), Text)
}
Test("copy_selected_path: brackets count as balanced only when each closes after it opens", _OTRL_Balance)

_OTRL_StripTrailing() {
	Cases := [
		["a.", "a"], ["a,", "a"], ["a;", "a"], ["a:", "a"], ["a!", "a"], ["a?", "a"],
		["a" . Chr(0x2026), "a"], ["a...", "a"], ["a?!", "a"], ["a.,", "a"],
		["a)", "a"], ["a]", "a"], ["a}", "a"], ["a))", "a"], ["(a))", "(a)"],
		["a.)", "a"], ["a).", "a"], ["a).,", "a"],
		["(a)", "(a)"], ["[a]", "[a]"], ["{a}", "{a}"], ["a(b", "a(b"], ["a", "a"],
		["", ""], [".", ""], [")", ""], [".)", ""]
	]
	for _, Row in Cases
		AssertEqual(Row[2], _OpenTarget_StripTrailing(Row[1]), "<" . Row[1] . ">")
}
Test("copy_selected_path: sentence punctuation and unopened brackets after a link are dropped",
	_OTRL_StripTrailing)

_OTRL_RetryKeepsTheRightReading() {
	; A file name ending a sentence.
	_OTRL_Check([["report.txt.", "file_name", "report.txt"],
		; A query mark belongs to the address: the bare name is a different kind.
		["a.pdf?", "url", "https://a.pdf?"],
		["example.com/page.", "url", "https://example.com/page"]])
	for _, Text in ["example.com.", "report.txt.", "C:\a"]
		AssertFalse(OpenTarget_Classify(Text, _OTRL_Env).Has("exact_path"), Text)
	Got := OpenTarget_Classify("C:\a\report.", _OTRL_Env)
	AssertEqual("path", Got["kind"])
	AssertEqual("C:\a\report", Got["target"])
	AssertEqual("C:\a\report.", Got["exact_path"], "the spelling with its dot is kept for the disk")
	_OTRL_Check([["...", "search", "..."], ["(.)", "search", "(.)"], ["mutated.", "search", "mutated."]])
}
Test("copy_selected_path: a punctuated selection keeps the reading of the same kind", _OTRL_RetryKeepsTheRightReading)





; ========================
; ========================
; ======= 4/ Paths =======
; ========================
; ========================

_OTRL_Variables() {
	_OTRL_Check([
		["%A%", "path", "one"],
		["%A%\x", "path", "one\x"],
		["%A%/x", "path", "one\x"],
		["%ProgramFiles(x86)%\x", "path", "C:\PF86\x"],
		["C:\%A%\mid\%B_2%\end", "path", "C:\one\mid\two\end"],
		["C:\%NOPE%\x", "path", "C:\%NOPE%\x"]
	])
	_OTRL_Searched(["%A%x", "%A%x\y", "x%A%", "%1%\x", "%A"])
	AssertEqual("%A%-%A%", _OpenTarget_ExpandVariables("%A%-%A%", (Name) => ""))
	AssertEqual("%A%", _OpenTarget_ExpandVariables("%A%", (Name) => 0),
		"a lookup that answers no text leaves the variable as written")
}
Test("copy_selected_path: a known variable is expanded and an unknown one stays written", _OTRL_Variables)

; The lookup is the caller's: a selection with nothing to strip asks it once.
_OTRL_OneReading() {
	Asked := []
	Lookup(Name) {
		Asked.Push(Name)
		return "value" . Asked.Length
	}
	AssertEqual("value1\x", OpenTarget_Classify("%A%\x", Lookup)["target"])
	AssertEqual(1, Asked.Length)
}
Test("copy_selected_path: an unpunctuated selection is read once", _OTRL_OneReading)

_OTRL_Drives() {
	_OTRL_Check([
		["C:", "path", "C:\"], ["c:\", "path", "c:\"], ["C:/", "path", "C:\"],
		["C:\a b\c", "path", "C:\a b\c"],
		["\\server\a:b", "path", "\\server\a:b"], ["\\s", "path", "\\s"]
	])
	for _, Forbidden in ["<", ">", '"', "|", "?", "*", ":"]
		_OTRL_Searched(["C:\a" . Forbidden . "b"])
	for _, Forbidden in ["<", ">", '"', "|", "?", "*"]
		_OTRL_Searched(["\\server\a" . Forbidden . "b"])
	_OTRL_Searched(["C:x", "1:\a", "CD:\a", "xC:\a", "\\\x", "\\/x", "\x"])
	for _, Text in ["C:x", "C:\a|b", "\\s\a|b", "plain"]
		AssertEqual("", _OpenTarget_DrivePath(Text, _OTRL_Env), Text)
}
Test("copy_selected_path: a drive or network path is taken only when it can exist", _OTRL_Drives)

_OTRL_Home() {
	_OTRL_Check([
		["~", "path", "C:\Users\ada"],
		["~/a/b", "path", "C:\Users\ada\a\b"],
		["~\a", "path", "C:\Users\ada\a"]
	])
	_OTRL_Searched(["~a", "a~/b"])
	for _, Lookup in [(Name) => "", (Name) => 0] {
		Got := _OpenTarget_HomePath("~/a", Lookup)
		AssertEqual("path", Got["kind"])
		AssertEqual("~/a", Got["target"], "without a profile folder the text stays as written")
	}
	AssertEqual("", _OpenTarget_HomePath("~a", _OTRL_Env))
}
Test("copy_selected_path: a tilde names the user's profile folder", _OTRL_Home)

_OTRL_FileUris() {
	_OTRL_Check([
		["file:///C:/a%20b", "path", "C:\a b"],
		["FILE:///C:/x", "path", "C:\x"],
		["file:/C:/x", "path", "C:\x"],
		["file:///C:", "path", "C:\"],
		["file:///C:/", "path", "C:\"],
		["file://localhost/C:/x", "path", "C:\x"],
		["file://LOCALHOST/C:/x", "path", "C:\x"],
		["file://server", "path", "\\server"],
		["file://server/", "path", "\\server\"],
		["file://server/a/b%20c", "path", "\\server\a\b c"]
	])
	for _, Text in ["file:C:/x", "file:///C:x", "file:///x", "file://localhost", "file://",
			"file:////x", "file:///C:/a b", "file:///C:/a%09b", "file://server/a%09b",
			"file://ser" . Chr(1) . "ver/x", "xile:/C:/x", "filx:///C:/x", "https:///C:/x"]
		AssertEqual("", _OpenTarget_FileUri(Text, _OTRL_Env), "<" . Text . ">")
}
Test("copy_selected_path: a file: address of a drive or a share is opened as that path", _OTRL_FileUris)





; ================================
; ================================
; ======= 5/ Registry keys =======
; ================================
; ================================

_OTRL_Registry() {
	Roots := Map(
		"HKCR", "HKEY_CLASSES_ROOT", "HKCU", "HKEY_CURRENT_USER", "HKLM", "HKEY_LOCAL_MACHINE",
		"HKU", "HKEY_USERS", "HKCC", "HKEY_CURRENT_CONFIG")
	for Short, Long in Roots {
		_OTRL_Check([[Short . "\a", "registry", Long . "\a"],
			[Long . "\a", "registry", Long . "\a"],
			[StrLower(Short), "registry", Long]])
	}
	for _, Prefix in ["Microsoft.PowerShell.Core\Registry::", "Registry::", "Computer\", "Ordinateur\"]
		_OTRL_Check([[Prefix . "HKCU\a b", "registry", "HKEY_CURRENT_USER\a b"]])
	_OTRL_Check([["HKCU:", "registry", "HKEY_CURRENT_USER"],
		["HKCU:\a", "registry", "HKEY_CURRENT_USER\a"],
		["HKCU\a\\\", "registry", "HKEY_CURRENT_USER\a"]])
	for _, Text in ["HKXX\a", "HKCU:a", "HKCU:/a", "Computer\", "Registry::", "\HKCU", ":HKCU", "Other\HKCU"]
		AssertEqual("", _OpenTarget_Registry(Text), "<" . Text . ">")
}
Test("copy_selected_path: a registry key is recognized by each spelling of its root", _OTRL_Registry)





; ==========================
; ==========================
; ======= 6/ Schemes =======
; ==========================
; ==========================

_OTRL_Schemes() {
	for _, Text in ["mailto:a", "tel:1", "sms:1", "callto:1", "sip:a", "xmpp:a", "magnet:?a", "news:a",
			"TEL:1", "ab://x", "a+.-1://x", "ms-settings:", "ms-settings:display", "MS-Settings:x",
			"shell:startup", "shell:Common Startup", "SHELL:x", "shell:9"]
		_OTRL_Check([[Text, "url", Text]])
	for _, Text in ["javascript://x", "vbscript://x", "data://x", "JavaScript://x", "c://x", "ab://",
			"ab:/x", "http:x", "http://a b", "tel:", "tel:1 2", "foo:bar",
			"ms-settings:a b", "ms-settings:-x", "shell:", "shell: x", "shell:-x",
			'shell:a"b', "shell:a<b", "shell:a>b", "shell:a|b", "ms-settings:a|b",
			"http://a" . Chr(1) . "b", "http://a" . Chr(0x7F), "1ab://x", " a://"]
		AssertEqual("", _OpenTarget_SchemeUrl(Text), "<" . Text . ">")
}
Test("copy_selected_path: an address naming its scheme opens, a script or half address does not", _OTRL_Schemes)

_OTRL_ControlCharacters() {
	AssertFalse(_OpenTarget_HasControl("plain text"))
	AssertFalse(_OpenTarget_HasControl(""))
	for _, Code in [1, 9, 31, 127] {
		AssertTrue(_OpenTarget_HasControl(Chr(Code) . "a"), Code . " first")
		AssertTrue(_OpenTarget_HasControl("a" . Chr(Code)), Code . " last")
	}
	AssertEqual(1, _OpenTarget_Count("aAb", "a"), "the count is case-sensitive")
	AssertEqual(3, _OpenTarget_Count("a.a.a", "a"))
	AssertFalse(_OpenTarget_ListHas(["abc"], "ABC"), "a list is searched case-sensitively")
	AssertTrue(_OpenTarget_ListHas(["x", "abc"], "abc"))
}
Test("copy_selected_path: a control character is recognized wherever it sits", _OTRL_ControlCharacters)
