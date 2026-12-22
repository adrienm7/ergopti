; hotstrings/engine/template/tag_parser.ahk

; ==============================================================================
; MODULE: Hotstring Template Parser
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/parser.lua.
; Parses the `output` of a `template = true` hotstring into a tree of parts:
; literal text, variables with their filters, key presses, waits and the block
; constructs (`{repeat:N}`, `{if:...}`). Every defect (an unknown name, a bad
; argument, an unbalanced brace, an unclosed block) is a refusal from the
; registry's closed vocabulary, with the 1-based code point position of the
; offending tag, so the loader can refuse the entry once.
;
; FEATURES & RATIONALE:
; 1. Opt-in per entry: `{{` and `}}` are literal braces, and nothing here runs
;    for an entry without `template = true`.
; 2. Two escape layers: a backslash protects `{ } | , : = ~` inside a tag; the
;    text arguments then decode `\\`, `\n` and `\t`, a regex keeps its own.
; 3. Every limit comes from the registry (template_variables.json); none is
;    copied here.
; 4. AutoHotkey has no nil: an absent node field is "", and IsObject tells a
;    parsed sub-structure apart.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\util.ahk
#Include %A_LineFile%\..\regex.ahk
#Include %A_LineFile%\..\calc.ahk
#Include %A_LineFile%\..\datetime.ahk
#Include %A_LineFile%\..\functions\numbers.ahk
#Include %A_LineFile%\..\functions\number_words.ahk

; A parse or render refusal: a reason of the registry's closed vocabulary.
class HsTplRefusal extends Error {
	__New(Reason, Pos := 0, Name := unset) {
		super.__New("template refusal: " . Reason)
		this.Reason := Reason
		this.Pos := Pos
		this.HasName := IsSet(Name)
		this.Name := IsSet(Name) ? Name : ""
	}
}

global HSTPL_MILLISECONDS_PER_SECOND := 1000





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

; Families whose value a filter may change.
_HsTplFilterable(Family) {
	return Family == "text" || Family == "time" || Family == "generators"
}

; Variables that act on the keyboard, the clipboard or the desktop.
_HsTplIsActionName(Name) {
	static Actions := Map("key", 1, "enter", 1, "tab", 1, "wait", 1, "sleep", 1, "paste", 1, "notify", 1,
		"beep", 1, "open", 1, "workflow", 1, "ask", 1, "click", 1)
	return Actions.Has(Name)
}

; Argument kinds whose argument is the rest of the tag, verbatim.
_HsTplIsRawArgument(Kind) {
	return Kind == "text" || Kind == "name_value" || Kind == "condition" || Kind == "choices_pipe" || Kind == "url"
}

; Reads a bounded decimal integer, or refuses.
_HsTplInteger(Source, Low, High, Position, Reason := "bad_argument") {
	if (!RegExMatch(Source, "^[0-9]+\z") || StrLen(Source) > 9)
		throw HsTplRefusal(Reason, Position)
	Value := Integer(Source)
	if (Value < Low || Value > High)
		throw HsTplRefusal(Reason, Position)
	return Value
}

; Reads a name (counter and local variable names).
_HsTplName(Registry, Source, Position) {
	if (!RegExMatch(Source, "^[A-Za-z0-9_]+\z") || StrLen(Source) > Registry.Limits["name_max_chars"])
		throw HsTplRefusal("bad_argument", Position)
	return Source
}





; ============================
; ============================
; ======= 2/ Arguments =======
; ============================
; ============================

; Parses a duration: 500, 500ms, 2s, 1.5s; returns milliseconds.
_HsTplDuration(Source, Position) {
	if !RegExMatch(Source, "^([0-9]+\.?[0-9]*)([A-Za-z]*)\z", &Found)
		throw HsTplRefusal("bad_duration", Position)
	Digits := Found[1], Unit := Found[2]
	if (SubStr(Digits, -1) == ".")
		throw HsTplRefusal("bad_duration", Position)
	if (Unit == "")
		Unit := "ms"
	if (Unit == "ms")
		Scale := 1
	else if (Unit == "s")
		Scale := HSTPL_MILLISECONDS_PER_SECOND
	else
		throw HsTplRefusal("bad_duration", Position)
	if (Unit == "ms" && InStr(Digits, "."))
		throw HsTplRefusal("bad_duration", Position)
	Value := _HsTplFloorF(Float(Digits) * Scale + 0.5)
	if (Value < 1)
		throw HsTplRefusal("bad_duration", Position)
	return Abs(Value) < HSTPL_CALC_INTEGRAL_FLOOR ? Integer(Value) : Value
}

