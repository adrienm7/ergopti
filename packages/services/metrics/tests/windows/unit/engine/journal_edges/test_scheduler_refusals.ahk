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
	for Written in [0, 1, 38]
		AssertEqual("StringFromGUID2 failed", _KSR_Identity(0, Written), "one that is not written whole is no name: " . Written)
}
Test("Scheduler refusals: files without a sure owner are never named (scheduler-identity)", _KSR_NoIdentity)

; Told of more room than there is, Windows could write past the text.
_KSR_IdentityRoom() {
	Room := 0
	Answer(Address, Types*) {
		if Types.Length < 7
			return 0
		return Room := Types[6]
	}
	StandIns_Run([DllCall, Answer], () => KLPF_NewOwnerId())
	AssertEqual(StrLen("{00000000-0000-0000-0000-000000000000}") + 1, Room, "the identity between its braces, and its end")
}
Test("Scheduler refusals: Windows is told the room an identity has (scheduler-identity)", _KSR_IdentityRoom)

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

; Four keys of a layout: a circumflex that waits for its letter, a dead key of which
; Windows gives no sign, a letter, and one whose own number has the bit of a dead key.
_KSR_DeadKeys() {
	Layout := 0
	; The call arrives as an address: what it asks tells the key from its sign.
	Answer(Address, Types*) {
		static Signs := Map(16, 0x8000805E, 17, 0x80000000, 18, 0x61, 19, 0x805F)
		Layout := Types[6]
		return Types[4] = 3 ? (Signs.Has(Types[2]) ? Types[2] : 0) : Signs[Types[2]]
	}
	Labels := StandIns_Run([DllCall, Answer, KS_ResolveKeyboardLayout, (*) => 7], () => KLPF_SystemKeycodeLayout())
	AssertEqual(_WKB_Text(Map("16", "^", "18", "a", "19", Chr(0x805F))), _WKB_Text(Labels), "the sign alone, and no key without one")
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
	KLPF_LAST_JSON[KLPF_PrefetchPath("apps", Home.Root)] := "typed words"
	AssertEqual(1, KLPF_ForgetPurged(Home.Root), "one page alone was read")
	AssertEqual(_WKB_Text(Map("another store", "its words")), _WKB_Text(KLPF_LAST_JSON))
}
Test("Scheduler refusals: a purge empties the reads kept in memory (scheduler-forgotten)", PrefetchHome_Run.Bind(_KSR_Forgotten))
