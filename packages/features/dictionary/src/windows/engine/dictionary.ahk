; dictionary/engine/dictionary.ahk

; ==============================================================================
; MODULE: Dictionary Engine
; DESCRIPTION:
; The AutoHotkey port of the shared dictionary layer
; (_shared/dictionary/engine/charset.lua, store.lua and init.lua): the offline,
; deterministic autocorrection and word completion of
; {ergoptia.docs}/design/dictionary-autocorrect.md, over the same data files. Both
; answer every decision of
; _shared/tests/corpus/dictionary/dictionary_vectors.json
; (tests/unit/dictionary/test_dictionary.ahk).
;
; FEATURES & RATIONALE:
; 1. Pure: no global state, no clock, no settings. The layer
;    (dictionary/engine/layer.ahk) owns the loaded engine and its lifecycle.
; 2. Load is one pass over each file: @frequent words are hashed, every other
;    section stays a string. A lexicon shard is searched as a string with a
;    case-sensitive InStr on its space-framed words, never split: the native
;    search over the largest shard (116 KB) is far cheaper than hashing its
;    ten thousand words in script, and it answers the same membership.
; 3. A completion bucket is split the first time a prefix asks for it.
; 4. The one-edit search looks each candidate up in the frequent words as it
;    is generated and keeps only those, with their cheapest cost: the same
;    candidates and scores as the shared engine without building the full set.
; 5. The ranking needs the best and the second-best scores only, so no sort:
;    equal best scores tie-break on the code-point order, as the shared sort.
; 6. Malformed data fails fast with the file and the line kind, like the
;    shared asserts.
; ==============================================================================

#Requires AutoHotkey v2.0

; The format version every dictionary file must declare (store.lua FORMAT_VERSION).
global DICTIONARY_FORMAT_VERSION := "1"

; The platforms of excluded_apps.json, as _shared/apps/engine/secure_apps.lua names them.
global DICTIONARY_PLATFORMS := ["windows", "macos", "linux"]





; =============================
; =============================
; ======= 1/ Files ============
; =============================
; =============================

; Reads a whole UTF-8 file, failing with its path.
_Dictionary_ReadFile(Path, What) {
	if !FileExist(Path)
		throw Error("Dictionary " . What . " missing: " . Path)
	return FileRead(Path, "UTF-8")
}

; Splits text into its characters, one code point each (a surrogate pair stays whole).
_Dictionary_Chars(Text) {
	Out := []
	Units := StrLen(Text)
	Position := 1
	while (Position <= Units) {
		Unit := Ord(SubStr(Text, Position, 1))
		Width := (Unit >= 0xD800 && Unit <= 0xDBFF && Position < Units) ? 2 : 1
		Out.Push(SubStr(Text, Position, Width))
		Position += Width
	}
	return Out
}

; A sorted copy of a list of strings, in code-point order.
_Dictionary_Sorted(List) {
	Copy := []
	for Value in List
		Copy.Push(Value)
	; Insertion sort: the lists hold a handful of language codes.
	loop Copy.Length {
		I := A_Index
		while I > 1 && StrCompare(Copy[I - 1], Copy[I], true) > 0 {
			Tmp := Copy[I - 1], Copy[I - 1] := Copy[I], Copy[I] := Tmp
			I -= 1
		}
	}
	return Copy
}

; Whether a list holds a value (case-sensitive).
_Dictionary_Holds(List, Value) {
	for Item in List
		if Item == Value
			return true
	return false
}





; =============================
; =============================
; ======= 2/ Charset ==========
; =============================
; =============================

/**
 * Parses charset.txt: per letter its lower case, upper case and base.
 * @param {String} Path Absolute path of charset.txt.
 * @returns {Object} {ToLower, ToUpper, Folds, Order}
 */
Dictionary_LoadCharset(Path) {
	Text := _Dictionary_ReadFile(Path, "charset")
	Set := { ToLower: Map(), ToUpper: Map(), Folds: Map(), Order: [] }
	loop parse Text, "`n" {
		Line := A_LoopField
		if Line == "" || SubStr(Line, 1, 1) == "#"
			continue
		if !RegExMatch(Line, "^(\S+) (\S+) (\S+)$", &Fields)
			throw Error("Dictionary charset: malformed line « " . Line . " ».")
		Lower := Fields[1], Upper := Fields[2]
		Set.ToLower[Lower] := Lower
		Set.ToLower[Upper] := Lower
		Set.ToUpper[Lower] := Upper
		Set.Folds[Lower] := Fields[3]
		Set.Order.Push(Lower)
	}
	if !Set.Order.Length
		throw Error("Dictionary charset is empty: " . Path)
	return Set
}

/**
 * The case shape of a typed word: "lower", "title" or "upper", or "" when it is
 * mixed (`iPhone`) or holds a character outside the charset.
 * @param {Object} Set Loaded charset.
 * @param {Array} Chars Characters of the word.
 * @returns {String}
 */
