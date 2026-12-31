; tests/unit/metrics/engine/journal_edges/test_scheduler_refusals.ahk

; ==============================================================================
; MODULE: Scheduler Refusal Tests
; DESCRIPTION:
; What the scheduler of the dashboard reads makes of an answer Windows seldom
; gives: no identity for its files, purges that cannot be listed, a layout whose
; keys are dead, and typed words still in memory when the history goes.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

; Asks for an identity while Windows gives these results, in turn.
_KSR_Identity(Results*) {
	try return StandIns_Run([DllCall, (*) => Results.RemoveAt(1)], () => KLPF_NewOwnerId())
	catch OSError as Err
		return Err.Number . " " . Err.What
	catch Error as Err
		return Err.Message
}

_KSR_NoIdentity() {
	AssertEqual("1824 CoCreateGuid failed", _KSR_Identity(1824), "a number only this computer would know is refused")
	AssertEqual("StringFromGUID2 failed", _KSR_Identity(0, 0), "one that cannot be written is no name")
}
Test("Scheduler refusals: files without a sure owner are never named (scheduler-identity)", _KSR_NoIdentity)

_KSR_Purges(Home) {
	Asked := []
	Refuse(Store) {
		Asked.Push(Store)
		throw Error("it broke")
	}
	StandIns_Run([KL_FinishForeignPurges, Refuse], () => _KLPF_LookForPurges(Home.Root))
	AssertEqual(1, Asked.Length), AssertEqual(Home.Root, Asked[1])
	AssertEqual("ERROR The purges of the other devices could not be looked for: it broke.", PrefetchHome_Logged(Home), "said, and the read that ended stays")
}
Test("Scheduler refusals: purges that cannot be listed are said (scheduler-purges)", PrefetchHome_Run.Bind(_KSR_Purges))

; Three keys of a layout: a circumflex that waits for its letter, a dead key of
; which Windows gives no sign, and a letter.
_KSR_DeadKeys() {
	Layout := 0
	; The call arrives as an address: what it asks tells the key from its sign.
	Answer(Address, Types*) {
		static Signs := Map(16, 0x8000805E, 17, 0x80000000, 18, 0x61)
		Layout := Types[6]
		return Types[4] = 3 ? (Signs.Has(Types[2]) ? Types[2] : 0) : Signs[Types[2]]
	}
	Labels := StandIns_Run([DllCall, Answer, KS_ResolveKeyboardLayout, (*) => 7], () => KLPF_SystemKeycodeLayout())
	AssertEqual(_WKB_Text(Map("16", "^", "18", "a")), _WKB_Text(Labels), "the sign alone, and no key without one")
	AssertEqual(7, Layout, "of the layout in use")
}
Test("Scheduler refusals: a dead key is named by its sign (scheduler-dead-key)", _KSR_DeadKeys)

_KSR_Forgotten(Home) {
	global KLPF_LAST_JSON
	for Which in ["typing", "apps"]
		KLPF_LAST_JSON[KLPF_PrefetchPath(Which, Home.Root)] := "typed words"
	KLPF_LAST_JSON["another store"] := "its words"
	AssertEqual(1, KLPF_ForgetPurged(Home.Root))
	AssertEqual(_WKB_Text(Map("another store", "its words")), _WKB_Text(KLPF_LAST_JSON), "nothing of the purged history stays in memory")
}
Test("Scheduler refusals: a purge empties the reads kept in memory (scheduler-forgotten)", PrefetchHome_Run.Bind(_KSR_Forgotten))
