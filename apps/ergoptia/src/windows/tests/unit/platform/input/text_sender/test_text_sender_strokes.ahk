; tests/unit/platform/input/text_sender/test_text_sender_strokes.ahk

; ==============================================================================
; MODULE: TextSender keystrokes, as the windows and the driver receive them
; DESCRIPTION:
; Every spelling of a modifier, the layout's own AltGr, sustained presses and
; their release after a failure, the chords pressed alone, and which of these
; the hotstring buffers and CapsWord are told about.
; ==============================================================================

#Requires AutoHotkey v2.0



; Runs Body with every way out recorded, in order: "batch:" for the Input mode,
; "event:" for SendEvent, "declared:" for the hotstring buffers and "capsword:"
; for CapsWord. Refuse, when given, tells which keys the system refuses.
; @returns {Map} "out" (the records joined by a space), "answer" and "log".
_TSST_Run(Body, Refuse := 0) {
	global _AHK_SendBatch, _AHK_SendEvent
	SavedBatch := _AHK_SendBatch, SavedEvent := _AHK_SendEvent
	Out := "", Answer := ""
	Note(Way, Keys) {
		Out .= (Out == "" ? "" : " ") . Way . ":" . Keys
		if Refuse && Refuse.Call(Keys)
			throw Error("refused by the system")
	}
	Declared(Payload, SendFn) {
		Out .= (Out == "" ? "" : " ") . "declared"
		SendFn.Call()
	}
	try {
		_AHK_SendBatch := (Keys) => Note("batch", Keys)
		_AHK_SendEvent := (Keys) => Note("event", Keys)
		HS_RunSyntheticInputTransaction.DefineProp("Call",
			{Call: (Self, Payload, SendFn) => Declared(Payload, SendFn)})
		CapsWordAutoOffObserveKeystroke.DefineProp("Call",
			{Call: (Self, Payload) => Out .= " capsword:" . Payload})
		Text := _INTS_LogOf(() => Answer := Body.Call())
	} finally {
		HS_RunSyntheticInputTransaction.DeleteProp("Call")
		CapsWordAutoOffObserveKeystroke.DeleteProp("Call")
		_AHK_SendBatch := SavedBatch, _AHK_SendEvent := SavedEvent
	}
	return Map("out", Out, "answer", Answer, "log", Text)
}

; Runs Body as if the layout in front had this AltGr: "plain" (right Alt is Alt),
; "azerty" (right Alt is AltGr and brings a left Ctrl), "kana" (its own key,
; sent as vkDF) or "unread" (its own key, which the probe could not name).
_TSST_OnLayout(Layout, Body) {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE, _TextSenderKeyIsDown
	SavedKana := _ALTGR_KANA_FIXUP, SavedProbe := _ALTGR_LAYOUT_PROBE, SavedDown := _TextSenderKeyIsDown
	try {
		_TextSenderKeyIsDown := (*) => false
		_ALTGR_KANA_FIXUP := Layout == "kana" || Layout == "unread"
		_ALTGR_LAYOUT_PROBE := Map("altgr_vk", Layout == "kana" ? 0xDF : 0,
			"altgr_level", Layout == "azerty")
		return Body.Call()
	} finally
		_ALTGR_KANA_FIXUP := SavedKana, _ALTGR_LAYOUT_PROBE := SavedProbe, _TextSenderKeyIsDown := SavedDown
}

; What one declared keystroke leaves in the records of _TSST_Run.
_TSST_Declared(Keys) {
	return "declared batch:" . Keys . " capsword:" . Keys
}

_TSST_EveryModifierName() {
	Symbols := Map("^", ["ctrl", "lctrl", "rctrl"], "+", ["shift", "lshift", "rshift"],
		"!", ["alt", "lalt", "ralt"], "#", ["cmd", "win", "lwin", "rwin"])
	for Symbol, Names in Symbols {
		for Name in Names {
			Expected := _TSST_Declared(Symbol . "{a}")
			AssertEqual(Expected, _TSST_Run(TextPressKey.Bind("a", Name))["out"], Name . " as text")
			AssertEqual(Expected, _TSST_Run(TextPressKey.Bind("a", [Name]))["out"], Name . " in a list")
		}
	}
}
Test("text sender: every name of a modifier presses that modifier (text-sender-strokes)",
	_TSST_EveryModifierName)

