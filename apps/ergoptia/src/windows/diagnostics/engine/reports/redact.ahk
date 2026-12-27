; diagnostics/engine/reports/redact.ahk

; ==============================================================================
; MODULE: Diagnostics Redaction
; DESCRIPTION:
; AHK port of _shared/diagnostics/engine/reports/redact.lua: removes what must not leave
; the machine from diagnostic text before it is copied, saved or sent to a
; GitHub issue — token-like secrets (URL credentials included), the home folder,
; the account name, other accounts' profile folders, the folder and file names
; under the configuration directory and e-mail addresses. The
; rules are data in _shared/diagnostics/data/redaction.json and both ports
; replay _shared/tests/corpus/diagnostics/redaction_vectors.json.
;
; FEATURES & RATIONALE:
; 1. Secrets first, so a token that happens to contain the account name is
;    removed whole rather than half-rewritten.
; 2. The home folder in both slash styles, case-insensitively when the caller
;    says paths compare so (Windows), and only as a whole path.
; 3. The account name only as a whole word of a minimum length: a one-letter
;    account name replaced everywhere would shred the report.
; 4. Case folding is ASCII-only, as in the Lua port, so the two agree.
; 5. Folder and file names chosen by the user are masked whole, spaces and
;    non-ASCII letters included; under the configuration directory only the
;    names the product ships stay.
; 6. A provider may repeat the secret of a request in its refusal: Redact_MaskSent
;    removes the secrets that request sent, whole or in pieces, and keeps the rest
;    of the sentence (mask_sent of the Lua port, sent_secret_vectors.json).
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Character Classes =======
; ====================================
; ====================================

; True when the character at Index exists and belongs to the named class.
; @param Text {String}
; @param Index {Integer} 1-based position.
; @param Class {String} "alnum", "word", "word_dash", "jwt", "path", "bearer",
;   "space", "quote", "separator", "value_stop", "email_local", "email_domain",
;   "url_authority_stop" (what cannot be in the part of a URL that holds the
;   credential and the host), "at", "letter", "name" (a character of a folder or file
;   name chosen by a person: the path characters plus every non-ASCII one, the
;   ellipsis a log appends to a shortened path excepted), "name_end" (what can
;   follow a complete name: a path separator, a quote, a line break),
;   "name_end_line" (a separator or a line break), "line_break" or
;   "path_separator".
; @returns {Boolean}
_Redact_CharIs(Text, Index, Class) {
	if (Index < 1 || Index > StrLen(Text))
		return false
	Code := Ord(SubStr(Text, Index, 1))
	Alphanumeric := (Code >= 0x30 && Code <= 0x39) || (Code >= 0x41 && Code <= 0x5A)
		|| (Code >= 0x61 && Code <= 0x7A)
	switch Class, true {
		case "alnum":
			return Alphanumeric
		case "word":
			return Alphanumeric || Code = 0x5F
		case "word_dash":
			return Alphanumeric || Code = 0x5F || Code = 0x2D
		case "jwt":
			return Alphanumeric || Code = 0x5F || Code = 0x2D || Code = 0x2E
		case "path":
			return Alphanumeric || Code = 0x5F || Code = 0x2E || Code = 0x2D
		case "bearer":
			return Alphanumeric || InStr("._~+/=-", Chr(Code), true) > 0
		case "email_local":
			; Every non-ASCII character included, so josé@ is one local part
			return Alphanumeric || Code >= 0x80 || InStr("._%+-", Chr(Code), true) > 0
		case "email_domain":
			return Alphanumeric || Code = 0x2E || Code = 0x2D
		case "url_authority_stop":
			; Whitespace as Lua's %s sees it, then the double quote, slash,
			; backslash, question mark and hash
			return (Code >= 0x09 && Code <= 0x0D) || Code = 0x20 || Code = 0x22
				|| Code = 0x2F || Code = 0x5C || Code = 0x3F || Code = 0x23
		case "name":
			return Alphanumeric || Code = 0x5F || Code = 0x2E || Code = 0x2D || (Code >= 0x80 && Code != 0x2026)
		case "name_end":
			return Code = 0x5C || Code = 0x2F || Code = 0x22 || Code = 0x27 || Code = 0x0D || Code = 0x0A
		case "name_end_line":
			return Code = 0x5C || Code = 0x2F || Code = 0x0D || Code = 0x0A
		case "line_break":
			return Code = 0x0D || Code = 0x0A
		case "path_separator":
			return Code = 0x5C || Code = 0x2F
		case "at":
			return Code = 0x40
		case "letter":
			return (Code >= 0x41 && Code <= 0x5A) || (Code >= 0x61 && Code <= 0x7A)
		case "space":
			return Code = 0x20 || Code = 0x09
		case "quote":
			return Code = 0x22 || Code = 0x27
		case "separator":
			return Code = 0x3D || Code = 0x3A
		case "value_stop":
			; Whitespace as Lua's %s sees it, then the two quotes, comma,
			; semicolon, closing parenthesis, closing brace and ampersand
			return (Code >= 0x09 && Code <= 0x0D) || Code = 0x20 || Code = 0x22
				|| Code = 0x27 || Code = 0x2C || Code = 0x3B || Code = 0x29
				|| Code = 0x7D || Code = 0x26
	}
	throw ValueError("redact: unknown character class '" . Class . "'.")
}

