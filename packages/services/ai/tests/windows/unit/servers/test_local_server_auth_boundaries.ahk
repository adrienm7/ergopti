; tests/unit/ai/servers/test_local_server_auth_boundaries.ahk

; ==============================================================================
; MODULE: Local API Authentication Boundary Tests
; DESCRIPTION:
; Boundary tables for the optional-authentication policy: which catalogue rows
; grant it, which models receipts are admitted, which endpoints are the same
; loopback server, and which configured entries get a credential-free view.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Helpers ==================
; =====================================
; =====================================

_LSAB_Row(Changes := 0, Removed := "") {
	Row := Map("label", "Alpha", "base_url", "http://127.0.0.1:8000/v1", "auth", "optional")
	if Changes is Map
		for Key, Value in Changes
			Row[Key] := Value
	if Removed != ""
		Row.Delete(Removed)
	return Row
}

_LSAB_Joined(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? "|" : "") . Value
	return Text
}

_LSAB_Servers() {
	return Map(
		"omlx", Map("base_url", "http://127.0.0.1:8000/v1", "auth", "optional", "address_default", "omlx"),
		"vllm", Map("base_url", "http://127.0.0.1:8000/v1", "auth", "optional", "address_default", "omlx"),
		"jan", Map("base_url", "http://localhost:1337/v1", "auth", "optional"),
		"web", Map("base_url", "http://example.com:8000/v1", "auth", "optional"),
		"bare", Map("auth", "optional"))
}





; =====================================
; =====================================
; ======= 2/ Catalogue ================
; =====================================
; =====================================

_LSAB_CatalogueShape() {
	Good := Map("server_order", ["alpha"], "servers", Map("alpha", _LSAB_Row()))
	for Case_ in [[0, Map()], ["x", Map()], [Good, 0], [Good, []], [Map("servers", Good["servers"]), Map()],
			[Map("server_order", "alpha", "servers", Good["servers"]), Map()], [Map("server_order", ["alpha"]), Map()],
			[Map("server_order", ["alpha"], "servers", []), Map()]] {
		Catalogue := LocalServerAuthCatalogue(Case_[1], Case_[2])
		AssertEqual(0, Catalogue["order"].Length, "a malformed source grants nothing")
		AssertEqual(0, Catalogue["servers"].Count)
	}
	AssertEqual(1, LocalServerAuthCatalogue(Good, Map())["order"].Length)
}
Test("local API authentication: a malformed catalogue grants nothing", _LSAB_CatalogueShape)

_LSAB_CatalogueIds() {
	Order := ["a", "a_1", "Alpha", "1a", "_a", "a-b", "a b", "", 4, "taken", "a", "ghost", "text", "z9"]
	Servers := Map()
	for Id in Order
		if Id != "ghost"
			Servers[Id] := _LSAB_Row()
	Servers["text"] := "row"
	Catalogue := LocalServerAuthCatalogue(Map("server_order", Order, "servers", Servers), Map("taken", true))
	AssertEqual("a|a_1|z9", _LSAB_Joined(Catalogue["order"]))
	AssertEqual(3, Catalogue["servers"].Count)
}
Test("local API authentication: only new lowercase identifiers are admitted", _LSAB_CatalogueIds)

_LSAB_CatalogueRows() {
	Refused := [
		_LSAB_Row(0, "auth"), _LSAB_Row(Map("auth", 1)), _LSAB_Row(Map("auth", "Optional")),
		_LSAB_Row(Map("auth", "required")), _LSAB_Row(0, "label"), _LSAB_Row(Map("label", 4)), _LSAB_Row(Map("label", "")),
		_LSAB_Row(0, "base_url"), _LSAB_Row(Map("base_url", 4)), _LSAB_Row(Map("base_url", "ftp://h")),
		_LSAB_Row(Map("base_url", "http://")), _LSAB_Row(Map("base_url", "http://a b")),
		_LSAB_Row(Map("base_url", " http://a")), _LSAB_Row(Map("base_url", "x http://a"))]
	for Index, Row in Refused {
		Catalogue := LocalServerAuthCatalogue(Map("server_order", ["alpha"], "servers", Map("alpha", Row)), Map())
		AssertEqual(0, Catalogue["order"].Length, "refused row " . Index)
	}
	for Url in ["http://h", "https://h:1/v1"] {
		Catalogue := LocalServerAuthCatalogue(Map("server_order", ["alpha"],
			"servers", Map("alpha", _LSAB_Row(Map("base_url", Url)))), Map())
		AssertEqual(Url, Catalogue["servers"]["alpha"]["base_url"])
	}
}
Test("local API authentication: a row needs optional auth, a label and a web address", _LSAB_CatalogueRows)

