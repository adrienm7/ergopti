; tests/unit/settings/engine/migration/records/test_unused_keys_receipts.ahk

; ==============================================================================
; MODULE: Unused Key Preview Ownership
; DESCRIPTION:
; What a cleanup preview may claim over config.toml: which entry a whole-root
; receipt accepts, when the retired root must be removed whole, which sections a
; selection empties, and the reason each foreign or damaged preview is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Whole-root receipts =======
; ======================================
; ======================================

; An entry with its receipt, as a scan of Path holding Source would hand it out.
_UKR_Preview(Path, Source, Section := "ahk", Key := "", Kind := "section", Value := "{}") {
	Entry := Map("section", Section, "key", Key, "kind", Kind, "value", Value)
	Entry["retired_root_receipt"] := _ConfigUnusedKeysRetiredRootReceipt(Entry, Path, Source)
	return Entry
}

_UKR_ReceiptAnswers(Entry, Path, Source) {
	return Entry["retired_root_receipt"].Accepts(Entry, Path, Source)
}

_UKR_OnlyTheExactPreviewIsAccepted() {
	Path := "C:\x\config.toml"
	AssertTrue(_UKR_ReceiptAnswers(_UKR_Preview(Path, "5"), Path, "5"), "control: the exact preview is accepted")
	AssertFalse(_UKR_ReceiptAnswers(_UKR_Preview(Path, "5"), Path, 5), "a number is not the source text")
	AssertFalse(_UKR_ReceiptAnswers(_UKR_Preview(Path, "5"), "C:\x\Config.toml", "5"), "a path is compared by its letters")
	for Row in [["the value has another case", "{A = 1}", "{a = 1}"], ["the value is a number, not its text", "1", 1]] {
		Entry := _UKR_Preview(Path, "5", , , , Row[2])
		Entry["value"] := Row[3]
		AssertFalse(_UKR_ReceiptAnswers(Entry, Path, "5"), Row[1])
	}
	Entry := _UKR_Preview(Path, "5")
	Entry.Delete("value"), Entry["note"] := "{}"
	AssertFalse(_UKR_ReceiptAnswers(Entry, Path, "5"), "a missing field is refused, not an error")
}
Test("unused keys: a receipt accepts only the preview it was made for (unused-receipt-exact)",
	_UKR_OnlyTheExactPreviewIsAccepted)

_UKR_OnlyTheWholeRetiredRootIsAccepted() {
	Path := "C:\x\config.toml"
	for Row in [["ahk", "x", "section"], ["ahk", "", "leaf"], ["ahk.x", "", "section"], ["ahk.x", "k", "section"],
		["layout", "", "section"]]
		AssertFalse(_UKR_ReceiptAnswers(_UKR_Preview(Path, "s", Row[1], Row[2], Row[3]), Path, "s"),
			"not the whole root: " . Row[1] . "|" . Row[2] . "|" . Row[3])
	Entry := _UKR_Preview(Path, "s"), Own := Entry["retired_root_receipt"]
	Entry["retired_root_receipt"] := _UKR_Preview(Path, "s")["retired_root_receipt"]
	AssertFalse(Own.Accepts(Entry, Path, "s"), "an entry carrying another receipt is not its own")
}
Test("unused keys: a receipt covers the whole retired root and nothing else (unused-receipt-root)",
	_UKR_OnlyTheWholeRetiredRootIsAccepted)





; ===========================================
; ===========================================
; ======= 2/ When the root goes whole =======
; ===========================================
; ===========================================

; Whether the retired root of Source must be removed as one piece.
_UKR_Whole(Source, Sections := unset) {
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	return _ConfigUnusedKeysNeedsRetiredRoot(Document, Records, Physical, Sections?)
}

_UKR_ListsNeedTheSameValues() {
	Source := "[ahk.x]`nk = 1`n"
	AssertFalse(_UKR_Whole(Source), "a plain retired table is listed key by key")
	AssertFalse(_UKR_Whole(Source, Map("ahk.x", Map("k", 1))), "so it is when the flat reader agrees")
	AssertTrue(_UKR_Whole(Source, Map()), "a table the flat reader misses goes whole")
	AssertTrue(_UKR_Whole(Source, Map("ahk.x", Map())), "a key the flat reader misses goes whole")
	AssertTrue(_UKR_Whole(Source, Map("ahk.x", Map("k", 2))), "a value the flat reader changes goes whole")
}
Test("unused keys: a retired key is listed only when both readers agree on it (unused-root-readers)",
	_UKR_ListsNeedTheSameValues)

_UKR_RecordsWithoutOneOwnerGoWhole() {
	Listed := Map("ahk", Map("x", [Map("k", 1)]))
	AssertTrue(_ConfigUnusedKeysNeedsRetiredRoot(Listed, [{ Path: ["ahk", "x", "k"], NativeSection: "ahk.x", Key: "k" }], []),
		"a value of a table array belongs to one element")
	AssertTrue(_ConfigUnusedKeysNeedsRetiredRoot(Map(), [{ Path: ["ahk", "x"], NativeSection: "layout", Key: "x" }], []),
		"a value written under a current table is no row of the retired one")
	for Row in [["ahk.gone", "[ahk.gone]", "a header that names no value"], ["ahk.x", "[ahk.x]", "a header that names a list"],
		["ahk.t", "[[ahk.t]]", "a table array header"], ["ahk.t", "  [[ahk.t]]", "an indented one"]] {
		Header := { Kind: "header", Section: Row[1], Text: Row[2] }
		AssertTrue(_ConfigUnusedKeysNeedsRetiredRoot(Map("ahk", Map("x", [], "t", Map())), [], [Header]), Row[3])
	}
}
Test("unused keys: a retired value without one plain owner goes with the whole root (unused-root-owner)",
	_UKR_RecordsWithoutOneOwnerGoWhole)





