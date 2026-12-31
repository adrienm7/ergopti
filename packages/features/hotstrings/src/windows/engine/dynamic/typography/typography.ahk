; hotstrings/engine/dynamic/typography/typography.ahk

; ==============================================================================
; MODULE: Typography While Typing (Windows port)
; DESCRIPTION:
; The rules of design page typography.md: given the text before the caret and the
; character just typed, the edit that makes them typographic. A port of
; common/hotstrings/engine/dynamic/typography/init.lua, held to it by
; common/tests/corpus/hotstrings/typography.cases.json.
;
; FEATURES & RATIONALE:
; 1. Pure: no I/O and no logging. The data is the parsed
;    common/hotstrings/data/typography.json, the settings are the caller's.
; 2. A character outside the few the rules concern costs one lookup.
; 3. A sign converted from a typed space stays provisional: the next character
;    confirms it or gives the typed text back.
; 4. Typography_Hold keeps the text a buffer reset forgets while the caret stays
;    where it is (a pause in typing), so a quote still finds its opening one.
; ==============================================================================

#Requires AutoHotkey v2.0

; How many characters before a restored place identify it.
global TYPOGRAPHY_PLACE_CHARS := 32
global TYPOGRAPHY_LINE_BREAKS := "`n`r"
; From here on, scripts whose words no space separates, and their punctuation.
global TYPOGRAPHY_FIRST_WIDE := 0x3000






; ====================================
; ====================================
; ======= 1/ Engine and memory =======
; ====================================
; ====================================

/**
 * Creates the rules with their memory of the current text.
 * @param {Map} Data The parsed typography.json.
 * @param {Object} Settings Language, Apostrophe, Quotes, Spaces, Ellipsis, Dashes (hotstrings.typography).
 * @returns {Object} The engine the other functions take.
 */
Typography_New(Data, Settings) {
	if !(Data is Map) || !Data.Has("languages") || !Data.Has("code")
		throw Error("Typography: malformed data.")
	if !Data["languages"].Has(Settings.Language)
		throw Error("Typography: unknown language " . Settings.Language . ".")
	Concerned := Map()
	Profile := Data["languages"][Settings.Language]
	for Char in StrSplit("'" . '" ?!:;.{}`n`r' . Profile["quote_open"] . Profile["quote_close"] . Data["no_break"])
		Concerned[Char] := Char
	Engine := { Data: Data, Code: Data["code"], Settings: Settings,
		Profile: Profile, Concerned: Concerned, Limit: Data["context_chars"] }
	_Typography_QuoteSides(Engine)
	Typography_Forget(Engine)
	return Engine
}

; What a quote can follow, once the quotes of the language stand on their own
; side: “ opens in English and closes in German. A mark that does both closes.
_Typography_QuoteSides(Engine) {
	Profile := Engine.Profile
	Closers := Profile["quote_close"] . Profile["inner_close"]
	Openers := Profile["quote_open"] . Profile["inner_open"]
	Engine.BeforeOpening := _Typography_Without(Engine.Data["before_opening"] . Openers, Closers)
	Engine.BeforeClosing := _Typography_Without(Engine.Data["before_closing"], Openers) . Closers
}

; The characters of a set that another does not hold.
_Typography_Without(Set, Others) {
	Rest := ""
	loop parse Set
		if !InStr(Others, A_LoopField)
			Rest .= A_LoopField
	return Rest
}

/**
 * Forgets everything: the caret went elsewhere.
 * @param {Object} Engine
 */
Typography_Forget(Engine) {
	Engine.Held := ""
	Engine.HeldIsFresh := false
	Engine.Provisional := 0
	Engine.Last := 0
	Engine.Kept := 0
	Engine.SpacedQuote := false
	Engine.QuoteOpen := Engine.QuoteOpenOnLine := false
	Engine.Braces := 0
}

/**
 * Keeps the text a buffer reset is about to forget although the caret does not move.
 * @param {Object} Engine
 * @param {String} Buffer The buffer before the reset.
 */
Typography_Hold(Engine, Buffer) {
	; The first hold after an edit: what an undo of that edit returns to.
	if IsObject(Engine.Last) && !Engine.Last.HasOwnProp("HeldBefore")
		Engine.Last.HeldBefore := Engine.Held
	Engine.Held := SubStr(Engine.Held . Buffer, -Engine.Limit)
	Engine.HeldIsFresh := true
}