_TSST_UnknownNames() {
	Done := _TSST_Run(() => TextPressKey("a", "bogus Shift"))
	AssertEqual(_TSST_Declared("+{a}"), Done["out"], "the names it knows are still pressed")
	AssertContains(Done["log"], "unknown modifier token 'bogus' for key 'a'")
	Done := _TSST_Run(() => TextPressKey("a", ["bogus", "Shift"]))
	AssertEqual(_TSST_Declared("+{a}"), Done["out"])
	AssertContains(Done["log"], "unknown modifier token 'bogus' in the modifiers of 'a'")
}
Test("text sender: a modifier it does not know is reported and left out (text-sender-strokes)",
	_TSST_UnknownNames)

_TSST_BlindWord() {
	AssertEqual(_TSST_Declared("{Blind}+{a}"),
		_TSST_Run(() => TextPressKey("a", "Shift `tBlind"))["out"], "a tab around a word is no part of it")
	Blind := true
	Words := _TextSenderModifierWords("Shift", &Blind)
	AssertEqual("Shift", Words[1])
	AssertFalse(Blind, "the caller's earlier answer does not stay")
}
Test("text sender: Blind is read from the modifier text, each time (text-sender-strokes)", _TSST_BlindWord)

_TSST_AltGrOfTheLayout() {
	global _TextSenderKeyIsDown
	HeldAltGr() {
		_TextSenderKeyIsDown := (Name) => Name == "SC138"
		return TextPressKey("e", ["AltGr"])
	}
	Done := _TSST_OnLayout("kana", () => _TSST_Run(HeldAltGr))
	AssertEqual(_TSST_Declared("{e}"), Done["out"], "an AltGr already held is not released")
	for Mods in [["AltGr"], "AltGr"] {
		Done := _TSST_OnLayout("unread", _TSST_Run.Bind(TextPressKey.Bind("e", Mods)))
		AssertEqual("", Done["out"], "nothing is typed without the AltGr that was asked")
		AssertEqual(false, Done["answer"], "and the caller learns it")
		AssertContains(Done["log"], "no virtual key to send; 'e' was not sent")
	}
}
Test("text sender: an AltGr the layout cannot send types nothing (text-sender-strokes)", _TSST_AltGrOfTheLayout)

_TSST_SustainedEdges() {
	; [layout, key, direction, what goes out]
	Rows := [["plain", "RAlt", "Down", "batch:{RAlt Down}"],
		["azerty", "RAlt", "Down", "event:{RAlt Down}"],
		["azerty", "RAlt", "Up", "event:{RAlt Up}"],
		["azerty", "LCtrl", "Down", "batch:{LCtrl Down}"],
		["kana", "RAlt", "Down", "batch:{RAlt Down}"],
		["kana", "SC138", "Down", "batch:{Blind}{vkDF Down}"],
		["kana", "SC138", "Up", "batch:{Blind}{vkDF Up}"],
		["kana", "LShift", "Up", "batch:{LShift Up}"],
		["plain", "SC138", "Down", "batch:{SC138 Down}"]]
	for Row in Rows {
		for Key in [Row[2], [Row[2]]] {
			Done := _TSST_OnLayout(Row[1], _TSST_Run.Bind(TextPressKey.Bind(Key, Row[3])))
			AssertEqual(Row[4], Done["out"], Row[1] . " " . Row[2] . " " . Row[3])
			AssertEqual(true, Done["answer"])
			AssertEqual("", Done["log"], "a press that went out reports nothing")
		}
	}
}
Test("text sender: a held key goes out by the way its layout needs (text-sender-strokes)", _TSST_SustainedEdges)