Dictionary_CaseShape(Set, Chars) {
	N := Chars.Length
	if !N
		return ""
	Uppers := 0
	for Ch in Chars {
		Lower := Set.ToLower.Get(Ch, "")
		if Lower == ""
			return ""
		if Lower !== Ch
			Uppers += 1
	}
	if !Uppers
		return "lower"
	if Uppers == 1 && Set.ToLower[Chars[1]] !== Chars[1]
		return "title"
	if Uppers == N
		return "upper"
	return ""
}

/**
 * The accent-folded key of lower-case characters (`cœur` → `coeur`).
 * @param {Object} Set Loaded charset.
 * @param {Array} Chars Lower-case characters.
 * @returns {String}
 */
Dictionary_Fold(Set, Chars) {
	Out := ""
	for Ch in Chars
		Out .= Set.Folds[Ch]
	return Out
}

/**
 * A lower-case word written in a case shape.
 * @param {Object} Set Loaded charset.
 * @param {String} Word Lower-case word.
 * @param {String} Shape "lower", "title" or "upper".
 * @returns {String}
 */
Dictionary_ApplyCase(Set, Word, Shape) {
	if Shape == "lower"
		return Word
	Chars := _Dictionary_Chars(Word)
	Last := Shape == "upper" ? Chars.Length : 1
	Out := ""
	for Index, Ch in Chars
		Out .= Index <= Last ? Set.ToUpper.Get(Ch, Ch) : Ch
	return Out
}





; =============================
; =============================
; ======= 3/ Store ============
; =============================
; =============================

/**
 * Loads one language's dictionary file.
 * @param {String} Path Absolute path of <language>.txt.
 * @returns {Object} {Language, Alphabet, AlphabetChars, Count, Frequent, Lexicon, Accents, Completions}
 */
Dictionary_LoadStore(Path) {
	Text := _Dictionary_ReadFile(Path, "file")
	; The file ends with one newline; any other empty line is malformed, as in store.lua.
	if SubStr(Text, -1) == "`n"
		Text := SubStr(Text, 1, -1)
	; Accents stay one newline-framed string, searched by key (Dictionary_Accent).
	Dict := { Language: "", Alphabet: "", AlphabetChars: [], Count: "", Frequent: Map(), Lexicon: Map(),
		Accents: "`n", Completions: Map() }
	Section := "", Ended := false
	; Every directive opens a line with "@" and no word does: one native split
	; hands each section body over as a single string.
	for Index, Block in StrSplit(Text, "`n@") {
		if Index == 1 {
			if SubStr(Block, 1, 1) != "@" {
				_Dictionary_CheckLines(Block, Path, "header", true)
				continue
			}
			Block := SubStr(Block, 2)
		}
		NewLine := InStr(Block, "`n")
		Directive := NewLine ? SubStr(Block, 1, NewLine - 1) : Block
		Body := NewLine ? SubStr(Block, NewLine + 1) : ""
		Space := InStr(Directive, " ")
		Key := Space ? SubStr(Directive, 1, Space - 1) : Directive
		Value := Space ? SubStr(Directive, Space + 1) : ""
		if Key == ""
			throw Error("Dictionary " . Path . ": malformed directive line.")
		switch Key, true {
			case "format":
				if Value !== DICTIONARY_FORMAT_VERSION
					throw Error("Dictionary " . Path . ": format " . Value . " is not " . DICTIONARY_FORMAT_VERSION . ".")
			case "language":
				Dict.Language := Value
			case "alphabet":
				Dict.Alphabet := Value
			case "count":
				if !IsInteger(Value)
					throw Error("Dictionary " . Path . ": @count is not a number.")
				Dict.Count := Integer(Value)
			case "end":
				Ended := true
			default:
				Section := Key
		}
		if Body == ""
			continue
		switch Section, true {
			case "frequent":
				_Dictionary_HashFrequent(Dict.Frequent, Body, Path)
			case "lexicon":
				loop parse Body, "`n" {
					Tab := _Dictionary_LineTab(A_LoopField, Path, Section)
					; Framed by spaces so a whole word is found with one native search.
					if Tab
						Dict.Lexicon[SubStr(A_LoopField, 1, Tab - 1)] := " " . SubStr(A_LoopField, Tab + 1) . " "
				}
			case "accents":
				_Dictionary_CheckLines(Body, Path, Section)
				Dict.Accents .= Body . "`n"
			case "completions":
				loop parse Body, "`n" {
					Tab := _Dictionary_LineTab(A_LoopField, Path, Section)
					if Tab
						Dict.Completions[SubStr(A_LoopField, 1, Tab - 1)] := SubStr(A_LoopField, Tab + 1)
				}
			default:
				_Dictionary_CheckLines(Body, Path, Section == "" ? "unsectioned" : Section)
		}
	}
	if !Ended
		throw Error("Dictionary " . Path . " is truncated (no @end).")
	if Dict.Language == "" || Dict.Alphabet == "" || Dict.Count == ""
		throw Error("Dictionary " . Path . " has no @language, @alphabet or @count.")
	Dict.AlphabetChars := _Dictionary_Chars(Dict.Alphabet)
	return Dict
}

