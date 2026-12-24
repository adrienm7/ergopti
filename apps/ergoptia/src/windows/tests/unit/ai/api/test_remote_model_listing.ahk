; tests/unit/ai/api/test_remote_model_listing.ahk

; ==============================================================================
; MODULE: Remote Model Listing
; DESCRIPTION:
; A provider's model list, from the request that asks for it to the rows a page
; shows. Ids are checked at their exact bounds, an entry's name is split around
; its model, and each answer maps to the one state its caller reads. The listing
; request is held at the token exchange, so none leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_LRML_Repeat(Text, Times) {
	Result := ""
	loop Times
		Result .= Text
	return Result
}

_LRML_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : ",") . Item
	return Text
}

; One text per plan: "model+" for a listed row, "model-" for a known one, then
; the hint of the typed-id row.
_LRML_PlanText(Plan) {
	AssertEqual(2, Plan.Count, "a plan is its rows and its hint")
	Text := ""
	for Row in Plan["models"]
		Text .= Row["model"] . (Row["listed"] == true ? "+ " : "- ")
	return Text . "| " . Plan["typed_hint"]
}





; ============================
; ============================
; ======= 2/ Model ids =======
; ============================
; ============================

_LRML_Supported() {
	global LLM_AGENT_FORMAT
	for Fmt in ["openai", "anthropic", "gemini", LLM_AGENT_FORMAT]
		AssertEqual(true, LLM_ApiListingSupported(Fmt), Fmt . " lists its models")
	for Fmt in ["backboard", "decisions", ""]
		AssertEqual(false, LLM_ApiListingSupported(Fmt), "'" . Fmt . "' lists none")
}
Test("remote listing: only the chat formats list their models", _LRML_Supported)

_LRML_ValidIds() {
	global LLM_API_LISTING_MAX_ENTRIES
	Rows := [
		["m", true], ["org/model:4b", true], [_LRML_Repeat("x", 200), true], [_LRML_Repeat("x", 201), false],
		[_LRML_Repeat("é", 100), true], [_LRML_Repeat("é", 100) . "x", false],
		["", false], ["a b", false], ["a`tb", false], ["a`nb", false], ["a" . Chr(1), false], ["a" . Chr(0x7F), false],
		[5, false], [Map(), false]
	]
	for Row in Rows
		AssertEqual(Row[2], LLM_ApiListingValidId(Row[1]), "id " . A_Index . " of the table")
	AssertEqual(16, LLM_API_LISTING_MAX_ENTRIES, "a page asks at most sixteen entries")
}
Test("remote listing: an id is one word of at most 200 bytes", _LRML_ValidIds)

_LRML_Ids() {
	; [format, decoded answer, ids]
	Rows := [
		["openai", Map("data", [Map("id", "b"), Map("id", "C"), Map("id", "a"), Map("id", "b")]), "C,a,b"],
		["openai", Map("data", [Map("id", "models/x"), Map("name", "named"), Map("id", "own", "name", "other")]), "models/x,named,own"],
		["openai", Map("data", ["loose", Map(), Map("id", 5), Map("id", "a b"), Map("id", "kept")]), "kept"],
		["openai", Map("data", []), ""],
		["anthropic", Map("data", [Map("id", "claude")]), "claude"],
		["gemini", Map("models", [Map("name", "models/g-1"), Map("name", "tuned/g-22"), Map("name", 5), Map("name", "models/")]), "g-1,tuned/g-22"]
	]
	for Row in Rows {
		Result := LLM_ApiListingIds(Row[1], Row[2])
		AssertEqual(1, Result.Count)
		AssertEqual(Row[3], _LRML_Join(Result["ids"]), "listing " . A_Index)
	}
	for Row in [["decisions", Map("data", []), "unsupported"], ["openai", Map("models", []), "unreadable"], ["gemini", Map("data", []), "unreadable"],
			["openai", Map("data", "x"), "unreadable"], ["openai", 0, "unreadable"], ["openai", [], "unreadable"]] {
		Result := LLM_ApiListingIds(Row[1], Row[2])
		AssertEqual(1, Result.Count, "a refusal holds its reason alone")
		AssertEqual(Row[3], Result["reason"], "refusal " . A_Index)
	}
}
Test("remote listing: ids are sorted, unique and each valid on its own", _LRML_Ids)

_LRML_Bound() {
	Data := []
	loop 201
		Data.Push(Map("id", Format("m{:03}", A_Index)))
	Ids := LLM_ApiListingIds("openai", Map("data", Data))["ids"]
	AssertEqual(200, Ids.Length, "a listing keeps two hundred models")
	AssertEqual("m200", Ids[200], "the first of the sorted list")
	Data.Pop()
	AssertEqual(200, LLM_ApiListingIds("openai", Map("data", Data))["ids"].Length)
}
Test("remote listing: at most two hundred models are kept", _LRML_Bound)





