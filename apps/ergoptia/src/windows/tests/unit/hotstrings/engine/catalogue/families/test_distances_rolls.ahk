; tests/unit/hotstrings/engine/catalogue/families/test_distances_rolls.ahk

; ==============================================================================
; MODULE: Distance Reduction, Same-Finger and Roll Hotstrings
; DESCRIPTION:
; What a user of the shipped layout extension reads on screen after typing each
; comma, dead-key and roll sequence, with only its own switch on, and what stays
; as typed when the switch is off. The delay the user gives a section reaches
; every one of its sequences.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/helpers.ahk
#Include ../../../../../../hotstrings/engine/catalogue/distances.ahk

; A delay no section has by itself, so a rule reading another section shows.
global _DRT_USER_DELAY := 1.25





; =============================
; =============================
; ======= 1/ Typing bed =======
; =============================
; =============================

; The switches of the three families, all off but the ones named « group.section ».
_DRT_Switches(Enabled) {
	Switches := ManifestBuildFeaturesMap()
	Groups := Switches["hotstrings"]
	for Group in ["distances_reduction", "sfbs_reduction", "rolls"]
		for Section, Node in Groups[Group]
			Groups[Group][Section] := Map("enabled", false)
	Groups["french_magickey"]["abbreviations_everyday"] := Map("enabled", false)
	for Name in Enabled {
		Parts := StrSplit(Name, ".")
		Groups[Parts[1]][Parts[2]] := Map("enabled", true)
	}
	return Switches
}

; Registers the families with some switches on, the user's delay on the sections given.
_DRT_Load(Enabled, Spacing, Delayed := "") {
	global Features, SpaceAroundSymbols, _HotstringsOverrides
	Features := _DRT_Switches(Enabled)
	SpaceAroundSymbols := Spacing
	_HotstringsOverrides := Map()
	if Delayed != "" {
		Parts := StrSplit(Delayed, ".")
		Entry := _HotstringsNewOverrideEntry()
		Entry.Sections[Parts[2]] := _HotstringsNewOverrideEntry()
		Entry.Sections[Parts[2]].Delay := _DRT_USER_DELAY
		_HotstringsOverrides[Parts[1]] := Entry
	}
	HotstringsResolveBumpGen()
	HSE_TestReset()
	_HS_RegisterDistancesAndRolls()
}

; Types a text and returns what the screen shows. Fired receives the last
; rule that acted. An output made of keys is returned as « keys:<output> ».
_DRT_Type(Text, &Fired := 0) {
	global HSE_Buffer, HSE_LastEndChar, LastSentCharacterKeyTime
	Fired := 0
	; A final output leaves the matcher's buffer, not the screen.
	Screen := ""
	HSE_FeedReset(true)
	LastSentCharacterKeyTime := Map()
	for Char in StrSplit(Text) {
		LastSentCharacterKeyTime[Char] := A_TickCount
		Screen .= Char
		Match := HSE_FeedChar(Char)
		if !IsObject(Match)
			continue
		Decision := _HSE_PrepareDispatchDecision(Match, HSE_Buffer, HSE_LastEndChar)
		if !IsObject(Decision)
			continue
		Fired := Match
		if !Decision.OnlyText
			return "keys:" . Decision.Replacement
		Screen := SubStr(Screen, 1, StrLen(Screen) - Match.Length) . Decision.Replacement
		HSE_ApplyExpansion(Match, Decision.Replacement, HSE_LastEndChar)
	}
	return Screen
}

; Runs Body with the routes of the shipped extension and puts every global back.
_DRT_WithShippedExtension(Body) {
	global Features, SpaceAroundSymbols, LastSentCharacterKeyTime
	Saved := [Features, SpaceAroundSymbols, LastSentCharacterKeyTime]
	try _EHX_WithRoutes(_LCT_RegistryDir(), (*) => Body.Call())
	finally {
		Features := Saved[1], SpaceAroundSymbols := Saved[2], LastSentCharacterKeyTime := Saved[3]
		HotstringsResolveBumpGen()
		HSE_TestReset()
	}
}

_DRT_AssertTyped(Expected, Typed, Message) {
	Got := _DRT_Type(Typed)
	AssertTrue(Got == Expected, Message . ": « " . Typed . " » gives « " . Got . " » instead of « " . Expected . " »")
}





; =====================================
; =====================================
; ======= 2/ One switch at once =======
; =====================================
; =====================================

