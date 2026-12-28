; tests/unit/diagnostics/engine/reports/test_redact_value_bounds.ahk

; ==============================================================================
; MODULE: Redaction Value Bound Tests
; DESCRIPTION:
; Where each secret, address and configuration name starts and ends when more
; text follows it: the length a value needs is counted on the value alone, an
; escaped quote stays inside its value, an unclosed quote runs to the end of
; the text, and a name below the configuration directory is masked whole.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_TRVB_Redact(Text, Context := 0) {
	global _SharedDir
	Rules := JsonParse(FileRead(_SharedDir . "\diagnostics\data\redaction.json", "UTF-8"))
	return Redact_Apply(Text, Rules, (Context is Map) ? Context : Map())
}

_TRVB_Config(Text) {
	return _TRVB_Redact(Text, Map("config_dir", "D:\cfg"))
}





; ==========================
; ==========================
; ======= 2/ Secrets =======
; ==========================
; ==========================

_TRVB_KeyValueLength() {
	AssertEqual("secret=abcde rest", _TRVB_Redact("secret=abcde rest"),
		"five characters followed by more text are still too short")
	AssertEqual("secret=<secret> rest", _TRVB_Redact("secret=abcdef rest"), "six characters are a secret")
	AssertEqual("secret=<secret> rest", _TRVB_Redact("secret=abcdefg rest"),
		"an unquoted value of odd length ends at the space")
	AssertEqual("secret=<secret> rest", _TRVB_Redact("secret=abcdefgh rest"),
		"an unquoted value of even length ends at the space")
}
Test("redact: a key's value is measured on itself, then ends at its stop", _TRVB_KeyValueLength)

_TRVB_QuotedValues() {
	AssertEqual('password="<secret>" rest', _TRVB_Redact('password="abc\"defghij" rest'),
		"an escaped quote stays inside the value")
	AssertEqual('password="<secret>" next="visible"', _TRVB_Redact('password="abcdefgh\"" next="visible"'),
		"the quote right after an escaped one closes the value")
	AssertEqual('password="<secret>', _TRVB_Redact('password="abcdefgh'),
		"an unclosed value runs to the last character of the text")
	AssertEqual('password="<secret>', _TRVB_Redact('password="abcdefgh\'),
		"a backslash ending the text belongs to the value")
}
Test("redact: a quoted value keeps its escapes and an unclosed one reaches the end", _TRVB_QuotedValues)

_TRVB_BearerBounds() {
	AssertEqual("auth Bearerabcdefghijkl", _TRVB_Redact("auth Bearerabcdefghijkl"),
		"a long word glued to Bearer is no bearer token")
	AssertEqual("auth Bearer !abcdefghijkl", _TRVB_Redact("auth Bearer !abcdefghijkl"),
		"a token that starts with a character it cannot hold is none")
}
Test("redact: a bearer token follows its spaces at once", _TRVB_BearerBounds)

_TRVB_EmailDomain() {
	AssertEqual("mail a@!x.com end", _TRVB_Redact("mail a@!x.com end"),
		"a domain starts right after the at sign")
}
Test("redact: an address's domain starts at its at sign", _TRVB_EmailDomain)





; ================================
; ================================
; ======= 3/ Configuration =======
; ================================
; ================================

_TRVB_ConfigQuotes() {
	AssertEqual('"<config>\<name>\<name>"', _TRVB_Config('"D:\cfg\Notes (old)\x.txt"'),
		"a double-quoted name ends at its quote, parentheses included")
	AssertEqual("'<config>\<name>'", _TRVB_Config("'D:\cfg\a'"), "a one-letter quoted name keeps the closing quote")
	AssertEqual("'<config>\<name>", _TRVB_Config("'D:\cfg\secretname"),
		"a quoted name the text ends before its quote is masked to its last character")
	AssertEqual("in <config>\<name>\<name>", _TRVB_Config("in D:\cfg\My Folder\notes.txt"),
		"after a space, a name of two words ending at a separator is one name")
	AssertEqual("<config>\<name> two three four'", _TRVB_Config("D:\cfg\one two three four'"),
		"a directory starting the text has no opening quote, whatever ends the text")
}
Test("redact: a configuration name follows the quote before its directory", _TRVB_ConfigQuotes)
