; shortcuts/engine/sequences/engine.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Grammar and Engine
; DESCRIPTION:
; Parses the trigger ids of the double-tap and chord-sequence shortcuts
; (ADR 013: double-primary_c, double-shift, seq-primary_k-s, seq-leader-w-v)
; and decides a timed stream of the steps the driver hooks: let through,
; swallow, replay a swallowed first press, fire, wait, cancel. Port of
; _shared/shortcuts/engine/sequences/grammar.lua and engine.lua; the corpus
; _shared/tests/corpus/shortcuts/sequence_vectors.json replays the three.
;
; FEATURES & RATIONALE:
; 1. Pure and tick-driven: times come in, nothing reads a clock or the OS.
; 2. Conflicts are found when the bindings are loaded: a repeated trigger, a
;    prefix of another sequence, a double tap on a sequence's first step and
;    a first step an assigned keyboard slot takes are refused and reported; a
;    chord the OS reserves is only reported. Scopes that cannot meet never
;    conflict.
; 3. The double tap is counted by the shared multi-tap counter.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\shortcut_sequences.ahk
#Include %A_LineFile%\..\..\..\..\keyboard\engine\slot_roles.ahk
#Include %A_LineFile%\..\..\..\..\keyboard\engine\multi_tap.ahk





; ===============================
; ===============================
; ======= 1/ The grammar ========
; ===============================
; ===============================

; Whether a value is in an array, case-exact.
_SeqListHas(List, Value) {
	for Item in List {
		if Item == Value
			return true
	}
	return false
}

/**
 * Classifies one step.
 * @param {String} Step Candidate step.
 * @returns {Map} Map("kind", "slot"|"modifier"|"key"|"leader", "step", Step, "key", Key?), or Map("refusal", Why).
 */
ShortcutSequenceParseStep(Step) {
	Data := ShortcutSequencesData()
	if !(Step is String) || Step == ""
		return Map("refusal", "empty step")
	if Step == Data.LeaderToken
		return Map("kind", "leader", "step", Step)
	if _SeqListHas(SlotRolesData()["modifier_order"], Step)
		return Map("kind", "modifier", "step", Step)
	if _SeqListHas(Data.Keys, Step)
		return Map("kind", "key", "step", Step, "key", Step)
	if Step == Data.CancelKey
		return Map("refusal", "the cancel key is never a step")
	Slot := SlotRoleParse(Step)
	if !Slot.Has("roles")
		return Map("refusal", "unknown step " . Step . ": " . Slot["reason"])
	if !_SeqListHas(Data.Keys, Slot["key"])
		return Map("refusal", "unknown key " . Slot["key"])
	return Map("kind", "slot", "step", Step, "key", Slot["key"])
}

/**
 * Parses a trigger id.
 * @param {String} Trigger Candidate trigger id.
 * @returns {Map} Map("kind", "double"|"sequence", "steps", [...]), or Map("refusal", Why).
 */
ShortcutSequenceParse(Trigger) {
	Data := ShortcutSequencesData()
	if !(Trigger is String) || Trigger == ""
		return Map("refusal", "not a string")
	Tokens := StrSplit(Trigger, Data.Separator)
	Head := Tokens.RemoveAt(1)
	if Head == Data.DoubleKind
		Kind := "double"
	else if Head == Data.SequenceKind
		Kind := "sequence"
	else
		return Map("refusal", "unknown kind " . Head)
	if Kind == "double" && Tokens.Length != 1
		return Map("refusal", "a double tap has exactly one step")
	if Kind == "sequence" && (Tokens.Length < 2 || Tokens.Length > Data.MaxSteps)
		return Map("refusal", "a sequence has 2 to " . Data.MaxSteps . " steps")
	for Index, Token in Tokens {
		Part := ShortcutSequenceParseStep(Token)
		if Part.Has("refusal")
			return Part
		if Part["kind"] == "leader" && (Kind == "double" || Index != 1)
			return Map("refusal", "the leader only starts a sequence")
		if Part["kind"] == "key" && Index == 1
			return Map("refusal", "a bare key cannot start a trigger: it would fire while typing")
		if Part["kind"] == "modifier" && Index != 1
			return Map("refusal", "a lone modifier only starts a trigger")
	}
	return Map("kind", Kind, "steps", Tokens)
}

