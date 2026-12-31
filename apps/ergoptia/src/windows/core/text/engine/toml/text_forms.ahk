; core/text/engine/toml/text_forms.ahk

; ==============================================================================
; MODULE: TOML Text Forms Of A Hotstring File
; DESCRIPTION:
; The readers of hotstrings scan a file line by line and know one form of text,
; "…". A file written by hand may hold the three others TOML allows: '…',
; """…""" and '''…'''. This module gives those readers the same file with every
; text in that one form, so no reader needs a grammar of its own. A list of texts
; (the alternatives of an entry) may also take several lines: it becomes one.
;
; FEATURES & RATIONALE:
; 1. The shipped catalogues hold only "…" and are read at start: a test of the
;    whole text answers for them, and nothing is scanned.
; 2. A text on several lines leaves blank lines behind it, so a line keeps the
;    number it has in the file (the personal editor addresses rows by it).
; 3. The rewritten text is never written back: a writer starts from the file's
;    own content (ReadTomlFile).
; 4. Most text functions of AutoHotkey stop at a NUL, which only a damaged file
;    holds: its line is left blank, and those after it are read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ File content =======
; ===============================
; ===============================

/**
 * The content of a hotstring file for a reader of its lines.
 * @param {String} FilePath The file.
 * @param {Object} ReadOwner The admission of a derived cache (ReadTomlFile), or 0.
 * @returns {String} The content, its texts all one-line basic strings.
 */
HotstringsFileText(FilePath, ReadOwner := 0) {
	return TOML_OneLineTexts(ReadTomlFile(FilePath, ReadOwner))
}

/**
 * The same content for a reader that registers, previews or counts the hotstrings:
 * the damaged lines of a file of the user's own are left blank, and told.
 * @param {String} FilePath The file.
 * @param {Object} ReadOwner The admission of a derived cache (ReadTomlFile), or 0.
 * @returns {String}
 */
HotstringsReadableText(FilePath, ReadOwner := 0) {
	return TOML_OneLineTexts(HotstringReadableSource.TextOf(FilePath, ReadTomlFile(FilePath, ReadOwner)))
}

/**
 * Leaves blank the lines a NUL damages; one in a comment only takes that comment.
 * @param {String} Content The file's text.
 * @param {Array} Numbers Set to the numbers of the lines left blank.
 * @returns {String} The text without a NUL, its other lines in their place; Content
 *   itself when it holds none.
 */
TOML_LinesWithoutNul(Content, &Numbers?) {
	; Stands for the NUL where a function would stop at it. TOML refuses it as well.
	static STAND_IN := Chr(1)
	Numbers := []
	Clean := RegExReplace(Content, "\x00", STAND_IN, &Found) ; system-api: the one text function here that reads past a NUL
	if !Found
		return Content
	Text := "", Position := 0, LineNumber := 1
	loop parse Clean, "`r`n" {
		Kept := InStr(A_LoopField, STAND_IN) ? TOML_StripInlineComment(A_LoopField) : A_LoopField
		if InStr(Kept, STAND_IN)
			Kept := "", Numbers.Push(LineNumber)
		Position += StrLen(A_LoopField) + 1
		Text .= Kept . SubStr(Clean, Position, 1)
		; A return and the line feed after it end one line.
		LineNumber += SubStr(Clean, Position, 2) != "`r`n"
	}
	return Text
}

/**
 * Rewrites the literal and triple-quoted texts of a TOML text as one-line basic
 * strings, line by line. A header, a comment, and a line whose texts never close
 * stay as written.
 * @param {String} Content The file's text.
 * @returns {String} The same text when it holds no such form and no NUL.
 */
TOML_OneLineTexts(Content) {
	; The newest rewritten files: a load reads each of its sections apart.
	static MEMO_ENTRIES := 4
	static Memo := []
	Content := TOML_LinesWithoutNul(Content)
	; An apostrophe opens a text only at the start of a value or a key; those
	; inside words, which French texts are full of, do not.
	if !InStr(Content, '"' . '""', true) && !InStr(Content, "alternatives", true) && !RegExMatch(Content, "(?<![^ \t\r\n=,\[{])'")
		return Content
	for Entry in Memo
		if Entry.Source == Content
			return Entry.Text
	Text := _TOML_RewriteTexts(Content)
	Memo.Push({ Source: Content, Text: Text })
	if Memo.Length > MEMO_ENTRIES
		Memo.RemoveAt(1)
	return Text
}





