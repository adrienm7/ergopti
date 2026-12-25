; tests/unit/ai/ui_mutation/test_api_entries_model.ahk

; ==============================================================================
; MODULE: API Entry Mutation Tests: names, identity and candidates
; DESCRIPTION:
; Pins the pure rules of ai/ui/menu/api_entries.ahk: the automatic names, the
; resolved entry, the identity checks, and the detached candidate changes of a
; selection, a creation, an edit and a removal. A refusal must leave the
; candidate as it was.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include api_entries_support.ahk





; ========================
; ========================
; ======= 1/ Names =======
; ========================
; ========================

_APIENT_HostRules() {
	AssertEqual("", _LLM_ApiEntryHost(5), "a number is no URL")
	AssertEqual("", _LLM_ApiEntryHost(Map()), "an object is no URL")
	AssertEqual("a.b:81", _LLM_ApiEntryHost(" `t`r`nhttps://A.B:81/v1`n`r`t "), "blank characters around the URL")
	AssertEqual("h", _LLM_ApiEntryHost("a1+.-Z://h/x"), "every scheme character")
	AssertEqual("h", _LLM_ApiEntryHost("Z://h/x"), "an upper-case scheme of one letter")
	AssertEqual("1http:", _LLM_ApiEntryHost("1http://h/x"), "a scheme starts with a letter")
	AssertEqual("h.example", _LLM_ApiEntryHost("https://user:pass@h.example#frag"), "credentials and fragment are dropped")
	AssertEqual("h.example", _LLM_ApiEntryHost("https://h.example/a@b"), "an @ in the path is no credential")
	AssertEqual("h.example", _LLM_ApiEntryHost("https://h.example?a@b"), "an @ in the query is no credential")
	AssertEqual("h.example", _LLM_ApiEntryHost("https://h.example#a@b"), "an @ in the fragment is no credential")
	AssertEqual("h.example", _LLM_ApiEntryHost("h.example/https://other"), "only a leading scheme is removed")
}
Test("api_entries mutation: the host of a base URL", _APIENT_HostRules)

_APIENT_Resolved(Provider, Model, Url) {
	return Map("provider", Provider, "model", Model, "base_url", Url)
}

_APIENT_NameRules() {
	Names := _LLM_ApiEntryNames([
		_APIENT_Resolved("p", "same", ""), _APIENT_Resolved("p", "same", ""), _APIENT_Resolved("p", "same", ""),
		_APIENT_Resolved("p", "one", "https://h"),
		_APIENT_Resolved("q", "two", "https://A"), _APIENT_Resolved("q", "two", "https://b"),
		_APIENT_Resolved("q", "two", "https://a/v1"), _APIENT_Resolved("q", "two", "https://a/v2")])
	Expected := ["p/same", "p/same (2)", "p/same (3)", "p/one", "q/two (a)", "q/two (b)", "q/two (a, 2)", "q/two (a, 3)"]
	AssertEqual(Expected.Length, Names.Length)
	for Index, Name in Expected
		AssertEqual(Name, Names[Index], "name " . Index)
	AssertEqual(0, _LLM_ApiEntryNames([]).Length)
	; "xy" at "z" and "x" at "yz" are two names, though they read alike joined.
	Joined := _LLM_ApiEntryNames([_APIENT_Resolved("q", "x", "yz"), _APIENT_Resolved("q", "x", "o"),
		_APIENT_Resolved("q", "xy", "z"), _APIENT_Resolved("q", "xy", "o")])
	AssertEqual("q/x (yz)", Joined[1])
	AssertEqual("q/xy (z)", Joined[3])
}
Test("api_entries mutation: shared names read apart by host, then by order", _APIENT_NameRules)

_APIENT_AssertResolved(Entry, Provider, Model, Url, Why) {
	Resolved := _LLM_Menu_ResolveApiEntry(Entry)
	AssertEqual(3, Resolved.Count, Why)
	AssertEqual(Provider, Resolved["provider"], Why)
	AssertEqual(Model, Resolved["model"], Why)
	AssertEqual(Url, Resolved["base_url"], Why)
}