; Parses a key chord ctrl+shift+left*3 into modifiers, key and repeat count.
_HsTplChord(Registry, Source, Position) {
	Body := Source
	Count := 1
	if RegExMatch(Source, "s)^(.*?)\*([0-9]+)\z", &Found) {
		Body := Found[1]
		Count := _HsTplInteger(Found[2], 1, Registry.Limits["repeat_max"], Position, "bad_key")
	}
	Parts := HsTplSplit(Body, "+")
	Last := Parts[Parts.Length]
	Aliases := Registry.Data["key_aliases"]
	KeyName := Aliases.Get(StrLower(Last), StrLower(Last))
	if !Registry.Key.Has(KeyName)
		throw HsTplRefusal("bad_key", Position, Last)
	Modifiers := Map()
	Index := 1
	while (Index < Parts.Length) {
		Modifier := Registry.Data["modifiers"].Get(StrLower(Parts[Index]), "")
		if (Modifier == "")
			throw HsTplRefusal("bad_key", Position, Parts[Index])
		Modifiers[Modifier] := true
		Index += 1
	}
	return { modifiers: Modifiers, key: KeyName, count: Count }
}

; The weekday an offset such as +mon starts with (0 is Sunday), or -1.
_HsTplOffsetWeekday(Registry, Source) {
	if RegExMatch(Source, "^[+-]") {
		for Index, Id in Registry.Data["offset_weekdays"] {
			if (SubStr(Source, 2, StrLen(Id)) == Id)
				return Index - 1
		}
	}
	return -1
}

; Whether a text starts with a date offset.
_HsTplStartsOffset(Registry, Source) {
	return RegExMatch(Source, "^[+-][0-9]") > 0 || _HsTplOffsetWeekday(Registry, Source) >= 0
}

; Reads one +7d or +mon offset off the front of Rest.
_HsTplReadOffset(Registry, &Rest, Position) {
	if !_HsTplStartsOffset(Registry, Rest)
		throw HsTplRefusal("bad_argument", Position)
	Direction := SubStr(Rest, 1, 1) == "-" ? -1 : 1
	Weekday := _HsTplOffsetWeekday(Registry, Rest)
	if (Weekday >= 0) {
		Rest := SubStr(Rest, 2 + StrLen(Registry.Data["offset_weekdays"][Weekday + 1]))
		return { amount: Direction, unit: "", weekday: Weekday }
	}
	RegExMatch(Rest, "^[+-]([0-9]+)", &Digits)
	UnitAt := StrLen(Digits[0]) + 1
	for Candidate in Registry.Data["offset_units"] {
		if (SubStr(Rest, UnitAt, StrLen(Candidate)) == Candidate) {
			if (StrLen(Digits[1]) > 6 || Integer(Digits[1]) > Registry.Limits["offset_amount_max"])
				break
			Rest := SubStr(Rest, UnitAt + StrLen(Candidate))
			return { amount: Direction * Integer(Digits[1]), unit: Candidate, weekday: "" }
		}
	}
	throw HsTplRefusal("bad_argument", Position)
}

; Whether a list holds a text.
_HsTplListHas(List, Wanted) {
	for Item in List {
		if (Item == Wanted)
			return true
	}
	return false
}

; Parses the argument of date, time and datetime: [OFFSETS,]FORMAT or [OFFSETS,]STYLE.
_HsTplDateArgument(Registry, Name, Source, Position) {
	Offsets := []
	FormatText := Source
	HasFormat := true
	if _HsTplStartsOffset(Registry, Source) {
		Head := Source
		HasFormat := false
		Comma := HsTplFindUnescaped(Source, ",")
		if Comma {
			Head := SubStr(Source, 1, Comma - 1)
			FormatText := SubStr(Source, Comma + 1)
			HasFormat := true
		}
		Rest := Head
		while (Rest != "")
			Offsets.Push(_HsTplReadOffset(Registry, &Rest, Position))
	}
	if (!HasFormat || FormatText == "")
		return { offsets: Offsets, tokens: "", style: "" }
	Styles := Registry.Data["date_styles"]
	if !_HsTplListHas(Styles["date"], FormatText)
		return { offsets: Offsets, tokens: HsTplDateParseFormat(HsTplUnescapeTag(FormatText), Registry), style: "" }
	if !_HsTplListHas(Styles[Name], FormatText)
		throw HsTplRefusal("bad_argument", Position, Name)
	return { offsets: Offsets, tokens: "", style: FormatText }
}

