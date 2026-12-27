; packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_toml.ahk

; ==============================================================================
; MODULE: Layer File Reader Tests
; DESCRIPTION:
; The strict reader of layers.toml: every spelling the format takes, and every
; line it refuses with the number of that line. A line this reader skipped would
; be a key that silently stops working.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk

; A document as text: name=value pairs in name order, tables in braces.
_LYT_Text(Table) {
	Out := ""
	for Name, Value in Table {
		Shown := Value is Map ? _LYT_Text(Value) : Value is TOML_Bool ? (Value.Value ? "true" : "false")
			: Value is String ? "'" . Value . "'" : Type(Value) . " " . Value
		Out .= (A_Index == 1 ? "" : ", ") . Name . "=" . Shown
	}
	return "{" . Out . "}"
}

; What the loader says of a file it cannot read as TOML.
_LYT_Refusal(Text) => TestLayerAnswer(KeymapLayers_Load("windows", TestLayerContext(), Text))





; =====================================
; =====================================
; ======= 1/ Accepted spellings =======
; =====================================
; =====================================

_LYT_AcceptedLines() {
	Rows := [
		["a = 1", "{a=Integer 1}"], ["a=+12", "{a=Integer 12}"], ["a = -3 # note", "{a=Integer -3}"], ["a = 0", "{a=Integer 0}"],
		["a = 1_000", "{a=Integer 1000}"], ["a = 123456789012345", "{a=Integer 123456789012345}"],
		["a = 123_456_789_012_345", "{a=Integer 123456789012345}"],
		["a = 1.5", "{a=Float 1.5}"], ["a = -0.25#x", "{a=Float -0.25}"], ["a = 2.5e1", "{a=Float 25.0}"], ["a = 1E+2", "{a=Float 100.0}"],
		["a = true", "{a=true}"], ["a = false # off", "{a=false}"],
		['a = "x # y" # note', "{a='x # y'}"], ['a = ""', "{a=''}"], ['a = "\"\\\t\u00e9\U0001F600"', "{a='" . '"\`té' . Chr(0x1F600) . "'}"],
		["a = 'C:\n' # raw", "{a='C:\n'}"], ["a = ''", "{a=''}"],
		['"b c" = 1', "{b c=Integer 1}"], ['"\u0041.x"`t=`t1', "{A.x=Integer 1}"], ["'q\n' = 1", "{q\n=Integer 1}"],
		["b-C_9 = 1", "{b-C_9=Integer 1}"], ["`t a = 1 `t", "{a=Integer 1}"], ["  # note", "{}"], ["`n`n", "{}"],
		["a = 1`r`nb = 2`r`n", "{a=Integer 1, b=Integer 2}"], [Chr(0xFEFF) . "a = 1", "{a=Integer 1}"]]
	for Row in Rows
		AssertEqual(Row[2], _LYT_Text(_KL_ParseToml(Row[1])), "line " . A_Index . ": " . Row[1])
}
Test("layer file: each accepted spelling reads as its value", _LYT_AcceptedLines)

_LYT_AcceptedTables() {
	Rows := [
		["top = 1`n[a]`nx = 1`n[b]`nx = 2", "{a={x=Integer 1}, b={x=Integer 2}, top=Integer 1}"],
		["[ a `t. b ] # note`nx = 1", "{a={b={x=Integer 1}}}"],
		["[a.b.c]`nx = 1`n[a.b]`ny = 2`n[a]`nz = 3", "{a={b={c={x=Integer 1}, y=Integer 2}, z=Integer 3}}"],
		["[a]`nx = 1`n[a.b]`nx = 2`n[a.c]`nx = 3", "{a={b={x=Integer 2}, c={x=Integer 3}, x=Integer 1}}"],
		['"a.b" = 1`n[a]`nb = 2', "{a={b=Integer 2}, a.b=Integer 1}"],
		['"a b" = 1`n[a]`nb = 2', "{a={b=Integer 2}, a b=Integer 1}"],
		["[ab]`nc = 1`n[a]`nbc = 2`n[a.b]`nc = 3", "{a={b={c=Integer 3}, bc=Integer 2}, ab={c=Integer 1}}"]]
	for Row in Rows
		AssertEqual(Row[2], _LYT_Text(_KL_ParseToml(Row[1])), "file " . A_Index)
}
Test("layer file: tables nest, reopen their parents and keep their own keys", _LYT_AcceptedTables)





; ================================
; ================================
; ======= 2/ Refused lines =======
; ================================
; ================================

_LYT_RefusedLines() {
	Unsupported := "unsupported value (a layer file holds strings, integers, floats and booleans)"
	Control := "control characters other than tab are not allowed"
	Pair := "expected a table header or a key = value pair"
	Rows := [
		["a = 1`n`n b" . Chr(1) . " = 2", 3, Control], ["a = 1`rb = 2", 1, Control], ["a = 1`r`r`n", 1, Control],
		["a = '" . Chr(127) . "'", 1, Control], ["# x" . Chr(7), 1, Control],
		["# x`n[[a]]", 2, "arrays of tables are not part of the layer-file format"],
		["`n[a", 2, "malformed table header"], ["[a..b]", 1, "malformed table header"], ['["a"]', 1, "malformed table header"],
		["[a] x", 1, "malformed table header"], ["[]", 1, "malformed table header"],
		["`njust words", 2, Pair], ["= 1", 1, Pair], ["a.b = 1", 1, Pair],
		["a = [1]", 1, Unsupported], ["`na = {b = 1}", 2, Unsupported], ["a = ", 1, Unsupported], ["a = 01", 1, Unsupported],
		["a = 1_", 1, Unsupported], ["a = 1.", 1, Unsupported], ["a = True", 1, Unsupported], ['a = "x', 1, Unsupported],
		['a = "x" y', 1, Unsupported], ["a = 'x' y", 1, Unsupported], ["a = 2024-01-02", 1, Unsupported],
		["`na = 1234567890123456", 2, "an integer has at most 15 digits"],
		["a = 1`n[b]`na = 1`na = 2", 4, "'a' is defined twice"], ['a = 1`n"a" = 2', 2, "'a' is defined twice"],
		["[a.b]`n[a]`nb = 1", 3, "'b' is defined twice"],
		["[a.b.c]`n[a]`nb = 1", 3, "'b' is defined twice"],
		["[a]`n[a.b]`n[a]", 3, "this table is defined twice"],
		["[a]`n[b]`n[a]", 3, "this table is defined twice"], ["[a.b]`n[a.b]", 2, "this table is defined twice"],
		["a = 1`n[a]", 2, "'a' is already a value, not a table"], ["a = 1`n[a.b]", 2, "'a' is already a value, not a table"],
		["[a]`nb = 1`n[a.b]", 3, "'b' is already a value, not a table"],
		['`na = "\q"', 2, "invalid escape sequence in a string"], ['a = "\u00g0"', 1, "invalid escape sequence in a string"],
		['"\q" = 1', 1, "invalid escape sequence in a string"],
		['`na = "\ud800"', 2, "TOML string contains an unsupported Unicode scalar."],
		['"\u0000" = 1', 1, "TOML string contains an unsupported Unicode scalar."]]
	for Row in Rows
		AssertEqual("toml_invalid||||: line " . Row[2] . ": " . Row[3], _LYT_Refusal(Row[1]), "file " . A_Index)
}
Test("layer file: each line outside the format is refused with its number", _LYT_RefusedLines)
