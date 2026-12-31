; core/text/engine/toml/document.ahk

; ==============================================================================
; MODULE: TOML Semantic Document Reader
; DESCRIPTION:
; Proves table and assignment ownership before a native migration can publish.
; The legacy cache and writer keep their flat model; this independent typed
; read refuses semantic aliases that that projection cannot distinguish.
; Scalar coercion retains the native legacy contract for unowned values.
; ==============================================================================

#Requires AutoHotkey v2.0

; Monotonic count of complete semantic parses. A configuration transaction's
; cost is mostly its parses, so tests pin how many one transaction spends.
global _TOML_DocumentParses := 0

; Monotonic count of characters the lexer classified one at a time. That is the
; slow path, so the boot record publishes it per parse and the lexer test proves
; it does not grow with the length of a run: a native run that stops matching
; shows up here, not in a wall clock.
global _TOML_DocumentSlowSteps := 0
; Document parses per caller<parent since the last interval publication. The
; boot's ceiling counts parses, and only the owners tell a new boot reader from an
; old one. A private bounded map: the shared counter registry is capped, and a
; name per caller pair filled it and refused unrelated counters.
global _TOML_DocumentParseOwners := Map()
global TOML_DOCUMENT_PARSE_OWNER_LIMIT := 32
; boot-parse-repeats-2026-11-18: the texts each reader ("document", "flat") parsed
; since the last interval publication, and the owners that parsed one of them
; again. A repeat is work the boot already did, whatever the size of the data, so
; the startup smoke names the owners allowed to repeat instead of capping a count
; that every new shared setting moved. Both maps keep the owner bound above.
global _TOML_ParseRepeatSources := Map("document", Map(), "flat", Map())
global _TOML_ParseRepeatOwners := Map("document", Map(), "flat", Map())
; The sources TOML_ParseDocumentShared remembers, the oldest dropped first, so
; the memo never pins every text a session read. One named bound: the memo test
; reads it instead of a copy.
global TOML_SHARED_PARSE_ENTRIES := 4

/**
 * Spells each carriage return that stands alone as a line feed. It ends a line
 * for every TOML reader of the project: read as part of its line, it glued the
 * setting before it to the one after it. The text keeps its length, so a
 * position in one is a position in the other.
 * @param {String} Text TOML source.
 * @returns {String} The text, unchanged when it holds none.
 */
TOML_LoneReturnsAsLineFeeds(Text) {
	return InStr(Text, "`r", true) ? RegExReplace(Text, "\r(?!\n)", "`n") : Text
}

/**
 * The line break a writer gives the lines it adds to a file.
 * @param {String} Source The file's text.
 * @returns {String} CRLF when the file holds one, else LF.
 */
TOML_AddedLineBreak(Source) {
	return InStr(Source, "`r`n", true) ? "`r`n" : "`n"
}

/** Returns the line break that ends a text, or "" when none does. */
_TOML_FinalLineBreak(Text) {
	return RegExMatch(Text, "(?:\r\n|\r|\n)\z", &Ending) ? Ending[0] : ""
}

/** Returns a case-sensitive semantic table without native configuration effects. */
_TOML_DocumentTable() {
	Table := Map()
	Table.CaseSense := "On"
	return Table
}

; Search pattern for the first character that needs full classification. The
; separator is matched by code point so no separator can alter the pattern.
_TOML_DocumentRunNeedle(Separator) {
	static Cache := Map()
	if !Cache.Has(Separator)
		Cache[Separator] := "[#" . Chr(34) . Chr(39) . "\[\]{}\x{" . Format("{:X}", Ord(Separator)) . "}]"
	return Cache[Separator]
}

; One lexical owner serves physical records and nested value containers. Only
; an unquoted top-level separator ends a token; comments never acquire ownership.
_TOML_DocumentToken(Text, &Position, Separator, &Separated := 0, &SpanStart := 0, &SpanEnd := 0, StopAfterContainer := false) {
	global _TOML_DocumentSlowSteps
	Separated := false
	SpanStart := 0, SpanEnd := 0
	Result := "", Quote := "", Closers := [], Length := StrLen(Text)
	; Outside a string, every character that is not a quote, comment, container
	; or separator only extends the token: take the whole run in one native
	; search instead of classifying it character by character (measured 2x on a
	; 6 KB configuration). Anything the needle matches goes through the full
	; classification below, so the lexical contract is unchanged.
	Needle := StrLen(Separator) == 1 ? _TOML_DocumentRunNeedle(Separator) : ""
	while Position <= Length {
		if Needle != "" && Quote == "" && Type(Position) == "Integer" && Position > 0 {
			Stop := RegExMatch(Text, Needle, , Position)
			Stop := Stop ? Stop : Length + 1
			if Stop > Position {
				UnquotedRun := SubStr(Text, Position, Stop - Position)
				Solid := RTrim(UnquotedRun, " `t`r`n")
				if Solid != "" {
					if !SpanStart
						SpanStart := Position + RegExMatch(UnquotedRun, "[^ `t`r`n]") - 1
					SpanEnd := Position + StrLen(Solid) - 1
				}
				Result .= UnquotedRun
				Position := Stop
				continue
			}
		}
		; Inside a one-line string, every character except its closing quote, a
		; basic-string escape or a line break only extends the token: take the run
		; in one native search too. Character-by-character classification of quoted
		; text made a 33 KB personal hotstrings file cost about 460 ms per parse.
		if StrLen(Quote) == 1 && Type(Position) == "Integer" && Position > 0 {
			Stop := RegExMatch(Text, Quote == Chr(34) ? '["\\\r\n]' : "['\r\n]", , Position)
			if Stop > Position {
				if !SpanStart
					SpanStart := Position
				SpanEnd := Stop - 1
				Result .= SubStr(Text, Position, Stop - Position)
				Position := Stop
				continue
			}
		}
		_TOML_DocumentSlowSteps += 1
		Char := SubStr(Text, Position, 1)
		Triple := SubStr(Text, Position, 3)
		; Report original token offsets without changing the decoded token. Quote
		; contents own whitespace; comments and outside trivia never own its span.
		if Quote != "" || (Char != "#" && !InStr(" `t`r`n", Char)
				&& (Char != Separator || Closers.Length)) {
			if !SpanStart
				SpanStart := Position
			SpanEnd := Position
		}
		if Quote != "" {
			if StrLen(Quote) == 3 && Triple == Quote {
				QuoteRun := 3
				while SubStr(Text, Position + QuoteRun, 1) == Char
					QuoteRun += 1
				if QuoteRun > 5
					throw ValueError("Invalid TOML multiline string closure")
				SpanEnd := Position + QuoteRun - 1
				Result .= SubStr(Text, Position, QuoteRun)
				Position += QuoteRun
				Quote := ""
				continue
			}
			if SubStr(Quote, 1, 1) == Chr(34) && Char == "\" {
				SpanEnd := Position + 1
				Result .= SubStr(Text, Position, 2)
				Position += 2
				continue
			}
			if StrLen(Quote) == 1 && Char == Quote
				Quote := ""
			else if StrLen(Quote) == 1 && (Char == Chr(10) || Char == Chr(13))
				throw ValueError("A single-line TOML string contains a newline")
		} else if Char == "#" {
			; Leave the LF to the original separator/container processing. Native
			; search is forward only for an integer cursor and stops at NUL, so
			; keep the original loop when there is no match or another cursor type.
			if Type(Position) == "Integer" && Position > 0
					&& (CommentNewline := InStr(Text, Chr(10), true, Position))
				Position := CommentNewline
			else {
				while Position <= Length && SubStr(Text, Position, 1) != Chr(10)
					Position += 1
			}
			continue
		} else if (Triple == Chr(34) . Chr(34) . Chr(34))
				|| (Triple == Chr(39) . Chr(39) . Chr(39)) {
			Quote := Triple
			SpanEnd := Position + 2
			Result .= Triple
			Position += 3
			continue
		} else if Char == Chr(34) || (Char == Chr(39) && _TOML_IsLiteralStart(Text, Position))
			Quote := Char
		else if Char == "[" || Char == "{"
			Closers.Push(Char == "[" ? "]" : "}")
		else if Char == "]" || Char == "}" {
			if !Closers.Length || !(Char == Closers[Closers.Length])
				throw ValueError("Unbalanced TOML document container")
			Closers.Pop()
			if StopAfterContainer && !Closers.Length {
				Result .= Char
				Position += 1
				return Trim(Result, " " . Chr(9) . Chr(13) . Chr(10))
			}
		} else if Char == Separator && !Closers.Length {
			Separated := true
			Position += 1
			return Trim(Result, " " . Chr(9) . Chr(13) . Chr(10))
		}
		Result .= Char
		Position += 1
	}
	if Quote != "" || Closers.Length
		throw ValueError("Unterminated TOML document record")
	return Trim(Result, " " . Chr(9) . Chr(13) . Chr(10))
}

_TOML_DocumentMultilineBody(Raw) {
	Delimiter := SubStr(Raw, 1, 3)
	if SubStr(Raw, -3) != Delimiter
		throw ValueError("Unterminated TOML multiline string")
	; The first three quotes no escape holds close the string, with at most two more
	; beside them: anything after that is no part of a value.
	QuoteChar := SubStr(Delimiter, 1, 1), Plain := Raw
	if QuoteChar == Chr(34)
		Plain := StrReplace(StrReplace(Raw, "\\", "__"), "\" . Chr(34), "__")
	Closing := InStr(Plain, Delimiter, true, 4), Tail := SubStr(Plain, Closing)
	if !Closing || StrLen(Tail) > 5 || StrReplace(Tail, QuoteChar) != ""
		throw ValueError("Text follows a TOML multiline string")
	Body := StrReplace(SubStr(Raw, 4, StrLen(Raw) - 6), Chr(13) . Chr(10), Chr(10))
	if SubStr(Body, 1, 1) == Chr(10)
		Body := SubStr(Body, 2)
	if SubStr(Delimiter, 1, 1) == Chr(39)
		return Body
	Result := "", Position := 1
	while Position <= StrLen(Body) {
		Char := SubStr(Body, Position, 1)
		if Char != "\" {
			Result .= Char
			Position += 1
			continue
		}
		Next := Position + 1
		while Next <= StrLen(Body) && InStr(" " . Chr(9), SubStr(Body, Next, 1))
			Next += 1
		if Next > StrLen(Body)
			throw ValueError("A TOML multiline string ends with a backslash that escapes nothing")
		if SubStr(Body, Next, 1) == Chr(10) {
			Position := Next + 1
			while Position <= StrLen(Body) && InStr(" " . Chr(9) . Chr(10), SubStr(Body, Position, 1))
				Position += 1
		} else {
			Result .= SubStr(Body, Position, 2)
			Position += 2
		}
	}
	return TOML_UnescapeBasicStringContents(Result)
}

/**
 * The patterns of text the lexer copies verbatim: a one-line basic string or a
 * token free of every character the lexer classifies (quotes, comments,
 * containers, separators), bare keys holding one, and one-line assignments of
 * such a scalar, of an inline table of such members or of an array of such
 * scalars, with blanks and tabs between the tokens. Built once.
 * @returns {Object} List (a whole member list), Member (one member) and Record
 *   (a whole line, capturing its key and value) patterns.
 */