; Reads the options of the number functions into the node: a language, the mark
; that writes the decimals and, for `number`, a decimal count; each at most once.
_HsTplNumberOptions(Registry, Node, Kind, Source, Position) {
	if (Source == "")
		return
	for Option in HsTplSplit(Source, ",") {
		Slot := ""
		Value := Option
		if _HsTplListHas(Registry.Data["number_marks"], Option) {
			Slot := "mark"
		} else if (Kind == "number_format" && RegExMatch(Option, "^[0-9]+\z")) {
			Slot := "decimals"
			Value := _HsTplInteger(Option, 0, Registry.Limits["number_max_decimals"], Position)
		} else if RegExMatch(Option, "^[A-Za-z]{2}-?[A-Za-z]*\z") {
			Known := Kind == "number_format" ? HsTplLocaleFor(Registry, Option) : HsTplWordsFor(Registry, Option)
			if IsObject(Known)
				Slot := "language"
		}
		if (Slot == "" || Node.%Slot% !== "")
			throw HsTplRefusal("bad_argument", Position, Node.name)
		Node.%Slot% := Value
	}
}

; Checks a relative path under the personal folder.
_HsTplRelativePath(Registry, Source, Position) {
	Clean := HsTplUnescapeTag(Source)
	if (Clean == "" || HsTplLength(Clean) > Registry.Limits["relative_path_max_chars"]
		|| RegExMatch(Clean, "[\x00-\x1F\x7F\\:]") || SubStr(Clean, 1, 1) == "/" || SubStr(Clean, 1, 1) == "~")
		throw HsTplRefusal("bad_argument", Position)
	for Segment in HsTplSplit(Clean, "/") {
		if (Segment == "" || Segment == "." || Segment == "..")
			throw HsTplRefusal("bad_argument", Position)
	}
	return Clean
}

; Whether a text is an http(s) URL without whitespace.
HsTplIsWebUrl(Source) {
	return RegExMatch(Source, "^https?://[^ \t\n\x0B\f\r]+\z") > 0
}

; Reads the #category of a draw: any text of one line after the #.
_HsTplCategory(Registry, Source, Name, Position) {
	Category := HsTplTrim(SubStr(Source, 2))
	if (SubStr(Source, 1, 1) != "#" || Category == "" || RegExMatch(Category, "[\x00-\x1F\x7F]")
		|| HsTplLength(Category) > Registry.Limits["category_max_chars"])
		throw HsTplRefusal("bad_argument", Position, Name)
	return Category
}

; The draw a whole output is; a draw with anything around it is refused.
_HsTplWholeDraw(Nodes, Found) {
	if !IsObject(Found)
		return ""
	if (Nodes.Length != 1 || Nodes[1] != Found || Found.filters.Length > 0)
		throw HsTplRefusal("not_whole_output", Found.pos, Found.name)
	return { from: Found.name, category: Found.category }
}

; Splits a raw list argument into literal options.
_HsTplChoices(Source, Separator) {
	Options := []
	for Piece in HsTplSplit(Source, Separator)
		Options.Push(HsTplLiteral(Piece))
	return Options
}





; ========================================
; ========================================
; ======= 3/ Variables and filters =======
; ========================================
; ========================================

; The integer bounds of an int_LOW_HIGH argument kind.
_HsTplIntBounds(Registry, Kind, &Low, &High) {
	if (Kind == "int_repeat") {
		Low := 1, High := Registry.Limits["repeat_max"]
		return
	}
	if !RegExMatch(Kind, "^int_([0-9]+)_([0-9]+)\z", &Found)
		throw ValueError("template registry: unknown integer kind " . Kind)
	Low := Integer(Found[1]), High := Integer(Found[2])
}

