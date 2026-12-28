; tests/unit/core/fs/edges/test_storage_tables.ahk

; ==============================================================================
; MODULE: Tables And Envelopes Of The Storage Adapter
; DESCRIPTION:
; The stored values of earlier versions stay in the registry: their envelope,
; a fixed prefix and a tag per type, must decode the same in every version. The
; adapter offers its functions under the names its contract test looks up.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSTT_Names() {
	Text := ""
	for Name, Fn in ADAPTER_STORAGE
		Text .= Name . "=" . Fn.Name . " "
	AssertEqual("clear=ST_Clear delete=ST_Delete get=ST_Get has=ST_Has keys=ST_Keys set=ST_Set", RTrim(Text))
}
Test("storage tables: each function is offered under its name (storage-tables)", _TSTT_Names)

_TSTT_StoredEnvelopes() {
	Prefix := "__ERGOPTI_STORAGE_V1__:"
	AssertEqual(Prefix . "s:word", _ST_EncodeValue("word"), "a text is written in its envelope")
	AssertEqual("word", _ST_DecodeValue(Prefix . "s:word"), "a text")
	AssertEqual('say "hi"', _ST_DecodeValue(Prefix . 'q:"say \"hi\""'), "a quoted text")
	AssertEqual(42, _ST_DecodeValue(Prefix . "i:42"), "an integer")
	AssertEqual(1.5, _ST_DecodeValue(Prefix . "f:1.5"), "a float")
	AssertEqual(2, _ST_DecodeValue(Prefix . "j:[1,2]").Length, "an array")
	AssertEqual("s:word", _ST_DecodeValue("s:word"), "a tag without the prefix is a plain text")
}
Test("storage tables: every envelope of an earlier version decodes the same (storage-tables)", _TSTT_StoredEnvelopes)