_LSAB_CatalogueRecords() {
	Servers := Map("one", _LSAB_Row(Map("label", "One")), "two", _LSAB_Row(Map("label", "Two")),
		"three", _LSAB_Row(Map("base_url", "http://127.0.0.1:9000/v1")))
	Catalogue := LocalServerAuthCatalogue(Map("server_order", ["one", "two", "three"], "servers", Servers), Map())
	Two := Catalogue["servers"]["two"]
	AssertEqual(5, Two.Count)
	AssertEqual("two", Two["id"])
	AssertEqual("Two", Two["label"])
	AssertEqual("http://127.0.0.1:8000/v1", Two["base_url"])
	AssertEqual("optional", Two["auth"])
	AssertEqual("one", Two["address_default"], "the first row of a shared address is its default")
	AssertEqual("one", Catalogue["servers"]["one"]["address_default"])
	AssertEqual("three", Catalogue["servers"]["three"]["address_default"])
}
Test("local API authentication: each admitted row records its address default", _LSAB_CatalogueRecords)





; ======================================
; ======================================
; ======= 3/ Tokens And Receipts =======
; ======================================
; ======================================

_LSAB_Tokens() {
	Servers := Map("opt", Map("auth", "optional"), "upper", Map("auth", "Optional"), "number", Map("auth", 1),
		"required", Map("auth", "required"), "bare", Map(), "text", "optional")
	for Case_ in [["opt", "", true], ["opt", "k", true], ["unknown", "k", true], ["unknown", "", false],
			["upper", "", false], ["number", "", false], ["required", "", false], ["bare", "", false],
			["text", "", false], ["", "k", false], [4, "k", false], ["opt", 4, false], ["opt", 0, false]] {
		AssertEqual(Case_[3], LocalServerAuthTokenAllowed(Case_[1], Case_[2], Servers),
			_DescribeValue(Case_[1]) . " with " . _DescribeValue(Case_[2]))
	}
	AssertEqual(false, LocalServerAuthTokenAllowed("opt", "", 0), "no catalogue grants nothing")
	AssertEqual(true, LocalServerAuthTokenAllowed("opt", "k", 0))
}
Test("local API authentication: an empty credential needs an optional row", _LSAB_Tokens)

_LSAB_Receipt(Changes := 0, Removed := "") {
	Result := Map("ok", true, "status", 200, "body", '{"data":[{"id":"a"},{"id":"b"}]}')
	if Changes is Map
		for Key, Value in Changes
			Result[Key] := Value
	if Removed != ""
		Result.Delete(Removed)
	return LocalServerAuthModelsReceipt(Result)
}

_LSAB_Receipts() {
	AssertEqual("a|b", _LSAB_Joined(_LSAB_Receipt()))
	AssertEqual("a|b", _LSAB_Joined(_LSAB_Receipt(Map("body_truncated", false))))
	Empty := _LSAB_Receipt(Map("body", '{"data":[]}'))
	Assert(Empty is Array, "an empty listing is still an answer")
	AssertEqual(0, Empty.Length)
	for Value in [0, "x", []]
		AssertEqual(false, LocalServerAuthModelsReceipt(Value))
	for Index, Refused in [
			_LSAB_Receipt(0, "ok"), _LSAB_Receipt(0, "status"), _LSAB_Receipt(Map("ok", false)), _LSAB_Receipt(Map("ok", "1")),
			_LSAB_Receipt(Map("ok", 2)), _LSAB_Receipt(Map("status", "200")),
			_LSAB_Receipt(Map("status", 199)), _LSAB_Receipt(Map("status", 201)), _LSAB_Receipt(0, "body"),
			_LSAB_Receipt(Map("body", 4)), _LSAB_Receipt(Map("body_truncated", true)),
			_LSAB_Receipt(Map("body", "not json")), _LSAB_Receipt(Map("body", "[]")),
			_LSAB_Receipt(Map("body", "{}")), _LSAB_Receipt(Map("body", '{"data":{}}')),
			_LSAB_Receipt(Map("body", '{"data":["a"]}')), _LSAB_Receipt(Map("body", '{"data":[{}]}')),
			_LSAB_Receipt(Map("body", '{"data":[{"id":4}]}')), _LSAB_Receipt(Map("body", '{"data":[{"id":""}]}')),
			_LSAB_Receipt(Map("body", '{"data":[{"id":"a"},{"id":""}]}'))] {
		Assert(Refused is Integer, "refused receipt " . Index)
		AssertEqual(0, Refused, "refused receipt " . Index)
	}
}
Test("local API authentication: only a complete successful listing is a models receipt", _LSAB_Receipts)