; Parses one filter segment name[:argument].
_HsTplParseFilter(Registry, Segment, Position, State) {
	Colon := HsTplFindUnescaped(Segment, ":")
	Name := Colon ? SubStr(Segment, 1, Colon - 1) : Segment
	HasArgument := Colon > 0
	Argument := Colon ? SubStr(Segment, Colon + 1) : ""
	if !Registry.Filter.Has(Name)
		throw HsTplRefusal("unknown_filter", Position, Name)
	Entry := Registry.Filter[Name]
	Kind := Entry["arg"]
	; An optional argument has one written default, read as if the user typed it.
	if (!HasArgument && Entry.Has("arg_default")) {
		HasArgument := true
		Argument := Entry["arg_default"]
	}
	Node := { name: Name, sink: Entry["sink"] ? true : false, n: "", first: "", second: "", program: "", text: "",
		name_arg: "", language: "", mark: "", decimals: "" }
	if (Kind == "none") {
		if HasArgument
			throw HsTplRefusal("unexpected_argument", Position, Name)
		return Node
	}
	if !HasArgument
		throw HsTplRefusal("missing_argument", Position, Name)
	if (SubStr(Kind, 1, 4) == "int_") {
		_HsTplIntBounds(Registry, Kind, &Low, &High)
		Node.n := _HsTplInteger(Argument, Low, High, Position)
	} else if (Kind == "replace" || Kind == "between") {
		Pieces := HsTplSplit(Argument, ",")
		if (Pieces.Length != 2 || (Kind == "replace" && Pieces[1] == ""))
			throw HsTplRefusal("bad_argument", Position, Name)
		Node.first := HsTplLiteral(Pieces[1])
		Node.second := HsTplLiteral(Pieces[2])
	} else if (Kind == "regex") {
		Node.program := HsTplRegexCompile(HsTplUnescapeTag(Argument), Registry.Limits["regex_quantifier_max"])
		if (!IsObject(Node.program) || Argument == "")
			throw HsTplRefusal("bad_regex", Position, Name)
	} else if (Kind == "text") {
		Node.text := HsTplLiteral(Argument)
	} else if (Kind == "choice") {
		if !_HsTplListHas(Entry["values"], Argument)
			throw HsTplRefusal("bad_argument", Position, Name)
		Node.text := Argument
	} else if (Kind == "number_format" || Kind == "number_words") {
		_HsTplNumberOptions(Registry, Node, Kind, Argument, Position)
	} else if (Kind == "pad") {
		Pieces := HsTplSplit(Argument, ",")
		; The pad width bound is the Lua and JavaScript ports' own literal.
		Node.n := _HsTplInteger(Pieces[1], 1, 999, Position)
		Node.text := "0"
		if (Pieces.Length > 2)
			throw HsTplRefusal("bad_argument", Position, Name)
		if (Pieces.Length == 2) {
			Node.text := HsTplLiteral(Pieces[2])
			if (HsTplLength(Node.text) != 1)
				throw HsTplRefusal("bad_argument", Position, Name)
		}
	} else if (Kind == "name") {
		Node.name_arg := _HsTplName(Registry, Argument, Position)
		State.Locals[Node.name_arg] := true
	}
	return Node
}

; A fresh variable node; every field the renderer reads exists.
_HsTplVariableNode(Name, Position) {
	return { t: "var", name: Name, pos: Position, filters: [], n: "", field: "", path: "", date: "", min: "",
		max: "", name_arg: "", expression: "", options: "", chord: "", text: "", ms: "", workflow: "", url: "", category: "" }
}

