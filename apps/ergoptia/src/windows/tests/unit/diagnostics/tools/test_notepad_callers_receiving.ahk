; tests/unit/diagnostics/tools/test_notepad_callers_receiving.ahk

; ==============================================================================
; MODULE: Notepad Receiving Diagnostic Entry Point
; DESCRIPTION:
; The whole six-case run of tools/diagnostics/notepad-callers.ahk in front of a
; fake editor and driver: its receipt, and every way it refuses to give one.
; The helpers stand in test_notepad_callers.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_NPC_Main(Variant, Body, TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS) {
	_NPC_Run(["main", Variant, _NPC_Worker()], Body, TimeoutMs)
}

_NPC_Receipt(Cases) {
	static NAMES := ["llm-insertion actual_caller=LLM", "llm-incident-16-50 actual_caller=LLM",
		"llm-supplementary-tail actual_caller=LLM", "hse-ct-star actual_caller=HSE",
		"hse-uppercase actual_caller=HSE", "hse-consumed-delimiter actual_caller=HSE"]
	Text := "1..6`n"
	loop Cases
		Text .= "ok " . A_Index . " - " . NAMES[A_Index] . " phase=4 retired=1`n"
	return Text
}

_NPC_Success() {
	Body(Result) {
		AssertTrue(Result.Ended, Result.Output)
		AssertEqual(0, Result.Exit, Result.Output)
		AssertContains(Result.Output, _NPC_Receipt(6), "the six cases are reported in order")
		AssertContains(Result.Output, "state: active=0 token=106 closed=1 phase=4`ndocument: c’était`n",
			"the worker is retired and the last document is the expected one")
		Log := _NPC_Stable(Result.Output)
		for Wanted in ["rewrite=[célèbre][][déjà ][0]|begin 101 [] [célèbre]",
			"caret=16 rewrite=[Napoleon is the greatest emperor in French history][napéoléon is the][napéoléon is the][16]",
			"caret=15 rewrite=[is déjà allé.][i😀][Avant. Je sui😀][2]",
			"replacement=[c’était] star=1 sensitive=0 conform=1 end=[] consumed=[-.] window=1 buffers=[ct★]",
			"begin 105 [CT★] [C’ÉTAIT]",
			"length=2 replacement=[c’était] star=0 sensitive=0 conform=1 end=[ ] consumed=[ ] window=1 buffers=[ct ]"]
			AssertContains(Log, Wanted, "the callers receive the literal scenarios")
		AssertFalse(InStr(Result.Output, "FAIL"), Result.Output)
	}
	_NPC_Main("success", Body)
}
Test("Notepad caller diagnostic: reports six cases only after it observed them (notepad-callers-receipt)",
	_NPC_Success)

_NPC_Refusals() {
	Arguments := "FAIL Error: Invalid owned caller arguments."
	Nonce := "FAIL Error: Invalid exclusive synthetic document nonce."
	for Pair in [["six", Arguments], ["eight", Arguments], ["folder", Arguments], ["nonce-short", Nonce],
		["nonce-prefix", Nonce], ["nonce-suffix", Nonce], ["no-process", "FAIL OSError: (87) "],
		["born", "FAIL Error: Owned caller process creation changed."],
		["title", "FAIL Error: The exclusive synthetic document is no longer selected."],
		["document", "FAIL Error: Initial synthetic caller document differs."],
		["library", "FAIL OSError: (126) "], ["exports", "FAIL Error: Native worker export missing: Begin"]] {
		Variant := Pair[1], Wanted := Pair[2]
		Body(Result) {
			AssertEqual(1, Result.Exit, Variant . ": " . Result.Output)
			AssertContains(Result.Output, Wanted, Variant)
			AssertFalse(InStr(Result.Output, "1..6"), Variant . " reports no plan: " . Result.Output)
			AssertFalse(InStr(Result.Output, "llm snapshot"), Variant . " edits nothing: " . Result.Output)
		}
		_NPC_Main(Variant, Body)
	}
}
Test("Notepad caller diagnostic: refuses a run it was not given whole (notepad-callers-admission)", _NPC_Refusals)

_NPC_Stops() {
	for Row in [["phase", 0, "FAIL Error: the actual native receiver verifies the LLM edit"],
		["not-final", 3, "FAIL Error: actual HSE completion commits the fire"],
		["unloaded", 6, "FAIL OSError: "]] {
		Variant := Row[1], Cases := Row[2], Wanted := Row[3]
		Body(Result) {
			AssertEqual(1, Result.Exit, Variant . ": " . Result.Output)
			AssertContains(Result.Output, _NPC_Receipt(Cases), Variant)
			AssertFalse(InStr(Result.Output, "ok " . (Cases + 1) . " - "), Variant . ": " . Result.Output)
			AssertContains(Result.Output, Wanted, Variant)
		}
		_NPC_Main(Variant, Body)
	}
}
Test("Notepad caller diagnostic: a failed case ends the receipt with exit 1 (notepad-callers-failure)", _NPC_Stops)

_NPC_OwnedWorkerDebt() {
	Body(Result) {
		AssertFalse(Result.Ended, "a failure while the worker is owned keeps the process: " . Result.Output)
		AssertContains(Result.Output, "DEBT actual caller still owns native worker`n")
		AssertEqual(1, _NPC_Count(Result.Output, "DEBT"), "said once: " . Result.Output)
		AssertFalse(InStr(Result.Output, "ok 1 - "), Result.Output)
	}
	_NPC_Main("throw-after-begin", Body, 6000)
}
Test("Notepad caller diagnostic: never leaves while it owns the native worker (notepad-callers-owned-debt)",
	_NPC_OwnedWorkerDebt)

_NPC_Fatal() {
	Body(Result) {
		AssertEqual(1, Result.Exit, Result.Output)
		AssertContains(Result.Output, "FATAL ValueError: broken on purpose`n", "an unhandled error is named")
	}
	_NPC_Run(["fatal"], Body)
}
Test("Notepad caller diagnostic: its error handler names the failure and exits 1 (notepad-callers-fatal)", _NPC_Fatal)
