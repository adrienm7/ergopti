; tests/unit/diagnostics/engine/reports/test_redact_value_bounds.ahk

; ==============================================================================
; MODULE: Redaction Value Bound Tests
; DESCRIPTION:
; Where each secret, address and configuration name starts and ends when more
; text follows it: the length a value needs is counted on the value alone, an
; escaped quote stays inside its value, an unclosed quote runs to the end of
; the text, and a name below the configuration directory is masked whole.
; Then the message of each refusal and the folders and account a context names.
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





; =======================================
; =======================================
; ======= 4/ Refusals and Context =======
; =======================================
; =======================================

_TRVB_Message(Callback) {
	try Callback.Call()
	catch Error as Err
		return Err.Message
	return ""
}

_TRVB_RefusalMessages() {
	global _SharedDir
	AssertEqual("redact: unknown character class 'nope'.", _TRVB_Message(() => _Redact_CharIs("a", 1, "nope")))
	AssertEqual("redact: Rules must be the parsed redaction.json.", _TRVB_Message(() => Redact_Prepare("", Map())))
	AssertEqual("redact: the passes must come from Redact_Prepare.", _TRVB_Message(() => Redact_ApplyPrepared("x", Map())))
	Rules := JsonParse(FileRead(_SharedDir . "\diagnostics\data\redaction.json", "UTF-8"))
	Rules["token_prefixes"] := [Map("prefix", "zz-", "charset", "bearer", "min_length", 1)]
	AssertEqual("redact: unknown charset 'bearer'.", _TRVB_Message(() => Redact_Prepare(Rules, Map())))
	Rules := JsonParse(FileRead(_SharedDir . "\diagnostics\data\redaction.json", "UTF-8"))
	Rules.Delete("config_placeholder")
	AssertEqual("redact: the rules lack the path name and configuration directory settings.",
		_TRVB_Message(() => Redact_Prepare(Rules, Map())))
}
Test("redact: each refusal says what is wrong", _TRVB_RefusalMessages)

_TRVB_EmptyAndPairs() {
	AssertEqual("", _Redact_AsciiLower(""), "an empty text folds to an empty text")
	AssertEqual(1, _Redact_CodePointCount(Chr(0xD800) . Chr(0xDC00)), "the first low surrogate closes a pair")
	AssertEqual("abc", _Redact_Replace("abc", "z", false, (*) => 0), "a needle the text lacks leaves it whole")
}
Test("redact: empty texts, surrogate pairs and absent needles", _TRVB_EmptyAndPairs)

_TRVB_UrlCredentialBounds() {
	AssertEqual("x:///user@host", _TRVB_Redact("x:///user@host"), "a path right after the scheme holds no credential")
	AssertEqual("x://<secret>@", _TRVB_Redact("x://a@"), "an at sign ending the text still ends a credential")
}
Test("redact: a URL credential sits between the scheme and its last at sign", _TRVB_UrlCredentialBounds)

_TRVB_ContextNames() {
	AssertEqual("the layout mutated twice", _TRVB_Redact("the layout mutated twice"),
		"without a context no folder or account name is searched")
	AssertEqual("<config>\<name>", _TRVB_Redact("mutated\x", Map("config_dir", "mutated")),
		"a configuration directory is found whatever its name")
	AssertEqual("hi <user>", _TRVB_Redact("hi mutated", Map("user", "mutated")), "an account is found whatever its name")
	AssertEqual("<config>\<name>", _TRVB_Redact("~\cfg\mine", Map("home", "C:\h", "config_dir", "C:\h\cfg")),
		"a log that already holds ~ for the home folder still hides the configuration names")
	AssertEqual("<config>\<name>", _TRVB_Redact("~\x", Map("home", "mutated", "config_dir", "mutated")),
		"a configuration directory that is the home folder is found after the home pass")
}
Test("redact: the context names the folders and account searched", _TRVB_ContextNames)