/**
 * Builds a trigger id.
 * @param {String} Kind "double" or "sequence".
 * @param {Array} Steps Step strings.
 * @returns {String} The trigger, or "" when it is refused.
 */
ShortcutSequenceId(Kind, Steps) {
	Data := ShortcutSequencesData()
	Head := Kind == "double" ? Data.DoubleKind : Kind == "sequence" ? Data.SequenceKind : ""
	if Head == ""
		return ""
	Trigger := Head
	for Step in Steps
		Trigger .= Data.Separator . Step
	return ShortcutSequenceParse(Trigger).Has("refusal") ? "" : Trigger
}

/**
 * Validates the leader setting: "" (no leader) or a slot or lone modifier.
 * @param {String} Leader The configured leader.
 * @returns {Map} Map("leader", Step or "") or Map("refusal", Why).
 */
ShortcutSequenceLeader(Leader) {
	if Leader == ""
		return Map("leader", "")
	Part := ShortcutSequenceParseStep(Leader)
	if Part.Has("refusal")
		return Part
	if Part["kind"] != "slot" && Part["kind"] != "modifier"
		return Map("refusal", "the leader is a shortcut or a lone modifier, not " . Part["kind"])
	return Map("leader", Leader)
}

; Whether a first step is reserved by an operating system ("windows", "macos", "linux").
ShortcutSequenceOsReserved(Driver, Step) {
	Lists := ShortcutSequencesData().OsReserved
	if !Lists.Has(Driver)
		throw ValueError("sequences: unknown driver " . Driver, -1)
	return _SeqListHas(Lists[Driver], Step)
}





; =========================================
; =========================================
; ======= 2/ Conflicts at binding time ====
; =========================================
; =========================================

; A scope as the engine compares it, or "" when invalid. Apps are lowercased.
_SeqNormalizeScope(Binding) {
	if !Binding.Has("scope") || Binding["scope"] == "" || Binding["scope"] == "all"
		return Map("mode", "all", "apps", Map())
	Mode := Binding["scope"]
	if !_SeqListHas(ShortcutSequencesData().ScopeModes, Mode)
		return ""
	Apps := Map()
	for App in Binding.Get("apps", []) {
		if !(App is String) || App == ""
			return ""
		Apps[StrLower(App)] := true
	}
	return Apps.Count == 0 ? "" : Map("mode", Mode, "apps", Apps)
}

; Whether a binding applies in an application ("" when unknown).
_SeqInScope(Scope, App) {
	if Scope["mode"] == "all"
		return true
	Listed := App != "" && Scope["apps"].Has(App)
	return Scope["mode"] == "only" ? Listed : !Listed
}

; Whether two scopes can apply in the same application.
_SeqScopesMeet(A, B) {
	if A["mode"] == "all" || B["mode"] == "all"
		return true
	if A["mode"] == "except" && B["mode"] == "except"
		return true
	if A["mode"] == "only" && B["mode"] == "only" {
		for App in A["apps"] {
			if B["apps"].Has(App)
				return true
		}
		return false
	}
	Only := A["mode"] == "only" ? A : B
	Except := A["mode"] == "only" ? B : A
	for App in Only["apps"] {
		if !Except["apps"].Has(App)
			return true
	}
	return false
}

; Joins the first Last steps.
_SeqJoined(Steps, Last := 0) {
	Last := Last == 0 ? Steps.Length : Last
	Text := ""
	loop Last
		Text .= (A_Index > 1 ? ShortcutSequencesData().Separator : "") . Steps[A_Index]
	return Text
}

/**
 * Checks a binding list.
 * @param {Array} Bindings Maps with "trigger", "action", "swallow"?, "scope"?, "apps"?.
 * @param {Map} Opts Map("leader", Step, "slots", [...], "driver", "windows"|"macos"|"linux"|"").
 * @returns {Map} Map("accepted", [...], "problems", [Map("trigger", "kind", "other")]).
 */
