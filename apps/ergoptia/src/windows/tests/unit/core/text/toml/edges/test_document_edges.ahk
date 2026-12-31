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
