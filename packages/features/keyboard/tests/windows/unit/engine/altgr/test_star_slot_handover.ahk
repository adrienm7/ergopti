; tests/unit/keyboard/engine/altgr/test_star_slot_handover.ahk

; ==============================================================================
; MODULE: Giving The Keys Back, And The Menu Row
; DESCRIPTION:
; The broker takes its hotkeys all or none: when Windows refuses one, those it
; took are given back and what could not be given back is kept and named. A
; changed slot takes them again without a reload. The tray row tells which key
; Win+★ is on, its action and why it does not answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ A refusal of Windows =======
; =======================================
; =======================================

; A registrar that refuses what Refused names ("on SC01E", "enable h1 0"…),
; by answering false, or by raising when the name ends with "!".
_SSTH_Ports(Refused, Calls := []) {
	Answer(Verb) => (Args*) => _SSTH_Answer(Refused, Calls, Verb . " " . _HUI_Join(Args, " "))
	Reserve := Answer("reserve")
	return Map("reserve", (Scan) => Reserve(Scan) ? Scan : "", "activate", Answer("on"),
		"retire", Answer("unbind"), "set_enabled", Answer("enable"))
}
_SSTH_Answer(Refused, Calls, Question) {
	Calls.Push(Question)
	if InStr("|" . Refused . "|", "|" . Question . "!|")
		throw Error("Windows said no")
	return !InStr("|" . Refused . "|", "|" . Question . "|")
}

_SSTH_Keys(Values*) {
	Set := Map()
	for Value in Values
		Set[Value] := Value
	return Set
}

; What an acquisition of SC01E and SC020 over the user's h1 says, then what is
; still bound and still to give back.
_SSTH_Acquire(Refused) {
	Handles := Map(), Debt := Map()
	Text := _SSTA_Refusal(() => StarSlotAcquireCohort(_SSTH_Keys("SC01E", "SC020"), ["h1"], Handles, _SSTH_Ports(Refused), Debt))
	for Handle, Owed in Debt
		AssertTrue(Owed == true, "a hotkey to give back is marked as owed")
	return Text . "|" . _HUI_Join(_SSTH_Names(Handles), " ") . "|" . _HUI_Join(_SSTH_Names(Debt), " ")
}
_SSTH_Names(Set) {
	Names := []
	for Name in Set
		Names.Push(Name)
	return Names
}

_SSTH_AllOrNone() {
	AssertEqual("|SC01E SC020|", StrReplace(_SSTH_Acquire(""), "SC020 SC01E", "SC01E SC020"), "all are held, nothing is owed")
	for Row in [
		["reserve SC020", "Error: The physical Win broker refused native acquisition: SC020||"],
		["enable h1 0", "Error: The ordinary Win owner refused its physical broker handoff.||"],
		["on SC01E", "Error: The physical Win broker refused native activation: SC01E||"],
		["on SC01E|unbind SC01E|enable h1 1", "Error: The physical Win broker refused native activation: SC01E"
			. " Unacknowledged compensation: retire SC01E; restore h1|SC01E|h1"],
		["on SC01E|unbind SC01E!|enable h1 1!", "Error: The physical Win broker refused native activation: SC01E"
			. " Unacknowledged compensation: retire SC01E: Windows said no; restore h1: Windows said no|SC01E|h1"]]
		AssertEqual(Row[2], _SSTH_Acquire(Row[1]), Row[1])
	Owned := Map()
	AssertTrue(StarSlotAcquireCohort(_SSTH_Keys("SC01E"), [], Owned, _SSTH_Ports(""), Map()) == true)
}
Test("★ key handover: a hotkey Windows refuses gives every other one back", _SSTH_AllOrNone)

_SSTH_Settles() {
	Handles := _SSTH_Keys("SC01E"), Debt := _SSTH_Keys("h1")
	Kept := StarSlotSettleCohortDebt(Handles, Debt, _SSTH_Ports("enable h1 1"))
	AssertEqual("retained restore h1 0 1", Kept["status"] . " " . Kept["detail"] . " " . Handles.Count . " " . Debt.Count)
	Done := StarSlotSettleCohortDebt(Handles, Debt, _SSTH_Ports(""))
	AssertEqual("settled  0", Done["status"] . " " . Done["detail"] . " " . Debt.Count, "nothing is left to say")
}
Test("★ key handover: what could not be given back is kept, then settled", _SSTH_Settles)