/**
 * Takes away from the kept text what is no longer before the caret, or is in the
 * buffer again.
 * @param {Object} Engine
 * @param {Integer} Count How many characters.
 */
Typography_Erased(Engine, Count) {
	Engine.Held := SubStr(Engine.Held, 1, Max(0, StrLen(Engine.Held) - Count))
}

/**
 * Follows a Backspace that erased one character before the caret.
 * @param {Object} Engine
 * @param {String} Char The character the driver took from its own text, "" when that
 *   text was already empty and the kept one ends on screen.
 * @param {Boolean} LeftEmpty Whether that emptied the driver's text: the caret is
 *   back where the kept text ends, which still precedes it.
 */
Typography_Backspaced(Engine, Char, LeftEmpty := false) {
	if Char != "" && LeftEmpty
		Engine.HeldIsFresh := true
	Engine.Provisional := 0, Engine.Last := 0
	if Char == "" {
		Char := SubStr(Engine.Held, -1)
		Typography_Erased(Engine, 1)
	}
	if Char == Engine.Profile["quote_open"] && Char !== Engine.Profile["quote_close"]
		Engine.QuoteOpen := Engine.QuoteOpenOnLine := false
}

/**
 * Records that Backspace just undid an edit: its place is left alone.
 * @param {Object} Engine
 * @param {String} Erase The text given back, the edit's Erase.
 */
Typography_Undone(Engine, Erase) {
	Last := Engine.Last, Engine.Last := 0
	if !IsObject(Last) || Last.Erase !== Erase
		return
	Engine.Kept := Last
	; The text before the edit is back too: what was kept of it, and the quotation the
	; edit opened or closed, are undone.
	if Last.HasOwnProp("HeldBefore")
		Engine.Held := Last.HeldBefore
	Engine.QuoteOpen := Last.QuoteOpen, Engine.QuoteOpenOnLine := Last.QuoteOpenOnLine
}

/**
 * Answers one typed character.
 * @param {Object} Engine
 * @param {String} Char What the key typed.
 * @param {String} Before The buffer before it.
 * @param {Boolean} StartKnown Whether that buffer begins at a word start.
 * @returns {Object|String} "" or { Kind, Erase, Insert, Undoable }: Erase ends with
 *   the typed character; Backspace must not undo an edit that is not Undoable.
 */
Typography_Typed(Engine, Char, Before, StartKnown) {
	if Before == "" {
		if !Engine.HeldIsFresh && Engine.Held != ""
			Typography_Forget(Engine)
		Engine.HeldIsFresh := false
	}
	Engine.Last := 0
	; A closing mark typed by hand ends the quotation too, though no quote rule wrote
	; it. Where one mark both opens and closes, only the rules can tell.
	if Char == Engine.Profile["quote_close"] && Engine.Profile["quote_close"] !== Engine.Profile["quote_open"]
		Engine.QuoteOpen := Engine.QuoteOpenOnLine := false
	if !IsObject(Engine.Provisional) && !Engine.Concerned.Has(Char)
		return
	; What a reset forgot, then the buffer, until the buffer alone fills the context.
	Text := StrLen(Before) < Engine.Limit ? Engine.Held . Before : Before
	QuoteOpen := Engine.QuoteOpen, QuoteOpenOnLine := Engine.QuoteOpenOnLine
	Correction := _Typography_Settle(Engine, Char, Text)
	if !IsObject(Correction)
		Correction := _Typography_Convert(Engine, Char, Text, StartKnown)
	if !IsObject(Correction) || !Correction.Undoable
		return Correction
	Full := Text . Char
	Remaining := SubStr(Full, 1, StrLen(Full) - StrLen(Correction.Erase))
	if _Typography_IsKept(Engine, Full, StrLen(Remaining)) {
		Engine.Provisional := 0
		return
	}
	; After a pause the edit may reach into the held text: the buffer that
	; follows it then holds that part.
	if StrLen(Correction.Erase) > StrLen(Before) + StrLen(Char)
		Engine.Held := Remaining
	Engine.Last := { Before: SubStr(Remaining, -TYPOGRAPHY_PLACE_CHARS), Erase: Correction.Erase,
		IsWhole: StrLen(Remaining) < TYPOGRAPHY_PLACE_CHARS, QuoteOpen: QuoteOpen, QuoteOpenOnLine: QuoteOpenOnLine }
	return Correction
}

