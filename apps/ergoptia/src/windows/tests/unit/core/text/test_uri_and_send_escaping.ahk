; tests/unit/core/text/test_uri_and_send_escaping.ahk

; ==============================================================================
; MODULE: URI And Send Escaping Tests
; DESCRIPTION:
; Exact results of the percent codec (UriEncode, UriDecode, FilePathToUrl) at
; both sides of every unreserved range, and of the Send metacharacter escape.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Percent encoding =======
; ===================================
; ===================================

_UrSe_EncodesOnlyReserved() {
	; RFC 3986 unreserved characters stay; each neighbour of a range is encoded.
	for Row in [["", ""], ["AZ", "AZ"], ["az", "az"], ["09", "09"], ["-._~", "-._~"],
		["@", "%40"], ["[", "%5B"], [Chr(0x60), "%60"], ["{", "%7B"], ["/", "%2F"], [":", "%3A"],
		[",", "%2C"], ["^", "%5E"], ["}", "%7D"], [Chr(0x7F), "%7F"], [" ", "%20"], ["%", "%25"],
		["é", "%C3%A9"], ["★", "%E2%98%85"], [Chr(0x1F600), "%F0%9F%98%80"],
		["M5n é", "M5n%20%C3%A9"], [Chr(1), "%01"]]
		AssertEqual(Row[2], UriEncode(Row[1]), "the encoding of <" . Row[1] . ">")
}
Test("uri escaping: UriEncode keeps the unreserved characters and encodes their neighbours",
	_UrSe_EncodesOnlyReserved)

_UrSe_FileUrls() {
	AssertEqual("file:///C:/a%20b/c%2520.txt", FilePathToUrl("C:\a b\c%20.txt"), "a drive path has an empty authority")
	AssertEqual("file://srv/share/x%23y%3Fz", FilePathToUrl("\\srv\share\x#y?z"), "a UNC path keeps its server as authority")
	AssertEqual("file:///D:/%C3%A9t%C3%A9", FilePathToUrl("D:/été"), "forward slashes are kept")
}
Test("uri escaping: FilePathToUrl keeps the drive or the UNC server", _UrSe_FileUrls)





; ===================================
; ===================================
; ======= 2/ Percent decoding =======
; ===================================
; ===================================

_UrSe_Decodes() {
	for Row in [["%41", "A"], ["x%41", "xA"], ["%41x", "Ax"], ["%4", "%4"], ["%", "%"], ["a%", "a%"],
		["%4g", "%4g"], ["%g4", "%g4"], ["%zz%41", "%zzA"], ["%%41", "%A"], ["%c3%A9", "é"], ["%C3%a9", "é"],
		["é%20è", "é è"], ["é%zzè", "é%zzè"], ["%F0%9F%98%80", Chr(0x1F600)],
		[Chr(0x1F600) . "%2F" . Chr(0x1F601), Chr(0x1F600) . "/" . Chr(0x1F601)],
		["%/0%:0%@0%G0%``0", "%/0%:0%@0%G0%``0"], ["a+b", "a+b"], ["T%C3%A9l%C3%A9", "Télé"]]
		AssertEqual(Row[2], UriDecode(Row[1]), "the decoding of <" . Row[1] . ">")
}
Test("uri escaping: UriDecode decodes complete escapes and keeps malformed ones", _UrSe_Decodes)





; ================================
; ================================
; ======= 3/ Send escaping =======
; ================================
; ================================

_UrSe_SendLiteral() {
	for Row in [["", ""], ["abc é", "abc é"], ["{", "{{}"], ["}", "{}}"], ["^", "{Asc 94}"], ["~", "{Asc 126}"],
		["+", "{+}"], ["!", "{!}"], ["#", "{#}"],
		["{Enter}^a+b!c#d~", "{{}Enter{}}{Asc 94}a{+}b{!}c{#}d{Asc 126}"]]
		AssertEqual(Row[2], SendEscapeLiteral(Row[1]), "the Send text of <" . Row[1] . ">")
}
Test("send escaping: every Send metacharacter is neutralised once", _UrSe_SendLiteral)
