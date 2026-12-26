; tests/unit/ai/api/test_remote_catalogue_admission.ahk

; ==============================================================================
; MODULE: Remote Catalogue Admission
; DESCRIPTION:
; What of api_providers.json and local_servers.json becomes a usable provider.
; Each admission rule is given the value just inside and just outside of it, and
; whole catalogues are loaded from a private shared root to check every field
; the load publishes, what one malformed row costs, and what the log says.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A copy of Base with one field replaced, or removed when Value is omitted.
_LRCA_With(Base, Field, Value := unset) {
	Copy := Base.Clone()
	if IsSet(Value)
		Copy[Field] := Value
	else
		Copy.Delete(Field)
	return Copy
}

; Loads both catalogues from a private shared root; an omitted text leaves its
; file absent. Returns every global the load publishes by name, with "error"
; (the load's message), "lines" (its log) and "root" (its shared root).
_LRCA_Load(Text := unset, LocalText := unset) {
	global _SharedDir
	static Serial := 0
	Serial += 1
	Published := _RemoteCatalog_SnapshotPublished()
	SavedDir := _SharedDir
	SavedEncoding := A_FileEncoding
	Root := A_Temp . "\catalogue-admission-" . DllCall("GetCurrentProcessId") . "-" . Serial
	Lines := [], Failure := ""
	try {
		DirCreate(Root . "\ai\data")
		if IsSet(Text)
			FileAppend(Text, Root . "\ai\data\api_providers.json", "UTF-8-RAW")
		if IsSet(LocalText)
			FileAppend(LocalText, Root . "\ai\data\local_servers.json", "UTF-8-RAW")
		_SharedDir := Root
		FileEncoding("CP1252")
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try _LLMRemote_LoadCatalog()
		catch Error as Err
			Failure := Err.Message
		Result := _RemoteCatalog_SnapshotPublished()
	} finally {
		LoggerClearTestSink()
		FileEncoding(SavedEncoding)
		_SharedDir := SavedDir
		_RemoteCatalog_RestorePublished(Published)
		if DirExist(Root)
			DirDelete(Root, true)
	}
	Result["error"] := Failure
	Result["lines"] := Lines
	Result["root"] := Root
	return Result
}

_LRCA_CountLines(Loaded, Needle) {
	Count := 0
	for Line in Loaded["lines"]
		Count += InStr(Line, Needle, true) > 0
	return Count
}

_LRCA_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : ",") . Item
	return Text
}

; A descriptor of api_providers.json with Extra members.
_LRCA_Descriptor(Extra := "", Format := "openai") {
	return '{"label": "Café", "base_url": "https://p.example/v1", "default_model": "m", "format": "' . Format . '"'
		. (Extra == "" ? "" : ", " . Extra) . "}"
}

; A catalogue of these [id, descriptor] providers, listed in order.
_LRCA_Catalogue(Providers, Extra := "") {
	Order := "", Rows := ""
	for Row in Providers {
		Order .= (Order == "" ? "" : ", ") . '"' . Row[1] . '"'
		Rows .= (Rows == "" ? "" : ", ") . '"' . Row[1] . '": ' . Row[2]
	}
	return '{"provider_order": [' . Order . '], "providers": {' . Rows . '}, "model_prices": {"m": {"in": 1, "out": 2}}'
		. (Extra == "" ? "" : ", " . Extra) . "}"
}

; An auth block the token exchange accepts.
_LRCA_AuthBlock() {
	return '"auth": {"kind": "token_exchange", "token_url": "https://auth.example/token",'
		. ' "body": {"grant_type": "refresh_token", "refresh_token": "{key.refresh_token}"}, "token_field": "access_token",'
		. ' "expires_field": "expires_in", "default_expires_seconds": 3600, "refresh_margin_seconds": 300}'
}





; =========================================
; =========================================
; ======= 2/ One descriptor's rules =======
; =========================================
; =========================================