_APIENT_ResolveRules() {
	Providers := _APIENT_Providers()
	Providers["bare"] := Map()
	Providers["broken"] := "not a descriptor"
	_APIENT_WithProviders(Providers, _Body)
	_APIENT_WithProviders("no catalogue", _NoCatalogue)
	_Body() {
		_APIENT_AssertResolved(Map("Provider", "chatty", "Model", "m", "BaseUrl", "u"), "chatty", "m", "u", "own fields win")
		_APIENT_AssertResolved(Map("Provider", "chatty", "Model", "", "BaseUrl", ""), "chatty", "chat-default",
			"https://chatty.invalid/v1", "empty fields take the provider's")
		_APIENT_AssertResolved(Map("Provider", "chatty"), "chatty", "chat-default", "https://chatty.invalid/v1", "absent fields too")
		_APIENT_AssertResolved(Map("Provider", "chatty", "Model", "m"), "chatty", "m", "https://chatty.invalid/v1", "only the URL")
		_APIENT_AssertResolved(Map("Provider", "chatty", "BaseUrl", "u"), "chatty", "chat-default", "u", "only the model")
		_APIENT_AssertResolved(Map("Provider", "bare"), "bare", "", "", "a descriptor without defaults")
		_APIENT_AssertResolved(Map("Provider", "broken"), "broken", "", "", "a descriptor that is no Map")
		_APIENT_AssertResolved(Map("Provider", "gone"), "gone", "", "", "an unlisted provider")
		_APIENT_AssertResolved(Map(), "", "", "", "an entry without a provider")
	}
	_NoCatalogue() {
		_APIENT_AssertResolved(Map("Provider", "chatty"), "chatty", "", "", "no catalogue at all")
	}
}
Test("api_entries mutation: an entry resolves to what its requests use", _APIENT_ResolveRules)

_APIENT_NameList() {
	_APIENT_WithProviders(_APIENT_Providers(), _Body)
	_Body() {
		Names := _LLM_Menu_ApiEntryNameList([Map("Provider", "chatty", "Name", "typed"), _APIENT_Entry("a", "judge")])
		AssertEqual(2, Names.Length)
		AssertEqual("chatty/chat-default", Names[1])
		AssertEqual("judge/model-a", Names[2])
		AssertEqual(0, _LLM_Menu_ApiEntryNameList("no list").Length)
		AssertEqual(0, _LLM_Menu_ApiEntryNameList(Map("a", _APIENT_Entry("a"))).Length, "a Map is no list")
	}
}
Test("api_entries mutation: the name list follows the entries", _APIENT_NameList)

_APIENT_EntryGet() {
	AssertEqual("v", _LLM_MenuApiEntryGet(Map("K", "v"), "K", "d"))
	AssertEqual(0, _LLM_MenuApiEntryGet(Map("K", 0), "K", "d"), "a false value is a value")
	AssertEqual("d", _LLM_MenuApiEntryGet(Map("K", "v"), "Other", "d"))
	AssertEqual("", _LLM_MenuApiEntryGet(Map(), "K"), "the default is empty")
	AssertEqual("v", _LLM_MenuApiEntryGet({K: "v"}, "K", "d"), "an object entry")
	AssertEqual("d", _LLM_MenuApiEntryGet({K: "v"}, "Other", "d"))
	AssertEqual("", _LLM_MenuApiEntryGet({}, "K"))
}
Test("api_entries mutation: reading one entry field", _APIENT_EntryGet)





; ===========================================
; ===========================================
; ======= 2/ Identity and selection =========
; ===========================================
; ===========================================

