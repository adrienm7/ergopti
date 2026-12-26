; tests/unit/ai/api/test_token_exchange_limits.ahk

; ==============================================================================
; MODULE: API Token Exchange, Limits and Refusals
; DESCRIPTION:
; The pure half of the exchange beyond the shared corpus: every fault a
; catalogue block can have with its own refusal, the bounds just below, at and
; just above, the bytes of the form and of the signed assertion, the sentence
; kept from a refusing service, and the lifetime given to a token.
;
; ROOT CAUSE ENCODED:
; A refusal names the field to correct in the catalogue, and a bound off by one
; refreshes a token on every keystroke or sends one that has expired.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

global _LTEL_URL := "https://token.invalid/oauth"
; What replaces a field to take it away
global _LTEL_ABSENT := {}

_LTEL_With(Block, Changes) {
	global _LTEL_ABSENT
	for Name, Value in Changes {
		if (IsObject(Value) && Value == _LTEL_ABSENT)
			Block.Delete(Name)
		else
			Block[Name] := Value
	}
	return Block
}

; A block sending the stored key, or two fields of it, with some fields changed.
_LTEL_Auth(Changes := Map()) {
	global _LTEL_URL
	return _LTEL_With(Map("kind", "token_exchange", "token_url", _LTEL_URL, "body", Map("apikey", "{key}"),
		"token_field", "access_token", "expires_field", "expires_in", "default_expires_seconds", 3600,
		"refresh_margin_seconds", 300), Changes)
}

_LTEL_Assertion(Changes := Map()) {
	return _LTEL_With(Map("key_type", "service_account", "body", Map("grant", "jwt", "assertion", "{assertion}"),
		"issuer_field", "client_email", "private_key_field", "private_key", "key_id_field", "private_key_id",
		"scope", "https://scope.invalid/all", "lifetime_seconds", 3600), Changes)
}

_LTEL_AssertRefused(Expected, Raw, Message) {
	AssertEqual("", LLM_TokenExchange_Parse(Raw, &Refusal), Message . ": no block")
	AssertEqual(Expected, Refusal, Message)
}

_LTEL_AssertTaken(Raw, Message) {
	Parsed := LLM_TokenExchange_Parse(Raw, &Refusal)
	AssertEqual("", Refusal, Message)
	AssertTrue(Parsed == Raw, Message . ": the block itself")
}

; What Work throws, as "Type: message", or "" when it returns.
_LTEL_Thrown(Work) {
	try Work()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}





; ===============================
; ===============================
; ======= 2/ The block ==========
; ===============================
; ===============================

_LTEL_Values() {
	for Row in [["a", true], ["_", true], ["Az_09", true], ["9a", false], ["a-b", false], ["", false], [5, false], [Map(), false]]
		AssertEqual(Row[2], _LLM_TokenExchange_IsField(Row[1]) ? true : false, "a field name, row " . A_Index)
	for Row in [[3, true], [-3, true], [3.0, true], [3.5, false], ["3", false], ["", false], [Map(), false]]
		AssertEqual(Row[2], _LLM_TokenExchange_IsWhole(Row[1]) ? true : false, "a whole number, row " . A_Index)
}
Test("Token exchange limits: a field name and a whole number", _LTEL_Values)

_LTEL_Blocks() {
	global _LTEL_ABSENT
	NoUrl := "auth.token_url must be an https address"
	NoLife := "auth.default_expires_seconds must be a whole number of seconds in bounds"
	NoMargin := "auth.refresh_margin_seconds must be a whole number below half the default lifetime"
	Rows := [
		["auth.kind must be token_exchange", "kind", "oauth"], ["auth.kind must be token_exchange", "kind", _LTEL_ABSENT],
		[NoUrl, "token_url", _LTEL_ABSENT], [NoUrl, "token_url", "http://token.invalid/"], [NoUrl, "token_url", "https://"],
		[NoUrl, "token_url", "https://a b"], [NoUrl, "token_url", "https://{key}"], [NoUrl, "token_url", Map()],
		["auth.token_field must be a field name", "token_field", _LTEL_ABSENT],
		["auth.token_field must be a field name", "token_field", "access-token"],
		["auth.expires_field must be a field name", "expires_field", _LTEL_ABSENT],
		[NoLife, "default_expires_seconds", _LTEL_ABSENT], [NoLife, "default_expires_seconds", 59],
		[NoLife, "default_expires_seconds", 86401], [NoLife, "default_expires_seconds", 3600.5],
		[NoLife, "default_expires_seconds", "3600"],
		[NoMargin, "refresh_margin_seconds", _LTEL_ABSENT], [NoMargin, "refresh_margin_seconds", -1],
		[NoMargin, "refresh_margin_seconds", 1800], [NoMargin, "refresh_margin_seconds", 1801],
		[NoMargin, "refresh_margin_seconds", 10.5], [NoMargin, "refresh_margin_seconds", "10"],
		["auth.assertion must be an object", "assertion", "x"]
	]
	for Row in Rows
		_LTEL_AssertRefused(Row[1], _LTEL_Auth(Map(Row[2], Row[3])), "row " . A_Index . ", " . Row[2])
	for Raw in ["x", 0, []]
		_LTEL_AssertRefused("auth must be an object", Raw, "a " . Type(Raw))
	for Row in [[60, 0], [60, 29], [61, 30], [86400, 0], [3600, 1799], [3600.0, 300.0]]
		_LTEL_AssertTaken(_LTEL_Auth(Map("default_expires_seconds", Row[1], "refresh_margin_seconds", Row[2])),
			Row[1] . " s with a margin of " . Row[2])
}
Test("Token exchange limits: each fault of a block has its own refusal", _LTEL_Blocks)

