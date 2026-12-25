; hotstrings/engine/template/regex.ahk

; ==============================================================================
; MODULE: Hotstring Template Portable Regex
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/regex.lua: the
; regular expression subset of the `regex` template filter. Literal characters,
; `.`, classes (`[a-z]`, `[^0-9]`), `\d \w \s` and their negations, anchors
; `^ $`, groups, alternation and the quantifiers `* + ? {n} {n,} {n,m}`; lazy or
; possessive quantifiers, `(?` groups, back-references and flags are refused
; when the template loads.
;
; FEATURES & RATIONALE:
; 1. Same answer as Lua and JavaScript: greedy, leftmost, first alternative
;    wins, written out rather than delegated to PCRE, so `.`, `\w`, `\s` and
;    astral characters mean one thing on the three drivers.
; 2. No native recursion. AutoHotkey 2.0 stops a script at about 1,350 nested
;    calls ("Function recursion limit exceeded", which no try can catch), and
;    the Lua matcher is written in continuation-passing style with a depth
;    budget of 1,000 `run` calls, several native frames each. The compiler
;    keeps an explicit group stack and the matcher an explicit continuation
;    chain and choice-point stack, which replay the Lua search in the same
;    order and count the same steps and the same depth, so a pattern is
;    refused with `regex_too_complex` exactly where Lua refuses it.
; 3. The result is group 1, or the whole match when the pattern has no group,
;    and the empty text when nothing matches.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\util.ahk

; A quantifier without an upper bound.
global HSTPL_REGEX_UNBOUNDED := 0x7FFFFFFFFFFFFFFF

; Raised inside the matcher when the step or depth budget runs out.
class HsTplRegexBudget extends Error {
}





; =================================
; =================================
; ======= 1/ Character sets =======
; =================================
; =================================

_HsTplRegexDigit() {
	static Items := [[48, 57]]
	return Items
}

_HsTplRegexWord() {
	static Items := [[48, 57], [65, 90], [97, 122], [95, 95]]
	return Items
}

_HsTplRegexSpace() {
	static Items := [[32, 32], [9, 13]]
	return Items
}

; The items of a shorthand letter (d, w, s), or "" for any other letter.
_HsTplRegexShorthand(Letter) {
	if (Letter == "d")
		return _HsTplRegexDigit()
	if (Letter == "w")
		return _HsTplRegexWord()
	if (Letter == "s")
		return _HsTplRegexSpace()
	return ""
}

