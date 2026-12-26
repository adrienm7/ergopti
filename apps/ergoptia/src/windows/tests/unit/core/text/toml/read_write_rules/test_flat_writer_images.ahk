; tests/unit/core/text/toml/read_write_rules/test_flat_writer_images.ahk

; ==============================================================================
; MODULE: Flat TOML Writer Images
; DESCRIPTION:
; The section writer renders the rows it owns in a fixed layout and copies every
; other record as the user wrote it. Each case states the source, the rows and
; the complete image, or that the write is refused with nothing published.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

; The image the writer would publish for Source, "unchanged" when it keeps the
; source, "refused" when it publishes nothing. No file is read: the source is
; supplied as the image of an absent path.
_TFWR_Image(Source, Rows, Prefixes*) {
	Path := A_Temp . "\flat-image-never-written.toml"
	Result := _TOML_BatchWriteImpl(Path, Rows, Prefixes, "build", Source, 0)
	if !(Result is Map)
		return "refused " . _TLSB_Show(Result)
	AssertEqual("ok rendered", Result["status"] . " " . Result["kind"])
	if Result["preserve_source"] {
		AssertTrue(Result["content"] == Source, "an unchanged result is the source itself")
		return "unchanged"
	}
	AssertEqual(0xFEFF, Ord(Result["content"]), "a rendered image opens with a byte order mark")
	return SubStr(Result["content"], 2)
}

_TFWR_Mismatches(Cases) {
	Table := []
	for Vector in Cases {
		Row := Vector.Clone()
		Row[1] := "s:" . (Row[1] == "refused" ? "refused i:0" : Row[1])
		if !(Row[3] is Array)
			Row[3] := [Row[3]]
		Table.Push(Row)
	}
	return _TLSB_Mismatches(_TFWR_Image, Table)
}

_TFWR_CanonicalLayout() {
	AssertEqual("", _TFWR_Mismatches([
		["[a]`nx = 1`n", "", _TCWR_Set("a", "x", 1)],
		["[a]`nx = 1`ny = 2`n`n`n`n[a.c]`nz = 3`n`n`n`n`n`n[b]`nx = 1`n", "",
			[_TCWR_Set("b", "x", 1), _TCWR_Set("a", "y", 2), _TCWR_Set("a.c", "z", 3), _TCWR_Set("a", "x", 1)]],
		['["a.c"]`nx = 1`n`n`n`n`n`n[b]`n"k k" = "v"`n', "", [_TCWR_Set("b", "k k", "v"), _TCWR_Set('"a.c"', "x", 1)]],
		["[a]`nx = 2`n", "[a]`nx=1`n`n`n", _TCWR_Set("a", "x", 2)], ["[a]`n", "[a]`nx = 1`n", _TCWR_Delete("a", "x")],
		["[a]`nx = 1`n", "[a]`nx = 1`n", _TCWR_Set("a", "x", 1)], ["[a]`nx = 3`n", "", [_TCWR_Set("a", "x", 1), _TCWR_Set("a", "x", 3)]],
		["", "", _TCWR_Delete("a", "x")], ["[a]`nx = 1`n", "", { Section: "a", Key: "x", Value: 1, Delete: 0 }]]), "every row gives its stated file")
}
Test("toml flat writer: owned rows render sorted, three blank lines before a child and five before a root", _TFWR_CanonicalLayout)

