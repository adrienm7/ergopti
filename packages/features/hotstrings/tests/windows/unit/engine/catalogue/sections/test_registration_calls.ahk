; tests/unit/hotstrings/engine/catalogue/sections/test_registration_calls.ahk

; ==============================================================================
; MODULE: Which Hotstring Sections Load, and in What Order
; DESCRIPTION:
; Each switch loads its own section, in the order of its file, with its own
; options. At the start the autocorrection and the emojis wait until the driver
; is ready, unless a section is not kept ready: then all of them load at once.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Traced loading =======
; =================================
; =================================

; Options as « name=value », lists in brackets.
_RGC_Options(Options) {
	Text := ""
	for Name, Value in Options
		Text .= (Text == "" ? "" : ",") . Name . "=" . (Value is Array ? "[" . _HUI_Join(Value, ",") . "]" : Value)
	return "(" . Text . ")"
}

; Every step of a registration, noted in Calls instead of done.
_RGC_Fakes(Calls, Cached := 0, Refusal := "") {
	Load(Category, Section, Node, Options := Map()) => Calls.Push("load " . Category . "." . Section . Node["id"] . _RGC_Options(Options))
	Ready(Category, Section, Node, Options := Map()) => Cached && Section != Cached ? Category . "." . Section . Node["id"] . _RGC_Options(Options) : 0
	Whole(Category, Sections) {
		Text := Category
		for Name, Node in Sections
			Text .= " " . Name . Node["id"]
		return Text
	}
	Make(Flags, Trigger, Output, Options) => Calls.Push("make " . Flags . " " . Trigger . " " . Output . " " . _RGC_Options(Options))
	Log(Level) => (Tag, Text, Values*) => Calls.Push(Level . " " . Tag . ": " . Format(Text, Values*))
	return [[LoadHotstringsSection, Load], [LoadHotstringsCategory, (Args*) => Calls.Push("load all " . Whole(Args*))], [HotstringsSectionCachedRows, Ready],
		[HotstringsCategoryCachedRows, (Args*) => Cached && Cached != "all" ? "all " . Whole(Args*) : 0], [CreateHotstring, Make], [CreateCaseSensitiveHotstrings, Make],
		[HSE_DeferRegistration, (Name, Steps) => Calls.Push("later " . Name . ": " . _HUI_Join(Steps, "; "))], [HotstringsCommonAdmissionRefusal, (Tree) => Tree == Features ? Refusal : "x"],
		[LoggerError, Log("ERROR")], [LoggerInfo, Log("INFO")], [LoggerWarn, Log("WARN")], [HotstringCategoryLogName, (Name) => "<" . Name . ">"], [BootProfile_Mark, (*) => 0]]
}

; Runs Body over a feature map of « group.section » switches; a « ! » before a name turns it off.
_RGC_With(Names, Body, Fakes*) {
	global Features
	Saved := Features, Tree := Map()
	for Name in Names {
		Off := SubStr(Name, 1, 1) == "!", Parts := StrSplit(LTrim(Name, "!"), ".")
		if !Tree.Has(Parts[1])
			Tree[Parts[1]] := Map()
		Tree[Parts[1]][Parts[2]] := Map("enabled", !Off, "id", A_Index)
	}
	Features := Map("hotstrings", Tree)
	try return _HUI_With(Fakes, Body)
	finally Features := Saved
}

; The registration steps as one text.
_RGC_Steps(Calls) {
	Text := _HUI_Join(Calls, " | "), Calls.Length := 0
	return Text
}

