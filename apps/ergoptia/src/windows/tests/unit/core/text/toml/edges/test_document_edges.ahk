; tests/unit/core/text/toml/edges/test_document_edges.ahk

; ==============================================================================
; MODULE: Edges of the Document Reader
; DESCRIPTION:
; What the reader of a whole TOML text answers at its limits: control characters
; in comments, numbers no setting can hold, the line a fault is on, and the work
; it saves on the plain lines nearly every file is made of.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\read_write_rules\toml_rule_helpers.ahk

; How many characters of a text the reader had to look at one at a time.
_TDOE_SlowSteps(Text) => _TFRB_Counted(() => TOML_ParseDocument(Text)).Get("toml.document_slow_steps", "none")

_TDOE_NativeRuns() {
	_TLSB_Rows(_TDOE_SlowSteps, [["i:0", "a line that assigns nothing"], ["i:0", "`n`n`n"],
		["i:0", 'x = { a = 1, b = "c" }'], ["i:0", 'x = "y"`nz = [1]`n'], ["i:1", "z = [1, 2]`n"]])
}
Test("toml document: plain lines are read in native runs (document-edges)", _TDOE_NativeRuns)

_TDOE_Values() {
	Wide := "9999999999999999999"
	_TLSB_Rows(TOML_ParseDocument, [
		["{c=i:2}", "# a" . Chr(11) . "[b`nc = 2"], ["ValueError: A TOML key contains an invalid escape", '["\q"]'],
		["ValueError: Empty TOML array member", "x = [1,, ]"], ["ValueError: Empty TOML array member", "x = [1,,2]"],
		["ValueError: line 2: an integer is outside the signed 64-bit range", "`nx = " . Wide],
		["ValueError: line 3: an integer is outside the signed 64-bit range", "a = 1`n`nx = [" . Wide . "] # c"],
		["ValueError: line 1: an integer is outside the signed 64-bit range", 'x = a"b"' . Wide]])
	_TLSB_Rows(TOML_ParseHotstringDocument, [["{x=s:" . Wide . "}", "x = " . Wide], ["{x=s:" . Wide . "}", "x = " . Wide . " # c"]])
	_TLSB_Rows(_TOML_DocumentValue, [['s:#a"', '#a"'], ['s:"a#', '"a#'], ['s:x"a"', 'x"a"'], ["s:", '""']])
	Integer(Raw) {
		Answer := _TOML_ReadInteger(Raw, &Value)
		return Answer . " " . _TLSB_Show(Value)
	}
	_TLSB_Rows(Integer, [["s:1 s:", "0x8000000000000000"], ["s:1 i:9223372036854775807", "0x7FFFFFFFFFFFFFFF"], ["s:0 s:", "0b2"], ["s:0 s:", "a"]])
}
Test("toml document: a value is read as written or its line is named (document-edges)", _TDOE_Values)

_TDOE_Faults() {
	Fault(Source) {
		try TOML_ParseDocument(Source)
		catch as Err
			return TOML_DocumentFault(Source, Err)
		return "read"
	}
	_TLSB_Rows(Fault, [["s:line 1: Unbalanced TOML document container", "x = ]"], ["s:line 4: Unbalanced TOML document container", "a = 1`n`n# c`nb = ]`nc = 2"],
		["s:line 2: Duplicate TOML semantic assignment", "a = 1`na = 2`nb = 3"], ["s:line 2: an integer is outside the signed 64-bit range", "a = 1`nb = 9999999999999999999"]])
}
Test("toml document: a fault names its line and never the text (document-edges)", _TDOE_Faults)

_TDOE_SharedType() {
	TOML_ParseDocumentShared("5")
	_TLSB_Rows(TOML_ParseDocumentShared, [["TypeError: TOML document source must be a String", 5]])
	_TLSB_Rows(_TOML_ValueKind, [["s:unknown", {}], ["s:number", 1.5], ["s:boolean", TOML_Bool(1)]])
	_TLSB_Rows(TOML_SameValue, [["i:0", {}, {}]])
}
Test("toml document: a number is no text, whatever was read before (document-edges)", _TDOE_SharedType)