; ============================
; ============================
; ======= 2/ Rewriting =======
; ============================
; ============================

; Rewrites every record of a text that holds one of the other forms.
_TOML_RewriteTexts(Content) {
	Source := StrReplace(StrReplace(Content, "`r`n", "`n"), "`r", "`n")
	Result := "", Position := 1, Length := StrLen(Source)
	while Position <= Length {
		LineEnd := InStr(Source, "`n", true, Position) || Length
		Line := SubStr(Source, Position, LineEnd - Position + 1)
		Next := LineEnd + 1
		; A section name may hold any quote ([[Équipe d'été]]).
		if !RegExMatch(Line, "^[ \t]*[\[#]") && RegExMatch(Line, '\x27|"{3}|alternatives')
			&& _TOML_RewriteRecord(Source, Position, &Record, &RecordEnd)
			Line := Record, Next := RecordEnd
		Result .= Line
		Position := Next
	}
	return Result
}

/**
 * Rewrites the record that starts at a line.
 * @param {String} Source The text, its lines ended by line feeds.
 * @param {Integer} Position The start of the line.
 * @param {String} Record Set to the rewritten record, blank lines included.
 * @param {Integer} Next Set to the position after the record.
 * @returns {Boolean} False when one of its texts or lists never closes: the caller keeps
 *   the line as written, and reads the next one apart.
 */
_TOML_RewriteRecord(Source, Position, &Record, &Next) {
	Record := "", BlankLines := "", InValue := false, Lists := 0
	loop {
		Stop := RegExMatch(Source, '["\x27#=\n\[\]]', , Position), Kept := Stop
		if !Stop || SubStr(Source, Stop, 1) == "#" {
			Stop := InStr(Source, "`n", true, Stop || Position) || StrLen(Source) + 1
			; A comment inside a list would hide what follows it on the one line.
			Kept := Lists ? Kept : Stop
		}
		Record .= SubStr(Source, Position, Kept - Position)
		Char := SubStr(Source, Stop, 1)
		Position := Stop + 1
		if Char == "`n" && Lists {
			Record .= " ", BlankLines .= "`n"
			continue
		}
		if Char == "`n" || Char == "" {
			if Lists
				return false
			Next := Position
			Record .= Char . BlankLines
			return true
		}
		if Char == "[" || Char == "]" {
			if InValue
				Lists := Max(0, Lists + (Char == "[" ? 1 : -1))
			Record .= Char
			continue
		}
		; A list of texts holds no assignment: this one was never closed.
		if Char == "=" && Lists
			return false
		if Char == "=" || (Char == "'" && !_TOML_IsLiteralStart(Source, Stop)) {
			InValue := InValue || Char == "="
			Record .= Char
			continue
		}
		Token := _TOML_TextToken(Source, Stop)
		if Token == "" || !_TOML_AsBasicText(Token, InValue, &Basic)
			return false
		Record .= Basic
		StrReplace(Token, "`n", "", , &Breaks)
		loop Breaks
			BlankLines .= "`n"
		Position := Stop + StrLen(Token)
	}
}

; Spells one text token as a one-line basic string; false when it is no valid text.
_TOML_AsBasicText(Token, InValue, &Basic) {
	Basic := Token
	Triple := RegExMatch(Token, '^(?:"{3}|\x27{3})')
	; TOML has no key on several lines.
	if Triple && !InValue
		return false
	if !Triple && SubStr(Token, 1, 1) == '"'
		return true
	try Basic := '"' . TOML_EscapeBasicStringContents(Triple ? _TOML_DocumentMultilineBody(Token)
		: SubStr(Token, 2, StrLen(Token) - 2)) . '"'
	catch ValueError
		return false
	return true
}

; The whole text token that opens at Position, quotes included; "" when it never closes.
_TOML_TextToken(Source, Position) {
	static Patterns := ['sA)"{3}(?:[^"\\]++|\\.|"(?!"{2}))*+"{3,5}', "sA)'''(?:[^']++|'(?!''))*+'{3,5}",
		'A)"(?!"{2})(?:[^"\\\n]++|\\[^\n])*+"', "A)'(?!'')[^'\n]*+'"]
	for Pattern in Patterns
		if RegExMatch(Source, Pattern, &Token, Position)
			return Token[0]
	return ""
}