_LRCA_DescriptorRules() {
	Base := Map("label", "P", "base_url", "https://p.example/v1", "default_model", "m", "format", "openai")
	; [what it shows, provider id, descriptor, admitted]
	Rows := [
		["a complete provider", "p", Base, true],
		["no descriptor", "p", 0, false],
		["a blank label", "p", _LRCA_With(Base, "label", "  "), false],
		["an unknown format", "p", _LRCA_With(Base, "format", "xml"), false],
		["a brace outside a placeholder", "p", _LRCA_With(Base, "base_url", "https://{p.example/v1"), false],
		["no address", "p", _LRCA_With(Base, "base_url", ""), false],
		["a blank address", "p", _LRCA_With(Base, "base_url", "  "), false],
		["no default model", "p", _LRCA_With(Base, "default_model", ""), false],
		["a blank default model", "p", _LRCA_With(Base, "default_model", "  "), false],
		["a per-account address, whose model the user gives", "p",
			_LRCA_With(_LRCA_With(Base, "default_model", ""), "base_url", "https://{account}.example/v1"), true],
		["another scheme", "p", _LRCA_With(Base, "base_url", "ftp://p.example"), false],
		["an upper-case scheme", "p", _LRCA_With(Base, "base_url", "HTTPS://p.example"), true],
		["a plain http address", "p", _LRCA_With(Base, "base_url", "http://p.example"), true],
		["a space in the address", "p", _LRCA_With(Base, "base_url", "https://p.example/a b"), false],
		["a scheme alone", "p", _LRCA_With(Base, "base_url", "https://"), false],
		["the compatible row, filled by the user", "openai_compat",
			_LRCA_With(_LRCA_With(Base, "default_model", ""), "base_url", ""), true],
		["the compatible row with a malformed address", "openai_compat", _LRCA_With(Base, "base_url", "p.example"), false]
	]
	for Field in ["label", "base_url", "default_model", "format"] {
		Rows.Push(["no " . Field, "p", _LRCA_With(Base, Field), false])
		Rows.Push([Field . " that is no text", "p", _LRCA_With(Base, Field, 5), false])
	}
	for Row in Rows
		AssertEqual(Row[4], _LLMRemote_CatalogDescriptorIsValid(Row[2], Row[3]), Row[1])
}
Test("remote catalogue: a provider needs a name, a format, an address and a model", _LRCA_DescriptorRules)

_LRCA_PriceRules() {
	Largest := 1.7976931348623157e308
	for Row in [["zero", 0, true], ["half a cent", 0.005, true], ["an integer", 5, true], ["the largest double", Largest, true],
			["a negative price", -0.01, false], ["infinity", Largest * 10, false], ["a text", "5", false], ["nothing", "", false]]
		AssertEqual(Row[3], _LLMRemote_CatalogPriceIsValid(Row[2]), Row[1])
}
Test("remote catalogue: a price is a finite number from zero up", _LRCA_PriceRules)

_LRCA_ExtraRules() {
	Kept := _LLMRemote_NormalizeModelExtras(Map(
		"a_b", Map("effort", "none", "_n", 1.5, "1bad", 1, "a-b", 1, 7, 1, "list", [1]),
		"single", Map("x", 0),
		"_note", Map("x", 1),
		"", Map("x", 1),
		7, Map("x", 1),
		"text", "x",
		"nothing", Map(),
		"unusable", Map("list", [1])))
	AssertEqual(2, Kept.Count, "only a named model with a usable field is kept")
	AssertEqual(2, Kept["a_b"].Count)
	AssertEqual("none", Kept["a_b"]["effort"])
	AssertEqual(1.5, Kept["a_b"]["_n"])
	AssertEqual(1, Kept["single"].Count)
	AssertEqual(0, Kept["single"]["x"], "a false kept as 0")
	AssertEqual(0, _LLMRemote_NormalizeModelExtras("x").Count, "a section that is no object holds nothing")
}
Test("remote catalogue: a model's extra fields are kept one by one", _LRCA_ExtraRules)