; Whether an edit starting after Start characters touches the place an undo restored.
_Typography_IsKept(Engine, Full, Start) {
	Kept := Engine.Kept
	if !IsObject(Kept)
		return false
	Found := InStr(Full, Kept.Before . Kept.Erase, true, -1)
	; A shorter beginning is the whole text before the place.
	if !Found || (Kept.IsWhole && Found > 1)
		return false
	PlaceStart := Found - 1 + StrLen(Kept.Before)
	return Start < PlaceStart + StrLen(Kept.Erase)
}





; ====================================
; ====================================
; ======= 2/ Characters and words ====
; ====================================
; ====================================

_Typography_In(Set, Char) {
	return Char != "" && InStr(Set, Char) > 0
}

; The character Offset places before the end of a text, "" before its start.
_Typography_CharAt(Text, Offset := 0) {
	Position := StrLen(Text) - Offset
	return Position < 1 ? "" : SubStr(Text, Position, 1)
}

_Typography_IsDigit(Char) {
	return Ord(Char) >= 0x30 && Ord(Char) <= 0x39
}

_Typography_IsLetter(Engine, Char) {
	Code := Ord(Char)
	for Range in Engine.Data["letters"]
		if Code >= Range[1] && Code <= Range[2]
			return true
	return false
}

_Typography_EndsName(Engine, Char) {
	return _Typography_IsLetter(Engine, Char) || _Typography_IsDigit(Char) || Char == "_"
}

_Typography_LettersBefore(Engine, Text) {
	Start := StrLen(Text) + 1
	while _Typography_IsLetter(Engine, SubStr(Text, Start - 1, 1))
		Start -= 1
	return SubStr(Text, Start)
}

; The characters since the last space, no-break ones included.
_Typography_WordBefore(Engine, Text) {
	Separators := " `t" . TYPOGRAPHY_LINE_BREAKS . Engine.Data["no_break"]
	Start := StrLen(Text) + 1
	while Start > 1 && !InStr(Separators, SubStr(Text, Start - 1, 1))
		Start -= 1
	return SubStr(Text, Start)
}

; Whether a word is a path, an address, a file name or an identifier.
_Typography_IsCodeWord(Engine, Word) {
	Length := StrLen(Word)
	loop Length {
		Char := SubStr(Word, A_Index, 1)
		if _Typography_In(Engine.Code["word_chars"], Char)
			return true
		AfterName := _Typography_EndsName(Engine, SubStr(Word, A_Index - 1, 1))
		if Char == "(" && AfterName
			return true
		if Char == "." && AfterName && _Typography_EndsName(Engine, SubStr(Word, A_Index + 1, 1))
			return true
	}
	return false
}

; How many characters precede the line that ends the text.
_Typography_LineOffset(Text) {
	Start := StrLen(Text)
	while Start > 0 && !_Typography_In(TYPOGRAPHY_LINE_BREAKS, SubStr(Text, Start, 1))
		Start -= 1
	return Start
}

; Whether the text reached the length where its beginning is no longer seen.
_Typography_IsTruncated(Engine, Text) {
	return StrLen(Text) >= Engine.Limit
}

; Whether a quotation or a leading apostrophe can start after Prev.
_Typography_OpensWord(Engine, Prev, StartKnown) {
	if Prev == ""
		return StartKnown
	return _Typography_In(" `t" . TYPOGRAPHY_LINE_BREAKS . Engine.Data["no_break"] . Engine.BeforeOpening, Prev)
}

; Whether a quote right after Prev closes; left alone there, it is an inch mark.
_Typography_ClosesAfter(Engine, Prev) {
	return _Typography_IsLetter(Engine, Prev) || _Typography_IsDigit(Prev)
		|| _Typography_In(Engine.BeforeClosing, Prev)
}





; ====================================
; ====================================
; ======= 3/ Code ====================
; ====================================
; ====================================