; ====================================
; ====================================
; ======= 4/ Loopback Affinity =======
; ====================================
; ====================================

_LSAB_Identity() {
	for Case_ in [["http://localhost", "http", 80, ""], ["https://LOCALHOST", "https", 443, ""],
			["HTTP://127.0.0.1", "http", 80, ""], ["HTTPS://127.0.0.1", "https", 443, ""],
			["http://[::1]:1/v1/", "http", 1, "/v1"], ["https://localhost:65535/a/b//", "https", 65535, "/a/b"]] {
		Identity := _LocalServerAuthLoopbackIdentity(Case_[1])
		Assert(Identity is Map, Case_[1])
		AssertEqual(Case_[2], Identity["scheme"], Case_[1])
		AssertEqual(Case_[3], Identity["port"], Case_[1])
		AssertEqual(Case_[4], Identity["path"], Case_[1])
	}
	for Url in [4, "", "http://localhost/a b", "http://localhost/`t", "http://localhost/" . Chr(1),
			"http://localhost/a\b", "http://u@localhost", "http://localhost/?q", "http://localhost/#f",
			"ftp://localhost", "xhttp://localhost", "http://127.0.0.2", "http://example.com", "http://::1",
			"http://localhost:", "http://localhost:0", "http://localhost:65536"] {
		Identity := _LocalServerAuthLoopbackIdentity(Url)
		AssertEqual(false, Identity, _DescribeValue(Url))
	}
}
Test("local API authentication: only a plain loopback address has an identity", _LSAB_Identity)

_LSAB_Matches() {
	Servers := _LSAB_Servers()
	for Case_ in [["omlx", "", "omlx", true], ["vllm", "http://example.com", "vllm", true],
			["openai", "http://localhost:8000/v1/", "omlx", true], ["openai_compat", "http://[::1]:8000/v1", "omlx", true],
			["openai", "http://127.0.0.1:8000/v1", "vllm", false], ["openai", "http://127.0.0.1:1337/v1", "jan", true],
			["anthropic", "http://127.0.0.1:8000/v1", "omlx", false], ["jan", "http://127.0.0.1:8000/v1", "omlx", false],
			["openai", "https://127.0.0.1:8000/v1", "omlx", false], ["openai", "http://127.0.0.1:8001/v1", "omlx", false],
			["openai", "http://127.0.0.1:8000/v2", "omlx", false], ["openai", "http://example.com:8000/v1", "omlx", false],
			["openai", "http://127.0.0.1:8000/v1", "web", false], ["openai", "http://127.0.0.1:8000/v1", "bare", false],
			["openai", "http://example.com:8000/v1", "web", false], ["openai", "x", "bare", false],
			["ghost", "http://localhost", "ghost", false], [4, "http://localhost", "omlx", false],
			["omlx", 4, "omlx", false], ["omlx", "", 4, false]] {
		AssertEqual(Case_[4], LocalServerAuthEntryMatches(Case_[1], Case_[2], Case_[3], Servers),
			_DescribeValue(Case_[1]) . " " . _DescribeValue(Case_[2]) . " " . _DescribeValue(Case_[3]))
	}
	AssertEqual(false, LocalServerAuthEntryMatches("omlx", "", "omlx", 0))
	AssertEqual(false, LocalServerAuthEntryMatches("omlx", "", "omlx", Map("omlx", "row")))
}
Test("local API authentication: a generic entry belongs to its address's default row", _LSAB_Matches)

