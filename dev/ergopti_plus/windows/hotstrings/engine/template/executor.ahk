; hotstrings/engine/template/executor.ahk

; ==============================================================================
; MODULE: Hotstring Template Operation Executor (Windows)
; DESCRIPTION:
; Executes the ordered operation list the shared renderer returns for a
; hotstring output template (packages/features/hotstrings/docs/hotstring-templates.md, "The operation
; executor contract"): erases the trigger, then performs text, key, cursor,
; paste, notify, beep, open, workflow and wait in order.
;
; FEATURES & RATIONALE:
; 1. One SendInput transaction per segment: the trigger's Backspaces, the
;    text, the chords and the caret steps up to the next paste, effect or wait
;    are one Send string, so no physical key lands inside them. The sink sends
;    it through the hotstring burst path, under the synthetic-input provenance.
; 2. A paste goes through the driver's clipboard paste path (TextSend's
;    clipboard mode and its restore); in Notepad, which drops typed bursts,
;    text goes the same way.
; 3. A wait never blocks: the rest resumes on a timer, and only while the
;    destination is the one the expansion started in.
; 4. A failure stops the sequence and reports the failing operation index; what
;    was typed stays typed. The runner commits counters only after success.
; 5. The end character that completed the trigger follows a template that only
;    types text; a key, a caret move, a wait or an effect consumes it.
; 6. Nothing here logs a value: kinds and indexes only.
; ==============================================================================

#Requires AutoHotkey v2.0

; The operation kinds, in the order their field is looked up.
_HsTplOperationKind(Operation) {
	static Kinds := ["text", "key", "send", "cursor", "paste", "wait", "notify", "beep", "open", "workflow"]
	for Kind in Kinds {
		if Operation.Has(Kind)
			return Kind
	}
	throw ValueError("a rendered template operation has no known kind")
}

/**
 * The operations a template runs in the application in front: a text its
 * insertion rule pastes becomes a paste operation, and a line break ({enter},
 * never {key:enter}) presses the chord that breaks a line there. The executor's
 * paste waits for a busy clipboard, so no typed form is needed.
 * @param {Array} Ops The rendered operations.
 * @param {Map} Rule A rule of InsertionPolicyRule.
 * @returns {Array}
 */
HsTplPlanOperations(Ops, Rule) {
	static Chords := Map("enter", "enter", "shift_enter", "shift+enter", "alt_enter", "alt+enter",
		"ctrl_enter", "ctrl+enter")
	Parts := []
	for Operation in Ops {
		if Operation.Has("text")
			Parts.Push(Map("text", Operation["text"]))
		else if Operation.Has("line_break")
			Parts.Push(Map("line_break", true))
		else
			Parts.Push(Map("key", Operation))
	}
	Planned := []
	for Step in InsertionPolicyPlan(Rule, Parts) {
		if Step.Has("key")
			Planned.Push(Step["key"])
		else if Step.Has("line_break")
			Planned.Push(Map("key", Chords[Step["line_break"]]))
		else if (Step["route"] == "paste")
			Planned.Push(Map("paste", StrReplace(Step["text"], "`n", "`r`n")))
		else
			Planned.Push(Map("text", Step["text"]))
	}
	return Planned
}

/**
 * Runs the operations of one rendered template.
 * Options: "erase" (Backspaces before the first output), "tail" (the end
 * character, typed after a template of text only), "paste_text" (true where
 * text must be pasted), "insertion_rule" (the rule of the application in front,
 * optional), "sink" (Map: burst, paste, notify, beep, open,
 * workflow, after, current, chord) and "finished" (Func(Ok, Reason, Index),
 * called once when the run ends, at once or after a wait).
 */
class HsTplRun {
	__New(Ops, Options) {
		this.Ops := Ops
		this.Options := Options
		this.Sink := Options["sink"]
		this.Erased := false
		this.Keys := ""
		this.Index := 0
		this.Ended := false
		this.TextOnly := true
		for Operation in Ops {
			if (_HsTplOperationKind(Operation) != "text")
				this.TextOnly := false
		}
		if Options.Has("insertion_rule")
			this.Ops := HsTplPlanOperations(Ops, Options["insertion_rule"])
	}