; Parses name[:argument][|filter...] into a variable node.
_HsTplParseVariable(Registry, Body, Position, State) {
	Limit := HsTplFindUnescaped(Body, ":|")
	Name := Limit ? SubStr(Body, 1, Limit - 1) : Body
	if (Name == "")
		throw HsTplRefusal("empty_tag", Position)
	if (!Registry.Var.Has(Name) || !RegExMatch(Name, "^[a-z_]+\z"))
		throw HsTplRefusal("unknown_variable", Position, Name)
	Variable := Registry.Var[Name]
	if (State.Os != "" && Variable["os"].Get(State.Os, "") == "no")
		throw HsTplRefusal("unavailable_on_os", Position, Name)
	Separator := Limit ? SubStr(Body, Limit, 1) : ""
	Rest := Limit ? SubStr(Body, Limit + 1) : ""
	Kind := Variable["arg"]
	HasArgument := false
	Argument := ""
	Filters := []
	if (Separator == ":") {
		HasArgument := true
		if _HsTplIsRawArgument(Kind) {
			Argument := Rest
		} else {
			Pieces := HsTplSplit(Rest, "|")
			Argument := Pieces[1]
			Index := 2
			while (Index <= Pieces.Length) {
				Filters.Push(Pieces[Index])
				Index += 1
			}
		}
	} else if (Separator == "|") {
		Filters := HsTplSplit(Rest, "|")
	}
	if Variable.Get("secret", false)
		State.Secret := true
	if (!HasArgument && Variable.Has("arg_default")) {
		HasArgument := true
		Argument := Variable["arg_default"]
	}
	Node := _HsTplVariableNode(Name, Position)
	if (Kind == "none") {
		if HasArgument
			throw HsTplRefusal("unexpected_argument", Position, Name)
	} else if !HasArgument {
		if Variable["required"]
			throw HsTplRefusal("missing_argument", Position, Name)
	} else if (Argument == "" && Kind != "text") {
		throw HsTplRefusal(Variable["required"] ? "missing_argument" : "bad_argument", Position, Name)
	}
	if (HasArgument && Kind != "none")
		_HsTplParseArgument(Registry, Node, Kind, Argument, Position, State)
	if (Filters.Length > 0) {
		if (!(_HsTplFilterable(Variable["family"]) || Name == "get") || Name == "choose")
			throw HsTplRefusal("unexpected_argument", Position, Name)
		for Index, Segment in Filters {
			Filter := _HsTplParseFilter(Registry, Segment, Position, State)
			if (Filter.sink && Index != Filters.Length)
				throw HsTplRefusal("bad_argument", Position, Filter.name)
			Node.filters.Push(Filter)
		}
	}
	return Node
}

; Reads the argument of a variable into its node.
_HsTplParseArgument(Registry, Node, Kind, Argument, Position, State) {
	Name := Node.name
	if (SubStr(Kind, 1, 4) == "int_") {
		_HsTplIntBounds(Registry, Kind, &Low, &High)
		Node.n := _HsTplInteger(Argument, Low, High, Position)
	} else if (Kind == "pi_field") {
		Node.field := HsTplUnescapeTag(Argument)
		if !Registry.PiField.Has(Node.field)
			throw HsTplRefusal("bad_argument", Position, Name)
	} else if (Kind == "relpath") {
		Node.path := _HsTplRelativePath(Registry, Argument, Position)
	} else if (Kind == "date_format") {
		Node.date := _HsTplDateArgument(Registry, Name, Argument, Position)
	} else if (Kind == "category" || (Kind == "random_range" && SubStr(Argument, 1, 1) == "#")) {
		Node.category := _HsTplCategory(Registry, HsTplUnescapeTag(Argument), Name, Position)
	} else if (Kind == "random_range") {
		if !RegExMatch(Argument, "^([0-9]+)-([0-9]+)\z", &Found)
			throw HsTplRefusal("bad_argument", Position, Name)
		Node.min := _HsTplInteger(Found[1], 0, 2147483647, Position)
		Node.max := _HsTplInteger(Found[2], Node.min, 2147483647, Position)
	} else if (Kind == "name") {
		Node.name_arg := _HsTplName(Registry, Argument, Position)
	} else if (Kind == "expression") {
		Clean := HsTplUnescapeTag(Argument)
		if (HsTplLength(Clean) > Registry.Limits["calc_max_chars"])
			throw HsTplRefusal("bad_expression", Position, Name)
		Node.expression := HsTplCalcParse(Clean)
		if !IsObject(Node.expression)
			throw HsTplRefusal("bad_expression", Position, Name)
	} else if (Kind == "choices_pipe") {
		Node.options := _HsTplChoices(Argument, "|")
	} else if (Kind == "choices_comma") {
		Node.options := _HsTplChoices(Argument, ",")
	} else if (Kind == "chord") {
		Node.chord := _HsTplChord(Registry, HsTplUnescapeTag(Argument), Position)
	} else if (Kind == "text") {
		Node.text := HsTplLiteral(Argument)
	} else if (Kind == "duration") {
		Node.ms := _HsTplDuration(HsTplUnescapeTag(Argument), Position)
	} else if (Kind == "workflow_id") {
		Node.workflow := HsTplUnescapeTag(Argument)
		if (!RegExMatch(Node.workflow, "^[A-Za-z0-9_-]+\z")
			|| StrLen(Node.workflow) > Registry.Limits["workflow_id_max_chars"])
			throw HsTplRefusal("bad_argument", Position, Name)
	} else if (Kind == "url") {
		Node.url := HsTplLiteral(Argument)
		if !HsTplIsWebUrl(Node.url)
			throw HsTplRefusal("bad_argument", Position)
	} else if (Kind == "name_value") {
		Equals := HsTplFindUnescaped(Argument, "=")
		if !Equals
			throw HsTplRefusal("bad_argument", Position, Name)
		Node.name_arg := _HsTplName(Registry, SubStr(Argument, 1, Equals - 1), Position)
		Node.text := HsTplLiteral(SubStr(Argument, Equals + 1))
		State.Locals[Node.name_arg] := true
	}
	if (Name == "sleep")
		Node.ms := Node.n * HSTPL_MILLISECONDS_PER_SECOND
}

