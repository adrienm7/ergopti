; tests/unit/ai/ui_mutation/test_api3_entries.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: Entry Resolution
; DESCRIPTION:
; Which saved API entry serves a local server, how two entry lists compare, and
; the detached entries and views handed out for one captured source.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Choosing An Entry =======
; ====================================
; ====================================

_API3_Entry(Id, Provider := "lmstudio", BaseUrl := "http://127.0.0.1:1234/v1", Token := "Key", Model := "model-a") {
	return Map("Id", Id, "Name", "Name " . Id, "Provider", Provider, "BaseUrl", BaseUrl, "Token", Token, "Model", Model)
}

; A captured source holding these entries, in the shape a receipt's record has.
_API3_HeldEntries(Entries, ActiveId := "") {
	return Map("entries", Entries, "active_id", ActiveId,
		"providers", Map("openai", Map("Label", "OpenAI"), "openai_compat", Map("Label", "Compatible"), "lmstudio", Map("Label", "LM Studio")),
		"servers", Map("lmstudio", Map("id", "lmstudio", "label", "LM Studio", "base_url", "http://127.0.0.1:1234/v1",
			"auth", "optional", "address_default", "lmstudio")))
}

_API3_ChosenId(Entries, ActiveId, ProviderId) {
	Entry := LLM_Menu_ApiPrivateSourceOwner()._EntryFrom(_API3_HeldEntries(Entries, ActiveId), ProviderId)
	return Entry is Map ? Entry["Id"] : Entry
}

_API3_ChooseCatalogueEntry() {
	Exact := _API3_Entry("exact"), ExactTwo := _API3_Entry("exact-two")
	Alias := _API3_Entry("alias", "openai"), AliasTwo := _API3_Entry("alias-two", "openai_compat", "http://localhost:1234/v1/")
	Remote := _API3_Entry("remote", "openai", "https://api.invalid/v1")
	AssertEqual("exact", _API3_ChosenId([Exact, ExactTwo], "", "lmstudio"), "the first entry of the provider serves")
	AssertEqual("exact-two", _API3_ChosenId([Exact, ExactTwo], "exact-two", "lmstudio"), "the active one goes first")
	AssertEqual("exact", _API3_ChosenId([Alias, Exact], "alias", "lmstudio"), "the provider's own entry goes before an active alias")
	AssertEqual("alias", _API3_ChosenId([Remote, Alias, AliasTwo], "", "lmstudio"), "an alias at the server's address serves alone")
	AssertEqual("alias-two", _API3_ChosenId([Alias, AliasTwo], "alias-two", "lmstudio"), "the active alias goes first")
	AssertEqual("alias", _API3_ChosenId([Alias, AliasTwo], "ALIAS-TWO", "lmstudio"), "an id is compared with its case")
	AssertEqual(false, _API3_ChosenId([Remote], "remote", "lmstudio"), "an entry elsewhere never serves")
	AssertEqual(false, _API3_ChosenId([], "", "lmstudio"))
}
Test("api3 entries: a catalogue server takes its own entry, then an alias, active first", _API3_ChooseCatalogueEntry)

_API3_ChooseConfiguredEntry() {
	Other := _API3_Entry("other", "openai", "http://127.0.0.1:9000/v1")
	for Provider in ["openai", "openai_compat"]
		AssertEqual("mine", _API3_ChosenId([Other, _API3_Entry("mine", Provider, "http://127.0.0.1:9001/v1")], "other", "configured:mine"),
			"the named entry serves, whichever is active: " . Provider)
	AssertEqual(false, _API3_ChosenId([_API3_Entry("Mine", "openai")], "", "configured:mine"), "an id is compared with its case")
	AssertEqual(false, _API3_ChosenId([Other], "", "configured:"), "an empty id names no entry")
	AssertEqual(false, _API3_ChosenId([_API3_Entry("mine", "lmstudio")], "", "configured:mine"), "only a generic provider is a configured endpoint")
	AssertEqual(false, _API3_ChosenId([_API3_Entry("mine", "openai", "https://api.invalid/v1")], "", "configured:mine"), "a remote endpoint is no local server")
	Held := _API3_HeldEntries([_API3_Entry("mine", "openai")])
	Held["providers"].Delete("openai")
	AssertEqual(false, LLM_Menu_ApiPrivateSourceOwner()._EntryFrom(Held, "configured:mine"), "a provider the catalogue lost serves nothing")
}
Test("api3 entries: a configured endpoint is one generic loopback entry", _API3_ChooseConfiguredEntry)