; =================================
; =================================
; ======= 3/ Names and rows =======
; =================================
; =================================

_LRML_Names() {
	; [name, model, base, suffix]
	Rows := [
		["Groq/llama", "llama", "Groq", ""],
		["Groq/llama (2)", "llama", "Groq", " (2)"],
		["Groq/llama-mini", "llama", "Groq/llama-mini", ""],
		["Groq/llama(2)", "llama", "Groq/llama(2)", ""],
		["Groq/LLAMA", "llama", "Groq/LLAMA", ""],
		["Groq", "llama", "Groq", ""],
		["llama", "llama", "llama", ""],
		["/llama", "llama", "", ""],
		["Groq/", "", "Groq/", ""],
		["Groq/5", 5, "Groq/5", ""]
	]
	for Row in Rows {
		Parts := LLM_ApiListingNameParts(Row[1], Row[2])
		AssertEqual(2, Parts.Length)
		AssertEqual(Row[3], Parts[1], "the base of " . Row[1])
		AssertEqual(Row[4], Parts[2], "the suffix of " . Row[1])
	}
}
Test("remote listing: an automatic name is split around its model", _LRML_Names)

_LRML_Plans() {
	Known := Map("model", "own", "default_model", "usual", "extras", ["z", "B", "bad id", "own"], "format", "openai")
	Hint := "model_browser.hint_api_listing_"
	Fallback := "own- usual- B- z- | " . Hint
	; [view, listing, plan]
	Rows := [
		[Known, 0, Fallback . "unavailable"],
		[Known, Map("state", "pending"), Fallback . "pending"],
		[Known, Map("state", "failed", "reason", "refused"), Fallback . "refused"],
		[Known, Map("state", "failed", "reason", "unreadable"), Fallback . "unavailable"],
		[Known, Map("state", "failed"), Fallback . "unavailable"],
		[Known, Map(), Fallback . "unavailable"],
		[Known, Map("state", "listed", "ids", [], "reason", "refused"), Fallback . "unavailable"],
		[Known, Map("state", "listed", "ids", "abc"), Fallback . "unavailable"],
		[Known, Map("state", "listed"), Fallback . "unavailable"],
		[Known, Map("state", "failed", "ids", ["a"]), Fallback . "unavailable"],
		[Known, Map("state", "listed", "ids", ["a"]), "own- a+ | "],
		[Known, Map("state", "listed", "ids", ["a", "own", "a"]), "a+ own+ | "],
		[Map("model", 5), Map("state", "listed", "ids", ["a"]), "a+ | "],
		[Map(), Map("state", "listed", "ids", ["a"]), "a+ | "],
		[Map(), 0, "| " . Hint . "unavailable"],
		[Map("extras", ["x`ny"]), 0, "| " . Hint . "unavailable"],
		[Map("model", "jev", "default_model", "usual", "format", "decisions"), Map("state", "listed", "ids", ["a"]), "jev- | "]
	]
	for Row in Rows
		AssertEqual(Row[3], _LRML_PlanText(LLM_ApiListingPlan(Row[1], Row[2])), "plan " . A_Index)
}
Test("remote listing: a page shows the listed models, or the known ones and why", _LRML_Plans)





; =======================================
; =======================================
; ======= 4/ Asking and answering =======
; =======================================
; =======================================

; Runs Body(Heard, Posts) with a provider whose key exchange holds its listing,
; also published as the compatible provider, and private auxiliary owners.
_LRML_Run(Body) {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		global LLM_API_PROVIDERS, LTE_PROVIDER, LLM_REMOTE_READY_PING_DEADLINE_MS, _LLM_AuxOwners
		SavedBudget := LLM_REMOTE_READY_PING_DEADLINE_MS, SavedOwners := _LLM_AuxOwners
		try {
			LLM_API_PROVIDERS := Map(LTE_PROVIDER, LLM_API_PROVIDERS[LTE_PROVIDER], "openai_compat", LLM_API_PROVIDERS[LTE_PROVIDER],
				"decide", Map("Format", "decisions", "BaseUrl", "https://decide.invalid/x"))
			LLM_REMOTE_READY_PING_DEADLINE_MS := 60000
			_LLM_AuxOwners := Map()
			Body(Posts, Lines)
		} finally {
			Left := []
			for Kind, Owner in _LLM_AuxOwners
				Left.Push(Owner)
			for Owner in Left
				_LLM_AuxRetireOwner(Owner, false)
			_LLM_AuxOwners := SavedOwners
			LLM_REMOTE_READY_PING_DEADLINE_MS := SavedBudget
		}
	}
}

_LRML_AssertState(Heard, Index, State, Reason, Message) {
	AssertEqual(Index, Heard.Length, Message . ": the page hears once")
	AssertEqual(2, Heard[Index].Count, Message)
	AssertEqual(State, Heard[Index]["state"], Message)
	AssertEqual(Reason, Heard[Index]["reason"], Message)
}