_RGC_Declared() {
	Orders := Map("magickey", ["-", "a", "-", "b", "off", "skipped"], "none", [])
	Calls := [], Fakes := _RGC_Fakes(Calls)
	Fakes.Push([ReadTomlSectionsOrder, (Category) => Orders[Category]])
	_RGC_With(["magic_key.a", "magic_key.b", "!magic_key.off", "magic_key.skipped", "other.a"], Body, Fakes*)
	Body() {
		AssertExact("a b off skipped", _HUI_Join(HotstringsDeclaredSections("magickey"), " "))
		AssertExact("", _HUI_Join(HotstringsDeclaredSections("none")))
		AssertExact("magic_key french_magickey Magickey", HotstringsFeatureGroup("magickey") . " " . HotstringsFeatureGroup("french_magickey") . " " . HotstringsFeatureGroup("Magickey"))
		AssertExact("5", String(HotstringsSectionFeature("other", "a")["id"]))
		for Row in [["none", "a"], ["other", "b"]]
			AssertExact("Error: Hotstring section " . Row[1] . "." . Row[2] . " has no feature row.", _EXP_Answer(HotstringsSectionFeature.Bind(Row*)))
		After := { Rows: [1, 2], Register: (Rows) => Calls.Push("after " . _HUI_Join(Rows, ",")) }
		HotstringsRegisterDeclaredSections("magickey", Map("magickey.skipped", 1), Map("magickey.a", After, "magickey.off", After, "magickey.skipped", After))
		AssertExact("load magickey.a1() | after 1,2 | load magickey.b2()", _RGC_Steps(Calls))
	}
	Packs := [Map("id", "french", "categories", ["words", "magickey"]), Map("id", "english", "categories", ["words", "Words"])]
	_HUI_With([[HotstringsLanguagePacks, () => Packs]], () => AssertExact("french_words english_words / french_magickey / ",
		_HUI_Join(HotstringsLanguageCategoriesOfStem("words"), " ") . " / " . _HUI_Join(HotstringsLanguageCategoriesOfStem("magickey"), " ") . " / " . _HUI_Join(HotstringsLanguageCategoriesOfStem("none"))))
}
Test("section loading: a file's sections load in its order (section-loading)", _RGC_Declared)





; =================================
; =================================
; ======= 2/ Autocorrection =======
; =================================
; =================================

_RGC_Autocorrection() {
	Calls := [], Orders := Map("french_autocorrection", ["a", "elision", "off"], "english_autocorrection", ["b"], "autocorrection", ["names", "-", "caps"])
	Names := ["french_autocorrection.a", "french_autocorrection.elision", "!french_autocorrection.off", "english_autocorrection.b", "autocorrection.names", "!autocorrection.caps"]
	Guard := { Rows: ["g"], Register: (Rows) => Calls.Push("guards " . Rows[1]) }
	Run(Cached, Refusal, Later, Only := Names) {
		Fakes := _RGC_Fakes(Calls, Cached, Refusal)
		Fakes.Push([ReadTomlSectionsOrder, (Category) => Orders[Category]], [HotstringsLanguageCategoriesOfStem, (Stem) => Stem == "autocorrection" ? ["french_autocorrection", "english_autocorrection"] : []],
			[_HS_AutocorrectionCompanions, () => Map("french_autocorrection.elision", "guards", "french_autocorrection.off", "never")])
		if !Later
			Fakes[Fakes.Length] := [_HS_AutocorrectionCompanions, () => Map("french_autocorrection.elision", Guard)]
		_RGC_With(Only, () => _HS_RegisterAutocorrection(Later), Fakes*)
		return _RGC_Steps(Calls)
	}
	Now := "load french_autocorrection.a1() | load french_autocorrection.elision2() | guards g | load english_autocorrection.b4() | "
	AssertExact(Now . "load all autocorrection caps6 names5", Run(0, "", false))
	AssertExact(Now . "ERROR Hotstrings: not now", Run(0, "not now", false))
	Queue := "later Autocorrection hotstrings: french_autocorrection.a1(); french_autocorrection.elision2(); guards; english_autocorrection.b4()"
	AssertExact(Queue . "; all autocorrection caps6 names5", Run("none", "", true))
	AssertExact("ERROR Hotstrings: not now | " . Queue, Run("none", "not now", true))
	AssertExact("ERROR Hotstrings: not now", Run("none", "not now", true, ["!french_autocorrection.a", "!french_autocorrection.elision", "!french_autocorrection.off", "!english_autocorrection.b"]))
}
Test("section loading: the autocorrection waits until the driver is ready (section-loading)", _RGC_Autocorrection)