_API3_AllowedViews() {
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	Held := _API3_HeldEntries([_API3_Entry("mine", "openai", "http://127.0.0.1:9001/v1")])
	AssertEqual(true, Owner._ViewAllowed(Held, "lmstudio"), "a catalogue server needs no entry")
	AssertEqual(true, Owner._ViewAllowed(Held, "configured:mine"))
	AssertEqual(false, Owner._ViewAllowed(Held, "configured:gone"), "a configured view needs its entry")
	AssertEqual(false, Owner._ViewAllowed(Held, "openai"), "a cloud provider is no local server")
	AssertEqual(false, Owner._ViewAllowed(Held, "CONFIGURED:mine"), "the prefix is exact")
	; An alias of the server's address does not make an unknown name a view.
	Held["entries"][1]["BaseUrl"] := "http://127.0.0.1:1234/v1"
	AssertEqual(false, Owner._ViewAllowed(Held, "unknown"))
}
Test("api3 entries: a view is a catalogue server or a configured endpoint", _API3_AllowedViews)





; ====================================
; ====================================
; ======= 2/ Comparing Entries =======
; ====================================
; ====================================

_API3_CompareEntries() {
	Owner := LLM_Menu_ApiPrivateSourceOwner()
	Pair := () => [_API3_Entry("a"), _API3_Entry("b")]
	AssertEqual(true, Owner._EntriesEqual([], []), "two empty lists are equal")
	AssertEqual(true, Owner._EntriesEqual(Pair(), Pair()))
	AssertEqual(false, Owner._EntriesEqual("text", []))
	AssertEqual(false, Owner._EntriesEqual([], 0))
	AssertEqual(false, Owner._EntriesEqual(Pair(), [_API3_Entry("a")]), "a longer first list differs")
	AssertEqual(false, Owner._EntriesEqual([_API3_Entry("a")], Pair()), "a longer second list differs")
	AssertEqual(false, Owner._EntriesEqual(Pair(), [_API3_Entry("b"), _API3_Entry("a")]), "the order counts")
	AssertEqual(false, Owner._EntriesEqual([_API3_Entry("a"), _API3_Entry("a")], [_API3_Entry("a"), _API3_Entry("a")]), "a repeated id has no identity")
	for Index in [1, 2] {
		for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"] {
			for Change in [(Text) => Text . "x", StrUpper] {
				Left := Pair(), Right := Pair()
				Right[Index][Field] := Change.Call(Right[Index][Field])
				AssertEqual(false, Owner._EntriesEqual(Left, Right), Field . " of entry " . Index . " differs")
				AssertEqual(false, Owner._EntriesEqual(Right, Left), Field . " of entry " . Index . " differs, swapped")
			}
		}
		for Side in [1, 2] {
			Lists := [Pair(), Pair()]
			Lists[Side][Index]["Future"] := "x"
			AssertEqual(false, Owner._EntriesEqual(Lists[1], Lists[2]), "an unknown field is never compared away")
			Lists := [Pair(), Pair()]
			Lists[Side][Index].Delete("Token")
			AssertEqual(false, Owner._EntriesEqual(Lists[1], Lists[2]), "a missing field is refused")
		}
	}
}
Test("api3 entries: two lists are equal field for field and in order", _API3_CompareEntries)





; ========================================
; ========================================
; ======= 3/ Entries Of One Source =======
; ========================================
; ========================================

