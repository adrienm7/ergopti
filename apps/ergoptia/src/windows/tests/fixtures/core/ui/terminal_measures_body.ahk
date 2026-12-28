; tests/fixtures/core/ui/terminal_measures_body.ahk

; ==============================================================================
; MODULE: Terminal Buffers That Act When Measured
; DESCRIPTION:
; Two letters whose native owner, watcher or sender keeps a buffer it was given and
; does something at the very moment the custody measures it: at each of these
; moments in turn. Then answers half written, and failures that are no Error.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk
#Include ..\..\..\..\core\ui\adapters\terminal_output_sendinput.ahk

Run(Label, Work) => Story.One(Label, () => (Fresh(), Answer := Tried(Work), Answer . Seen()))
; One call, also when it raises something that is no Error.
Tried(Work) {
	try return Shown(Work())
	catch Any as Raised
		return "raised " . (Raised is Error ? Raised.Message : Raised)
}
Turns(Works*) {
	Text := ""
	for Work in Works
		Text .= (A_Index > 1 ? ", " : "") . Tried(Work)
	return Text
}

; The moments of one delivery: each time a kept buffer is measured is one of them.
class Moment {
	static Count := 0, Chosen := 0, Deed := 0
	static Reset(Chosen, Deed) => (this.Count := 0, this.Chosen := Chosen, this.Deed := Deed)
	; From now on, measuring the buffer lets somebody act: what Deed gives is then its size.
	static Watch(Kept) {
		Size := Kept.Size
		Kept.DefineProp("Size", {get: (*) => this.Come(Size)})
	}
	static Come(Size) => ++this.Count == this.Chosen ? (this.Deed)(Size) : Size
}

class Given {
	static Attempt := 0, Receipt := 0, Private := 0
}
Copied(Port) {
	Plan(Port), Given.Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
	return LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Given.Attempt)
}
; The native owner and the watcher of the copies, who keep the buffers Watched names.
Keeping(Watched) {
	Answer(Values*) {
		Told := Native.SerializeTerminalOutputAttempt(Values*)
		if InStr(Watched, "key")
			Moment.Watch(Values[2])
		if InStr(Watched, "native")
			Moment.Watch(Values[4])
		return Told
	}
	Observe(Stage, Destination, Source) {
		Story.Say(Stage)
		if Stage == "after_owned"
			Given.Private := Destination
		if (Stage == "before_owned" && InStr(Watched, "private")) || (Stage == "before_public" && InStr(Watched, "public"))
			Moment.Watch(Destination)
	}
	return Map("serialize_terminal_output_attempt", Answer, "observe_terminal_output_packet_copy", Observe)
}

; Plays Work once for each of its moments and tells those that were not refused.
EachMoment(Work, Deed) {
	Accepted := "", Chosen := 0
	loop {
		Fresh(), Moment.Reset(++Chosen, Deed), Answer := Tried(Work)
		if Moment.Count < Chosen
			break
		if !(Answer ~= "^raised ")
			Accepted .= " " . Chosen
	}
	return (Chosen > 5 ? "several moments" : "too few moments") . ", accepted at" . (Accepted == "" ? " none" : Accepted) . ", then " . Answer
}
Moments(Label, Work, Deed) => Story.One(Label, () => (Answer := EachMoment(Work, Deed), Story.Trace := "", Answer))

Changing(Change, Size) => (Meanwhile.%Change%(), Size)
Letter(Size) => (Given.Attempt["units"][1]["utf16"] := 122, Size)
Copying(Watched) => Copied(Keeping(Watched))
for Change in ["owner", "clone", "forgotten", "record"]
	Moments("copies, " . Change . " while a buffer is measured", Copying.Bind("key native private public"), Changing.Bind(Change))
Moments("copies, letter changed while a buffer is measured", Copying.Bind("key native private public"), Letter)
Run("record replaced while the native packets are measured", () => (Moment.Reset(1, Changing.Bind("clone")), Copying("native")))