_TSST_UnsendableEdge() {
	for Key in ["SC138", ["SC138"], ["SC138", "LShift"]] {
		Loud := _TSST_OnLayout("unread", _TSST_Run.Bind(TextPressKey.Bind(Key, "Down")))
		AssertEqual("", Loud["out"], "neither it nor what follows is pressed")
		AssertEqual(false, Loud["answer"])
		AssertContains(Loud["log"], "no virtual key to send; 'SC138' Down was not sent")
		Quiet := _TSST_OnLayout("unread", _TSST_Run.Bind(TextPressKey.Bind(Key, "Down", false)))
		AssertEqual(false, Quiet["answer"])
		AssertEqual("", Quiet["log"], "a caller that reports by itself is not doubled")
	}
}
Test("text sender: a held AltGr the layout cannot send is refused (text-sender-strokes)", _TSST_UnsendableEdge)

_TSST_KeyThatIsNoKey() {
	Done := _TSST_Run(() => TextPressKey(["", "LShift"], "Down"))
	AssertEqual("batch:{LShift Down}", Done["out"], "an empty name in a list is no key")
	AssertEqual(true, Done["answer"])
	Pressed := _TSST_Run(_TSST_PressAMap)
	AssertEqual("", Pressed["out"], "only a name or a list of names is pressed")
}
_TSST_PressAMap() {
	try TextPressKey(Map("LShift", "LShift"), "Down")
}
Test("text sender: a held key is a name or a list of names (text-sender-strokes)", _TSST_KeyThatIsNoKey)

_TSST_FailureNames() {
	Refuse := (*) => true
	; [what is pressed, the name of the operation in the report]
	Rows := [[() => TextPressKey("LCtrl", "Down"), "sustained key Down"],
		[() => TextPressKey(["LCtrl"], "Up"), "modifier Up"],
		[() => TextEraseChars(1), "erase character"],
		[() => _TextSenderSendBatch("{a}"), "batch send"]]
	for Row in Rows {
		Done := _TSST_Run(Row[1], Refuse)
		AssertEqual(false, Done["answer"], Row[2])
		AssertContains(Done["log"], "[TextSender] " . Row[2] . " failed for '")
		AssertContains(Done["log"], "refused by the system")
	}
	Done := _TSST_Run(() => TextPressKey("LCtrl", "Down", false), Refuse)
	AssertEqual(false, Done["answer"])
	AssertEqual("", Done["log"], "a quiet press leaves the report to its caller")
}
Test("text sender: a refused key names the operation that failed (text-sender-strokes)", _TSST_FailureNames)

; Presses Keys with Transaction as its record; the key named Refused fails.
_TSST_Transaction(Keys, Direction, Refused, Transaction) {
	return _TSST_Run(() => TextPressKey(Keys, Direction, true, Transaction),
		(Sent) => InStr(Sent, "{" . Refused . " " . Direction . "}"))
}

_TSST_FailedDownIsUndone() {
	Record := {}
	Done := _TSST_Transaction(["LCtrl", "LAlt", "LShift"], "Down", "LShift", Record)
	AssertEqual("batch:{LCtrl Down} batch:{LAlt Down} batch:{LShift Down} batch:{LAlt Up} batch:{LCtrl Up}",
		Done["out"], "what was pressed is released, the last one first")
	AssertEqual(2, Record.SentKeys.Length)
	AssertEqual("LShift", Record.FailedKey)
	AssertEqual("LShift", Record.AttemptedKey, "the refused key may still have reached Windows")
	AssertEqual(0, Record.RollbackFailedKeys.Length)
	Record := {}
	Done := _TSST_OnLayout("azerty", () => _TSST_Transaction(["RAlt", "LShift"], "Down", "LShift", Record))
	AssertEqual("event:{RAlt Down} batch:{LShift Down} event:{RAlt Up}", Done["out"],
		"a key is released by the way it was pressed")
}
Test("text sender: a combination that fails half-way is released (text-sender-strokes)",
	_TSST_FailedDownIsUndone)