_TOML_DocumentSimpleMemberPatterns() {
	; Possessive throughout: each class is disjoint from what follows it, so
	; nothing ever needs to be given back.
	Basic := '"(?:[^"\\\r\n]++|\\[^\r\n])*+"'
	Scalar := "(?:" . Basic . "|[A-Za-z0-9_.+-]++)"
	Member := "[A-Za-z0-9_-]++[ \t]*+=[ \t]*+" . Scalar
	Members := Member . "(?:[ \t]*+,[ \t]*+" . Member . ")*+"
	Inline := "\{[ \t]*+(?:" . Members . "[ \t]*+)?\}"
	Items := "\[[ \t]*+(?:" . Scalar . "(?:[ \t]*+,[ \t]*+" . Scalar . ")*+[ \t]*+)?\]"
	Key := "(?:" . Basic . "|[A-Za-z0-9_-]++(?:\.[A-Za-z0-9_-]++)*+)"
	return { List: "^[ \t]*+" . Members . "[ \t]*+\z", Member: Member,
		Record: "^[ \t]*+(?<key>" . Key . ")[ \t]*+=[ \t]*+(?<value>" . Scalar . "|" . Inline . "|" . Items
			. ")[ \t\r]*+\z" }
}

; Only the semantic inline-table reader uses this canonical strict delegation.
; Keep the generic inline-table splitter unchanged for all existing callers.
_TOML_DocumentSplit(Body, Separator := ",", Strict := true) {
	; A member list made only of bare keys holding a one-line basic string or a
	; bare token, the shape of every hotstring entry, is split by native matches
	; instead of the lexer: in it the lexer copies each member verbatim between
	; two commas, so the parts are the same. Anything else, an empty or trailing
	; member included, is left to the lexer and its errors.
	if Separator == "," {
		static Patterns := _TOML_DocumentSimpleMemberPatterns()
		try {
			Simple := RegExMatch(Body, Patterns.List)
		} catch {
			; The engine's match limit on a very long member: the lexer decides.
			Simple := 0
		}
		if Simple {
			Parts := [], Position := 1
			while RegExMatch(Body, Patterns.Member, &Member, Position) {
				Parts.Push(Member[0])
				Position := Member.Pos + Member.Len
			}
			return Parts
		}
	}
	Parts := [], Position := 1
	while Position <= StrLen(Body) {
		Token := _TOML_DocumentToken(Body, &Position, Separator, &Separated)
		if Token == "" {
			if Separated || Parts.Length
				throw ValueError("Empty TOML inline table member")
			break
		}
		Parts.Push(Token)
		if Separated && Trim(SubStr(Body, Position), " " . Chr(9) . Chr(13) . Chr(10)) == ""
			throw ValueError("Empty TOML inline table member")
	}
	return Parts
}

; Native Boolean intent stays typed; bare legacy strings keep the old scalar
; contract rather than turning an unknown setting into a whole-file refusal.
_TOML_DocumentValue(Raw) {
	Raw := Trim(Raw, " " . Chr(9) . Chr(13) . Chr(10))
	if SubStr(Raw, 1, 3) == Chr(34) . Chr(34) . Chr(34)
			|| SubStr(Raw, 1, 3) == Chr(39) . Chr(39) . Chr(39)
		return _TOML_DocumentMultilineBody(Raw)
	if SubStr(Raw, 1, 1) == "{"
		return TOML_ParseInlineTable(Raw, _TOML_DocumentValue, _TOML_DocumentSplit)
	if SubStr(Raw, 1, 1) == "[" {
		if SubStr(Raw, -1) != "]"
			throw ValueError("Unterminated TOML array")
		Body := SubStr(Raw, 2, StrLen(Raw) - 2), Position := 1, Result := []
		while Position <= StrLen(Body) {
			Token := _TOML_DocumentToken(Body, &Position, ",")
			if Token == "" {
				if SubStr(Body, Position - 1, 1) == ","
					throw ValueError("Empty TOML array member")
				if Trim(SubStr(Body, Position), " " . Chr(9) . Chr(13) . Chr(10)) != ""
					throw ValueError("Empty TOML array member")
				break
			}
			Result.Push(_TOML_DocumentValue(Token))
		}
		return Result
	}
	; A one-line basic string and a lowercase Boolean, nearly every member of a
	; hotstring entry, decode here as TOML_CoerceValue decodes them, without the
	; integer spellings and the scalar checks neither can match.
	if StrLen(Raw) >= 2 && SubStr(Raw, 1, 1) == Chr(34) && SubStr(Raw, -1) == Chr(34)
		return TOML_UnescapeBasicStringContents(SubStr(Raw, 2, StrLen(Raw) - 2))
	if Raw == "true" || Raw == "false"
		return TOML_Bool(Raw == "true")
	Spelled := _TOML_DocumentSpelledInteger(Raw)
	return Spelled != "" ? Spelled : TOML_CoerceValue(Raw, true)
}

; TOML spells an integer with a sign, digit separators or a radix prefix too: read
; as text, a same-value write would rewrite the token and a number could not replace
; it. "" when Raw is none of these, or does not fit 64 bits.
_TOML_DocumentSpelledInteger(Raw) {
	return RegExMatch(Raw, "[+_xob]") && _TOML_ReadInteger(Raw, &Value) && Value is Integer ? Value : ""
}

/**
 * Reads a TOML integer of any spelling.
 * @param {String} Raw The token.
 * @param {Integer} Value Set to its value, "" when it is past the signed 64-bit range.
 * @returns {Boolean} Whether the token is an integer.
 */
_TOML_ReadInteger(Raw, &Value) {
	static Largest := Map("x", "7FFFFFFFFFFFFFFF", "o", "777777777777777777777", "b", StrReplace(Format("{:063}", 0), "0", "1"))
	static Bits := Map("x", 4, "o", 3, "b", 1)
	Value := ""
	if RegExMatch(Raw, "^[+-]?\d+(?:_\d+)*$") {
		TOML_TryParseInteger(StrReplace(StrReplace(Raw, "_"), "+"), &Value)
		return true
	}
	if !RegExMatch(Raw, "^0(?:(x)[0-9A-Fa-f]+(?:_[0-9A-Fa-f]+)*|(o)[0-7]+(?:_[0-7]+)*|(b)[01]+(?:_[01]+)*)$", &Match)
		return false
	Radix := Match[1] . Match[2] . Match[3]
	Digits := StrUpper(LTrim(StrReplace(SubStr(Raw, 3), "_"), "0"))
	Limit := Largest[Radix]
	; The digits are compared, not the number they give: past this value it wraps round.
	if StrLen(Digits) > StrLen(Limit) || (StrLen(Digits) == StrLen(Limit) && StrCompare(Digits, Limit, true) > 0)
		return true
	Value := 0
	loop parse Digits
		Value := (Value << Bits[Radix]) | Integer("0x" . A_LoopField)
	return true
}

; A run of digits long enough to be past the signed 64-bit range.
_TOML_WideDigitRun() {
	return "\d[\d_]{18}|0x[0-9A-Fa-f_]{16}|0o[0-7_]{22}|0b[01_]{64}"
}

/**
 * Refuses an assignment whose value holds an integer past the signed 64-bit range:
 * read as text it would silently be a setting of another kind.
 * @param {String} Raw The value, without its comments.
 * @param {String} Source The document.
 * @param {Integer} Start Where the assignment starts, to name its line.
 */
_TOML_DocumentRefuseWideInteger(Raw, Source, Start) {
	static Texts := 's)"{3}(?:[^"\\]++|\\.|"(?!"{2}))*+"{3,5}|\x27{3}(?:[^\x27]++|\x27(?!\x27\x27))*+\x27{3,5}|"(?:[^"\\]++|\\.)*+"|\x27[^\x27]*+\x27'
	; A whole integer that is a value: not a key, a float, a date or part of a word.
	static Token := "(?<![\w.:+-])[+-]?(?:0[xob][0-9A-Fa-f_]+|(?:0|[1-9]\d*(?:_\d+)*))(?![\w.:+-])(?!\s*=)"
	if !RegExMatch(Raw, _TOML_WideDigitRun())
		return
	Plain := RegExReplace(Raw, Texts, '""'), Position := 1
	while RegExMatch(Plain, Token, &Match, Position) {
		if _TOML_ReadInteger(Match[0], &Value) && !(Value is Integer) {
			StrReplace(SubStr(Source, 1, Start - 1), "`n", "", , &LinesBefore)
			throw ValueError("line " . (LinesBefore + 1) . ": an integer is outside the signed 64-bit range")
		}
		Position := Match.Pos + Match.Len
	}
}

_TOML_DocumentSealed(Value, Sealed) {
	if !(Value is Map || Value is Array) || Sealed.Has(Value)
		return
	Sealed[Value] := true
	for Key, Child in Value
		_TOML_DocumentSealed(Child, Sealed)
}

_TOML_DocumentContainer(Root, Parts, Limit, Arrays, Sealed) {
	Node := Root
	loop Limit {
		Key := Parts[A_Index]
		if !Node.Has(Key)
			Node[Key] := _TOML_DocumentTable()
		Child := Node[Key]
		if Sealed.Has(Child) || !(Child is Map || Child is Array)
			throw ValueError("TOML header extends a closed value")
		if Arrays.Has(Child) {
			if !Child.Length
				throw ValueError("TOML table array has no current owner")
			Child := Child[Child.Length]
		}
		if !(Child is Map)
			throw ValueError("TOML header crosses an ordinary array")
		Node := Child
	}
	return Node
}

/**
 * Reads exact semantic namespaces without replacing the native flat cache.
 * @param {String} Source - TOML source observed by its existing I/O owner.
 * @param {Array} Records - Receives typed assignment identities and raw values.
 * @param {Array} Physical - Receives exact lexical record spans in source order.
 * @param {Boolean} KeepWideIntegers - Read an integer past the signed 64-bit range
 *   as its text instead of refusing the document (TOML_ParseHotstringDocument).
 * @returns {Map} Case-sensitive semantic document; malformed namespaces throw.
 */
TOML_ParseDocument(Source, &Records := 0, &Physical := 0, KeepWideIntegers := false) {
	global _TOML_DocumentParses, _TOML_DocumentSlowSteps
	if !(Source is String)
		throw TypeError("TOML document source must be a String")
	_TOML_DocumentParses += 1
	PerfCount("toml.document_parse")
	_TOML_DocumentParseOwnerCount(Error("", -2).What . "<" . Error("", -3).What)
	_TOML_ParseRepeatNote("document", Source)
	PerfCount("toml.document_chars", StrLen(Source))
	SlowStepsBefore := _TOML_DocumentSlowSteps
	try return _TOML_ParseDocumentRecords(Source, &Records, &Physical, KeepWideIntegers)
	finally PerfCount("toml.document_slow_steps", _TOML_DocumentSlowSteps - SlowStepsBefore)
}

/**
 * What a log says of a document TOML_ParseDocument refused: the number of the line
 * and the reason, never the text of the line, which is the user's.
 * @param {String} Source - The refused text.
 * @param {Error} Err - What the parse raised.
 * @returns {String} "line 3: the reason".
 */
TOML_DocumentFault(Source, Err) {
	; The refusal of a wide integer already says its line.
	if RegExMatch(Err.Message, "^line \d+: ")
		return Err.Message
	Physical := [], Line := 1
	; A refused document leaves in Physical the records read before the fault.
	try TOML_ParseDocument(Source, , &Physical)
	for Row in Physical {
		StrReplace(Row.Text, "`n", , , &Breaks)
		Line += Breaks
	}
	return "line " . Line . ": " . Err.Message
}

/**
 * Reads a hotstring file to list or show it. One entry whose priority is no
 * integer must not hide the other hotstrings of the file, so that number stays
 * text; a save reads the file through TOML_ParseDocument, which refuses it.
 * @param {String} Source - The file's text.
 * @param {Array} Records - As TOML_ParseDocument.
 * @param {Array} Physical - As TOML_ParseDocument.
 * @returns {Map} The document.
 */
TOML_ParseHotstringDocument(Source, &Records := 0, &Physical := 0) {
	return TOML_ParseDocument(Source, &Records, &Physical, true)
}

