; tests/unit/hotstrings/engine/template/functions/test_encodings.ahk

; ==============================================================================
; MODULE: Template Encodings
; DESCRIPTION:
; Base64 both ways and the escapes of a JSON string, then random texts, HTML
; included, with the answers of the shared Lua engine.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Base64 =======
; =========================
; =========================

_TFD_Base64() {
	_TFS_All("base64", 0, [["", ""], ["a", "YQ=="], ["ab", "YWI="], ["abc", "YWJj"], ["é", "w6k="], ["😀", "8J+YgA=="], ["a`nb", "YQpi"], [">>>???", "Pj4+Pz8/"]])
	_TFS_All("base64_decode", 0, [["", ""], ["YQ==", "a"], ["YQ", "a"], ["YWI=", "ab"], ["YWI", "ab"], ["YWJj", "abc"], ["YWJjZA==", "abcd"], ["YWJjZA", "abcd"],
		["w6k=", "é"], ["w6k", "é"], ["8J+YgA==", "😀"], ["8J-YgA", "😀"], ["Pz8_", "???"], ["Pz8/", "???"], ["Pj4+", ">>>"], ["Pj4-", ">>>"], [" Y W`tI`n=`r`f`v", "ab"],
		["   ", ""], ["=", " !bad_base64"], ["==", " !bad_base64"], ["===", " !bad_base64"], ["Y", " !bad_base64"], ["YQ=", " !bad_base64"], ["YQ===", " !bad_base64"],
		["YWJj=", " !bad_base64"], ["YWJj====", " !bad_base64"], ["YWJjZ", " !bad_base64"], ["YWJjZ===", " !bad_base64"], ["YWJjZGVmZ", " !bad_base64"],
		["Y=Q=", " !bad_base64"], ["YR==", " !bad_base64"], ["YWK=", " !bad_base64"], ["YWK", " !bad_base64"], ["YR", " !bad_base64"], ["/w==", " !bad_base64"],
		["w6", " !bad_base64"], ["w6lh", "éa"], ["AA==", " !bad_base64"], ["YQBi", " !bad_base64"], ["7aCA", " !bad_base64"], ["*", " !bad_base64"],
		["YWJj*", " !bad_base64"], ["YWJjé", " !bad_base64"], ["YQ" . Chr(0xA0) . "==", " !bad_base64"], ["Y-", " !bad_base64"], ["4oKs", "€"],
		["YWJjZGVmZ2hp", "abcdefghi"], ["YWJjZGVmZ2hpag==", "abcdefghij"]])
}
Test("template functions: Base64 both ways (template-encodings)", _TFD_Base64)





; ===============================
; ===============================
; ======= 2/ JSON escapes =======
; ===============================
; ===============================

_TFD_Json() {
	_TFS_All("json_escape", 0, [["", ""], ["a", "a"], ['"', '\"'], ["\", "\\"], ['a"b\c', 'a\"b\\c'], ["`b`f`n`r`t", "\b\f\n\r\t"], ["bfnrt", "bfnrt"], ["\n", "\\n"],
		[Chr(0x1) . Chr(0x7) . "`v" . Chr(0xE) . Chr(0x1F), "\u0001\u0007\u000b\u000e\u001f"], [" ", " "], ["a b", "a b"], [Chr(0x7F), Chr(0x7F)], ["é😀/", "é😀/"],
		["'", "'"], [Chr(0x10) . "A" . Chr(0x1A), "\u0010A\u001a"]])
}
Test("template functions: the escapes of a JSON string (template-encodings)", _TFD_Json)





; ===============================
; ===============================
; ======= 3/ Random texts =======
; ===============================
; ===============================

_TFD_Random() {
	_TFS_SameAsLua("encodings", 270)
}
Test("template functions: encodings of random texts, as on macOS and Linux (template-encodings)", _TFD_Random)