_TSST_ReleaseThatFails() {
	global _ALTGR_LAYOUT_PROBE
	Record := {}
	Done := _TSST_Run(() => TextPressKey(["LCtrl", "LShift"], "Down", true, Record),
		(Sent) => Sent == "{LShift Down}" || Sent == "{LCtrl Up}")
	AssertContains(Done["log"], "modifier rollback failed for '{LCtrl Up}'")
	; The layout changes while the keys go down: its AltGr has no key to send anymore.
	LosesItsAltGr(Sent) {
		_ALTGR_LAYOUT_PROBE := Map("altgr_vk", 0, "altgr_level", false)
		return Sent == "{LShift Down}"
	}
	Record := {}
	Done := _TSST_OnLayout("kana",
		() => _TSST_Run(() => TextPressKey(["SC138", "LShift"], "Down", true, Record), LosesItsAltGr))
	AssertEqual("batch:{Blind}{vkDF Down} batch:{LShift Down}", Done["out"], "an empty release is not sent")
	AssertEqual(1, Record.RollbackFailedKeys.Length, "the owner learns which key may still be held")
	AssertEqual("SC138", Record.RollbackFailedKeys[1])
}
Test("text sender: a release that cannot go out is left to the owner (text-sender-strokes)",
	_TSST_ReleaseThatFails)

