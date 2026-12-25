; tests/unit/diagnostics/engine/test_redact_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Redaction Behaviour (Windows)
; DESCRIPTION:
; Boundaries of each redaction rule with a small rule set, so every minimum
; length, word edge and refusal is pinned apart from the shipped thresholds.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Rules small enough that each minimum is reached with four characters.
_RDB_Rules(Overrides := 0) {
	Rules := Map("home_placeholder", "~", "account_placeholder", "<U>", "secret_placeholder", "<S>",
		"email_placeholder", "<E>", "foreign_home_markers", ["/home/"], "shared_profile_names", ["Shared_is_lowercased", "shared"],
		"path_name_max_words", 3, "config_placeholder", "<C>", "config_name_placeholder", "<N>",
		"config_known_names", ["Logs"], "min_account_name_length", 3,
		"token_prefixes", [Map("prefix", "tk_", "charset", "alnum", "min_length", 4)],
		"bearer_min_length", 4, "secret_keys", ["token"], "secret_value_min_length", 4)
	if Overrides is Map {
		for Key, Value in Overrides
			Rules[Key] := Value
	}
	return Rules
}

_RDB_Run(Text, Context := 0, Rules := 0) {
	return Redact_Apply(Text, Rules is Map ? Rules : _RDB_Rules(), Context is Map ? Context : Map())
}

; Each case is [input, expected].
_RDB_Check(Cases, Context := 0, Rules := 0) {
	for Row in Cases
		AssertEqual(Row[2], _RDB_Run(Row[1], Context, Rules), "input: " . Row[1])
}





; ==========================
; ==========================
; ======= 2/ Secrets =======
; ==========================
; ==========================

_RDB_Tokens() {
	_RDB_Check([["tk_abcd.", "<S>."], ["tk_abc.", "tk_abc."], ["xtk_abcd", "xtk_abcd"], ["_tk_abcd", "_tk_abcd"],
		["1tk_abcd", "1tk_abcd"], ["-tk_abcd", "-<S>"], ["TK_abcd", "TK_abcd"], ["tk_abcd_ef", "<S>_ef"]])
}
Test("redact: a token needs its minimum length and a word start", _RDB_Tokens)

_RDB_Charsets() {
	for Row in [["alnum", "tk_ab1Z_-.", "<S>_-."], ["word", "tk_ab1Z_-.", "<S>-."],
			["word_dash", "tk_ab1Z_-.", "<S>."], ["jwt", "tk_ab1Z_-.", "<S>"]]
		AssertEqual(Row[3], _RDB_Run(Row[2], Map(),
			_RDB_Rules(Map("token_prefixes", [Map("prefix", "tk_", "charset", Row[1], "min_length", 4)]))), Row[1])
}
Test("redact: each token charset stops at its own characters", _RDB_Charsets)

_RDB_UrlCredential() {
	_RDB_Check([["http://bob:pw@host/x", "http://<S>@host/x"], ["http://host/x", "http://host/x"],
		["http://@host", "http://@host"], ["http://ab/c@d", "http://ab/c@d"]])
}
Test("redact: only a credential in front of the at sign is removed", _RDB_UrlCredential)

_RDB_Bearer() {
	_RDB_Check([["Bearer abcd", "Bearer <S>"], ["BEARER `t abcd", "BEARER `t <S>"], ["Bearerabcd", "Bearerabcd"],
		["Bearer abc", "Bearer abc"], ["xBearer abcd", "xBearer abcd"], ["Bearer a.b~c+d/e=f-g_h,", "Bearer <S>,"]])
}
Test("redact: bearer keeps the word and spacing", _RDB_Bearer)

_RDB_KeyValue() {
	_RDB_Check([["token=abcd", "token=<S>"], ["token=abc", "token=abc"], ["TOKEN : abcd,x", "TOKEN : <S>,x"],
		["token='abcd'", "token='<S>'"], ['"token": "abcd"}', '"token": "<S>"}'],
		["tokens=abcd", "tokens=abcd"], ["mytoken=abcd", "mytoken=abcd"], ["token abcd", "token abcd"],
		["token=abcd&x", "token=<S>&x"], ["token=abcd)x", "token=<S>)x"], ["token=abcd;x", "token=<S>;x"],
		["token=abcd}x", "token=<S>}x"], ["token=abcd`vx", "token=<S>`vx"], ["token=abcd x", "token=<S> x"],
		; Two surrogate pairs are two code points, below the minimum of four
		["token=" . Chr(0x1F600) . Chr(0x1F600), "token=" . Chr(0x1F600) . Chr(0x1F600)]])
}
Test("redact: a key value secret keeps its key and needs a long value", _RDB_KeyValue)