_TOML_ParseDocumentRecords(Source, &Records, &Physical, KeepWideIntegers) {
	static Patterns := _TOML_DocumentSimpleMemberPatterns()
	if SubStr(Source, 1, 1) == Chr(0xFEFF)
		Source := SubStr(Source, 2)
	; Records are found in the text whose line breaks all end in a line feed, and
	; their physical text is cut from the exact source at the same positions.
	Exact := Source, Source := TOML_LoneReturnsAsLineFeeds(Source)
	; No configuration holds such digits: one look at the text spares every value.
	MayBeWide := !KeepWideIntegers && RegExMatch(Source, _TOML_WideDigitRun())
	Root := _TOML_DocumentTable(), Current := Root, CurrentPath := [], NativeSection := ""
	Declared := Map(), Dotted := Map(), Arrays := Map(), Sealed := Map()
	Records := [], Physical := [], Position := 1
	while Position <= StrLen(Source) {
		Start := Position
		; A bare line feed is an empty record: skip the tokenizer for the long
		; blank runs the writers render between sections.
		if SubStr(Source, Position, 1) == Chr(10) {
			Position += 1
			Physical.Push({ Kind: "trivia", Section: NativeSection, Text: SubStr(Exact, Start, 1) })
			continue
		}
		; A one-line assignment of simple tokens, nearly every line of a
		; configuration or a hotstrings file, is the record the lexer would copy
		; verbatim up to its line feed; its key and value are read from the match.
		LineEnd := InStr(Source, Chr(10), true, Position)
		LineStop := LineEnd ? LineEnd : StrLen(Source) + 1
		try {
			Simple := RegExMatch(SubStr(Source, Position, LineStop - Position), Patterns.Record, &Assignment)
		} catch {
			; The engine's match limit on a very long line: the lexer decides.
			Simple := 0
		}
		if Simple {
			Position := LineEnd ? LineEnd + 1 : LineStop
			RawRecord := SubStr(Exact, Start, Position - Start)
			KeyText := Assignment["key"], Raw := Assignment["value"]
			if MayBeWide
				_TOML_DocumentRefuseWideInteger(Raw, Source, Start)
			_TOML_DocumentAssign(Current, CurrentPath, NativeSection, KeyText, Raw, RawRecord,
				Declared, Dotted, Arrays, Sealed, Records, Physical)
			continue
		}
		; A line that assigns nothing is one opaque record, whatever bracket or quote it
		; holds: the flat reader skips it alone, and both must see the same headers.
		Line := Trim(SubStr(Source, Position, LineStop - Position), " `t`r")
		Assigns := Line != "" && !InStr("[#", SubStr(Line, 1, 1))
		Delimiter := Assigns ? _TOML_AssignmentDelimiter(Line) : 0
		if Assigns && !Delimiter {
			Position := LineEnd ? LineEnd + 1 : LineStop
			Physical.Push({ Kind: "opaque", Section: NativeSection, Text: SubStr(Exact, Start, Position - Start) })
			continue
		}
		; A bare value ends with its line, and a bracket in it is a character of its text:
		; only a value that opens with one, or a text between triple quotes, spans lines.
		if Delimiter && _TOML_DocumentBareValue(SubStr(Line, Delimiter + 1), &Raw) {
			Position := LineEnd ? LineEnd + 1 : LineStop
			KeyText := Trim(SubStr(Line, 1, Delimiter - 1), " `t")
			if MayBeWide
				_TOML_DocumentRefuseWideInteger(Raw, Source, Start)
			_TOML_DocumentAssign(Current, CurrentPath, NativeSection, KeyText, Raw,
				SubStr(Exact, Start, Position - Start), Declared, Dotted, Arrays, Sealed, Records, Physical)
			continue
		}
		Record := _TOML_DocumentToken(Source, &Position, Chr(10))
		RawRecord := SubStr(Exact, Start, Position - Start)
		if Record == "" {
			Physical.Push({ Kind: "trivia", Section: NativeSection, Text: RawRecord })
			continue
		}
		if SubStr(Record, 1, 1) == "[" {
			ArrayHeader := SubStr(Record, 1, 2) == "[["
			Width := ArrayHeader ? 2 : 1
			if SubStr(Record, -Width) != (ArrayHeader ? "]]" : "]")
				throw ValueError("Malformed TOML table header")
			NativeSection := Trim(SubStr(Record, Width + 1, StrLen(Record) - 2 * Width), " " . Chr(9))
			Parts := TOML_ParseKeyPath(NativeSection, true)
			Parent := _TOML_DocumentContainer(Root, Parts, Parts.Length - 1, Arrays, Sealed)
			Key := Parts[Parts.Length]
			if ArrayHeader {
				if !Parent.Has(Key) {
					Parent[Key] := []
					Arrays[Parent[Key]] := true
				}
				if !(Parent[Key] is Array) || !Arrays.Has(Parent[Key])
					throw ValueError("TOML table array redefines a value")
				Current := _TOML_DocumentTable()
				Parent[Key].Push(Current)
			} else {
				if !Parent.Has(Key)
					Parent[Key] := _TOML_DocumentTable()
				Current := Parent[Key]
				if !(Current is Map) || Sealed.Has(Current) || Declared.Has(Current)
					throw ValueError("Duplicate or closed TOML table namespace")
				Declared[Current] := true
			}
			CurrentPath := Parts
			Physical.Push({ Kind: "header", Section: NativeSection, Text: RawRecord })
			continue
		}
		SplitPosition := 1
		KeyText := _TOML_DocumentToken(Record, &SplitPosition, "=", &Separated)
		if !Separated {
			Physical.Push({ Kind: "opaque", Section: NativeSection, Text: RawRecord })
			continue
		}
		Raw := Trim(SubStr(Record, SplitPosition), " " . Chr(9) . Chr(13) . Chr(10))
		if MayBeWide
			_TOML_DocumentRefuseWideInteger(Raw, Source, Start)
		_TOML_DocumentAssign(Current, CurrentPath, NativeSection, KeyText, Raw, RawRecord,
			Declared, Dotted, Arrays, Sealed, Records, Physical)
	}
	return Root
}

/**
 * Whether the text after an equals sign is a bare value: one that opens with no
 * quote, bracket or brace, not even a closing one. The flat reader takes such a line alone; read by the
 * lexer, a bracket of its text took the next tables for the value, or refused the
 * whole document. A double quote it leaves open stays refused by the lexer.
 * @param {String} Text The rest of the line.
 * @param {String} Raw Set to the value, without its comment.
 * @returns {Boolean} Whether it is one.
 */
_TOML_DocumentBareValue(Text, &Raw) {
	static Opens := "^[ \t]*(?:[\[\]{}\x22\x27#]|$)", Triple := "\x22{3}|\x27{3}"
	static Closed := "\x22(?:[^\x22\\]++|\\.)*+\x22"
	if RegExMatch(Text, Opens)
		return false
	; A quote in the comment opens nothing.
	Raw := TOML_StripInlineComment(Text)
	return !RegExMatch(Raw, Triple) && !InStr(RegExReplace(Raw, Closed), Chr(34))
}

; Stores one assignment record in its table, whichever path cut it from the
; source: its dotted parents, its decoded value and its typed and physical
; records. Raw is the value text and RawRecord the exact source span.
_TOML_DocumentAssign(Current, CurrentPath, NativeSection, KeyText, Raw, RawRecord,
		Declared, Dotted, Arrays, Sealed, Records, Physical) {
	Parts := TOML_ParseKeyPath(KeyText, true)
	Node := Current
	loop Parts.Length - 1 {
		Key := Parts[A_Index]
		if !Node.Has(Key)
			Node[Key] := _TOML_DocumentTable()
		Child := Node[Key]
		if !(Child is Map) || Sealed.Has(Child) || Arrays.Has(Child)
				|| (Declared.Has(Child) && !Dotted.Has(Child))
			throw ValueError("TOML assignment extends a closed namespace")
		Declared[Child] := true
		Dotted[Child] := true
		Node := Child
	}
	Key := Parts[Parts.Length]
	if Node.Has(Key)
		throw ValueError("Duplicate TOML semantic assignment")
	Value := _TOML_DocumentValue(Raw)
	Node[Key] := Value
	_TOML_DocumentSealed(Value, Sealed)
	Path := CurrentPath.Clone()
	for Part in Parts
		Path.Push(Part)
	NativeKey := KeyText
	if StrLen(NativeKey) >= 2 && SubStr(NativeKey, 1, 1) == Chr(34) && SubStr(NativeKey, -1) == Chr(34)
		NativeKey := SubStr(NativeKey, 2, StrLen(NativeKey) - 2)
	Records.Push({ Path: Path, Raw: Raw, Value: Value, Owner: Node, Key: Key,
		NativeSection: NativeSection, NativeKey: NativeKey })
	Physical.Push({ Kind: "assignment", Section: NativeSection, Key: NativeKey, Text: RawRecord })
}

/**
 * Parses an exact source once for READ-ONLY consumers. The memo is keyed by the
 * whole source text, so a changed file can never be served a stale document; the
 * returned Document, Records and Physical are shared and must not be mutated.
 * Boot and every tray rebuild used to parse the same config.toml text more than
 * twenty times (about 35 ms each) for lookups that only read it.
 * @param {String} Source - Exact source text.
 * @param {Array} Records - Receives the shared typed assignment records.
 * @param {Array} Physical - Receives the shared physical record spans.
 * @returns {Map} The shared, read-only semantic document; malformed input throws.
 */
TOML_ParseDocumentShared(Source, &Records := 0, &Physical := 0) {
	static Entries := []
	static MAX_SOURCE_CHARS := 262144
	if !(Source is String)
		throw TypeError("TOML document source must be a String")
	for Entry in Entries {
		if Entry.Source == Source {
			PerfCount("toml.document_shared_hit")
			Records := Entry.Records, Physical := Entry.Physical
			return Entry.Document
		}
	}
	PerfCount("toml.document_shared_miss")
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	if StrLen(Source) <= MAX_SOURCE_CHARS {
		Entries.Push({ Source: Source, Document: Document, Records: Records, Physical: Physical })
		while Entries.Length > TOML_SHARED_PARSE_ENTRIES
			Entries.RemoveAt(1)
	}
	return Document
}


; The semantic reader and migration share one typed value owner. Native Boolean
; sentinels retain their intent, while integers and floats compare by value.
_TOML_ValueKind(Value) {
	if Value is TOML_Bool
		return "boolean"
	if Value is String
		return "string"
	if Value is Integer || Value is Float
		return "number"
	if Value is Array
		return "array"
	if Value is Map
		return "table"
	return "unknown"
}

; Numeric equality cannot see the sign of a zero, and a division would throw.
_TOML_IsNegativeZero(Value) {
	return Value is Float && Value == 0 && SubStr(Format("{:g}", Value), 1, 1) == "-"
}

/** Compares native typed TOML values without coercing strings or Booleans. */
TOML_SameValue(Left, Right) {
	Kind := _TOML_ValueKind(Left)
	if Kind != _TOML_ValueKind(Right)
		return false
	switch Kind {
		case "boolean": return !!Left.Value == !!Right.Value
		case "string": return StrCompare(Left, Right, true) == 0
		case "number": return Left = Right && _TOML_IsNegativeZero(Left) == _TOML_IsNegativeZero(Right)
		case "array":
			if Left.Length != Right.Length
				return false
			for Index, Item in Left {
				if !TOML_SameValue(Item, Right[Index])
					return false
			}
			return true
		case "table":
			if Left.Count != Right.Count
				return false
			for Key, Item in Left {
				if !Right.Has(Key) || !TOML_SameValue(Item, Right[Key])
					return false
			}
			return true
	}
	return false
}

