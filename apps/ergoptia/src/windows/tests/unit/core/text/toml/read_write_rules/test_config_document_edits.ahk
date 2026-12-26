; tests/unit/core/text/toml/read_write_rules/test_config_document_edits.ahk

; ==============================================================================
; MODULE: Configuration Document Edits
; DESCRIPTION:
; A settings save edits the user's own file: each row changes one place and
; leaves every other byte alone, or the whole batch is refused with the reason.
; Each case states the source, the rows and the complete file that must result.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

; The complete new file, or "unchanged" when the source is kept as it is.
_TCWR_Build(Source, Rows, Prefixes*) {
	Result := TOML_BuildConfigDocumentCandidate(Source, Rows, Prefixes)
	if Result["preserve_source"] {
		AssertTrue(Result["content"] == Source, "an unchanged result is the source itself")
		return "unchanged"
	}
	return Result["content"]
}

; Rows of [expected, source, one row or an array of rows, prefixes...].
_TCWR_Mismatches(Cases) {
	Table := []
	for Vector in Cases {
		Row := Vector.Clone()
		Refusal := InStr(Row[1], "refused: ") == 1
		Row[1] := Refusal ? "ValueError: " . SubStr(Row[1], 10) : "s:" . Row[1]
		if !(Row[3] is Array)
			Row[3] := [Row[3]]
		Table.Push(Row)
	}
	return _TLSB_Mismatches(_TCWR_Build, Table)
}

_TCWR_PlainRows() {
	AssertEqual("", _TCWR_Mismatches([
		["[s]`na = 2 # c`nb = 1`n", "[s]`na = 1 # c`nb = 1`n", _TCWR_Set("s", "a", 2)],
		['[s]`na = "x"', '[s]`n"a" = 1', _TCWR_Set("s", "a", "x")], ["[s]`na = [1]`n", "[s]`na = 1`n", _TCWR_Set("s", "a", [1])],
		["[s]`r`na = 2`r`n", "[s]`r`na = 1`r`n", _TCWR_Set("s", "a", 2)],
		["unchanged", "[s]`na = 1 # c`n", _TCWR_Set("s", "a", 1)], ["unchanged", "[s]`na = 1.0`n", _TCWR_Set("s", "a", 1)],
		["[s]`na = true`n", "[s]`na = 1`n", _TCWR_Set("s", "a", TOML_Bool(1))],
		["[s]`nb = 1`n", "[s]`na = 1`nb = 1`n", _TCWR_Delete("s", "a")], ["unchanged", "[s]`na = 1`n", _TCWR_Delete("s", "b")],
		["[s]`na = 2`n", "[s]`na = 1`n", { Section: "s", Key: "a", Value: 2, Delete: 0 }],
		["x = 2`n[s]`n", "x = 1`n[s]`n", _TCWR_Set("", "x", 2)],
		["# top`n[s]`n", "# top`na.b = 1`n[s]`n", _TCWR_Delete("a", "b")],
		["unchanged", "[s]`na = 1`n", []]]), "every row gives its stated file")
}
Test("toml config edit: a plain row changes its own line only", _TCWR_PlainRows)