	; Starts the run from the first operation.
	Start() {
		this.Step(1)
		return this
	}

	; Sends the pending segment, the trigger's erasure first.
	Flush() {
		Keys := this.Keys
		this.Keys := ""
		if !this.Erased {
			this.Erased := true
			Erase := this.Options.Get("erase", 0)
			if (Erase > 0)
				Keys := "{Backspace " . Erase . "}" . Keys
		}
		if (Keys == "")
			return true
		return this.Sink["burst"].Call(Keys) ? true : false
	}

	End(Ok, Reason := "") {
		if this.Ended
			return
		this.Ended := true
		Finished := this.Options.Get("finished", 0)
		if !Ok
			LoggerError("HsTemplate", "Template operation {1} failed: {2}.", this.Index, Reason)
		if HasMethod(Finished)
			Finished.Call(Ok, Reason, this.Index)
	}

	; Resumes after an asynchronous operation, in the same destination only.
	Resume(First) {
		if this.Ended
			return
		if !this.Sink["current"].Call() {
			LoggerWarn("HsTemplate", "A template was cancelled while waiting (operation {1}).", First - 1)
			return this.End(false, "cancelled")
		}
		this.Step(First)
	}

	; The verdict of the clipboard paste path.
	Pasted(Next, Ok, *) {
		if !Ok
			return this.End(false, "the paste failed")
		this.Resume(Next)
	}

	; Performs the operations from First on, until the end, a failure or a wait.
	Step(First) {
		Index := First
		while (Index <= this.Ops.Length) {
			this.Index := Index
			Operation := this.Ops[Index]
			Kind := _HsTplOperationKind(Operation)
			if (Kind == "text" && !this.Options.Get("paste_text", false)) {
				this.Keys .= HsTplLiteralKeys(Operation["text"])
			} else if (Kind == "key") {
				Chord := HasMethod(this.Sink.Get("chord", 0)) ? this.Sink["chord"] : HsTplChordKeys
				try this.Keys .= Chord.Call(Operation["key"])
				catch
					return this.End(false, "a chord cannot be pressed")
			} else if (Kind == "send") {
				; A drawn hotstring's own Send string (draws.ahk).
				this.Keys .= Operation["send"]
			} else if (Kind == "cursor") {
				this.Keys .= HsTplCaretKeys(Operation.Get("after", ""))
			} else {
				if !this.Flush()
					return this.End(false, "the output was refused")
				Next := Index + 1
				if (Kind == "text" || Kind == "paste") {
					Text := Operation[Kind]
					this.Sink["paste"].Call(Text, ObjBindMethod(this, "Pasted", Next))
					return
				} else if (Kind == "wait") {
					this.Sink["after"].Call(Operation["wait"], ObjBindMethod(this, "Resume", Next))
					return
				} else if (Kind == "notify") {
					if !this.Sink["notify"].Call(Operation["notify"])
						LoggerWarn("HsTemplate", "The notice of template operation {1} was not shown.", Index)
				} else if (Kind == "beep") {
					if !this.Sink["beep"].Call()
						LoggerWarn("HsTemplate", "The beep of template operation {1} was not played.", Index)
				} else if (Kind == "open") {
					if !HsTplIsWebUrl(Operation["open"]) || !this.Sink["open"].Call(Operation["open"])
						return this.End(false, "the address could not be opened")
				} else if (Kind == "workflow") {
					if !this.Sink["workflow"].Call(Operation["workflow"])
						return this.End(false, "the workflow did not run")
				}
			}
			Index += 1
		}
		if this.TextOnly
			this.Keys .= HsTplLiteralKeys(this.Options.Get("tail", ""))
		if !this.Flush()
			return this.End(false, "the output was refused")
		this.End(true)
	}
}