; This is the existing flat model's semantic projection, not a second physical
; writer. Rendering values through the canonical owner exposes literal-dot keys,
; ignored root records and collapsed table-array generations before publication.
_TOML_FlatDocument(Sections) {
	Image := ""
	for Section, Entries in Sections {
		Image .= "[" . Section . "]`n"
		for Key, Value in Entries
			Image .= TOML_RenderKey(Key) . " = " . TOML_RenderValue(Value) . "`n"
	}
	return TOML_ParseDocument(Image)
}

_TOML_DocumentLookup(Document, Parts) {
	Node := Document
	for Part in Parts {
		if !(Node is Map)
			return Map("found", false, "blocked", true)
		if !Node.Has(Part)
			return Map("found", false, "blocked", false)
		Node := Node[Part]
	}
	return Map("found", true, "blocked", false, "value", Node)
}

; Native flat identities are only a projection. Verify every requested effect
; against actual source assignments or a strict semantic destination, including
; deletes that the old reader reports missing because it ignores root records.
_TOML_DocumentUpdatesAreNoOp(Document, Projection, Records, Before, After, Updates, Prefixes) {
	for Prefix in Prefixes {
		Parts := TOML_ParseKeyPath(Prefix, true)
		Existing := _TOML_DocumentLookup(Document, Parts)
		if Existing["blocked"]
			return false
		if Existing["found"] {
			Projected := _TOML_DocumentLookup(Projection, Parts)
			if !Projected["found"] || !TOML_SameValue(Existing["value"], Projected["value"])
					|| !TOML_SameValue(Before, After)
				return false
		}
	}
	for Update in Updates {
		Deleting := Update.HasOwnProp("Delete") && Update.Delete == 1
		Matched := false
		for Record in Records {
			if StrCompare(Record.NativeSection, Update.Section, true) != 0
					|| StrCompare(Record.NativeKey, Update.Key, true) != 0
				continue
			Matched := true
			if Deleting || !TOML_SameValue(Record.Value, Update.Value)
				return false
		}
		if Matched
			continue
		Parts := TOML_ParseKeyPath(Update.Section, true)
		Parts.Push(Update.Key)
		Existing := _TOML_DocumentLookup(Document, Parts)
		if Existing["blocked"] || (Deleting && Existing["found"])
			return false
		if !Deleting && (!Existing["found"] || !TOML_SameValue(Existing["value"], Update.Value))
			return false
	}
	return true
}

/** Admits the canonical writer only when its source namespaces survive. */
TOML_AdmitWriterCandidate(Source, Before, After, Candidate, Updates, Prefixes) {
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	Roots := _TOML_ForeignArrayRoots(Physical)
	Projection := _TOML_FlatDocument(_TOML_ArrayProjectionSections(Before, Roots))
	TOML_ParseDocument(Candidate, , &CandidatePhysical)
	InlineAdmitted := _TOML_AdmitInlineTerminatorParent(Source, Document, Physical, Before, After, Candidate, Updates, Prefixes)
	if InlineAdmitted is Map
		return InlineAdmitted
	if TOML_SameValue(Document, Projection) {
		Content := _TOML_RetainForeignRecords(Source, Candidate, Updates, Prefixes, Physical, CandidatePhysical)
		if !TOML_SameValue(TOML_ParseDocument(Content), _TOML_FlatDocument(After))
			throw ValueError("The physical TOML candidate differs from the requested model")
		return Map("content", Content, "preserve_source", false)
	}
	; A disjoint table-array partition has its own exact source proof. Other
	; unrepresentable namespaces still require a semantic no-op; flat equality
	; alone misses deletes and aliases the old reader cannot see.
	if !_TOML_DocumentUpdatesAreNoOp(Document, Projection, Records, Before, After, Updates, Prefixes) {
		Retained := _TOML_AdmitForeignTableArrays(Source, Document, Projection, After, Candidate, Updates, Prefixes)
		if Retained is Map
			return Retained
		throw ValueError("The canonical TOML writer cannot preserve the source namespaces")
	}
	return Map("content", Source, "preserve_source", true)
}


; Only an explicit assignment or namespace replacement owns a physical value.
; TOML names are exact, as the native Maps selecting the writer's targets are: a
; name differing in case is another section, whose lines are the user's.
_TOML_RecordSectionDropped(Section, Prefixes) {
	for Prefix in Prefixes {
		if Section == Prefix || InStr(Section, Prefix . ".", true) == 1
			return true
	}
	return false
}

_TOML_RecordOwned(Record, Owners, Prefixes) {
	return _TOML_RecordSectionDropped(Record.Section, Prefixes)
		|| (Owners.Has(Record.Section) && Owners[Record.Section].Has(Record.Key))
}

; What follows the value of an assignment and survives its rewrite: the comment
; with the blanks before it and the line break, or the line break alone.
_TOML_RewrittenLineTail(Text) {
	Position := 1
	_TOML_DocumentToken(Text, &Position, "=", &Assigned)
	if !Assigned
		throw ValueError("A configuration assignment lost its source delimiter")
	Value := SubStr(Text, Position), ValuePosition := 1
	; The brackets of a bare value are its text, which the lexer would refuse.
	if _TOML_DocumentBareValue(RTrim(Value, "`r`n"), &Raw)
		ValueEnd := InStr(Value, Raw, true) + StrLen(Raw) - 1
	else
		_TOML_DocumentToken(Value, &ValuePosition, "", , , &ValueEnd)
	Tail := SubStr(Value, ValueEnd + 1)
	return InStr(Tail, "#") ? Tail : _TOML_FinalLineBreak(Text)
}

; Unmatched physical records are user data. Keep their complete lexical spans,
; including comments inside multiline arrays, instead of re-encoding values.
; Explicitly owned rows still come from the existing canonical serializer.
_TOML_RetainForeignRecords(Source, Candidate, Updates, Prefixes, Physical := 0, Canonical := 0) {
	; A caller that already parsed one side hands over its lexical records, so a
	; transaction does not tokenize the same text twice. Both lists are only read.
	if !(Physical is Array)
		TOML_ParseDocument(Source, , &Physical)
	if !(Canonical is Array)
		TOML_ParseDocument(Candidate, , &Canonical)
	Owners := Map(), Rows := Map(), Headers := Map(), Order := []
	Spacing := "", Separator := ""
	for Update in Updates {
		if !Owners.Has(Update.Section)
			Owners[Update.Section] := Map()
		Owners[Update.Section][Update.Key] := Update
	}
	; The candidate is rendered with line feeds: its lines take the source's break.
	Eol := TOML_AddedLineBreak(Source)
	Rendered := (Text) => StrReplace(Text, "`n", Eol)
	Foreign := false
	for Record in Physical {
		if Record.Kind == "assignment" && (!_TOML_RecordOwned(Record, Owners, Prefixes)
				|| InStr(_TOML_RewrittenLineTail(Record.Text), "#"))
			Foreign := true
		else if Record.Kind == "trivia" && Trim(Record.Text, " " . Chr(9) . Chr(13) . Chr(10)) != ""
			Foreign := true
		else if Record.Kind == "header" && !_TOML_RecordSectionDropped(Record.Section, Prefixes) {
			if !Owners.Has(Record.Section)
					|| Trim(TOML_StripInlineComment(Record.Text), " " . Chr(9) . Chr(13) . Chr(10))
						!= Trim(Record.Text, " " . Chr(9) . Chr(13) . Chr(10))
				Foreign := true
		} else if Record.Kind == "opaque"
			throw ValueError("Cannot retain an unclassified TOML source record")
	}
	if !Foreign
		return Candidate
	for Record in Canonical {
		if Record.Kind == "trivia" {
			Spacing .= Rendered(Record.Text)
			continue
		}
		if Record.Kind == "header" {
			if Spacing != "" && Separator == ""
				Separator := Spacing
			Spacing := ""
			Headers[Record.Section] := Rendered(Record.Text)
			Rows[Record.Section] := Map()
			Order.Push(Record.Section)
		} else if Record.Kind == "assignment"
			Rows[Record.Section][Record.Key] := Rendered(Record.Text)
	}
	Content := "", Seen := Map(), Current := ""
	Append(Text) {
		if Content != "" && !TOML_EndsWithLineBreak(Content)
			Content .= Eol
		Content .= Text
	}
	Flush(Section) {
		if !Rows.Has(Section)
			return
		Keys := []
		for Key in Rows[Section]
			Keys.Push(Key)
		for Key in SortArray(Keys)
			Append(Rows[Section][Key])
		Rows[Section].Clear()
	}
	for Record in Physical {
		if Record.Kind == "header" {
			if Seen.Has(Current)
				Flush(Current)
			Current := Record.Section
			if !_TOML_RecordSectionDropped(Current, Prefixes) {
				Append(Record.Text)
				Seen[Current] := true
			}
		} else if Record.Kind == "assignment" {
			if _TOML_RecordSectionDropped(Record.Section, Prefixes)
				continue
			if _TOML_RecordOwned(Record, Owners, Prefixes) {
				if Rows.Has(Record.Section) && Rows[Record.Section].Has(Record.Key) {
					Row := Rows[Record.Section][Record.Key]
					Tail := _TOML_RewrittenLineTail(Record.Text)
					if InStr(Tail, "#")
						Row := SubStr(Row, 1, StrLen(Row) - StrLen(_TOML_FinalLineBreak(Row))) . Tail
					Append(Row)
				}
			} else
				Append(Record.Text)
			if Rows.Has(Record.Section) && Rows[Record.Section].Has(Record.Key)
				Rows[Record.Section].Delete(Record.Key)
		} else
			Append(Record.Text)
	}
	if Seen.Has(Current)
		Flush(Current)
	for Section in Order {
		if Seen.Has(Section)
			continue
		if Content != "" && Separator != ""
			Append(Separator)
		Append(Headers[Section])
		Flush(Section)
	}
	return Chr(0xFEFF) . Content
}

/**
 * Tells whether a growing source buffer already ends its last physical line.
 * An end-anchored regex rescans the whole buffer on every append, which made
 * rendering a long config quadratic; this reads only the final character.
 * @param {String} Text Source image assembled so far.
 * @returns {Boolean} True when the final character is CR or LF.
 */
TOML_EndsWithLineBreak(Text) {
	Last := SubStr(Text, -1)
	return Last == "`n" || Last == "`r"
}


; Configuration saves have semantic destinations; generic data-file callers keep
; their existing flat writer. Only explicit updates and replacement prefixes own
; source values, so future namespaces and table-array generations stay physical.
_TOML_ConfigPath(Section, Key := unset) {
	if Section is String
		SourceTextRequireUnicodeScalars(StrPtr(Section), 0, StrLen(Section))
	Parts := Section == "" ? [] : TOML_ParseKeyPath(Section, true)
	if IsSet(Key) {
		if !(Key is String)
			throw TypeError("Configuration update keys must be strings")
		SourceTextRequireUnicodeScalars(StrPtr(Key), 0, StrLen(Key))
		Parts.Push(Key)
	}
	return Parts
}

_TOML_ConfigPathName(Parts) {
	Name := ""
	for Index, Part in Parts
		Name .= (Index == 1 ? "" : ".") . TOML_RenderKey(Part)
	return Name
}

_TOML_ConfigPathUnder(Parts, Prefix) {
	if Parts.Length < Prefix.Length
		return false
	for Index, Part in Prefix {
		if StrCompare(Parts[Index], Part, true) != 0
			return false
	}
	return true
}