_TFWR_RetainedRecords() {
	Five := "`n`n`n`n`n"
	AssertEqual("", _TFWR_Mismatches([
		["[a]`ny=5`nx = 2 # c`n", "[a]`ny=5`nx = 1 # c`n", _TCWR_Set("a", "x", 2)],
		["[a]`ny=5`nx = 1 # c`nw = 2`nz = 1`n", "[a]`ny=5`nx = 1 # c`n", [_TCWR_Set("a", "z", 1), _TCWR_Set("a", "w", 2)]],
		["# top`n[a]`nx = 2`n", "# top`n[a]`nx = 1`n", _TCWR_Set("a", "x", 2)],
		["[a] # c`nx = 2`n", "[a] # c`nx = 1`n", _TCWR_Set("a", "x", 2)], ["[a]`nx = 2`n[b]`n", "[a]`nx=1`n[b]`n", _TCWR_Set("a", "x", 2)],
		["[a]`nz = 2`nx = 2`n[b]`ny=1`n", "[a]`nz=1`nx=1`n[b]`ny=1`n", [_TCWR_Set("a", "x", 2), _TCWR_Set("a", "z", 2)]],
		["[b]`ny=1`n" . Five . "[a]`nx = 1`n", "[b]`ny=1`n", _TCWR_Set("a", "x", 1)],
		["[b]`ny=1`n`n`n`n[b.a]`nx = 1`n`n`n`n[b.c]`nx = 1`n", "[b]`ny=1", [_TCWR_Set("b.c", "x", 1), _TCWR_Set("b.a", "x", 1)]],
		["# c`n[a]`nx = 1`n", "# c", _TCWR_Set("a", "x", 1)], ["[a]`ny=5`nx = 1`n", "[a]`ny=5", _TCWR_Set("a", "x", 1)],
		["[a]`ny=5`n", "[a]`ny=5`nx = 1`n", _TCWR_Delete("a", "x")], ["[a]`ny=[1, # c`n2]`nx = 2`n", "[a]`ny=[1, # c`n2]`nx=1", _TCWR_Set("a", "x", 2)],
		["[pz]`nz=1`n", "[p]`nx=1`n[p.q]`ny=1`n[pz]`nz=1`n", [], "p"],
		["[pz]`nz=1`n" . Five . "[p]`nx = 2`n", "[p]`nx=1`n[p.q]`ny=1`n[pz]`nz=1`n", _TCWR_Set("p", "x", 2), "p"],
		["[P]`nz=1`n", "[p]`nx=1`n[P]`nz=1`n", [], "p"], ["refused", "junk`n[a]`nx=1`n", _TCWR_Set("a", "x", 2)]]), "every row gives its stated file")
	AssertEqual("ValueError: Cannot retain an unclassified TOML source record",
		_TLSB_Outcome(_TOML_RetainForeignRecords, "junk`n", "[a]`n", [], []))
	AssertEqual("s:[a]`n", _TLSB_Outcome(_TOML_RetainForeignRecords, "[b]`n", "[a]`n", [_TCWR_Set("b", "x", 1)], []),
		"a wholly owned source takes the rendered image as it is")
}
Test("toml flat writer: foreign rows, comments and headers keep their text and place", _TFWR_RetainedRecords)

_TFWR_UnrepresentedSources() {
	Dotted := "[s]`na.b = 1`n", Root := "r = 1`n[a]`nx=1`n"
	AssertEqual("", _TFWR_Mismatches([
		["unchanged", Root, _TCWR_Set("a", "x", 1)], ["refused", Root, _TCWR_Set("a", "x", 2)], ["refused", Root, _TCWR_Set("a", "y", 1)],
		["refused", Root, _TCWR_Delete("a", "x")], ["unchanged", Root, _TCWR_Delete("a", "y")],
		["unchanged", Dotted, _TCWR_Set("s", "a.b", 1)], ["unchanged", Dotted, _TCWR_Set("s.a", "b", 1)], ["refused", Dotted, _TCWR_Set("s.a", "b", 2)],
		["refused", Dotted, _TCWR_Delete("s.a", "b")], ["unchanged", Dotted, _TCWR_Delete("s.a", "z")], ["refused", Dotted, _TCWR_Set("s", "a.b", 2)],
		["refused", Dotted, _TCWR_Delete("s", "a.b")], ["refused", Dotted, _TCWR_Set("s.a.b", "c", 1)], ["refused", Dotted, _TCWR_Delete("s.a.b", "c")],
		["refused", Dotted, [], "s"], ["unchanged", Dotted, [], "z"], ["refused", Dotted, [], "s.a.b.c"], ["refused", Dotted . "[e]`nx=1`n", [], "e"],
		["unchanged", Dotted . "[e]`nx=1`n", _TCWR_Set("e", "x", 1), "e"], ["refused", "[a]`nx=1`n[a]`ny=1`n", _TCWR_Set("a", "x", 1)],
		["refused", "[a]`nx = [`n1`n", _TCWR_Set("a", "y", 1)]]), "every row gives its stated file")
}
Test("toml flat writer: a source it cannot represent is kept for a no-op and refused for a change", _TFWR_UnrepresentedSources)

_TFWR_TableArrays() {
	Five := "`n`n`n`n`n", Source := "[[r]] # c`nk=1`n[a]`nx=1`n"
	AssertEqual("", _TFWR_Mismatches([
		["[[r]] # c`nk=1`n[a]`nx = 2`n", Source, _TCWR_Set("a", "x", 2)], ["[[r]] # c`nk=1`n[a]`nx=1`n" . Five . "[b]`ny = 1`n", Source, _TCWR_Set("b", "y", 1)],
		["refused", Source, _TCWR_Set("r", "k", 2)], ["refused", Source, _TCWR_Set("R", "k", 2)], ["refused", Source, _TCWR_Set("r.s", "k", 1)],
		["refused", Source, [], "r"], ["unchanged", Source, [], "R"], ["refused", Source, _TCWR_Set("a", "x", 2), "r.s"],
		["refused", "q = 1`n" . Source, _TCWR_Set("a", "x", 2)], ["[[r]] # c`nk=1`n", Source, [], "a"],
		["[p]`n[[p.r]]`nk=1`n[a]`nx = 2`n", "[p]`n[[p.r]]`nk=1`n[a]`nx=1`n", _TCWR_Set("a", "x", 2)],
		["refused", "[p]`n[[p.r]]`nk=1`n", _TCWR_Set("", "p", 1)]]), "every row gives its stated file")
}
Test("toml flat writer: a table array survives a sibling change and takes none itself", _TFWR_TableArrays)