; Each switch with the sequences it owns: what is typed, what is read.
_DRT_Switched() {
	return [
		["distances_reduction.qu", "", ["qa", "qua", "qe", "que"]],
		["distances_reduction.e_circumflex_e", "", ["êe", "œ"]],
		["distances_reduction.comma_j", "distancesreduction.comma_j",
			[",à", "j", ",a", "ja", ",e", "je", ",é", "jé", ",i", "ji", ",o", "jo", ",u", "ju", ",ê", "ju", ",'", "j'"]],
		["distances_reduction.comma_far_letters", "distancesreduction.comma_far_letters",
			[",è", "z", ",y", "k", ",c", "ç", ",x", "où", ",s", "q"]],
		["sfbs_reduction.comma", "", [",t", "pt", ",d", "ds"]],
		["sfbs_reduction.e_circ", "", ["éê", "eo"]],
		["sfbs_reduction.e_grave", "", ["yè", "â", "èy", "aî"]],
		["sfbs_reduction.bu", "sfbsreduction.bu", ["à★", "bu", "àu", "ub"]],
		["sfbs_reduction.i_e_acute", "sfbsreduction.i_e_acute", ["àé", "éi", "éà", "ié"]],
		["rolls.close_chevron_tag", "", ["<@", "</"]],
		["rolls.ez", "", ["eé", "ez"]],
		["rolls.comment_open", "", ['\"', "/*"]],
		["rolls.comment_close", "", ['"\', "*/"]],
		["rolls.hashtag_parenthesis", "", ["#(", '")']],
		["rolls.hashtag_open_bracket", "", ["#[", '"]']],
		["rolls.hashtag_close_bracket", "", ["#]", '"]']],
		["rolls.hc", "", ["hc", "wh"]],
		["rolls.assign", "rolls.assign", ["a #ç", "a:=", "a #!", "a:=", "a#ç", "a:=", "a#!", "a:="]],
		["rolls.not_equal", "rolls.not_equal", ["a ç#", "a!=", "a !#", "a!=", "aç#", "a!=", "a!#", "a!="]],
		["rolls.sx", "", ["sx", "sk"]],
		["rolls.cx", "", ["cx", "ck"]],
		["rolls.equal_string", "rolls.equal_string", ["a [)", 'keys:=""{Left}', "a[)", 'keys:=""{Left}']],
		["rolls.english_negation", "rolls.english_negation", ["dont'", "don't"]],
		["rolls.left_arrow", "rolls.left_arrow", ["a =+", "a➜", "a=+", "a➜"]],
		["rolls.assign_arrow_equal_right", "rolls.assign_arrow_equal_right", ["a $=", "a=>", "a$=", "a=>"]],
		["rolls.assign_arrow_equal_left", "rolls.assign_arrow_equal_left", ["a =$", "a<=", "a=$", "a<="]],
		["rolls.assign_arrow_minus_right", "rolls.assign_arrow_minus_right", ["a +?", "a->", "a+?", "a->"]],
		["rolls.assign_arrow_minus_left", "rolls.assign_arrow_minus_left", ["a ?+", "a<-", "a?+", "a<-"]],
		["rolls.ct", "", ["p'", "ct"]],
		["rolls.english_words", "", ["alp'", "alp'"]]]
}

_DRT_EachSwitchAlone() {
	_DRT_WithShippedExtension(Body)
	Body() {
		for Row in _DRT_Switched() {
			_DRT_Load([Row[1]], "", Row[2])
			loop Row[3].Length // 2 {
				Typed := Row[3][A_Index * 2 - 1]
				_DRT_AssertTyped(Row[3][A_Index * 2], Typed, Row[1])
				_DRT_Type(Typed, &Fired)
				; A rule that keeps the English word as typed acts without any edit.
				if (Row[2] != "")
					AssertEqual(_DRT_USER_DELAY, Fired.TimeActivationSeconds,
						Row[1] . ": « " . Typed . " » waits the delay the user gave its section")
			}
			if (Row[1] == "rolls.equal_string") {
				_DRT_Type("a [)", &Fired)
				AssertEqual(3, Fired.Length, "the space before the roll goes with it")
			}
			if (Row[1] == "rolls.english_words")
				AssertTrue(HSE_Size() > 0, "the kept English words are loaded")
		}
	}
}
Test("distances and rolls: each switch gives its own sequences, with the user's delay (distances-rolls)",
	_DRT_EachSwitchAlone)

_DRT_NothingWhenOff() {
	_DRT_WithShippedExtension(Body)
	Body() {
		_DRT_Load([], "")
		AssertEqual(0, HSE_Size(), "no switch, no rule")
		for Row in _DRT_Switched()
			loop Row[3].Length // 2 {
				Typed := Row[3][A_Index * 2 - 1]
				_DRT_AssertTyped(Typed, Typed, Row[1] . " is off")
			}
	}
}
Test("distances and rolls: every sequence stays as typed with the switches off (distances-rolls)",
	_DRT_NothingWhenOff)