_LRCA_PlainValues() {
	Rows := [["text", "s", true], ["number", 1.5, true], ["object", Map("a", 1), true], ["nested object", Map("a_1", Map("_b", "s")), true],
		["array", [1], false], ["empty object", Map(), false], ["object holding an array", Map("a", [1]), false],
		["object holding an empty one", Map("a", Map()), false], ["object with a dashed name", Map("a-b", 1), false],
		["object with a numeric key", Map(7, 1), false]]
	for Row in Rows
		AssertEqual(Row[3], _LLMRemote_RequestValueIsPlain(Row[2]), "a request field holding a " . Row[1])
}
Test("remote catalogue: a request field is a scalar or an object of them", _LRCA_PlainValues)

_LRCA_RequestFields() {
	; [local_servers.json, name=source of each field kept]
	Rows := [
		['[]', ""],
		['{}', ""],
		['{"request_fields": [1]}', ""],
		['{"request_fields": "x"}', ""],
		['{"request_fields": {"a": 1.0, "b_2": {"on": false}, "_doc": 1, "2c": 1, "d-e": 1, "f": [1], "g": {}}}', 'a=1.0;b_2={"on": false};']
	]
	for Row in Rows {
		Kept := ""
		for Name, Source in _LLMRemote_LocalRequestFields(JsonParseWithMemberSpans(Row[1], []))
			Kept .= Name . "=" . Source . ";"
		AssertEqual(Row[2], Kept, "the fields of " . Row[1])
	}
}
Test("remote catalogue: a local server's fields keep their exact source", _LRCA_RequestFields)





; ======================================
; ======================================
; ======= 3/ The two test probes =======
; ======================================
; ======================================

_LRCA_TestRequestRules() {
	Base := Map("system_prompt", "s", "user_text", "u", "temperature", 1, "max_tokens", 16)
	AssertEqual(true, _LLMRemote_CatalogTestRequestIsValid(Base), "a complete probe")
	AssertEqual(false, _LLMRemote_CatalogTestRequestIsValid("x"), "no probe")
	; [field, value, admitted]
	Rows := [
		["system_prompt", "", false], ["system_prompt", 5, false],
		["user_text", "", false], ["user_text", 5, false],
		["temperature", -0.01, false], ["temperature", 0, true], ["temperature", 0.5, true], ["temperature", 2, true],
		["temperature", 2.01, false], ["temperature", 2.5, false], ["temperature", "1", false],
		["max_tokens", 0, false], ["max_tokens", 1, true], ["max_tokens", 64, true], ["max_tokens", 65, false],
		["max_tokens", 1.5, false], ["max_tokens", "16", false]
	]
	for Row in Rows
		AssertEqual(Row[3], _LLMRemote_CatalogTestRequestIsValid(_LRCA_With(Base, Row[1], Row[2])),
			"a probe whose " . Row[1] . " is " . String(Row[2]) . " (" . Type(Row[2]) . ")")
	for Field in Base
		AssertEqual(false, _LLMRemote_CatalogTestRequestIsValid(_LRCA_With(Base, Field)), "a probe without " . Field)
}
Test("remote catalogue: the test probe is short, worded and bounded", _LRCA_TestRequestRules)

_LRCA_DecisionsTestRules() {
	Question := Map("type", "bool", "instructions", "Is it?")
	Base := Map("state", "s", "questions", Map("q", Question))
	AssertEqual(true, _LLMRemote_CatalogDecisionsTestIsValid(Base), "a complete probe")
	Rows := [
		["no section", "x"], ["no state", _LRCA_With(Base, "state")],
		["an empty state", _LRCA_With(Base, "state", "")], ["a state that is no text", _LRCA_With(Base, "state", 5)],
		["no questions", _LRCA_With(Base, "questions")], ["questions that are no object", _LRCA_With(Base, "questions", [Question])],
		["empty questions", _LRCA_With(Base, "questions", Map())],
		["a question that is no object", _LRCA_With(Base, "questions", Map("q", Question, "r", "x"))]
	]
	for Field in ["type", "instructions"] {
		Rows.Push(["a question with an empty " . Field, _LRCA_With(Base, "questions", Map("q", _LRCA_With(Question, Field, "")))])
		Rows.Push(["a question whose " . Field . " is no text", _LRCA_With(Base, "questions", Map("q", _LRCA_With(Question, Field, 5)))])
	}
	for Row in Rows
		AssertEqual(false, _LLMRemote_CatalogDecisionsTestIsValid(Row[2]), Row[1])
}
Test("remote catalogue: the decisions probe needs a state and worded questions", _LRCA_DecisionsTestRules)