_TFWR_InlineParent() {
	Source := "hotstrings = { terminators = [], x = 1 } # c`n"
	AssertEqual("", _TFWR_Mismatches([
		["hotstrings = { terminators = [], x = 2} # c`n", Source, _TCWR_Set("hotstrings", "x", 2)],
		["hotstrings = { terminators = [], x = 1 , y = 1} # c`n", Source, _TCWR_Set("hotstrings", "y", 1)],
		["hotstrings = { terminators = []} # c`n", Source, _TCWR_Delete("hotstrings", "x")], ["unchanged", Source, _TCWR_Set("hotstrings", "x", 1)],
		["unchanged", Source, _TCWR_Delete("hotstrings", "y")], ["unchanged", Source, []],
		["hotstrings = { terminators = [], x = 2} # c`n[a]`nz = 1`n", Source, [_TCWR_Set("hotstrings", "x", 2), _TCWR_Set("a", "z", 1)]],
		["hotstrings = { terminators = [], x = 1 } # c`n[a]`nz = 1`n", Source, _TCWR_Set("a", "z", 1)],
		["hotstrings = {terminator_states = {}, x = 2}`n", "hotstrings = {terminator_states = {}}`n", _TCWR_Set("hotstrings", "x", 2)],
		["hotstrings = {terminator_consume = {}, x = 2}`n", "hotstrings = {terminator_consume = {}}`n", _TCWR_Set("hotstrings", "x", 2)],
		["refused", "hotstrings = {x = 1}`n", _TCWR_Set("hotstrings", "x", 2)], ["refused", Source, _TCWR_Set("hotstrings", "terminators", [1])],
		["refused", Source, _TCWR_Set("hotstrings", "Terminators", [1])], ["refused", Source, _TCWR_Set("hotstrings", "terminator_states", 1)],
		["refused", Source, _TCWR_Set("hotstrings", "terminator_consume", 1)], ["refused", Source, _TCWR_Set("Hotstrings", "x", 2)],
		["refused", Source, _TCWR_Set("hotstrings.y", "x", 2)], ["refused", Source, [], "hotstrings"], ["refused", Source, [], "Hotstrings.x"],
		["refused", "r = 1`n" . Source, _TCWR_Set("hotstrings", "x", 2)], ["refused", Source . "[[r]]`nk=1`n", _TCWR_Set("r", "k", 2)],
		["refused", Source . "[[r]]`nk=1`n", _TCWR_Set("hotstrings", "x", 2), "r"],
		["hotstrings = { terminators = [], x = 2} # c`n[[r]]`nk=1`n", Source . "[[r]]`nk=1`n", _TCWR_Set("hotstrings", "x", 2)]]), "every row gives its stated file")
}
Test("toml flat writer: an inline record parent changes its plain members only", _TFWR_InlineParent)

_TFWR_InlineRecords() {
	Change(Value) => Map("delete", false, "value", Value)
	Gone := Map("delete", true)
	_TLSB_Rows(_TOML_InlineTableRewriteRecord, [
		["s:t = { a = 2, b = 1 } # c", "t = { a = 1, b = 1 } # c", Map("a", Change(2))], ["s:t = { b = 1 }", "t = { a = 1, b = 1 }", Map("a", Gone)],
		["s:t = {}", "t = { a = 1 }", Map("a", Gone)], ["s:t = { a = 1}", "t = {}", Map("a", Change(1))], ["s:t = {}", "t = {}", Map("a", Gone)], ["s:t = { a = 5}", "t = { }", Map("a", Change(5))],
		["s:t = { a = 5, b = 1}", "t = { a.x = 1, b = 1, a.y = 2}", Map("a", Change(5))], ['s:t =`t{ "x y" = "v"}', "t =`t{}", Map("x y", Change("v"))],
		["s:t = {A = 1, a = 3}", "t = {A = 1, a = 2}", Map("a", Change(3))],
		["ValueError: An inline edit requires an assignment record", "t", Map()], ["ValueError: An inline edit requires a table container", "t = 1", Map()],
		["ValueError: An inline member requires an assignment", "t = {a}", Map()]])
}
Test("toml flat writer: an inline record is rewritten member by member", _TFWR_InlineRecords)