; The index of the last retained record that is a dotted line of the same table as
; a new leaf below its owner header (its key has more parts than the leaf's own
; name), or 0. A record the batch removes or cannot address is never chosen, so
; the line after it is always written.
_TOML_ConfigLastDottedSibling(Records, Parts, OwnerLength, Dropped, Expected) {
	Found := 0
	if Parts.Length - OwnerLength < 2
		return 0
	for Index, Record in Records {
		Path := Record.Path
		if Path.Length != Parts.Length || _TOML_ConfigPathDropped(Path, Dropped)
			continue
		Same := true
		loop Parts.Length - 1 {
			if Path[A_Index] !== Parts[A_Index] {
				Same := false
				break
			}
		}
		if !Same
			continue
		Desired := _TOML_DocumentLookup(Expected, Path)
		if Desired["found"] && !Desired["blocked"]
			Found := Index
	}
	return Found
}

_TOML_ConfigPathDropped(Parts, Prefixes) {
	for Prefix in Prefixes {
		if _TOML_ConfigPathUnder(Parts, Prefix)
			return true
	}
	return false
}

; Ordinary writes cannot turn a retired scalar or array into a new namespace.
; Deletion is explicit ownership; absent deletion never manufactures a table.
_TOML_ConfigSet(Document, Parts, Update) {
	Deleting := Update.HasOwnProp("Delete") && Update.Delete == 1
	if Update.HasOwnProp("Delete") && (!(Update.Delete is Integer)
			|| (Update.Delete != 0 && Update.Delete != 1))
		throw TypeError("Delete must be the Integer 0 or 1")
	Node := Document
	loop Parts.Length - 1 {
		Key := Parts[A_Index]
		if !Node.Has(Key) {
			if Deleting
				return
			Node[Key] := _TOML_DocumentTable()
		}
		if !(Node[Key] is Map)
			throw ValueError("Configuration update collides with a retained scalar or array")
		Node := Node[Key]
	}
	Key := Parts[Parts.Length]
	if Deleting {
		if Node.Has(Key)
			Node.Delete(Key)
		return
	}
	Node[Key] := _TOML_DocumentValue(TOML_RenderValue(Update.Value))
}

; A changed descendant does not own a containing inline assignment. Its source
; spans come from the existing strict lexical owner, not a second key grammar.
_TOML_ConfigInlineNewRows(Value, Parts, Covered, Rows) {
	Descendants := false
	for Prefix in Covered {
		if _TOML_ConfigPathUnder(Parts, Prefix)
			return
		if _TOML_ConfigPathUnder(Prefix, Parts)
			Descendants := true
	}
	if Value is Map && (!Parts.Length || Descendants) {
		; Deleting the last dotted member still retains its sealed inline parent.
		if Parts.Length && !Value.Count {
			Rows.Push(_TOML_ConfigPathName(Parts) . " = " . TOML_RenderValue(Value))
			return
		}
		for Key, Child in Value {
			ChildParts := Parts.Clone()
			ChildParts.Push(Key)
			_TOML_ConfigInlineNewRows(Child, ChildParts, Covered, Rows)
		}
	} else
		Rows.Push(_TOML_ConfigPathName(Parts) . " = " . TOML_RenderValue(Value))
}

_TOML_ConfigInlineValue(Raw, Before, After, Path, Owned) {
	if TOML_SameValue(Before, After)
		return Raw
	Position := 1
	Token := _TOML_DocumentToken(Raw, &Position, "", , &SpanStart, &SpanEnd)
	if !SpanStart || !TOML_SameValue(_TOML_DocumentValue(Token), Before)
		throw ValueError("An inline source span is not its exact typed member")
	if !(Before is Map && After is Map) || Owned.Has(_TOML_ConfigPathName(Path))
		return SubStr(Raw, 1, SpanStart - 1) . TOML_RenderValue(After) . SubStr(Raw, SpanEnd + 1)
	if SubStr(Raw, SpanStart, 1) != "{" || SubStr(Raw, SpanEnd, 1) != "}"
		throw ValueError("An inline container lost its physical braces")
	Body := SubStr(Raw, SpanStart + 1, SpanEnd - SpanStart - 1)
	Rows := [], Covered := [], Carry := "", ClosingTrivia := "", Position := 1, RemovedLast := false
	while Position <= StrLen(Body) {
		Start := Position
		Member := _TOML_DocumentToken(Body, &Position, ",", &Separated, , &MemberEnd)
		Text := SubStr(Body, Start, Position - Start - (Separated ? 1 : 0))
		if Member == "" {
			if Separated
				throw ValueError("An inline source has an empty member")
			ClosingTrivia := Text
			break
		}
		if !Separated {
			ClosingTrivia := SubStr(Text, MemberEnd - Start + 2)
			Text := SubStr(Text, 1, MemberEnd - Start + 1)
		}
		ValuePosition := 1
		KeyText := _TOML_DocumentToken(Text, &ValuePosition, "=", &Assigned, &KeyStart)
		if !Assigned
			throw ValueError("An inline member has no exact assignment delimiter")
		Parts := TOML_ParseKeyPath(KeyText, true)
		Original := _TOML_DocumentLookup(Before, Parts)
		Desired := _TOML_DocumentLookup(After, Parts)
		if !Original["found"] || Original["blocked"] || Desired["blocked"]
			throw ValueError("An inline member has no unique semantic destination")
		Covered.Push(Parts)
		ValueRaw := SubStr(Text, ValuePosition)
		if !Desired["found"] {
			TailPosition := 1
			_TOML_DocumentToken(ValueRaw, &TailPosition, "", , , &ValueEnd)
			RemovedTrivia := SubStr(Text, 1, KeyStart - 1) . SubStr(ValueRaw, ValueEnd + 1)
			if Trim(RemovedTrivia, " " . Chr(9) . Chr(13) . Chr(10)) != ""
				Carry .= RemovedTrivia
			RemovedLast := !Separated
			continue
		}
		ChildPath := Path.Clone()
		for Part in Parts
			ChildPath.Push(Part)
		Rows.Push(Carry . SubStr(Text, 1, ValuePosition - 1)
			. _TOML_ConfigInlineValue(ValueRaw, Original["value"], Desired["value"], ChildPath, Owned))
		Carry := ""
	}
	NewRows := []
	_TOML_ConfigInlineNewRows(After, [], Covered, NewRows)
	; The separator space before a removed last member goes with it, and an empty
	; container's own trivia stays at its opening brace.
	if RemovedLast && Rows.Length
		Rows[Rows.Length] := RTrim(Rows[Rows.Length], " " . Chr(9))
	Content := ""
	for Index, Row in Rows
		Content .= (Index == 1 ? "" : ",") . Row
	if !Rows.Length && NewRows.Length {
		Content := ClosingTrivia
		ClosingTrivia := ""
	}
	for Index, Row in NewRows {
		Content .= (Rows.Length || Index > 1 ? "," : "") . Carry . Row
		Carry := ""
	}
	Content .= Carry . ClosingTrivia
	return SubStr(Raw, 1, SpanStart) . Content . SubStr(Raw, SpanEnd)
}

_TOML_ConfigInlineAssignment(Text, Record, Desired, Owned) {
	Position := 1
	_TOML_DocumentToken(Text, &Position, "=", &Assigned)
	if !Assigned
		throw ValueError("A configuration inline assignment lost its source delimiter")
	return SubStr(Text, 1, Position - 1)
		. _TOML_ConfigInlineValue(SubStr(Text, Position), Record.Value, Desired, Record.Path, Owned)
}

; Inline assignments own their complete existing container shape, including
; empty members. Header ancestry alone does not confer that explicit ownership.
_TOML_ConfigRetainedContainers(Value, Parts, Owners, Dropped) {
	if !(Value is Map) || _TOML_ConfigPathDropped(Parts, Dropped)
		return
	Owners[_TOML_ConfigPathName(Parts)] := true
	for Key, Child in Value {
		ChildParts := Parts.Clone()
		ChildParts.Push(Key)
		_TOML_ConfigRetainedContainers(Child, ChildParts, Owners, Dropped)
	}
}

; A removed leaf cannot leave an implicit table that has no physical declaration.
; Preserve surviving source headers and inline containers instead of pruning
; every empty map or changing the generic semantic setter's contract.
_TOML_ConfigPruneDeletedAncestors(Expected, Deleted, Records, Physical, Dropped, Owned) {
	if !Deleted.Length
		return
	Owners := Map()
	Owners.CaseSense := "On"
	for PhysicalRecord in Physical {
		if PhysicalRecord.Kind != "header" || SubStr(Trim(PhysicalRecord.Text), 1, 2) == "[["
			continue
		Parts := _TOML_ConfigPath(PhysicalRecord.Section)
		if !_TOML_ConfigPathDropped(Parts, Dropped)
			Owners[_TOML_ConfigPathName(Parts)] := true
	}
	for Record in Records
		_TOML_ConfigRetainedContainers(Record.Value, Record.Path, Owners, Dropped)
	for Name, Parts in Owned {
		Desired := _TOML_DocumentLookup(Expected, Parts)
		if Desired["found"]
			_TOML_ConfigRetainedContainers(Desired["value"], Parts, Owners, [])
	}
	for DeletedParts in Deleted {
		Parts := DeletedParts.Clone()
		Parts.Pop()
		while Parts.Length {
			Existing := _TOML_DocumentLookup(Expected, Parts)
			if Existing["blocked"]
				break
			if Existing["found"] {
				if !(Existing["value"] is Map) || Existing["value"].Count
						|| Owners.Has(_TOML_ConfigPathName(Parts))
					break
				_TOML_ConfigSet(Expected, Parts, { Delete: 1 })
			}
			Parts.Pop()
		}
	}
}

; The expected model starts as the parsed source and is then mutated. Only the
; semantic setter mutates it, and it changes Maps alone (arrays are never
; traversed, values are replaced whole), so every table is copied and every
; array or scalar is shared. A second parse of the same source was the cost.
_TOML_DocumentCloneTables(Value) {
	if !(Value is Map)
		return Value
	Copy := Value.Clone()
	for Key, Child in Value {
		if Child is Map
			Copy[Key] := _TOML_DocumentCloneTables(Child)
	}
	return Copy
}

; Two rows on one path, or on a path and its descendant, have no single meaning:
; the last one would silently win. Each path is already resolved to its source
; spelling, so two rows reaching one member collide here whatever they spelled.
_TOML_ConfigRefuseOverlappingRows(RowPaths) {
	Seen := Map()
	Seen.CaseSense := "On"
	for Parts in RowPaths {
		Name := _TOML_ConfigPathName(Parts)
		if Seen.Has(Name)
			throw ValueError("Two configuration rows address " . Name)
		Seen[Name] := true
	}
	for Parts in RowPaths {
		Ancestor := []
		loop Parts.Length - 1 {
			Ancestor.Push(Parts[A_Index])
			if Seen.Has(_TOML_ConfigPathName(Ancestor))
				throw ValueError("A configuration row replaces the parent of " . _TOML_ConfigPathName(Parts))
		}
	}
}

; True when a table or array generation below this path has its own source header:
; the assignment replacing that value has to take those headers away with it.
_TOML_ConfigPathHasHeader(Physical, Parts) {
	for PhysicalRecord in Physical {
		if PhysicalRecord.Kind == "header" && _TOML_ConfigPathUnder(_TOML_ConfigPath(PhysicalRecord.Section), Parts)
			return true
	}
	return false
}