; Returns the index of the first character of the run of Class that ends at From.
; @param Text {String}
; @param From {Integer} The run's last index.
; @param Class {String}
; @returns {Integer} The run's first index, From + 1 when the run is empty.
_Redact_RunStart(Text, From, Class) {
	Index := From
	while _Redact_CharIs(Text, Index, Class)
		Index -= 1
	return Index + 1
}

; Returns the index of the last character of the run of Class starting at From.
; @param Text {String}
; @param From {Integer}
; @param Class {String}
; @returns {Integer} The run's last index, From - 1 when the run is empty.
_Redact_RunEnd(Text, From, Class) {
	Index := From
	while _Redact_CharIs(Text, Index, Class)
		Index += 1
	return Index - 1
}

; Lower-cases A-Z only, keeping every other character, as the other ports do.
; @param Text {String}
; @returns {String}
_Redact_AsciiLower(Text) {
	Out := ""
	Loop Parse Text {
		Code := Ord(A_LoopField)
		Out .= (Code >= 0x41 && Code <= 0x5A) ? Chr(Code + 32) : A_LoopField
	}
	return Out
}

; Counts the code points of a string (a surrogate pair counts once).
; @param Text {String}
; @returns {Integer}
_Redact_CodePointCount(Text) {
	Count := 0
	Loop Parse Text {
		Code := Ord(A_LoopField)
		if !(Code >= 0xDC00 && Code <= 0xDFFF)
			Count += 1
	}
	return Count
}





; ======================================
; ======================================
; ======= 2/ Generic Replacement =======
; ======================================
; ======================================

; Replaces every accepted occurrence of Needle, scanning left to right.
; @param Text {String}
; @param Needle {String} Non-empty literal.
; @param CaseInsensitive {Boolean} ASCII-only folding.
; @param Accept {Func} (Text, First, Last) → Map { text, last, first? } or 0 to
;   skip. The optional first is an earlier index the replacement starts at
;   (never before the end of the previous replacement).
; @returns {String}
_Redact_Replace(Text, Needle, CaseInsensitive, Accept) {
	Out := ""
	Pos := 1
	NeedleLen := StrLen(Needle)
	Loop {
		First := InStr(Text, Needle, CaseInsensitive ? false : true, Pos)
		if !First
			break
		Last := First + NeedleLen - 1
		Result := Accept.Call(Text, First, Last)
		if (Result is Map) {
			From := Result.Has("first") ? Max(Pos, Result["first"]) : First
			Out .= SubStr(Text, Pos, From - Pos) . Result["text"]
			Pos := Result["last"] + 1
		} else {
			Out .= SubStr(Text, Pos, First - Pos + 1)
			Pos := First + 1
		}
	}
	return Out . SubStr(Text, Pos)
}





; ============================
; ============================
; ======= 3/ The Rules =======
; ============================
; ============================

; Accepts a token prefix followed by a long run of its charset.
_Redact_AcceptToken(Rules, Token, Text, First, Last) {
	if _Redact_CharIs(Text, First - 1, "word")
		return 0
	Stop := _Redact_RunEnd(Text, Last + 1, Token["charset"])
	if (Stop - Last < Token["min_length"])
		return 0
	return Map("text", Rules["secret_placeholder"], "last", Stop)
}