; ======================================
; ======================================
; ======= 4/ Loading a catalogue =======
; ======================================
; ======================================

_LRCA_WholeRefusals() {
	Missing := _LRCA_Load()
	AssertEqual("api_providers.json not found at " . Missing["root"] . "\ai\data\api_providers.json", Missing["error"])
	P := '"providers": {"p": ' . _LRCA_Descriptor() . "}"
	Rows := [
		['{"a": tru}', "api_providers.json parse failed: JSON: expected boolean literal at position 7."],
		["[]", "api_providers.json root must be an object"],
		["{" . P . ', "model_prices": {}}', "api_providers.json: provider_order must be a non-empty array"],
		['{"provider_order": "p", ' . P . ', "model_prices": {}}', "api_providers.json: provider_order must be a non-empty array"],
		['{"provider_order": [], ' . P . ', "model_prices": {}}', "api_providers.json: provider_order must be a non-empty array"],
		['{"provider_order": ["p"], "model_prices": {}}', "api_providers.json: providers must be a non-empty object"],
		['{"provider_order": ["p"], "providers": {}, "model_prices": {}}', "api_providers.json: providers must be a non-empty object"],
		['{"provider_order": ["p"], ' . P . "}", "api_providers.json: model_prices must be an object"]
	]
	for Row in Rows
		AssertEqual(Row[2], _LRCA_Load(Row[1])["error"], "the refusal of " . SubStr(Row[1], 1, 50))
	AssertEqual("", _LRCA_Load('{"provider_order": ["p"], ' . P . ', "model_prices": {}}')["error"], "the smallest catalogue loads")
}
Test("remote catalogue: a catalogue without its sections is refused whole", _LRCA_WholeRefusals)

_LRCA_Published() {
	global LLM_THINKING_FAMILIES
	AssertTrue(LLM_THINKING_FAMILIES.Length > 0, "precondition: the shipped families are loaded")
	Optional := '{"field": "resource", "template": "https://{resource}.example/v1", "host_suffix": ".example"}'
	Loaded := _LRCA_Load(_LRCA_Catalogue([
		["full", _LRCA_Descriptor('"thinking_dialect": {"toggle": {"think": false}}, "model_extras": {"m": {"effort": "none"}}, '
			. '"optional_address": ' . Optional . ", " . _LRCA_AuthBlock())],
		["bare", _LRCA_Descriptor("", "anthropic")]],
		'"test_request": {"system_prompt": "s", "user_text": "u", "temperature": 0.5, "max_tokens": 16, "_note": 1},'
		. ' "decisions_test": {"state": "st", "questions": {"q": {"type": "bool", "instructions": "i"}}, "_note": 1}'))
	AssertEqual("", Loaded["error"])
	AssertEqual("full,bare", _LRCA_Join(Loaded["LLM_API_PROVIDER_ORDER"]))
	AssertEqual(2, Loaded["LLM_API_PROVIDERS"].Count)
	Full := Loaded["LLM_API_PROVIDERS"]["full"]
	AssertEqual(8, Full.Count, "a provider's published fields")
	AssertEqual("Café", Full["Label"], "the file is read as UTF-8 whatever the ambient encoding")
	AssertEqual("https://p.example/v1", Full["BaseUrl"])
	AssertEqual("m", Full["DefaultModel"])
	AssertEqual("openai", Full["Format"])
	AssertEqual("none", Full["ModelExtras"]["m"]["effort"])
	AssertEqual('{"think": false}', Full["ThinkingDialect"]["toggle"])
	AssertEqual("resource", Full["OptionalAddress"]["field"])
	AssertTrue(Full["Auth"] is Map, "a key to exchange is published with its block")
	Bare := Loaded["LLM_API_PROVIDERS"]["bare"]
	AssertEqual("anthropic", Bare["Format"])
	AssertEqual("", Bare["Auth"], "a key sent as it is has no block")
	AssertEqual("", Bare["OptionalAddress"])
	AssertEqual(0, Bare["ThinkingDialect"].Count)
	AssertEqual(0, Bare["ModelExtras"].Count)
	AssertEqual(2, Loaded["LLM_REMOTE_MODEL_PRICES"]["m"]["out"])
	Probe := Loaded["LLM_REMOTE_TEST_REQUEST"]
	AssertEqual(4, Probe.Count, "the probe is published without its notes")
	AssertEqual("s", Probe["system_prompt"])
	AssertEqual("u", Probe["user_text"])
	AssertEqual(0.5, Probe["temperature"])
	AssertEqual(16, Probe["max_tokens"])
	Decisions := Loaded["LLM_REMOTE_DECISIONS_TEST"]
	AssertEqual(2, Decisions.Count)
	AssertEqual("st", Decisions["state"])
	AssertEqual("i", Decisions["questions"]["q"]["instructions"])
	AssertEqual(0, Loaded["LLM_THINKING_FAMILIES"].Length, "the families are read again from the same root, which holds none")
	; Neither local file: the remote providers stand alone
	AssertEqual(0, Loaded["LLM_LOCAL_API_SERVERS"].Count)
	AssertEqual(0, Loaded["LLM_LOCAL_SERVER_DISCOVERY"].Count)
	AssertEqual(0, Loaded["LLM_LOCAL_SERVER_IDENTITIES"].Count)
	AssertEqual(1, _LRCA_CountLines(Loaded, "The local API catalogue is unavailable"))
	AssertEqual(0, _LRCA_CountLines(Loaded, "api_providers.json"), "a sound catalogue is loaded in silence")
}
Test("remote catalogue: a sound catalogue publishes every field", _LRCA_Published)