_TCWR_NewRows() {
	AssertEqual("", _TCWR_Mismatches([
		["[s]`na = 2`nz = 1`n", "[s]`nz = 1`n", _TCWR_Set("s", "a", 2)],
		["[s]`nz = 1`n[n]`nb = 1`n", "[s]`nz = 1", _TCWR_Set("n", "b", 1)],
		["[n.a]`nx = 1`ny = 2`n[n.b]`nx = 1`n", "", [_TCWR_Set("n.b", "x", 1), _TCWR_Set("n.a", "y", 2), _TCWR_Set("n.a", "x", 1)]],
		['["n.a"]`n"x.y" = 1`n', "", _TCWR_Set('"n.a"', "x.y", 1)],
		["k = 1`n", "", _TCWR_Set("", "k", 1)], ["# c`nk = 1`n[z]`nx=1`n", "# c`n[z]`nx=1`n", _TCWR_Set("", "k", 1)],
		["[s]`na.b = 1`na.c = 3`nz = 2`n", "[s]`na.b = 1`nz = 2`n", _TCWR_Set("s.a", "c", 3)],
		["[s]`na.b = 1`nz = 1`na.d = 1`na.c = 3`na.e = 4`nq = 1`n", "[s]`na.b = 1`nz = 1`na.d = 1`nq = 1`n",
			[_TCWR_Set("s.a", "e", 4), _TCWR_Set("s.a", "c", 3)]],
		["[s]`na.b = 1`na.c = 3`nq = 1`n", "[s]`na.b = 1`na.d = 1`nq = 1`n", [_TCWR_Set("s.a", "c", 3), _TCWR_Delete("s.a", "d")]],
		["[s]`na.c = 3`nq = 1`n", "[s]`na.b = 1`nq = 1`n", [_TCWR_Set("s.a", "c", 3), _TCWR_Delete("s.a", "b")]],
		["a.b = 1`na.c = 2`n[z]`n", "a.b = 1`n[z]`n", _TCWR_Set("a", "c", 2)],
		["[s]`n[s.a]`nb.d = 2`nb.c.e = 1`n", "[s]`n[s.a]`nb.c.e = 1`n", _TCWR_Set("s.a.b", "d", 2)],
		["[s.a]`nb.d = 2`nb.c.e = 1`n[s]`n", "[s.a]`nb.c.e = 1`n[s]`n", _TCWR_Set("s.a.b", "d", 2)],
		["[[r]]`nx = 1`n[s]`na = 1`nz = 1`n", "[[r]]`nx = 1`n[s]`nz = 1`n", _TCWR_Set("s", "a", 1)],
		["[s]`na = 1`nx = 1`n[[s.r]]`ny = 1`n", "[s]`nx = 1`n[[s.r]]`ny = 1`n", _TCWR_Set("s", "a", 1)],
		["[Tap.other]`nq = 1`n[tap.keys]`nc = 1`nb = 1`n", "[Tap.other]`nq = 1`n[tap.keys]`nb = 1`n", _TCWR_Set("tap.keys", "c", 1)]]), "every row gives its stated file")
}
Test("toml config edit: a new row joins its deepest owner or opens one table", _TCWR_NewRows)

_TCWR_AdmissionParses() {
	for Vector in [["", [_TCWR_Set("n", "b", 1), _TCWR_Set("m", "b", 1)], 1], ["[s]`nz = 1`n", [_TCWR_Set("s", "a", 1), _TCWR_Set("n", "b", 1)], 3],
			["[s]`nz = 1`n", [_TCWR_Set("s", "z", 2)], 0], ["[s]`nz = 1`n", [], 0], ["", [_TCWR_Set("", "a", 1)], 0]]
		AssertEqual(Vector[3], TOML_BuildConfigDocumentCandidate(Vector[1], Vector[2], [])["header_admission_parses"], "case " . A_Index)
}
Test("toml config edit: new headers are admitted together, one by one only after a refusal", _TCWR_AdmissionParses)

