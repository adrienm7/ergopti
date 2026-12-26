; tests/unit/hotstrings/engine/catalogue/families/test_masks_and_glyphs.ahk

; ==============================================================================
; MODULE: Hidden Personal Values and Category Symbols
; DESCRIPTION:
; What the preview shows of a personal value: its first and last characters
; when it is long enough, dots otherwise, and only dots whenever the shared
; rules are missing or wrong. Then which symbols a category may show.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/personal_info_mask.ahk
#Include ../../../../../../hotstrings/engine/catalogue/category_glyph.ahk





; ============================
; ============================
; ======= 1/ One value =======
; ============================
; ============================

; Two characters shown at the start, one at the end, from five on.
_MSG_Policy(Changes*) {
	Policy := Map("mask_char", "*", "reveal_head", 2, "reveal_tail", 1, "min_length_to_reveal", 5, "preserve_separators", 1)
	if Changes.Length
		Policy.Set(Changes*)
	return Policy
}

_MSG_Values() {
	High := Chr(0x1F600), Joined := Chr(0xA0)
	for Row in [["abcde", "ab**e"], ["abcd", "****"], ["a", "*"], ["ab-c de", "ab-* *e"], ["ab c d", "** * *"],
		["a" . Joined . "bcde", "a" . Joined . "b**e"], ["abc" . High . High, "ab**" . High], [High . High . "abc", High . High . "**c"],
		["ab_cde", "ab***e"], ["abcd" . Chr(0xD83D), "ab**" . Chr(0xD83D)],
		[Chr(0x10000) . "bcde", Chr(0x10000) . "b**e"], [Chr(0x10FFFF) . "bcde", Chr(0x10FFFF) . "b**e"], [Chr(0xDC00) . "abcd", Chr(0xDC00) . "a**d"], ["", ""]]
		AssertTrue(PersonalInfoMaskValue(Row[1], _MSG_Policy()) == Row[2],
			"« " . Row[1] . " » is shown as « " . PersonalInfoMaskValue(Row[1], _MSG_Policy()) . " »")
	AssertEqual("ab****e", PersonalInfoMaskValue("ab-c-de", _MSG_Policy("preserve_separators", 0)), "separators may be hidden too")
	AssertEqual("*****", PersonalInfoMaskValue("abcde", _MSG_Policy("reveal_head", 0, "reveal_tail", 0)))
	AssertEqual(5, PersonalInfoMaskValue(5, _MSG_Policy()), "only a text is a personal value")
	Dot := Chr(0x2022)
	AssertEqual(Dot . Dot . Dot, PersonalInfoMaskValue("a" . High . " ", 0), "without rules everything is hidden, one dot per character")
	for Kept in ["", 5]
		AssertEqual(Kept, PersonalInfoRedactForLog(Kept))
	AssertEqual(Dot . Dot . Dot . Dot, PersonalInfoRedactForLog("a " . High), "a record keeps the length alone")
}
Test("masks: a personal value shows its ends only when long enough (masks-and-glyphs)", _MSG_Values)

_MSG_InvalidRules() {
	AssertEqual("", PersonalInfoMaskPolicyInvalidField(_MSG_Policy()))
	AssertEqual("", PersonalInfoMaskPolicyInvalidField(_MSG_Policy("preserve_separators", 0, "reveal_head", 0, "reveal_tail", 0, "min_length_to_reveal", 1)))
	AssertEqual("policy", PersonalInfoMaskPolicyInvalidField([]))
	for Key in ["mask_char", "reveal_head", "reveal_tail", "min_length_to_reveal", "preserve_separators"] {
		Policy := _MSG_Policy()
		Policy.Delete(Key)
		AssertEqual(Key, PersonalInfoMaskPolicyInvalidField(Policy), "missing " . Key)
	}
	for Row in [["mask_char", ""], ["mask_char", 5], ["reveal_head", -1], ["reveal_head", "2"], ["reveal_tail", -1], ["reveal_tail", 1.0],
		["min_length_to_reveal", -1], ["min_length_to_reveal", "5"], ["preserve_separators", 2], ["preserve_separators", -1], ["preserve_separators", "1"]]
		AssertEqual(Row[1], PersonalInfoMaskPolicyInvalidField(_MSG_Policy(Row[1], Row[2])), Row[1] . " " . Row[2])
	AssertEqual("reveal_window", PersonalInfoMaskPolicyInvalidField(_MSG_Policy("min_length_to_reveal", 3)), "a value must keep a hidden part")
	AssertEqual("reveal_window", PersonalInfoMaskPolicyInvalidField(_MSG_Policy("min_length_to_reveal", 2)))
	AssertEqual("", PersonalInfoMaskPolicyInvalidField(_MSG_Policy("min_length_to_reveal", 4)))
}
Test("masks: a wrong rule is named and hides everything (masks-and-glyphs)", _MSG_InvalidRules)