; ========================
; ========================
; ======= 3/ Names =======
; ========================
; ========================

_UKR_DamagedNamesAreRefused() {
	; TOML allows no control character in a key. Text of a string can look like such
	; a section: that is no retired one, and no reason to stop the scan.
	Damaged := "'a`tb'", Reason := "A TOML literal key contains a control character"
	AssertFalse(_ConfigUnusedKeysRetiredSection(Damaged))
	_RCA_Refuses(_ConfigUnusedKeysUnderSection.Bind(Damaged, "a"), Reason)
	_RCA_Refuses(_ConfigUnusedKeysUnderSection.Bind("a", Damaged), Reason)
}
Test("unused keys: a damaged section name is never retired nor compared (unused-damaged-name)", _UKR_DamagedNamesAreRefused)

_UKR_ForgedMarkerSaysWhy() {
	_RCA_Refuses(_ConfigUnusedKeysSectionOnly.Bind(Map("section", "layout", "key", "", "kind", "section", "section_only", 1)),
		"An empty retired section needs its exact native preview marker")
}
Test("unused keys: a forged empty-section marker says what it lacks (unused-marker-reason)", _UKR_ForgedMarkerSaysWhy)

_UKR_TreeNodesAreFoundByPath() {
	Tree := Map("a", Map("b", 5))
	AssertEqual(5, _ConfigUnusedKeysTreeNode(Tree, ["a", "b"]))
	AssertEqual(Tree["a"], _ConfigUnusedKeysTreeNode(Tree, ["a"]))
	for Path in [["x"], ["a", "x"], ["a", "b", "c"]]
		AssertEqual(0, _ConfigUnusedKeysTreeNode(Tree, Path), "row " . A_Index . " names nothing")
}
Test("unused keys: a setting is found by its exact path or is 0 (unused-tree-node)", _UKR_TreeNodesAreFoundByPath)





; ===============================================
; ===============================================
; ======= 4/ Sections a selection empties =======
; ===============================================
; ===============================================

_UKR_Row(Section, Key, Kind := "section") {
	return Map("section", Section, "key", Key, "kind", Kind, "value", "1")
}

_UKR_Marker(Section) {
	return Map("section", Section, "key", "", "kind", "section", "value", "{}", "section_only", 1)
}

_UKR_Emptied(Keys, Source) {
	return _CUK_Join(_ConfigUnusedKeysEmptiedSections("C:\no\config.toml", Keys, Source))
}

_UKR_OnlyListedSectionsAreEmptied() {
	Path := "C:\no\config.toml"
	AssertEqual("stale", _UKR_Emptied([_UKR_Row("stale", "k")], "[stale]`nk = 1`n"), "the source handed over is read, not the file")
	AssertEqual("", _UKR_Emptied([_UKR_Row("stale", "k")], "[stale]`nk = 1`nj = 2`n"))
	AssertEqual("ahk.x", _UKR_Emptied([_UKR_Marker("ahk.x")], "[ahk.x]`n"))
	AssertEqual("", _UKR_Emptied([_UKR_Marker("ahk.x")], '[ahk.x]`n"" = 1`n'),
		"an empty-section preview does not own a key added since, even one without a name")
	Source := "[[ahk.x]]`nk = 1`n"
	Root := _UKR_Preview(Path, Source)
	AssertEqual("ahk", _UKR_Emptied([Root], Source))
	; The root is one piece: it lists no key named "" that could own a table of that name.
	AssertEqual("ahk", _UKR_Emptied([_UKR_Preview(Path, Source . '[ahk.""]`nk = 1`n'), _UKR_Row('ahk.""', "other")],
		Source . '[ahk.""]`nk = 1`n'))
}
Test("unused keys: a section is emptied only when the selection lists all of it (unused-emptied)",
	_UKR_OnlyListedSectionsAreEmptied)

_UKR_ForeignSelectionsSayWhy() {
	Path := "C:\no\config.toml", Source := "[[ahk.x]]`nk = 1`n"
	Unread := "the configuration file could not be read for section cleanup"
	_RCA_Refuses(_ConfigUnusedKeysEmptiedSections.Bind(TestLongTemp() . "\ergopti_no_such_config.toml", [_UKR_Row("a", "k")]), Unread)
	Foreign := "The retired root preview is not its exact privately captured generation"
	Forged := _UKR_Preview(Path, Source)
	Forged["retired_root_receipt"] := 5
	for Keys in [[Forged], [_UKR_Preview(Path, "another image")]]
		_RCA_Refuses(_ConfigUnusedKeysEmptiedSections.Bind(Path, Keys, Source), Foreign)
	_RCA_Refuses(_ConfigUnusedKeysEmptiedSections.Bind(Path, [_UKR_Row("ahk.x", "k")], Source),
		"A flat cleanup preview cannot own the complete retired root")
}
Test("unused keys: a selection that does not own the file says why (unused-emptied-reason)", _UKR_ForeignSelectionsSayWhy)
