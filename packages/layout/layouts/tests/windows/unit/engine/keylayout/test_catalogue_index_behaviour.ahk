; tests/unit/layouts/engine/keylayout/test_catalogue_index_behaviour.ahk

; ==============================================================================
; MODULE: Catalogue Index, Record And Refresh Behaviour
; DESCRIPTION:
; Which index is usable and which one stands in for it, what the installed
; record keeps of a file this build does not own, and who a shared refresh
; answers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include catalogue_behaviour_support.ahk





; ========================
; ========================
; ======= 1/ Index =======
; ========================
; ========================

_CRB_IndexProblems() {
	AssertEqual("", LayoutCatalogue_IndexProblem(_CRB_Index()), "an empty registry is a registry")
	AssertEqual("", LayoutCatalogue_IndexProblem(_CRB_Index(_CRB_Entry("a"), _CRB_Entry("b"))))
	for Broken in [0, "", [], Map(), Map("layouts", Map())]
		AssertContains(LayoutCatalogue_IndexProblem(Broken), "no layouts list")
	for Broken in ["a", Map("file", "x"), _CRB_Entry("Bad"), _CRB_Entry(3)]
		AssertContains(LayoutCatalogue_IndexProblem(_CRB_Index(_CRB_Entry("a"), Broken)), "layout 2 ")
	AssertContains(LayoutCatalogue_IndexProblem(_CRB_Index(_CRB_Entry("a"), _CRB_Entry("b"), _CRB_Entry("a"))), "'a' twice")
	for Field in ["size", "file", "sha256", "version"] {
		Missing := _CRB_Entry("a"), Missing.Delete(Field)
		AssertContains(LayoutCatalogue_IndexProblem(_CRB_Index(Missing)), "entry of 'a' has no usable", "without " . Field)
		Wrong := _CRB_Entry("a"), Wrong[Field] := Field == "size" ? "12" : 12
		AssertContains(LayoutCatalogue_IndexProblem(_CRB_Index(Wrong)), "entry of 'a' has no usable", Field . " of another kind")
	}
	AssertEqual("invalid layout extension inventory",
		LayoutCatalogue_IndexProblem(_CRB_Index(_CRB_Entry("a", , "extension", Map()))), "an extension is checked with its layout")
}
Test("layout catalogue behaviour: an index is usable only whole", _CRB_IndexProblems)

_CRB_DecodeBounds() {
	Text := '{"layouts":[],"note":"é"}'
	Size := _CRB_Bytes(Text)
	AssertTrue(LayoutCatalogue_DecodeIndex(Text, Size).Has("index"), "an index of exactly the bound is read")
	AssertEqual("too_large", LayoutCatalogue_DecodeIndex(Text, Size - 1)["code"], "the bound counts UTF-8 bytes")
	for Row in [[false, "no index text"], ["{", "not valid JSON"], ["{}", "no layouts list"]] {
		Decoded := LayoutCatalogue_DecodeIndex(Row[1], 100)
		AssertFalse(Decoded.Has("index"))
		AssertEqual("invalid_index", Decoded["code"], Row[2])
		AssertContains(Decoded["detail"], Row[2])
	}
}
Test("layout catalogue behaviour: an index text is bounded in bytes and validated", _CRB_DecodeBounds)

_CRB_ResolveDetails() {
	Cached := Map("index", _CRB_Index(_CRB_Entry("c")), "etag", '"old"'), Shipped := _CRB_Index(_CRB_Entry("s"))
	Fresh := LayoutCatalogue_ResolveIndex(200, '{"layouts":[]}', '"new"', "", Cached, Shipped, 100)
	AssertEqual('{"layouts":[]}', Fresh["text"], "the text to cache is the one received")
	AssertEqual(0, Fresh["error"])
	for Row in [[0, "proxy refused", "offline", "proxy refused"], [0, "", "offline", "no HTTP response"],
			[503, "", "http", "HTTP 503"], [200, "", "invalid_index", "not valid JSON"]] {
		Outcome := LayoutCatalogue_ResolveIndex(Row[1], "", "ignored", Row[2], Cached, Shipped, 100)
		AssertEqual(Row[3], Outcome["error"]["code"])
		AssertContains(Outcome["error"]["detail"], Row[4])
		AssertEqual(Cached["index"], Outcome["index"], "the cached index stands in")
		AssertEqual('"old"', Outcome["etag"], "with its own ETag")
		AssertFalse(Outcome["store"])
		AssertEqual("", Outcome["text"])
	}
	Outcome := LayoutCatalogue_ResolveIndex(304, "", "", "", 0, Shipped, 100)
	AssertEqual("not_modified_without_cache", Outcome["error"]["code"])
	AssertContains(Outcome["error"]["detail"], "304")
	AssertEqual(Shipped, Outcome["index"])
	AssertEqual("", Outcome["etag"])
	Unchanged := LayoutCatalogue_ResolveIndex(304, "", '"new"', "", Cached, Shipped, 100)
	AssertEqual('"old"', Unchanged["etag"])
	AssertEqual("", Unchanged["text"])
}
Test("layout catalogue behaviour: an outcome names its failure and the index standing in", _CRB_ResolveDetails)

