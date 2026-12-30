; tests/fixtures/core/lifecycle/handoff_owner_body.ahk

; ==============================================================================
; MODULE: Reload Hand-off Owners
; DESCRIPTION:
; Plays reloads whose record is dropped, replaced or changed by somebody else
; between two steps or while a callback runs, and writes each state the record
; takes, with « ! » when it is written in a critical section.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

#Include ..\stand_ins\reload_doors.ahk

; What somebody else does to the record.
Elsewhere(Change) {
	global _ReloadTerminalHandoff
	switch Change {
		case "drop": _ReloadTerminalHandoff := false
		case "swap": _ReloadTerminalHandoff := Map("id", 9, "state", "pending", "successor", 0, "stop_acknowledged", false, "refusal_observers", Map())
		case "twin": _ReloadTerminalHandoff := Reload.Record.Clone()
		case "odd": Reload.Record["state"] := "odd"
		case "unended": Reload.Record["stop_acknowledged"] := false
		case "told": Reload.Record["delivery_done"] := true
		case "lost": Reload.Record["successor"] := 0
	}
	return 1
}
for Change in ["drop", "swap", "twin", "odd", "unended", "told", "lost"]
	Play.DefineProp(Change, {call: ((Name, *) => Elsewhere(Name)).Bind(Change)})
Play.DefineProp("bare", {call: (*) => ReloadTerminalInvoke(Reload.Bundle, 0, Launch, ReloadPort())}), Play.DefineProp("end", {call: (*) => ReloadTerminalHandoffFinish(Reload.Record)}), Play.DefineProp("lowercase", {call: (*) => ReloadTerminalHandoffDeferClaim("reload", {Settled: () => 0, Run: () => 1, BudgetMs: 900, PollMs: 300})}), Play.DefineProp("watch", {call: Watched}), Play.DefineProp("release", {call: (*) => _ReloadTerminalHandoffReleaseOwner(Reload.Record)}), Play.DefineProp("close", {call: (*) => _ReloadTerminalHandoffCloseSuccessor(Reload.Record)}), Play.DefineProp("notice", {call: (*) => ReloadRefusedNotify()}), Play.DefineProp("rearm", {call: (*) => _ReloadTerminalHandoffStopWatch(Reload.Record)})
Watched(*) {
	Reload.Record := _ReloadTerminalHandoff, Reload.Record.DefineProp("__Item", {get: (Self, Name) => Map.Prototype.GetOwnPropDesc("__Item").get.Call(Self, Name),
		set: (Self, Value, Name) => (Map.Prototype.GetOwnPropDesc("__Item").set.Call(Self, Value, Name), Name == "state" ? Story.Ask("<" . Value . ">", 0) : Name == "stop_busy" ? Story.Say("<busy " . Value . ">") : 0)})
	return 1
}

; Played first, before any reset gives these globals a value of its own: what an ended
; reload leaves is compared with what the driver started with.
JustStarted() {
	Holder := _ReloadTerminalHandoff
	Play.prepare()
	return "held by " . Holder . ", first record " . Reload.Record["id"]
}
Story.One("a driver that has just started", JustStarted)

for Row in [["accepted", "invoke watch claim commit finish"], ["finished from the claim", "invoke watch claim finish"], ["commit refused", "invoke watch claim commit finish", Map("commit1", 0)], ["finished from the claim, commit refused", "invoke claim finish", Map("commit1", 0)], ["never probed", "invoke next next", Map("alive1", Error("no access"), "alive2", Error("no access"))], ["slow to end", "invoke refuse next next", Map("alive2", 1, "alive3", 1)], ["closed twice", "invoke close refuse close close next next"], ["closed badly twice", "invoke refuse close close", Map("close1", 0)], ["the notice", "prepare notice"], ["cancelled", "prepare watch cancel"], ["refused", "invoke watch refuse next"], ["never launched", "invoke", Map("launch1", (*) => (Watched(), 0))], ["watched from its launch", "invoke", Map("launch1", (*) => (Watched(), Map("pid", 77)))]]
	Story.One(Row[1], Steps.Bind(Row[2]), Row.Length > 2 ? Row[3] : 0)
