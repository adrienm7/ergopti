; tests/unit/hotstrings/engine/catalogue/files/test_shared_defaults.ahk

; ==============================================================================
; MODULE: Hotstring Settings at the Start
; DESCRIPTION:
; The default delays, colors and symbols come from one shared file, and a
; missing or wrong one stops the start. The user's override file is then read,
; and the delimiters an earlier version kept there are moved once.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Shared defaults =======
; ==================================
; ==================================

_SDF_Text() {
	Q := Chr(34)
	return "[colors]`nglobal_default = " . Q . "#a1b2c3" . Q . "`npersonal = " . Q . "0f0F0f" . Q . "`n[glyphs]`nglobal_default = " . Q . "ab" . Q . "`nglobal_default_name_key = " . Q . "k.all" . Q
		. "`npersonal = " . Q . "p" . Q . "`npersonal_name_key = " . Q . "k.mine" . Q . "`nmax_codepoints = 2`n[delays]`ndynamichotstrings_sec = 3`n"
}

; What a start keeps from a shared file holding Text, or the error it stops with.
_SDF_Load(Text, UseGlobal := false) {
	global GLOBAL_DEFAULT_DELAY, GLOBAL_DEFAULT_COLOR, DYN_HOTSTRINGS_DEFAULT_DELAY, HOTSTRINGS_CATEGORY_DEFAULT_COLORS, HOTSTRINGS_DEFAULT_GLYPH, _SharedDir
	global HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS, HOTSTRINGS_GLYPH_MAX_CODEPOINTS
	Names := ["GLOBAL_DEFAULT_DELAY", "GLOBAL_DEFAULT_COLOR", "DYN_HOTSTRINGS_DEFAULT_DELAY", "HOTSTRINGS_CATEGORY_DEFAULT_COLORS", "HOTSTRINGS_DEFAULT_GLYPH", "HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY",
		"HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS", "HOTSTRINGS_GLYPH_MAX_CODEPOINTS", "_SharedDir"]
	Saved := [], Logged := [], Folder := RTrim(_LCT_TempDir(), "\")
	for Name in Names
		Saved.Push(%Name%)
	try {
		HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map(), HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS := Map(), HOTSTRINGS_GLYPH_MAX_CODEPOINTS := 1
		DirCreate(Folder . "\hotstrings\data\catalogue")
		if (Text != "")
			FileAppend(Text, Folder . "\hotstrings\data\catalogue\defaults.toml", "UTF-8-RAW")
		_SharedDir := UseGlobal ? Folder : "Z:\none"
		_HUI_With([[LoggerInfo, (Tag, Line, Values*) => Logged.Push(Tag . ": " . Format(Line, Values*))], [ManifestDefaultFor, (Key) => Key == "hotstrings.expansion_delay" ? 1 : 0]],
			() => HotstringsConfigLoadSharedDefaults(UseGlobal ? "" : Folder))
		Own := HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS["personal"]
		return _HUI_Join([GLOBAL_DEFAULT_DELAY, Type(GLOBAL_DEFAULT_DELAY), DYN_HOTSTRINGS_DEFAULT_DELAY, Type(DYN_HOTSTRINGS_DEFAULT_DELAY), GLOBAL_DEFAULT_COLOR, HOTSTRINGS_CATEGORY_DEFAULT_COLORS["personal"],
			HOTSTRINGS_GLYPH_MAX_CODEPOINTS, HOTSTRINGS_DEFAULT_GLYPH, HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, Own.Glyph, Own.NameKey], " ") . " / " . _HUI_Join(Logged, " ")
	} catch as Err
		return StrReplace(Err.Message, Folder . "\hotstrings\data\catalogue\defaults.toml", "FILE")
	finally {
		for Name in Names
			%Name% := Saved[A_Index]
		DirDelete(Folder, true)
	}
}

_SDF_Defaults() {
	Text := _SDF_Text(), Shared := "_shared/hotstrings/data/catalogue/defaults.toml"
	Expected := "1.0 Float 3.0 Float #a1b2c3 #0f0F0f 2 ab k.all p k.mine / HotstringsConfig: Shared defaults loaded (delay=1.0s dyn=3.0s color=#a1b2c3 personal=#0f0F0f)."
	AssertExact(Expected, _SDF_Load(Text))
	AssertExact(Expected, _SDF_Load(Text, true), "from the driver's own shared folder")
	AssertExact(Shared . " introuvable ou vide : FILE", _SDF_Load(""))
	for Row in [["dynamichotstrings_sec", "delays"], ["global_default = " . Chr(34) . "#", "colors", "global_default"], ["personal = " . Chr(34) . "0", "colors", "personal"], ["max_codepoints", "glyphs"],
		["global_default = " . Chr(34) . "ab", "glyphs", "global_default"], ["global_default_name_key", "glyphs"], ["personal = " . Chr(34) . "p", "glyphs", "personal"], ["personal_name_key", "glyphs"]]
		AssertExact(Shared . " — clé manquante : [" . Row[2] . "] " . (Row.Length == 3 ? Row[3] : Row[1]) . " (FILE)", _SDF_Load(StrReplace(Text, "`n" . Row[1], "`n# " . Row[1])))
	for Colour in ["#a1b2c", "a1b2c3d", ""]
		AssertExact(Shared . " — couleur hex invalide : [colors] global_default = " . Colour, _SDF_Load(StrReplace(Text, "#a1b2c3", Colour)))
	AssertExact(Shared . " — couleur hex invalide : [colors] personal = #0f0F0", _SDF_Load(StrReplace(Text, "0f0F0f", "#0f0F0")))
	AssertExact(Shared . " — invalid glyph: [glyphs] global_default = abc", _SDF_Load(StrReplace(Text, Chr(34) . "ab" . Chr(34), Chr(34) . "abc" . Chr(34))))
	AssertExact(Shared . " — invalid glyph: [glyphs] personal = ", _SDF_Load(StrReplace(Text, Chr(34) . "p" . Chr(34), Chr(34) . Chr(34))))
	AssertExact(Shared . " — invalid glyph name key: [glyphs] global_default_name_key = all", _SDF_Load(StrReplace(Text, "k.all", "all")))
	AssertExact(Shared . " — invalid glyph name key: [glyphs] personal_name_key = mine", _SDF_Load(StrReplace(Text, "k.mine", "mine")))
}
Test("hotstring start: a missing or wrong shared default stops it (hotstring-start)", _SDF_Defaults)

_SDF_AiColour() {
	global UI_AI_LOADING_HEX, HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	Saved := UI_AI_LOADING_HEX, Colours := HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	try {
		HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map(), UI_AI_LOADING_HEX := ""
		AssertExact("Error: HotstringsConfigLoadLlmPredictionColor(): UI_AI_LOADING_HEX not loaded — must run after UiStyle_LoadSharedConst().", _EXP_Answer(HotstringsConfigLoadLlmPredictionColor))
		AssertEqual(0, HOTSTRINGS_CATEGORY_DEFAULT_COLORS.Count)
		UI_AI_LOADING_HEX := "#aB1234"
		HotstringsConfigLoadLlmPredictionColor()
		AssertExact("#aB1234", HOTSTRINGS_CATEGORY_DEFAULT_COLORS["llm_prediction"])
	} finally UI_AI_LOADING_HEX := Saved, HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Colours
}
Test("hotstring start: the AI color is the shared one (hotstring-start)", _SDF_AiColour)





; ==================================
; ==================================
; ======= 2/ The user's file =======
; ==================================
; ==================================

_SDF_Init() {
	Moved := { answer: 1 }
	Body(Path, Logged) {
		global _HotstringsOverridesPath, _HotstringsOverrides, _HotstringsLegacyDelimiters
		Older := _HotstringsLegacyDelimiters, Live := _HotstringsOverrides
		Before := HotstringsResolve("rolls").Priority
		_ORL_Write(Path, "[rolls]`npriority = 7`n[__global__]`nword_delimiters = 'a'`nconsumed_delimiters = 'b'`n")
		_HotstringsOverridesPath := ""
		HotstringsConfigInit(Path)
		AssertExact(Path . " 10 7 ab", _HotstringsOverridesPath . " " . Before . " " . HotstringsResolve("rolls").Priority . " " . _HotstringsLegacyDelimiters.Word . _HotstringsLegacyDelimiters.Consumed)
		AssertExact("INFO HotstringsConfig: Initialized (override file: 'FILE').", _PRS_Take(Logged))
		Live := _HotstringsOverrides, Older := _HotstringsLegacyDelimiters, _HotstringsOverridesPath := ""
		_ORL_Write(Path, "[rolls]`nlost words`n")
		AssertTrue(HotstringsConfigInit(Path) == false)
		AssertExact("ERROR HotstringsConfig: The override file 'FILE' is not valid TOML: The override file contains an uninterpreted TOML record. (). No user override applies until it is repaired.",
			_PRS_Take(Logged))
		AssertExact(Path . " 1 1", _HotstringsOverridesPath . " " . (_HotstringsOverrides == Live) . " " . (_HotstringsLegacyDelimiters == Older))
		Moved.answer := 0, _HotstringsOverridesPath := "", _ORL_Write(Path, "[rolls]`npriority = 8`n")
		AssertTrue(HotstringsConfigInit(Path) == false)
		AssertExact("ERROR HotstringsConfig: Common autocorrection override migration was refused; prior proven overrides and delimiters remain in memory, and common families and writes are blocked.",
			_PRS_Take(Logged))
		AssertExact(Path . " 1 1", _HotstringsOverridesPath . " " . (_HotstringsOverrides == Live) . " " . (_HotstringsLegacyDelimiters == Older))
	}
	_ORL_With("", Body, [HotstringsCommonOverrideMigrate, (*) => Moved.answer])
}
Test("hotstring start: a file that cannot be read leaves the settings as they are (hotstring-start)", _SDF_Init)

_SDF_Delimiters() {
	Text := "[__global__]`nword_delimiters = 'a'`nconsumed_delimiters = 'b'`n[rolls]`npriority = 7`n"
	Asked := []
	Move(Answer) => (Word, Consumed) => (Asked.Push(Word . "|" . Consumed), Answer)
	Failed := "ERROR HotstringsConfig: The override file could not be rewritten without its delimiter strings; the move is retried at the next start."
	Durable := []
	Good(Path, Logged) {
		global _HotstringsLegacyDelimiters
		AssertTrue(_HUI_With([[FSWriteDurable, _HUI_Note(Durable, "durable", 1)]], () => HotstringsDelimitersBoot(Move(1))) == true)
		AssertEqual(0, Durable.Length, "the file is rewritten by the owned native writer")
		AssertExact("a|b", _HUI_Join(Asked, " "))
		AssertExact("[rolls] priority = 7", _OLD_Stored(Path))
		AssertExact("|", _HotstringsLegacyDelimiters.Word . "|" . _HotstringsLegacyDelimiters.Consumed)
		AssertEqual(1, _ConfigWriteLeaseRelease(_ConfigWriteLeaseTryAcquire(Path, "probe")))
		AssertTrue(HotstringsDelimitersBoot(_ORL_Never) == true, "nothing is left to move")
		for Nothing in [0, "", 5] {
			_HotstringsLegacyDelimiters := Nothing
			AssertTrue(HotstringsDelimitersBoot(_ORL_Never) == true)
		}
	}
	_ORL_With(Text, Good)
	for Line in ["word_delimiters = 'a'", "consumed_delimiters = 'b'"] {
		Asked.Length := 0
		_ORL_With("[__global__]`n" . Line . "`n", (*) => HotstringsDelimitersBoot(Move(1)))
		AssertExact(A_Index == 1 ? "a|" : "|b", _HUI_Join(Asked, " "), "one of the two is enough")
	}
	Asked.Length := 0
	_ORL_With(Text, (*) => HotstringsDelimitersBoot(), [HotstringsTerminatorMigrateStrings, Move(0)])
	AssertExact("a|b", _HUI_Join(Asked, " "), "the driver's own move")
	Refused(Path, Logged) {
		global _HotstringsLegacyDelimiters, _HotstringsOverrides
		Kept(Expected, Answer) {
			AssertTrue(HotstringsDelimitersBoot(Answer) == false)
			AssertExact(Expected, _PRS_Take(Logged))
			AssertExact("a|b", _HotstringsLegacyDelimiters.Word . "|" . _HotstringsLegacyDelimiters.Consumed)
		}
		for Answer in [0, "1", 2, ""]
			Kept("ERROR HotstringsConfig: The delimiter strings of the override file could not be moved to config.toml; the delimiters keep their catalogue state for this session and the move is retried at the next start.",
				Move(Answer))
		_HUI_With([[_HotstringsPersistOverrideCandidate, (*) => 0]], () => Kept(Failed, Move(1)))
		AssertEqual(1, _ConfigWriteLeaseRelease(_ConfigWriteLeaseTryAcquire(Path, "probe")))
		Other := _ConfigWriteLeaseTryAcquire(Path, "probe")
		Kept("ERROR HotstringsConfig: Cannot retire delimiter strings for 'FILE': another configuration transaction already owns the path. The change is NOT persisted. | " . Failed, Move(1))
		_ConfigWriteLeaseRelease(Other)
		AssertTrue(FileRead(Path, "UTF-8") == Text)
		Changed := "ERROR HotstringsConfig: Cannot retire legacy delimiter strings because the admitted source changed or is unavailable. Reload is required."
		_HotstringsOverrides := _HotstringsOverrides.Clone()
		Kept(Changed, _ORL_Never)
		_ORL_Read(Path), _ORL_Write(Path, Text . "# more`n")
		Kept(Changed, _ORL_Never)
	}
	_ORL_With(Text, Refused)
}
Test("hotstring start: older delimiters leave the file once they are stored (hotstring-start)", _SDF_Delimiters)
