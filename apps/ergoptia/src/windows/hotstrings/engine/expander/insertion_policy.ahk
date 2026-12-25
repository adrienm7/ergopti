; hotstrings/engine/expander/insertion_policy.ahk

; ==============================================================================
; MODULE: Insertion Policy
; DESCRIPTION:
; The Windows reader of _shared/hotstrings/engine/matcher/insertion_policy.lua:
; how an expansion's text reaches the application in front (typed, typed one key
; at a time, or pasted once), per application and per text. Same inputs, same
; outputs, pinned by _shared/tests/corpus/hotstrings/insertion_policy_vectors.json.
; The output itself stays in insertion_output.ahk and TextSender.
;
; FEATURES & RATIONALE:
; 1. One data file: insertion_policy.json, projected into
;    _generated/insertion_policy_data.ahk, so a key callback never reads a file.
; 2. A line break is not Enter: an output holds each of its line breaks as an
;    Enter key, which sends the message in a chat application.
; 3. A plan, never an effect. A step is a Map: "text" and "route" ("type",
;    "paced", "paste", the last with its "typed" steps for a clipboard that cannot
;    be borrowed), "line_break" (a chord of _InsertionPolicyBreakPrefix) or "key",
;    handed back as the caller gave it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\insertion_policy_data.ahk

; The Send prefix of each line-break chord.
; @param Chord {String} "enter", "shift_enter", "alt_enter" or "ctrl_enter".
; @returns {String}
_InsertionPolicyBreakPrefix(Chord) {
	static Prefixes := Map("enter", "", "shift_enter", "+", "alt_enter", "!", "ctrl_enter", "^")
	if !Prefixes.Has(Chord)
		throw ValueError("insertion policy: unknown typed_break " . String(Chord))
	return Prefixes[Chord]
}

; One host's fields over the defaults. "paste_above" is -1 for a host that is
; never pasted into for its length.
_InsertionPolicyResolve(Data, Host) {
	Field(Name) => Host.Has(Name) ? Host[Name] : Data["default"][Name]
	Above := Field("paste_above")
	if (Above == "never")
		Above := -1
	else if !(Above is Integer) || Above < 0
		throw ValueError("insertion policy: a host has no paste_above")
	Paced := Field("paced") ? true : false
	_InsertionPolicyBreakPrefix(Field("typed_break"))
	return Map("id", Host.Get("id", "default"), "paste_above", Above, "line_breaks", Field("line_breaks"),
		"typed_break", Field("typed_break"), "paced", Paced,
		"key_delay_ms", Paced ? Data["key_delay_ms"] : 0, "pre_paste_ms", Paced ? Data["pre_paste_ms"] : 0)
}

; The shipped rules: the default and one per lowercase process name, built once.
_InsertionPolicyShipped() {
	static Policy := 0
	if (Policy is Map)
		return Policy
	Data := InsertionPolicyShippedData()
	ByProcess := Map()
	for Host in Data["hosts"] {
		Rule := _InsertionPolicyResolve(Data, Host)
		for Process in Host["windows"]
			ByProcess[Process] := Rule
	}
	Policy := Map("default", _InsertionPolicyResolve(Data, Map()), "processes", ByProcess)
	return Policy
}

; The rule of an application; an unknown one gets the default.
; @param Exe {String} The process name.
; @returns {Map}
InsertionPolicyRule(Exe) {
	Policy := _InsertionPolicyShipped()
	return Policy["processes"].Get(StrLower(Trim(Exe)), Policy["default"])
}

; The process names of one host id, as a set.
; @param Id {String} A host id of insertion_policy.json.
; @returns {Map} Lowercase process name -> its rule.
InsertionPolicyProcesses(Id) {
	Names := Map()
	for Process, Rule in _InsertionPolicyShipped()["processes"]
		if (Rule["id"] == Id)
			Names[Process] := Rule
	return Names
}

; Appends a step per line and the line break between two lines.
_InsertionPolicyEachLine(Steps, Rule, Text, OnLine) {
	for Index, Line in StrSplit(Text, "`n") {
		if (Index > 1)
			Steps.Push(Map("line_break", Rule["typed_break"]))
		if (Line != "")
			OnLine.Call(Line)
	}
}

; The typed steps of a text that may hold line breaks.
_InsertionPolicyTypedSteps(Rule, Text) {
	Steps := []
	_InsertionPolicyEachLine(Steps, Rule, Text,
		(Line) => Steps.Push(Map("text", Line, "route", Rule["paced"] ? "paced" : "type")))
	return Steps
}

; Appends one text, pasted for its length, its line breaks or a character no
; key types.
_InsertionPolicyAppendText(Steps, Rule, Text, Typable) {
	Typed := _InsertionPolicyTypedSteps(Rule, Text)
	TooLong := Rule["paste_above"] >= 0 && _TextCodepointLength(Text) > Rule["paste_above"]
	if (Typed.Length == 1 && !TooLong && (!HasMethod(Typable, "Call") || Typable.Call(Text)))
		Steps.Push(Typed[1])
	else
		Steps.Push(Map("text", Text, "route", "paste", "typed", Typed))
}

