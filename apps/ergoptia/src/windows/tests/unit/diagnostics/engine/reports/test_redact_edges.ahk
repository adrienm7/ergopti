; tests/unit/diagnostics/engine/reports/test_redact_edges.ahk

; ==============================================================================
; MODULE: Redaction Edge Tests
; DESCRIPTION:
; What the redaction rules decide at their boundaries, beyond the shared
; vectors: which characters each class holds, the length a secret or an account
; name needs, the folders that are searched, and what a broken rules file or a
; broken call raises instead of letting private text through.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================
; ===============================
; ======= 1/ Helpers ============
; ===============================
; ===============================

_TRE_Rules() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\diagnostics\data\redaction.json", "UTF-8"))
}

; The characters of 0..127 a class holds, in code order.
_TRE_AsciiMembers(Class) {
	Held := ""
	Loop 127 {
		if _Redact_CharIs(Chr(A_Index), 1, Class)
			Held .= Chr(A_Index)
	}
	return Held
}

_TRE_Redact(Text, Context) {
	return Redact_Apply(Text, _TRE_Rules(), Context)
}




; ===============================
; ===============================
; ======= 2/ Classes ============
; ===============================
; ===============================

_TRE_CharClasses() {
	Digits := "0123456789"
	Upper := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	Lower := "abcdefghijklmnopqrstuvwxyz"
	Alnum := Digits . Upper . Lower
	Spaces := Chr(9) . Chr(10) . Chr(11) . Chr(12) . Chr(13) . " "
	Expected := Map(
		"alnum", Alnum,
		"word", Digits . Upper . "_" . Lower,
		"word_dash", "-" . Digits . Upper . "_" . Lower,
		"jwt", "-." . Digits . Upper . "_" . Lower,
		"path", "-." . Digits . Upper . "_" . Lower,
		"bearer", "+-./" . Digits . "=" . Upper . "_" . Lower . "~",
		"email_local", "%+-." . Digits . Upper . "_" . Lower,
		"email_domain", "-." . Digits . Upper . Lower,
		"url_authority_stop", Spaces . Chr(34) . "#/?\",
		"name", "-." . Digits . Upper . "_" . Lower,
		"name_end", Chr(10) . Chr(13) . Chr(34) . "'/\",
		"name_end_line", Chr(10) . Chr(13) . "/\",
		"line_break", Chr(10) . Chr(13),
		"path_separator", "/\",
		"at", "@",
		"letter", Upper . Lower,
		"space", Chr(9) . " ",
		"quote", Chr(34) . "'",
		"separator", ":=",
		"value_stop", Spaces . Chr(34) . "&'),;}")
	for Class, Members in Expected
		AssertEqual(Members, _TRE_AsciiMembers(Class), "members of the class " . Class)
}
Test("redact: each class holds exactly its ASCII characters", _TRE_CharClasses)

_TRE_NonAscii() {
	for Class in ["name", "email_local"]
		AssertTrue(_Redact_CharIs(Chr(0x80), 1, Class), "the first non-ASCII character is in " . Class)
	AssertFalse(_Redact_CharIs(Chr(0x7F), 1, "name"), "DEL is not a name character")
	AssertFalse(_Redact_CharIs(Chr(0x2026), 1, "name"), "the ellipsis of a shortened path ends a name")
	AssertTrue(_Redact_CharIs(Chr(0x2025), 1, "name"), "the character before the ellipsis is a name character")
	AssertTrue(_Redact_CharIs(Chr(0x2027), 1, "name"), "the character after the ellipsis is a name character")
	AssertFalse(_Redact_CharIs("é", 1, "alnum"), "an accented letter is not alnum")
	AssertFalse(_Redact_CharIs("ab", 0, "letter"), "nothing stands before the first character")
	AssertFalse(_Redact_CharIs("ab", 3, "letter"), "nothing stands after the last character")
	AssertTrue(_Redact_CharIs("ab", 1, "letter"))
	AssertTrue(_Redact_CharIs("ab", 2, "letter"))
	AssertThrows(() => _Redact_CharIs("a", 1, "Alnum"), "a class name is matched exactly")
}
Test("redact: non-ASCII characters and positions outside the text", _TRE_NonAscii)

_TRE_Helpers() {
	AssertEqual("abcxyz@[`{|}é", _Redact_AsciiLower("ABCXYZ@[`{|}é"))
	AssertEqual(0, _Redact_CodePointCount(""))
	AssertEqual(3, _Redact_CodePointCount("a" . Chr(0x1F600) . "b"), "a surrogate pair counts once")
	AssertEqual(1, _Redact_CodePointCount(Chr(0xDBFF)), "a high surrogate counts")
	AssertEqual(1, _Redact_CodePointCount(Chr(0xE000)), "the code after the low surrogates counts")
	AssertEqual(0, _Redact_CodePointCount(Chr(0xDFFF)), "the last low surrogate only completes a pair")
	AssertEqual(3, _Redact_RunStart("..ab", 4, "letter"))
	AssertEqual(5, _Redact_RunStart("ab..", 4, "letter"), "an empty run starts after its end")
	AssertEqual(2, _Redact_RunEnd("ab..", 1, "letter"))
	AssertEqual(2, _Redact_RunEnd("ab..", 3, "letter"), "an empty run ends before its start")
}
Test("redact: folding, code point counts and character runs", _TRE_Helpers)