; Follows a row through the source without regard to case. A single member in
; another spelling names the row's destination; two are a case twin.
_TOML_ConfigResolveSpelling(Document, Parts) {
	Node := Document, Canonical := [], Differs := false
	for Segment in Parts {
		Spelling := Segment, Matches := 0
		if Node is Map {
			for Key in Node {
				if StrCompare(Key, Segment, false) != 0
					continue
				Matches += 1
				if Matches == 1 || Key == Segment
					Spelling := Key
			}
		}
		LeafMatches := Matches
		Differs := Differs || !(Spelling == Segment)
		Canonical.Push(Spelling)
		Node := Node is Map && Node.Has(Spelling) ? Node[Spelling] : ""
	}
	; Twins count where they reach the row's own table or its own member: a foreign
	; [Tap_hold.other] says nothing about a row in [tap_hold.keys].
	Twin := LeafMatches > 1 || _TOML_ConfigFoldedTables(Document, Canonical, 1) > 1
	return Map("parts", Canonical, "twin", Twin, "differs", Differs)
}

; How many tables the path of a row's parent reaches, compared without regard to case.
_TOML_ConfigFoldedTables(Node, Parts, Depth) {
	if !(Node is Map)
		return 0
	if Depth >= Parts.Length
		return 1
	Count := 0
	for Key, Child in Node {
		if StrCompare(Key, Parts[Depth], false) == 0
			Count += _TOML_ConfigFoldedTables(Child, Parts, Depth + 1)
	}
	return Count
}

; "" for a table or an array, else what the shared writer compares: one number kind.
_TOML_ConfigScalarKind(Value) {
	if Value is Map || Value is Array
		return ""
	if Value is TOML_Bool
		return "boolean"
	return Value is Number ? "number" : "string"
}

; Whether an inline source has a real parent for this absent member. A dotted
; member implies its parent, so it owns no brace a new member could join.
_TOML_ConfigInlineCanInsert(Raw, Path) {
	Raw := Trim(Raw, " " . Chr(9) . Chr(13) . Chr(10))
	if SubStr(Raw, 1, 1) != "{"
		return false
	for Member in _TOML_DocumentSplit(SubStr(Raw, 2, StrLen(Raw) - 2)) {
		Position := 1
		Segments := TOML_ParseKeyPath(_TOML_DocumentToken(Member, &Position, "="), true)
		if !_TOML_ConfigPathUnder(Path, Segments) && !_TOML_ConfigPathUnder(Segments, Path)
			continue
		if Path.Length <= Segments.Length
			return false
		Remaining := []
		for Index, Segment in Path {
			if Index > Segments.Length
				Remaining.Push(Segment)
			else if !(Segment == Segments[Index])
				return false
		}
		return _TOML_ConfigInlineCanInsert(SubStr(Member, Position), Remaining)
	}
	return Path.Length == 1
}

; An inline or a dotted owner is one physical line holding other values: the
; shared writer changes a scalar there only for one of its own type, and never a
; container, a literal-dot key or a spelling that is not exact.
_TOML_ConfigAdmitOwnedEdit(Owner, Parts, Existing, Key, Differs, Desired := unset, WholeValue := false) {
	Name := _TOML_ConfigPathName(Parts)
	Inline := Owner.Path.Length < Parts.Length
	Holder := Inline ? "An inline table" : "A dotted key"
	if Key == "" || InStr(Key, ".")
		throw ValueError(Holder . " cannot hold the literal key of " . Name)
	if Differs
		throw ValueError(Holder . " holds " . Name . " in another spelling")
	Wanted := IsSet(Desired) ? _TOML_ConfigScalarKind(Desired) : ""
	if !Existing["found"] {
		if !IsSet(Desired) || Wanted == ""
			throw ValueError(Holder . " takes no new container at " . Name)
		Remaining := []
		loop Parts.Length - Owner.Path.Length
			Remaining.Push(Parts[Owner.Path.Length + A_Index])
		if !_TOML_ConfigInlineCanInsert(Owner.Raw, Remaining)
			throw ValueError("An inline table has no exact parent for " . Name)
		return
	}
	Held := _TOML_ConfigScalarKind(Existing["value"])
	if Held == "" {
		; A batch save refuses this as the shared writer does; only the explicit
		; cleanup removes one offered value whole, as the Lua cleanup's own cut does.
		if WholeValue && !IsSet(Desired)
			return
		throw ValueError(Holder . " keeps the container at " . Name . " whole")
	}
	if !IsSet(Desired)
		return
	; Only a root dotted key may change type: it is alone on its line, with no header.
	Rooted := !Inline && Owner.NativeSection == ""
	if Wanted == "" || (!Rooted && Wanted != Held)
		throw ValueError(Holder . " takes only a " . Held . " at " . Name)
}

; Applies the shared writer's refusals to one row and answers its destination.
; A row that changes nothing is never refused: a save carries every setting, so
; refusing those would make a whole file unwritable for one untouched twin.
_TOML_ConfigAdmitRow(Document, Records, Physical, Parts, Update) {
	Resolved := _TOML_ConfigResolveSpelling(Document, Parts)
	Canonical := Resolved["parts"]
	Existing := _TOML_DocumentLookup(Document, Canonical)
	if Existing["blocked"]
		return Canonical
	Deleting := Update.HasOwnProp("Delete") && Update.Delete == 1
	WholeValue := Deleting && Update.HasOwnProp("WholeValue") && Update.WholeValue == 1
	if Deleting {
		; Deleting what this spelling does not name never reaches a sibling in another
		; spelling: a save deletes every neutral setting, and that sibling is the user's.
		if !_TOML_DocumentLookup(Document, Parts)["found"]
			return Parts
	} else {
		Desired := _TOML_DocumentValue(TOML_RenderValue(Update.Value))
		if Existing["found"] && TOML_SameValue(Existing["value"], Desired)
			return Canonical
	}
	Name := _TOML_ConfigPathName(Parts)
	Twin := Resolved["twin"]
	for Record in Records {
		if !_TOML_ConfigPathUnder(Canonical, Record.Path)
			continue
		; A root dotted key is one line naming its whole exact path: its twin is
		; another line, and the shared writer leaves that neighbour alone.
		if Twin && !(Record.NativeSection == "" && Record.Path.Length == Canonical.Length
				&& Canonical.Length > 1 && !Resolved["differs"])
			break
		if Record.Path.Length < Canonical.Length {
			if Record.Value is Map
				_TOML_ConfigAdmitOwnedEdit(Record, Canonical, Existing, Update.Key, Resolved["differs"], Desired?, WholeValue)
		} else if Record.Path.Length - _TOML_ConfigPath(Record.NativeSection).Length > 1 {
			_TOML_ConfigAdmitOwnedEdit(Record, Canonical, Existing, Update.Key, Resolved["differs"], Desired?, WholeValue)
		}
		return Canonical
	}
	; The explicit cleanup names one exact offered line, as the Lua cleanup's own cut
	; does: refusing it would leave the user no way out of the twin refused here.
	if Twin && !WholeValue {
		; The named setting travels with the refusal: only it tells the user what
		; to clean up, where any other refused write reads as a held file.
		Refused := ValueError("Case twins in the source leave " . Name . " without one destination")
		Refused.CaseTwinSetting := Name
		throw Refused
	}
	if Existing["found"] && !IsSet(Desired) && _TOML_ConfigScalarKind(Existing["value"]) == ""
		return Canonical
	if Existing["found"] && _TOML_ConfigScalarKind(Existing["value"]) == ""
			&& !_TOML_ConfigPathHasHeader(Physical, Canonical)
		throw ValueError("No header owns the table at " . Name . ", so no row can replace it")
	return Canonical
}

/**
 * Renders explicit configuration effects against the complete semantic source.
 * @param {String} Source Exact source image captured by the existing I/O owner.
 * @param {Array} Updates Section paths and literal leaf keys, never flat aliases.
 * @param {Array} Prefixes Explicitly replaced semantic namespaces.
 * @param {String} ExpectedSnapshot The image an earlier read of this source saw:
 *   a source that moved since is refused before any row is applied.
 * @returns {Map} Qualified complete content, unchanged-source acknowledgement,
 *   and the number of source parses spent admitting new section headers. The
 *   content holds a byte order mark only when the source did.
 */