_CRB_Lookups() {
	Wanted := _CRB_Entry("b")
	Index := _CRB_Index(_CRB_Entry("a"), Wanted)
	AssertEqual(Wanted, LayoutCatalogue_Entry(Index, "b"))
	AssertEqual(0, LayoutCatalogue_Entry(Index, "c"))
	AssertEqual(0, LayoutCatalogue_Entry(0, "b"))
	AssertEqual(Wanted, LayoutRegistry_FindEntry(Index, "b"))
	_CRB_AssertRefused("'c' is not in", () => LayoutRegistry_FindEntry(Index, "c"), "an unlisted layout")
	for Broken in [0, Map(), Map("layouts", 1)]
		_CRB_AssertRefused("no layouts list", LayoutRegistry_FindEntry.Bind(Broken, "b"), Type(Broken))
}
Test("layout catalogue behaviour: a layout is found by its exact id", _CRB_Lookups)





; ===================================
; ===================================
; ======= 2/ Installed record =======
; ===================================
; ===================================

_CRB_JsonWriter() {
	Value := Map("a", [1, 'x"y', []], "b", TOML_Bool(true), "c", TOML_Bool(false), "d", Map(), "e", -2)
	AssertEqual('{"a":[1,"x\"y",[]],"b":true,"c":false,"d":{},"e":-2}', _LayoutCatalogueJson(Value))
	AssertEqual(1.5, Number(_LayoutCatalogueJson(1.5)))
	AssertEqual("TypeError", Type(_CRB_Caught(() => _LayoutCatalogueJson({}))))
}
Test("layout catalogue behaviour: the record writer keeps every JSON kind it accepts", _CRB_JsonWriter)

_CRB_SameValues() {
	for Row in [[1, 1, true], [1, 2, false], ["a", "A", false], [1, "1", false], [[1, [2]], [1, [2]], true],
			[[1], [1, 2], false], [[1, 2], [1, 3], false], [Map("a", 1), Map("a", 1), true], [Map("a", 1), Map("a", 2), false],
			[Map("a", 1), Map("b", 1), false], [Map("a", 1), Map("a", 1, "b", 2), false], [Map(), [], false]]
		AssertEqual(Row[3], _LayoutCatalogueSameValue(Row[1], Row[2]), "row " . A_Index)
}
Test("layout catalogue behaviour: two recorded values are the same only in kind and content", _CRB_SameValues)

_CRB_EntryProblems() {
	AssertEqual("", _LayoutCatalogueInstalledEntryProblem("a", _CRB_Entry("a")))
	Sizeless := _CRB_Entry("a"), Sizeless.Delete("size")
	AssertEqual("", _LayoutCatalogueInstalledEntryProblem("a", Sizeless), "a row needs no size")
	AssertContains(_LayoutCatalogueInstalledEntryProblem("Bad", _CRB_Entry("Bad")), "not a layout id")
	AssertContains(_LayoutCatalogueInstalledEntryProblem("a", "text"), "not an object")
	AssertContains(_LayoutCatalogueInstalledEntryProblem("a", _CRB_Entry("b")), "does not name this entry")
	AssertContains(_LayoutCatalogueInstalledEntryProblem("a", Map()), "does not name this entry")
	for Field in ["sha256", "version"] {
		Missing := _CRB_Entry("a"), Missing.Delete(Field)
		AssertContains(_LayoutCatalogueInstalledEntryProblem("a", Missing), "no verified sha256 and version")
		AssertContains(_LayoutCatalogueInstalledEntryProblem("a", _CRB_Entry("a", , Field, 1)), "no verified sha256 and version")
	}
	AssertEqual("its extension is unusable: invalid layout extension inventory",
		_LayoutCatalogueInstalledEntryProblem("a", _CRB_Entry("a", , "extension", 0)))
}
Test("layout catalogue behaviour: a recorded row is usable when it vouches for its copy", _CRB_EntryProblems)