_APIENT_IdRules() {
	A := _APIENT_Entry("a"), B := _APIENT_Entry("b")
	AssertEqual(1, _LLM_Menu_ApiEntryIdCount([A, B], "a"))
	AssertEqual(2, _LLM_Menu_ApiEntryIdCount([A, B, A], "a"))
	AssertEqual(0, _LLM_Menu_ApiEntryIdCount([A, B], "A"), "ids are case-sensitive")
	AssertEqual(0, _LLM_Menu_ApiEntryIdCount([Map("Id", "")], ""), "an empty id identifies nothing")
	AssertEqual(0, _LLM_Menu_ApiEntryIdCount([Map("Id", 5)], 5), "a number identifies nothing")
	AssertEqual(0, _LLM_Menu_ApiEntryIdCount("no list", "a"))
	AssertEqual(0, _LLM_Menu_ApiEntryIdCount(Map("x", A), "a"), "a Map is no list")

	AssertEqual(true, _LLM_Menu_ApiEntryIdsAreUnique([]))
	AssertEqual(true, _LLM_Menu_ApiEntryIdsAreUnique([A, B, _APIENT_Entry("A")]))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique([A, B, A]))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique([A, Map("Id", "")]))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique([A, Map("Id", " `t")]), "a blank id is empty")
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique([A, Map("Id", 5)]))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique([A, Map()]))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique("no list"))
	AssertEqual(false, _LLM_Menu_ApiEntryIdsAreUnique(Map()))
}
Test("api_entries mutation: entry ids are counted and unique", _APIENT_IdRules)

_APIENT_SelectCandidate() {
	A := _APIENT_Entry("a"), B := _APIENT_Entry("b")
	Candidate := Map("api_entries", [A, B], "api_entry_id", "a")
	AssertEqual(true, _LLM_Menu_SelectApiEntryCandidate(Candidate, "b"))
	AssertEqual("b", Candidate["api_entry_id"])
	AssertEqual(false, _LLM_Menu_SelectApiEntryCandidate(Candidate, "c"), "an absent id")
	AssertEqual("b", Candidate["api_entry_id"], "a refusal keeps the selection")
	AssertEqual(false, _LLM_Menu_SelectApiEntryCandidate("no Map", "a"))
	NoList := Map("api_entry_id", "a")
	AssertEqual(false, _LLM_Menu_SelectApiEntryCandidate(NoList, "b"))
	AssertEqual("a", NoList["api_entry_id"])
	AssertEqual(false, _LLM_Menu_SelectApiEntryCandidate(Map("api_entries", "text"), "a"))
	Twins := Map("api_entries", [A, B, B], "api_entry_id", "b")
	AssertEqual(false, _LLM_Menu_SelectApiEntryCandidate(Twins, "a"), "twins elsewhere refuse the whole list")
	AssertEqual("b", Twins["api_entry_id"])
}
Test("api_entries mutation: a selection needs one entry of one list", _APIENT_SelectCandidate)

_APIENT_SelectRefusesNoId() {
	for Entry in [Map(), Map("Id", ""), Map("Id", 5), {}]
		_APIENT_AssertSelectIgnored(Entry)
}
_APIENT_AssertSelectIgnored(Entry) {
	Lines := _APIENT_Lines(() => AssertEqual(false, _LLM_Menu_SelectApiEntry(Entry)))
	AssertEqual(0, Lines.Length, "an entry without an id opens no transaction")
}
Test("api_entries mutation: selecting an entry without an id does nothing", _APIENT_SelectRefusesNoId)

_APIENT_SelectCommits() {
	global _LLM_Menu
	World := _LSP_World()
	try {
		Shown := []
		Lines := _APIENT_Lines(() => Shown := _APIENT_Notices(() =>
			AssertEqual(false, _LLM_Menu_SelectApiEntry(Map("Id", "absent")))))
		_APIENT_AssertLine(Lines, "ERROR", "Could not persist the active LLM API entry: candidate construction was refused.")
		AssertEqual(1, Shown.Length)
		World.AssertUnchanged()

		_APIENT_Lines(() => AssertEqual(true, _LLM_Menu_SelectApiEntry(_LLM_Menu["api_entries"][1])))
		AssertEqual("native-first", _LLM_Menu["api_entry_id"])
		AssertEqual("native-first", TOML_ParseFreshFileTyped(World.ConfigPath)["llm"]["api_entry_id"])
		AssertEqual(World.ApiImage, FSReadUtf8Exact(World.ApiPath), "a selection leaves the entries file alone")
	} finally World.Restore()
}
Test("api_entries mutation: a selection is saved, then published", _APIENT_SelectCommits)