_API3_EntryRefusals(World) {
	Owner := World.Owner
	Outside := "The requested local server is outside the native catalogue."
	Receipt := World.Capture()
	for Wrong in ["unknown", "", 5, Map()] {
		_LSER_ExpectedRefusal(ObjBindMethod(Owner, "Entry", Wrong), "ValueError", Outside)
		_LSER_ExpectedRefusal(ObjBindMethod(Owner, "EntryBound", Wrong, Receipt), "ValueError", Outside)
	}
	AssertEqual(false, Owner.Entry("jan"), "a known server without entry is an absence")
	AssertEqual(false, Owner.EntryBound("jan", Receipt))
	First := Owner.Entry("lmstudio")
	First["Token"] := "changed"
	AssertEqual("private-active-sentinel", Owner.Entry("lmstudio")["Token"], "a returned entry is a copy")

	; The source changes between the entry's choice and the last check.
	Checks := 0
	Owner.DefineProp("Current", { Call: (This, Held) => (Checks += 1, false) })
	_LSER_ExpectedRefusal(() => Owner.Entry("lmstudio"), "Error", "The private API source authority changed during resolution.")
	AssertEqual(1, Checks)
	Owner.DeleteProp("Current")
	Owner.DefineProp("Capture", { Call: (This) => false })
	_LSER_ExpectedRefusal(() => Owner.Entry("lmstudio"), "Error", "The private API source authority is unavailable.")
	Owner.DeleteProp("Capture")
}
Test("api3 entries: an entry is refused by cause and handed out as a copy", (*) => _LSP_WithWorld(_API3_EntryRefusals))

; Answers Current: false at the numbered check only, after running Effect there.
_API3_CurrentAt(Counter, At, Effect, Owner, Receipt) {
	Counter["checks"] += 1
	if Counter["checks"] == At {
		if HasMethod(Effect, "Call")
			return Effect.Call()
		return false
	}
	return true
}

_API3_BoundChecks(World) {
	Owner := World.Owner, Receipt := World.Capture()
	for At in [1, 2] {
		Counter := Map("checks", 0)
		Owner.DefineProp("Current", { Call: _API3_CurrentAt.Bind(Counter, At, 0) })
		_LSER_ExpectedRefusal(() => Owner.EntryBound("lmstudio", Receipt), "Error", "The private API source authority changed during resolution.")
		AssertEqual(At, Counter["checks"], "the source is checked before and after the choice")
		Counter["checks"] := 0
		AssertEqual(false, Owner.EntriesBound(["lmstudio"], Receipt), "a batch of a changed source is refused at check " . At)
		AssertEqual(At, Counter["checks"])
	}
	Owner.DeleteProp("Current")
}
Test("api3 entries: a bound entry is checked before and after it is read", (*) => _LSP_WithWorld(_API3_BoundChecks))

_API3_BatchContent(World) {
	global _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner := World.Owner, Receipt := World.Capture()
	Batch := Owner.EntriesBound(["jan", "lmstudio"], Receipt)
	AssertEqual(6, Batch.Count)
	AssertTrue(Batch["source"] == Receipt)
	AssertEqual("ollama", Batch["backend"])
	AssertEqual("native-active", Batch["active_id"])
	AssertTrue(Batch["menu_owner"] == _LLM_Menu)
	AssertEqual(_LLM_Menu_ApiPrivateAuthorityGeneration, Batch["authority"])
	AssertEqual(2, Batch["entries"].Count)
	AssertEqual(0, Batch["entries"]["jan"], "a server without entry reads 0")
	AssertEqual("native-active", Batch["entries"]["lmstudio"]["Id"])
	Batch["entries"]["lmstudio"]["Token"] := "changed"
	AssertEqual("private-active-sentinel", Owner.EntryBound("lmstudio", Receipt)["Token"], "a batch holds copies")

	AssertEqual(false, Owner.EntriesBound(["lmstudio"], LLM_Menu_ApiPrivateSourceReceipt()), "an unknown receipt has no batch")
	AssertEqual(false, Owner.EntriesBound([], {}), "the receipt is judged before the batch")
	for Wrong in [[], "lmstudio", Map("lmstudio", true)]
		_LSER_ExpectedRefusal(ObjBindMethod(Owner, "EntriesBound", Wrong, Receipt), "TypeError", "Private API entry projection requires a provider batch.")
	for Wrong in [["unknown"], ["lmstudio", "lmstudio"], [5], ["lmstudio", Map()]]
		_LSER_ExpectedRefusal(ObjBindMethod(Owner, "EntriesBound", Wrong, Receipt), "ValueError",
			"Private API entry projection refuses an unknown or duplicate provider.")
}
Test("api3 entries: a batch names its source and holds one copy per server", (*) => _LSP_WithWorld(_API3_BatchContent))

