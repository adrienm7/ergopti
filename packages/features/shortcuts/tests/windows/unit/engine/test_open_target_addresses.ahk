; tests/unit/shortcuts/engine/test_open_target_addresses.ahk

; ==============================================================================
; MODULE: Open Target Addresses (Windows)
; DESCRIPTION:
; Addresses written without a scheme: mail, IPv4, IPv6, localhost, a host name,
; and the file names that only look like one. Each limit is checked on both
; sides, so a malformed address is searched and never handed to the browser.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; @param Cases {Array} [text, kind, target] triples.
_OTRA_Check(Cases) {
	for _, Row in Cases {
		Got := OpenTarget_Classify(Row[1], (Name) => "")
		AssertEqual(Row[2], Got["kind"], "<" . Row[1] . "> kind")
		AssertEqual(Row[3], Got["target"], "<" . Row[1] . "> target")
	}
}

; @param Texts {Array} Selections that are no address at all.
_OTRA_NoAddress(Texts) {
	for _, Text in Texts
		AssertEqual("", _OpenTarget_Address(Text), "<" . Text . ">")
}





; ==================================
; ==================================
; ======= 2/ Ports and tails =======
; ==================================
; ==================================

_OTRA_Tails() {
	for _, Tail in ["", "/", "/a?b#c", "?q", "#f", ":1", ":80", ":00080", ":65535", ":80/x", ":80?q", ":80#f"]
		AssertTrue(_OpenTarget_ValidTail(Tail), "<" . Tail . ">")
	for _, Tail in ["x", ":", ":x", ":0", ":65536", ":000080", ":80x", ".x", "/a b", ":80 "]
		AssertFalse(_OpenTarget_ValidTail(Tail), "<" . Tail . ">")
}
Test("copy_selected_path: what follows a host must be a real port, path or query", _OTRA_Tails)





; =====================================
; =====================================
; ======= 3/ IPv4 and localhost =======
; =====================================
; =====================================

_OTRA_Ipv4() {
	_OTRA_Check([
		["0.0.0.0", "url", "http://0.0.0.0"],
		["255.255.255.255", "url", "http://255.255.255.255"],
		["001.002.003.004", "url", "http://001.002.003.004"],
		["1.2.3.4/a", "url", "http://1.2.3.4/a"]
	])
	_OTRA_NoAddress(["256.1.1.1", "1.256.1.1", "1.1.256.1", "1.1.1.256", "0001.1.1.1", "1.1.1.0001",
		"1.2.3.4x", "1.2.3.4:0", "1.2.3", "x1.2.3.4"])
}
Test("copy_selected_path: an IPv4 address opens only when its four numbers fit", _OTRA_Ipv4)

_OTRA_Localhost() {
	_OTRA_Check([["localhost", "url", "http://localhost"], ["LocalHost/x", "url", "http://LocalHost/x"],
		["localhost:8080", "url", "http://localhost:8080"]])
	_OTRA_NoAddress(["localhostx", "localhos", "xlocalhost", "localhost:0"])
}
Test("copy_selected_path: localhost opens in the browser", _OTRA_Localhost)





; =======================
; =======================
; ======= 4/ IPv6 =======
; =======================
; =======================

_OTRA_Ipv6() {
	for _, Text in ["::", "::1", "1::", "fe80::1", "FE80::A", "1:2:3:4:5:6:7:8", "1234::",
			"1:2:3:4:5:6::7", "1:2:3:4:5:6:7::", "::1:2:3:4:5:6:7", "::1.2.3.4", "::0.0.0.0",
			"::10.1.1.1", "::255.255.255.255", "1:2:3:4:5:6:1.2.3.4", "::ffff:192.0.2.1"]
		AssertTrue(_OpenTarget_ValidIPv6(Text), Text)
	for _, Text in ["", ":", "1", "a:b", ":::", "1:::2", "1::2::3", "1:2:3:4:5:6:7",
			"1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7::8", "12345::", "g::1", "::1%eth0",
			":1:2:3:4:5:6:7", "1:2:3:4:5:6:7:", ":1::2", "1::2:",
			"1.2.3.4", "::1.2.3", "::1.2.3.4.5", "::a.1.2.3", "::256.1.1.1", "::1.256.1.1",
			"::1.1.256.1", "::1.1.1.256", "::01.1.1.1", "::1.01.1.1", "::1.1.01.1", "::1.1.1.01",
			"1:2:3:4:5:6:7:1.2.3.4"]
		AssertFalse(_OpenTarget_ValidIPv6(Text), "<" . Text . ">")
}
Test("copy_selected_path: an IPv6 address is accepted only in its valid spellings", _OTRA_Ipv6)

_OTRA_Ipv6Opens() {
	_OTRA_Check([["::1", "url", "http://[::1]"], ["[::1]", "url", "http://[::1]"],
		["[::1]/a", "url", "http://[::1]/a"], ["[fe80::1]:443", "url", "http://[fe80::1]:443"]])
	_OTRA_NoAddress(["[::1]x", "[1]", "[::1]:0", "x[::1]"])
}
Test("copy_selected_path: an IPv6 address is bracketed for the browser", _OTRA_Ipv6Opens)