; ===========================================
; ===========================================
; ======= 3/ Creation, edit, removal ========
; ===========================================
; ===========================================

_APIENT_TakesActive() {
	_APIENT_WithProviders(_APIENT_Providers(), _Body)
	_Body() {
		Entries := [_APIENT_Entry("a"), _APIENT_Entry("j", "judge")]
		Judge := _APIENT_Entry("j", "judge")
		Active := (Id) => Map("api_entries", Entries, "api_entry_id", Id)
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Active("a"), _APIENT_Entry("n"), ""), "a chat entry always does")
		AssertEqual(false, _LLM_Menu_ApiEntryTakesActive(Active("a"), Judge, ""), "a decisions entry leaves another active")
		AssertEqual(false, _LLM_Menu_ApiEntryTakesActive(Active("a"), Judge, "j"), "editing it as well")
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Active("j"), Judge, "j"), "editing the active one keeps it")
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Active(""), Judge, "j"), "nothing was active")
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Map("api_entries", Entries), Judge, "j"), "no active key")
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Active(5), Judge, "j"), "an active id that is no text")
		AssertEqual(true, _LLM_Menu_ApiEntryTakesActive(Active("gone"), Judge, "j"), "the active entry no longer exists")
	}
}
Test("api_entries mutation: which saved entry becomes the active one", _APIENT_TakesActive)

_APIENT_UpsertRefusals() {
	_APIENT_WithProviders(_APIENT_Providers(), _Body)
	_Body() {
		New := _APIENT_Entry("n")
		AssertEqual(false, _LLM_Menu_UpsertApiEntryCandidate("no Map", New, ""))
		AssertEqual(false, _LLM_Menu_UpsertApiEntryCandidate(Map(), New, ""))
		AssertEqual(false, _LLM_Menu_UpsertApiEntryCandidate(Map("api_entries", "text"), New, ""))
		Refuse := (Entries, Entry, EditId, Why) => _APIENT_AssertUpsertRefused(Entries, Entry, EditId, Why)
		A := _APIENT_Entry("a"), B := _APIENT_Entry("b")
		Refuse([A, B, B], New, "", "twins in the list")
		Refuse([A, B, B], _APIENT_Entry("a"), "a", "twins beside the edited entry")
		Refuse([A, B], Map("Id", "n"), "", "a missing field")
		Refuse([A, B], _APIENT_Entry(" "), "", "a blank id")
		Refuse([A, B], _APIENT_Entry("a"), "", "a creation reusing an id")
		Refuse([A, B], _APIENT_Entry("c"), "c", "an edit of an absent entry")
		Refuse([A, B], _APIENT_Entry("b"), "a", "an edit taking another entry's id")
	}
}
_APIENT_AssertUpsertRefused(Entries, Entry, EditId, Why) {
	Candidate := Map("api_entries", Entries, "api_entry_id", "b")
	Before := Entries.Clone()
	AssertEqual(false, _LLM_Menu_UpsertApiEntryCandidate(Candidate, Entry, EditId), Why)
	AssertEqual("b", Candidate["api_entry_id"], Why)
	AssertTrue(Candidate["api_entries"] == Entries, Why)
	AssertEqual(Before.Length, Entries.Length, Why)
	for Index, Kept in Before
		AssertTrue(Entries[Index] == Kept, Why . ": entry " . Index)
}
Test("api_entries mutation: a refused creation or edit changes nothing", _APIENT_UpsertRefusals)

