; tests/unit/hotstrings/engine/engine/test_insertion_policy.ahk

; ==============================================================================
; MODULE: Insertion Policy (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/insertion_policy_vectors.json through
; the Windows policy (the vectors of the Windows applications: this driver holds
; no other system's names), then plays the plans through the deferred output
; owner: a multi-line expansion in a chat application is one paste and never an
; Enter, with or without a clipboard to borrow (insertion-policy).
; ==============================================================================

#Requires AutoHotkey v2.0

; The vector count the three drivers' replayers are written for.
global _TIP_VECTOR_COUNT := 116

; Writes steps the way the corpus spells them.
_TIP_Spell(Steps) {
	Out := []
	for Step in Steps {
		if Step.Has("line_break")
			Out.Push("break:" . Step["line_break"])
		else if Step.Has("key")
			Out.Push("key:" . Step["key"]["id"])
		else
			Out.Push(Step["route"] . ":" . Step["text"])
	}
	return _TIP_Join(Out)
}

_TIP_Join(Items) {
	Joined := ""
	for Item in Items
		Joined .= (A_Index > 1 ? " | " : "") . Item
	return Joined
}

_TIP_Vectors() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\insertion_policy_vectors.json", "UTF-8"))
	AssertEqual(_TIP_VECTOR_COUNT, Corpus["vectors"].Length, "the corpus holds another number of vectors")
	Replayed := 0
	for Vector in Corpus["vectors"] {
		if (Vector["platform"] != "windows")
			continue
		Replayed += 1
		Parts := InsertionPolicyParts(SendKeysParseOutput(Vector["output"])["tokens"])
		Typable := Vector.Get("untypable", false) ? (*) => false : 0
		Steps := InsertionPolicyPlan(InsertionPolicyRule(Vector["app"]), Parts, Typable)
		AssertEqual(_TIP_Join(Vector["steps"]), _TIP_Spell(Steps), Vector["id"] . ": steps")
		for Step in Steps {
			if (Step.Get("route", "") == "paste") {
				AssertEqual(_TIP_Join(Vector["typed"]), _TIP_Spell(Step["typed"]), Vector["id"] . ": typed steps")
				break
			}
		}
	}
	Assert(Replayed > 30, "the Windows vectors were replayed")
}
Test("insertion policy: the shared vectors of the Windows applications (insertion-policy)", _TIP_Vectors)

; A registered output is a Send string by the time it fires.
_TIP_SendStrings() {
	for Output, Expected in Map(
			"a{Enter}b", "paste:a`nb",
			"1 + 1 = 2 ! #{Enter}~^{{}x{}}", "paste:1 + 1 = 2 ! #`n~^{x}") {
		Payload := SendKeysOutputPayload(SendKeysParseOutput(Output))
		Steps := InsertionPolicyPlan(InsertionPolicyRule("WhatsApp.exe"), InsertionPolicyPartsOfSend(Payload))
		AssertEqual(Expected, _TIP_Spell(Steps), Output . ": the Send string reads back as the output")
	}
	AssertEqual(0, InsertionPolicyPartsOfSend("^v"), "a hand-written modifier is not text")
	AssertEqual(0, InsertionPolicyPartsOfSend("{Ctrl down}c{Ctrl up}"), "nor is a held key")
	Parts := InsertionPolicyPartsOfSend("a{Left 2}")
	AssertEqual("{Left 2}", Parts[2]["key"], "another key keeps its Send text")
}
Test("insertion policy: a registered Send string gives its text and line breaks back (insertion-policy)",
	_TIP_SendStrings)

_TIP_KeepsTheBurst() {
	Default := InsertionPolicyRule("notepad++.exe")
	AssertEqual(0, HSE_InsertionSteps(Default, "bonjour", true), "short text in an ordinary application")
	AssertEqual(0, HSE_InsertionSteps(Default, 'x""{Left}', false), "a caret move after its text")
	AssertEqual(0, HSE_InsertionSteps(Default, "ls{Enter}", false), "a line that ends on Enter")
	AssertTrue(HSE_InsertionSteps(Default, "a{Enter}b", false) is Array, "a line break inside the text")
	AssertTrue(HSE_InsertionSteps(InsertionPolicyRule("slack.exe"), "abc", true) is Array,
		"an application that loses fast keys")
	AssertEqual(0, HSE_InsertionSteps(InsertionPolicyRule("mstsc.exe"), "a{Enter}b", false),
		"a remote desktop keeps its keys")
}
Test("insertion policy: only the expansions that need it leave the atomic burst (insertion-policy)",
	_TIP_KeepsTheBurst)

_TIP_ChatMetadata(Hwnd, Pid) {
	return Map("Exe", "WhatsApp.Root.exe", "Class", "fixture", "Title", "WhatsApp")
}

; Plays an output through the deferred owner in WhatsApp.
; @param Output {String} The Send string.
; @param ClipboardWorks {Boolean} Whether SendInstant may paste.
; @param Tail {String} The end character to replay.
; @returns {String} What the recorder received, in order.
_TIP_Play(Output, ClipboardWorks, Tail := "") {
	global _SendHook, _THTO_Runner
	SavedHook := _SendHook
	Received := []
	Record(Name, First, Second := "", *) {
		if (Name == "SendInstant") {
			if ClipboardWorks
				Received.Push("paste(" . StrReplace(First, "`r`n", "/") . ")" . (Second != "" ? "+" . Second : ""))
			return ClipboardWorks
		}
		Received.Push(First)
		return true
	}
	try {
		_THTO_Reset()
		OutputHostResolverConfigure(_THTO_IdentityProbe, _TIP_ChatMetadata)
		Rule := InsertionPolicyRule("WhatsApp.Root.exe")
		Owner := _THTO_MakeOwner()
		Owner["Backspaces"] := 2
		Owner["InsertionRule"] := Rule
		Owner["InsertionSteps"] := HSE_InsertionSteps(Rule, Output, false)
		Owner["InsertionTail"] := Tail
		_SendHook := Record
		AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map, "the owner is admitted")
		AssertEqual(0, Received.Length, "nothing goes out in the key callback")
		AssertTrue(_THTO_Runner.Call() ? true : false, "the output commits")
	} finally {
		_SendHook := SavedHook
		_PrefixCancelRender() ; a committed output schedules a preview
		_THTO_Reset()
	}
	return _TIP_Join(Received)
}