_LTEL_Bodies() {
	global _LTEL_ABSENT
	Unknown(Field, Placeholder) => "auth.body." . Field . " holds an unknown placeholder {" . Placeholder . "}"
	Rows := [
		["auth.body must be a non-empty object", _LTEL_ABSENT], ["auth.body must be a non-empty object", Map()],
		["auth.body must be a non-empty object", "{key}"],
		["auth.body fields must be names holding strings", Map("a", "{key}", "b-c", "x")],
		["auth.body fields must be names holding strings", Map("a", "{key}", "b", 1)],
		["auth.body fields must be names holding strings", Map(1, "{key}")],
		["auth.body never reads the key", Map("a", "key")],
		["auth.body never reads the key", Map("a", "")],
		[Unknown("a", ""), Map("a", "{}")], [Unknown("a", "KEY"), Map("a", "{KEY}")], [Unknown("a", "key."), Map("a", "{key.}")],
		[Unknown("a", "key.b-c"), Map("a", "{key.b-c}")], [Unknown("a", "keyxb"), Map("a", "{keyxb}")],
		[Unknown("a", "assertion"), Map("a", "{assertion}")],
		[Unknown("a", "other"), Map("a", "{key}{other}")], [Unknown("b", "other"), Map("a", "{key}", "b", "x{key.c}y{other}")]
	]
	for Row in Rows
		_LTEL_AssertRefused(Row[1], _LTEL_Auth(Map("body", Row[2])), "body row " . A_Index)
	for Body in [Map("a", "{key}"), Map("a", "{key.b}"), Map("a", "x{key.b}y{key}z", "c", "plain"), Map("a", "plain", "c", "{key}"),
			Map("a", "{key}", "c", "plain")]
		_LTEL_AssertTaken(_LTEL_Auth(Map("body", Body)), "body " . A_Index)
}
Test("Token exchange limits: each fault of a form body has its own refusal", _LTEL_Bodies)

_LTEL_Assertions() {
	global _LTEL_ABSENT
	NoType := "auth.assertion.key_type must be a key type name"
	NoScope := "auth.assertion.scope must be an https scope"
	NoLife := "auth.assertion.lifetime_seconds must be a whole number of seconds in bounds"
	Rows := [
		[NoType, "key_type", _LTEL_ABSENT], [NoType, "key_type", "service-account"],
		["auth.assertion.body must be a non-empty object", "body", _LTEL_ABSENT],
		["auth.assertion.body never reads the assertion", "body", Map("a", "x")],
		["auth.assertion.body.a holds an unknown placeholder {key}", "body", Map("a", "{key}")],
		["auth.assertion.body.a holds an unknown placeholder {key.b}", "body", Map("a", "{key.b}")],
		["auth.assertion.issuer_field must be a field name", "issuer_field", _LTEL_ABSENT],
		["auth.assertion.private_key_field must be a field name", "private_key_field", _LTEL_ABSENT],
		["auth.assertion.key_id_field must be a field name", "key_id_field", "key-id"],
		[NoScope, "scope", _LTEL_ABSENT], [NoScope, "scope", "http://scope.invalid/"], [NoScope, "scope", Map()],
		[NoLife, "lifetime_seconds", _LTEL_ABSENT], [NoLife, "lifetime_seconds", 59], [NoLife, "lifetime_seconds", 3601],
		[NoLife, "lifetime_seconds", 60.5], [NoLife, "lifetime_seconds", "60"]
	]
	for Row in Rows
		_LTEL_AssertRefused(Row[1], _LTEL_Auth(Map("assertion", _LTEL_Assertion(Map(Row[2], Row[3])))),
			"assertion row " . A_Index . ", " . Row[2])
	for Changes in [Map(), Map("lifetime_seconds", 60), Map("lifetime_seconds", 60.0), Map("key_id_field", _LTEL_ABSENT)]
		_LTEL_AssertTaken(_LTEL_Auth(Map("assertion", _LTEL_Assertion(Changes))), "assertion " . A_Index)
}
Test("Token exchange limits: each fault of a signed assertion has its own refusal", _LTEL_Assertions)