; The writer proves its own result before a byte of the user's file is replaced. Each
; step here answers wrongly once: the save must be refused, never carried out.
_TDOE_LostSteps() {
	Edited(Source, Section, Key, Value) => TOML_BuildConfigDocumentCandidate(Source, [_TCWR_Set(Section, Key, Value)], [])["content"]
	Inline(Raw, Before, After) => _TOML_ConfigInlineValue(Raw, Before, After, ["t"], Map())
	Old := Map("a", 1, "b", 2), New := Map("a", 1, "b", 9), Array1 := Map("r", [Map("x", 1)])
	Admitted() => _TOML_AdmitForeignTableArrays("[[r]]`nx = 1`n", Array1, Map(), Map(), "", [], [])
	Hotstrings := 'hotstrings = { terminators = [], a = 1 }`n'
	ParentAdmitted() => (Document := TOML_ParseDocument(Hotstrings, , &Physical),
		_TOML_AdmitInlineTerminatorParent(Hotstrings, Document, Physical, Map(), Map(), "", [_TCWR_Set("hotstrings", "a", 2)], []))
	Lost := false
	for Row in [
		["a line written under another name", Map("TOML_RenderKey", (*) => "q"), Edited.Bind("[s]`nz = 1`n", "s", "z", 2),
			"The physical configuration candidate differs from its requested semantic model"],
		["a new line whose table is gone", Map("_TOML_ConfigLastDottedSibling", (*) => (Lost := true, 0), "_TOML_ConfigPathName", (Parts) => Lost ? (Lost := false, "gone") : (Func.Prototype.Call)(_TOML_ConfigPathName, Parts)),
			Edited.Bind("[s]`nz = 1`n", "s", "a", 2), "A configuration update lost its physical table owner"],
		["an array changed in passing", Map("_TOML_RetainForeignRecords", (*) => "[[r]]`nx = 2`n"), Admitted, "The canonical TOML candidate changed a foreign table array"],
		["an array gone in passing", Map("_TOML_RetainForeignRecords", (*) => ""), Admitted, "The canonical TOML candidate changed a foreign table array"],
		["a parent written as another", Map("_TOML_RetainForeignRecords", (*) => "hotstrings = { a = 7 }`n"), ParentAdmitted, "The inline parent changed outside its requested members"],
		["a container without braces", Map("_TOML_DocumentValue", (*) => Old), Inline.Bind("'x'", Old, New), "An inline container lost its physical braces"],
		["an empty member", Map("_TOML_DocumentValue", (*) => Old), Inline.Bind("{ a = 1, , b = 2 }", Old, New), "An inline source has an empty member"],
		["a member without a value", Map("_TOML_DocumentValue", (*) => Old), Inline.Bind("{ a }", Old, New), "An inline member has no exact assignment delimiter"],
		["a member that reads as nothing", Map("_TOML_DocumentToken", (*) => ""), () => _TOML_DocumentValue("[1]"), "Empty TOML array member"],
	]
		AssertEqual(Row[4], _TDOE_Refusal(Row[2], Row[3]), Row[1])
}
; What Work refuses while each function of Answers answers what its value says.
_TDOE_Refusal(Answers, Work) {
	try _LMDB_Watching(Answers, (Log) => Work.Call())
	catch ValueError as Err
		return Err.Message
	return "carried out"
}
Test("toml document: a save whose own step went wrong is refused (document-edges)", _TDOE_LostSteps)

_TDOE_Containers() {
	Table := Map("a", []), Arrays := Map()
	Enter() => _TOML_DocumentContainer(Table, ["a"], 1, Arrays, Map())
	Said := []
	loop 2 {
		try Enter()
		catch ValueError as Err
			Said.Push(Err.Message)
		Arrays[Table["a"]] := true
	}
	AssertEqual("TOML header crosses an ordinary array|TOML table array has no current owner", Said[1] . "|" . Said[2])
	Table["a"].Push(Map("k", 1))
	AssertEqual(1, Enter()["k"], "a table array lends its last table")
	; An array that is no table array gives no authority to leave it out.
	_LMDB_Watching(Map("_TOML_ForeignArrayRoots", (*) => [["a"]]), (Log) =>
		AssertFalse(_TOML_AdmitForeignTableArrays("a = 1`n", Map("a", 1), Map("a", 1), Map(), "", [], [])))
}
Test("toml document: only a table array lends a table (document-edges)", _TDOE_Containers)

_TDOE_NamespaceUnderAValue() {
	Result := TOML_BuildConfigDocumentCandidate("[a.b.c]`nx = 1`n", [_TCWR_Set("", "a", 1)], ["a.b.c"])
	AssertEqual("a = 1`n", Result["content"], "the value takes the place of the namespace removed below it")
}
Test("toml document: a namespace removed under a new value leaves the value alone (document-edges)", _TDOE_NamespaceUnderAValue)