ShortcutSequenceCheck(Bindings, Opts) {
	LeaderCheck := ShortcutSequenceLeader(Opts.Get("leader", ""))
	if LeaderCheck.Has("refusal")
		throw ValueError("sequences: invalid leader " . Opts.Get("leader", "") . ": " . LeaderCheck["refusal"], -1)
	Leader := LeaderCheck["leader"]
	Slots := Map()
	for Slot in Opts.Get("slots", [])
		Slots[Slot] := true
	Accepted := [], Problems := []
	Report := (Trigger, Kind, Other := "") => Problems.Push(Map("trigger", Trigger, "kind", Kind, "other", Other))
	for Binding in Bindings {
		Trigger := Binding["trigger"]
		Parsed := ShortcutSequenceParse(Trigger)
		Action := Binding.Get("action", "")
		if Parsed.Has("refusal") || !(Action is String) || Action == "" {
			Report(Trigger, "invalid")
			continue
		}
		Scope := _SeqNormalizeScope(Binding)
		if Scope == "" {
			Report(Trigger, "invalid_scope")
			continue
		}
		Steps := []
		NoLeader := false
		for Step in Parsed["steps"] {
			if Step == ShortcutSequencesData().LeaderToken {
				if Leader == "" {
					NoLeader := true
					break
				}
				Steps.Push(Leader)
			} else {
				Steps.Push(Step)
			}
		}
		if NoLeader {
			Report(Trigger, "no_leader")
			continue
		}
		if Slots.Has(Steps[1]) {
			Report(Trigger, "slot_taken", Steps[1])
			continue
		}
		Clash := ""
		for Other in Accepted {
			if !_SeqScopesMeet(Scope, Other["scope"])
				continue
			B := Other["steps"]
			if Parsed["kind"] == Other["kind"] && _SeqJoined(Steps) == _SeqJoined(B)
				Clash := ["duplicate", Other["trigger"]]
			else if Parsed["kind"] != Other["kind"] && Steps[1] == B[1]
				Clash := ["double_vs_sequence", Other["trigger"]]
			else if Parsed["kind"] == "sequence" && Other["kind"] == "sequence" {
				Shorter := Min(Steps.Length, B.Length)
				if Steps.Length != B.Length && _SeqJoined(Steps, Shorter) == _SeqJoined(B, Shorter)
					Clash := ["prefix", Other["trigger"]]
			}
			if Clash != ""
				break
		}
		if Clash != "" {
			Report(Trigger, Clash[1], Clash[2])
			continue
		}
		if Opts.Get("driver", "") != "" && ShortcutSequenceOsReserved(Opts["driver"], Steps[1])
			Report(Trigger, "os_reserved", Steps[1])
		Accepted.Push(Map("trigger", Trigger, "action", Action, "kind", Parsed["kind"],
			"steps", Steps, "display", Parsed["steps"], "swallow", Binding.Get("swallow", false) == true,
			"scope", Scope))
	}
	return Map("accepted", Accepted, "problems", Problems)
}





; ================================
; ================================
; ======= 3/ The engine ==========
; ================================
; ================================