_TIP_NeverSendsTheMessage() {
	AssertEqual("{BackSpace}{BackSpace} | paste(a/b)", _TIP_Play("a{Enter}b", true),
		"the erase, then one paste")
	AssertEqual("{BackSpace}{BackSpace} | a+{Enter}b", _TIP_Play("a{Enter}b", false),
		"without a clipboard the line breaks are Shift+Enter")
	AssertEqual("{BackSpace}{BackSpace} | paste(ok/)", _TIP_Play("ok{Enter}", true),
		"an Enter that ends the output is a line break too")
	AssertEqual("{BackSpace}{BackSpace} | paste(a/b) | {Text}`n", _TIP_Play("a{Enter}b", true, "`n"),
		"the Enter the user typed is still theirs")
	AssertEqual("{BackSpace}{BackSpace}{Text}abc ", _TIP_Play("abc", true, " "),
		"a short text is typed, its end character after it")
	AssertEqual("{BackSpace}{BackSpace} | paste(a/b) | {Left}+{Enter}", _TIP_Play("a{Enter}b{Left}{Enter}", true),
		"a key after the paste is a key of its own")
}
Test("insertion policy: an expansion in a chat application never presses a bare Enter (insertion-policy)",
	_TIP_NeverSendsTheMessage)

_TIP_StopsWhenTheTargetChanged() {
	global _SendHook, _THTO_Runner
	SavedHook := _SendHook
	Received := []
	try {
		_THTO_Reset()
		OutputHostResolverConfigure(_THTO_IdentityProbe, _TIP_ChatMetadata)
		Rule := InsertionPolicyRule("WhatsApp.Root.exe")
		Owner := _THTO_MakeOwner()
		Owner["InsertionRule"] := Rule
		Owner["InsertionSteps"] := HSE_InsertionSteps(Rule, "a{Enter}b", false)
		Owner["InsertionTail"] := ""
		; The erase goes out, then another window takes the focus.
		Record(Name, *) {
			global _THTO_Identity
			Received.Push(Name)
			_THTO_Identity := Map("Hwnd", 9, "Pid", 9)
			return true
		}
		_SendHook := Record
		AssertTrue(_HSE_BeginOwnedTerminalTransaction(Owner, _THTO_Schedule) is Map, "the owner is admitted")
		_THTO_Runner.Call()
		AssertEqual("SendInsertionResult", _TIP_Join(Received), "the paste never reaches the other window")
	} finally {
		_SendHook := SavedHook
		_PrefixCancelRender() ; a committed output schedules a preview
		_THTO_Reset()
	}
}
Test("insertion policy: a window that changed during the output receives nothing more (insertion-policy)",
	_TIP_StopsWhenTheTargetChanged)

_TIP_Template() {
	Ops := [Map("text", "a"), Map("key", "enter", "line_break", true), Map("text", "b"), Map("key", "enter")]
	Planned := HsTplPlanOperations(Ops, InsertionPolicyRule("slack.exe"))
	AssertEqual(2, Planned.Length, "the lines are one paste, then the key")
	AssertEqual("a`r`nb", Planned[1]["paste"], "{enter} is a line break")
	AssertEqual("enter", Planned[2]["key"], "{key:enter} still presses Enter")
	Planned := HsTplPlanOperations([Map("key", "enter", "line_break", true)], InsertionPolicyRule("slack.exe"))
	AssertEqual("shift+enter", Planned[1]["key"], "a line break alone is the application's chord")
}
Test("insertion policy: a template's line break is not its Enter key (insertion-policy)", _TIP_Template)

OutputHostResolverConfigure()