_API3_BatchReentry(World) {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner := World.Owner, Receipt := World.Capture()
	Records := _LLM_Menu_ApiPrivateSourceReceipts(), Record := Records[ObjPtr(Receipt)]
	SavedAuthority := _LLM_Menu_ApiPrivateAuthorityGeneration
	try {
		Ids := ["lmstudio"], Counter := Map("checks", 0)
		Owner.DefineProp("Current", { Call: _API3_CurrentAt.Bind(Counter, 1, () => (Ids.Push("jan"), true)) })
		AssertEqual(1, Owner.EntriesBound(Ids, Receipt)["entries"].Count, "the caller's list can change without changing the batch")
		Counter["checks"] := 0
		Owner.DefineProp("Current", { Call: _API3_CurrentAt.Bind(Counter, 2, _API3_BumpAuthority) })
		AssertEqual(false, Owner.EntriesBound(["lmstudio"], Receipt), "a publication during the read refuses the batch")
		Counter["checks"] := 0
		Owner.DefineProp("Current", { Call: _API3_CurrentAt.Bind(Counter, 2, () => (Records[ObjPtr(Receipt)] := Record.Clone(), true)) })
		AssertEqual(false, Owner.EntriesBound(["lmstudio"], Receipt), "a replaced record refuses the batch")
	} finally {
		Records[ObjPtr(Receipt)] := Record
		_LLM_Menu_ApiPrivateAuthorityGeneration := SavedAuthority
		Owner.DeleteProp("Current")
	}
}
Test("api3 entries: a batch refuses what changes while it is read", (*) => _LSP_WithWorld(_API3_BatchReentry))

_API3_BumpAuthority() {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	_LLM_Menu_ApiPrivateAuthorityGeneration += 1
	return true
}

_API3_Views(World) {
	global LLM_LOCAL_API_SERVERS
	Receipt := _LSP_ConfiguredSource(World), Owner := World.Owner
	AssertEqual(false, Owner.ViewsBound(LLM_Menu_ApiPrivateSourceReceipt(), ["omlx"]), "an unknown receipt has no views")
	AssertEqual(false, Owner.ViewsBound(Receipt, "omlx"), "the order is an Array")
	for Wrong in [["unknown"], ["omlx", "omlx"], [5], ["configured:generic-active"]]
		_LSER_ExpectedRefusal(ObjBindMethod(Owner, "ViewsBound", Receipt, Wrong), "ValueError",
			"Private configured views require the original local catalogue order.")
	Base := ["omlx", "lmstudio"]
	Views := Owner.ViewsBound(Receipt, Base)
	AssertEqual(2, Base.Length, "the caller's order is left alone")
	AssertEqual(3, Views["order"].Length)
	AssertEqual("omlx", Views["order"][1])
	AssertEqual("lmstudio", Views["order"][2])
	AssertEqual("configured:generic-active", Views["order"][3])
	AssertEqual(3, Views["servers"].Count)
	AssertEqual(LLM_LOCAL_API_SERVERS["omlx"]["label"], Views["servers"]["omlx"]["label"])
	Views["servers"]["omlx"]["label"] := "changed"
	AssertTrue(LLM_LOCAL_API_SERVERS["omlx"]["label"] != "changed", "a view is a copy of its catalogue row")
	AssertEqual("http://127.0.0.1:19423/custom/v1", Views["servers"]["configured:generic-active"]["base_url"])
	AssertEqual("generic-first", Views["entries"]["omlx"]["Id"], "the views carry their entries")
	AssertEqual(0, Views["entries"]["lmstudio"])
	AssertEqual("generic-active", Views["entries"]["configured:generic-active"]["Id"])
	Owner.DefineProp("EntriesBound", { Call: (This, Ids, Held) => false })
	AssertEqual(false, Owner.ViewsBound(Receipt, Base), "views without their entries are refused")
	Owner.DeleteProp("EntriesBound")
}
Test("api3 entries: views follow the catalogue, then the configured endpoints", (*) => _LSP_WithWorld(_API3_Views))
