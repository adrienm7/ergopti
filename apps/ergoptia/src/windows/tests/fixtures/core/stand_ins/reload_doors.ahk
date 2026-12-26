; tests/fixtures/core/stand_ins/reload_doors.ahk

; ==============================================================================
; MODULE: Stand-ins Of A Reload
; DESCRIPTION:
; The system, the configuration barrier and the caller around a reload hand-off,
; and the steps a story plays with them.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include stories.ahk

class Reload {
	static Armed := [], Now := 0, Bundle := {}, Record := 0
	static Reset() {
		global _ReloadTerminalHandoff, _ReloadTerminalRetirements, _ReloadTerminalHandoffNextId
		this.Armed := [], this.Now := 5000, this.Bundle := {}, this.Record := 0
		_ReloadTerminalHandoff := false, _ReloadTerminalRetirements := Map(), _ReloadTerminalHandoffNextId := 0
	}
	; Runs the callback armed first, once its delay is over.
	static Next() {
		if !this.Armed.Length
			return "nothing armed"
		Row := this.Armed.RemoveAt(1), this.Now += Row.delay
		return Row.fn.Call()
	}
}
_ConfigWriteTerminalAuthorize(Bundle) => Bundle == Reload.Bundle && Story.Ask("authorize", 1)
_ConfigWriteTerminalClaimShutdown(Bundle) => Bundle == Reload.Bundle && Story.Ask("claimed", 1)
_ConfigWriteTerminalCancelShutdown(Bundle) => Bundle == Reload.Bundle && Story.Ask("reopened", 1)
TimingsGet(Section, Name) => Section == "ui" && Name == "reload_successor_deadline_ms" ? 40000 : 0
NotifierSend(Text, Options) => Story.Say("notice<" . Text . "," . Options["title"] . "," . Options["level"] . ">")
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\terminal_handoff.ahk

; The successor lives until it is told to end.
ReloadPort() => Map("alive", (Successor) => Story.Ask("alive", Story.Counts.Has("terminate") ? 0 : 1),
	"terminate", (Successor) => Story.Ask("terminate", 1, Successor["pid"]), "close", (Successor) => Story.Ask("close", 1),
	"arm", (Fn, Delay) => (Story.Ask("arm", 1, Delay), Reload.Armed.Push({fn: Fn, delay: Delay}), 0), "now", () => Story.Ask("now", Reload.Now))
Named(Record) => Record is Map ? "record" : Record
Own(Name) => () => Story.Ask(Name, 1)
Told(Name) => (Reason) => Story.Ask(Name, 1, Reason)
Launch() {
	Started := Story.Ask("launch", Map("pid", 77))
	Reload.Record := _ReloadTerminalHandoff
	return Started
}
class Play {
	static invoke() => ReloadTerminalInvoke(Reload.Bundle, Own("success"), Launch, ReloadPort(), Own("commit"), Own("abort"), Told("refused"), Own("release"), Own("retract"))
	static prepare() => Named(Reload.Record := ReloadTerminalHandoffPrepare(Reload.Bundle, Own("success"), Own("commit"), Own("abort")))
	static observe() => ReloadTerminalHandoffObserveRefusal(Reload.Record, Reload.Bundle, Told("observer"))
	static claim() => Named(ReloadTerminalHandoffClaim("Reload"))
	static commit() => ReloadTerminalHandoffCommit(Reload.Record)
	static finish() => ReloadTerminalHandoffFinish(Reload.Record, Own("teardown"))
	static cancel() => ReloadTerminalHandoffCancel(Reload.Record)
	static veto() => ReloadTerminalHandoffRefuseForShutdown("Reload", "a gate")
	static refuse() => ReloadTerminalHandoffRefuse(Reload.Record, "asked")
	static abandon() => ReloadTerminalHandoffAbandon(Reload.Record, "Menu")
	static prepareexit() => ReloadTerminalHandoffPrepareAbandon(Reload.Record, "Menu", (Record) => Story.Ask("resume", 1))
	static defer() => ReloadTerminalHandoffDeferClaim("Reload", {Settled: () => Story.Ask("settled", 0), Run: () => Story.Ask("run", 1), BudgetMs: 900, PollMs: 300})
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
; Plays the steps and tells the answer of each one and what is left.
Steps(Names) {
	Reload.Reset(), Answers := ""
	for Name in StrSplit(Names, " ") {
		try Answer := Play.%Name%()
		catch as Err
			Answer := "raised " . Err.Message
		Answers .= (A_Index == 1 ? "" : " ") . Name . "=" . Answer, Story.Say("/")
	}
	return Answers . " | " . Kept(Reload.Record) . " armed " . Reload.Armed.Length . " owned " . (_ReloadTerminalHandoff is Map) . _ReloadTerminalRetirements.Count
}