_RGC_AutocorrectionNotKept() {
	Calls := [], Orders := Map("french_autocorrection", ["a", "b"], "autocorrection", ["names"])
	for Missing, Told in Map("b", "<french_autocorrection>.b", "all", "<autocorrection>") {
		Fakes := _RGC_Fakes(Calls, Missing)
		Fakes.Push([ReadTomlSectionsOrder, (Category) => Orders[Category]], [HotstringsLanguageCategoriesOfStem, (Stem) => ["french_autocorrection"]])
		Answer := _RGC_With(["french_autocorrection.a", "french_autocorrection.b", "autocorrection.names"], _HS_DeferAutocorrection, Fakes*)
		AssertTrue(Answer == false)
		AssertExact("INFO Hotstrings: [" . Told . "] is not served by the cache: the autocorrection sections load before ready.", _RGC_Steps(Calls))
	}
	Fakes := _RGC_Fakes(Calls, "b")
	Fakes.Push([ReadTomlSectionsOrder, (Category) => Orders[Category]], [HotstringsLanguageCategoriesOfStem, (Stem) => ["french_autocorrection"]])
	_RGC_With(["french_autocorrection.a", "french_autocorrection.b", "autocorrection.names"], () => _HS_RegisterAutocorrection(true), Fakes*)
	AssertContains(_RGC_Steps(Calls), " | load french_autocorrection.a1() | load french_autocorrection.b2() | load all autocorrection names3")
}
Test("section loading: a section that is not kept ready loads at once (section-loading)", _RGC_AutocorrectionNotKept)

_RGC_Guards() {
	Calls := [], Asked := []
	Fakes := _RGC_Fakes(Calls)
	Fakes.Push([HotstringsResolve, (Args*) => (Asked.Push(_HUI_Join(Args)), { Delay: 1.5 })])
	_HUI_With(Fakes, () => _HS_RegisterElisionGuards(["a", "b"]))
	AssertExact("make *? y'a y'a (TimeActivationSeconds=1.5) | make *? y'b y'b (TimeActivationSeconds=1.5)", _RGC_Steps(Calls))
	AssertExact("french_autocorrection|elision", Asked[1])
	Companions := _HS_AutocorrectionCompanions()
	AssertEqual(1, Companions.Count)
	AssertExact("abcdefghijklmnopqrstuvwxyz", _HUI_Join(Companions["french_autocorrection.elision"].Rows, ""))
	AssertTrue(Companions["french_autocorrection.elision"].Register == _HS_RegisterElisionGuards)
}
Test("section loading: « y'a » is never corrected (section-loading)", _RGC_Guards)





; =====================================
; =====================================
; ======= 3/ Personal and marks =======
; =====================================
; =====================================

_RGC_Personal() {
	Calls := [], Fakes := _RGC_Fakes(Calls)
	Fakes.Push([ReadPersonalToml, () => Map("sections_order", ["b", "gone", "off", "a", "bare"])], [BootProfile_Mark, (Step) => Calls.Push("mark " . Step)])
	Own := _HUI_Note(Calls, "own files", 0)
	_RGC_With(["personal.a", "personal.b", "!personal.off"], Body, Fakes*)
	AssertExact("load personal.b2() | load personal.a1() | own files: | mark HS sub: personal + extension TOML registered", _RGC_Steps(Calls))
	Body() {
		global Features
		Features["hotstrings"]["personal"]["bare"] := Map("id", 9)
		_HUI_With([[PersonalFileControls, "Register", Own]], _HS_RegisterPersonal)
	}
}
Test("section loading: the user's sections load in their order, then their other files (section-loading)", _RGC_Personal)

; The start is measured after each family.
_RGC_Marks() {
	global HSE_PersonalInfoCombosEnabled
	Calls := [], Saved := HSE_PersonalInfoCombosEnabled, Common := "HS sub: common autocorrection registered"
	Run(Body, Queued := 0) {
		Fakes := _RGC_Fakes(Calls)
		Fakes.Push([ReadTomlSectionsOrder, (Category) => []], [HotstringsLanguageCategoriesOfStem, (Stem) => []], [_HS_DeferAutocorrection, () => Queued],
			[_RegisterTextExpansionSections, (*) => 0], [_RegisterEmojisSymbolsSections, (*) => 0], [_DynHS_RegisterAll, (*) => 0], [BootProfile_Mark, (Step) => Calls.Push(Step)])
		_RGC_With(["!french_distancesreduction.suffixes_a", "!dynamic.text_expansion_personal_information", "!magic_key.repeat_corrections"], Body, Fakes*)
		return _RGC_Steps(Calls)
	}
	try {
		AssertExact("HS sub: autocorrection deferred", Run(() => _HS_RegisterAutocorrection(true), 1))
		AssertExact("HS sub: language autocorrection registered | load all autocorrection | " . Common, Run(() => _HS_RegisterAutocorrection()))
		AssertExact("HS sub: @-personal-info combos registered | HS sub: magickey text_expansion registered | HS sub: dynamic + repeat-key registered",
			Run(() => _HS_RegisterTextExpansionAndDynamic()))
	} finally HSE_PersonalInfoCombosEnabled := Saved
}
Test("section loading: the start is measured after each family (section-loading)", _RGC_Marks)