; ===============================
; ===============================
; ======= 3/ The request ========
; ===============================
; ===============================

_LTEL_Forms() {
	global _LTEL_URL
	Key := '`n {"a":"1 2","b":"&","n":5,"e":""}'
	Rows := [
		; key, body, form, or "" and the refusal
		["k&1", Map("b", "{key}", "a", "x=y"), "a=x%3Dy&b=k%261", ""],
		["k", Map("a", "<{key}|{key}>"), "a=%3Ck%7Ck%3E", ""],
		[Key, Map("a", "-{key.a}+{key.b}."), "a=-1%202%2B%26.", ""],
		[Key, Map("a", "{key.a}{key.zz}"), "", "the key holds no zz field"],
		[Key, Map("a", "{key.n}"), "", "the key holds no n field"],
		[Key, Map("a", "{key.e}"), "", "the key holds no e field"],
		["{broken", Map("a", "{key.a}"), "", "the key holds no a field"],
		["{broken", Map("a", "{key}"), "a=%7Bbroken", ""],
		['x{"a":"1"}', Map("a", "{key.a}"), "", "the key holds no a field"],
		["", Map("a", "{key}"), "", "the key is empty"],
		[12, Map("a", "{key}"), "", "the key is empty"]
	]
	for Row in Rows {
		Request := LLM_TokenExchange_Request(_LTEL_Auth(Map("body", Row[2])), Row[1], 0, &Refusal)
		AssertEqual(Row[4], Refusal, "form row " . A_Index)
		if (Row[4] != "") {
			AssertEqual("", Request, "form row " . A_Index . ": no request")
			continue
		}
		AssertEqual(Row[3], Request["body"], "form row " . A_Index)
		AssertEqual(_LTEL_URL, Request["url"])
		AssertEqual("application/x-www-form-urlencoded", Request["headers"]["Content-Type"])
		AssertEqual("application/json", Request["headers"]["Accept"])
		AssertEqual(2, Request["headers"].Count)
	}
}
Test("Token exchange limits: the form a stored key fills", _LTEL_Forms)

_LTEL_Callers() {
	Auth := _LTEL_Auth()
	AssertEqual("TypeError: LLM_TokenExchange_Request requires a parsed auth block.",
		_LTEL_Thrown(() => LLM_TokenExchange_Request("", "k", 0)))
	for Time in [-1, 1.0, "1"]
		AssertEqual("ValueError: LLM_TokenExchange_Request requires the wall-clock time in whole seconds.",
			_LTEL_Thrown(LLM_TokenExchange_Request.Bind(Auth, "k", Time)), "time " . Time)
}
Test("Token exchange limits: a caller's fault is thrown, not refused", _LTEL_Callers)