_LRCA_RowRefusals() {
	Loaded := _LRCA_Load('{"provider_order": [5, "  ", "good", "good", "absent", "nameless", "unread", "sealed", "keyed", "placed", "last"], "providers": {'
		. '"good": ' . _LRCA_Descriptor()
		. ', "nameless": {"label": ""}'
		. ', "unread": ' . _LRCA_Descriptor('"thinking_dialect": {"bogus": {"a": 1}}')
		. ', "sealed": ' . _LRCA_Descriptor('"auth": {"kind": "unknown"}')
		. ', "keyed": ' . _LRCA_Descriptor(_LRCA_AuthBlock(), "gemini")
		. ', "placed": ' . _LRCA_Descriptor('"optional_address": {"field": "a b"}')
		. ', "last": ' . _LRCA_Descriptor("", "gemini")
		. '}, "model_prices": {}}')
	AssertEqual("", Loaded["error"], "a malformed row never refuses the catalogue")
	AssertEqual("good,last", _LRCA_Join(Loaded["LLM_API_PROVIDER_ORDER"]), "each sound row is listed once, in order")
	AssertEqual(2, Loaded["LLM_API_PROVIDERS"].Count)
	for Needle in [
		"duplicate provider_order entry 'good' skipped.",
		"unknown provider 'absent' skipped.",
		"provider 'nameless' has an invalid descriptor and was skipped.",
		"providers.unread.thinking_dialect is invalid (thinking_dialect has an unknown kind bogus.) — skipped.",
		"providers.keyed.auth is invalid (a gemini-format provider cannot exchange its key) — skipped.",
		"providers.placed.optional_address is invalid (no field name) — skipped.",
		"providers.sealed.auth is invalid (",
		"test_request section missing or invalid",
		"decisions_test section missing or invalid"
	]
		AssertEqual(1, _LRCA_CountLines(Loaded, Needle), "the log says once: " . Needle)
	AssertEqual(1, _LRCA_CountLines(Loaded, "cannot exchange its key"), "a refused auth block keeps its own reason")
	AssertEqual(1, _LRCA_CountLines(Loaded, "unknown provider '"), "a blank or numeric entry names no provider at all")
	AssertEqual(0, Loaded["LLM_REMOTE_TEST_REQUEST"].Count, "a missing probe disables the test action only")
	AssertEqual(0, Loaded["LLM_REMOTE_DECISIONS_TEST"].Count)
}
Test("remote catalogue: a malformed row costs its provider alone", _LRCA_RowRefusals)