; =======================================
; =======================================
; ======= 4/ Magic key and emojis =======
; =======================================
; =======================================

global _RGC_HEAVY := ["french_magickey.text_expansion_emojis", "magic_key.text_expansion_symbols", "magic_key.text_expansion_symbols_typst", "magic_key.text_expansion_emoji_shortcodes"]

_RGC_Emojis() {
	global _RGC_HEAVY
	Calls := []
	All := ["french_magickey.text_expansion_emojis1()", "magickey.text_expansion_symbols2()", "magickey.text_expansion_symbols_typst3(OnlyText=0)", "magickey.text_expansion_emoji_shortcodes4()"]
	_RGC_With(_RGC_HEAVY, _RegisterEmojisSymbolsSections, _RGC_Fakes(Calls)*)
	AssertExact("load " . _HUI_Join(All, " | load "), _RGC_Steps(Calls))
	AssertTrue(_RGC_With(_RGC_HEAVY, RegisterEmojisSymbolsDeferred, _RGC_Fakes(Calls, "none")*) == true)
	AssertExact("later Emoji/symbol hotstrings: " . _HUI_Join(All, "; "), _RGC_Steps(Calls))
	AssertTrue(_RGC_With(_RGC_HEAVY, RegisterEmojisSymbolsDeferred, _RGC_Fakes(Calls, "text_expansion_symbols")*) == false)
	AssertExact("INFO Hotstrings: Section [<magickey>.text_expansion_symbols] is not served by the cache: the emoji and symbol sections load before ready. | load " . _HUI_Join(All, " | load "),
		_RGC_Steps(Calls))
	Off := []
	for Name in _RGC_HEAVY
		Off.Push((A_Index == 3 ? "" : "!") . Name)
	_RGC_With(Off, _RegisterEmojisSymbolsSections, _RGC_Fakes(Calls)*)
	AssertExact("load " . All[3], _RGC_Steps(Calls))
	_RGC_With(Off, RegisterEmojisSymbolsDeferred, _RGC_Fakes(Calls, "none")*)
	AssertExact("later Emoji/symbol hotstrings: " . All[3], _RGC_Steps(Calls))
	Off[3] := "!" . Off[3]
	AssertTrue(_RGC_With(Off, RegisterEmojisSymbolsDeferred, _RGC_Fakes(Calls, "none")*) == true)
	AssertExact("", _RGC_Steps(Calls), "nothing waits when all are off")
	Asked := []
	Note(Category, Skip, Companions) => Asked.Push(Category . _RGC_Options(Skip) . Companions.Count)
	_RGC_With(_RGC_HEAVY, _RegisterTextExpansionSections, [HotstringsLanguageCategoriesOfStem, (Stem) => ["fr_" . Stem, "en_" . Stem]], [HotstringsRegisterDeclaredSections, Note])
	Skip := "(french_magickey.text_expansion_emojis=french_magickey.text_expansion_emojis,magickey.repeat_corrections=magickey.repeat_corrections,magickey.text_expansion_emoji_shortcodes=magickey.text_expansion_emoji_shortcodes,magickey.text_expansion_symbols=magickey.text_expansion_symbols,magickey.text_expansion_symbols_typst=magickey.text_expansion_symbols_typst)0"
	AssertExact("magickey" . Skip . " fr_magickey" . Skip . " en_magickey" . Skip, _HUI_Join(Asked, " "))
}
Test("section loading: emojis and symbols wait until the driver is ready (section-loading)", _RGC_Emojis)