; The sender: it is given the letters of a consumer, which takes only an exact answer.
Deliver(Watched, Send) {
	Emitter(Receipt) => LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Send).Call(Receipt)
	World.Consumer := TerminalOutputPacketConsumer(901, "none", Keeping(Watched), Emitter), World.Handle := World.Consumer.Handle
	World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)]
	return World.Consumer.Service()
}
All(Count, Packets, Size) => Count
for Watched in ["private", "public"]
	Moments("letters sent, " . Watched . " copy of another size", Deliver.Bind(Watched, All), (Size) => Size + 40)
Spoiling(Count, Packets, Size) {
	Moment.Watch(Packets)
	return Count
}
Run("kept copy changed while the sent one is measured", () => (Moment.Reset(1, (Size) => (NumPut("UChar", 1, Given.Private, 4), Size)), Deliver("", Spoiling)))

; A copy in place of the kept one, which tells when its last byte has been compared:
; NumGet asks for the address then the size, the size alone starts a new comparison.
class ReadCopy {
	__New(Kept, Told) => (this.Kept := Kept, this.Told := Told, this.Read := 0, this.Address := false)
	Ptr => (this.Address := true, ++this.Read == this.Kept.Size ? (this.Read := 0, this.Done()) : 0, this.Kept.Ptr)
	Size => (this.Read := this.Address ? this.Read : 0, this.Address := false, this.Kept.Size)
	Done() => (this.Told)()
}
; One unit less is announced once the bytes of the copy are compared, each time in turn.
; Only the last comparison, that of the very packets being sent, comes too late.
FewerUnits() {
	Fewer(Size) => (World.Record["attempt_count"] := 3, Story.Say("fewer"), Size)
	Send(Count, Packets, Size) => Story.Ask("send", Count)
	Emitter(Receipt) {
		World.Record["packet_private"] := ReadCopy(World.Record["packet_private"], () => Moment.Come(0))
		return LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Send).Call(Receipt)
	}
	Work() {
		World.Consumer := TerminalOutputPacketConsumer(901, "none", Map(), Emitter), World.Handle := World.Consumer.Handle
		World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], Story.Trace := ""
		try Tried(() => World.Consumer.Service())
		finally Late += Story.Trace ~= "fewer.* send" ? 1 : 0
		return "raised, as each time"
	}
	Late := 0
	EachMoment(Work, Fewer), Story.Trace := ""
	return "sent all the same after " . Late . " of the comparisons"
}
Story.One("letters counted again once compared", FewerUnits)

; The consumer itself, asked for its attempt right after the packets were made.
Forgetful(Values*) {
	Told := Native.SerializeTerminalOutputAttempt(Values*), Attempt := World.Consumer.Attempt
	World.Consumer.DefineProp("Attempt", {get: (*) => (Meanwhile.forgotten(), Attempt)})
	return Told
}
Consumer(Kind, Port, Emitter) => (World.Consumer := Kind(901, "none", Port, Emitter), World.Handle := World.Consumer.Handle, World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], World.Consumer)
Run("record forgotten once the packets are made", () => Consumer(TerminalOutputPacketConsumer, Map("serialize_terminal_output_attempt", Forgetful), (*) => Story.Ask("emit", 4)).Service())

; A native owner that writes only the half of the count it needs.
HalfBegun(Owner, Key, Units, Room, Count, Attempt) => (Told := Native.BeginTerminalOutputAttempt(Owner, Key, Units, Room, Buffer(4), Attempt), NumPut("UShort", 4, Count), Told)
HalfCopied(Owner, Key, Attempt, Packets, Room, Count) => (Told := Native.SerializeTerminalOutputAttempt(Owner, Key, Attempt, Packets, Room, Buffer(4)), NumPut("UShort", 4, Count), Told)
Run("attempt whose count is half written", () => (Plan(Map("begin_terminal_output_attempt", HalfBegun)), LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)))
Run("packets whose count is half written", () => Copied(Map("serialize_terminal_output_attempt", HalfCopied)))

ExitApp(0)