; The claims Google reads, field by field, for a key whose texts need escaping.
_LTEL_Signed() {
	global _LTEL_ABSENT
	Keys := _LTE_Rs256Corpus()["keys"]
	Account := Map("type", "service_account", "client_email", 'a"b\c', "private_key_id", 'i"d', "private_key_of", "rsa2048_pkcs1")
	Header := '{"alg":"RS256","typ":"JWT"'
	Claims := '{"iss":"a\"b\\c","scope":"https://scope.invalid/all","aud":"https://token.invalid/oauth","iat":1000,"exp":'
	Rows := [
		[Map(), Header . ',"kid":"i\"d"}', Claims . "4600}"],
		[Map("lifetime_seconds", 60.0), Header . ',"kid":"i\"d"}', Claims . "1060}"],
		[Map("key_id_field", _LTEL_ABSENT), Header . "}", Claims . "4600}"],
		[Map("key_id_field", "no_such_field"), Header . "}", Claims . "4600}"]
	]
	for Row in Rows {
		Auth := _LTEL_Auth(Map("assertion", _LTEL_Assertion(Row[1])))
		Request := LLM_TokenExchange_Request(Auth, _LTE_StoredKey(Map("service_account", Account), Keys), 1000, &Refusal)
		AssertEqual("", Refusal, "row " . A_Index)
		AssertTrue(RegExMatch(Request["body"], "^assertion=([\w-]+)\.([\w-]+)\.([\w-]+)&grant=jwt$", &Parts), "three parts, no padding")
		AssertEqual(Row[2], _LTEL_FromBase64Url(Parts[1]), "row " . A_Index . ": the header")
		AssertEqual(Row[3], _LTEL_FromBase64Url(Parts[2]), "row " . A_Index . ": the claims")
		AssertEqual(342, StrLen(Parts[3]), "a signature of 256 bytes")
	}
	; Another type of key, or a block without an assertion, fills the plain form
	Auth := _LTEL_Auth(Map("assertion", _LTEL_Assertion()))
	for Key in ['{"type":"authorized_user"}', '{"client_email":"x"}', "plain"]
		AssertEqual("apikey=", SubStr(LLM_TokenExchange_Request(Auth, Key, 1000, &Refusal)["body"], 1, 7), Key)
	AssertEqual("apikey=", SubStr(LLM_TokenExchange_Request(_LTEL_Auth(), '{"type":"service_account"}', 1000)["body"], 1, 7))
}
_LTEL_FromBase64Url(Text) {
	Text := StrReplace(StrReplace(Text, "-", "+"), "_", "/")
	while Mod(StrLen(Text), 4)
		Text .= "="
	Bytes := CryptoBase64Decode(Text)
	return StrGet(Bytes, Bytes.Size, "UTF-8")
}
Test("Token exchange limits: the claims of a signed assertion", _LTEL_Signed)

_LTEL_SignedRefused() {
	Auth := _LTEL_Auth(Map("assertion", _LTEL_Assertion()))
	Rows := [
		['{"type":"service_account","client_email":"x"}', "the key holds no private_key field"],
		['{"type":"service_account","client_email":"x","private_key":5}', "the key holds no private_key field"],
		['{"type":"service_account","private_key":"x"}', "the key holds no client_email field"],
		['{"type":"service_account","private_key":"x","client_email":"y"}', "the private key is no PEM block"]
	]
	for Row in Rows {
		AssertEqual("", LLM_TokenExchange_Request(Auth, Row[1], 1000, &Refusal), Row[2])
		AssertEqual(Row[2], Refusal)
	}
	AssertEqual("a-b_c", _LLM_TokenExchange_Base64Url("a+b/c=="))
	AssertEqual("--__", _LLM_TokenExchange_Base64Url("++//"))
}
Test("Token exchange limits: a service-account key that cannot sign", _LTEL_SignedRefused)





; ===============================
; ===============================
; ======= 4/ The answer =========
; ===============================
; ===============================

_LTEL_Lifetimes() {
	Auth := _LTEL_Auth(Map("default_expires_seconds", 1200))
	for Row in [[59, 1060], [60, 1060], [61, 1061], [-5, 1060], [86399, 87399], [86400, 87400], [86401, 87400], [90.0, 1090],
			[90.5, 2200], ["90", 2200], [Map(), 2200]] {
		Token := LLM_TokenExchange_Read(Auth, 200, Map("access_token", "t", "expires_in", Row[1]), 1000, &Refusal)
		AssertEqual("", Refusal)
		AssertEqual("t", Token["token"])
		AssertEqual(Row[2], Token["expires_at"], "lifetime row " . A_Index)
	}
	AssertEqual(2200, LLM_TokenExchange_Read(Auth, 200, Map("access_token", "t"), 1000)["expires_at"], "no lifetime")
}
Test("Token exchange limits: a token lives a minute to a day", _LTEL_Lifetimes)

_LTEL_NoToken() {
	Auth := _LTEL_Auth()
	for Token in ["", "a b", "a`nb", "a`tb", "a" . Chr(1), 5, Map()] {
		AssertEqual("", LLM_TokenExchange_Read(Auth, 200, Map("access_token", Token), 0, &Refusal), "token row " . A_Index)
		AssertEqual("the token exchange answered no access_token", Refusal)
	}
	AssertEqual("", LLM_TokenExchange_Read(Auth, 200, "text", 0, &Refusal))
	AssertEqual("the token exchange answered no JSON object", Refusal)
	for Status in [0, 199, 201, 204] {
		AssertEqual("", LLM_TokenExchange_Read(Auth, Status, Map("access_token", "t"), 0, &Refusal))
		AssertEqual("the token exchange answered HTTP " . Status, Refusal, "a token under another status is not taken")
	}
}
Test("Token exchange limits: an answer that gives no token", _LTEL_NoToken)

