; hotstrings/engine/template/renderer.ahk

; ==============================================================================
; MODULE: Hotstring Template Renderer
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/renderer.lua.
; Renders a parsed template into the ordered operation list a driver executes:
; text, key, wait, paste, notify, beep, open, workflow and a final cursor
; operation. Values come from an injected env (the driver's providers), never
; from the operating system, so the corpus replays it without a desktop.
;
; FEATURES & RATIONALE:
; 1. Fail fast: a value that is unavailable or empty cancels the whole
;    expansion with one closed-vocabulary reason; nothing is rendered halfway.
; 2. Bounded: output size, operation count, wait total, value size and the
;    regex budget come from the registry's limits.
; 3. Side effects are returned, not performed: a counter's next value is a
;    commit the driver persists only after the operations ran.
; 4. Operations and commits are Maps with the Lua field names, so they compare
;    directly with the corpus.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\tag_parser.ahk
#Include %A_LineFile%\..\filters.ahk
#Include %A_LineFile%\..\generators.ahk





; ==========================
; ==========================
; ======= 1/ Context =======
; ==========================
; ==========================

; Variables read from env.Provider without an argument.
_HsTplIsProviderName(Name) {
	static Names := Map("clipboard", 1, "selection", 1, "url", 1, "title", 1, "app", 1, "user", 1, "host", 1,
		"locale", 1, "lang", 1, "battery", 1)
	return Names.Has(Name)
}

; The format of the clock variables that take no argument.
_HsTplClockFormat(Name) {
	static Formats := Map("weekday", "dddd", "day", "DD", "month", "MM", "year", "YYYY", "hour", "HH",
		"minute", "mm", "second", "ss", "week", "WW", "quarter", "Q", "day_of_year", "DDD")
	return Formats.Get(Name, "")
}

; The provider reasons that are refusals of their own; any other is provider_unavailable.
_HsTplProviderRefusal(Reason) {
	static Kept := Map("permission_missing", 1, "no_browser_url", 1, "secure_field", 1, "cancelled", 1)
	return Kept.Has(Reason) ? Reason : "provider_unavailable"
}

_HsTplCheckOperations(Context) {
	if (Context.Ops.Length > Context.Limits["max_operations"])
		throw HsTplRefusal("too_many_operations")
}

_HsTplFlushText(Context) {
	if (Context.Pending == "")
		return
	Context.Ops.Push(Map("text", Context.Pending))
	Context.Pending := ""
	_HsTplCheckOperations(Context)
}

_HsTplPush(Context, Operation) {
	_HsTplFlushText(Context)
	Context.Ops.Push(Operation)
	_HsTplCheckOperations(Context)
}

_HsTplEmitText(Context, Piece) {
	if (Piece == "")
		return
	Context.Chars += HsTplLength(Piece)
	if (Context.Chars > Context.Limits["output_max_chars"])
		throw HsTplRefusal("output_too_long")
	Context.Pending .= Piece
	if Context.Cursor
		Context.After .= Piece
}





; =========================
; =========================
; ======= 2/ Values =======
; =========================
; =========================

; Reads one provider value; a missing value is a refusal with its reason.
_HsTplProvide(Context, Name, Argument := "") {
	Entry := Context.Env.Provider.Call(Name, Argument)
	if !(Entry is Map)
		throw TypeError("template provider " . Name . " returned a " . Type(Entry) . ", not a Map")
	if !Entry.Has("value")
		throw HsTplRefusal(_HsTplProviderRefusal(Entry.Get("reason", "unavailable")), , Name)
	Value := Entry["value"]
	if !(Value is String)
		throw TypeError("template provider " . Name . " returned a " . Type(Value))
	if (HsTplLength(Value) > Context.Limits["value_max_chars"])
		throw HsTplRefusal("value_too_long", , Name)
	return Value
}

; The host of a URL.
_HsTplDomainOf(Address) {
	Rest := RegExReplace(Address, "^[A-Za-z][A-Za-z0-9+.\-]*://", "", , 1)
	RegExMatch(Rest, "^[^/?#]*", &Found)
	Host := RegExReplace(Found[0], "s)^.*@", "", , 1)
	return RegExReplace(Host, ":[0-9]+\z", "", , 1)
}

; The format of a date style: the driver language's date, its short time, or both.
_HsTplStyleFormat(Locale, Name, Style) {
	if (Name == "time")
		return Locale["time"][Style]
	return Locale["date"][Style] . (Name == "date" ? "" : " " . Locale["time"]["short"])
}

_HsTplClock(Context, Node, TokenText := "") {
	Now := Context.Env.Now
	if !(Now is Map)
		throw ValueError("template env.Now is required for date and time variables")
	Data := Context.Registry.Data
	if !Data["locales"].Has(Context.Lang)
		throw ValueError("template env.Lang names no driver language: " . Context.Lang)
	Locale := Data["locales"][Context.Lang]
	DateArgument := Node.date
	Time := HsTplDateShift(Now, IsObject(DateArgument) ? DateArgument.offsets : [])
	Tokens := IsObject(DateArgument) ? DateArgument.tokens : ""
	if !IsObject(Tokens) {
		if (IsObject(DateArgument) && DateArgument.style != "")
			TokenText := _HsTplStyleFormat(Locale, Node.name, DateArgument.style)
		else if (TokenText == "")
			TokenText := Data["default_formats"][Node.name]
		Tokens := HsTplDateParseFormat(TokenText, Context.Registry)
	}
	return HsTplDateFormat(Time, Tokens, Locale)
}

_HsTplLorem(Context, Count) {
	Words := Context.Registry.Data["lorem_words"]
	Out := ""
	Loop Count
		Out .= (A_Index > 1 ? " " : "") . Words[Mod(A_Index - 1, Words.Length) + 1]
	return StrUpper(SubStr(Out, 1, 1)) . SubStr(Out, 2) . "."
}

; The unfiltered value of a variable node.
_HsTplRawValue(Context, Node) {
	if (Node.category != "")
		throw ValueError("a draw is resolved by the driver, never rendered")
	Name := Node.name
	Env := Context.Env
	if _HsTplIsProviderName(Name)
		return _HsTplProvide(Context, Name)
	if (Name == "domain")
		return _HsTplDomainOf(_HsTplProvide(Context, "url"))
	if (Name == "clipboard_history")
		return _HsTplProvide(Context, Name, String(Node.n))
	if (Name == "pi")
		return _HsTplProvide(Context, Name, Node.field)
	if (Name == "file")
		return _HsTplProvide(Context, Name, Node.path)
	if (Name == "os")
		return Env.Os
	if (Name == "date" || Name == "time" || Name == "datetime")
		return _HsTplClock(Context, Node)
	if (_HsTplClockFormat(Name) != "")
		return _HsTplClock(Context, Node, _HsTplClockFormat(Name))
	if (Name == "timestamp")
		return String(Env.Timestamp)
	if (Name == "uuid")
		return Env.Uuid.Call()
	if HsTplIsRandomText(Name)
		return HsTplRandomText(Context.Registry, Env, Name, Node.n)
	if (Name == "random")
		return String(Env.Random.Call(Node.min, Node.max))
	if (Name == "counter") {
		if !Context.Counters.Has(Node.name_arg) {
			Value := Env.Counter.Call(Node.name_arg)
			if !(Value is Integer)
				throw HsTplRefusal("counter_unavailable", , Node.name_arg)
			Context.Counters[Node.name_arg] := Value
			Context.Commits.Push(Map("counter", Node.name_arg, "value", Value))
		}
		return String(Context.Counters[Node.name_arg])
	}
	if (Name == "lorem")
		return _HsTplLorem(Context, Node.n)
	if (Name == "calc") {
		Result := HsTplCalcRun(Node.expression, Context.Registry.Limits["calc_integer_max"])
		if (Result == "")
			throw HsTplRefusal("calc_error", , Name)
		return Result
	}
	if (Name == "choose" || Name == "random_choice")
		return Node.options[Env.Random.Call(1, Node.options.Length)]
	if (Name == "get") {
		if !Context.Locals.Has(Node.name_arg)
			throw HsTplRefusal("unset_variable", , Node.name_arg)
		return Context.Locals[Node.name_arg]
	}
	throw HsTplRefusal("provider_unavailable", , Name)
}

; Evaluates a variable with its filters.
; @param {Boolean} Lenient True in a condition: an empty value is a value.
; @param {Object} Sink Set to the last filter when it is paste or open, else "".
; @returns {String}
_HsTplEvaluate(Context, Node, Lenient, &Sink := "") {
	Sink := ""
	; A preview names what it must not read or draw.
	if (Context.Preview && Context.Registry.Var[Node.name].Get("preview", "") == "name")
		return "‹" . Node.name . "›"
	IsText := Context.Registry.Var[Node.name]["text"]
	Raw := _HsTplRawValue(Context, Node)
	Value := Raw
	; A calculation writes its decimals with a dot until a function rewrites it.
	FilterContext := { lang: Context.Lang, mark: Node.name == "calc" ? "dot" : "" }
	HasDefault := false, HasHide := false
	Sink := ""
	for Filter in Node.filters {
		if (Filter.name == "default")
			HasDefault := true
		if (Filter.name == "hide")
			HasHide := true
	}
	if (IsText && Raw == "" && !HasDefault && !Lenient)
		throw HsTplRefusal("empty_value", , Node.name)
	for Filter in Node.filters {
		Name := Filter.name
		if Filter.sink {
			Sink := Filter
		} else if (Name == "default") {
			if (Value == "")
				Value := Filter.text
		} else if (Name == "or_raw") {
			if (Value == "")
				Value := Raw
		} else if (Name == "hide") {
			Value := ""
		} else if (Name == "store") {
			Context.Locals[Filter.name_arg] := Value
		} else {
			Value := HsTplFilterApply(Context.Registry, Filter, Value, FilterContext, &Reason)
			FilterContext.mark := ""
			if (Reason != "")
				throw HsTplRefusal(Reason, , Node.name)
		}
	}
	if (IsText && Value == "" && !HasDefault && !HasHide && !Lenient)
		throw HsTplRefusal("empty_value", , Node.name)
	return Value
}





; =============================
; =============================
; ======= 3/ Operations =======
; =============================
; =============================

; Resolves a parsed chord to its portable text for one OS.
_HsTplChordText(Registry, Chord, Os) {
	ChordModifiers := Registry.Data["chord_modifiers"]
	if !ChordModifiers.Has(Os)
		throw ValueError("template env os has no chord modifiers: " . Os)
	Resolution := ChordModifiers[Os]["resolve"]
	Resolved := Map()
	for Modifier in Chord.modifiers
		Resolved[Resolution.Get(Modifier, Modifier)] := true
	Out := ""
	for Modifier in Registry.Data["modifier_order"] {
		if Resolved.Has(Modifier)
			Out .= Modifier . "+"
	}
	return Out . Chord.key
}

_HsTplWait(Context, Milliseconds) {
	Context.Waited += Milliseconds
	if (Context.Waited > Context.Limits["max_wait_total_ms"])
		throw HsTplRefusal("wait_too_long")
	_HsTplPush(Context, Map("wait", Milliseconds))
}

; Whether a condition holds.
_HsTplConditionHolds(Context, Condition) {
	Value := _HsTplEvaluate(Context, Condition.subject, true)
	Operator := Condition.operator
	if (Operator == "")
		return Value != ""
	if (Operator == "=")
		return Value == Condition.value
	if (Operator == "!=")
		return Value !== Condition.value
	return Condition.value == "" || InStr(Value, Condition.value, true) > 0
}

_HsTplExecute(Context, Node) {
	Name := Node.name
	if (Name == "key") {
		Chord := _HsTplChordText(Context.Registry, Node.chord, Context.Env.Os)
		Loop Node.chord.count
			_HsTplPush(Context, Map("key", Chord))
	} else if (Name == "enter") {
		; A line break, which a chat application must not take as « send »;
		; {key:enter} presses the key everywhere.
		_HsTplPush(Context, Map("key", Name, "line_break", true))
	} else if (Name == "tab") {
		_HsTplPush(Context, Map("key", Name))
	} else if (Name == "space") {
		_HsTplEmitText(Context, " ")
	} else if (Name == "type") {
		_HsTplEmitText(Context, Node.text)
	} else if (Name == "paste") {
		_HsTplPush(Context, Map("paste", Node.text))
	} else if (Name == "wait" || Name == "sleep") {
		_HsTplWait(Context, Node.ms)
	} else if (Name == "notify") {
		_HsTplPush(Context, Map("notify", Node.text))
	} else if (Name == "beep") {
		_HsTplPush(Context, Map("beep", true))
	} else if (Name == "open") {
		_HsTplPush(Context, Map("open", Node.url))
	} else if (Name == "workflow") {
		_HsTplPush(Context, Map("workflow", Node.workflow))
	} else if (Name == "cursor") {
		Context.Cursor := true
	} else if (Name == "set") {
		Context.Locals[Node.name_arg] := Node.text
	} else {
		Value := _HsTplEvaluate(Context, Node, false, &Sink)
		if (IsObject(Sink) && Sink.name == "paste") {
			if (Value != "")
				_HsTplPush(Context, Map("paste", Value))
		} else if IsObject(Sink) {
			if !HsTplIsWebUrl(Value)
				throw HsTplRefusal("bad_url", , Name)
			_HsTplPush(Context, Map("open", Value))
		} else {
			_HsTplEmitText(Context, Value)
		}
	}
}

_HsTplRenderList(Context, Nodes) {
	for Node in Nodes {
		if (Node.t == "text") {
			_HsTplEmitText(Context, Node.s)
		} else if (Node.t == "repeat") {
			Loop Node.n
				_HsTplRenderList(Context, Node.body)
		} else if (Node.t == "if") {
			_HsTplRenderList(Context, _HsTplConditionHolds(Context, Node.condition) ? Node.yes : Node.no)
		} else {
			_HsTplExecute(Context, Node)
		}
	}
}





; =============================
; =============================
; ======= 4/ Public API =======
; =============================
; =============================

; Renders parsed nodes into the operation list.
; @param {Object} Registry From HsTplRegistry.
; @param {Array} Nodes The nodes of a successful parse.
; @param {Object} Env Os, Now, Timestamp, Lang, Provider, Uuid, Random, SecureRandom, Counter
;   (packages/features/hotstrings/docs/hotstring-templates.md, "The env contract").
; @returns {Map} ok = true with ops and commits, or ok = false with reason and name.
HsTplRenderNodes(Registry, Nodes, Env) {
	if (!IsObject(Env) || !Env.HasProp("Os") || !(Env.Os is String) || !Env.HasProp("Provider")
		|| !HasMethod(Env.Provider))
		throw ValueError("template env needs Os and Provider")
	Context := { Registry: Registry, Env: Env, Limits: Registry.Limits, Ops: [], Pending: "", Chars: 0,
		Lang: Env.HasProp("Lang") && Env.Lang != "" ? Env.Lang : Registry.Data["default_language"], Preview: Env.HasProp("Preview") && Env.Preview,
		Locals: Map(), Counters: Map(), Commits: [], Waited: 0, Cursor: false, After: "" }
	try {
		_HsTplRenderList(Context, Nodes)
		_HsTplFlushText(Context)
		if Context.Cursor
			_HsTplPush(Context, Map("cursor", true, "after", Context.After))
		return Map("ok", true, "ops", Context.Ops, "commits", Context.Commits)
	} catch HsTplRefusal as Refusal {
		Result := Map("ok", false, "reason", Refusal.Reason)
		if Refusal.HasName
			Result["name"] := Refusal.Name
		return Result
	}
}

; The provider calls parsed nodes need, so a driver can resolve them (as
; asynchronously as it must) before the synchronous render.
; @param {Object} Registry From HsTplRegistry; read only for a preview.
; @param {Array} Nodes
; @param {Boolean} Acts Set to true when the template presses keys or touches the desktop.
; @param {Boolean} Preview True lists only what a preview may read.
; @returns {Array} Maps { name, argument } in first-use order ("" when no argument).
HsTplRequirementsOf(Registry, Nodes, &Acts := false, Preview := false) {
	Walk := { Seen: Map(), List: [], Acts: false, Hidden: Preview ? Registry.Var : "" }
	_HsTplVisit(Walk, Nodes)
	Acts := Walk.Acts
	return Walk.List
}

_HsTplNeed(Walk, Name, Argument := "") {
	Key := Name . ":" . Argument
	if Walk.Seen.Has(Key)
		return
	Walk.Seen[Key] := true
	Walk.List.Push(Map("name", Name, "argument", Argument))
}

_HsTplVisitVariable(Walk, Node) {
	static Acting := Map("key", 1, "enter", 1, "tab", 1, "paste", 1, "open", 1, "workflow", 1, "notify", 1,
		"beep", 1)
	Name := Node.name
	if (IsObject(Walk.Hidden) && Walk.Hidden[Name].Get("preview", "") == "name")
		return
	if _HsTplIsProviderName(Name)
		_HsTplNeed(Walk, Name)
	else if (Name == "domain")
		_HsTplNeed(Walk, "url")
	else if (Name == "clipboard_history")
		_HsTplNeed(Walk, Name, String(Node.n))
	else if (Name == "pi")
		_HsTplNeed(Walk, Name, Node.field)
	else if (Name == "file")
		_HsTplNeed(Walk, Name, Node.path)
	if Acting.Has(Name)
		Walk.Acts := true
	for Filter in Node.filters {
		if Filter.sink
			Walk.Acts := true
	}
}

_HsTplVisit(Walk, Nodes) {
	for Node in Nodes {
		if (Node.t == "var") {
			_HsTplVisitVariable(Walk, Node)
		} else if (Node.t == "repeat") {
			_HsTplVisit(Walk, Node.body)
		} else if (Node.t == "if") {
			_HsTplVisitVariable(Walk, Node.condition.subject)
			_HsTplVisit(Walk, Node.yes)
			_HsTplVisit(Walk, Node.no)
		}
	}
}