; The tab of a data line (0 for a comment), failing on a malformed line.
_Dictionary_LineTab(Line, Path, Section) {
	if SubStr(Line, 1, 1) == "#"
		return 0
	Tab := InStr(Line, "`t")
	if Tab <= 1 || Tab == StrLen(Line)
		throw Error("Dictionary " . Path . ": malformed " . Section . " line.")
	return Tab
}

; Fails on the first line of Body that is neither a comment nor `head TAB rest`
; (with CommentsOnly, on any line that is not a comment), in one native scan.
_Dictionary_CheckLines(Body, Path, Section, CommentsOnly := false) {
	Pattern := CommentsOnly ? "m)(*LF)^(?!#).*$" : "m)(*LF)^(?!#)(?![^\t\n]+\t[^\n]+$).*$"
	if RegExMatch(Body, Pattern)
		throw Error("Dictionary " . Path . ": malformed " . Section . " line.")
}

; Hashes the @frequent body. AutoHotkey's Map is a sorted array: keys inserted
; in order land at its end instead of shifting it, so the words are sorted
; natively first (0.1 s instead of 0.35 s for the French words, measured).
_Dictionary_HashFrequent(Frequent, Body, Path) {
	Pairs := ""
	loop parse Body, "`n" {
		Tab := _Dictionary_LineTab(A_LoopField, Path, "frequent")
		if !Tab
			continue
		Z := SubStr(A_LoopField, 1, Tab - 1)
		Words := SubStr(A_LoopField, Tab + 1)
		if !IsInteger(Z) || RegExMatch(Words, "^ | $|  ")
			throw Error("Dictionary " . Path . ": malformed frequent line.")
		Pairs .= StrReplace(Words, " ", "`t" . Z . "`n") . "`t" . Z . "`n"
	}
	if Pairs == ""
		return
	Flat := StrSplit(Sort(RTrim(Pairs, "`n"), "C"), ["`t", "`n"])
	; Converted once, so every comparison reads integers.
	loop Flat.Length // 2
		Flat[A_Index * 2] := Integer(Flat[A_Index * 2])
	Frequent.Set(Flat*)
}

/**
 * The accented word the build restores a folded key to, or "".
 * @param {Object} Dict Loaded dictionary.
 * @param {String} Key Folded key.
 * @returns {String}
 */
Dictionary_Accent(Dict, Key) {
	Needle := "`n" . Key . "`t"
	Found := InStr(Dict.Accents, Needle, true)
	if !Found
		return ""
	Start := Found + StrLen(Needle)
	return SubStr(Dict.Accents, Start, InStr(Dict.Accents, "`n", true, Start) - Start)
}

/**
 * Whether a lower-case word is in the dictionary.
 * @param {Object} Dict Loaded dictionary.
 * @param {String} Word Lower-case word.
 * @param {String} ShardKey Its first two characters.
 * @returns {Boolean}
 */
Dictionary_Contains(Dict, Word, ShardKey) {
	Shard := Dict.Lexicon.Get(ShardKey, "")
	return Shard != "" && InStr(Shard, " " . Word . " ", true) > 0
}

/**
 * The completion bucket of a folded prefix, split on first use.
 * @param {Object} Dict Loaded dictionary.
 * @param {String} Prefix Folded bucket prefix.
 * @returns {Object|String} {Keys, Words} in frequency order, or "" for none.
 */
Dictionary_Bucket(Dict, Prefix) {
	Bucket := Dict.Completions.Get(Prefix, "")
	if Bucket is String && Bucket != "" {
		Tab := InStr(Bucket, "`t")
		if Tab <= 1 || Tab == StrLen(Bucket)
			throw Error("Dictionary " . Dict.Language . ": malformed completion bucket « " . Prefix . " ».")
		Bucket := { Keys: StrSplit(SubStr(Bucket, 1, Tab - 1), " "), Words: StrSplit(SubStr(Bucket, Tab + 1), " ") }
		if Bucket.Keys.Length !== Bucket.Words.Length
			throw Error("Dictionary " . Dict.Language . ": completion bucket « " . Prefix . " » is not paired.")
		Dict.Completions[Prefix] := Bucket
	}
	return Bucket
}

/**
 * Loads keyboard_neighbours.txt: letter → set of the letters touching it.
 * @param {String} Path
 * @returns {Map}
 */
