; tests/unit/platform/input/text_sender/test_text_sender_sendinput_failure.ahk

; ============================================================================== 
; MODULE: TextSender SendInput Failure Containment Tests
; DESCRIPTION:
; A failed low-level SendInput must not escape from a keyboard-facing adapter
; method.  In particular, a partially sent multi-modifier Down transaction must
; release every earlier modifier instead of leaving it logically held.
; ============================================================================== 

#Requires AutoHotkey v2.0

_TSSIF_AlwaysFail(*) {
    throw Error("injected SendInput failure")
}

global _TSSIF_SentKeys := []

_TSSIF_FailSecondModifier(Keys) {
    global _TSSIF_SentKeys
    _TSSIF_SentKeys.Push(Keys)
    if (Keys = "{LShift Down}")
        throw Error("injected second modifier failure")
}

_TSSIF_FailSecondModifierAndRollback(Keys) {
	global _TSSIF_SentKeys
	_TSSIF_SentKeys.Push(Keys)
	if (Keys = "{LShift Down}" or Keys = "{LCtrl Up}")
		throw Error("injected second modifier/rollback failure")
}

_TSSIF_AdapterMethodsContainSendInputFailure() {
    global _AHK_SendBatch
    Previous := _AHK_SendBatch
    try {
        _AHK_SendBatch := _TSSIF_AlwaysFail
        Err := "", ContractThrew := false
        try {
            TextEraseChars(1)
            TextPressKey("Tab", "Shift")
        } catch as Failure {
            ContractThrew := true
            Err := Failure.Message
        }
        AssertFalse(ContractThrew,
            "TextEraseChars/TextPressKey must contain injected SendInput failures: " . Err)
    } finally {
        _AHK_SendBatch := Previous
    }
}
Test("TextSender: keyboard-facing SendInput failures are contained",
    _TSSIF_AdapterMethodsContainSendInputFailure)

_TSSIF_HoldFailureRollsBackEarlierModifiers() {
	global _AHK_SendBatch, _TSSIF_SentKeys
    Previous := _AHK_SendBatch
    try {
		_TSSIF_SentKeys := []
		_AHK_SendBatch := _TSSIF_FailSecondModifier
        Ok := TextPressKey(["LCtrl", "LShift"], "Down")
        AssertEqual(false, Ok, "a failed modifier Down transaction must report failure")
		AssertEqual("{LCtrl Down}", _TSSIF_SentKeys[1], "the first modifier should be sent before the injected failure")
		AssertEqual("{LShift Down}", _TSSIF_SentKeys[2], "the failing modifier send must be attempted exactly once")
		AssertEqual("{LCtrl Up}", _TSSIF_SentKeys[3], "a failed multi-key Down must roll back earlier modifiers in reverse order")
		AssertEqual(3, _TSSIF_SentKeys.Length, "rollback must not issue unrelated key injections")
    } finally {
        _AHK_SendBatch := Previous
    }
}
Test("TextSender: failed multi-modifier Down rolls back already-held keys",
    _TSSIF_HoldFailureRollsBackEarlierModifiers)

_TSSIF_HoldRollbackFailureIsReportedToOwner() {
	global _AHK_SendBatch, _TSSIF_SentKeys
	Previous := _AHK_SendBatch
	try {
		_TSSIF_SentKeys := []
		_AHK_SendBatch := _TSSIF_FailSecondModifierAndRollback
		Outcome := {}
		Ok := TextPressKey(["LCtrl", "LShift"], "Down", false, Outcome)
		AssertEqual(false, Ok,
			"a failed modifier Down transaction must preserve the boolean failure contract")
		AssertEqual("LShift", Outcome.FailedKey,
			"the owner must learn which Down transition was rejected")
		AssertEqual(1, Outcome.RollbackFailedKeys.Length,
			"the owner must receive every compensating Up that was not proven")
		AssertEqual("LCtrl", Outcome.RollbackFailedKeys[1],
			"the exact earlier Down whose rollback failed must remain identifiable")
	} finally {
		_AHK_SendBatch := Previous
	}
}
Test("TextSender AHK-03: failed modifier rollback is reported to its owner",
	_TSSIF_HoldRollbackFailureIsReportedToOwner)

_TSSIF_EmptySustainedKeyHasBooleanFailureContract() {
	AssertEqual(false, TextPressKey("", "Down"),
		"TextPressKey must return false, not an empty implicit value, when a synthetic Down is rejected")
	AssertEqual(false, TextPressKey("", "Up"),
		"TextPressKey must return false, not an empty implicit value, when a synthetic Up is rejected")
}
Test("TextSender AHK-03: rejected sustained keys preserve the boolean sender contract",
	_TSSIF_EmptySustainedKeyHasBooleanFailureContract)