; Accepts the credential in front of the @ of a URL and keeps the scheme. A
; password can hold any character, an @ included, so the credential ends at the
; last @ before the path, as a browser reads it.
_Redact_AcceptUrlCredential(Rules, Text, First, Last) {
	Stop := Last
	Index := Last + 1
	while (Index <= StrLen(Text) && !_Redact_CharIs(Text, Index, "url_authority_stop")) {
		if _Redact_CharIs(Text, Index, "at")
			Stop := Index - 1
		Index += 1
	}
	if (Stop <= Last)
		return 0
	return Map("text", "://" . Rules["secret_placeholder"], "last", Stop)
}

; Accepts an e-mail address: a local part, an @, and a dotted domain ending in
; a top-level label of at least two letters, unless a colon and a digit
; follow it: that is a source location such as File.swift:62.
_Redact_AcceptEmail(Rules, Text, First, Last) {
	Start := _Redact_RunStart(Text, First - 1, "email_local")
	if (Start == First)
		return 0
	Stop := _Redact_RunEnd(Text, Last + 1, "email_domain")
	; A trailing dot or dash is the sentence's, not the domain's
	while (Stop > Last && (SubStr(Text, Stop, 1) == "." || SubStr(Text, Stop, 1) == "-"))
		Stop -= 1
	Domain := SubStr(Text, Last + 1, Stop - Last)
	Dot := 0
	Loop Parse Domain {
		if (A_LoopField == ".")
			Dot := A_Index
	}
	if (Dot < 2)
		return 0
	Tld := SubStr(Domain, Dot + 1)
	if (StrLen(Tld) < 2)
		return 0
	Loop Parse Tld {
		if !_Redact_CharIs(A_LoopField, 1, "letter")
			return 0
	}
	; A colon and a digit right after it make a source location (File.swift:62)
	if RegExMatch(SubStr(Text, Stop + 1, 2), "^:[0-9]$")
		return 0
	return Map("text", Rules["email_placeholder"], "last", Stop, "first", Start)
}

; Returns the index of the last character of the name that starts at From: a
; run of name characters, extended over single spaces (at most MaxWords words)
; when that makes the name end at a separator, a quote or the end of the line,
; so "John Smith" is one folder but "jdoe and more" is the folder "jdoe".
; @param Text {String}
; @param From {Integer}
; @param MaxWords {Integer} The most words one name may hold.
; @returns {Integer} The name's last index, From - 1 when there is none.
_Redact_NameEnd(Text, From, MaxWords) {
	FirstEnd := _Redact_RunEnd(Text, From, "name")
	if (FirstEnd < From)
		return FirstEnd
	Stop := FirstEnd
	Loop MaxWords - 1 {
		if (SubStr(Text, Stop + 1, 1) !== " ")
			break
		NextEnd := _Redact_RunEnd(Text, Stop + 2, "name")
		if (NextEnd < Stop + 2)
			break
		Stop := NextEnd
	}
	if (Stop + 1 > StrLen(Text) || _Redact_CharIs(Text, Stop + 1, "name_end"))
		return Stop
	return FirstEnd
}

; Accepts the profile folder of another account unless it is a shared profile.
_Redact_AcceptForeignHome(Rules, Text, First, Last) {
	Stop := _Redact_NameEnd(Text, Last + 1, Rules["path_name_max_words"])
	if (Stop <= Last)
		return 0
	Name := _Redact_AsciiLower(SubStr(Text, Last + 1, Stop - Last))
	for Shared in Rules["shared_profile_names"] {
		if (Shared == Name)
			return 0
	}
	return Map("text", SubStr(Text, First, Last - First + 1) . Rules["account_placeholder"], "last", Stop)
}

; Accepts "Bearer <token>" and keeps the word and its spacing.
_Redact_AcceptBearer(Rules, Text, First, Last) {
	if _Redact_CharIs(Text, First - 1, "word")
		return 0
	Spaces := _Redact_RunEnd(Text, Last + 1, "space")
	if (Spaces == Last)
		return 0
	Stop := _Redact_RunEnd(Text, Spaces + 1, "bearer")
	if (Stop - Spaces < Rules["bearer_min_length"])
		return 0
	return Map("text", SubStr(Text, First, Spaces - First + 1) . Rules["secret_placeholder"], "last", Stop)
}