; ===============================
; ===============================
; ======= 3/ Lengths ============
; ===============================
; ===============================

_TRE_AccountName() {
	AssertEqual("by <user>.", _TRE_Redact("by abc.", Map("user", "abc")), "three characters are enough")
	AssertEqual("by ab.", _TRE_Redact("by ab.", Map("user", "ab")), "two characters are too short")
	Short := "a" . Chr(0x1F600)
	AssertEqual("by " . Short . ".", _TRE_Redact("by " . Short . ".", Map("user", Short)),
		"two code points are too short, however many code units")
	AssertEqual("by abc.", _TRE_Redact("by abc.", Map("user", "")), "no account name, nothing replaced")
	AssertEqual("by abc.", _TRE_Redact("by abc.", Map()), "a context without an account name")
	AssertEqual("ABC", _TRE_Redact("ABC", Map("user", "abc")), "the account is matched by case unless paths are not")
	AssertEqual("<user>", _TRE_Redact("ABC", Map("user", "abc", "case_insensitive", true)))
}
Test("redact: the account name needs three code points and a whole word", _TRE_AccountName)

_TRE_Lengths() {
	AssertEqual("sk-abcdefghijklmno", _TRE_Redact("sk-abcdefghijklmno", Map()), "fifteen characters after the prefix")
	AssertEqual("<secret>", _TRE_Redact("sk-abcdefghijklmnop", Map()), "sixteen characters after the prefix")
	AssertEqual("Bearer abcdefg", _TRE_Redact("Bearer abcdefg", Map()), "seven characters of a bearer value")
	AssertEqual("Bearer <secret>", _TRE_Redact("Bearer abcdefgh", Map()))
	AssertEqual("Bearerabcdefgh", _TRE_Redact("Bearerabcdefgh", Map()), "no space, no bearer token")
	AssertEqual("secret=abcde", _TRE_Redact("secret=abcde", Map()), "five characters of a value")
	AssertEqual("secret=<secret>", _TRE_Redact("secret=abcdef", Map()))
	Emoji := Chr(0x1F600) . "abcd"
	AssertEqual("secret=" . Emoji, _TRE_Redact("secret=" . Emoji, Map()), "five code points, six code units")
	AssertEqual("secret", _TRE_Redact("secret", Map()), "a bare key at the end of the text")
	AssertEqual("secret=", _TRE_Redact("secret=", Map()))
	AssertEqual('secret="', _TRE_Redact('secret="', Map()), "an opening quote at the end of the text")
}
Test("redact: each secret needs its length", _TRE_Lengths)

_TRE_Emails() {
	for Kept in ["@b.io", "a@b.i1", "a@b.c", "a@.io", "a@bio", "a@b.io:1", "a@b..."]
		AssertEqual(Kept, _TRE_Redact(Kept, Map()), "not an address: " . Kept)
	AssertEqual("<email>:x", _TRE_Redact("a@b.io:x", Map()), "a colon and a letter is no source line")
	AssertEqual("<email>.", _TRE_Redact("a@b.io.", Map()), "the sentence's dot stays")
	AssertEqual("<email>-", _TRE_Redact("a@b.io-", Map()))
	AssertEqual("<email> <email>", _TRE_Redact("a@b.io c@d.fr", Map()))
}
Test("redact: what is read as an e-mail address", _TRE_Emails)

_TRE_AfterwardsText() {
	AssertEqual("sk- abcdefghijklmnop", _TRE_Redact("sk- abcdefghijklmnop", Map()),
		"a token starts right after its prefix")
	AssertEqual("<email>. next", _TRE_Redact("a@b.io. next", Map()), "the sentence's dot before more text")
	AssertEqual("<email>- next", _TRE_Redact("a@b.io- next", Map()))
	for Value in ["abcdefg", "abcdefgh"]
		AssertEqual('password="<secret>" tail', _TRE_Redact('password="' . Value . '" tail', Map()),
			"a quoted value ends at its quote, whatever its length")
}
Test("redact: a match ends where its own text ends", _TRE_AfterwardsText)




; ===============================
; ===============================
; ======= 4/ Folders ============
; ===============================
; ===============================