TOML_BuildConfigDocumentCandidate(Source, Updates, Prefixes, ExpectedSnapshot := unset) {
	if IsSet(ExpectedSnapshot) && !(Source == ExpectedSnapshot)
		throw ValueError("source changed before preparing the batch")
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	Expected := _TOML_DocumentCloneTables(Document)
	for PhysicalRecord in Physical {
		if PhysicalRecord.Kind == "opaque"
			throw ValueError("Cannot retain an unclassified configuration source record")
	}
	RowPaths := []
	for Update in Updates
		RowPaths.Push(_TOML_ConfigAdmitRow(Document, Records, Physical,
			_TOML_ConfigPath(Update.Section, Update.Key), Update))
	_TOML_ConfigRefuseOverlappingRows(RowPaths)
	Dropped := [], Deleted := []
	for Prefix in Prefixes {
		Parts := _TOML_ConfigPath(Prefix)
		if !Parts.Length
			throw ValueError("A configuration namespace replacement cannot own the root")
		Dropped.Push(Parts)
		Deleted.Push(Parts)
		_TOML_ConfigSet(Expected, Parts, { Delete: 1 })
	}
	Owned := Map()
	Owned.CaseSense := "On"
	for RowIndex, Update in Updates {
		Parts := RowPaths[RowIndex]
		_TOML_ConfigSet(Expected, Parts, Update)
		if Update.HasOwnProp("Delete") && Update.Delete == 1 {
			Deleted.Push(Parts)
			; A deleted table or array owns every header and record beneath it;
			; keeping a header would recreate an empty table or generation.
			Original := _TOML_DocumentLookup(Document, Parts)
			if Original["found"] && (Original["value"] is Array || Original["value"] is Map)
				Dropped.Push(Parts)
		} else {
			; A changed value replacing header-owned bytes becomes one assignment.
			Original := _TOML_DocumentLookup(Document, Parts)
			if Original["found"] && (Original["value"] is Array || Original["value"] is Map)
					&& !TOML_SameValue(Original["value"], _TOML_DocumentLookup(Expected, Parts)["value"])
					&& _TOML_ConfigPathHasHeader(Physical, Parts)
				Dropped.Push(Parts)
		}
		Owned[_TOML_ConfigPathName(Parts)] := Parts
	}
	_TOML_ConfigPruneDeletedAncestors(Expected, Deleted, Records, Physical, Dropped, Owned)
	if TOML_SameValue(Document, Expected)
		return Map("content", Source, "preserve_source", true, "header_admission_parses", 0)
	Eol := TOML_AddedLineBreak(Source)

	; Find the deepest surviving explicit table for each newly introduced leaf.
	; Appending a root dotted row after a header would silently change its owner.
	Headers := [], RecordIndex := 0, HeaderSource := ""
	for PhysicalRecord in Physical {
		if PhysicalRecord.Kind == "opaque"
			throw ValueError("Cannot retain an unclassified configuration source record")
		if PhysicalRecord.Kind == "header" {
			Parts := _TOML_ConfigPath(PhysicalRecord.Section)
			if _TOML_ConfigPathDropped(Parts, Dropped)
				continue
			if SubStr(Trim(PhysicalRecord.Text), 1, 2) != "[["
					&& !_ConfigTomlArrayMember(Document, Parts)
				Headers.Push(Parts)
		} else if PhysicalRecord.Kind == "assignment" {
			RecordIndex += 1
			if _TOML_ConfigPathDropped(Records[RecordIndex].Path, Dropped)
				continue
		}
		if HeaderSource != "" && !TOML_EndsWithLineBreak(HeaderSource)
			HeaderSource .= "`n"
		HeaderSource .= PhysicalRecord.Text
	}
	Pending := Map()
	Pending.CaseSense := "On"
	; New dotted lines placed right after their last sibling record, by its index.
	AfterRecord := Map()
	NewTables := Map()
	NewTables.CaseSense := "On"
	HeaderAdmission := Map()
	HeaderAdmission.CaseSense := "On"
	NewLeaves := []
	for Name, Parts in Owned {
		Desired := _TOML_DocumentLookup(Expected, Parts)
		if !Desired["found"]
			continue
		Covered := false
		for Record in Records {
			if !_TOML_ConfigPathDropped(Record.Path, Dropped)
					&& _TOML_ConfigPathUnder(Parts, Record.Path) {
				Covered := true
				break
			}
		}
		if Covered
			continue
		; A table that keeps its value keeps its headers too: as a new row it would be
		; declared twice, and the whole save refused.
		Original := _TOML_DocumentLookup(Document, Parts)
		if Original["found"] && TOML_SameValue(Original["value"], Desired["value"])
				&& !_TOML_ConfigPathDropped(Parts, Dropped)
			continue
		SectionParts := []
		loop Parts.Length - 1
			SectionParts.Push(Parts[A_Index])
		Identity := _TOML_ConfigPathName(SectionParts)
		if SectionParts.Length
			HeaderAdmission[Identity] := false
		NewLeaves.Push({ Parts: Parts, Desired: Desired, SectionParts: SectionParts, Identity: Identity })
	}
	; New sections need explicit headers for the still-live native flat reader.
	; The semantic parser decides whether that declaration is legal: existing
	; dotted or inline namespaces may already have closed the requested table.
	; Explicit replacements first release only their classified physical owners.
	; One parse admits every header at once: parsing only adds declarations, so
	; headers legal together are each legal alone. A refusal falls back to one
	; parse per header, which a bulk change of 20 new sections paid every time.
	AdmissionParses := 0
	if HeaderAdmission.Count {
		Batch := ""
		for Identity in HeaderAdmission
			Batch .= "`n[" . Identity . "]`n"
		try {
			AdmissionParses += 1
			TOML_ParseDocument(HeaderSource . Batch)
			for Identity in HeaderAdmission
				HeaderAdmission[Identity] := true
		} catch ValueError {
			for Identity in HeaderAdmission {
				try {
					AdmissionParses += 1
					TOML_ParseDocument(HeaderSource . "`n[" . Identity . "]`n")
					HeaderAdmission[Identity] := true
				} catch ValueError {
					; Existing physical ownership remains the only legal insertion route.
				}
			}
		}
	}
	for Leaf in NewLeaves {
		Parts := Leaf.Parts, Desired := Leaf.Desired
		SectionParts := Leaf.SectionParts, Identity := Leaf.Identity
		if SectionParts.Length && HeaderAdmission[Identity] {
			if !NewTables.Has(Identity)
				NewTables[Identity] := []
			NewTables[Identity].Push(TOML_RenderKey(Parts[Parts.Length]) . " = "
				. TOML_RenderValue(Desired["value"]) . Eol)
			continue
		}
		Owner := []
		for Header in Headers {
			if Header.Length < Parts.Length && Header.Length > Owner.Length
					&& _TOML_ConfigPathUnder(Parts, Header)
				Owner := Header
		}
		Relative := []
		loop Parts.Length - Owner.Length
			Relative.Push(Parts[Owner.Length + A_Index])
		Line := _TOML_ConfigPathName(Relative) . " = " . TOML_RenderValue(Desired["value"]) . Eol
		; A table dotted keys already define takes the new key as one more dotted
		; line after its last sibling, as the shared writer does
		; (common/core/text/engine/toml_codec/writer.lua), not at its header.
		Sibling := _TOML_ConfigLastDottedSibling(Records, Parts, Owner.Length, Dropped, Expected)
		if Sibling {
			if !AfterRecord.Has(Sibling)
				AfterRecord[Sibling] := []
			AfterRecord[Sibling].Push(Line)
			continue
		}
		Identity := _TOML_ConfigPathName(Owner)
		if !Pending.Has(Identity)
			Pending[Identity] := []
		Pending[Identity].Push(Line)
	}
	Content := "", Current := "", RecordIndex := 0
	Append(Text) {
		if Content != "" && !TOML_EndsWithLineBreak(Content)
			Content .= Eol
		Content .= Text
	}
	Flush(Identity) {
		if !Pending.Has(Identity)
			return
		for Text in Pending[Identity]
			Append(Text)
		Pending.Delete(Identity)
	}
	for PhysicalRecord in Physical {
		switch PhysicalRecord.Kind {
			case "header":
				Flush(Current)
				Parts := _TOML_ConfigPath(PhysicalRecord.Section)
				Current := _TOML_ConfigPathName(Parts)
				if !_TOML_ConfigPathDropped(Parts, Dropped) {
					Append(PhysicalRecord.Text)
					Flush(Current)
				}
			case "assignment":
				RecordIndex += 1
				Record := Records[RecordIndex]
				if _TOML_ConfigPathDropped(Record.Path, Dropped)
					continue
				Desired := _TOML_DocumentLookup(Expected, Record.Path)
				; Table-array members have no unique update destination. Their
				; complete original generations are retained, never flattened.
				if Desired["blocked"] {
					Append(PhysicalRecord.Text)
					continue
				}
				if !Desired["found"]
					continue
				if TOML_SameValue(Record.Value, Desired["value"])
					Append(PhysicalRecord.Text)
				else if Record.Value is Map && Desired["value"] is Map
						&& !Owned.Has(_TOML_ConfigPathName(Record.Path))
					Append(_TOML_ConfigInlineAssignment(PhysicalRecord.Text, Record, Desired["value"], Owned))
				else {
					Position := 1
					KeyText := _TOML_DocumentToken(PhysicalRecord.Text, &Position, "=")
					KeyParts := TOML_ParseKeyPath(KeyText, true)
					Append((KeyParts.Length == 1 ? TOML_RenderKey(KeyParts[1]) : KeyText) . " = "
						. TOML_RenderValue(Desired["value"])
						. _TOML_RewrittenLineTail(PhysicalRecord.Text))
				}
				if AfterRecord.Has(RecordIndex)
					for Text in AfterRecord[RecordIndex]
						Append(Text)
			default:
				Append(PhysicalRecord.Text)
		}
	}
	Flush(Current)
	for Identity, Entries in NewTables {
		Append("[" . Identity . "]" . Eol)
		for Text in Entries
			Append(Text)
	}
	if Pending.Count
		throw ValueError("A configuration update lost its physical table owner")
	; The shared writer keeps the source's byte order mark and never adds one; every
	; reader of these files decodes UTF-8 explicitly, so nothing depends on it.
	Candidate := (SubStr(Source, 1, 1) == Chr(0xFEFF) ? Chr(0xFEFF) : "") . Content
	if !TOML_SameValue(TOML_ParseDocument(Candidate), Expected)
		throw ValueError("The physical configuration candidate differs from its requested semantic model")
	return Map("content", Candidate, "preserve_source", false,
		"header_admission_parses", AdmissionParses)
}

; Foreign table arrays cannot lend their collapsed flat row to the writer.
; Only independently representable siblings may change; every array subtree
; and its lexical spans stay with the typed source owner.
_TOML_AdmitForeignTableArrays(Source, Document, Projection, After, Candidate, Updates, Prefixes) {
	TOML_ParseDocument(Source, , &Physical)
	Roots := _TOML_ForeignArrayRoots(Physical)
	if !Roots.Length
		return false
	if !TOML_SameValue(_TOML_WithoutNamespaces(Document, Roots),
			_TOML_WithoutNamespaces(Projection, Roots))
		return false
	for Root in Roots {
		Original := _TOML_DocumentLookup(Document, Root)
		if !Original["found"] || !(Original["value"] is Array)
			return false
		for Update in Updates {
			Parts := TOML_ParseKeyPath(Update.Section, true)
			Parts.Push(Update.Key)
			; The physical owner uses case-insensitive native identities. Refuse
			; both spellings rather than allow an alias to acquire the array.
			if _TOML_NamespaceContains(Root, Parts, false)
					|| _TOML_NamespaceContains(Parts, Root, false)
				return false
		}
		for Prefix in Prefixes {
			Parts := TOML_ParseKeyPath(Prefix, true)
			if _TOML_NamespaceContains(Root, Parts, false)
					|| _TOML_NamespaceContains(Parts, Root, false)
				return false
		}
	}
	Content := _TOML_RetainForeignRecords(Source, Candidate, Updates, Prefixes)
	Result := TOML_ParseDocument(Content)
	for Root in Roots {
		Old := _TOML_DocumentLookup(Document, Root)
		Kept := _TOML_DocumentLookup(Result, Root)
		if !Kept["found"] || !TOML_SameValue(Old["value"], Kept["value"])
			throw ValueError("The canonical TOML candidate changed a foreign table array")
	}
	if !TOML_SameValue(_TOML_WithoutNamespaces(Result, Roots),
			_TOML_WithoutNamespaces(_TOML_FlatDocument(_TOML_ArrayProjectionSections(After, Roots)), Roots))
		throw ValueError("The canonical TOML candidate differs outside its retained table arrays")
	return Map("content", Content, "preserve_source", false)
}

; Select the minimal typed namespaces: a nested array belongs to the outer
; array record, not a second flat destination that could cross its row context.
_TOML_ForeignArrayRoots(Physical) {
	Candidates := [], Roots := []
	for Record in Physical {
		if Record.Kind != "header"
			continue
		Header := Trim(TOML_StripInlineComment(Record.Text), " " . Chr(9) . Chr(13) . Chr(10))
		if SubStr(Header, 1, 2) == "[["
			Candidates.Push(TOML_ParseKeyPath(Record.Section, true))
	}
	for ArrayCandidateIndex, Parts in Candidates {
		ArrayIsNested := false
		for OtherIndex, Other in Candidates {
			if OtherIndex == ArrayCandidateIndex
				continue
			if _TOML_NamespaceContains(Other, Parts)
					&& (Other.Length < Parts.Length || OtherIndex < ArrayCandidateIndex) {
				ArrayIsNested := true
				break
			}
		}
		if !ArrayIsNested
			Roots.Push(Parts)
	}
	return Roots
}

_TOML_NamespaceContains(Parent, Child, CaseSensitive := true) {
	if Parent.Length > Child.Length
		return false
	loop Parent.Length
		if StrCompare(Parent[A_Index], Child[A_Index], CaseSensitive) != 0
			return false
	return true
}

; Clone only the traversed Maps. Borrowed array/scalar values are never mutated.
_TOML_WithoutNamespaces(Document, Roots) {
	Result := Document.Clone()
	for Parts in Roots {
		Node := Result, Found := true
		loop Parts.Length - 1 {
			Part := Parts[A_Index]
			if !Node.Has(Part) || !(Node[Part] is Map) {
				Found := false
				break
			}
			Node[Part] := Node[Part].Clone()
			Node := Node[Part]
		}
		Last := Parts[Parts.Length]
		if Found && Node.Has(Last)
			Node.Delete(Last)
	}
	return Result
}

; Remove only foreign array sections from the rendering model. Implicit table
; ancestors stay in the semantic partition even when no direct leaf names them.
_TOML_ArrayProjectionSections(Sections, Roots) {
	if !Roots.Length
		return Sections
	Result := Sections.Clone()
	for Section in Sections {
		Parts := TOML_ParseKeyPath(Section, true)
		for Root in Roots {
			if _TOML_NamespaceContains(Root, Parts) {
				Result.Delete(Section)
				break
			}
		}
	}
	for Root in Roots {
		if Root.Length < 2
			continue
		Parent := Root.Clone(), Present := false
		Parent.Pop()
		for Section in Result {
			Parts := TOML_ParseKeyPath(Section, true)
			if Parts.Length == Parent.Length && _TOML_NamespaceContains(Parent, Parts) {
				Present := true
				break
			}
		}
		if !Present {
			Section := ""
			for Part in Parent
				Section .= (Section == "" ? "" : ".") . TOML_RenderKey(Part)
			Result[Section] := Map()
		}
	}
	return Result
}