; The quotes still open before the caret. Straight: inside a "…" left straight;
; StraightOnLine: the line holds one (an inch mark does not count).
_Typography_OpenQuotes(Engine, Text) {
	Profile := Engine.Profile
	; The opening quote may lie before what a long text still shows.
	Outer := _Typography_IsTruncated(Engine, Text) && Engine.QuoteOpen
	OuterOnLine := Outer && Engine.QuoteOpenOnLine
	Inner := 0, Straight := false, StraightOnLine := false, Prev := ""
	loop parse Text {
		Char := A_LoopField
		if _Typography_In(TYPOGRAPHY_LINE_BREAKS, Char)
			OuterOnLine := false, Inner := 0, Straight := false, StraightOnLine := false
		else if Char == Profile["quote_open"] || Char == Profile["quote_close"]
			Outer := OuterOnLine := Char == Profile["quote_open"]
				&& (Char != Profile["quote_close"] || _Typography_OpensWord(Engine, Prev, true))
		else if Char == Profile["inner_open"]
			Inner += 1
		else if Char == Profile["inner_close"]
			Inner := Max(0, Inner - 1)
		else if Char == '"' && (Straight || !_Typography_ClosesAfter(Engine, Prev))
			Straight := !Straight, StraightOnLine := true
		Prev := Char
	}
	return { Outer: Outer, OuterOnLine: OuterOnLine, Inner: Inner, Straight: Straight, StraightOnLine: StraightOnLine }
}