_LRML_Raise(*) {
	throw Error("the page failed")
}

_LRML_CountRaised(Lines) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, "Callback 'on_listing' raised: the page failed", true) > 0
	return Count
}

_LRML_Asks(Posts, Lines) {
	Heard := []
	OnDone := (State) => Heard.Push(State)
	Entry := _LTE_Entry()
	Owner := LLM_RemoteListModels_Async(Entry, OnDone)
	AssertEqual("api_listing:token-entry", Owner["kind"], "each entry has its own listing")
	AssertEqual("token-entry", Owner["identity"])
	AssertEqual("api", Owner["backend"])
	AssertEqual(Entry["BaseUrl"], Owner["endpoint"])
	AssertEqual(true, Owner["listing"], "the whole answer is asked for")
	AssertTrue(LLM_AuxIsCurrent(Owner))
	_LTE_Pump()
	AssertEqual(1, Posts.Length)
	AssertEqual(0, Heard.Length, "nothing is told before an answer")
	_LTE_Answer(Posts[1], "", 503)
	_LRML_AssertState(Heard, 1, "failed", "unavailable", "a listing without an answer")

	Unsaved := LLM_RemoteListModels_Async(Map("Token", "other-key"), OnDone)
	AssertEqual("api_listing:", Unsaved["kind"], "an entry without an id, of the compatible provider")
	AssertEqual("", Unsaved["identity"])
	AssertEqual("", Unsaved["endpoint"])
	AssertTrue(LLM_AuxIsCurrent(Unsaved), "is asked all the same")
	AssertEqual(1, Heard.Length)
}
Test("remote listing: an entry's listing is asked for that entry alone", _LRML_Run.Bind(_LRML_Asks))

_LRML_Unsupported(Posts, Lines) {
	Heard := []
	Owner := LLM_RemoteListModels_Async(Map("Id", "d", "Provider", "decide", "Token", "k"), (State) => Heard.Push(State))
	_LRML_AssertState(Heard, 1, "failed", "unsupported", "a provider that lists no model")
	AssertFalse(LLM_AuxIsCurrent(Owner), "its owner is finished at once")
	LLM_RemoteListModels_Async(Map("Id", "d", "Provider", "decide", "Token", "k"), _LRML_Raise)
	AssertEqual(1, _LRML_CountRaised(Lines), "a page that fails is logged by its callback")
	_LTE_Pump()
	AssertEqual(0, Posts.Length, "nothing is asked")
}
Test("remote listing: a provider that lists no model is answered at once", _LRML_Run.Bind(_LRML_Unsupported))

_LRML_Answers(Posts, Lines) {
	Good := '{"data":[{"id":"b"},{"id":"a"}]}'
	; [answer, reason, status in the log]
	Rows := [
		[false, "unavailable"], [Map("status", 199, "body", Good), "refused"], [Map("status", 300, "body", Good), "refused"],
		[Map("status", 401, "body", Good), "refused"], [Map("status", "200", "body", Good), "refused"], [Map("body", Good), "refused"],
		[Map("status", 200, "body", "<html>"), "unreadable"], [Map("status", 200, "body", '{"error":{}}'), "unreadable"], [Map("status", 200), "unreadable"]
	]
	for Row in Rows {
		Heard := []
		_LLMRemote_ListingDone("openai", "p" . A_Index, (State) => Heard.Push(State), Row[1])
		_LRML_AssertState(Heard, 1, "failed", Row[2], "answer " . A_Index)
	}
	Unstated := 0
	for Line in Lines
		Unstated += InStr(Line, "refused (provider=p6, status=0)", true) > 0
	AssertEqual(1, Unstated, "an answer without a status is logged as status 0")
	for Status in [200, 299] {
		Heard := []
		_LLMRemote_ListingDone("openai", "p", (State) => Heard.Push(State), Map("status", Status, "body", Good))
		AssertEqual(1, Heard.Length)
		AssertEqual(2, Heard[1].Count)
		AssertEqual("listed", Heard[1]["state"], "an answer with status " . Status)
		AssertEqual("a,b", _LRML_Join(Heard[1]["ids"]))
	}
}
Test("remote listing: each answer maps to the one state its page shows", _LRML_Run.Bind(_LRML_Answers))

_LRML_FailingPage(Answer, Posts, Lines) {
	_LLMRemote_ListingDone("openai", "p", _LRML_Raise, Answer)
	AssertEqual(1, _LRML_CountRaised(Lines), "a page that fails is logged by its callback")
}
for _LRML_Name, _LRML_Answer in Map("no", false, "a refused", Map("status", 401), "an unreadable", Map("status", 200, "body", "x"),
		"a good", Map("status", 200, "body", '{"data":[]}'))
	Test("remote listing: a page that fails on " . _LRML_Name . " answer is logged", _LRML_Run.Bind(_LRML_FailingPage.Bind(_LRML_Answer)))