_TOML_ForeignArrayRenderingSections(Source, Sections) {
	RenderingDocument := TOML_ParseDocument(Source, , &Physical)
	RenderingRoots := _TOML_ForeignArrayRoots(Physical)
	if _TOML_InlineTerminatorParent(Physical, RenderingDocument)
		RenderingRoots.Push(["hotstrings"])
	return _TOML_ArrayProjectionSections(Sections, RenderingRoots)
}





; =======================================================
; =======================================================
; ======= 4/ Owned Inline Terminator Parent Edits =======
; =======================================================
; =======================================================

; A root inline parent is one physical record. Only its requested member may
; change; the existing lexical owner locates containers and member boundaries.
_TOML_InlineTableRewriteRecord(RecordText, Changes) {
	InlinePosition := 1
	_TOML_DocumentToken(RecordText, &InlinePosition, "=", &InlineSeparated)
	if !InlineSeparated
		throw ValueError("An inline edit requires an assignment record")
	while InlinePosition <= StrLen(RecordText) && InStr(" " . Chr(9), SubStr(RecordText, InlinePosition, 1))
		InlinePosition += 1
	InlineStart := InlinePosition
	if SubStr(RecordText, InlineStart, 1) != "{"
		throw ValueError("An inline edit requires a table container")
	_TOML_DocumentToken(RecordText, &InlinePosition, Chr(0), , , , true)
	InlineFinish := InlinePosition - 1
	InlineBody := SubStr(RecordText, InlineStart + 1, InlineFinish - InlineStart - 1)
	MemberPosition := 1, Fragments := [], SeenMembers := Map()
	SeenMembers.CaseSense := "On"
	while MemberPosition <= StrLen(InlineBody) {
		MemberStart := MemberPosition
		MemberToken := _TOML_DocumentToken(InlineBody, &MemberPosition, ",", &MemberSeparated)
		if MemberToken == ""
			break
		MemberWidth := MemberPosition - MemberStart - (MemberSeparated ? 1 : 0)
		KeyPosition := 1
		MemberKey := _TOML_DocumentToken(MemberToken, &KeyPosition, "=", &KeySeparated)
		if !KeySeparated
			throw ValueError("An inline member requires an assignment")
		MemberParts := TOML_ParseKeyPath(MemberKey), MemberRoot := MemberParts[1]
		if !Changes.Has(MemberRoot) {
			Fragments.Push(SubStr(InlineBody, MemberStart, MemberWidth))
			continue
		}
		if SeenMembers.Has(MemberRoot)
			continue
		SeenMembers[MemberRoot] := true
		MemberChange := Changes[MemberRoot]
		if !MemberChange["delete"]
			Fragments.Push(" " . TOML_RenderKey(MemberRoot) . " = " . TOML_RenderValue(MemberChange["value"]))
	}
	for MemberRoot, MemberChange in Changes
		if !SeenMembers.Has(MemberRoot) && !MemberChange["delete"]
			Fragments.Push(" " . TOML_RenderKey(MemberRoot) . " = " . TOML_RenderValue(MemberChange["value"]))
	InlineImage := ""
	for Fragment in Fragments
		InlineImage .= (InlineImage == "" ? "" : ",") . Fragment
	return SubStr(RecordText, 1, InlineStart) . InlineImage . SubStr(RecordText, InlineFinish)
}

; Only the declared record parent gets this physical projection. Ignored root
; assignments and literal dotted root names still lack native write authority.
_TOML_InlineTerminatorParent(Physical, Document) {
	ParentTable := Document.Get("hotstrings", 0)
	if !(ParentTable is Map) || (!ParentTable.Has("terminators") && !ParentTable.Has("terminator_states")
			&& !ParentTable.Has("terminator_consume"))
		return false
	for ParentRow in Physical {
		if ParentRow.Kind != "assignment" || ParentRow.Section != ""
			continue
		ParentParts := TOML_ParseKeyPath(ParentRow.Key)
		if ParentParts.Length == 1 && ParentParts[1] == "hotstrings"
			return true
	}
	return false
}

; Canonical sibling saves share the typed editor's lexical member owner. They
; cannot acquire the custom record/state subtree or replace the whole parent.
_TOML_AdmitInlineTerminatorParent(Source, Document, Physical, Before, After, Candidate, Updates, Prefixes) {
	if !_TOML_InlineTerminatorParent(Physical, Document)
		return false
	InlineRoots := _TOML_ForeignArrayRoots(Physical), ArrayRoots := InlineRoots.Clone()
	InlineRoots.Push(["hotstrings"])
	OldProjection := _TOML_FlatDocument(_TOML_ArrayProjectionSections(Before, InlineRoots))
	if !TOML_SameValue(_TOML_WithoutNamespaces(Document, InlineRoots),
			_TOML_WithoutNamespaces(OldProjection, InlineRoots))
		throw ValueError("The inline parent cannot excuse another unrepresented namespace")
	for ParentPrefix in Prefixes {
		PrefixParts := TOML_ParseKeyPath(ParentPrefix, true)
		for ProtectedRoot in InlineRoots
			if _TOML_NamespaceContains(ProtectedRoot, PrefixParts, false)
					|| _TOML_NamespaceContains(PrefixParts, ProtectedRoot, false)
				throw ValueError("An inline or array parent cannot lend namespace replacement authority")
	}
	ParentChanges := Map(), OutsideUpdates := [], ParentExpected := Document["hotstrings"].Clone()
	ParentChanges.CaseSense := "On"
	for ParentUpdate in Updates {
		UpdateParts := TOML_ParseKeyPath(ParentUpdate.Section, true)
		UpdateParts.Push(ParentUpdate.Key)
		for ProtectedRoot in ArrayRoots
			if _TOML_NamespaceContains(ProtectedRoot, UpdateParts, false)
					|| _TOML_NamespaceContains(UpdateParts, ProtectedRoot, false)
				throw ValueError("An array cannot lend inline sibling write authority")
		if StrCompare(UpdateParts[1], "hotstrings", false) != 0 {
			OutsideUpdates.Push(ParentUpdate)
			continue
		}
		if UpdateParts.Length != 2 || StrCompare(UpdateParts[1], "hotstrings", true) != 0
				|| StrCompare(ParentUpdate.Key, "terminators", false) == 0
				|| StrCompare(ParentUpdate.Key, "terminator_states", false) == 0
				|| StrCompare(ParentUpdate.Key, "terminator_consume", false) == 0
			throw ValueError("The record owner requires its dedicated typed editor")
		ParentDelete := ParentUpdate.HasOwnProp("Delete") && ParentUpdate.Delete == 1
		ParentChanges[ParentUpdate.Key] := Map("delete", ParentDelete)
		if ParentDelete {
			if ParentExpected.Has(ParentUpdate.Key)
				ParentExpected.Delete(ParentUpdate.Key)
		} else {
			ParentChanges[ParentUpdate.Key]["value"] := ParentUpdate.Value
			ParentExpected[ParentUpdate.Key] := ParentUpdate.Value
		}
	}
	NewProjection := _TOML_FlatDocument(_TOML_ArrayProjectionSections(After, InlineRoots))
	if TOML_SameValue(ParentExpected, Document["hotstrings"])
			&& TOML_SameValue(_TOML_WithoutNamespaces(NewProjection, InlineRoots),
				_TOML_WithoutNamespaces(OldProjection, InlineRoots))
		return Map("content", Source, "preserve_source", true)
	InlineSource := SubStr(Source, 1, 1) == Chr(0xFEFF) ? Chr(0xFEFF) : ""
	for ParentRow in Physical {
		ParentParts := ParentRow.Kind == "assignment" && ParentRow.Section == ""
			? TOML_ParseKeyPath(ParentRow.Key) : []
		InlineSource .= ParentParts.Length == 1 && ParentParts[1] == "hotstrings"
			? _TOML_InlineTableRewriteRecord(ParentRow.Text, ParentChanges) : ParentRow.Text
	}
	InlineContent := _TOML_RetainForeignRecords(InlineSource, Candidate, OutsideUpdates, Prefixes)
	InlineResult := TOML_ParseDocument(InlineContent)
	if !InlineResult.Has("hotstrings") || !TOML_SameValue(ParentExpected, InlineResult["hotstrings"])
		throw ValueError("The inline parent changed outside its requested members")
	for ProtectedRoot in ArrayRoots {
		OldArray := _TOML_DocumentLookup(Document, ProtectedRoot)
		NewArray := _TOML_DocumentLookup(InlineResult, ProtectedRoot)
		if !NewArray["found"] || !TOML_SameValue(OldArray["value"], NewArray["value"])
			throw ValueError("The inline parent changed a foreign array")
	}
	if !TOML_SameValue(_TOML_WithoutNamespaces(InlineResult, InlineRoots),
			_TOML_WithoutNamespaces(NewProjection, InlineRoots))
		throw ValueError("The inline candidate differs outside its admitted partitions")
	return Map("content", InlineContent, "preserve_source", false)
}


/**
 * Counts one document parse for its owner, within the private owner bound.
 * @param {String} Owner - "caller<parent" as Error().What reports them.
 */
_TOML_DocumentParseOwnerCount(Owner) {
	global _TOML_DocumentParseOwners, TOML_DOCUMENT_PARSE_OWNER_LIMIT
	if _TOML_DocumentParseOwners.Has(Owner)
		_TOML_DocumentParseOwners[Owner] += 1
	else if _TOML_DocumentParseOwners.Count < TOML_DOCUMENT_PARSE_OWNER_LIMIT
		_TOML_DocumentParseOwners[Owner] := 1
}

/**
 * Returns and clears the document parse owners counted since the last call.
 * @returns {Map} Owner to parse count.
 */
TOML_DocumentParseOwnersTake() {
	global _TOML_DocumentParseOwners
	Owners := _TOML_DocumentParseOwners
	_TOML_DocumentParseOwners := Map()
	return Owners
}

/**
 * Notes one parse of Source by a reader. A text this reader already parsed in
 * the current interval counts the reader's caller as a repeat owner. Called by
 * the reader function itself, so its caller and parent are frames -3 and -4.
 * @param {String} Reader - "document" or "flat".
 * @param {String} Source - The parsed text; an empty one costs nothing and is not kept.
 */
_TOML_ParseRepeatNote(Reader, Source) {
	global _TOML_ParseRepeatSources, _TOML_ParseRepeatOwners, TOML_DOCUMENT_PARSE_OWNER_LIMIT
	if Source == ""
		return
	Sources := _TOML_ParseRepeatSources[Reader]
	if !Sources.Has(Source) {
		if Sources.Count < TOML_DOCUMENT_PARSE_OWNER_LIMIT
			Sources[Source] := true
		return
	}
	Owners := _TOML_ParseRepeatOwners[Reader]
	Owner := Error("", -3).What . "<" . Error("", -4).What
	if Owners.Has(Owner)
		Owners[Owner] += 1
	else if Owners.Count < TOML_DOCUMENT_PARSE_OWNER_LIMIT
		Owners[Owner] := 1
}

/**
 * Returns and clears one reader's repeat owners, and forgets the texts it parsed.
 * @param {String} Reader - "document" or "flat".
 * @returns {Map} Owner to repeated parse count.
 */
TOML_ParseRepeatOwnersTake(Reader) {
	global _TOML_ParseRepeatSources, _TOML_ParseRepeatOwners
	Owners := _TOML_ParseRepeatOwners[Reader]
	_TOML_ParseRepeatOwners[Reader] := Map()
	_TOML_ParseRepeatSources[Reader] := Map()
	return Owners
}