_TFWR_ArrayPartitions() {
	Roots(Source) {
		TOML_ParseDocument(Source, , &Physical)
		return _TOML_ForeignArrayRoots(Physical)
	}
	_TLSB_Rows(Roots, [["[]", "[a]`nx = 1"], ["[[s:a]|[s:c|s:d]]", "[[a]] # c`n[[a]]`n[[a.b]]`n[[c.d]]"], ["[[s:ab]|[s:a]]", "[[ab]]`n[[a]]"],
		["[[s:A]|[s:a]]", "[[A]]`n[[a]]"]])
	_TLSB_Rows(_TOML_NamespaceContains, [["i:1", ["a"], ["a", "b"]], ["i:1", ["a"], ["a"]], ["i:0", ["a", "b"], ["a"]], ["i:0", ["a"], ["A"]],
		["i:1", ["a"], ["A"], false], ["i:0", ["a", "c"], ["a", "b"]]])
	Document := Map("a", Map("b", 1, "c", 2), "d", 3)
	_TLSB_Rows(_TOML_WithoutNamespaces, [["{a={c=i:2}|d=i:3}", Document, [["a", "b"]]], ["{d=i:3}", Document, [["a"]]], ["{a={}|d=i:3}", Document, [["a", "b"], ["a", "c"]]],
		["{a={b=i:1|c=i:2}|d=i:3}", Document, [["z", "y"], ["d", "x"], ["a", "z"], ["a", "z", "c"]]]])
	AssertEqual("{a={b=i:1|c=i:2}|d=i:3}", _TLSB_Show(Document), "the source model is never changed")
	Sections := Map("r", Map("x", 1), "r.s", Map(), "rs", Map(), "p", Map("y", 1))
	AssertTrue(_TOML_ArrayProjectionSections(Sections, []) == Sections, "without arrays the model is used as it is")
	_TLSB_Rows(_TOML_ArrayProjectionSections, [["{p={y=i:1}|rs={}}", Sections, [["r"]]], ["{p={y=i:1}|r={x=i:1}|r.s={}|rs={}}", Sections, [["p", "z"]]],
		['{"q.q".n={}|x={}}', Map("x", Map()), [["q.q", "n", "z"]]], ["{r.s={}}", Map("r", Map(), "r.s", Map()), [["r"], ["r", "s", "t"]]]])
}
Test("toml flat writer: table arrays partition the model by exact namespace", _TFWR_ArrayPartitions)

; What the writer makes of a file with an array of tables: its new text, or nothing.
_TFWR_Admitted(Update, Prefixes := [], Changes := 0) {
	Listed := "[[a.list]]`nx = 1`n", Source := Listed . "[settings]`nowned = 1`n"
	Given := Map("source", Source, "seen", Map("settings", Map("owned", 1)), "after", Map("settings", Map("owned", 2)), "candidate", "[settings]`nowned = 2`n", "roots", [["a", "list"]])
	for Name, Value in Changes || Map()
		Given[Name] := Value
	Flat := (Sections) => _TOML_FlatDocument(_TOML_ArrayProjectionSections(Sections, Given["roots"]))
	Answer := _TOML_AdmitForeignTableArrays(Given["source"], TOML_ParseDocument(Given["source"]), Flat(Given["seen"]), Given["after"], Given["candidate"], Update ? [Update] : [], Prefixes)
	return Answer is Map ? StrReplace(Answer["content"], "`n", "/") : Answer
}

_TFWR_ArrayAdmission() {
	Owned := { Section: "settings", Key: "owned", Value: 2 }
	_TLSB_Rows(_TFWR_Admitted, [["s:" . Chr(0xFEFF) . "[[a.list]]/x = 1/[settings]/owned = 2/", Owned],
		["i:0", Owned, [], Map("source", "[settings]`nowned = 1`n", "roots", [])], ["i:0", Owned, [], Map("seen", Map("settings", Map("owned", 7)))],
		["i:0", { Section: "a", Key: "list", Value: 2 }], ["i:0", { Section: "A.LIST", Key: "x", Value: 2 }],
		["i:0", { Section: "A", Key: "b", Value: 2 }, [], Map("source", "[[a.b.c]]`nx = 1`n[settings]`nowned = 1`n", "roots", [["a", "b", "c"]])],
		["i:0", Owned, ["a"]], ["i:0", Owned, ["A"]], ["i:0", Owned, ["a.list.x"]], ["i:0", Owned, ["A.LIST.x"]],
		["ValueError: The canonical TOML candidate differs outside its retained table arrays", Owned, [], Map("after", Map("settings", Map("owned", 3)))]])
}
Test("toml flat writer: a file with table arrays is written only beside them, in any case", _TFWR_ArrayAdmission)
