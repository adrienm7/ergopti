; tests/unit/core/text/test_decoding_edges.ahk

; ==============================================================================
; MODULE: Decoding Edges
; DESCRIPTION:
; Inputs next to the shortcuts of the JSON and TOML readers, where a wrong shortcut
; gives another value than the plain reading.
; ==============================================================================

#Requires AutoHotkey v2.0


_TxDe_SelectedMembers() {
	Members := JsonObjectMembers('{"wanted": true, "other": 2}', ["wanted"])
	AssertTrue(Members.Has("wanted"), "the selected member is decoded")
	AssertEqual("Integer", Type(Members["wanted"]), "a selected boolean is a plain boolean")
	AssertEqual(1, Members["wanted"])
}
Test("decoding edges: a selected member keeps its key and its boolean value", _TxDe_SelectedMembers)

_TxDe_BareValueWithQuotes() {
	AssertEqual('1"x"', _TOML_DocumentValue('1"x"'), "a bare value is kept whole")
}
Test("decoding edges: a bare value holding a quoted part is not decoded as a string", _TxDe_BareValueWithQuotes)

_TxDe_LineWithoutAssignment() {
	AssertEqual(7, _ParseEntryPriority("priority", 7), "no assignment, no priority of its own")
	Message := ""
	try HS_EntryLineAction('"action = x"')
	catch as Err
		Message := Err.Message
	AssertContains(Message, "no assignment")
}
Test("decoding edges: an entry line without an assignment is read as such", _TxDe_LineWithoutAssignment)

_TxDe_ScalarOnThePath() {
	Resolved := _TOML_ConfigResolveSpelling(Map("a", 5), ["a", "b"])
	AssertFalse(Resolved["twin"], "a value on the path is no case twin")
}
Test("decoding edges: a value where a table is expected is no case twin", _TxDe_ScalarOnThePath)

_TxDe_RecoveredHeader() {
	Path := A_Temp . "\ergopti_recovered_header_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	FileAppend("[a]`nk = [`n[b]`n", Path, "UTF-8-RAW")
	try AssertTrue(ParseTomlFile(Path).Has("b"), "the header that ends a lost array opens its section")
	finally FileDelete(Path)
}
Test("decoding edges: the header that ends an unterminated array is kept", _TxDe_RecoveredHeader)

_TxDe_HashSecondCharacter() {
	global ScriptInformation
	if !IsSet(ScriptInformation)
		ScriptInformation := Map()
	if !ScriptInformation.Has("MagicKey")
		ScriptInformation["MagicKey"] := Chr(0x2605)
	Path := A_Temp . "\ergopti_hash_trigger_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	FileAppend('[[mysec]]`n"#abc" = { output = "expanded", is_word = true, auto_expand = true, '
		. 'is_case_sensitive = true, final_result = true }`n', Path, "UTF-8-RAW")
	try {
		ResetHotstringRecorders()
		LoadExtTomlFile(Path, "test")
		AssertTrue(_LXTSM_HasTrigger("#abc"), "a trigger that starts with # is no comment")
	} finally FileDelete(Path)
}
Test("decoding edges: a hotstring whose trigger starts with a hash registers", _TxDe_HashSecondCharacter)
