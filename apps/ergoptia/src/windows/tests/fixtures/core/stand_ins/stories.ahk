; tests/fixtures/core/stand_ins/stories.ahk

; ==============================================================================
; MODULE: Stories
; DESCRIPTION:
; Plays one piece of work over stand-ins that write down every call they get,
; then plays it again with each of these calls answering 0, or raising, in turn.
; Included by the bodies that name their own stand-ins. The report file is the
; first argument of the script.
; ==============================================================================

#Requires AutoHotkey v2.0

class Story {
	static Trace := "", Mark := 0, Counts := Map(), Order := [], Fault := "", Kind := "", Said := Map()
	; What takes out of a line the names this run alone gives, for the bodies that need it.
	static Tidy := (Text) => Text

	static Reset(Said := 0, Fault := "", Kind := "") {
		this.Trace := "", this.Mark := 0, this.Counts := Map(), this.Order := []
		this.Said := Said is Map ? Said : Map(), this.Fault := Fault, this.Kind := Kind
	}
	; Writes one event down, with « ! » when it happens in a critical section.
	static Say(Text) => this.Trace .= " " . Text . (A_IsCritical ? "!" : "")
	; A call to somebody else: answers what the case says for it, else the usual.
	static Ask(Name, Usual, Detail := "") {
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1, Step := Name . this.Counts[Name], this.Order.Push(Step)
		this.Say(Name . (Detail == "" ? "" : "(" . Detail . ")"))
		if Step == this.Fault {
			this.Mark := StrLen(this.Trace) + 1
			if this.Kind == "raise"
				throw Error("no " . Step)
			return this.Kind
		}
		Answer := this.Said.Get(Step, Usual)
		if Answer is Error
			throw Answer
		; What happens elsewhere while the call lasts; its answer is the call's own.
		if Answer is Func
			return Answer.Call()
		return Answer
	}
	; Runs Work and writes one line: what it gives, then the calls after the faulty one.
	static Tell(Label, Work, From := "") {
		try Answer := Work.Call()
		catch as Err
			Answer := "raised " . Type(Err) . " " . Err.Message . (Err.Extra == "" ? "" : " at " . Err.What . " [" . Err.Extra . "]")
		if From != "" && !(this.Mark := RegExMatch(this.Trace, " (" . From . ")"))
			this.Mark := StrLen(this.Trace) + 1
		FileAppend(Label . ": " . Answer . (A_IsCritical ? " CRITICAL" : "") . " |" . StrReplace((this.Tidy)(SubStr(this.Trace, this.Mark || 1)), "`n", "\n") . "`n", A_Args[1], "UTF-8-RAW")
	}
	; From, a pattern, leaves out the calls before the first one it names.
	static One(Label, Work, Said := 0, From := "") => (this.Reset(Said), this.Tell(Label, Work, From))
	; Except is the pattern of the calls whose fault changes nothing worth telling, Kinds
	; the faults that do.
	static Each(Label, Work, Said := 0, Except := "^$", Kinds := [0, "raise"]) {
		this.One(Label, Work, Said), Steps := this.Order
		for Kind in Kinds
			for Step in Steps
				if !(Step ~= Except)
					this.Reset(Said, Step, Kind), this.Tell(Label . " without " . Step . (Kind == "raise" ? " raising" : ""), Work)
	}
}
LoggerError(Owner, Text, Values*) => Story.Say("E<" . Format(Text, Values*) . ">")
LoggerWarn(Owner, Text, Values*) => Story.Say("W<" . Format(Text, Values*) . ">")
LoggerInfo(Owner, Text, Values*) => Story.Say("I<" . Format(Text, Values*) . ">")
LoggerStart(Owner, Text, Values*) => Story.Say("S<" . Format(Text, Values*) . ">")
LoggerSuccess(Owner, Text, Values*) => Story.Say("OK<" . Format(Text, Values*) . ">")
t(Key) => Key
OnError((Err, *) => (FileAppend("failed: " . Err.Message . " " . Err.What . " " . Err.Line . "`n", A_Args[1], "UTF-8-RAW"), 1))