_DRT_Measured() {
	Marks := []
	_DRT_WithShippedExtension(() => _HUI_With([[BootProfile_Mark, (Step) => Marks.Push(Step)]], () => _DRT_Load([], "")))
	AssertExact("HS sub: distances/SFBs/rolls registered", _HUI_Join(Marks))
}
Test("distances and rolls: the start is measured once they are loaded (distances-rolls)", _DRT_Measured)





; ====================================
; ====================================
; ======= 3/ Special sequences =======
; ====================================
; ====================================

; With « spaces around symbols », an operator roll brings its own two spaces.
_DRT_SpacedSymbols() {
	Rows := Map(
		"distances_reduction.comma_far_letters", [",x", "où "],
		"rolls.assign", ["a#ç", "a := "],
		"rolls.not_equal", ["aç#", "a != "],
		"rolls.equal_string", ["a[)", 'keys: = ""{Left}'],
		"rolls.left_arrow", ["a=+", "a ➜ "],
		"rolls.assign_arrow_equal_right", ["a$=", "a => "],
		"rolls.assign_arrow_equal_left", ["a=$", "a <= "],
		"rolls.assign_arrow_minus_right", ["a+?", "a -> "],
		"rolls.assign_arrow_minus_left", ["a?+", "a <- "])
	_DRT_WithShippedExtension(Body)
	Body() {
		for Name, Row in Rows {
			_DRT_Load([Name], " ")
			_DRT_AssertTyped(Row[2], Row[1], Name)
		}
	}
}
Test("rolls: the operators take spaces around them when the user wants them (distances-rolls)",
	_DRT_SpacedSymbols)

; Shift+comma types a no-break space and « ; » or « : »: the J comes in capitals.
_DRT_ShiftedCommaGivesCapitalJ() {
	Letters := ["à", "J", "a", "Ja", "e", "Je", "é", "Jé", "i", "Ji", "o", "Jo", "u", "Ju", "ê", "Ju",
		"A", "JA", "E", "JE", "É", "JÉ", "I", "JI", "O", "JO", "U", "JU", "Ê", "JU", "À", "J", "'", "J'", "’", "J'"]
	Commas := [Chr(0x202F) . Chr(0x3B), Chr(0x202F) . ":", Chr(0xA0) . Chr(0x3B), Chr(0xA0) . ":", Chr(0x3B)]
	_DRT_WithShippedExtension(Body)
	Body() {
		_DRT_Load(["distances_reduction.comma_j"], "", "distancesreduction.comma_j")
		for Comma in Commas
			loop Letters.Length // 2 {
				Typed := "a" . Comma . Letters[A_Index * 2 - 1]
				_DRT_AssertTyped("a" . Letters[A_Index * 2], Typed, "shifted comma")
				_DRT_Type(Typed, &Fired)
				AssertEqual(_DRT_USER_DELAY, Fired.TimeActivationSeconds, "the section's delay for " . Typed)
			}
		_DRT_AssertTyped("a:a", "a:a", "a bare colon is no comma")
	}
}
Test("distances: Shift+comma gives the J in capitals, alone or with its vowel (distances-rolls)",
	_DRT_ShiftedCommaGivesCapitalJ)

; « mà★ » and its phrases win over « à★ », which only gives « bu ».
_DRT_UpdatePhrases() {
	_DRT_WithShippedExtension(Body)
	Body() {
		_DRT_Load(["sfbs_reduction.bu", "french_magickey.abbreviations_everyday"], "")
		for Typed, Expected in Map("il a mà★", "il a mis à jour", "la mà★", "la mise à jour",
				"ta mà★", "ta mise à jour", "ma mà★", "ma mise à jour", "une mà★", "une mise à jour",
				"les mà★", "les mises à jour", "mà★", "mettre à jour", "mià★", "mise à jour",
				"pià★", "pièce jointe", "tà★", "toujours",
				; Inside a longer word only « à★ » applies.
				"xla mà★", "xla mettre à jour", "xmà★", "xmbu", "xmià★", "xmibu", "xpià★", "xpibu", "xtà★", "xtbu",
				"xta mà★", "xta mettre à jour", "xma mà★", "xma mettre à jour", "xil a mà★", "xil a mettre à jour")
			_DRT_AssertTyped(Expected, Typed, "everyday abbreviation")
		for Lonely in ["sfbs_reduction.bu", "french_magickey.abbreviations_everyday"] {
			_DRT_Load([Lonely], "")
			_DRT_AssertTyped(Lonely == "sfbs_reduction.bu" ? "mbu" : "mà★", "mà★", "with " . Lonely . " alone")
		}
	}
}
Test("distances: « mà★ » and its phrases come before « à★ » (distances-rolls)", _DRT_UpdatePhrases)