; Whether a character is ASCII punctuation or a space (Lua's [%p ]).
_HsTplRegexIsPunctuation(Character) {
	if (StrLen(Character) != 1)
		return false
	Code := Ord(Character)
	return Code == 32 || (Code >= 33 && Code <= 47) || (Code >= 58 && Code <= 64)
		|| (Code >= 91 && Code <= 96) || (Code >= 123 && Code <= 126)
}





; ===========================
; ===========================
; ======= 2/ Compiler =======
; ===========================
; ===========================

; The character at an index, "" past the end.
_HsTplRegexAt(Characters, Index) {
	return (Index >= 1 && Index <= Characters.Length) ? Characters[Index] : ""
}

; Reads a decimal count at an index.
; @returns {Object|String} { Value, Next }, or "" when no digit is there.
_HsTplRegexNumber(Characters, Index) {
	First := Index
	Digits := ""
	while (RegExMatch(_HsTplRegexAt(Characters, Index), "^[0-9]\z")) {
		Digits .= Characters[Index]
		Index += 1
	}
	if (Index == First)
		return ""
	; A longer count is above every bound: a smaller number that is above them too
	; stands for it, so that none is ever taken for « without limit ».
	Digits := LTrim(Digits, "0")
	return { Value: StrLen(Digits) > 15 ? 10 ** 15 : Integer("0" . Digits), Next: Index }
}

; Parses a brace quantifier at an index pointing at "{".
; @returns {Object|String} { Low, High, Next }, or "" when the braces stay literal.
_HsTplRegexBrace(Characters, Index) {
	Low := _HsTplRegexNumber(Characters, Index + 1)
	if !IsObject(Low)
		return ""
	High := Low.Value
	Cursor := Low.Next
	if (_HsTplRegexAt(Characters, Cursor) == ",") {
		Upper := _HsTplRegexNumber(Characters, Cursor + 1)
		if IsObject(Upper) {
			High := Upper.Value
			Cursor := Upper.Next
		} else {
			High := HSTPL_REGEX_UNBOUNDED
			Cursor += 1
		}
	}
	if (_HsTplRegexAt(Characters, Cursor) != "}")
		return ""
	return { Low: Low.Value, High: High, Next: Cursor + 1 }
}

; The node of an escape letter, or "" for an unsupported one.
_HsTplRegexEscape(Letter, InClass) {
	Items := _HsTplRegexShorthand(Letter)
	if IsObject(Items)
		return { t: "class", neg: false, items: Items }
	if (!InClass && RegExMatch(Letter, "^[DWS]\z"))
		return { t: "class", neg: true, items: _HsTplRegexShorthand(StrLower(Letter)) }
	if (Letter == "n")
		return { t: "char", c: "`n" }
	if (Letter == "t")
		return { t: "char", c: "`t" }
	if (Letter == "r")
		return { t: "char", c: "`r" }
	if _HsTplRegexIsPunctuation(Letter)
		return { t: "char", c: Letter }
	return ""
}

; Parses a class body at an index pointing after "[".
; @returns {Object|String} { Node, Next }, or "" when malformed.
_HsTplRegexClass(Characters, Index) {
	Negated := false
	if (_HsTplRegexAt(Characters, Index) == "^") {
		Negated := true
		Index += 1
	}
	Items := []
	First := true
	Loop {
		Character := _HsTplRegexAt(Characters, Index)
		if (Character == "")
			return ""
		if (Character == "]" && !First)
			return { Node: { t: "class", neg: Negated, items: Items }, Next: Index + 1 }
		First := false
		LowCode := ""
		if (Character == "\") {
			Letter := _HsTplRegexAt(Characters, Index + 1)
			Escaped := Letter == "" ? "" : _HsTplRegexEscape(Letter, true)
			if !IsObject(Escaped)
				return ""
			Index += 2
			if (Escaped.t == "class") {
				for Item in Escaped.items
					Items.Push(Item)
			} else {
				LowCode := Ord(Escaped.c)
			}
		} else {
			LowCode := Ord(Character)
			Index += 1
		}
		if (LowCode == "")
			continue
		HighCode := LowCode
		Following := _HsTplRegexAt(Characters, Index + 1)
		if (_HsTplRegexAt(Characters, Index) == "-" && Following != "" && Following != "]") {
			Upper := Following
			if (Upper == "\") {
				Letter := _HsTplRegexAt(Characters, Index + 2)
				Escaped := Letter == "" ? "" : _HsTplRegexEscape(Letter, true)
				if (!IsObject(Escaped) || Escaped.t != "char")
					return ""
				Upper := Escaped.c
				Index += 3
			} else {
				Index += 2
			}
			HighCode := Ord(Upper)
			if (HighCode < LowCode)
				return ""
		}
		Items.Push([LowCode, HighCode])
	}
}

; Parses one atom other than a group; advances Index past it.
; @returns {Object|String} The node, or "" when the pattern is refused.
_HsTplRegexAtom(Characters, &Index) {
	Character := Characters[Index]
	Index += 1
	if (Character == "[") {
		Parsed := _HsTplRegexClass(Characters, Index)
		if (!IsObject(Parsed) || Parsed.Node.items.Length == 0)
			return ""
		Index := Parsed.Next
		return Parsed.Node
	}
	if (Character == ".")
		return { t: "any" }
	if (Character == "^")
		return { t: "bol" }
	if (Character == "$")
		return { t: "eol" }
	if (Character == "\") {
		Letter := _HsTplRegexAt(Characters, Index)
		Escaped := Letter == "" ? "" : _HsTplRegexEscape(Letter, false)
		if !IsObject(Escaped)
			return ""
		Index += 1
		return Escaped
	}
	if (Character == "*" || Character == "+" || Character == "?")
		return ""
	return { t: "char", c: Character }
}

; Applies the quantifier that follows an atom, if any; advances Index past it.
; @returns {Object|String} The atom or its repetition, or "" when refused.
_HsTplRegexQuantify(Atom, Characters, &Index, QuantifierMax) {
	Character := _HsTplRegexAt(Characters, Index)
	Low := ""
	if (Character == "*") {
		Low := 0, High := HSTPL_REGEX_UNBOUNDED, Following := Index + 1
	} else if (Character == "+") {
		Low := 1, High := HSTPL_REGEX_UNBOUNDED, Following := Index + 1
	} else if (Character == "?") {
		Low := 0, High := 1, Following := Index + 1
	} else if (Character == "{") {
		Brace := _HsTplRegexBrace(Characters, Index)
		if IsObject(Brace)
			Low := Brace.Low, High := Brace.High, Following := Brace.Next
	}
	if (Low == "")
		return Atom
	if (Atom.t == "bol" || Atom.t == "eol")
		return ""
	if (Low > QuantifierMax || (High != HSTPL_REGEX_UNBOUNDED && (High > QuantifierMax || High < Low)))
		return ""
	Index := Following
	After := _HsTplRegexAt(Characters, Index)
	if (After == "?" || After == "+" || After == "*")
		return ""
	if (After == "{" && IsObject(_HsTplRegexBrace(Characters, Index)))
		return ""
	return { t: "rep", min: Low, max: High, node: Atom }
}

; The node of an open group or of the whole pattern once its last branch ends.
_HsTplRegexAlternation(Frame) {
	Frame.branches.Push({ t: "seq", items: Frame.items })
	if (Frame.branches.Length == 1)
		return Frame.branches[1]
	return { t: "alt", branches: Frame.branches }
}

; Compiles a pattern into a program.
; @param {String} Pattern
; @param {Integer} QuantifierMax The largest count a brace quantifier may name.
; @returns {Object|String} { root, groups }, or "" when the pattern is refused.
HsTplRegexCompile(Pattern, QuantifierMax) {
	Characters := HsTplChars(Pattern)
	Size := Characters.Length
	Groups := 0
	Stack := [{ slot: 0, branches: [], items: [] }]
	Index := 1
	while (Index <= Size) {
		Character := Characters[Index]
		Frame := Stack[Stack.Length]
		if (Character == "|") {
			Frame.branches.Push({ t: "seq", items: Frame.items })
			Frame.items := []
			Index += 1
			continue
		}
		if (Character == "(") {
			Index += 1
			if (_HsTplRegexAt(Characters, Index) == "?")
				return ""
			Groups += 1
			Stack.Push({ slot: Groups, branches: [], items: [] })
			continue
		}
		if (Character == ")") {
			if (Stack.Length == 1)
				return ""
			Stack.Pop()
			Index += 1
			Atom := { t: "group", slot: Frame.slot, node: _HsTplRegexAlternation(Frame) }
		} else {
			Atom := _HsTplRegexAtom(Characters, &Index)
			if !IsObject(Atom)
				return ""
		}
		Item := _HsTplRegexQuantify(Atom, Characters, &Index, QuantifierMax)
		if !IsObject(Item)
			return ""
		Stack[Stack.Length].items.Push(Item)
	}
	if (Stack.Length > 1)
		return ""
	return { root: _HsTplRegexAlternation(Stack[1]), groups: Groups }
}





; ==========================
; ==========================
; ======= 3/ Matcher =======
; ==========================
; ==========================

; Whether one single-character node matches the character at an index.
_HsTplRegexSingle(Node, Characters, Index) {
	if (Index > Characters.Length)
		return false
	Character := Characters[Index]
	if (Node.t == "char")
		return Character == Node.c
	if (Node.t == "any")
		return Character != "`n"
	Code := Ord(Character)
	Found := false
	for Item in Node.items {
		if (Code >= Item[1] && Code <= Item[2]) {
			Found := true
			break
		}
	}
	return Found != Node.neg
}

_HsTplRegexIsSingle(Node) {
	return Node.t == "char" || Node.t == "any" || Node.t == "class"
}

; Counts one step of work against the budget.
_HsTplRegexStep(State) {
	State.Steps += 1
	if (State.Steps > State.MaxSteps)
		throw HsTplRegexBudget("regex step budget")
}

; Tries to match the program at one start index.
; The Lua matcher calls run(node, index, continuation); here a continuation is
; a chain of frames (seq, group, rep, done) and every place the Lua code would
; try again after a failed call is a choice point holding the depth and the
; captures of that moment.
; @returns {Integer} The index after the match, 0 when there is none.
_HsTplRegexMatchAt(Program, State, Start) {
	Characters := State.Characters
	Captures := []
	Loop Program.groups
		Captures.Push("")
	Choices := []
	Depth := 0
	Mode := "run"
	Node := Program.root
	Index := Start
	Next := { k: "done" }
	Loop {
		if (Mode == "run") {
			Depth += 1
			if (Depth > State.MaxDepth)
				throw HsTplRegexBudget("regex depth budget")
			_HsTplRegexStep(State)
			Kind := Node.t
			if _HsTplRegexIsSingle(Node) {
				if _HsTplRegexSingle(Node, Characters, Index) {
					Index += 1
					Mode := "continue"
				} else {
					Mode := "fail"
				}
			} else if (Kind == "bol") {
				Mode := Index == 1 ? "continue" : "fail"
			} else if (Kind == "eol") {
				Mode := Index == Characters.Length + 1 ? "continue" : "fail"
			} else if (Kind == "seq") {
				if (Node.items.Length == 0) {
					Mode := "continue"
				} else {
					Next := { k: "seq", node: Node, pos: 2, next: Next }
					Node := Node.items[1]
				}
			} else if (Kind == "alt") {
				Choices.Push({ k: "alt", node: Node, branch: 2, index: Index, next: Next, depth: Depth,
					captures: Captures.Clone() })
				Node := Node.branches[1]
			} else if (Kind == "group") {
				Next := { k: "group", slot: Node.slot, start: Index, next: Next }
				Node := Node.node
			} else if _HsTplRegexIsSingle(Node.node) {
				Count := 0
				while (Count < Node.max && _HsTplRegexSingle(Node.node, Characters, Index + Count)) {
					Count += 1
					_HsTplRegexStep(State)
				}
				if (Count < Node.min) {
					Mode := "fail"
				} else {
					Choices.Push({ k: "single", node: Node, index: Index, taken: Count - 1, next: Next,
						depth: Depth, captures: Captures.Clone() })
					Index += Count
					Mode := "continue"
				}
			} else {
				Mode := _HsTplRegexRepeatFrom(Node, 0, Index, &Node, &Next, Choices, Depth, Captures)
			}
		} else if (Mode == "continue") {
			Frame := Next
			if (Frame.k == "done") {
				State.Captures := Captures
				return Index
			}
			if (Frame.k == "seq") {
				if (Frame.pos > Frame.node.items.Length) {
					Next := Frame.next
				} else {
					Node := Frame.node.items[Frame.pos]
					Next := { k: "seq", node: Frame.node, pos: Frame.pos + 1, next: Frame.next }
					Mode := "run"
				}
			} else if (Frame.k == "group") {
				Captures[Frame.slot] := [Frame.start, Index]
				Next := Frame.next
			} else if (Index == Frame.cursor && Frame.count >= Frame.node.min) {
				Mode := "fail"
			} else {
				Next := Frame.next
				Mode := _HsTplRegexRepeatFrom(Frame.node, Frame.count + 1, Index, &Node, &Next, Choices, Depth,
					Captures)
			}
		} else {
			if (Choices.Length == 0)
				return 0
			Choice := Choices.Pop()
			Depth := Choice.depth
			Captures := Choice.captures
			Next := Choice.next
			if (Choice.k == "alt") {
				Branches := Choice.node.branches
				if (Choice.branch < Branches.Length)
					Choices.Push({ k: "alt", node: Choice.node, branch: Choice.branch + 1, index: Choice.index,
						next: Choice.next, depth: Depth, captures: Captures.Clone() })
				Node := Branches[Choice.branch]
				Index := Choice.index
				Mode := "run"
			} else if (Choice.k == "single") {
				; The Lua loop counts a step after every continuation that failed.
				_HsTplRegexStep(State)
				if (Choice.taken >= Choice.node.min) {
					Choices.Push({ k: "single", node: Choice.node, index: Choice.index, taken: Choice.taken - 1,
						next: Choice.next, depth: Depth, captures: Captures.Clone() })
					Index := Choice.index + Choice.taken
					Mode := "continue"
				}
			} else if (Choice.count >= Choice.node.min) {
				Index := Choice.cursor
				Mode := "continue"
			}
		}
	}
}

; One more iteration of a repetition whose body is not a single character
; (Lua's repeat_from): try the body again, or stop here on failure.
; @returns {String} The next mode; Node and Next are set for it.
_HsTplRegexRepeatFrom(Repetition, Count, Cursor, &Node, &Next, Choices, Depth, Captures) {
	if (Count < Repetition.max) {
		Choices.Push({ k: "stop", node: Repetition, count: Count, cursor: Cursor, next: Next, depth: Depth,
			captures: Captures.Clone() })
		Next := { k: "rep", node: Repetition, count: Count, cursor: Cursor, next: Next }
		Node := Repetition.node
		return "run"
	}
	return Count >= Repetition.min ? "continue" : "fail"
}

; Finds the first match of a program in a text.
; @param {Object} Program From HsTplRegexCompile.
; @param {String} Source
; @param {Integer} MaxSteps The step budget.
; @param {Integer} MaxDepth The depth budget (the Lua `run` nesting).
; @param {Boolean} Complex Set to true when a budget ran out.
; @returns {String} Group 1 (or the whole match), "" when nothing matches or a budget ran out.
HsTplRegexFind(Program, Source, MaxSteps, MaxDepth, &Complex := false) {
	Complex := false
	Characters := HsTplChars(Source)
	State := { Characters: Characters, Steps: 0, MaxSteps: MaxSteps, MaxDepth: MaxDepth, Captures: "" }
	try {
		Start := 1
		while (Start <= Characters.Length + 1) {
			Finish := _HsTplRegexMatchAt(Program, State, Start)
			if Finish {
				if (Program.groups == 0)
					return HsTplJoin(Characters, Start, Finish - 1)
				Group := State.Captures[1]
				return IsObject(Group) ? HsTplJoin(Characters, Group[1], Group[2] - 1) : ""
			}
			Start += 1
		}
	} catch HsTplRegexBudget {
		Complex := true
	}
	return ""
}