; ====================================
; ====================================
; ======= 3/ Folders and Names =======
; ====================================
; ====================================

_RDB_Home() {
	_RDB_Check([["at /srv/bob/x", "at ~/x"], ["\srv\bob\x", "~\x"], ["/srv/bob.bak", "/srv/bob.bak"],
		["/srv/bobby", "/srv/bobby"], ["/SRV/BOB", "/SRV/BOB"], ["/srv/bob", "~"]], Map("home", "/srv/bob//"))
	AssertEqual("~/x", _RDB_Run("/SRV/BOB/x", Map("home", "/srv/bob", "case_insensitive", true)))
	AssertEqual("/x", _RDB_Run("/x", Map("home", "/")), "a home of separators only matches nothing")
}
Test("redact: the home folder is replaced only as a whole path", _RDB_Home)

_RDB_Account() {
	_RDB_Check([["hi bob!", "hi <U>!"], ["bobby", "bobby"], ["xbob", "xbob"], ["_bob", "_bob"], ["bob_", "bob_"],
		["BOB", "BOB"]], Map("user", "bob"))
	AssertEqual("<U>", _RDB_Run("BOB", Map("user", "bob", "case_insensitive", true)))
	AssertEqual("bo", _RDB_Run("bo", Map("user", "bo")), "shorter than the minimum length")
	Short := Chr(0x1F600) . "a"
	AssertEqual(Short, _RDB_Run(Short, Map("user", Short)), "a surrogate pair counts as one character")
}
Test("redact: the account name is a whole word of a minimum length", _RDB_Account)

_RDB_ForeignHome() {
	_RDB_Check([["/home/ann/x", "/home/<U>/x"], ["/HOME/ann/x", "/HOME/<U>/x"], ["/home/SHARED/x", "/home/SHARED/x"],
		["/home//x", "/home//x"], ["/home/John A Smith/x", "/home/<U>/x"],
		["/home/A B C D/x", "/home/<U> B C D/x"], ["/home/ann and more stuff", "/home/<U> and more stuff"],
		["/home/Ann Lee", "/home/<U>"], ["/home/ann  lee/x", "/home/<U>  lee/x"]])
}
Test("redact: another account's folder is masked and shared ones stay", _RDB_ForeignHome)

_RDB_NameEnd() {
	AssertEqual(2, _Redact_NameEnd("ab cd", 1, 1), "one word only")
	AssertEqual(5, _Redact_NameEnd("ab cd", 1, 2), "a second word reaching the end")
	AssertEqual(2, _Redact_NameEnd("ab cd!", 1, 2), "an extension that ends mid sentence is refused")
	AssertEqual(2, _Redact_NameEnd("ab-cd", 4, 3) - 3, "a run starting inside the text")
	AssertEqual(0, _Redact_NameEnd(" x", 1, 3), "no name starts on a space")
}
Test("redact: a name extends over spaces only up to a real end", _RDB_NameEnd)

_RDB_ConfigDir() {
	Context := Map("config_dir", "/cfg")
	_RDB_Check([["/cfg/pack/a.toml:", "<C>/<N>/<N>:"], ["/cfg/logs/x", "<C>/logs/<N>"],
		["/cfg//x", "<C>//<N>"], ["/cfg/", "<C>/"], ["/cfgx/a", "/cfgx/a"], ["/cfg", "<C>"],
		["'/cfg/my pack' rest", "'<C>/<N>' rest"], ['"/cfg/a b." z', '"<C>/<N>" z'],
		["'/cfg/a b`nc", "'<C>/<N>`nc"]], Context)
}
Test("redact: names under the configuration directory are masked", _RDB_ConfigDir)