; Appends one run: text and the line breaks inside or after it, as "`n".
_InsertionPolicyAppendRun(Steps, Rule, Text, Typable) {
	Body := Text
	Trailing := 0
	; A single line that ends on Enter presses it; only a break with text on both
	; sides is a line break outside a chat application.
	if (Rule["line_breaks"] != "soft" && RegExMatch(Text, "sD)^([^\n]*)(\n+)$", &Ended)) {
		Body := Ended[1]
		Trailing := StrLen(Ended[2])
	}
	if RegExMatch(Body, "D)^\n+$") {
		loop StrLen(Body)
			Steps.Push(Map("line_break", Rule["typed_break"]))
	} else if (Rule["line_breaks"] == "enter")
		_InsertionPolicyEachLine(Steps, Rule, Body,
			(Line) => _InsertionPolicyAppendText(Steps, Rule, Line, Typable))
	else if (Body != "")
		_InsertionPolicyAppendText(Steps, Rule, Body, Typable)
	loop Trailing
		Steps.Push(Map("line_break", "enter"))
}

; The ordered steps that insert an output.
; @param Rule {Map} A rule of InsertionPolicyRule.
; @param Parts {Array} Maps holding "text", "line_break" (true) or "key".
; @param Typable {Func|Integer} (Text) => Boolean; 0 types any character.
; @returns {Array}
InsertionPolicyPlan(Rule, Parts, Typable := 0) {
	Steps := []
	Pending := ""
	Flush() {
		if (Pending != "")
			_InsertionPolicyAppendRun(Steps, Rule, Pending, Typable)
		Pending := ""
	}
	for Part in Parts {
		if Part.Has("text")
			Pending .= StrReplace(StrReplace(Part["text"], "`r`n", "`n"), "`r", "`n")
		else if Part.Has("line_break")
			Pending .= "`n"
		else if Part.Has("key") {
			Flush()
			Steps.Push(Map("key", Part["key"]))
		} else
			throw ValueError("insertion policy: a part is a text, a line break or a key")
	}
	Flush()
	return Steps
}

; The steps of a text that is no hotstring output (an AI prediction): each of its
; line feeds is a line break. 0 leaves the text to the caller's own route, where a
; line break would run a command.
; @param Rule {Map}
; @param Text {String}
; @returns {Array|Integer}
InsertionPolicyPlanText(Rule, Text) {
	if (Rule["line_breaks"] == "enter" && RegExMatch(Text, "[\r\n]"))
		return 0
	Soft := Rule
	if (Rule["line_breaks"] != "soft") {
		Soft := Rule.Clone()
		Soft["line_breaks"] := "soft"
	}
	return InsertionPolicyPlan(Soft, [Map("text", Text)])
}

; The parts of a parsed output (SendKeysParseOutput).
; @param Tokens {Array}
; @returns {Array}
InsertionPolicyParts(Tokens) {
	Parts := []
	for Token in Tokens {
		if (Token["kind"] == "text")
			Parts.Push(Map("text", Token["value"]))
		else if (Token["id"] == "enter") {
			loop Token["count"]
				Parts.Push(Map("line_break", true))
		} else
			Parts.Push(Map("key", Token))
	}
	return Parts
}

; The parts of the Send string a registered output became (SendKeysOutputPayload):
; its keys come back as Send text. 0 when it holds a modifier prefix or a group
; this reader does not know, which only a Send string written by hand does.
; @param Payload {String}
; @returns {Array|Integer}
InsertionPolicyPartsOfSend(Payload) {
	Parts := []
	Text := ""
	FlushText() {
		if (Text != "")
			Parts.Push(Map("text", Text))
		Text := ""
	}
	Index := 1
	Size := StrLen(Payload)
	while (Index <= Size) {
		Char := SubStr(Payload, Index, 1)
		if InStr("^!+#~", Char, true)
			return 0
		if (Char != "{") {
			Text .= Char
			Index += 1
			continue
		}
		; "{}}" is the one group whose name is the closing brace.
		Close := InStr(Payload, "}", true, Index + 2)
		if !Close
			return 0
		Group := SubStr(Payload, Index + 1, Close - Index - 1)
		Index := Close + 1
		if (StrLen(Group) == 1)
			Text .= Group
		else if RegExMatch(Group, "iD)^Asc (\d+)$", &Code)
			Text .= Chr(Integer(Code[1]))
		else if RegExMatch(Group, "iD)^Enter(?: (\d+))?$", &Enter) {
			FlushText()
			loop (Enter[1] == "" ? 1 : Integer(Enter[1]))
				Parts.Push(Map("line_break", true))
		} else if RegExMatch(Group, "D)^[A-Za-z0-9]+(?: \d+)?$") {
			FlushText()
			Parts.Push(Map("key", "{" . Group . "}"))
		} else
			return 0
	}
	FlushText()
	return Parts
}

; Whether the ordinary burst already plays these steps as the policy wants them.
; @param Rule {Map}
; @param Steps {Array}
; @returns {Boolean}
InsertionPolicyKeepsBurst(Rule, Steps) {
	if Rule["paced"]
		return Steps.Length == 0
	for Step in Steps {
		if (Step.Get("route", "") == "paste" || Step.Get("line_break", "enter") != "enter")
			return false
	}
	return true
}

; The Send string that types steps, a paste in its typed form.
; @param Steps {Array} Steps whose keys are Send text.
; @returns {String}
InsertionPolicyTypedKeys(Steps) {
	Keys := ""
	for Step in Steps {
		if Step.Has("line_break")
			Keys .= _InsertionPolicyBreakPrefix(Step["line_break"]) . "{Enter}"
		else if Step.Has("key")
			Keys .= Step["key"]
		else if (Step["route"] == "paste")
			Keys .= InsertionPolicyTypedKeys(Step["typed"])
		else
			Keys .= SendEscapeLiteral(Step["text"])
	}
	return Keys
}