class ShortcutSequenceEngine {
	/**
	 * @param {Map} Opts Map("bindings", [...], "leader", Step, "slots", [...], "driver", Name,
	 *   "double_window_ms", Ms, "step_wait_ms", Ms, "unknown", "pass"|"report").
	 */
	__New(Opts) {
		for Name in ["double_window_ms", "step_wait_ms"] {
			Value := Opts.Get(Name, "")
			if !(Value is Integer) || Value < 1
				throw ValueError("sequences: " . Name . " must be a positive whole number of milliseconds, got " . String(Value), -1)
		}
		if !_SeqListHas(ShortcutSequencesData().UnknownContinuation, Opts.Get("unknown", ""))
			throw ValueError("sequences: unknown continuation must be pass or report, got " . Opts.Get("unknown", ""), -1)
		Checked := ShortcutSequenceCheck(Opts.Get("bindings", []), Opts)
		this.StepTimeoutMs := Opts["step_wait_ms"]
		this.Unknown := Opts["unknown"]
		this.ProblemList := Checked["problems"]
		this.Doubles := Map()
		this.Root := Map("children", Map(), "display", [], "leaves", [], "bindings", [])
		this.First := Map()
		this.Counter := MultiTapCounter(Opts["double_window_ms"], 2)
		this.Deferred := ""
		this.Node := ""
		this.Deadline := ""
		for Binding in Checked["accepted"] {
			First := Binding["steps"][1]
			if Binding["kind"] == "double" {
				if !this.Doubles.Has(First)
					this.Doubles[First] := []
				this.Doubles[First].Push(Binding)
				if !this.First.Has(First)
					this.First[First] := Map("step", First, "double", true, "sequence", false, "swallow", false)
				if Binding["swallow"]
					this.First[First]["swallow"] := true
			} else {
				Node := this.Root
				for Index, Step in Binding["steps"] {
					if !Node["children"].Has(Step) {
						Display := []
						loop Index
							Display.Push(Binding["display"][A_Index])
						Node["children"][Step] := Map("children", Map(), "display", Display, "leaves", [], "bindings", [])
					}
					Node := Node["children"][Step]
					Node["leaves"].Push(Binding)
				}
				Node["bindings"].Push(Binding)
				if !this.First.Has(First)
					this.First[First] := Map("step", First, "double", false, "sequence", true, "swallow", true)
			}
		}
	}

	Problems() => this.ProblemList

	; The steps the driver must hook, sorted by step.
	FirstSteps() {
		List := []
		for Step, Entry in this.First
			List.Push(Map("step", Entry["step"], "double", Entry["double"], "sequence", Entry["sequence"], "swallow", Entry["swallow"]))
		return List
	}

	; Whether a step needs the engine at all.
	IsHooked(Step) => this.Node != "" || this.Deferred != "" || this.First.Has(Step)

	Waiting() => this.Node != ""

	NextDeadline() {
		Deferred := this.Deferred != "" ? this.Deferred["deadline"] : ""
		if this.Deadline != "" && Deferred != ""
			return Min(this.Deadline, Deferred)
		return this.Deadline != "" ? this.Deadline : Deferred
	}

	; The first binding of a list that applies in an application.
	static Pick(List, App) {
		for Binding in List {
			if _SeqInScope(Binding["scope"], App)
				return Binding
		}
		return ""
	}

	static Live(Node, App) => Node != "" && ShortcutSequenceEngine.Pick(Node["leaves"], App) != ""

	/**
	 * What a waiting sequence can become, sorted by step.
	 * @returns {Array} Maps ("step", "action", "trigger") or ("step", "prefix").
	 */
	Hints(App := "") {
		List := []
		if this.Node == ""
			return List
		for Step, Child in this.Node["children"] {
			if !ShortcutSequenceEngine.Live(Child, App)
				continue
			Done := ShortcutSequenceEngine.Pick(Child["bindings"], App)
			if Done != "" && Child["children"].Count == 0
				List.Push(Map("step", Step, "action", Done["action"], "trigger", Done["trigger"]))
			else
				List.Push(Map("step", Step, "prefix", ShortcutSequencesData().SequenceKind
					. ShortcutSequencesData().Separator . _SeqJoined(Child["display"])))
		}
		return List
	}

	PathDisplay() => this.Node != "" ? this.Node["display"] : []

	ResetSequence() {
		this.Node := ""
		this.Deadline := ""
	}

	FlushDeferred() {
		Step := this.Deferred != "" ? this.Deferred["step"] : ""
		this.Deferred := ""
		return Step
	}

	; Another key, which the engine does not hook, went down.
	Interrupt() {
		this.Counter.Interrupt()
		Decision := Map()
		Replay := this.FlushDeferred()
		if Replay != ""
			Decision["replay"] := Replay
		return Decision
	}