; ===============================
; ===============================
; ======= 2/ Shared rules =======
; ===============================
; ===============================

; The rules and answers over a shared file holding Text, 0 for no file. The
; answer: how the rules hide « abcde », and what was reported.
_MSG_Load(Text, Body := 0) {
	global _SharedDir, _PIMaskDeclaration
	SavedDir := _SharedDir, SavedRules := _PIMaskDeclaration, Folder := RTrim(_LCT_TempDir(), "\")
	Logged := []
	Log(Level) => (_This, Tag, Line, Values*) => Logged.Push(Level . " " . Format(Line, Values*))
	Read() {
		PersonalInfoMaskReset()
		Shown := PersonalInfoMaskForPreview("abcde", "city") . " " . PersonalInfoMaskForPreview("abcde", "iban") . " " . PersonalInfoMaskForPreview("abcde", "")
		if Body
			Body.Call()
		return Shown
	}
	try {
		_SharedDir := Folder
		if Text is String {
			DirCreate(Folder . "\hotstrings\data\personal_info")
			FileAppend(Text, Folder . "\hotstrings\data\personal_info\fields.toml", "UTF-8-RAW")
		}
		return { shown: _EXP_WithPorts(Map(LoggerError, Log("ERROR"), LoggerWarn, Log("WARN"), LoggerDebug, Log("DEBUG")), Read), log: Logged }
	} finally {
		_SharedDir := SavedDir, _PIMaskDeclaration := SavedRules
		DirDelete(Folder, true)
	}
}

global _MSG_RULES := '[policy]`nmask_char = "*"`nreveal_head = 2`nreveal_tail = 1`nmin_length_to_reveal = 5`npreserve_separators = true`n'

_MSG_Declaration() {
	Fields := '[fields.city]`nmasked = false`n[fields.iban]`nmasked = true`n[fields.odd]`nmasked = 0`n[fields.quiet]`nlabel = "x"`n[other.home]`nmasked = false`n[fields.]`nmasked = false`n'
	Checked := 0
	Loaded := _MSG_Load(_MSG_RULES . Fields, Check)
	Check() {
		Checked += 1
		for Field, Masked in Map("city", 0, "iban", 1, "odd", 1, "quiet", 1, "home", 1, "unknown", 1, "", 1)
			AssertEqual(Masked, PersonalInfoMaskIsMasked(Field), "field « " . Field . " »")
		AssertEqual(1, PersonalInfoMaskIsMasked(5))
		AssertEqual(4, PersonalInfoMaskDeclaration().Fields.Count, "only the fields are fields")
		AssertTrue(PersonalInfoMaskDeclaration() == PersonalInfoMaskDeclaration(), "read once for the session")
	}
	AssertEqual("abcde ab**e ab**e", Loaded.shown, "only a field declared public is shown whole")
	AssertEqual("1 1", Checked . " " . Loaded.log.Length)
	AssertEqual("DEBUG Field classification loaded (4 field(s) declared).", Loaded.log[1])
	Hidden := StrReplace("5 5 5", "5", "•••••")
	Failed(Text, Told) {
		Bad := _MSG_Load(Text)
		AssertEqual(Hidden, Bad.shown, "nothing is shown when the rules fail: " . Told)
		AssertEqual(1, Bad.log.Length)
		AssertEqual(1, InStr(Bad.log[1], "ERROR "))
		AssertContains(Bad.log[1], Told)
	}
	Failed(0, "fields.toml' is missing")
	Failed(Fields, "declares no [policy] block")
	Failed(StrReplace(_MSG_RULES, "= true", "= 1") . Fields, "non-boolean preserve_separators")
	Failed(StrReplace(_MSG_RULES, "preserve_separators = true`n", "") . Fields, "invalid at 'preserve_separators'")
	Failed(StrReplace(_MSG_RULES, "reveal_head = 2", "reveal_head = 9") . Fields, "invalid at 'reveal_window'")
	Failed("policy = 5`n" . Fields, "declares no [policy] block")
	Bare := _MSG_Load(_MSG_RULES)
	AssertEqual("ab**e ab**e ab**e", Bare.shown)
	AssertEqual(2, Bare.log.Length)
	AssertEqual(1, InStr(Bare.log[1], "WARN "))
}
Test("masks: only a field the shared rules make public is shown whole (masks-and-glyphs)", _MSG_Declaration)

_MSG_UnreadableRules() {
	global _SharedDir, _PIMaskDeclaration
	Told := ""
	Load() {
		Rules := _EXP_WithPorts(Map(LoggerError, (_This, Tag, Line, Values*) => Told .= Format(Line, Values*)), _PIMaskLoadDeclaration)
		return Rules.Policy["mask_char"] . Rules.Policy["reveal_head"] . Rules.Policy["reveal_tail"] . Rules.Policy["min_length_to_reveal"]
			. Rules.Policy["preserve_separators"] . Rules.Policy.Count . Rules.Fields.Count . " " . PersonalInfoMaskPolicyInvalidField(Rules.Policy)
	}
	Closed := Chr(0x2022) . "00" . 0x7FFFFFFF . "150 "
	Saved := _SharedDir
	try {
		_SharedDir := ""
		AssertEqual(Closed, Load(), "the rules in place of missing ones are valid and show nothing")
	} finally _SharedDir := Saved
	AssertContains(Told, "shared directory is unknown")
	Told := ""
	AssertEqual(Closed, _EXP_WithPorts(Map(TOML_ReadFailed, (*) => 1), Load))
	AssertContains(Told, "could not be read")
	for Declaration in ["", 0]
		AssertEqual(Chr(0x2022) . Chr(0x2022), PersonalInfoMaskFieldWith("ab", "city", Declaration), "no rules at all")
	AssertEqual("", PersonalInfoMaskFieldWith("", "city", 0))
	Rules := { Policy: _MSG_Policy(), Fields: Map("city", 0, 5, 0) }
	AssertEqual("abcde", PersonalInfoMaskFieldWith("abcde", "city", Rules))
	AssertEqual("ab**e", PersonalInfoMaskFieldWith("abcde", 5, Rules), "a field has a name")
	for Kept in ["", 5]
		AssertEqual(Kept, PersonalInfoMaskFieldWith(Kept, "iban", Rules))
	for Row in [[0, 1], [Map(), 1], [Map("masked", TOML_Bool(true)), 1], [Map("masked", TOML_Bool(false)), 0], [Map("masked", 0), 1], [Map("masked", ""), 1]]
		AssertEqual(Row[2], _PIMaskFieldIsMasked(Row[1]), "declaration " . A_Index)
}
Test("masks: unreadable rules show nothing and say so (masks-and-glyphs)", _MSG_UnreadableRules)





; ===================================
; ===================================
; ======= 3/ Category symbols =======
; ===================================
; ===================================

_MSG_Glyphs() {
	global HOTSTRINGS_GLYPH_MAX_CODEPOINTS
	Saved := HOTSTRINGS_GLYPH_MAX_CODEPOINTS, Face := Chr(0x1F600)
	try {
		HOTSTRINGS_GLYPH_MAX_CODEPOINTS := 2
		for Value in ["a", "ab", "★", Face, Face . Face, "!", "~", Chr(0xA1), Chr(0x1FFF), Chr(0x200B), Chr(0x2027), Chr(0x202A), Chr(0x2FFF), Chr(0x3001),
			Chr(0xD7FF), Chr(0xE000), Chr(0xFFFF), Chr(0x10000) . "a"]
			AssertEqual(1, HotstringCategoryGlyphIsGlyph(Value), "symbol " . A_Index)
		for Value in ["", 5, "abc", Face . Face . Face, "a ", " ", "`n", Chr(0x1F), Chr(0x7F), Chr(0x85), Chr(0xA0), Chr(0x2000), Chr(0x2005), Chr(0x200A), Chr(0x2028), Chr(0x2029),
			Chr(0x3000), Chr(0xD800), Chr(0xDFFF), Chr(0xDC00) . "a", Chr(0xFFFF) . " ", Face . " "]
			AssertEqual(0, HotstringCategoryGlyphIsGlyph(Value), "no symbol " . A_Index)
		HOTSTRINGS_GLYPH_MAX_CODEPOINTS := 1
		AssertEqual("1 0", HotstringCategoryGlyphIsGlyph(Face) . " " . HotstringCategoryGlyphIsGlyph("ab"), "the shared limit decides")
		for Wrong in ["", 0, "two", 1.5] {
			HOTSTRINGS_GLYPH_MAX_CODEPOINTS := Wrong
			AssertContains(_EXP_Answer(HotstringCategoryGlyphIsGlyph.Bind("a")), "max_codepoints", "no limit read " . A_Index)
		}
	} finally HOTSTRINGS_GLYPH_MAX_CODEPOINTS := Saved
	for Name, Valid in Map("a.b", 1, "menu.x_1.Y", 1, "a", 0, ".a", 0, "a.", 0, "a.b c", 0, "a-b.c", 0, "", 0)
		AssertEqual(Valid, HotstringCategoryGlyphIsNameKey(Name), "name « " . Name . " »")
	AssertEqual(0, HotstringCategoryGlyphIsNameKey(1.5), "a number names nothing")
}
Test("glyphs: one or two visible characters make a symbol (masks-and-glyphs)", _MSG_Glyphs)

_MSG_ResolvedGlyphs() {
	global HOTSTRINGS_GLYPH_MAX_CODEPOINTS
	Saved := HOTSTRINGS_GLYPH_MAX_CODEPOINTS, HOTSTRINGS_GLYPH_MAX_CODEPOINTS := 2
	Resolve(Meta, Own := "", OwnName := "") {
		Found := HotstringCategoryGlyphResolve(Meta, Own, OwnName, "D", "default.name")
		Text := Found.Glyph . " " . Found.NameKey
		for Field, Value in Found.Rejected
			Text .= " " . Field . "=" . Value
		return Text
	}
	try {
		AssertEqual("M my.name", Resolve({ Glyph: "M", GlyphNameKey: "my.name" }, "C", "category.name"))
		AssertEqual("C category.name", Resolve({}, "C", "category.name"))
		AssertEqual("D default.name", Resolve({}))
		AssertEqual("D default.name", Resolve(0), "a category without any declaration")
		AssertEqual("C category.name glyph=too long glyph_name_key=no name", Resolve({ Glyph: "too long", GlyphNameKey: "no name" }, "C", "category.name"))
		AssertEqual(" ", HotstringCategoryGlyphResolve({}, "", "", "", "").Glyph . " " . HotstringCategoryGlyphResolve({}, "", "", "", "").NameKey)
		Logged := []
		_EXP_WithPorts(Map(LoggerWarn, (_This, Tag, Line, Values*) => Logged.Push(Format(Line, Values*))),
			() => HotstringCategoryGlyphLogRejected("personal:my names", { Rejected: Map("glyph", "too long", "glyph_name_key", []) }))
		AssertEqual(2, Logged.Length, "each wrong value is told")
		AssertContains(Logged[1], "Category '<name>' declares glyph = 'too long'", "a name the user chose stays out of the log")
		AssertContains(Logged[2], "glyph_name_key = 'Array'")
	} finally HOTSTRINGS_GLYPH_MAX_CODEPOINTS := Saved
}
Test("glyphs: a category shows its own symbol, else the default (masks-and-glyphs)", _MSG_ResolvedGlyphs)