_TCWR_InlineMembers() {
	Source := 't = { a = 1, "b.c" = 2, s = "x", m = { k = 1 } } # c`n'
	AssertEqual("", _TCWR_Mismatches([
		['t = { a = 2.5, "b.c" = 2, s = "x", m = { k = 1 } } # c`n', Source, _TCWR_Set("t", "a", 2.5)],
		['t = { a = 1, "b.c" = 2, s = "y", m = { k = 1 } } # c`n', Source, _TCWR_Set("t", "s", "y")],
		['t = { a = 1, "b.c" = 2, s = "x", m = { k = 1 },n = 1 } # c`n', Source, _TCWR_Set("t", "n", 1)],
		['t = { a = 1, "b.c" = 2, s = "x", m = { k = 1 },n = 1,o = 2 } # c`n', Source, [_TCWR_Set("t", "o", 2), _TCWR_Set("t", "n", 1)]],
		['t = { "b.c" = 2, s = "x", m = { k = 1 } } # c`n', Source, _TCWR_Delete("t", "a")],
		['t = { a = 1, "b.c" = 2, s = "x" } # c`n', Source, _TCWR_Remove("t", "m")],
		['t = { a = 1, "b.c" = 2, s = "x", m = { k = 2 } } # c`n', Source, _TCWR_Set("t.m", "k", 2)],
		['t = { a = 1, "b.c" = 2, s = "x", m = { k = 1,j = 3 } } # c`n', Source, _TCWR_Set("t.m", "j", 3)],
		["t = {a = 2}`n", "t = { a = 1 }`n", _TCWR_Set("", "t", Map("a", 2))], ["unchanged", Source, _TCWR_Delete("t", "z")],
		["t = { }`n", "t = { a = 1 }`n", _TCWR_Delete("t", "a")], ["t = {k = 1}`n", "t = {}`n", _TCWR_Set("t", "k", 1)],
		["t = { m = { k = 1} }`n", "t = { m = { } }`n", _TCWR_Set("t.m", "k", 1)],
		["t = { m.k = 2 }`n", "t = { m.k = 1 }`n", _TCWR_Set("t.m", "k", 2)],
		["t = { m = {}}`n", "t = { m.k = 1 }`n", _TCWR_Delete("t.m", "k")],
		["t = { a = 1, m.j = 2 }`n", "t = { a = 1, m.k = 1, m.j = 2 }`n", _TCWR_Delete("t.m", "k")],
		["t = { a = 1 # keep`n  }`n", "t = { a = 1, # keep`n b = 2 }`n", _TCWR_Delete("t", "b")],
		["t = {  # note`n b = 2 }`n", "t = { a = 1 # note`n, b = 2 }`n", _TCWR_Delete("t", "a")],
		["t = { a = 1, # keep`n c = 3 }`n", "t = { a = 1, # keep`n b = 2 }`n", [_TCWR_Delete("t", "b"), _TCWR_Set("t", "c", 3)]],
		["[s]`nt = { a = 2 }`n", "[s]`nt = { a = 1 }`n", _TCWR_Set("s.t", "a", 2)]]), "every row gives its stated file")
}
Test("toml config edit: an inline table changes one member and keeps the others' text", _TCWR_InlineMembers)

_TCWR_InlineRefusals() {
	Source := 't = { a = 1, "b.c" = 2, b = true, m = { k = 1 }, d.e = 1 }`n'
	AssertEqual("", _TCWR_Mismatches([
		["refused: An inline table takes only a number at t.a", Source, _TCWR_Set("t", "a", "x")],
		["refused: An inline table takes only a number at t.a", Source, _TCWR_Set("t", "a", [1])],
		["refused: An inline table takes only a boolean at t.b", Source, _TCWR_Set("t", "b", 1)],
		['refused: An inline table cannot hold the literal key of t."b.c"', Source, _TCWR_Set("t", "b.c", 3)],
		['refused: An inline table cannot hold the literal key of t.""', Source, _TCWR_Set("t", "", 3)],
		["refused: An inline table holds t.a in another spelling", Source, _TCWR_Set("t", "A", 2)],
		["refused: An inline table holds t.a in another spelling", Source, _TCWR_Set("T", "a", 2)],
		["refused: An inline table keeps the container at t.m whole", Source, _TCWR_Set("t", "m", 1)],
		["refused: An inline table keeps the container at t.m whole", Source, _TCWR_Delete("t", "m")],
		["refused: An inline table takes no new container at t.n", Source, _TCWR_Set("t", "n", Map())],
		["refused: An inline table takes no new container at t.n", Source, _TCWR_Set("t", "n", [])],
		["refused: An inline table has no exact parent for t.z.k", Source, _TCWR_Set("t.z", "k", 1)],
		["refused: An inline table has no exact parent for t.d.k", Source, _TCWR_Set("t.d", "k", 1)]]), "every row gives its stated file")
}
Test("toml config edit: an inline table refuses what would reshape it", _TCWR_InlineRefusals)