_TRE_Folders() {
	AssertEqual("~\x ~/x", _TRE_Redact("C:\h\me\x C:/h/me/x", Map("home", "C:\h\me\\")),
		"trailing separators do not count and both slash styles are searched")
	AssertEqual("~/x ~\x", _TRE_Redact("/h/me/x \h\me\x", Map("home", "/h/me/")))
	AssertEqual("\ /", _TRE_Redact("\ /", Map("home", "\/")), "a folder of separators alone replaces nothing")
	AssertEqual("/h/me", _TRE_Redact("/h/me", Map()), "no home, nothing replaced")
	AssertEqual(0, _Redact_Spellings("").Length)
	AssertEqual(1, _Redact_Spellings("plain").Length, "one spelling is searched once")
	AssertEqual(2, _Redact_Spellings("a/b").Length)
	AssertEqual(3, _Redact_Spellings("a\b/c").Length)
	AssertEqual("<config>", _TRE_Redact("D:\cfg", Map("config_dir", "D:\cfg")))
	AssertEqual("<config>\hotstrings\<name>", _TRE_Redact("D:\cfg\hotstrings\Mine", Map("config_dir", "D:\cfg")))
	AssertEqual("<config>\\<name>", _TRE_Redact("D:\cfg\\x", Map("config_dir", "D:\cfg")),
		"an empty name keeps its separator and the next name is masked")
	AssertEqual("<config>\", _TRE_Redact("D:\cfg\", Map("config_dir", "D:\cfg")), "a trailing separator")
	AssertEqual("'<config>\<name>' rest", _TRE_Redact("'D:\cfg\a b c d e' rest", Map("config_dir", "D:\cfg")),
		"a quoted name ends at its quote, however many words")
}
Test("redact: the home and configuration folders in every spelling", _TRE_Folders)

_TRE_NameWords() {
	Three := "C:\Users\a b c\x"
	AssertEqual("C:\Users\<user>\x", _TRE_Redact(Three, Map()), "three words make one folder")
	AssertEqual("C:\Users\<user> b c d\x", _TRE_Redact("C:\Users\a b c d\x", Map()),
		"a fourth word is past the limit")
	AssertEqual("C:\Users\<user>  b\x", _TRE_Redact("C:\Users\a  b\x", Map()), "two spaces end the name")
	AssertEqual("C:\Users\<user> ", _TRE_Redact("C:\Users\a ", Map()), "a space at the end of the text")
}
Test("redact: how many words another account's folder may hold", _TRE_NameWords)




; ===============================
; ===============================
; ======= 5/ Refusals ===========
; ===============================
; ===============================

_TRE_Refusals() {
	AssertThrows(() => Redact_Prepare("", Map()), "rules that are no Map are refused")
	AssertThrows(() => Redact_ApplyPrepared("x", Map()), "passes that are no Array are refused")
	for Setting in ["path_name_max_words", "config_placeholder", "config_name_placeholder", "config_known_names"] {
		Rules := _TRE_Rules()
		Rules.Delete(Setting)
		AssertThrows(Redact_Prepare.Bind(Rules, Map()), "rules without " . Setting . " are refused")
	}
	for Charset in ["alnum", "word", "word_dash", "jwt"] {
		Rules := _TRE_Rules()
		Rules["token_prefixes"] := [Map("prefix", "zz-", "charset", Charset, "min_length", 1)]
		AssertEqual("<secret>", Redact_Apply("zz-a", Rules, Map()), "the charset " . Charset . " is known")
	}
	Rules := _TRE_Rules()
	Rules["token_prefixes"] := [Map("prefix", "zz-", "charset", "bearer", "min_length", 1)]
	AssertThrows(() => Redact_Prepare(Rules, Map()), "a token charset the rules do not offer is refused")
}
Test("redact: broken rules raise instead of leaving text unredacted", _TRE_Refusals)

_TRE_PreparedOnce() {
	Before := Redact_PrepareCount()
	Passes := Redact_Prepare(_TRE_Rules(), Map("user", "abc"))
	AssertEqual(Before + 1, Redact_PrepareCount(), "one preparation is counted once")
	AssertEqual("<user>", Redact_ApplyPrepared("abc", Passes))
	AssertEqual("<user> <user>", Redact_ApplyPrepared("abc abc", Passes))
	AssertEqual(Before + 1, Redact_PrepareCount(), "reusing the passes prepares nothing")
}
Test("redact: one preparation serves many texts", _TRE_PreparedOnce)

_TRE_MixedSlashes() {
	Rules := _TRE_Rules()
	; The home folder is written another way inside the configuration folder: only the
	; folder as it is spelled finds it, the home folder alone would leave its names
	Context := Map("home", "C:\Users\jdoe", "config_dir", "C:/Users\jdoe/cfg")
	AssertEqual("at " . Rules["config_placeholder"] . "\" . Rules["config_name_placeholder"],
		_TRE_Redact("at C:\Users\jdoe\cfg\private.txt", Context))
}
Test("redact: a configuration folder spelled with mixed slashes hides its names (redact-mixed-slashes)", _TRE_MixedSlashes)

_TRE_NeedleCase() {
	AssertEqual("Ab <x> AB", _Redact_Replace("Ab ab AB", "ab", false, (Text, First, Last) => Map("text", "<x>", "last", Last)))
	AssertEqual("<x> <x>", _Redact_Replace("Ab ab", "ab", true, (Text, First, Last) => Map("text", "<x>", "last", Last)))
}
Test("redact: a needle that keeps its case leaves the other spellings (redact-needle-case)", _TRE_NeedleCase)