; Returns the index of the last character of a quoted value: the one before its
; closing quote, spaces and escaped quotes included. A value whose quote never
; closes (a shortened log line) ends with its line, never sooner: the rest of
; the line may still be the secret.
; @param Text {String}
; @param From {Integer} Just after the opening quote.
; @param Quote {String} The opening quote.
; @returns {Integer} The value's last index, From - 1 when it is empty.
_Redact_QuotedValueEnd(Text, From, Quote) {
	Index := From
	while (Index <= StrLen(Text) && SubStr(Text, Index, 1) !== Quote && !_Redact_CharIs(Text, Index, "line_break")) {
		Escapes := SubStr(Text, Index, 1) == "\" && Index < StrLen(Text)
			&& !_Redact_CharIs(Text, Index + 1, "line_break")
		Index += Escapes ? 2 : 1
	}
	return Index - 1
}

; Accepts key=value / "key": "value" and keeps the key and separator.
_Redact_AcceptKeyValue(Rules, Text, First, Last) {
	; An underscore before the key only prefixes it (GITHUB_TOKEN)
	if _Redact_CharIs(Text, First - 1, "alnum") || _Redact_CharIs(Text, Last + 1, "word")
		return 0
	Index := Last + 1
	if _Redact_CharIs(Text, Index, "quote")
		Index += 1
	Index := _Redact_RunEnd(Text, Index, "space") + 1
	if !_Redact_CharIs(Text, Index, "separator")
		return 0
	Index := _Redact_RunEnd(Text, Index + 1, "space") + 1
	if _Redact_CharIs(Text, Index, "quote") {
		Index += 1
		Stop := _Redact_QuotedValueEnd(Text, Index, SubStr(Text, Index - 1, 1))
	} else {
		Stop := Index
		while (Stop <= StrLen(Text) && !_Redact_CharIs(Text, Stop, "value_stop"))
			Stop += 1
		Stop -= 1
	}
	if (_Redact_CodePointCount(SubStr(Text, Index, Stop - Index + 1)) < Rules["secret_value_min_length"])
		return 0
	return Map("text", SubStr(Text, First, Index - First) . Rules["secret_placeholder"], "last", Stop)
}

; Accepts the home folder only as a whole path.
_Redact_AcceptHome(Rules, Text, First, Last) {
	if _Redact_CharIs(Text, Last + 1, "path")
		return 0
	return Map("text", Rules["home_placeholder"], "last", Last)
}

; Accepts the configuration directory and masks every name below it: a name the
; product ships stays, any other becomes the name placeholder.
_Redact_AcceptConfigDir(Rules, Known, Text, First, Last) {
	if _Redact_CharIs(Text, Last + 1, "name")
		return 0
	; A path right after a quote ends at the closing quote, spaces included
	Quote := (First > 1) ? SubStr(Text, First - 1, 1) : ""
	if !(Quote == "'" || Quote == Chr(34))
		Quote := ""
	Out := Rules["config_placeholder"]
	Index := Last + 1
	while _Redact_CharIs(Text, Index, "path_separator") {
		Start := Index + 1
		if (Quote != "") {
			Stop := Start - 1
			while (Stop + 1 <= StrLen(Text) && !_Redact_CharIs(Text, Stop + 1, "name_end_line")
				&& SubStr(Text, Stop + 1, 1) !== Quote)
				Stop += 1
		} else {
			Stop := _Redact_NameEnd(Text, Start, Rules["path_name_max_words"])
		}
		Name := SubStr(Text, Start, Stop - Start + 1)
		if (Name == "") {
			Out .= SubStr(Text, Index, 1)
			Index := Start
		} else {
			Out .= SubStr(Text, Index, 1) . (Known.Has(_Redact_AsciiLower(Name)) ? Name : Rules["config_name_placeholder"])
			Index := Stop + 1
		}
	}
	return Map("text", Out, "last", Index - 1)
}