_TCWR_DottedRows() {
	AssertEqual("", _TCWR_Mismatches([
		['a.b = "x"`n', "a.b = 1`n", _TCWR_Set("a", "b", "x")], ["a . b = 2`n", "a . b = 1`n", _TCWR_Set("a", "b", 2)],
		["[s]`na.b = 2`n", "[s]`na.b = 1`n", _TCWR_Set("s.a", "b", 2)], ["[s]`na.c = 2`n", "[s]`na.b = 1`na.c = 2`n", _TCWR_Delete("s.a", "b")],
		["[s]`n", "[s]`na.b = [1]`n", _TCWR_Remove("s.a", "b")],
		["refused: A dotted key takes only a number at a.b", "a.b = 1`n", _TCWR_Set("a", "b", [1])],
		["refused: A dotted key takes only a number at s.a.b", "[s]`na.b = 1`n", _TCWR_Set("s.a", "b", "x")],
		["refused: A dotted key takes only a string at s.a.b", '[s]`na.b = "y"`n', _TCWR_Set("s.a", "b", 1)],
		["refused: A dotted key keeps the container at s.a.b whole", "[s]`na.b = [1]`n", _TCWR_Set("s.a", "b", [2])],
		["refused: A dotted key keeps the container at s.a.b whole", "[s]`na.b = [1]`n", _TCWR_Delete("s.a", "b")],
		['refused: A dotted key cannot hold the literal key of a."x.y"', "a.'x.y' = 1`n", _TCWR_Set("a", "x.y", 2)],
		["refused: A dotted key holds s.a.b in another spelling", "[s]`na.b = 1`n", _TCWR_Set("s.A", "b", 2)]]), "every row gives its stated file")
}
Test("toml config edit: a dotted line keeps its spelling, its place and its type", _TCWR_DottedRows)

_TCWR_WholeTables() {
	AssertEqual("", _TCWR_Mismatches([
		["[s]`nt = 5`n", "[s]`n[s.t]`nx = 1`n", _TCWR_Set("s", "t", 5)],
		["refused: No header owns the table at s.t, so no row can replace it", "[s]`nt.x = 1`n", _TCWR_Set("s", "t", 5)],
		["[s]`n", "[s]`nt.x = 1`n", _TCWR_Delete("s", "t")], ["[s]`n[z]`n", "[s]`n[s.t]`nx = 1`n[s.t.u]`ny = 1`n[z]`n", _TCWR_Delete("s", "t")],
		["[s]`nt = [1]`n", "[[s.t]]`nx = 1`n[[s.t]]`nx = 2`n", _TCWR_Set("s", "t", [1])],
		["[o]`nz = 1`n", "[[s.t]]`nx = 1`n[o]`nz = 1`n", _TCWR_Delete("s", "t")],
		["unchanged", "[s.t]`nx = 1`n", _TCWR_Set("s", "t", Map("x", 1))],
		["[o]`nz = 1`n[s]`nt = {x = 2}`n", "[s.t]`nx = 1`n[s.t.u]`ny = 1`n[o]`nz = 1`n", _TCWR_Set("s", "t", Map("x", 2))],
		["[o]`nz = 1`n[p.c]`nx = 2`n", "[p.a]`nx = 1`n[p.b]`ny = 1`n[o]`nz = 1`n", _TCWR_Set("p.c", "x", 2), "p"],
		["[pq]`nz = 1`n", "[p]`nx = 1`n[pq]`nz = 1`n", [], "p"], ["unchanged", "[p]`nx = 1`n", [], "q"],
		["[a]`nt = {}`nq = 1`n", "[a]`nq = 1`n[a.t.x]`nv = 1`n", _TCWR_Set("a", "t", Map()), "a.t.x"]]), "every row gives its stated file")
}
Test("toml config edit: replacing a table takes its headers and nothing else", _TCWR_WholeTables)