_CRB_RecordRoundTrip(Dir) {
	AssertEqual(0, LayoutCatalogue_ReadInstalled(Dir).Count, "no record is no layout")
	LayoutCatalogue_WriteInstalled(Dir, Map("a", _CRB_Entry("a")))
	Path := Dir . "installed.json"
	AssertContains(_CRB_Read(Path), '"schema_version":1')
	Installed := LayoutCatalogue_ReadInstalled(Dir)
	AssertEqual(1, Installed.Count)
	AssertEqual("1.0", Installed["a"]["version"])
	AssertEqual(2, Installed["a"]["platforms"].Length)
	; A member this build does not own stays, an owned one the update omits goes.
	_CRB_Write(Path, '{"later":[1.50,null],"schema_version":1,"layouts":{"a":{"author":"Z","id":"a","later_field":1.50,'
		. '"name":"Old","sha256":"x","version":"1"},"Stale":{"kept":null},"b":{"id":"b","sha256":"y","version":"2"}}}')
	Installed := LayoutCatalogue_ReadInstalled(Dir)
	AssertEqual(2, Installed.Count, "a stale row is not an installed layout")
	Installed["a"] := Map("id", "a", "name", "New", "sha256", "x", "version", "1", "licence", "MIT")
	LayoutCatalogue_WriteInstalled(Dir, Installed)
	AssertEqual('{"schema_version":1,"layouts":{"Stale":{"kept":null},"a":{"id":"a","later_field":1.50,'
		. '"name":"New","sha256":"x","version":"1","licence":"MIT"},"b":{"id":"b","sha256":"y","version":"2"}},"later":[1.50,null]}', _CRB_Read(Path))
	_CRB_AssertRefused("changed before publication", () => LayoutCatalogue_WriteInstalled(Dir, Installed), "a record read earlier")
}
Test("layout catalogue behaviour: the record keeps what this build does not own", () => _CRB_WithDir(_CRB_RecordRoundTrip))

_CRB_RecordRefusals(Dir) {
	for Row in [["{", "not valid JSON"], ["[]", "unknown schema version"], ['{"layouts":{}}', "unknown schema version"],
			['{"schema_version":2,"layouts":{}}', "unknown schema version"],
			['{"schema_version":"1","layouts":{}}', "unknown schema version"], ['{"schema_version":1}', "no layouts table"],
			['{"schema_version":1,"layouts":[]}', "no layouts table"]] {
		_CRB_Write(Dir . "installed.json", Row[1])
		_CRB_AssertRefused(Row[2], () => LayoutCatalogue_ReadInstalled(Dir), Row[1])
	}
	_CRB_Write(Dir . "installed.json", '{"schema_version":1,"layouts":{}}' . Format("{:" . LayoutRegistry_Settings()["max_file_bytes"] . "}", ""))
	_CRB_AssertRefused("Cannot read", () => LayoutCatalogue_ReadInstalled(Dir), "a record past the bound")
}
Test("layout catalogue behaviour: a damaged record says how", () => _CRB_WithDir(_CRB_RecordRefusals))

_CRB_DetachedEntry() {
	Source := Map("list", [Map("k", 1)], "text", "t")
	Copy := _LayoutCatalogueRecordEntry(Source)
	Source["list"][1]["k"] := 2, Source["list"].Push(3), Source["text"] := "changed"
	AssertEqual('{"list":[{"k":1}],"text":"t"}', _LayoutCatalogueJson(Copy))
}
Test("layout catalogue behaviour: a recorded entry no longer follows its index", _CRB_DetachedEntry)

_CRB_Cache(Dir) {
	AssertEqual(0, _LayoutCatalogueReadCache(Dir), "nothing cached")
	_CRB_Write(Dir . "index.json", '{"layouts":[]}')
	Cached := _LayoutCatalogueReadCache(Dir)
	AssertEqual("", Cached["etag"], "an index without its ETag is still a cache")
	AssertEqual(0, Cached["index"]["layouts"].Length)
	_CRB_Write(Dir . "index.etag", ' "e7"' . "`t")
	AssertEqual('"e7"', _LayoutCatalogueReadCache(Dir)["etag"])
	_CRB_Write(Dir . "index.json", '{"layouts":7}')
	Lines := _CRB_Logged(() => AssertEqual(0, _LayoutCatalogueReadCache(Dir), "an unusable cache is none"))
	AssertTrue(_CRB_HasLine(Lines, "[WARNING]", "no layouts list") || _CRB_HasLine(Lines, "[WARN]", "no layouts list"),
		"and the log says why")
}
Test("layout catalogue behaviour: the cache needs an index, not an ETag", () => _CRB_WithDir(_CRB_Cache))