_APIENT_Upserts() {
	_APIENT_WithProviders(_APIENT_Providers(), _Body)
	_Body() {
		Fresh := () => Map("api_entries", [_APIENT_Entry("a"), _APIENT_Entry("b"), _APIENT_Entry("j", "judge")], "api_entry_id", "a")

		Created := Fresh(), New := _APIENT_Entry("n")
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(Created, New, ""))
		AssertEqual("a,b,j,n", _APIENT_Ids(Created["api_entries"]))
		AssertEqual("n", Created["api_entry_id"], "a chat entry becomes the active one")
		New["Model"] := "changed later"
		AssertEqual("model-n", Created["api_entries"][4]["Model"], "the candidate holds its own copy")

		Judged := Fresh()
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(Judged, _APIENT_Entry("n", "judge"), ""))
		AssertEqual("a,b,j,n", _APIENT_Ids(Judged["api_entries"]))
		AssertEqual("a", Judged["api_entry_id"], "a decisions entry does not")

		Edited := Fresh(), Replacement := _APIENT_Entry("b", "chatty", "other")
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(Edited, Replacement, "b"))
		AssertEqual("a,b,j", _APIENT_Ids(Edited["api_entries"]))
		AssertEqual("other", Edited["api_entries"][2]["Model"])
		AssertEqual("model-a", Edited["api_entries"][1]["Model"], "its neighbours are kept")
		AssertEqual("b", Edited["api_entry_id"])
		Replacement["Model"] := "changed later"
		AssertEqual("other", Edited["api_entries"][2]["Model"], "an edit stores its own copy")

		Renamed := Fresh()
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(Renamed, _APIENT_Entry("c"), "b"), "an edit may take a free id")
		AssertEqual("a,c,j", _APIENT_Ids(Renamed["api_entries"]))
		AssertEqual("c", Renamed["api_entry_id"])

		Kept := Fresh()
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(Kept, _APIENT_Entry("j", "judge", "other"), "j"))
		AssertEqual("other", Kept["api_entries"][3]["Model"])
		AssertEqual("a", Kept["api_entry_id"], "editing a decisions entry leaves the active one")
	}
}
Test("api_entries mutation: a creation appends and an edit replaces in place", _APIENT_Upserts)

_APIENT_Removals() {
	A := _APIENT_Entry("a"), B := _APIENT_Entry("b"), C := _APIENT_Entry("c")
	AssertEqual(false, _LLM_Menu_RemoveApiEntryCandidate("no Map", "a"))
	AssertEqual(false, _LLM_Menu_RemoveApiEntryCandidate(Map(), "a"))
	AssertEqual(false, _LLM_Menu_RemoveApiEntryCandidate(Map("api_entries", "text"), "a"))
	for Entries in [[A, B], [A, B, B]] {
		Refused := Map("api_entries", Entries, "api_entry_id", "b")
		AssertEqual(false, _LLM_Menu_RemoveApiEntryCandidate(Refused, A_Index == 1 ? "z" : "a"))
		AssertTrue(Refused["api_entries"] == Entries)
		AssertEqual(A_Index + 1, Entries.Length)
		AssertEqual("b", Refused["api_entry_id"])
	}

	Candidate := Map("api_entries", [A, B, C], "api_entry_id", "b")
	AssertEqual(true, _LLM_Menu_RemoveApiEntryCandidate(Candidate, "b"))
	AssertEqual("a,c", _APIENT_Ids(Candidate["api_entries"]))
	AssertEqual("a", Candidate["api_entry_id"], "the first entry left becomes the active one")
	AssertEqual(true, _LLM_Menu_RemoveApiEntryCandidate(Candidate, "a"))
	AssertEqual("c", _APIENT_Ids(Candidate["api_entries"]))
	AssertEqual("c", Candidate["api_entry_id"])
	AssertEqual(true, _LLM_Menu_RemoveApiEntryCandidate(Candidate, "c"))
	AssertEqual(0, Candidate["api_entries"].Length)
	AssertEqual("", Candidate["api_entry_id"], "nothing is left to activate")
}
Test("api_entries mutation: a removal drops one entry and activates the first left", _APIENT_Removals)