; The « { » still open, for a text that ends with a brace or is short; a smiley's
; is not one.
_Typography_OpenBraces(Engine, Text) {
	if _Typography_IsTruncated(Engine, Text)
		return Max(0, Engine.Braces + (_Typography_CharAt(Text) == "{" ? 1 : -1))
	Open := 0, Prev := ""
	loop parse Text {
		if Prev != ":" && Prev != ";" {
			if A_LoopField == "{"
				Open += 1
			else if A_LoopField == "}"
				Open := Max(0, Open - 1)
		}
		Prev := A_LoopField
	}
	return Open
}

; Whether the caret is in code: braces, a fence, a marked line or a formula.
_Typography_IsCode(Engine, Text, StartKnown) {
	if (_Typography_IsTruncated(Engine, Text) ? Engine.Braces : _Typography_OpenBraces(Engine, Text)) > 0
		return true
	Fence := Chr(0x60) . Chr(0x60) . Chr(0x60)
	StrReplace(Text, Fence, Fence, , &Fences)
	if Mod(Fences, 2) == 1
		return true
	if Engine.Settings.Quotes && _Typography_OpenQuotes(Engine, Text).Straight
		return true
	Offset := _Typography_LineOffset(Text)
	Line := SubStr(Text, Offset + 1)
	if (Offset > 0 || StartKnown) && SubStr(LTrim(Line, " `t"), 1, 1) == "="
		return true
	for Marker in Engine.Code["line_markers"]
		if InStr(Line, Marker)
			return true
	return _Typography_IsInCall(Engine, Line)
}

; Whether the line ends inside the parentheses of a call, « name(… ».
_Typography_IsInCall(Engine, Line) {
	Calls := [], Prev := ""
	loop parse Line {
		if A_LoopField == "("
			Calls.Push(_Typography_EndsName(Engine, Prev))
		else if A_LoopField == ")" && Calls.Length
			Calls.Pop()
		Prev := A_LoopField
	}
	for IsCall in Calls
		if IsCall
			return true
	return false
}

; Whether the text ends with the prefix of a string literal (« f », « rb »).
_Typography_IsStringPrefix(Engine, Text) {
	Word := _Typography_LettersBefore(Engine, Text)
	if _Typography_CharAt(Text, StrLen(Word)) == Engine.Data["apostrophe"]
		return false
	for Prefix in Engine.Code["string_prefixes"]
		if StrLower(Word) == Prefix
			return true
	return false
}

; Whether an apostrophe at the end of Text closes a '…' that was left straight.
_Typography_ClosesStraightQuote(Engine, Text) {
	Open := false
	Position := _Typography_LineOffset(Text)
	while Position := InStr(Text, "'", , Position + 1) {
		Prev := SubStr(Text, Position - 1, 1)
		if Open
			Open := false
		else if _Typography_IsLetter(Engine, Prev)
			Open := _Typography_IsStringPrefix(Engine, SubStr(Text, 1, Position - 1))
		else
			Open := !_Typography_IsDigit(Prev)
	}
	if !Open
		return false
	; « 'tain, j' »: one letter after a space is an elision, not the end of a quotation.
	return _Typography_CharAt(Text, 1) != " "
}





; ====================================
; ====================================
; ======= 4/ Rules ===================
; ====================================
; ====================================

_Typography_Edit(Kind, Erase, Insert, Undoable := true) {
	return { Kind: Kind, Erase: Erase, Insert: Insert, Undoable: Undoable }
}

; Confirms, completes or takes back the provisional conversion.
_Typography_Settle(Engine, Char, Text) {
	Held := Engine.Provisional
	if !IsObject(Held)
		return
	Engine.Provisional := 0
	if SubStr(Text, -StrLen(Held.Tail)) !== Held.Tail
		return
	Code := Engine.Code
	IsLetter := _Typography_IsLetter(Engine, Char)
	switch Held.Kind {
		case "leading":
			Mark := _Typography_IsDigit(Char) ? Engine.Data["apostrophe"]
				: IsLetter ? Engine.Profile["leading_apostrophe"] : ""
			if Mark != ""
				return _Typography_Edit("apostrophe", Held.Tail . Char, Mark . Char)
			return
		case "quote":
			; « "" » is no quotation.
			Refuted := Char == '"'
			if Refuted
				Engine.QuoteOpen := Engine.QuoteOpenOnLine := false
		case "closing":
			; In Hebrew, a letter shows that the mark stood inside a word.
			Refuted := IsLetter
			if Refuted
				Engine.QuoteOpen := Engine.QuoteOpenOnLine := true
		case "apostrophe":
			Refuted := _Typography_In(Code["after_apostrophe"], Char)
		case "ellipsis":
			Refuted := _Typography_In(Code["after_ellipsis"], Char)
				|| (_Typography_IsDigit(Held.Detail) && _Typography_IsDigit(Char))
				|| (_Typography_In(Code["spread_openers"], Held.Detail) && IsLetter)
		default:
			if _Typography_In(" `t" . TYPOGRAPHY_LINE_BREAKS . Engine.Data["no_break"], Char)
				return
			if _Typography_In(Engine.Data["after_sign"][Held.Detail], Char) {
				Engine.Provisional := { Kind: Held.Kind, Tail: Held.Tail . Char, Original: Held.Original . Char,
					Detail: Held.Detail }
				return
			}
			Refuted := true
	}
	if Refuted
		return _Typography_Edit("restore", Held.Tail . Char, Held.Original . Char, false)
}

; The rule of the typed character.
_Typography_Convert(Engine, Char, Text, StartKnown) {
	if _Typography_In(TYPOGRAPHY_LINE_BREAKS, Char) {
		Engine.QuoteOpenOnLine := false
		return
	}
	if Char == "{" || Char == "}" {
		Engine.Braces := _Typography_OpenBraces(Engine, Text . Char)
		return
	}
	On := Engine.Settings, Profile := Engine.Profile, Correction := 0
	if Char == "'" {
		if On.Apostrophe
			Correction := _Typography_Apostrophe(Engine, Text, StartKnown)
	} else if Char == '"' {
		if On.Quotes
			Correction := _Typography_Quote(Engine, Text, StartKnown)
	} else if Char == " " {
		Correction := _Typography_Space(Engine, Text, StartKnown)
	} else if _Typography_In(Engine.Data["no_break"], Char) {
		Correction := _Typography_AfterQuote(Engine, Text, Char)
	} else if Char == "." {
		if On.Ellipsis
			Correction := _Typography_Dots(Engine, Text)
	} else if On.Spaces && _Typography_In(Engine.Data["signs"], Char) {
		Correction := _Typography_Sign(Engine, Text, Char)
	} else if On.Spaces && Profile["quote_space"] != "" {
		if Char == Profile["quote_open"]
			Correction := _Typography_Edit("spaces", Char, Char . Profile["quote_space"])
		else if Char == Profile["quote_close"]
			Correction := _Typography_BeforeQuote(Engine, Text, Char)
	}
	if !IsObject(Correction)
		return
	if _Typography_IsCode(Engine, Text, StartKnown) {
		Engine.Provisional := 0
		return
	}
	if Correction.Kind == "quotes"
		_Typography_NoteQuote(Engine, Correction.Insert)
	return Correction
}

; Remembers whether a quotation is open, for a text longer than the context.
_Typography_NoteQuote(Engine, Insert) {
	Profile := Engine.Profile
	; The two marks may be the same one: only an opening one awaits what follows.
	Held := Engine.Provisional
	if IsObject(Held) && Held.Kind == "quote"
		Engine.QuoteOpen := Engine.QuoteOpenOnLine := true
	else if Insert == Profile["quote_space"] . Profile["quote_close"]
		Engine.QuoteOpen := Engine.QuoteOpenOnLine := false
	else
		return
	Engine.SpacedQuote := false
}

; « ' »: an apostrophe after a letter, provisional at a word start.
_Typography_Apostrophe(Engine, Text, StartKnown) {
	Prev := _Typography_CharAt(Text)
	if _Typography_OpensWord(Engine, Prev, StartKnown) || Prev == "[" {
		Engine.Provisional := { Kind: "leading", Tail: "'" }
		return
	}
	if !_Typography_IsLetter(Engine, Prev) || _Typography_IsStringPrefix(Engine, Text)
			|| _Typography_IsCodeWord(Engine, _Typography_WordBefore(Engine, Text))
			|| _Typography_ClosesStraightQuote(Engine, Text)
		return
	Mark := Engine.Data["apostrophe"]
	Engine.Provisional := { Kind: "apostrophe", Tail: Mark, Original: "'" }
	return _Typography_Edit("apostrophe", "'", Mark)
}

; « " »: opens or closes according to what precedes it.
_Typography_Quote(Engine, Text, StartKnown) {
	Profile := Engine.Profile
	Prev := _Typography_CharAt(Text), Earlier := _Typography_CharAt(Text, 1)
	Open := _Typography_OpenQuotes(Engine, Text)
	if Open.StraightOnLine
		return
	OpensGlued := Profile["glued_quotes"] && !Open.Outer && Ord(Prev) >= TYPOGRAPHY_FIRST_WIDE
	if OpensGlued || _Typography_OpensWord(Engine, Prev, StartKnown) {
		; « -m "message" »: the value of a command's option. A shell takes any
		; number of spaces between the two.
		if Prev == " " && RegExMatch(_Typography_WordBefore(Engine, RTrim(Text, " ")), "^-+[A-Za-z]")
			return
		; The user puts spaces inside the quotes: this one closes. A quotation
		; opened in an earlier paragraph closes only where a sentence ends.
		if Prev == " " && Engine.SpacedQuote && (Open.OuterOnLine
				|| (Open.Outer && _Typography_In(Engine.Data["sentence_ends"], Earlier)))
			return _Typography_ClosingQuote(Engine, ' "')
		if Open.OuterOnLine && Profile["inner_open"] != "" {
			if Open.Inner == 0
				return _Typography_Edit("quotes", '"', Profile["inner_open"])
			return
		}
		Insert := Profile["quote_open"] . Profile["quote_space"]
		Engine.Provisional := { Kind: "quote", Tail: Insert, Original: '"' }
		return _Typography_Edit("quotes", '"', Insert)
	}
	; « 'word'" »: single quotes left straight end inside the quotation.
	if !_Typography_ClosesAfter(Engine, Prev) && !(Prev == "'" && Open.OuterOnLine)
		return
	if Open.Inner > 0
		return _Typography_Edit("quotes", '"', Profile["inner_close"])
	if Open.Outer
		return _Typography_ClosingQuote(Engine, '"')
}

; The quote that closes the quotation; Erase is what the user typed for it.
_Typography_ClosingQuote(Engine, Erase) {
	Insert := Engine.Profile["quote_space"] . Engine.Profile["quote_close"]
	if Engine.Profile["quote_in_word"]
		Engine.Provisional := { Kind: "closing", Tail: Insert, Original: Erase }
	return _Typography_Edit("quotes", Erase, Insert)
}

; A space of any kind after « « » and its own space: the user's habit, not doubled.
_Typography_AfterQuote(Engine, Text, Typed) {
	Prev := _Typography_CharAt(Text)
	if Engine.Profile["quote_space"] == "" || !(Engine.Settings.Spaces || Engine.Settings.Quotes)
		return
	if !_Typography_In(Engine.Data["no_break"], Prev) || _Typography_CharAt(Text, 1) != Engine.Profile["quote_open"]
		return
	if Typed == " "
		Engine.SpacedQuote := true
	return _Typography_Edit("spaces", Prev . Typed, Prev)
}

; A space: doubled after an opening quote, or what settles a glued sign or a dash.
_Typography_Space(Engine, Text, StartKnown) {
	Prev := _Typography_CharAt(Text)
	if Prev == "-" {
		if Engine.Settings.Dashes && _Typography_IsDash(Text, StartKnown)
			return _Typography_Edit("dashes", "-- ", Engine.Profile["dash"] . " ")
		return
	}
	if _Typography_In(Engine.Data["no_break"], Prev)
		return _Typography_AfterQuote(Engine, Text, " ")
	if !Engine.Settings.Spaces || !_Typography_In(Engine.Data["signs"], Prev)
		return
	; « étape 1: »: the no-break space a glued sign still lacks once its space confirms it.
	Space := Engine.Profile["sign_spaces"].Get(Prev, "")
	if Space == "" || !_Typography_TakesGluedSign(Engine, SubStr(Text, 1, -1), Prev)
		return
	return _Typography_Edit("spaces", Prev . " ", Space . Prev . " ")
}

; Whether the text ends with « -- » standing between spaces or at a line start.
_Typography_IsDash(Text, StartKnown) {
	if SubStr(Text, -2) != "--"
		return false
	Prev := _Typography_CharAt(Text, 2)
	return Prev == "" ? StartKnown : _Typography_In(" " . TYPOGRAPHY_LINE_BREAKS, Prev)
}

; Whether Sign typed right after the text is punctuation of a prose word.
_Typography_TakesGluedSign(Engine, Text, Sign) {
	Prev := _Typography_CharAt(Text)
	if !_Typography_IsLetter(Engine, Prev) && !_Typography_IsDigit(Prev)
			&& !_Typography_In(Engine.Data["before_glued_sign"], Prev)
		return false
	Word := _Typography_WordBefore(Engine, Text)
	if _Typography_IsCodeWord(Engine, Word)
		return false
	if Sign != ":"
		return true
	; A drive letter, an emoji code or an address, a URL scheme.
	if RegExMatch(Word, "^[A-Za-z]$") || InStr(Word, ":")
		return false
	for Scheme in Engine.Code["url_schemes"]
		if StrLower(Word) == Scheme
			return false
	return true
}

; A sign: the typed space before it becomes the no-break one, or it gets its own.
_Typography_Sign(Engine, Text, Sign) {
	Space := Engine.Profile["sign_spaces"].Get(Sign, "")
	if Space == ""
		return
	if _Typography_CharAt(Text) == " " {
		Prev := _Typography_CharAt(Text, 1)
		if !_Typography_IsLetter(Engine, Prev) && !_Typography_IsDigit(Prev)
				&& !_Typography_In(Engine.Data["before_spaced_sign"], Prev)
			return
		Typed := " " . Sign
	} else {
		if !_Typography_TakesGluedSign(Engine, Text, Sign)
			return
		; « 12:30 »: a number takes its space only once a space follows the colon.
		if Sign == ":" && RegExMatch(_Typography_WordBefore(Engine, Text), "^[0-9]+$")
			return
		Typed := Sign
	}
	Engine.Provisional := { Kind: "sign", Tail: Space . Sign, Original: Typed, Detail: Sign }
	return _Typography_Edit("spaces", Typed, Space . Sign)
}

; « » »: the no-break space before it.
_Typography_BeforeQuote(Engine, Text, Char) {
	Prev := _Typography_CharAt(Text)
	Insert := Engine.Profile["quote_space"] . Char
	if Prev == " "
		return _Typography_Edit("spaces", " " . Char, Insert)
	if Prev == "" || _Typography_In(Engine.Data["no_break"] . TYPOGRAPHY_LINE_BREAKS, Prev)
		return
	return _Typography_Edit("spaces", Char, Insert)
}

; The third dot of « ... ».
_Typography_Dots(Engine, Text) {
	if SubStr(Text, -2) != ".."
		return
	Prev := _Typography_CharAt(Text, 2)
	Word := _Typography_WordBefore(Engine, SubStr(Text, 1, -2))
	if SubStr(Word, 1, 1) == "["
		Word := SubStr(Word, 2)
	if Prev == "." || _Typography_IsCodeWord(Engine, Word)
		return
	; « [...a, ...b] »: what a comma separates counts as following it.
	IsAfterComma := Prev == " " && _Typography_CharAt(Text, 3) == ","
	Mark := Engine.Data["ellipsis"]
	Engine.Provisional := { Kind: "ellipsis", Tail: Mark, Original: "...", Detail: IsAfterComma ? "," : Prev }
	return _Typography_Edit("ellipsis", "...", Mark)
}
