; tests/fixtures/core/lifecycle/terminal_handoff_body.ahk

; ==============================================================================
; MODULE: Reload Hand-off Stories
; DESCRIPTION:
; Plays whole reloads, from the launch of the successor to their end, over
; stand-ins of the system, of the configuration barrier and of the caller; then
; plays each one again with every call answering 0, or raising, in turn.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

class Reload {
	static Trace := "", Mark := 0, Counts := Map(), Order := [], Fault := "", Kind := "", Said := Map(), Armed := [], Now := 0, Bundle := {}, Record := 0
	static Reset(Fault := "", Kind := "", Said := 0) {
		global _ReloadTerminalHandoff, _ReloadTerminalRetirements, _ReloadTerminalHandoffNextId
		this.Trace := "", this.Mark := 0, this.Counts := Map(), this.Order := [], this.Fault := Fault, this.Kind := Kind
		this.Said := IsObject(Said) ? Said : Map(), this.Armed := [], this.Now := 5000, this.Bundle := {}, this.Record := 0
		_ReloadTerminalHandoff := false, _ReloadTerminalRetirements := Map(), _ReloadTerminalHandoffNextId := 0
	}
	static Say(Text) => this.Trace .= " " . Text . (A_IsCritical ? "!" : "")
	; A call of the hand-off to somebody else: what it is told, or what the case asks.
	static Ask(Name, Usual, Detail := "") {
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1, Step := Name . this.Counts[Name], this.Order.Push(Step)
		this.Say(Name . (Detail == "" ? "" : "(" . Detail . ")"))
		if Step == this.Fault {
			this.Mark := StrLen(this.Trace) + 1
			if this.Kind == "raise"
				throw Error("no " . Step)
			return this.Kind
		}
		return this.Said.Get(Step, Usual)
	}
	; Runs the callback armed first, once its delay is over.
	static Next() {
		if !this.Armed.Length
			return "nothing armed"
		Row := this.Armed.RemoveAt(1), this.Now += Row.delay
		return Row.fn.Call()
	}
}
LoggerError(Owner, Text, Values*) => Reload.Say("E<" . Format(Text, Values*) . ">")
LoggerWarn(Owner, Text, Values*) => Reload.Say("W<" . Format(Text, Values*) . ">")
LoggerInfo(Owner, Text, Values*) => Reload.Say("I<" . Format(Text, Values*) . ">")
LoggerStart(Owner, Text, Values*) => Reload.Say("S<" . Format(Text, Values*) . ">")
LoggerSuccess(Owner, Text, Values*) => Reload.Say("OK<" . Format(Text, Values*) . ">")
_ConfigWriteTerminalAuthorize(Bundle) => Bundle == Reload.Bundle && Reload.Ask("authorize", 1)
_ConfigWriteTerminalClaimShutdown(Bundle) => Bundle == Reload.Bundle && Reload.Ask("claimed", 1)
_ConfigWriteTerminalCancelShutdown(Bundle) => Bundle == Reload.Bundle && Reload.Ask("reopened", 1)
TimingsGet(Section, Name) => Section == "ui" && Name == "reload_successor_deadline_ms" ? 40000 : 0
NotifierSend(Text, Options) => Reload.Say("notice<" . Text . "," . Options["title"] . "," . Options["level"] . ">")
t(Key) => Key
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\terminal_handoff.ahk

; The successor lives until it is told to end.
ReloadPort() => Map("alive", (Successor) => Reload.Ask("alive", Reload.Counts.Has("terminate") ? 0 : 1),
	"terminate", (Successor) => Reload.Ask("terminate", 1, Successor["pid"]), "close", (Successor) => Reload.Ask("close", 1),
	"arm", (Fn, Delay) => (Reload.Ask("arm", 1, Delay), Reload.Armed.Push({fn: Fn, delay: Delay}), 0), "now", () => Reload.Ask("now", Reload.Now))