; The whole pass: personal tags, expansions, emojis, dates, then the repeat key.
_RGC_Expansion() {
	global PersonalInformation, PersonalInformationLetters, PersonalInformationHotstrings, HSE_PersonalInfoCombosEnabled, ScriptInformation, PERSONAL_INFO_TAGS, PERSONAL_INFO_TAG_ORDER
	Names := ["PersonalInformation", "PersonalInformationLetters", "PersonalInformationHotstrings", "HSE_PersonalInfoCombosEnabled", "ScriptInformation", "PERSONAL_INFO_TAGS", "PERSONAL_INFO_TAG_ORDER"]
	Saved := []
	for Name in Names
		Saved.Push(IsSet(%Name%) ? [%Name%] : [])
	Calls := [], Step(Name) => (Args*) => Calls.Push(Name . _HUI_Join(Args))
	Run(Later, Switches*) {
		Fakes := _RGC_Fakes(Calls)
		Fakes.Push([_RegisterTextExpansionSections, Step("expansions")], [RegisterEmojisSymbolsDeferred, Step("emojis later")], [_RegisterEmojisSymbolsSections, Step("emojis")],
			[_DynHS_RegisterAll, Step("dates")], [PersonalInfoRegisterLetterTag, Step("letter ")], [_DynamicHotstringDelay, () => 1.5])
		_RGC_With(Switches, () => _HS_RegisterTextExpansionAndDynamic(Later*), Fakes*)
		return HSE_PersonalInfoCombosEnabled . " " . _RGC_Steps(Calls)
	}
	try {
		PERSONAL_INFO_TAGS := Map("tel", "phone", "bic", "bic", "odd", "odd"), PERSONAL_INFO_TAG_ORDER := ["tel", "gone", "odd", "bic"]
		PersonalInformation := Map("phone", "06 +", "bic", "B", "name", "Nom", "empty", "")
		PersonalInformationLetters := Map("n", "name", "p", "phone", "v", "empty"), ScriptInformation := Map("MagicKey", "j"), HSE_PersonalInfoCombosEnabled := 5
		AssertExact("0 expansions | emojis | dates", Run([], "!french_distancesreduction.suffixes_a", "!dynamic.text_expansion_personal_information", "!magic_key.repeat_corrections"))
		Tag(Name, Field, Value) => "make * @" . Name . "j " . Value . " (Category=personal,FinalResult=1,IsPrivate=1,PreviewFields=[" . Field . "],PreviewValues=[" . Value . "],TimeActivationSeconds=1.5)"
		AssertExact("1 load french_distancesreduction.suffixes_a1() | " . Tag("tel", "phone", "06 +")
			. " | WARN hotstrings: Personal-info tag '@gone' is listed in the registration order but absent from the tag map -- skipped."
			. " | WARN hotstrings: Personal-info tag '@odd' names the unknown field 'odd' -- skipped. | " . Tag("bic", "bic", "B")
			. " | letter n|name|Nom | letter p|phone|06 + | expansions | emojis later | dates | load magickey.repeat_corrections3()",
			Run([true], "french_distancesreduction.suffixes_a", "dynamic.text_expansion_personal_information", "magic_key.repeat_corrections"))
		AssertExact("(n=Nom,p=06 +,v=)", _RGC_Options(PersonalInformationHotstrings))
		Fakes := _RGC_Fakes(Calls)
		Fakes.Push([_DynamicHotstringDelay, () => 2])
		Letter(Typed, Value, Shown) => "make *C @" . Typed . "j " . Value . " (Category=personal,FinalResult=1,IsPrivate=1,OnlyText=0,PreviewFields=[f],PreviewValues=[" . Shown . "],TimeActivationSeconds=2)"
		for Row in [["n", Letter("n", "a{+}b", "a+b") . " | " . Letter("N", "A{+}B", "A+B")], ["É", Letter("é", "a{+}b", "a+b") . " | " . Letter("É", "A{+}B", "A+B")], ["1", Letter("1", "a{+}b", "a+b")]] {
			_HUI_With(Fakes, PersonalInfoRegisterLetterTag.Bind(Row[1], "f", "a+b"))
			AssertExact(Row[2], _RGC_Steps(Calls))
		}
	} finally {
		for Name in Names
			%Name% := Saved[A_Index].Length ? Saved[A_Index][1] : unset
	}
}
Test("section loading: the text expansions load in one order, the repeat key last (section-loading)", _RGC_Expansion)