_RDB_Spellings() {
	Got := _Redact_Spellings("a/b\c\\")
	AssertEqual(3, Got.Length)
	AssertEqual("a/b\c", Got[1])
	AssertEqual("a/b/c", Got[2])
	AssertEqual("a\b\c", Got[3])
	AssertEqual(1, _Redact_Spellings("abc").Length, "identical spellings are searched once")
	AssertEqual(0, _Redact_Spellings("//\").Length)
}
Test("redact: a folder is searched in each distinct slash style", _RDB_Spellings)





; =========================
; =========================
; ======= 4/ E-mail =======
; =========================
; =========================

_RDB_Email() {
	_RDB_Check([["to a.b+c@ex.org.", "to <E>."], ["a@b.co-", "<E>-"], ["a@b.co", "<E>"], ["a@b.c", "a@b.c"],
		["@b.co", "@b.co"], ["a@.co", "a@.co"], ["a@bco", "a@bco"], ["a@b.c0m", "a@b.c0m"],
		["a@File.swift:62", "a@File.swift:62"], ["a@b.co: 6", "<E>: 6"], ["a@b.co:x", "<E>:x"], ["a@b.co:", "<E>:"]])
}
Test("redact: an address needs a local part and a lettered top-level domain", _RDB_Email)





; ======================================
; ======================================
; ======= 5/ Engine and Refusals =======
; ======================================
; ======================================

_RDB_ReplaceRetriesAfterRefusal() {
	Seen := []
	Accept := (Text, First, Last) => (Seen.Push(First), First == 2 ? Map("text", "X", "last", Last) : 0)
	AssertEqual("aXa", _Redact_Replace("aaaa", "aa", false, Accept),
		"a refused match resumes at the next character, an accepted one after its end")
	AssertEqual(2, Seen.Length)
	Back := (Text, First, Last) => Map("text", "X", "last", Last, "first", 1)
	AssertEqual("XXz", _Redact_Replace("ab-abz", "b", false, Back), "an earlier start never reaches behind the last match")
}
Test("redact: the replacement engine resumes correctly", _RDB_ReplaceRetriesAfterRefusal)

_RDB_Primitives() {
	AssertFalse(_Redact_CharIs("a", 0, "alnum"))
	AssertFalse(_Redact_CharIs("a", 2, "alnum"))
	AssertTrue(_Redact_CharIs("a", 1, "alnum"))
	AssertThrows(_Redact_CharIs.Bind("a", 1, "Alnum"), "class names are case-sensitive")
	AssertEqual("abz É@[", _Redact_AsciiLower("ABZ É@["), "only A to Z are folded")
	AssertEqual(2, _Redact_CodePointCount("a" . Chr(0x1F600)))
}
Test("redact: character helpers respect their bounds", _RDB_Primitives)

_RDB_Refusal(Rules) {
	try Redact_Prepare(Rules, Map())
	catch as Err
		return Type(Err)
	return ""
}

_RDB_Refusals() {
	AssertEqual("TypeError", _RDB_Refusal("x"))
	AssertEqual("ValueError", _RDB_Refusal(_RDB_Rules(Map("token_prefixes",
		[Map("prefix", "zz", "charset", "hex", "min_length", 4)]))))
	for Setting in ["path_name_max_words", "config_placeholder", "config_name_placeholder", "config_known_names"] {
		Rules := _RDB_Rules()
		Rules.Delete(Setting)
		AssertEqual("ValueError", _RDB_Refusal(Rules), Setting)
	}
	AssertThrows(Redact_ApplyPrepared.Bind("text", "not passes"))
}
Test("redact: bad rules are refused even on text that would not use them", _RDB_Refusals)

_RDB_Prepared() {
	Before := Redact_PrepareCount()
	Passes := Redact_Prepare(_RDB_Rules(), Map("user", "bob"))
	AssertEqual("<U> <S>", Redact_ApplyPrepared("bob tk_abcd", Passes))
	AssertEqual("<U>", Redact_ApplyPrepared("bob", Passes))
	AssertEqual(Before + 1, Redact_PrepareCount(), "two texts, one preparation")
}
Test("redact: prepared passes redact many texts from one preparation", _RDB_Prepared)