; ==========================
; ==========================
; ======= 3/ Refresh =======
; ==========================
; ==========================

_CRB_RefreshOwners() {
	global _LayoutCatalogueLast
	Previous := _LayoutCatalogueLast, Heard := []
	Say(Name) => (Outcome) => Heard.Push(Name . ":" . Outcome["source"])
	First := _LayoutCatalogueAcquireRefresh("Z:\Behaviour\", Say("first"))
	Other := 0
	try {
		AssertEqual(0, _LayoutCatalogueAcquireRefresh("z:\behaviour\", Say("second")), "the same folder in another case joins")
		Other := _LayoutCatalogueAcquireRefresh("Z:\Elsewhere\", Say("other"))
		AssertEqual(First.Sequence + 1, Other.Sequence, "each transfer has its own number")
		AssertTrue(_LayoutCatalogueRefreshCurrent(First))
		Outcome := Map("source", "cache", "error", 0)
		AssertTrue(_LayoutCatalogueCompleteRefresh(First, Outcome))
		AssertEqual(Outcome, LayoutCatalogue_Last(), "the page reads the last outcome")
		AssertEqual(2, Heard.Length)
		AssertEqual("first:cache", Heard[1])
		AssertEqual("second:cache", Heard[2])
		AssertFalse(_LayoutCatalogueRefreshCurrent(First))
		AssertFalse(_LayoutCatalogueCompleteRefresh(First, Outcome), "a transfer completes once")
		Next := _LayoutCatalogueAcquireRefresh("Z:\Behaviour\", Say("next"))
		AssertFalse(_LayoutCatalogueRefreshCurrent(First), "a later transfer of the folder is not the first")
		AssertFalse(_LayoutCatalogueCompleteRefresh(First, Outcome))
		AssertEqual(2, Heard.Length)
		AssertTrue(_LayoutCatalogueCompleteRefresh(Next, Outcome))
		AssertEqual("next:cache", Heard[3])
	} finally {
		_LayoutCatalogueCompleteRefresh(First, Map("source", "none", "error", 0))
		if IsObject(Other)
			_LayoutCatalogueCompleteRefresh(Other, Map("source", "none", "error", 0))
		_LayoutCatalogueLast := Previous
	}
}
Test("layout catalogue behaviour: one transfer per folder answers everyone once", _CRB_RefreshOwners)

_CRB_NotifyFailures() {
	Heard := []
	Fail(Name) {
		Failing(Outcome) {
			Heard.Push(Name)
			throw Error(Name)
		}
		return Failing
	}
	Callbacks := [Fail("one"), (Outcome) => Heard.Push("two " . Outcome), Fail("three")]
	Err := _CRB_Caught(() => _LayoutCatalogueNotifyRefresh(Callbacks, "o"))
	AssertEqual("one", Err.Message, "the first failure is the one reported")
	AssertEqual(3, Heard.Length, "a failing subscriber strands no other")
	AssertEqual("two o", Heard[2])
	AssertEqual(0, Callbacks.Length)
}
Test("layout catalogue behaviour: a failing subscriber is reported after the others", _CRB_NotifyFailures)

_CRB_CloneChanges(Dir) {
	global _LayoutCatalogueLast
	Previous := _LayoutCatalogueLast
	try {
		Urls := [], Outcomes := []
		Served := Map(LayoutRegistry_RawUrl("index.json"), '{"layouts":[]}')
		Shipped := _CRB_Index(_CRB_Entry("s"))
		Answer(Changes, GitError) => _LayoutCatalogueOnRegistryChanges(Dir, (Outcome) => Outcomes.Push(Outcome),
			_CRB_Serving(Served, Urls), Shipped, Changes, GitError)
		Answer(" `t`r`n", "")
		AssertEqual(1, Urls.Length, "a blank listing is an unmodified clone")
		AssertEqual("network", Outcomes[1]["source"])
		Answer(" M x`n", "")
		Lines := _CRB_Logged(() => Answer("", "git broke"))
		AssertEqual(1, Urls.Length, "neither a change nor a git failure reaches the network")
		for Outcome in [Outcomes[2], Outcomes[3]] {
			AssertEqual("bundled", Outcome["source"])
			AssertEqual(Shipped, Outcome["index"])
			AssertFalse(Outcome["store"])
			AssertEqual("", Outcome["etag"])
		}
		AssertTrue(_CRB_HasLine(Lines, "[ERROR]", "git broke"), "a git failure is an error of the log")
	} finally _LayoutCatalogueLast := Previous
}
Test("layout catalogue behaviour: a changed clone shows its own folder", () => _CRB_WithDir(_CRB_CloneChanges))