_TCWR_CaseTwins() {
	Leaves(Name) => "refused: Case twins in the source leave " . Name . " without one destination"
	AssertEqual("", _TCWR_Mismatches([
		["a.B = 1`na.b = 3`n", "a.B = 1`na.b = 2`n", _TCWR_Set("a", "b", 3)],
		[Leaves("x"), "X = 1`nx = 2`n", _TCWR_Set("", "x", 3)], [Leaves("x"), "X = 1`nx = 2`n", _TCWR_Delete("", "x")],
		["X = 1`n", "X = 1`nx = 2`n", _TCWR_Remove("", "x")],
		[Leaves("s.c"), "[S]`na = 1`n[s]`nb = 1`n", _TCWR_Set("s", "c", 1)],
		["[S.o]`nx = 1`n[s.k]`ny = 2`n", "[S.o]`nx = 1`n[s.k]`ny = 1`n", _TCWR_Set("s.k", "y", 2)],
		["unchanged", "X = 1`nx = 2`n", _TCWR_Set("", "x", 2)]]), "every row gives its stated file")
	try {
		_TCWR_Build("[S]`nb = 1`n[s]`nb = 2`n", [_TCWR_Set("s", "b", 1)])
		Named := "accepted"
	} catch ValueError as Err
		Named := Err.HasOwnProp("CaseTwinSetting") ? Err.CaseTwinSetting : "unnamed"
	AssertEqual("s.b", Named, "the refusal names the setting to clean up")
}
Test("toml config edit: a twin is refused only where it hides the destination", _TCWR_CaseTwins)

_TCWR_BatchRefusals() {
	Type := "TypeError: Delete must be the Integer 0 or 1"
	Opaque := "ValueError: Cannot retain an unclassified configuration source record"
	Collides := "ValueError: Configuration update collides with a retained scalar or array"
	_TLSB_Rows(_TCWR_Build, [
		["ValueError: Two configuration rows address s.x", "", [_TCWR_Set("s", "x", 1), _TCWR_Set("s", "x", 1)]],
		["ValueError: Two configuration rows address S.x", "[S]`nx = 0`n", [_TCWR_Set("s", "x", 1), _TCWR_Set("S", "x", 1)]],
		["ValueError: A configuration row replaces the parent of a.x.y", "", [_TCWR_Set("a.x", "y", 1), _TCWR_Set("a", "x", Map())]],
		["ValueError: A configuration row replaces the parent of a.x.y", "", [_TCWR_Set("a", "x", Map()), _TCWR_Set("a.x", "y", 1)]],
		[Type, "", [{ Section: "s", Key: "x", Value: 1, Delete: 2 }]], [Type, "", [{ Section: "s", Key: "x", Delete: "1" }]],
		[Type, "", [{ Section: "s", Key: "x", Value: 1, Delete: -1 }]],
		[Collides, "a = 1`n", [_TCWR_Set("a", "x", 1)]], [Collides, "[[r]]`nx = 1`n", [_TCWR_Set("r", "y", 1)]],
		[Collides, "[[r]]`n[r.k]`nx = 1`n", [_TCWR_Set("r.k", "x", 2)]],
		[Opaque, "junk`n", []], [Opaque, "[s]`njunk`n", [_TCWR_Set("s", "x", 1)]],
		["ValueError: A configuration namespace replacement cannot own the root", "[s]`n", [], ""],
		["TypeError: Configuration update keys must be strings", "", [_TCWR_Set("s", 5, 1)]],
		["ValueError: The text source contains an unpaired UTF-16 surrogate.", "", [_TCWR_Set(Chr(0xD800), "x", 1)]],
		["ValueError: The text source contains an unpaired UTF-16 surrogate.", "", [_TCWR_Set("s", Chr(0xD800), 1)]]])
	Snapshot(Expected) => TOML_BuildConfigDocumentCandidate("[a]`n", [], [], Expected)["content"]
	_TLSB_Rows(Snapshot, [["s:[a]`n", "[a]`n"], ["ValueError: source changed before preparing the batch", "[A]`n"],
		["ValueError: source changed before preparing the batch", ""]])
}
Test("toml config edit: an ambiguous batch or a moved source is refused whole", _TCWR_BatchRefusals)