; Parses the condition of {if:...}: a value, optionally compared.
_HsTplParseCondition(Registry, Source, Position, State) {
	OperatorAt := HsTplFindUnescaped(Source, "=~")
	Left := Source
	Operator := ""
	Expected := ""
	if OperatorAt {
		Operator := SubStr(Source, OperatorAt, 1)
		Left := SubStr(Source, 1, OperatorAt - 1)
		if (Operator == "=" && SubStr(Left, -1) == "!") {
			Operator := "!="
			Left := SubStr(Left, 1, -1)
		}
		Expected := HsTplLiteral(SubStr(Source, OperatorAt + 1))
	}
	Subject := _HsTplParseVariable(Registry, Left, Position, State)
	if (Subject.category != "")
		throw HsTplRefusal("not_whole_output", Position, Subject.name)
	if !(_HsTplFilterable(Registry.Var[Subject.name]["family"]) || Subject.name == "get")
		throw HsTplRefusal("bad_condition", Position, Subject.name)
	for Filter in Subject.filters {
		if Filter.sink
			throw HsTplRefusal("bad_condition", Position, Filter.name)
	}
	return { subject: Subject, operator: Operator, value: Expected }
}





; ===========================
; ===========================
; ======= 4/ Template =======
; ===========================
; ===========================

; Whether a node acts on the keyboard, the clipboard or the desktop.
_HsTplIsAction(Node) {
	if (Node.t != "var")
		return false
	if _HsTplIsActionName(Node.name)
		return true
	for Filter in Node.filters {
		if Filter.sink
			return true
	}
	return false
}

; Appends a node to the open block; nothing that acts may follow the cursor.
_HsTplEmit(State, Node) {
	if (State.Cursor && _HsTplIsAction(Node))
		throw HsTplRefusal("cursor_not_last", Node.pos, Node.name)
	State.Stack[State.Stack.Length].list.Push(Node)
}

; Closes the pending literal text into a text node.
_HsTplFlush(State) {
	if (State.Pending != "") {
		State.Stack[State.Stack.Length].list.Push({ t: "text", s: State.Pending })
		State.Pending := ""
	}
}

