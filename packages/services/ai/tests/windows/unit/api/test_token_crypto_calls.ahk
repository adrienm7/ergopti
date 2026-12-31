; tests/unit/ai/api/test_token_crypto_calls.ahk

; ==============================================================================
; MODULE: Token Crypto Calls (Windows)
; DESCRIPTION:
; What the token's sealing asks of Windows, argument by argument, and what it
; makes of an answer that holds nothing.
;
; ROOT CAUSE ENCODED:
; Without the flag that forbids a window, a sealing on a locked account waits
; for a dialog nobody sees, and an answer without bytes read as one becomes a
; key made of whatever the memory held.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ A Stand-In For Windows =======
; =========================================
; =========================================

; Runs Body while the two sealing calls are answered by Answer(In, Out), which
; returns their result; every other native call reaches the system. Returns
; what was asked: the function, then the bytes given, the purpose and the rest.
; Freed receives each address given back to Windows.
_LTCC_With(Answer, Body, Freed := []) {
	Asked := [], Names := Map()
	Library := DllCall("LoadLibraryW", "Str", "Crypt32", "Ptr")
	for Name in ["CryptProtectData", "CryptUnprotectData"]
		Names[DllCall("GetProcAddress", "Ptr", Library, "AStr", Name, "Ptr")] := Name, Names["Crypt32\" . Name] := Name
	GivenBack := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandleW", "Str", "Kernel32", "Ptr"), "AStr", "LocalFree", "Ptr")
	DllCall.DefineProp("Call", { Call: Native })
	try Body.Call()
	finally DllCall.DeleteProp("Call")
	return Asked
	Native(Self, Target, Args*) {
		if Target == GivenBack || Target == "Kernel32\LocalFree"
			Freed.Push(Args[2])
		if !Names.Has(Target)
			return (Func.Prototype.Call)(Self, Target, Args*)
		Text := Names[Target]
		for Index in [2, 6]
			Text .= "|" . StrGet(NumGet(Args[Index], A_PtrSize, "Ptr"), NumGet(Args[Index], "UInt"), "UTF-8")
		for Index in [4, 8, 10, 12]
			Text .= "|" . Args[Index]
		Asked.Push(Text)
		return Answer.Call(Args[14])
	}
}

; An answer of Size bytes at Address, whatever the call then returns.
_LTCC_Answer(Size, Address, Result, Out) {
	NumPut("UInt", Size, Out), NumPut("Ptr", Address, Out, A_PtrSize)
	return Result
}





; =============================================
; =============================================
; ======= 2/ What Is Asked And Answered =======
; =============================================
; =============================================

_LTCC_Asked() {
	Nothing := _LTCC_Answer.Bind(0, 0, 0)
	Sealed := _LTCC_With(Nothing, () => AssertEqual("", _LLM_DPAPI_Protect("clé"), "nothing sealed"))
	AssertEqual("CryptProtectData|clé|ergopti.llm.token|0|0|0|1", Sealed[1], "the token, its purpose and no window")
	Opened := _LTCC_With(Nothing, () => AssertEqual("", _LLM_DPAPI_Unprotect(CryptoBase64Encode(_LTCE_Bytes("scellé"))), "nothing opened"))
	AssertEqual("CryptUnprotectData|scellé|ergopti.llm.token|0|0|0|1", Opened[1], "the sealed bytes, the same purpose and no window")
	AssertEqual(2, Sealed.Length + Opened.Length, "each once")
}
Test("api token crypto: Windows is given the token and its purpose, and may show no window", _LTCC_Asked)

_LTCC_EmptyAnswers() {
	Held := _LTCE_Bytes("abc")
	for Row in [[3, Held.Ptr, 0, "a refusal that left an answer"], [3, 0, 1, "a size without bytes"], [0, 0, 1, "neither"]]
		Both(_LTCC_Answer.Bind(Row[1], Row[2], Row[3]), Row[4])
	Both(Answer, Message) {
		_LTCC_With(Answer, () => AssertEqual("", _LLM_DPAPI_Protect("x"), "sealing: " . Message))
		_LTCC_With(Answer, () => AssertEqual("", _LLM_DPAPI_Unprotect("YWJj"), "opening: " . Message))
	}
}
Test("api token crypto: an answer that holds nothing gives no key", _LTCC_EmptyAnswers)

; Windows may hold memory for an answer of no byte: it is given back all the same.
_LTCC_EmptyAnswerFreed() {
	Blocks := [], Freed := []
	Empty(Out) {
		Blocks.Push(DllCall("Kernel32\LocalAlloc", "UInt", 0, "UPtr", 8, "Ptr"))
		return _LTCC_Answer(0, Blocks[Blocks.Length], 1, Out)
	}
	_LTCC_With(Empty, () => AssertEqual("", _LLM_DPAPI_Protect("x"), "nothing sealed"), Freed)
	_LTCC_With(Empty, () => AssertEqual("", _LLM_DPAPI_Unprotect("YWJj"), "nothing opened"), Freed)
	AssertEqual(2, Freed.Length, "each answer is given back once")
	for Index, Block in Blocks
		AssertEqual(Block, Freed[Index])
}
Test("api token crypto: the memory of an empty answer is given back", _LTCC_EmptyAnswerFreed)

; A key that cannot be opened is told, and its envelope is never quoted.
_LTCC_FailureTold() {
	Kept := "", Refused := ""
	Envelope := LLM_API_TOKEN_DPAPI_PREFIX . "YWJj"
	Lines := _LSSC_Logged(() => (_LTCC_With(_LTCC_Answer.Bind(0, 0, 0), () => Kept := LLM_ApiToken_Decrypt(Envelope)),
		Refused := LLM_ApiToken_Decrypt(LLM_API_TOKEN_DPAPI_PREFIX . "no base64!")))
	AssertEqual(Envelope, Kept, "a sealed key is kept as it is")
	AssertEqual(false, Refused)
	; A timer of another test may write here too, so only the lines on the sealing are counted.
	Told := []
	for Line in Lines
		if InStr(Line, "DPAPI")
			Told.Push(Line)
	AssertEqual(2, Told.Length)
	AssertContains(Told[1], "DPAPI decryption failed")
	AssertContains(Told[2], "Rejected a malformed DPAPI token envelope.")
	for Line in Lines
		AssertFalse(InStr(Line, "YWJj") || InStr(Line, "base64!"), "nothing of the key is written")
}
Test("api token crypto: a key that cannot be opened is told, never quoted", _LTCC_FailureTold)

_LTCC_OneByte() {
	Real(Out) {
		; The caller frees the answer, so it is allocated as Windows does.
		Block := DllCall("Kernel32\LocalAlloc", "UInt", 0, "UPtr", 1, "Ptr")
		NumPut("UChar", 65, Block)
		return _LTCC_Answer(1, Block, 1, Out)
	}
	_LTCC_With(Real, () => AssertEqual("QQ==", _LLM_DPAPI_Protect("x"), "sealed"))
	_LTCC_With(Real, () => AssertEqual("A", _LLM_DPAPI_Unprotect("YWJj"), "opened"))
}
Test("api token crypto: an answer of one byte is an answer", _LTCC_OneByte)