_SSTH_NothingOverWhatIsOwed(State) {
	Take(Held, Owed*) => () => StarSlotAcquireCohort(_SSTH_Keys("SC01E"), [], Held, _SSTH_Ports(""), Owed*)
	Unsettled := "cannot acquire over unsettled cohort compensation"
	_SSTA_ExpectRefusals(["a hotkey still held", Take(_SSTH_Keys("SC020"), Map()), Unsettled],
		["a hotkey still owed", Take(Map(), _SSTH_Keys("h1")), Unsettled],
		["one the broker itself still owes", Take(Map()), Unsettled])
	State["ordinary_restore"].Clear()
	AssertTrue(Take(Map()).Call(), "nothing is owed any more")
}
Test("★ key handover: nothing new is taken over what is still owed",
	_SSTA_With.Bind(Map("ordinary_restore", Map("h1", true)), _SSTH_NothingOverWhatIsOwed))

_SSTH_Refusals() {
	Without(Name, Value := unset) {
		Rest := _SSTH_Ports("")
		if IsSet(Value)
			Rest[Name] := Value
		else
			Rest.Delete(Name)
		return Rest
	}
	Take(Handles, Debt, Ways) => () => StarSlotAcquireCohort(Map(), [], Handles, Ways, Debt)
	Settle(Handles, Debt, Ways) => () => StarSlotSettleCohortDebt(Handles, Debt, Ways)
	Custody := "requires explicit native and personal custody maps", Registrar := "requires its exact registrar ports"
	Exact := "requires its exact custody and native ports", Owners := "requires its exact native owners"
	Full := _SSTH_Ports("")
	_SSTA_ExpectRefusals(
		["held in a list", Take([], Map(), Full), Custody], ["owed in a list", Take(Map(), [], Full), Custody],
		["no way to turn on", Take(Map(), Map(), Without("activate")), Registrar],
		["a way that cannot be called", Take(Map(), Map(), Without("activate", 5)), Registrar],
		["given back from a list", Settle([], Map(), Full), Exact], ["owed in a list", Settle(Map(), [], Full), Exact],
		["ways in a list", Settle(Map(), Map(), []), Exact],
		["no way to unbind", Settle(Map(), Map(), Without("retire")), Owners],
		["a way back that cannot be called", Settle(Map(), Map(), Without("set_enabled", 5)), Owners])
}
Test("★ key handover: an incomplete request is refused with its reason", _SSTH_Refusals)





; ==========================================
; ==========================================
; ======= 2/ Again, without a reload =======
; ==========================================
; ==========================================

_SSTH_Running() => Map("initialized", true, "hkl", 77, "native_handles", _SSTH_Keys("SC02E"),
	"ordinary_handles", Map("meta_c", "h1"), "ordinary_physical", Map("SC010", 0),
	"ordinary_claim", Map("slot", "meta_c", "slots", ["meta_c", "meta_v"]), "decision", Map("reason", ""))

; Restarts the broker over a registrar refusing Refused; returns its answer, then
; what was asked and logged. Record and Start stand for the boot's own steps.
_SSTH_Restart(Refused, Record := (*) => 0, Start := (*) => 0) {
	Calls := [], Ports := _SSTH_Ports(Refused, Calls)
	Done := _HUI_With([[HotkeyRegistrarUnbind, Ports["retire"]], [HotkeyRegistrarSetEnabled, Ports["set_enabled"]],
		[StarSlotStart, (Present) => (Calls.Push("start " . Present), Start())],
		[LoggerError, (Source, Text, Args*) => Calls.Push("error " . _HUI_Join(Args))]],
		() => StarSlotRestartLive(() => (Calls.Push("record"), Record()), "slots"))
	return (Done == true ? "true" : Done == false ? "false" : "<" . Done . ">") . ": " . _HUI_Join(Calls)
}

_SSTH_RestartsFromNothing(State) {
	Seen := []
	Record() => Seen.Push(State["initialized"], State["ordinary_physical"].Count, State["ordinary_handles"].Count,
		State["ordinary_claim"], State["decision"], State["native_handles"].Count)
	AssertEqual("true: unbind SC02E|enable h1 1|record|start slots", _SSTH_Restart("", Record))
	AssertEqual("0|0|0|0|0|0", _HUI_Join(Seen), "the slots are recorded into a broker that owns nothing")
}
Test("★ key restart: every hotkey is given back before the new ones are taken",
	_SSTA_With.Bind(_SSTH_Running(), _SSTH_RestartsFromNothing))