; Direct-mode text goes through SendText, which a contested low-level hook can
; make throw. TextSend must contain it, report the failure to its caller and
; log it, never let it escape into the keyboard-facing caller.
_TSSIF_DirectSendTextFailureIsContained() {
	global _AHK_SendText, _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Previous := _AHK_SendText
	SavedSink := _LOGGER_TEST_SINK, SavedRepeat := _LOGGER_REPEAT_ENABLED
	SavedKey := _LOGGER_DEDUP_KEY, SavedCount := _LOGGER_DEDUP_COUNT
	Results := [], Logs := []
	try {
		_AHK_SendText := _TSSIF_AlwaysFail
		LoggerSetTestSink((Line) => Logs.Push(Line))
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Escaped := false
		try TextSend("abc", Map("mode", "direct"), (Ok, Detail := "") => Results.Push([Ok, Detail]))
		catch
			Escaped := true
		AssertFalse(Escaped, "a direct-mode SendText failure must not escape TextSend")
	} finally {
		_AHK_SendText := Previous
		_LOGGER_TEST_SINK := SavedSink, _LOGGER_REPEAT_ENABLED := SavedRepeat
		_LOGGER_DEDUP_KEY := SavedKey, _LOGGER_DEDUP_COUNT := SavedCount
	}
	AssertEqual(1, Results.Length, "the caller hears the outcome once")
	AssertFalse(Results[1][1], "the caller is told the text was not sent")
	AssertContains(Results[1][2], "injected SendInput failure", "the caller is told why")
	Logged := 0
	for Line in Logs {
		if InStr(Line, "[ERROR] [TextSender]") && InStr(Line, "direct-mode SendText failed")
			Logged += 1
	}
	AssertEqual(1, Logged, "the failure is logged as an error")
}
Test("TextSender: a direct-mode SendText failure is contained, reported and logged",
	_TSSIF_DirectSendTextFailureIsContained)

; The driver's default send mode is Event, for the gestures' Click; a batch send
; switches to the Input mode for its own call and gives the thread its mode
; back, also when the send throws (text-sender-batch-mode).
_TSSIF_BatchSendScopesInputMode() {
	Seen := []
	Record(Keys) => Seen.Push(Keys . "@" . A_SendMode)
	Fail(Keys) {
		Seen.Push(Keys . "@" . A_SendMode)
		throw Error("injected batch failure")
	}
	Previous := A_SendMode
	SendMode("Event")
	try {
		TextSender_SendBatch("{Text}ab", Record)
		AssertEqual("{Text}ab@Input", Seen[1], "the batch goes out in the Input mode")
		AssertEqual("Event", A_SendMode, "the thread gets its Event mode back")
		Threw := false
		try TextSender_SendBatch("^v", Fail)
		catch as Err
			Threw := Err.Message == "injected batch failure"
		AssertTrue(Threw, "a failed send reaches the caller unchanged")
		AssertEqual("^v@Input", Seen[2])
		AssertEqual("Event", A_SendMode, "a failed send restores the mode too")
	} finally SendMode(Previous)
}
Test("TextSender: a batch send scopes the Input mode to its own call (text-sender-batch-mode)",
	_TSSIF_BatchSendScopesInputMode)

; AutoHotkey takes its keyboard hook out for a batch, and a key struck then has no
; hotkey: Caps Lock struck again as its own tap typed Backspace locked the capitals.
_TSSIF_LoneKeyKeepsTheHook() {
	Sent := []
	Record(Keys) => Sent.Push(A_SendMode . " " . Keys)
	Cases := Map(
		"{Blind}{BackSpace}", "Event", "{BackSpace}", "Event", "{LCtrl Down}", "Event",
		"{Blind}{SC138 Up}", "Event", "{Blind}{vkE8}", "Event",
		"^{BackSpace}", "Input", "{Blind}^{c}", "Input", "{BackSpace 3}", "Input", "+{Left 2}", "Input",
		"{BackSpace}{Enter}", "Input", "{Text}a", "Input", "{Text}", "Input", "{Blind}", "Input",
		"a", "Input", "^v", "Input", "{Blind^+}{Insert}", "Input", "", "Input")
	Previous := A_SendMode
	; The mode a key would keep if the sender did not choose one.
	SendMode("Play")
	try {
		for Keys, Mode in Cases {
			TextSender_SendKeys(Keys, Record)
			AssertEqual(Mode . " " . Keys, Sent.Pop(), "one key keeps the hook, several stay together")
			AssertEqual("Play", A_SendMode, "the thread gets its mode back")
		}
	} finally SendMode(Previous)
	AssertEqual(0, Sent.Length)
}
Test("TextSender: one key goes out with the keyboard hook in place (lone-key-keeps-hook)",
	_TSSIF_LoneKeyKeepsTheHook)