_LSAB_EntryTokens() {
	Servers := _LSAB_Servers()
	for Case_ in [["omlx", "", "", true], ["x", "k", "", true], ["openai", "", "http://localhost:1/v1", true],
			["openai_compat", "", "http://127.0.0.1", true], ["openai", "", "http://example.com", false],
			["anthropic", "", "http://localhost", false], ["openai", 0, "http://localhost", false],
			["", "", "http://localhost", false], [4, "", "http://localhost", false], ["openai", "", 4, false]] {
		AssertEqual(Case_[4], LocalServerAuthEntryTokenAllowed(Case_[1], Case_[2], Case_[3], Servers) ? true : false,
			_DescribeValue(Case_[1]) . " " . _DescribeValue(Case_[2]) . " " . _DescribeValue(Case_[3]))
	}
}
Test("local API authentication: a keyless generic entry must stay on loopback", _LSAB_EntryTokens)





; =====================================
; =====================================
; ======= 5/ Configured Views =========
; =====================================
; =====================================

_LSAB_Entry(Changes := 0, Removed := "") {
	Entry := Map("Id", "a", "Provider", "openai", "BaseUrl", "http://127.0.0.1:5555/v1", "Token", "secret")
	if Changes is Map
		for Key, Value in Changes
			Entry[Key] := Value
	if Removed != ""
		Entry.Delete(Removed)
	return Entry
}

_LSAB_Views() {
	Providers := Map("openai", Map("Label", "Open"), "openai_compat", Map("label", "Compat"), "other", Map("Label", "No"))
	Entries := [
		"row", _LSAB_Entry(0, "Id"), _LSAB_Entry(Map("Id", "")), _LSAB_Entry(Map("Id", 4)),
		_LSAB_Entry(Map("Id", "p0"), "Provider"), _LSAB_Entry(Map("Id", "p4", "Provider", 4)),
		_LSAB_Entry(Map("Id", "u0"), "BaseUrl"), _LSAB_Entry(Map("Id", "u4", "BaseUrl", 4)),
		_LSAB_Entry(Map("Id", "t0"), "Token"), _LSAB_Entry(Map("Id", "t4", "Token", 4)),
		_LSAB_Entry(Map("Id", "other", "Provider", "other")),
		_LSAB_Entry(Map("Id", "remote", "BaseUrl", "http://example.com/v1")),
		_LSAB_Entry(Map("Id", "canonical", "BaseUrl", "http://localhost:8000/v1")),
		_LSAB_Entry(),
		_LSAB_Entry(Map("Id", "a", "BaseUrl", "http://127.0.0.1:6666/v1")),
		_LSAB_Entry(Map("Id", "A", "Provider", "openai_compat", "Token", ""))]
	Projection := LocalServerAuthConfiguredViews(Entries, _LSAB_Servers(), Providers)
	AssertEqual("configured:a|configured:A", _LSAB_Joined(Projection["order"]))
	AssertEqual(2, Projection["views"].Count)
	View := Projection["views"]["configured:a"]
	AssertEqual(5, View.Count)
	AssertEqual("configured:a", View["id"])
	AssertEqual("a", View["entry_id"])
	AssertEqual("openai", View["provider"])
	AssertEqual("Open", View["label"])
	AssertEqual("http://127.0.0.1:5555/v1", View["base_url"], "the first entry of an identity wins")
	AssertEqual("Compat", Projection["views"]["configured:A"]["label"])
}
Test("local API authentication: only custom loopback entries get a configured view", _LSAB_Views)

_LSAB_ViewProviders() {
	for Providers in [Map(), Map("openai", "text"), Map("openai", Map()), Map("openai", Map("Label", "")),
			Map("openai", Map("Label", 4)), Map("openai", Map("label", ""))]
		AssertEqual(0, LocalServerAuthConfiguredViews([_LSAB_Entry()], Map(), Providers)["order"].Length,
			"a provider without a label shows no view")
	Named := Map("openai", Map("Label", "Open"))
	AssertEqual(1, LocalServerAuthConfiguredViews([_LSAB_Entry()], Map(), Named)["order"].Length)
	for Case_ in [[0, Map(), Named], [[_LSAB_Entry()], 0, Named], [[_LSAB_Entry()], Map(), 0]] {
		Projection := LocalServerAuthConfiguredViews(Case_*)
		AssertEqual(0, Projection["order"].Length)
		AssertEqual(0, Projection["views"].Count)
	}
}
Test("local API authentication: views need a labeled provider and typed sources", _LSAB_ViewProviders)