_TSST_WhoReleases() {
	; [the owner's record, whether the sender releases]
	for Row in [[{DeferRollback: 1}, false], [{DeferRollback: 0}, true], [{DeferRollback: 2}, true],
			[{DeferRollback: "1"}, true]] {
		Done := _TSST_Transaction(["LCtrl", "LShift"], "Down", "LShift", Row[1])
		AssertEqual(Row[2], InStr(Done["out"], "{LCtrl Up}") > 0, "DeferRollback " . Row[1].DeferRollback)
		AssertEqual("LCtrl", Row[1].SentKeys[1])
	}
	Record := {}
	Done := _TSST_Transaction(["LCtrl", "LShift"], "Up", "LShift", Record)
	AssertEqual("batch:{LCtrl Up} batch:{LShift Up}", Done["out"], "a failed release releases nothing again")
	AssertEqual("", Record.AttemptedKey, "no key can be down after a refused release")
	Record := {}
	_TSST_OnLayout("unread", () => _TSST_Run(() => TextPressKey(["SC138"], "Down", false, Record)))
	AssertEqual("SC138", Record.FailedKey)
	AssertEqual("", Record.AttemptedKey, "a key with nothing to send never reached Windows")
}
Test("text sender: the owner that asks for it releases by itself (text-sender-strokes)", _TSST_WhoReleases)

_TSST_CleanTransaction() {
	Record := {}
	AssertEqual(true, _TSST_Run(() => TextPressKey(["LCtrl"], "Down", true, Record))["answer"])
	AssertTrue(Record.HasOwnProp("AttemptedKey"), "the owner reads it after every press")
	AssertEqual("", Record.AttemptedKey)
	AssertEqual(true, _TSST_Run(() => TextPressKey(["LCtrl", "LShift"], "Up"))["answer"],
		"a caller without a record presses too")
}
Test("text sender: a combination that went out leaves nothing to settle (text-sender-strokes)",
	_TSST_CleanTransaction)

_TSST_KeepsTheHook() {
	Nested() {
		Inner := TextSenderKeepingHook(() => TextPressKey("LShift", "Up"))
		TextPressKey("LCtrl", "Up")
		return Inner ? "both" : "none"
	}
	Done := _TSST_Run(() => TextSenderKeepingHook(Nested))
	AssertEqual("event:{Blind}{LShift Up} event:{Blind}{LCtrl Up}", Done["out"],
		"each edge goes out alone, and the inner request does not end the outer one")
	AssertEqual("both", Done["answer"], "the caller gets the answer of what it ran")
	AssertEqual("batch:{LShift Up}", _TSST_Run(() => TextPressKey("LShift", "Up"))["out"],
		"the batch comes back afterwards")
}
Test("text sender: edges that must miss no key are sent one by one (text-sender-strokes)", _TSST_KeepsTheHook)

_TSST_WhatIsDeclared() {
	; [what is pressed, what goes out]
	Rows := [[() => TextPressKey("Enter", []), _TSST_Declared("{Enter}")],
		[() => TextPressKey("Enter", ""), _TSST_Declared("{Enter}")],
		[() => TextPressKey("c", ["Ctrl"]), _TSST_Declared("^{c}")],
		[() => TextSelectBack(3), _TSST_Declared("+{Left 3}")],
		[() => TextPressKeyFed("Space"), "batch:{Space}"],
		[() => TextEraseChars(1), "batch:{Backspace}"],
		[() => TextSendMenuMask(), "batch:{Blind}{" . A_MenuMaskKey . "}"]]
	for Index, Row in Rows {
		Done := _TSST_Run(Row[1])
		AssertEqual(Row[2], Done["out"], "case " . Index)
		AssertEqual(true, Done["answer"], "case " . Index)
	}
}
Test("text sender: the buffers learn of a key press, never of the driver's own edits (text-sender-strokes)",
	_TSST_WhatIsDeclared)

_TSST_SelectAndErase() {
	for Count in [-1, "2", 1.5] {
		Refusal := ""
		try TextSelectBack(Count)
		catch ValueError as Err
			Refusal := Err.Message
		AssertContains(Refusal, "non-negative integer count")
	}
	Done := _TSST_Run(() => TextSelectBack(0))
	AssertEqual("", Done["out"], "nothing to select presses nothing")
	AssertEqual(true, Done["answer"])
	AssertEqual(_TSST_Declared("+{Left 1}"), _TSST_Run(() => TextSelectBack(1))["out"])
	AssertEqual("", _TSST_Run(() => TextEraseChars(0))["out"])
	Mask := _TSST_Run(() => TextSendMenuMask(), (*) => true)
	AssertEqual(false, Mask["answer"])
	AssertEqual("", Mask["log"], "a mask that did not go out is no error of the user's key")
}
Test("text sender: a selection counts whole characters (text-sender-strokes)", _TSST_SelectAndErase)

_TSST_ChordAlone() {
	; [the chord's modifiers, what goes out]
	for Row in [[["Ctrl"], "{Blind+!#}^{Insert}"], [["Shift"], "{Blind^!#}+{Insert}"],
			[["Alt", "Win"], "{Blind^+}!#{Insert}"], [[], "{Blind^+!#}{Insert}"],
			[["Ctrl", "Shift", "Alt", "Win"], "{Blind}^+!#{Insert}"]] {
		Done := _TSST_Run(TextPressChordAlone.Bind("Insert", Row[1]))
		AssertEqual(_TSST_Declared(Row[2]), Done["out"], "every other modifier is lifted")
		AssertEqual(true, Done["answer"])
	}
	Done := _TSST_OnLayout("unread", () => _TSST_Run(() => TextPressChordAlone("e", ["AltGr"])))
	AssertEqual("", Done["out"])
	AssertEqual(false, Done["answer"])
}
Test("text sender: a chord pressed alone lifts every other modifier (text-sender-strokes)", _TSST_ChordAlone)

_TSST_PortNames() {
	AssertEqual(_TSST_Declared("^{c}"), _TSST_Run(() => ADAPTER_TEXT_SENDER["pressKey"].Call("c", ["Ctrl"]))["out"])
	AssertEqual("batch:{Backspace}", _TSST_Run(() => ADAPTER_TEXT_SENDER["eraseChars"].Call(1))["out"])
	Sent := _INTS_WithSender(() => ADAPTER_TEXT_SENDER["send"].Call("x", Map("mode", "direct"), 0))
	AssertEqual("x", Sent[1])
}
Test("text sender: the port gives its three methods under their names (text-sender-strokes)", _TSST_PortNames)

_TSST_SendLevel() {
	global _AHK_SendBatch
	Saved := _AHK_SendBatch, Level := -1
	Previous := A_SendLevel
	try {
		_AHK_SendBatch := (*) => Level := A_SendLevel
		SendLevel(2)
		TextPressKey("LShift", "Up")
		AssertEqual(0, Level, "the driver's own hooks must not see it")
		AssertEqual(2, A_SendLevel, "the calling hotkey gets its level back")
	} finally {
		SendLevel(Previous)
		_AHK_SendBatch := Saved
	}
}
Test("text sender: every key goes out below the driver's own hooks (text-sender-strokes)", _TSST_SendLevel)