; « éà★ » must give « ébu », not « iéé »: it needs both switches.
_DRT_AcuteThenBu() {
	_DRT_WithShippedExtension(Body)
	Body() {
		_DRT_Load(["sfbs_reduction.bu", "sfbs_reduction.i_e_acute"], "", "sfbsreduction.bu")
		_DRT_AssertTyped("ébu", "éà★", "both switches")
		_DRT_Type("éà★", &Fired)
		AssertEqual(_DRT_USER_DELAY, Fired.TimeActivationSeconds, "it follows the delay of « à★ »")
		_DRT_Load(["sfbs_reduction.i_e_acute"], "")
		_DRT_AssertTyped("ié★", "éà★", "without « à★ »")
		_DRT_Load(["sfbs_reduction.bu"], "")
		_DRT_AssertTyped("ié★", "ié★", "without the acute reduction")
	}
}
Test("distances: « éà★ » gives « ébu » when both reductions are on (distances-rolls)", _DRT_AcuteThenBu)

; The dead key composes the vowels, and keeps « œ » and « être » for others.
_DRT_CircumflexDeadKey() {
	global DeadkeyMappingCircumflex
	Saved := DeadkeyMappingCircumflex
	DeadkeyMappingCircumflex := Map()
	DeadkeyMappingCircumflex.CaseSense := "On"
	for Letter, Composed in ["a", "à", "i", "o", "u", "s", "e", "E", "t", "T", "x"]
		DeadkeyMappingCircumflex[Composed] := "<" . Composed . ">"
	try _DRT_WithShippedExtension(Body)
	finally DeadkeyMappingCircumflex := Saved
	Body() {
		Symbols := []
		_HUI_With([[CreateDeadkeyHotstring, (Key, *) => Symbols.Push(Key)]], () => _DRT_Load(["distances_reduction.dead_key_e_circumflex"], ""))
		AssertExact("x", _HUI_Join(Symbols, " "), "a letter is no symbol: it has its own rule")
		_DRT_Load(["distances_reduction.dead_key_e_circumflex"], "", "distancesreduction.dead_key_e_circumflex")
		for Letter in ["a", "à", "i", "o", "u", "s"] {
			_DRT_AssertTyped("<" . Letter . ">", "ê" . Letter, "dead key")
			_DRT_Type("ê" . Letter, &Fired)
			AssertEqual(_DRT_USER_DELAY, Fired.TimeActivationSeconds, "the dead key's own delay for " . Letter)
		}
		for Letter in ["e", "E", "t", "T"] {
			HSE_FeedReset(true)
			HSE_FeedChar("ê")
			AssertEqual("", HSE_FeedChar(Letter), "« ê" . Letter . " » is left to « œ » and « être »")
		}
		HSE_FeedReset(true)
		HSE_FeedChar("ê")
		Symbol := HSE_FeedChar("x")
		AssertTrue(IsObject(Symbol) && Symbol.HasOwnProp("RawCallback"), "a symbol key decides as it is typed")
		AssertEqual("distancesreduction.dead_key_e_circumflex", Symbol.Group, "and follows its section's switch")
		AssertEqual(_DRT_USER_DELAY, Symbol.TimeActivationSeconds)
		AssertTrue(Symbol.SupportsPreparation, "the preview may ask it without typing")
		_LSCResetFrom([" ", "ê", "x"])
		LastSentCharacterKeyTime["ê"] := A_TickCount
		Verdict := Symbol.Callback.Call("", true)
		AssertEqual("<x>", Verdict.Ins, "it composes its own symbol")
		_DRT_Load([], "")
		_DRT_AssertTyped("êa", "êa", "the dead key is off")
	}
}
Test("distances: the ê dead key composes its letters and leaves « œ » and « être » (distances-rolls)",
	_DRT_CircumflexDeadKey)
