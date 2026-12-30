; tests/fixtures/metrics/capture/capture_doubles.ahk

; ==============================================================================
; MODULE: Capture Source Doubles
; DESCRIPTION:
; What the capture and system sources of the metrics share, as recorded doubles:
; the journal, the privacy filter, the pause and the timers of a module.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../core/logger/engine/tick_count.ahk

class Keystats {
	static initialized := true
	static session_app := "app.exe"
	static device_json_path := "device.json"
}

; Writes the row down as "row name=value …", the names in order.
KL_AppendLog(Entry, *) {
	Text := "row"
	for Name, Value in Entry
		Text .= " " . Name . "=" . Child_Spell(Value)
	return Called(Text)
}

MF_ShouldFilter() => Called("filter")
KL_CaptureHeld() => Child.answers.Get("held", false)
HotPath_TimerSpan(Name, Callback) => (Called("span", Name), Callback)

; Writes the timers down as "timers group property:period …", "off" when it is not armed.
KL_TimerGroupStart(Owner, Specs, TimerFn := 0, Group := "") {
	Text := "timers " . Group
	for Spec in Specs
		Text .= " " . Spec["property"] . ":" . Spec["period"] . (Spec.Get("arm", true) ? "" : ":off")
	Child.answers["specs"] := Specs
	return Called(Text, Owner.Prototype.__Class, TimerFn)
}

KL_TimerGroupStop(Owner, Properties, TimerFn := 0, Group := "") {
	Text := "stop " . Group
	for Name in Properties
		Text .= " " . Name
	return Called(Text, Owner.Prototype.__Class, TimerFn)
}

; The timer's own callback, by its property.
Timer(Property) {
	for Spec in Child.answers["specs"]
		if Spec["property"] == Property
			return Spec["callback"]
	throw Error("no timer " . Property)
}

_KL_StopObservedInterval(Owner, Active, Name, EventType, Key) => Called("close", Owner.Prototype.__Class, Active, Name, EventType, Key)

Refuse(*) {
	throw Error("it broke")
}

; Runs Body with the ticks of one instant and answers that instant.
AtOnce(Body) {
	loop {
		Start := A_TickCount
		Body.Call(Start)
		if A_TickCount == Start
			return Start
	}
}

; Before each case: collecting, in the open, with nothing private.
Collecting() {
	Keystats.initialized := true, Keystats.session_app := "app.exe"
	Child.answers["filter"] := false
}