Dictionary_LoadNeighbours(Path) {
	Out := Map()
	loop parse _Dictionary_ReadFile(Path, "keyboard neighbours"), "`n" {
		Line := A_LoopField
		if Line == "" || SubStr(Line, 1, 1) == "#"
			continue
		if !RegExMatch(Line, "^(\S+) (\S+)$", &Fields)
			throw Error("keyboard_neighbours.txt: malformed line « " . Line . " ».")
		Set := Map()
		for Ch in _Dictionary_Chars(Fields[2])
			Set[Ch] := true
		Out[Fields[1]] := Set
	}
	return Out
}





; ===============================
; ===============================
; ======= 4/ Construction =======
; ===============================
; ===============================

; The keys every caller needs from constants.toml (init.lua checked_constants).
_Dictionary_CheckedConstants(Constants) {
	static Required := Map(
		"correction", ["min_word_length", "min_edit_word_length", "min_candidate_zipf10", "edit_margin_zipf10",
			"cost_adjacent_substitution", "cost_transposition", "cost_doubled_letter", "cost_other_edit",
			"cost_unfinished"],
		"completion", ["min_prefix_length", "min_extra_letters", "min_zipf10"],
		"build", ["completion_bucket_length"],
		"personal", ["min_times", "prior_words", "candidates", "days", "most_words", "longest",
			"quiet_ms", "rows_a_turn", "turn_s", "refresh_s"])
	static Ledger := ["category", "correction_section", "completion_section", "accept_label_key"]
	if !(Constants is Map)
		throw Error("Dictionary constants are not a table.")
	for Section, Keys in Required {
		if !Constants.Has(Section) || !(Constants[Section] is Map)
			throw Error("Dictionary constants: [" . Section . "] missing.")
		for Key in Keys
			if !Constants[Section].Has(Key) || !(Constants[Section][Key] is Number)
				throw Error("Dictionary constants: [" . Section . "] " . Key . " missing.")
	}
	if !Constants.Has("ledger") || !(Constants["ledger"] is Map)
		throw Error("Dictionary constants: [ledger] missing.")
	for Key in Ledger
		if !Constants["ledger"].Has(Key) || Type(Constants["ledger"][Key]) != "String" || Constants["ledger"][Key] == ""
			throw Error("Dictionary constants: [ledger] " . Key . " missing.")
	return Constants
}

/**
 * Creates an engine over the dictionaries of `Languages`.
 * @param {String} DataDir The _shared/dictionary/data folder.
 * @param {Array} Languages Language codes to load.
 * @param {Map} Constants Parsed constants.toml.
 * @returns {Object} {Constants, Charset, Neighbours, Dicts}
 */
Dictionary_New(DataDir, Languages, Constants) {
	if !(Languages is Array)
		throw Error("Dictionary_New needs a list of languages.")
	Engine := { Constants: _Dictionary_CheckedConstants(Constants), DataDir: DataDir }
	Engine.Charset := Dictionary_LoadCharset(DataDir . "\charset.txt")
	Engine.Neighbours := Dictionary_LoadNeighbours(DataDir . "\keyboard_neighbours.txt")
	Engine.Dicts := Map()
	for Language in Languages
		Dictionary_AddLanguage(Engine, Language)
	return Engine
}

/**
 * Loads one more language into an engine: the layer loads one per timer turn.
 * @param {Object} Engine Dictionary_New's result.
 * @param {String} Language Language code.
 */