_LTEL_Sentences() {
	Rows := [
		["d", Map("error_description", "d", "errorMessage", "m", "error", "e", "message", "x")],
		["m", Map("errorMessage", "m", "error", Map("message", "n"), "message", "x")],
		["n", Map("error", Map("message", "n"), "message", "x")],
		["x", Map("error", "e", "message", "x")], ["e", Map("error", "e")],
		["x", Map("error_description", " `n ", "errorMessage", 5, "message", "x")],
		["a b c", Map("error", "  a`r`n`tb " . Chr(1) . " c ")],
		["", Map("error", Map("code", 5))], ["", Map("other", "o")], ["", "text"]
	]
	for Row in Rows
		AssertEqual(Row[1], _LLM_TokenExchange_ServiceMessage(Row[2]), "sentence row " . A_Index)
}
Test("Token exchange limits: which sentence of a refusing service is kept", _LTEL_Sentences)

_LTEL_Repeat(Text, Count) {
	Out := ""
	loop Count
		Out .= Text
	return Out
}

; A bound of 200 bytes of UTF-8, cut on a whole character.
_LTEL_Cuts() {
	First := Chr(0x10000), Last := Chr(0x10FFFF)
	Settings := _LLM_Common_GetInference()["token_exchange"]
	AssertEqual(200, Settings["max_service_message_bytes"], "the shared bound these rows are written for")
	for Row in [["a", 200, "", 200], ["a", 201, "", 200], ["a", 5000, "", 200], ["é", 100, "", 100], ["é", 101, "", 100],
			["é", 100, "a", 99], ["漢", 67, "", 66], [First, 50, "", 50], [First, 51, "", 50], [First, 50, "a", 49],
			[Last, 50, "a", 49], [First, 60, "ab", 49], [Last, 60, "abc", 49], [Chr(0xE000), 67, "", 66]] {
		Kept := _LLM_TokenExchange_ServiceMessage(Map("error", Row[3] . _LTEL_Repeat(Row[1], Row[2])))
		AssertTrue(Kept == Row[3] . _LTEL_Repeat(Row[1], Row[4]), "cut row " . A_Index . ": " . StrLen(Kept) . " units kept")
	}
	try {
		for Row in [[3, First . "a", ""], [1, "ab", "a"], [2, "é漢", "é"], [0, "a", ""]] {
			Settings["max_service_message_bytes"] := Row[1]
			AssertTrue(_LLM_TokenExchange_ServiceMessage(Map("error", Row[2])) == Row[3], "a bound of " . Row[1])
		}
	} finally
		Settings["max_service_message_bytes"] := 200
}
Test("Token exchange limits: a long sentence is cut on a whole character", _LTEL_Cuts)

_LTEL_States() {
	Auth := _LTEL_Auth()
	Rows := [
		; cached, now, usable, refresh
		[Map("token", "t", "expires_at", 1000), 699, true, false], [Map("token", "t", "expires_at", 1000), 700, true, true],
		[Map("token", "t", "expires_at", 1000), 999, true, true], [Map("token", "t", "expires_at", 1000), 1000, false, true],
		[Map("token", "t", "expires_at", 1000), 1001, false, true], [Map("token", "", "expires_at", 1000), 0, false, true],
		[Map("expires_at", 1000), 0, false, true], [Map("token", "t"), 0, false, true],
		[Map("token", "t", "expires_at", "1000"), 0, false, true], [0, 0, false, true]
	]
	for Row in Rows {
		AssertEqual(Row[3], LLM_TokenExchange_State(Auth, Row[1], Row[2], &Refresh), "state row " . A_Index . ": usable")
		AssertEqual(Row[4], Refresh, "state row " . A_Index . ": refreshed")
	}
	AssertEqual('  {"a": 1}', LLM_TokenExchange_NormalizeKey('  {"a":`r`n 1}`t'), "a JSON key after spaces")
	AssertEqual("k`n{", LLM_TokenExchange_NormalizeKey("k`n{"), "a key that only holds a brace")
}
Test("Token exchange limits: when a token is sent and when it is refreshed", _LTEL_States)