_LRCA_LocalServers() {
	Server(Port, Extra := "") => '{"label": "Local ' . Port . '", "base_url": "http://127.0.0.1:' . Port . '/v1", "auth": "optional"'
		. (Extra == "" ? "" : ", " . Extra) . "}"
	Loaded := _LRCA_Load(_LRCA_Catalogue([["p", _LRCA_Descriptor()]]),
		'{"server_order": ["alone", "first", "second", "hidden"], "request_fields": {"on": false},'
		. ' "thinking_dialect": {"toggle": {"think": false}}, "servers": {'
		. '"alone": ' . Server(1, '"discovery": {"process_names": ["alone"]}, "fingerprint": {}')
		. ', "first": ' . Server(2, '"discovery": {"process_names": ["first"]}')
		. ', "second": ' . Server(2, '"discovery": {"process_names": ["second"]}')
		. ', "hidden": ' . Server(3) . "}}")
	AssertEqual("", Loaded["error"])
	AssertEqual("p,alone,first,second,hidden", _LRCA_Join(Loaded["LLM_API_PROVIDER_ORDER"]), "local servers follow the remote providers")
	Alone := Loaded["LLM_API_PROVIDERS"]["alone"]
	AssertEqual(7, Alone.Count)
	AssertEqual("Local 1", Alone["Label"])
	AssertEqual("http://127.0.0.1:1/v1", Alone["BaseUrl"])
	AssertEqual("", Alone["DefaultModel"], "a local server names no model of its own")
	AssertEqual("openai", Alone["Format"])
	AssertEqual(0, Alone["ModelExtras"].Count)
	AssertEqual('{"think": false}', Alone["ThinkingDialect"]["toggle"])
	AssertEqual("false", Alone["RequestFields"]["on"])
	AssertEqual(4, Loaded["LLM_LOCAL_API_SERVERS"].Count)
	AssertEqual("Local 3", Loaded["LLM_LOCAL_API_SERVERS"]["hidden"]["label"])
	AssertEqual(3, Loaded["LLM_LOCAL_SERVER_DISCOVERY"].Count, "a server without a discovery is never probed")
	AssertEqual("alone", Loaded["LLM_LOCAL_SERVER_DISCOVERY"]["alone"]["process_names"][1])
	AssertEqual(1, _LRCA_CountLines(Loaded, "local_servers.json: server 'hidden' has no discovery object; that server is never probed."))
	AssertEqual(1, _LRCA_CountLines(Loaded, "alone.fingerprint is declared on an address no other row shares; that row is not fingerprinted."))
	AssertEqual(2, Loaded["LLM_LOCAL_SERVER_IDENTITIES"].Count, "the two servers of one address are told apart")
	AssertEqual("first,second", _LRCA_Join(Loaded["LLM_LOCAL_SERVER_IDENTITIES"]["second"]["group"]))
	AssertEqual(2, _LRCA_CountLines(Loaded, "local_servers.json"), "nothing else is wrong with it")

	Plain := _LRCA_Load(_LRCA_Catalogue([["p", _LRCA_Descriptor()]]),
		'{"server_order": ["first"], "servers": {"first": ' . Server(2, '"discovery": {"process_names": ["first"]}') . "}}")
	AssertEqual(0, Plain["LLM_API_PROVIDERS"]["first"]["ThinkingDialect"].Count)
	AssertEqual(0, Plain["LLM_API_PROVIDERS"]["first"]["RequestFields"].Count)
	AssertEqual(0, _LRCA_CountLines(Plain, "local_servers.json"), "neither section is required")
}
Test("remote catalogue: local servers are published after the remote providers", _LRCA_LocalServers)