_SSTH_RestartKeepsWhatItOwes(State) {
	AssertEqual("false: unbind SC02E|enable h1 1|error restore h1", _SSTH_Restart("enable h1 1"), "nothing new is taken")
	AssertTrue(State["ordinary_restore"].Get("h1", 0) == true, "the hotkey to give back is kept")
	AssertFalse(State["initialized"], "no press is taken meanwhile")
	AssertEqual("false: error ", _SSTH_Restart(""), "and nothing starts over it")
	State["ordinary_restore"] := Map(), State["native_handles"] := _SSTH_Keys("SC02E")
	AssertEqual("false: error ", _SSTH_Restart(""), "nor over a hotkey still bound")
	State["native_handles"] := Map()
	AssertEqual("true: ", _SSTH_Restart(""), "before the start, the boot will read the slots itself")
}
Test("★ key restart: a hotkey Windows keeps stops the restart",
	_SSTA_With.Bind(_SSTH_Running(), _SSTH_RestartKeepsWhatItOwes))

_SSTH_RestartReportsAFailure(State) {
	Fail(*) {
		throw Error("no layout")
	}
	AssertEqual("false: unbind SC02E|enable h1 1|record|start slots|error no layout", _SSTH_Restart("", , Fail))
}
Test("★ key restart: a start that fails is reported", _SSTA_With.Bind(_SSTH_Running(), _SSTH_RestartReportsAFailure))

; The live menu hands its own ways of giving back and starting.
_SSTH_RestartThroughGivenWays(State) {
	Calls := [], Ways := _SSTH_Ports("", Calls)
	Ways["start"] := (Present) => Calls.Push("start " . Present)
	AssertTrue(StarSlotRestartLive(() => Calls.Push("record"), "slots", Ways) == true)
	AssertEqual("unbind SC02E|enable h1 1|record|start slots", _HUI_Join(Calls))
	State["initialized"] := true, Calls.Length := 0
	AssertTrue(StarSlotRestartLive(() => Calls.Push("record"), "slots", Ways) == true)
	AssertEqual("record|start slots", _HUI_Join(Calls), "nothing of the user was taken: nothing to give back")
}
Test("★ key restart: the ways a caller gives are the ones used",
	_SSTA_With.Bind(_SSTH_Running(), _SSTH_RestartThroughGivenWays))

_SSTH_LayoutReload(State) {
	AssertTrue(StarSlotNeedsLayoutReload(78) == true, "another layout may type ★ elsewhere")
	AssertTrue(StarSlotNeedsLayoutReload(77) == false, "the layout of the start")
	State["initialized"] := false
	AssertTrue(StarSlotNeedsLayoutReload(78) == false, "nothing was read from a layout yet")
}
Test("★ key restart: only another layout than the start's asks for one",
	_SSTA_With.Bind(_SSTH_Running(), _SSTH_LayoutReload))





; ===============================
; ===============================
; ======= 3/ The menu row =======
; ===============================
; ===============================

; The row of the tray, over a catalogue that answers each text by its key.
_SSTH_Row(Slots, Body) => _SSTS_WithSlots(Slots, () => _HUI_With([
	[KeyNameLabel, (Name) => "<" . Name . ">"], [t, (Key) => Key], [LabelValue, (Label, Value, *) => Label . " = " . Value],
	[ManifestDefaultFor, (Path) => Path == "shortcuts.keyboard.meta_star" ? "copy" : "unknown"],
	[GestureActionDisplayLabel, (Action, Binding) => Action . "@" . Binding]], Body))

_SSTH_MenuRow(State) {
	Label() => StarSlotRows()[1]["label"]
	State["decision"] := 0
	AssertEqual("<win> + ★ = copy@keyboard__meta_star", _SSTH_Row(Map(), Label), "the default action")
	State["decision"] := Map("reason", "")
	AssertEqual("<win> + ★ = paste@keyboard__meta_star", _SSTH_Row(Map("meta_star", "paste"), Label), "the user's action")
	State["decision"] := Map("reason", "source_missing")
	AssertEqual("<win> + ★ = dialog.action_picker.disabled — menu.shortcuts.keyboard.star_slot_reason.source_missing",
		_SSTH_Row(Map("meta_star", "an_action_that_is_gone"), Label), "no action, and why Win+★ does not answer")
	Opened := []
	_HUI_With([[ShowKeyboardShortcutPicker, (Slot) => Opened.Push(Slot)]], () => _SSTH_Row(Map(), StarSlotRows)[1]["action"].Call("row"))
	AssertEqual("meta_star", _HUI_Join(Opened), "the row opens the picker of its own slot")
}
Test("★ key menu: the row names the key, its action and why it does not answer",
	_SSTA_With.Bind(Map(), _SSTH_MenuRow))