Dictionary_AddLanguage(Engine, Language) {
	Dict := Dictionary_LoadStore(Engine.DataDir . "\dictionaries\" . Language . ".txt")
	if Dict.Language !== Language
		throw Error("Dictionary " . Language . ".txt declares " . Dict.Language . ".")
	Engine.Dicts[Language] := Dict
}

/**
 * The languages whose dictionary file ships, read from sources.json as the
 * shared engine reads them.
 * @param {String} DataDir
 * @returns {Array} Sorted language codes.
 */
Dictionary_AvailableLanguages(DataDir) {
	Text := _Dictionary_ReadFile(DataDir . "\dictionaries\sources.json", "sources.json")
	Out := []
	Position := 1
	while (Found := RegExMatch(Text, '"language"\s*:\s*"([A-Za-z_]+)"', &Match, Position)) {
		Out.Push(Match[1])
		Position := Found + Match.Len
	}
	return _Dictionary_Sorted(Out)
}

/**
 * The matcher of the shipped exclusions (terminals, code editors) on one
 * platform. excluded_apps.json has the schema of _shared/data/secure_apps.json
 * and its identities: Windows process names compared without case, macOS
 * display names exactly, Linux lowercase fragments of the identity.
 * @param {String} DataDir
 * @param {String} Platform "windows", "macos" or "linux".
 * @returns {Func} Matches(Identity) → Boolean.
 */
Dictionary_ExcludedAppMatcher(DataDir, Platform) {
	if !_Dictionary_Holds(DICTIONARY_PLATFORMS, Platform)
		throw Error("Dictionary excluded apps: unknown platform " . Platform . ".")
	return Dictionary_AppMatcher(JsonParse(_Dictionary_ReadFile(DataDir . "\excluded_apps.json", "excluded_apps.json")),
		Platform)
}

/**
 * The matcher of an application list document (the shape of excluded_apps.json).
 * @param {Map} Document The parsed document, with its `apps`.
 * @param {String} Platform "windows", "macos" or "linux".
 * @returns {Func} (Identity) → Boolean
 */
Dictionary_AppMatcher(Document, Platform) {
	if !(Document is Map) || !Document.Has("apps") || !(Document["apps"] is Array) || !Document["apps"].Length
		throw Error("Dictionary excluded apps: the list declares no application.")
	Exact := Map(), Fragments := [], Seen := Map()
	for App in Document["apps"] {
		if !(App is Map) || !App.Has("id") || !(App["id"] is String) || App["id"] == "" || Seen.Has(App["id"])
			throw Error("Dictionary excluded apps: an application lacks a unique id.")
		Seen[App["id"]] := true
		for Name in DICTIONARY_PLATFORMS
			if !App.Has(Name) || !(App[Name] is Array)
				throw Error("Dictionary excluded apps: " . App["id"] . " lacks its " . Name . " list.")
		for Identity in App[Platform] {
			if !(Identity is String) || Identity == ""
				throw Error("Dictionary excluded apps: " . App["id"] . " holds an empty identity.")
			if Platform == "linux" {
				if Identity !== StrLower(Identity)
					throw Error("Dictionary excluded apps: Linux fragment " . Identity . " is not lowercase.")
				Fragments.Push(Identity)
			} else {
				Exact[Platform == "windows" ? StrLower(Identity) : Identity] := true
			}
		}
	}
	return _Dictionary_MatchesApp.Bind(Platform, Exact, Fragments)
}

_Dictionary_MatchesApp(Platform, Exact, Fragments, Identity) {
	if !(Identity is String) || Identity == ""
		return false
	if Platform == "macos"
		return Exact.Has(Identity)
	Lower := StrLower(Identity)
	if Platform == "windows"
		return Exact.Has(Lower)
	for Fragment in Fragments
		if InStr(Lower, Fragment, true)
			return true
	return false
}





; =============================
; =============================
; ======= 5/ Language policy ==
; =============================
; =============================

/**
 * The languages the layer works with in the window in front.
 * @param {Array} Selected The layer's languages (hotstrings.dictionary.languages).
 * @param {Array} Typed The languages typed in that window (typed_languages).
 * @param {Array} Available Languages with a dictionary.
 * @returns {Object} {Candidates, Guards, Autocorrect, Reason}; Reason "" when none.
 */
Dictionary_ActiveLanguages(Selected, Typed, Available) {
	Has := Map()
	for Language in Available
		Has[Language] := true
	Seen := Map(), Candidates := []
	for Language in Selected {
		if Has.Has(Language) && !Seen.Has(Language) {
			Seen[Language] := true
			Candidates.Push(Language)
		}
	}
	Result := { Candidates: _Dictionary_Sorted(Candidates), Guards: [], Autocorrect: true, Reason: "" }
	GuardSeen := Map(), Guards := []
	for List in [Selected, Typed] {
		for Language in List {
			if GuardSeen.Has(Language)
				continue
			GuardSeen[Language] := true
			if Has.Has(Language)
				Guards.Push(Language)
			else
				Result.Autocorrect := false, Result.Reason := "typed_language_without_dictionary"
		}
	}
	Result.Guards := _Dictionary_Sorted(Guards)
	if !Result.Candidates.Length
		Result.Autocorrect := false, Result.Reason := "no_language"
	return Result
}





; =============================
; =============================
; ======= 6/ Typed word =======
; =============================
; =============================

; Splits and classifies a typed word: {Chars, Lower, Word, Shape}, or "" with Reason.
_Dictionary_Read(Engine, Typed, &Reason) {
	if !(Typed is String) || Typed == "" {
		Reason := "empty"
		return ""
	}
	Chars := _Dictionary_Chars(Typed)
	Shape := Dictionary_CaseShape(Engine.Charset, Chars)
	if Shape == "" {
		Reason := "not_a_word"
		return ""
	}
	Lower := [], Word := ""
	ToLower := Engine.Charset.ToLower
	for Ch in Chars {
		L := ToLower[Ch]
		Lower.Push(L)
		Word .= L
	}
	return { Chars: Chars, Lower: Lower, Word: Word, Shape: Shape }
}

; Whether a read word exists in any of Languages.
_Dictionary_Exists(Engine, Word, Languages) {
	ShardKey := Word.Lower[1] . (Word.Lower.Length >= 2 ? Word.Lower[2] : "")
	for Language in Languages
		if Dictionary_Contains(_Dictionary_Dict(Engine, Language), Word.Word, ShardKey)
			return true
	return false
}

; The loaded dictionary of a language; a language the engine did not load is a caller bug.
_Dictionary_Dict(Engine, Language) {
	if !Engine.Dicts.Has(Language)
		throw Error("The dictionary of « " . Language . " » is not loaded.")
	return Engine.Dicts[Language]
}

; The highest zipf10 of a frequent word among Languages (first on a tie), or "".
_Dictionary_Frequency(Engine, Word, Languages, &BestLanguage := "") {
	Best := "", BestLanguage := ""
	for Language in Languages {
		Z := _Dictionary_Dict(Engine, Language).Frequent.Get(Word, "")
		if Z !== "" && (Best == "" || Z > Best)
			Best := Z, BestLanguage := Language
	}
	return Best
}





; =============================
; =============================
; ======= 7/ Correction =======
; =============================
; =============================

; Whether a candidate is at least MinZipf in one of several frequent tables.
_Dictionary_AnyAbove(Tables, Candidate, MinZipf) {
	for Table in Tables
		if Table.Get(Candidate, 0) >= MinZipf
			return true
	return false
}

; Keeps the cheapest cost of reaching a candidate.
_Dictionary_Record(Costs, Candidate, Cost) {
	Known := Costs.Get(Candidate, "")
	if Known == "" || Cost < Known
		Costs[Candidate] := Cost
}

; Every frequent candidate one edit away, with the cheapest cost of reaching it.
; A candidate is looked up as it is generated and dropped unless one table
; holds it at the floor or above (the best zipf10 among the languages decides,
; so one table at the floor is enough); only the few hits pay for their cost.
; The lookups stay inline, one Map read per candidate: a function call per
; candidate tripled the cost of an eight-letter word (measured).
_Dictionary_Edits(Engine, Lower, Alphabet, Languages) {
	C := Engine.Constants["correction"]
	Near := Engine.Neighbours, Folds := Engine.Charset.Folds
	Adjacent := C["cost_adjacent_substitution"], Doubled := C["cost_doubled_letter"]
	Other := C["cost_other_edit"], Transposition := C["cost_transposition"]
	MinZipf := C["min_candidate_zipf10"]
	Tables := []
	for Language in Languages
		Tables.Push(_Dictionary_Dict(Engine, Language).Frequent)
	; The shipped languages read their tables inline; a third one goes through a call.
	First := Tables.Length ? Tables[1] : Map()
	Second := Tables.Length >= 2 ? Tables[2] : 0
	Rest := Tables.Length > 2
	N := Lower.Length
	Prefix := [""], Suffix := []
	; Prefix[i + 1] holds the first i letters; Suffix[i] the letters from i on.
	loop N
		Prefix.Push(Prefix[A_Index] . Lower[A_Index])
	Suffix.Length := N + 1
	Suffix[N + 1] := ""
	I := N
	while I >= 1 {
		Suffix[I] := Lower[I] . Suffix[I + 1]
		I -= 1
	}
	Costs := Map()
	loop N {
		I := A_Index
		Ch := Lower[I]
		PrevCh := I > 1 ? Lower[I - 1] : ""
		NextCh := I < N ? Lower[I + 1] : ""
		NearCh := Near.Get(Ch, "")
		; Deletion: the typed letter I is extra.
		Candidate := Prefix[I] . Suffix[I + 1]
		if First.Get(Candidate, 0) >= MinZipf || (Second && (Second.Get(Candidate, 0) >= MinZipf || (Rest && _Dictionary_AnyAbove(Tables, Candidate, MinZipf)))) {
			if Ch == PrevCh || Ch == NextCh
				Cost := Doubled
			else if IsObject(NearCh) && ((PrevCh != "" && NearCh.Has(PrevCh)) || (NextCh != "" && NearCh.Has(NextCh)))
				Cost := Adjacent
			else
				Cost := Other
			_Dictionary_Record(Costs, Candidate, Cost)
		}
		; Transposition of letters I and I + 1.
		if I < N && Ch !== NextCh {
			Candidate := Prefix[I] . NextCh . Ch . Suffix[I + 2]
			if First.Get(Candidate, 0) >= MinZipf || (Second && (Second.Get(Candidate, 0) >= MinZipf || (Rest && _Dictionary_AnyAbove(Tables, Candidate, MinZipf))))
				_Dictionary_Record(Costs, Candidate, Transposition)
		}
		; Substitution of letter I.
		Head := Prefix[I], Tail := Suffix[I + 1]
		for Letter in Alphabet {
			Candidate := Head . Letter . Tail
			if Letter !== Ch && (First.Get(Candidate, 0) >= MinZipf || (Second && (Second.Get(Candidate, 0) >= MinZipf || (Rest && _Dictionary_AnyAbove(Tables, Candidate, MinZipf)))))
				_Dictionary_Record(Costs, Candidate,
					((IsObject(NearCh) && NearCh.Has(Letter)) || Folds[Ch] == Folds.Get(Letter, "")) ? Adjacent : Other)
		}
	}
	; Insertion before letter I (I = N + 1: at the end).
	loop N + 1 {
		I := A_Index
		Head := Prefix[I], Tail := Suffix[I]
		for Letter in Alphabet {
			Candidate := Head . Letter . Tail
			if First.Get(Candidate, 0) >= MinZipf || (Second && (Second.Get(Candidate, 0) >= MinZipf || (Rest && _Dictionary_AnyAbove(Tables, Candidate, MinZipf))))
				_Dictionary_Record(Costs, Candidate,
					((I > 1 && Letter == Lower[I - 1]) || (I <= N && Letter == Lower[I])) ? Doubled : Other)
		}
	}
	return Costs
}

/**
 * The most frequent longer word that letters start: the user may have stopped
 * before its end.
 * @param {Object} Engine Dictionary_New's result.
 * @param {String} Key Folded typed word.
 * @param {Array} Languages The candidate languages.
 * @param {VarRef} BestZ Its zipf10, or "".
 * @returns {String} "" when no longer word starts so.
 */
_Dictionary_UnfinishedWord(Engine, Key, Languages, &BestZ) {
	BucketKey := SubStr(Key, 1, Engine.Constants["build"]["completion_bucket_length"])
	KeyLength := StrLen(Key), Best := "", BestZ := ""
	for Language in Languages {
		Dict := _Dictionary_Dict(Engine, Language)
		Bucket := Dictionary_Bucket(Dict, BucketKey)
		if !IsObject(Bucket)
			continue
		for Index, Longer in Bucket.Keys {
			if StrLen(Longer) > KeyLength && SubStr(Longer, 1, KeyLength) == Key {
				Z := Dict.Frequent[Bucket.Words[Index]]
				if BestZ == "" || Z > BestZ
					Best := Bucket.Words[Index], BestZ := Z
				break
			}
		}
	}
	return Best
}

/**
 * The correction of a finished word.
 * @param {Object} Engine Dictionary_New's result.
 * @param {String} Typed The word as typed, without its end character.
 * @param {Object} Active Dictionary_ActiveLanguages's result.
 * @param {VarRef} Reason Why there is none ("" when there is one).
 * @returns {Object|String} {Output, Erase, Kind, Language}, or "".
 */
Dictionary_Correct(Engine, Typed, Active, &Reason := "") {
	Reason := ""
	if !Active.Autocorrect {
		Reason := Active.Reason
		return ""
	}
	C := Engine.Constants["correction"]
	Word := _Dictionary_Read(Engine, Typed, &Reason)
	if !IsObject(Word)
		return ""
	N := Word.Lower.Length
	if N < C["min_word_length"] {
		Reason := "too_short"
		return ""
	}
	if _Dictionary_Exists(Engine, Word, Active.Guards) {
		Reason := "known_word"
		return ""
	}

	; 1. Accent restoration, decided by the build.
	Key := Dictionary_Fold(Engine.Charset, Word.Lower)
	Best := "", BestZ := "", BestLanguage := ""
	for Language in Active.Candidates {
		Dict := _Dictionary_Dict(Engine, Language)
		Restored := Dictionary_Accent(Dict, Key)
		if Restored != "" {
			Z := Dict.Frequent.Get(Restored, 0)
			if BestZ == "" || Z > BestZ
				Best := Restored, BestZ := Z, BestLanguage := Language
		}
	}
	if Best != ""
		return { Output: Dictionary_ApplyCase(Engine.Charset, Best, Word.Shape), Erase: Word.Chars.Length,
			Kind: "accent", Language: BestLanguage, Category: Engine.Constants["ledger"]["category"],
			Section: Engine.Constants["ledger"]["correction_section"] }

	; 2. One edit away.
	if N < C["min_edit_word_length"] {
		Reason := "no_candidate"
		return ""
	}
	Alphabet := [], Seen := Map()
	for Language in Active.Candidates
		for Letter in _Dictionary_Dict(Engine, Language).AlphabetChars
			if !Seen.Has(Letter)
				Seen[Letter] := true, Alphabet.Push(Letter)
	First := "", FirstScore := "", FirstLanguage := "", SecondScore := ""
	for Candidate, Cost in _Dictionary_Edits(Engine, Word.Lower, Alphabet, Active.Candidates) {
		Z := _Dictionary_Frequency(Engine, Candidate, Active.Candidates, &Language)
		if Z == "" || Z < C["min_candidate_zipf10"]
			continue
		Score := Z - Cost
		if FirstScore == "" || Score > FirstScore || (Score == FirstScore && StrCompare(Candidate, First, true) < 0) {
			if FirstScore != ""
				SecondScore := FirstScore
			First := Candidate, FirstScore := Score, FirstLanguage := Language
		} else if SecondScore == "" || Score > SecondScore {
			SecondScore := Score
		}
	}
	if FirstScore == "" {
		Reason := "no_candidate"
		return ""
	}
	if SecondScore != "" && FirstScore - SecondScore < C["edit_margin_zipf10"] {
		Reason := "ambiguous"
		return ""
	}
	; « bonj » is « bonjour » cut short rather than « bon » or « bons ».
	Longer := _Dictionary_UnfinishedWord(Engine, Key, Active.Candidates, &LongerZ)
	if Longer != "" && Longer !== First && FirstScore - (LongerZ - C["cost_unfinished"]) < C["edit_margin_zipf10"] {
		Reason := "unfinished"
		return ""
	}
	return { Output: Dictionary_ApplyCase(Engine.Charset, First, Word.Shape), Erase: Word.Chars.Length,
		Kind: "edit", Language: FirstLanguage, Category: Engine.Constants["ledger"]["category"],
		Section: Engine.Constants["ledger"]["correction_section"] }
}





; =============================
; =============================
; ======= 8/ Completion =======
; =============================
; =============================

/**
 * The completion of a word being typed.
 * @param {Object} Engine Dictionary_New's result.
 * @param {String} Typed The letters typed so far.
 * @param {Object} Active Dictionary_ActiveLanguages's result.
 * @param {VarRef} Reason Why there is none ("" when there is one).
 * @returns {Object|String} {Output, Erase, Suffix, Language}; Suffix "" when the
 *   typed accents differ and the prefix must be erased. "" when none.
 */
Dictionary_Complete(Engine, Typed, Active, &Reason := "", Memory := "") {
	Reason := ""
	C := Engine.Constants["completion"]
	Word := _Dictionary_Read(Engine, Typed, &Reason)
	if !IsObject(Word)
		return ""
	if Word.Lower.Length < C["min_prefix_length"] {
		Reason := "too_short"
		return ""
	}
	if !Active.Candidates.Length {
		Reason := "no_language"
		return ""
	}
	Key := Dictionary_Fold(Engine.Charset, Word.Lower)
	KeyLength := StrLen(Key)
	BucketKey := SubStr(Key, 1, Engine.Constants["build"]["completion_bucket_length"])
	MinLength := KeyLength + C["min_extra_letters"]
	Best := "", BestZ := "", BestLanguage := ""
	for Language in Active.Candidates {
		Dict := _Dictionary_Dict(Engine, Language)
		Bucket := Dictionary_Bucket(Dict, BucketKey)
		if !IsObject(Bucket)
			continue
		Keys := Bucket.Keys, Words := Bucket.Words
		for Index, K in Keys {
			if StrLen(K) >= MinLength && SubStr(K, 1, KeyLength) == Key && Words[Index] !== Word.Word {
				Z := Dict.Frequent.Get(Words[Index], "")
				if Z == ""
					throw Error("Dictionary " . Language . ": completion « " . Words[Index] . " » is not a frequent word.")
				if BestZ == "" || Z > BestZ
					Best := Words[Index], BestZ := Z, BestLanguage := Language
				break
			}
		}
	}
	if Best != "" && BestZ < C["min_zipf10"]
		Best := "", BestZ := ""
	Personal := "", PersonalScore := 0
	if IsObject(Memory)
		Personal := DictionaryPersonal_Best(Engine, Typed, Key, Memory, Active, Best, BestZ, &PersonalScore)
	if Best == "" && Personal == "" {
		Reason := "no_candidate"
		return ""
	}
	Own := _Dictionary_Frequency(Engine, Word.Word, Active.Guards)
	if Personal != ""
		IsPrefixAhead := DictionaryPersonal_Expected(Engine, Own, _DictionaryPersonal_Times(Memory, Word.Word)) >= PersonalScore
	else
		IsPrefixAhead := Own !== "" && Own >= BestZ
	if IsPrefixAhead {
		Reason := "prefix_is_more_frequent"
		return ""
	}
	if Personal != ""
		Output := Learned_Dress(Engine.Charset, Typed, Personal), BestLanguage := ""
	else
		Output := Dictionary_ApplyCase(Engine.Charset, Best, Word.Shape)
	Suffix := SubStr(Output, 1, StrLen(Typed)) == Typed ? SubStr(Output, StrLen(Typed) + 1) : ""
	return { Output: Output, Erase: Word.Chars.Length, Suffix: Suffix, Language: BestLanguage,
		Category: Engine.Constants["ledger"]["category"], Section: Engine.Constants["ledger"]["completion_section"] }
}