Said(Name, Change) => Map(Name, () => Elsewhere(Change))
for Change in ["drop", "swap", "twin", "odd"] {
	for Row in ["invoke claim $ commit", "invoke claim commit $ finish", "prepare $ cancel", "invoke $ claim", "invoke $ refuse", "invoke refuse $ next next", "invoke $ release", "invoke $ observe", "invoke claim $ defer", "invoke $ next", "invoke claim defer $ next next"]
		Story.One(StrReplace(Row, "$", Change), Steps.Bind(StrReplace(Row, "$", Change)))
	for Name, Row in Map("commit1", "invoke claim commit", "teardown1", "invoke claim commit finish", "abort1", "prepare cancel", "<committed>1", "invoke watch claim finish", "<abandon_ready>1", "invoke watch abandon")
		Story.One(Row . ", " . Change . " during " . Name, Steps.Bind(Row), Said(Name, Change))
	for Launched in [0, 77]
		Story.One("launched as " . Launched . ", " . Change . " meanwhile", Steps.Bind("invoke state"), Map("launch1", ((Name, Pid) => (Reload.Record := _ReloadTerminalHandoff, Elsewhere(Name), Map("pid", Pid))).Bind(Change, Launched)))
}
Story.One("the end watched after a drop", Steps.Bind("invoke refuse drop next next"), Map("alive2", 1)), Story.One("the end watched in no state", Steps.Bind("invoke refuse odd next next"), Map("alive2", 1)), Story.One("the refusal of an end not proved", Steps.Bind("invoke refuse unended next next")), Story.One("the refusal told already", Steps.Bind("invoke refuse told next next")), Story.One("the refusal nobody waits for", Steps.Bind("bare refuse next next")), Story.One("the refusal armed twice", Steps.Bind("invoke refuse rearm"))
Story.One("the refusal that cannot be armed", Steps.Bind("invoke refuse next"), Map("arm2", Error("no timer"))), Story.One("the refusal that can never be armed", Steps.Bind("invoke refuse next next"), Map("arm2", Error("no timer"), "arm4", Error("no timer")))
Retired(Change) {
	Answer := Steps("invoke refuse"), _ReloadTerminalRetirements[1] := Reload.Record, Elsewhere(Change)
	_ReloadTerminalHandoffReleaseOwner(Reload.Record)
	return (_ReloadTerminalHandoff is Map ? _ReloadTerminalHandoff["id"] : "nobody") . " " . _ReloadTerminalRetirements.Count
}
Owing(State, Id) {
	Steps("invoke drop"), Reload.Record["state"] := State, _ReloadTerminalRetirements[Id] := Reload.Record
	return ReloadTerminalHandoffNativeStopPending()
}
for State in ["stopping", "close_failed"]
	Story.One("a retired record " . State, Owing.Bind(State, 1)), Story.One("a retired record " . State . " under another id", Owing.Bind(State, 2))
for Change in ["drop", "swap", "twin"]
	Story.One("a retired record released after a " . Change, Retired.Bind(Change))
Story.One("finished with nothing to tear down", Steps.Bind("invoke claim commit end")), Story.One("a reason in another case", Steps.Bind("invoke claim lowercase")), Story.One("the end of a successor nobody knows", Steps.Bind("invoke refuse next lost next next"), Map("alive2", 1, "alive3", 1))
Story.One("an exit asked again before the successor ended", Steps.Bind("invoke prepareexit prepareexit"), Map("alive2", 1, "alive3", 1)), Story.One("an exit whose successor is no longer proved ended", Steps.Bind("invoke watch abandon"), Said("<abandon_ready>1", "unended")), Story.One("the refusal that cannot be armed, dropped", Steps.Bind("invoke refuse drop next next"), Map("arm2", Error("no timer")))
Numbered(*) => (Reload.Bundle := 5, Play.prepare())
Play.DefineProp("numbered", {call: Numbered}), Story.One("a bundle that is no object", Steps.Bind("numbered"))
Refused(Change, *) => (Elsewhere(Change), 0)
for Change in ["drop", "swap", "twin", "odd"]
	Story.One("the commit refused after a " . Change, Steps.Bind("invoke claim commit"), Map("commit1", Refused.Bind(Change)))
ExitApp(0)