; Parses the body of one tag.
_HsTplParseTag(Registry, State, Body, Position) {
	Frame := State.Stack[State.Stack.Length]
	RegExMatch(Body, "^[a-z_/]*", &Found)
	Head := Found[0]
	After := SubStr(Body, StrLen(Head) + 1)
	if (Head == "/repeat" || Head == "/if") {
		if (After != "")
			throw HsTplRefusal("unexpected_argument", Position, Head)
		if (Frame.kind != SubStr(Head, 2))
			throw HsTplRefusal("unexpected_block_end", Position, Head)
		State.Stack.Pop()
		return
	}
	if (Head == "else") {
		if (After != "")
			throw HsTplRefusal("unexpected_argument", Position, Head)
		if (Frame.kind != "if" || Frame.in_else)
			throw HsTplRefusal("unexpected_block_end", Position, Head)
		Frame.in_else := true
		Frame.list := Frame.node.no
		return
	}
	if (Head == "repeat" || Head == "if") {
		if (State.Stack.Length - 1 >= Registry.Limits["nesting_max"])
			throw HsTplRefusal("nesting_too_deep", Position, Head)
		if (SubStr(After, 1, 1) != ":")
			throw HsTplRefusal("missing_argument", Position, Head)
		if (Head == "repeat") {
			Node := { t: "repeat", pos: Position, name: "repeat", filters: [], body: [] }
			Node.n := _HsTplInteger(HsTplUnescapeTag(SubStr(After, 2)), 1, Registry.Limits["repeat_max"], Position)
			_HsTplEmit(State, Node)
			State.Stack.Push({ kind: "repeat", node: Node, list: Node.body, pos: Position, in_else: false })
		} else {
			if (State.Os != "" && Registry.Var["if"]["os"].Get(State.Os, "") == "no")
				throw HsTplRefusal("unavailable_on_os", Position, Head)
			Node := { t: "if", pos: Position, name: "if", filters: [], yes: [], no: [] }
			Node.condition := _HsTplParseCondition(Registry, SubStr(After, 2), Position, State)
			_HsTplEmit(State, Node)
			State.Stack.Push({ kind: "if", node: Node, list: Node.yes, pos: Position, in_else: false })
		}
		return
	}
	Node := _HsTplParseVariable(Registry, Body, Position, State)
	if (Node.category != "" && !IsObject(State.Draw))
		State.Draw := Node
	if (Node.name == "cursor") {
		if State.Cursor
			throw HsTplRefusal("duplicate_cursor", Position)
		for Open in State.Stack {
			if (Open.kind == "repeat")
				throw HsTplRefusal("cursor_not_last", Position, "cursor")
		}
		State.Cursor := true
	}
	_HsTplEmit(State, Node)
}

; Parses a template.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Template The entry's output.
; @param {String} Os "windows", "macos" or "linux" checks availability; "" skips it.
; @returns {Map} ok = true with nodes, secret (a password is drawn)
;   and draw ({ from, category } when the whole output is a #category draw), or ok = false with reason, pos and name.
HsTplParse(Registry, Template, Os := "") {
	State := { Os: Os, Locals: Map(), Cursor: false, Pending: "", Secret: false, Draw: "" }
	try {
		if (HsTplLength(Template) > Registry.Limits["template_max_chars"])
			throw HsTplRefusal("template_too_long", 1)
		Root := []
		State.Stack := [{ kind: "root", list: Root, pos: 1, in_else: false }]
		Size := StrLen(Template)
		Index := 1
		while (Index <= Size) {
			Character := SubStr(Template, Index, 1)
			Following := SubStr(Template, Index + 1, 1)
			if (Character == "{" && Following == "{") {
				State.Pending .= "{"
				Index += 2
			} else if (Character == "}" && Following == "}") {
				State.Pending .= "}"
				Index += 2
			} else if (Character == "}") {
				throw HsTplRefusal("unbalanced_brace", HsTplPosition(Template, Index))
			} else if (Character == "{") {
				Position := HsTplPosition(Template, Index)
				Scan := Index + 1
				Closing := 0
				while (Scan <= Size) {
					Current := SubStr(Template, Scan, 1)
					if (Current == "\") {
						Scan += 2
					} else if (Current == "}") {
						Closing := Scan
						break
					} else if (Current == "{") {
						break
					} else {
						Scan += 1
					}
				}
				if !Closing
					throw HsTplRefusal("unbalanced_brace", Position)
				_HsTplFlush(State)
				Body := SubStr(Template, Index + 1, Closing - Index - 1)
				Index := Closing + 1
				if (Body == "")
					throw HsTplRefusal("empty_tag", Position)
				_HsTplParseTag(Registry, State, Body, Position)
			} else {
				Stop := RegExMatch(Template, "[{}]", , Index)
				if !Stop
					Stop := Size + 1
				State.Pending .= SubStr(Template, Index, Stop - Index)
				Index := Stop
			}
		}
		_HsTplFlush(State)
		if (State.Stack.Length > 1) {
			Open := State.Stack[State.Stack.Length]
			throw HsTplRefusal("unclosed_block", Open.pos, Open.kind)
		}
		if (State.Locals.Count > Registry.Limits["locals_max"])
			throw HsTplRefusal("too_many_locals", 1)
		return Map("ok", true, "nodes", Root, "secret", State.Secret, "draw", _HsTplWholeDraw(Root, State.Draw))
	} catch HsTplRefusal as Refusal {
		Result := Map("ok", false, "reason", Refusal.Reason, "pos", Refusal.Pos)
		if Refusal.HasName
			Result["name"] := Refusal.Name
		return Result
	}
}