; The distinct spellings of a folder, both slash styles, in the order they are
; searched; none when the folder is empty once its trailing separators go.
; @param Dir {String}
; @returns {Array}
_Redact_Spellings(Dir) {
	Dir := RegExReplace(Dir, "[/\\]+$")
	Spellings := []
	if (Dir == "")
		return Spellings
	Seen := Map()
	for Spelling in [Dir, StrReplace(Dir, "\", "/"), StrReplace(Dir, "/", "\")] {
		if Seen.Has(Spelling)
			continue
		Seen[Spelling] := true
		Spellings.Push(Spelling)
	}
	return Spellings
}

; Appends the passes that mask the folder and file names under the
; configuration directory, in every spelling of the directory.
; @param Passes {Array} The prepared passes, extended in place.
; @param Rules {Map}
; @param Known {Map} The lower-cased names the product ships.
; @param Dir {String} The directory as the text spells it.
; @param Folded {Boolean}
_Redact_AddConfigDirPasses(Passes, Rules, Known, Dir, Folded) {
	for Spelling in _Redact_Spellings(Dir)
		Passes.Push({ Needle: Spelling, Folded: Folded, Accept: _Redact_AcceptConfigDir.Bind(Rules, Known) })
}

; Appends the passes that replace the home folder, in both slash styles, by its
; placeholder.
; @param Passes {Array} The prepared passes, extended in place.
; @param Rules {Map}
; @param Home {String}
; @param Folded {Boolean}
_Redact_AddHomePasses(Passes, Rules, Home, Folded) {
	for Spelling in _Redact_Spellings(Home)
		Passes.Push({ Needle: Spelling, Folded: Folded, Accept: _Redact_AcceptHome.Bind(Rules) })
}

; Replaces the home folder, in both slash styles, by its placeholder.
; @param Text {String}
; @param Rules {Map}
; @param Home {String}
; @param Folded {Boolean}
; @returns {String}
_Redact_Home(Text, Rules, Home, Folded) {
	Passes := []
	_Redact_AddHomePasses(Passes, Rules, Home, Folded)
	return _Redact_RunPasses(Text, Passes)
}

; Runs prepared passes in order. A pass whose needle the text does not hold
; leaves the text as it is, so it is skipped with one native search.
; @param Text {String}
; @param Passes {Array} { Needle, Folded, Accept } per pass.
; @returns {String}
_Redact_RunPasses(Text, Passes) {
	for Pass in Passes {
		if InStr(Text, Pass.Needle, Pass.Folded ? false : true)
			Text := _Redact_Replace(Text, Pass.Needle, Pass.Folded, Pass.Accept)
	}
	return Text
}

; Accepts the account name only as a whole word.
_Redact_AcceptAccount(Rules, Text, First, Last) {
	if _Redact_CharIs(Text, First - 1, "word") || _Redact_CharIs(Text, Last + 1, "word")
		return 0
	return Map("text", Rules["account_placeholder"], "last", Last)
}





; =============================
; =============================
; ======= 4/ Public API =======
; =============================
; =============================

; Redacts diagnostic text before it leaves the machine.
; @param Text {String}
; @param Rules {Map} Parsed _shared/diagnostics/data/redaction.json.
; @param Context {Map} { home, user, config_dir, case_insensitive } — the
;   platform's home folder, account name, configuration directory, and whether
;   its paths compare case-insensitively.
; @returns {String}
Redact_Apply(Text, Rules, Context) {
	return Redact_ApplyPrepared(Text, Redact_Prepare(Rules, Context))
}

; Resolves the rules and the context once into the ordered passes every text
; goes through: the shipped names, the folder spellings and the account-name
; length depend on them alone. A caller redacting many texts with one context
; (the logger, one flush of lines) prepares once instead of once per text.
; @param Rules {Map} Parsed _shared/diagnostics/data/redaction.json.
; @param Context {Map} As Redact_Apply takes it.
; @returns {Array} The passes Redact_ApplyPrepared runs.
; @throws {TypeError|ValueError} On rules Redact_Apply refuses.
Redact_Prepare(Rules, Context) {
	if !(Rules is Map)
		throw TypeError("redact: Rules must be the parsed redaction.json.")
	Redact_PrepareCount(1)
	Folded := Context.Get("case_insensitive", false) ? true : false
	Passes := []
	for Token in Rules["token_prefixes"] {
		; Validated here, so a bad rule fails even on text that never contains
		; its prefix
		if !(Token["charset"] == "alnum" || Token["charset"] == "word"
			|| Token["charset"] == "word_dash" || Token["charset"] == "jwt")
			throw ValueError("redact: unknown charset '" . Token["charset"] . "'.")
		Passes.Push({ Needle: Token["prefix"], Folded: false, Accept: _Redact_AcceptToken.Bind(Rules, Token) })
	}
	Passes.Push({ Needle: "://", Folded: false, Accept: _Redact_AcceptUrlCredential.Bind(Rules) })
	Passes.Push({ Needle: "bearer", Folded: true, Accept: _Redact_AcceptBearer.Bind(Rules) })
	for Key in Rules["secret_keys"]
		Passes.Push({ Needle: Key, Folded: true, Accept: _Redact_AcceptKeyValue.Bind(Rules) })

	for Setting in ["path_name_max_words", "config_placeholder", "config_name_placeholder", "config_known_names"] {
		if !Rules.Has(Setting)
			throw ValueError("redact: the rules lack the path name and configuration directory settings.")
	}
	Known := Map()
	for Name in Rules["config_known_names"]
		Known[_Redact_AsciiLower(Name)] := true
	; The directory is searched as it is spelled, then as the home pass leaves it
	; (a log written earlier already holds "~" for the home folder)
	ConfigDir := Context.Get("config_dir", "")
	Home := Context.Get("home", "")
	if (ConfigDir != "")
		_Redact_AddConfigDirPasses(Passes, Rules, Known, ConfigDir, Folded)
	_Redact_AddHomePasses(Passes, Rules, Home, Folded)
	if (ConfigDir != "")
		_Redact_AddConfigDirPasses(Passes, Rules, Known, _Redact_Home(ConfigDir, Rules, Home, Folded), Folded)

	for Marker in Rules["foreign_home_markers"]
		Passes.Push({ Needle: Marker, Folded: true, Accept: _Redact_AcceptForeignHome.Bind(Rules) })
	Passes.Push({ Needle: "@", Folded: false, Accept: _Redact_AcceptEmail.Bind(Rules) })

	User := Context.Get("user", "")
	if (User != "" && _Redact_CodePointCount(User) >= Rules["min_account_name_length"])
		Passes.Push({ Needle: User, Folded: Folded, Accept: _Redact_AcceptAccount.Bind(Rules) })
	return Passes
}

; Redacts one text with passes Redact_Prepare resolved.
; @param Text {String}
; @param Passes {Array} A Redact_Prepare result.
; @returns {String}
Redact_ApplyPrepared(Text, Passes) {
	if !(Passes is Array)
		throw TypeError("redact: the passes must come from Redact_Prepare.")
	return _Redact_RunPasses(Text, Passes)
}

; How many times rules and a context were prepared since the process started,
; so a caller that redacts many texts can prove it prepared them once.
; @param Added {Integer} Preparations to record, 0 to only read.
; @returns {Integer}
Redact_PrepareCount(Added := 0) {
	static Count := 0
	Count += Added
	return Count
}





; ===============================
; ===============================
; ======= 5/ Sent Secrets =======
; ===============================
; ===============================

; What replaces a sent secret: redaction.json's secret_placeholder, which the
; shared vectors compare it to.
global REDACT_SENT_PLACEHOLDER := "<secret>"

; The shortest piece of a sent secret that is masked. Services repeat a key
; shortened ("sk-abcd1234..."); fewer than 8 characters of a random key help
; nobody guess it, and shorter pieces would also blank ordinary words.
global REDACT_SENT_MIN_PIECE := 8

; A piece this long is masked even when it holds small letters only: no word of
; a sentence is that long, and a shorter one may be such a word.
global REDACT_SENT_LONG_PIECE := 16

; A whole secret shorter than a piece is masked where it stands alone, from this
; length: a shorter one protects nothing, and would blank articles and numbers.
global REDACT_SENT_MIN_WHOLE := 4

; How much of an answer is read: callers show a few hundred characters of it.
global REDACT_SENT_MAX_TEXT := 4096

; The values a stored secret is made of: itself, or the secret fields of a JSON
; key file (Google credentials), which is a secret whole when it has no such
; field. The others (client_email, token_uri...) name what a refusal is about.
; @param Secret {String}
; @returns {Array}
_Redact_SecretValues(Secret) {
	Values := []
	Decoded := 0
	if RegExMatch(Secret, "^\s*\{") {
		try Decoded := JsonParse(Secret)
		catch
			Decoded := 0 ; Not a key file after all: the secret is masked whole
	}
	if (Decoded is Map) {
		for Name, Value in Decoded {
			if (Value is String) && Value != "" && !RegExMatch(Name, "_ur[il]$")
					&& RegExMatch(Name, "i)secret|password|private_key|token")
				Values.Push(Value)
		}
	}
	return Values.Length ? Values : [Secret]
}

; The spellings one value can come back in: raw, JSON-escaped, URL-encoded, and for
; the lines of a PEM key also joined by a space or by nothing. The armor lines of a
; PEM key are no secret.
; @param Value {String}
; @returns {Array}
_Redact_SecretSpellings(Value) {
	Lines := RegExReplace(StrReplace(Value, "`r`n", "`n"), "-----[^\n]*?-----")
	Lines := RegExReplace(Lines, "^\s+|\s+$")
	Encoded := UriEncode(Lines)
	Lower := "", Position := 1
	while Found := RegExMatch(Encoded, "%[0-9A-F]{2}", &Escape, Position) {
		Lower .= SubStr(Encoded, Position, Found - Position) . StrLower(Escape[0])
		Position := Found + Escape.Len
	}
	return [Lines, RegExReplace(Lines, "\s+", " "), RegExReplace(Lines, "\s+"), JsonStringContents(Lines),
		Encoded, Lower . SubStr(Encoded, Position)]
}

; Marks every whole repetition of one spelling: anywhere, or only where it stands
; alone when it is shorter than a piece.
_Redact_MarkWhole(Text, Spelling, Marked) {
	if (StrLen(Spelling) < REDACT_SENT_MIN_WHOLE)
		return
	First := InStr(Text, Spelling, true)
	while First {
		Last := First + StrLen(Spelling) - 1
		if (StrLen(Spelling) >= REDACT_SENT_MIN_PIECE
				|| !(_Redact_CharIs(Text, First - 1, "word") || _Redact_CharIs(Text, Last + 1, "word")))
			_Redact_Mark(Marked, First, Last)
		First := InStr(Text, Spelling, true, First + 1)
	}
}

_Redact_Mark(Marked, First, Last) {
	Loop Last - First + 1
		Marked[First + A_Index - 1] := true
}

; Marks the characters of the text that repeat a secret.
; @param Text {String}
; @param Secrets {Array}
; @returns {Map} Character index -> true.
_Redact_MarkSecrets(Text, Secrets) {
	Size := REDACT_SENT_MIN_PIECE, Pieces := Map(), Marked := Map()
	for Secret in Secrets {
		for Value in _Redact_SecretValues(Secret) {
			for Spelling in _Redact_SecretSpellings(Value) {
				Loop Max(0, StrLen(Spelling) - Size + 1)
					Pieces[SubStr(Spelling, A_Index, Size)] := true
				_Redact_MarkWhole(Text, Spelling, Marked)
			}
		}
	}
	At := 1, Starts := StrLen(Text) - Size + 1
	while (At <= Starts) {
		Last := At - 1
		while (Last < Starts && Pieces.Has(SubStr(Text, Last + 1, Size)))
			Last += 1
		if (Last >= At) {
			Piece := SubStr(Text, At, Last - At + Size)
			; A key named "synthetic-token" must not blank "synthetic" in a sentence; a
			; random key hardly ever holds that many small letters in a row
			if (StrLen(Piece) >= REDACT_SENT_LONG_PIECE || !RegExMatch(Piece, "^[A-Za-z][a-z]+$"))
				_Redact_Mark(Marked, At, Last + Size - 1)
			At := Last + 1
		}
		At += 1
	}
	return Marked
}

; Masks, in a sentence a service answered, every secret the request sent it: each
; whole or shortened repetition becomes one placeholder, in every spelling of
; _Redact_SecretSpellings, and the rest of the sentence stays.
; @param Text {String} The service's own words, before they are shortened.
; @param Secrets {Array} The strings sent: keys, tokens, assertions, or a JSON key
;   file. An empty string is ignored.
; @returns {String} At most the first REDACT_SENT_MAX_TEXT characters, masked.
Redact_MaskSent(Text, Secrets) {
	if !(Text is String)
		throw TypeError("redact: Text must be a string.", -1)
	if !(Secrets is Array)
		throw TypeError("redact: Secrets must be a list.", -1)
	Text := SubStr(Text, 1, REDACT_SENT_MAX_TEXT)
	Marked := _Redact_MarkSecrets(Text, Secrets)
	if !Marked.Count
		return Text
	Out := "", Masking := false
	Loop Parse Text {
		; A piece can end inside a surrogate pair: its second half goes with it
		if Marked.Has(A_Index) || (Masking && Ord(A_LoopField) >= 0xDC00 && Ord(A_LoopField) <= 0xDFFF) {
			if !Masking
				Out .= REDACT_SENT_PLACEHOLDER
			Masking := true
			continue
		}
		Masking := false
		Out .= A_LoopField
	}
	return Out
}