_TCWR_InlineParents() {
	_TLSB_Rows(_TOML_ConfigInlineCanInsert, [
		["i:1", "{ a = 1 }", ["b"]], ["i:1", "{}", ["b"]], ["i:0", "{}", ["b", "c"]], ["i:0", "{ a = 1 }", ["a"]],
		["i:1", "{ a = { x = 1 } }", ["a", "b"]], ["i:0", "{ a = 1 }", ["a", "b"]], ["i:0", "{ a = { x = 1 } }", ["a", "x"]],
		["i:1", "{ a.b = { x = 1 } }", ["a", "b", "c"]], ["i:0", "{ a.b = 1 }", ["a"]], ["i:0", "{ a.b = 1 }", ["a", "c"]],
		["i:1", " `r`n{ a = 1 }`t", ["b"]], ["i:0", "[1]", ["b"]], ["i:0", "{ a = { x = 1 } }", ["a", "b", "c"]]])
	_TLSB_Rows(_TOML_ConfigScalarKind, [["s:", Map()], ["s:", []], ["s:boolean", TOML_Bool(1)], ["s:number", 1], ["s:number", 1.5], ["s:string", "1"]])
}
Test("toml config edit: a new inline member needs a brace of its own parent", _TCWR_InlineParents)

_TCWR_InlineSpans() {
	Before := Map("a", 1), After := Map("a", 2)
	Edit := (Raw, Old, New, Owned := Map()) => _TOML_ConfigInlineValue(Raw, Old, New, ["t"], Owned)
	Span := "ValueError: An inline source span is not its exact typed member"
	_TLSB_Rows(Edit, [["s: { a = 2 } # c", " { a = 1 } # c", Before, After], ["s: {a = 2} # c", " { a = 1 } # c", Before, After, Map("t", true)],
		["s: 5 # c", " 1 # c", 1, 5], ["s: 1 # c", " 1 # c", 1, 1], [Span, "{ a = 3 }", Before, After], [Span, " # c", 1, 2]])
	_TLSB_Rows(_TOML_ConfigInlineAssignment, [["s:t = 5`n", "t = 1`n", { Value: 1, Path: ["t"] }, 5, Map()],
		["ValueError: A configuration inline assignment lost its source delimiter", "t`n", { Value: 1, Path: ["t"] }, 5, Map()]])
}
Test("toml config edit: an inline edit proves its span before writing", _TCWR_InlineSpans)

_TCWR_PathNames() {
	AssertEqual('a."b.c".""', _TOML_ConfigPathName(["a", "b.c", ""]))
	AssertEqual("", _TOML_ConfigPathName([]))
	_TLSB_Rows(_TOML_ConfigPath, [["[]", ""], ["[s:a|s:b.c]", 'a."b.c"'], ["[s:a|s:x.y]", "a", "x.y"], ["[s:k]", "", "k"], ["[s:]", "", ""]])
	_TLSB_Rows(_TOML_ConfigPathUnder, [["i:1", ["a", "b"], ["a"]], ["i:1", ["a"], ["a"]], ["i:1", ["a"], []], ["i:0", ["a"], ["a", "b"]],
		["i:0", ["A"], ["a"]], ["i:0", ["b", "a"], ["a"]], ["i:0", ["a", "c"], ["a", "b"]]])
}
Test("toml config edit: paths render, resolve and nest by exact segments", _TCWR_PathNames)

_TCWR_NoOps() {
	Tree := Map("a", Map("k", 2), "A", Map("k", 3))
	NoOp := (Section, Key, Value, Record) => _TOML_DocumentUpdatesAreNoOp(Tree, Tree, [Record], 0, 0, [{ Section: Section, Key: Key, Value: Value }], [])
	Row := (Section, Key, Value) => { NativeSection: Section, NativeKey: Key, Value: Value }
	_TLSB_Rows(NoOp, [["i:1", "a", "k", 2, Row("a", "k", 2)], ["i:0", "a", "k", 2, Row("a", "k", 3)], ["i:1", "a", "k", 2, Row("A", "k", 3)],
		["i:1", "a", "k", 2, Row("a", "K", 3)], ["i:0", "a", "k", 9, Row("A", "k", 9)]])
}
Test("toml config edit: an update that is there already is told by the exact case of its table and key", _TCWR_NoOps)