_APIENT_ThinkingModels() {
	for Model in ["-r1", "deepseek-R1", "thinking", "Kimi-Thinking", "reasoning", "phi-REASONING-plus"]
		AssertEqual(true, _LLM_Menu_IsThinkingModel(Model), Model)
	for Model in ["", "gpt-4o", "r1", "think", "reason"]
		AssertEqual(false, _LLM_Menu_IsThinkingModel(Model), "<" . Model . ">")
}
Test("api_entries mutation: thinking models are told by their name", _APIENT_ThinkingModels)

_APIENT_NewIds() {
	Before := A_TickCount
	First := _LLM_Menu_NewApiId(), Second := _LLM_Menu_NewApiId()
	AssertTrue(RegExMatch(First, "^api_(\d+)_(\d+)$", &One) > 0, First)
	AssertTrue(RegExMatch(Second, "^api_(\d+)_(\d+)$", &Two) > 0, Second)
	AssertTrue(Integer(One[1]) >= Before && Integer(One[1]) <= A_TickCount, "the id carries the clock")
	AssertEqual(Integer(One[2]) + 1, Integer(Two[2]), "two ids of one tick differ by their sequence")
	AssertTrue(Integer(One[2]) > 0)
}
Test("api_entries mutation: new entry ids never repeat", _APIENT_NewIds)





; =======================================
; =======================================
; ======= 4/ Provider choices ===========
; =======================================
; =======================================

_APIENT_Choices() {
	Providers := Map("a", Map("Label", "Alpha"), "b", Map("Label", "Beta"), "c", Map("Label", "Gamma"))
	AssertEqual("c (Gamma), a (Alpha)", _LLM_Menu_BuildApiProviderChoices(Providers, ["c", "a"]))
	AssertEqual("a (Alpha), b (Beta), c (Gamma)", _LLM_Menu_BuildApiProviderChoices(Providers), "without an order, the Map's own")
	AssertEqual("", _LLM_Menu_BuildApiProviderChoices(Providers, []))
	AssertEqual("", _LLM_Menu_BuildApiProviderChoices(Map()))
	_APIENT_AssertThrows("Error", "API provider order names a provider the catalogue lacks: z",
		() => _LLM_Menu_BuildApiProviderChoices(Providers, ["a", "z"]))
	for Broken in ["text", Map("Other", 1), Map("Label", 5)] {
		Providers["b"] := Broken
		_APIENT_AssertThrows("Error", "API provider catalogue published an invalid menu descriptor: b",
			() => _LLM_Menu_BuildApiProviderChoices(Providers))
	}
}
Test("api_entries mutation: the provider prompt lists the catalogue", _APIENT_Choices)

_APIENT_AskTest() {
	Asked := []
	Answer := (Reply) => (Text, Title, Options) => (Asked.Push([Text, Title, Options]), Reply)
	try {
		TestMsgBoxResponder(Answer("Yes"))
		AssertEqual(true, _LLM_Menu_AskTestNewApiEntry())
		TestMsgBoxResponder(Answer("No"))
		AssertEqual(false, _LLM_Menu_AskTestNewApiEntry())
		TestMsgBoxResponder((*) => _APIENT_Raise("no desktop"))
		AssertEqual(false, _LLM_Menu_AskTestNewApiEntry(), "a failing question reads as No")
	} finally TestMsgBoxResponder("")
	AssertEqual(2, Asked.Length)
	AssertEqual(t("menu.llm.api_test_entry"), Asked[1][1])
	AssertEqual(WindowTitle(t("menu.llm.api_window_title")), Asked[1][2])
	AssertEqual("YesNo Icon?", Asked[1][3])
}
_APIENT_Raise(Message) {
	throw Error(Message)
}
Test("api_entries mutation: the offer to test a new entry", _APIENT_AskTest)