	; Cancels everything: Escape from a capture, a pause, a reload.
	Cancel() {
		this.Counter.Reset()
		this.Deferred := ""
		WasWaiting := this.Node != ""
		this.ResetSequence()
		Decision := Map("cancelled", "escape")
		if WasWaiting
			Decision["consume"] := true
		return Decision
	}

	; Advances time; Map() when nothing expired.
	Tick(NowMs) {
		Decision := Map()
		if this.Deadline != "" && NowMs > this.Deadline {
			this.ResetSequence()
			Decision["cancelled"] := "timeout"
		}
		if this.Deferred != "" && NowMs > this.Deferred["deadline"]
			Decision["replay"] := this.FlushDeferred()
		return Decision
	}

	/**
	 * Decides one press of a hooked step, or of any key while a sequence waits.
	 * @param {String} Step The step pressed.
	 * @param {Integer} NowMs The press's time.
	 * @param {String} App The lowercased application id, "" when unknown.
	 * @param {Boolean} IsRepeat An auto-repeat of a held key.
	 * @returns {Map} Only what is set: consume, fire (binding), replay, waiting, cancelled, unknown.
	 */
	Press(Step, NowMs, App := "", IsRepeat := false) {
		App := StrLower(App)
		Expired := this.Tick(NowMs)
		Decision := Map()
		if Expired.Has("replay")
			Decision["replay"] := Expired["replay"]

		if this.Node != "" {
			if IsRepeat {
				Decision["consume"] := true
				return Decision
			}
			if Step == ShortcutSequencesData().CancelKey {
				this.ResetSequence()
				Decision["consume"] := true
				Decision["cancelled"] := "escape"
				return Decision
			}
			Child := this.Node["children"].Get(Step, "")
			if ShortcutSequenceEngine.Live(Child, App) {
				Done := ShortcutSequenceEngine.Pick(Child["bindings"], App)
				Decision["consume"] := true
				if Done != "" && Child["children"].Count == 0 {
					this.ResetSequence()
					Decision["fire"] := Done
				} else {
					this.Node := Child
					this.Deadline := NowMs + this.StepTimeoutMs
					Decision["waiting"] := true
				}
				return Decision
			}
			Path := []
			for Shown in this.Node["display"]
				Path.Push(Shown)
			Path.Push(Step)
			this.ResetSequence()
			Decision["cancelled"] := "unknown"
			Decision["unknown"] := Path
			if this.Unknown == "report"
				Decision["consume"] := true
			return Decision
		}

		if IsRepeat {
			this.Counter.RepeatSeen(Step)
			if this.Deferred != "" && this.Deferred["step"] == Step
				Decision["replay"] := this.FlushDeferred()
			if this.First.Has(Step) && this.First[Step]["sequence"]
				Decision["consume"] := true
			return Decision
		}

		Double := ShortcutSequenceEngine.Pick(this.Doubles.Get(Step, []), App)
		if Double != "" {
			if this.Deferred != "" && this.Deferred["step"] != Step {
				Decision["replay"] := this.FlushDeferred()
				this.Counter.Interrupt()
			}
			if this.Counter.Tap(Step, NowMs) == 2 {
				this.Counter.Reset()
				this.Deferred := ""
				Decision["consume"] := true
				Decision["fire"] := Double
				return Decision
			}
			if Double["swallow"] {
				this.Deferred := Map("step", Step, "deadline", NowMs + this.Counter.WindowMs)
				Decision["consume"] := true
			}
			return Decision
		}

		Child := this.Root["children"].Get(Step, "")
		if ShortcutSequenceEngine.Live(Child, App) {
			if this.Deferred != ""
				Decision["replay"] := this.FlushDeferred()
			this.Counter.Interrupt()
			this.Node := Child
			this.Deadline := NowMs + this.StepTimeoutMs
			Decision["consume"] := true
			Decision["waiting"] := true
			return Decision
		}

		if this.Deferred != ""
			Decision["replay"] := this.FlushDeferred()
		this.Counter.Interrupt()
		return Decision
	}
}