; ========================================
; ========================================
; ======= 5/ Mail and domain names =======
; ========================================
; ========================================

_OTRA_Domains() {
	Label63 := ""
	Loop 63
		Label63 .= "a"
	for _, Row in [["a.bc", "bc"], ["x.y.example.ORG", "ORG"], ["a-b.co", "co"], [Label63 . ".com", "com"],
			["a.xn--p1ai", "xn--p1ai"], ["a.XN--P1AI", "XN--P1AI"]]
		AssertEqual(Row[2], _OpenTarget_DomainTld(Row[1]), Row[1])
	for _, Host in ["com", "a.c", "a.c1", "1.23", "a..com", ".com", "a.", "-a.com", "a-.com", "a_b.com",
			Label63 . "a.com", "a.xn--", "a.xxn--p1"]
		AssertEqual("", _OpenTarget_DomainTld(Host), "<" . Host . ">")
}
Test("copy_selected_path: a domain name needs dotted labels and a top-level domain", _OTRA_Domains)

_OTRA_Mail() {
	_OTRA_Check([["a.b+c%-_9@ex.org", "url", "mailto:a.b+c%-_9@ex.org"],
		["ada@sub-1.example.com", "url", "mailto:ada@sub-1.example.com"]])
	_OTRA_NoAddress(["a@localhost", "a@b", "@ex.org", "a@", "a@b@ex.org", "a@ex_1.org", "a b@ex.org"])
}
Test("copy_selected_path: a mail address opens the mail client", _OTRA_Mail)

_OTRA_Hosts() {
	_OTRA_Check([["example.com", "url", "https://example.com"],
		["example.com?q", "url", "https://example.com?q"],
		["example.com#f", "url", "https://example.com#f"],
		["report.zip", "file_name", "report.zip"],
		["report.ZIP", "file_name", "report.ZIP"],
		["report.zip/x", "url", "https://report.zip/x"],
		["www.report.zip", "url", "https://www.report.zip"],
		["WWW.report.zip", "url", "https://WWW.report.zip"],
		["wwwx.zip", "file_name", "wwwx.zip"]])
	_OTRA_NoAddress(["example", ":x", "/x", "example.com:0", "example.com:x", "a b.com"])
}
Test("copy_selected_path: a host name opens as https unless it reads as a file", _OTRA_Hosts)

_OTRA_OwnAnswers() {
	AssertEqual("file_name", _OpenTarget_Address("report.zip")["kind"], "a host that reads as a file")
	AssertEqual("", _OpenTarget_Token("hello", (Name) => ""), "plain text is no target")
}
Test("copy_selected_path: each reading answers for itself", _OTRA_OwnAnswers)

; A pattern's end also matches before a last line break: the address must not.
_OTRA_LineBreak() {
	_OTRA_NoAddress(["a@ex.org`r`n", "a@ex.org`n", "example.com`r`n", "a@ex.org "])
}
Test("copy_selected_path: a text holding a space or a line break is no address", _OTRA_LineBreak)

; The extensions a user's selection may end with: each names a file, never a site.
_OTRA_Extensions() {
	Extensions := "txt pdf doc docx xls xlsx ppt pptx odt ods odp rtf csv tsv md json toml yaml yml xml "
		. "ini cfg conf log bak tmp html htm php js ts py lua ahk sh bat cmd ps1 c h cpp hpp cs java go "
		. "rb swift kt sql db sqlite ipynb epub png jpg jpeg gif bmp svg webp heic tif tiff ico mp3 wav "
		. "flac ogg m4a mp4 mkv avi mov wmv webm zip 7z rar tar gz tgz bz2 xz iso dmg pkg deb rpm msi "
		. "exe dll lnk keylayout"
	for _, Extension in StrSplit(Extensions, " ") {
		_OTRA_Check([["report." . Extension, "file_name", "report." . Extension],
			["a_b." . StrUpper(Extension), "file_name", "a_b." . StrUpper(Extension)]])
	}
}
Test("copy_selected_path: a name with a known extension is a file name", _OTRA_Extensions)

_OTRA_BareNames() {
	for _, Name in ["a_b.txt", "a.b.txt", "x.TXT", "été.pdf"]
		AssertEqual("file_name", _OpenTarget_BareFileName(Name)["kind"], Name)
	for _, Name in [".txt", "a_b.unknown", "a_b", "a_b.", "a b.txt", "a\b.txt", "a/b.txt", "a:b.txt",
			"a*b.txt", "a?b.txt", 'a"b.txt', "a<b.txt", "a>b.txt", "a|b.txt", "a" . Chr(1) . ".txt"]
		AssertEqual("", _OpenTarget_BareFileName(Name), "<" . Name . ">")
}
Test("copy_selected_path: only a name a file can carry is taken for a file name", _OTRA_BareNames)