Own(Name) => () => Reload.Ask(Name, 1)
Told(Name) => (Reason) => Reload.Ask(Name, 1, Reason)
Launch() {
	Started := Reload.Ask("launch", Map("pid", 77))
	Reload.Record := _ReloadTerminalHandoff
	return Started
}
class Play {
	static invoke() => ReloadTerminalInvoke(Reload.Bundle, Own("success"), Launch, ReloadPort(), Own("commit"), Own("abort"), Told("refused"), Own("release"), Own("retract"))
	static prepare() => (Reload.Record := ReloadTerminalHandoffPrepare(Reload.Bundle, Own("success"), Own("commit"), Own("abort"))) is Map
	static observe() => ReloadTerminalHandoffObserveRefusal(Reload.Record, Reload.Bundle, Told("observer"))
	static claim() => ReloadTerminalHandoffClaim("Reload") is Map
	static commit() => ReloadTerminalHandoffCommit(Reload.Record)
	static finish() => ReloadTerminalHandoffFinish(Reload.Record, Own("teardown"))
	static cancel() => ReloadTerminalHandoffCancel(Reload.Record)
	static veto() => ReloadTerminalHandoffRefuseForShutdown("Reload", "a gate")
	static refuse() => ReloadTerminalHandoffRefuse(Reload.Record, "asked")
	static abandon() => ReloadTerminalHandoffAbandon(Reload.Record, "Menu")
	static prepareexit() => ReloadTerminalHandoffPrepareAbandon(Reload.Record, "Menu", (Record) => Reload.Ask("resume", 1))
	static defer() => ReloadTerminalHandoffDeferClaim("Reload", {Settled: () => Reload.Ask("settled", 0), Run: () => Reload.Ask("run", 1), BudgetMs: 900, PollMs: 300})
	static next() => Reload.Next()
	static wait() => (Reload.Now += 14500, Reload.Next())
	static state() => "active " . ReloadTerminalHandoffActive() . ", pending " . (ReloadTerminalHandoffPending() is Map) . ", stopping " . ReloadTerminalHandoffNativeStopPending()
}
; The fields that are no longer what the authorization gave them.
Kept(Record) {
	static Usual := Map("state", "authorized", "stop_mode", "", "stop_origin", "", "stop_reason", "", "launch_tick", 5000, "id", 1)
	if !(Record is Map)
		return "no record"
	Text := Record["state"]
	for Name, Value in Record
		if Name != "state" && !IsObject(Value) && Value != Usual.Get(Name, 0)
			Text .= "," . Name . "=" . Value
	return Text . (Record["refusal_observers"].Count ? ",observed" : "")
}
Tell(Label, Steps) {
	Answers := ""
	for Name in StrSplit(Steps, " ") {
		try Answer := Play.%Name%()
		catch as Err
			Answer := "raised " . Err.Message
		Answers .= (A_Index == 1 ? "" : " ") . Name . "=" . Answer, Reload.Say("/")
	}
	FileAppend(Label . ": " . Answers . " | " . Kept(Reload.Record) . " armed " . Reload.Armed.Length . " owned " . (_ReloadTerminalHandoff is Map) . _ReloadTerminalRetirements.Count
		. (A_IsCritical ? " CRITICAL" : "") . " |" . SubStr(Reload.Trace, Reload.Mark || 1) . "`n", A_Args[1], "UTF-8-RAW")
}
Story(Label, Steps, Said := 0, Faults := true) {
	Reload.Reset(, , Said), Tell(Label, Steps), Calls := Reload.Order
	for Kind in Faults ? [0, "raise"] : []
		for Call in Calls
			Reload.Reset(Call, Kind, Said), Tell(Label . " without " . Call . (Kind == "raise" ? " raising" : ""), Steps)
}
Story("accepted", "invoke observe claim commit finish state")
Story("ended while loading", "invoke observe next state next state", Map("alive1", 0))
Story("vetoed after the commit", "invoke claim commit veto state next")
Story("superseded", "invoke observe abandon state")
Story("slow to end", "invoke prepareexit state next next abandon", Map("alive2", 1))
Story("deferred", "invoke claim defer next next next claim", Map("settled2", 1))
Story("cancelled", "prepare cancel state")
; What the systematic faults do not reach.
for Row in [["never asks", "invoke next wait wait next next next"], ["slow to end when refused", "invoke refuse next next", Map("alive2", 1)], ["never settles", "invoke claim defer next next next next"],
		["claimed again, deferred again", "invoke claim defer claim defer next state"], ["claimed twice", "invoke claim claim"], ["refused twice", "invoke refuse refuse next refuse"],
		["refused twice, slow", "invoke refuse refuse", Map("alive2", 1)], ["committed twice", "invoke claim commit commit finish finish"], ["finished from the claim", "invoke claim finish"], ["finished too soon", "invoke finish commit"],
		["cancelled too late", "invoke cancel"], ["prepared twice", "invoke prepare"], ["launched without a process", "invoke", Map("launch1", Map("pid", 0))], ["launched with a text", "invoke", Map("launch1", Map("pid", "7"))], ["launched process 1", "invoke", Map("launch1", Map("pid", 1))],
		["ended with a load error", "invoke next", Map("launch1", Map("pid", 7, "exit_code", 2), "alive1", 0)], ["ended with a code", "invoke next", Map("launch1", Map("pid", 7, "exit_code", 5), "alive1", 0)],
		["answers of another kind", "invoke claim commit veto", Map("commit1", "1", "retract1", "1", "abort1", "1", "terminate1", "1")], ["closing answers a text", "invoke refuse next state", Map("close1", "1")], ["alive answers 2", "invoke refuse", Map("alive1", 2)],
		["watched after the claim", "invoke claim next"], ["superseded after the claim", "invoke claim abandon"], ["superseded twice", "invoke prepareexit prepareexit abandon abandon"], ["observed too late", "invoke claim observe"], ["refused before the launch", "prepare refuse"], ["nothing", "state claim veto defer"]]
	Story(Row[1], Row[2], Row.Length > 2 ? Row[3] : 0, false)
ExitApp(0)
