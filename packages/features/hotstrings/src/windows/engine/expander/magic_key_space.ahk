; hotstrings/engine/expander/magic_key_space.ahk

; ==============================================================================
; MODULE: Magic Key Space
; DESCRIPTION:
; Types the space that follows a hotstring the magic key expanded, and lets the
; next key take it back (hotstrings.magic_key_space_enabled). The rule is a port of
; common/hotstrings/engine/matcher/automatic_space.lua: same characters
; (common/hotstrings/data/magic_key_space.json), same vectors
; (common/tests/corpus/hotstrings/automatic_space.cases.json).
;
; FEATURES & RATIONALE:
; 1. The space ends the replacement of the expansion's own burst, so the atomic,
;    Notepad and terminal outputs all type it, no key lands before it, and the
;    keystats counts it with the driver's own characters.
; 2. What the next key may do to it lives in the Backspace undo record
;    (HSE_Undoable), whose input generation and focus every click, reset and focus
;    change already void.
; 3. Taking it back is a transient hotstring Spec, as a typographic edit is, and no
;    hotstring use: the fire log leaves it out.
; 4. Enter submits the line, so the press that ends one takes the space back before
;    the key reaches the application, as an end key does for an expansion
;    (HotstringEndKeyClaim).
; 5. Off costs one test per expansion. The characters are read from disk the first
;    time a space is wanted.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

; The rule's data once read, 0 before.
global _MagicKeySpaceRules := 0

; Test seam: () => the executable in front, 0 for the desktop's.
global _MagicKeySpaceAppProbe := 0

; The record of a space right before the caret, between the next key's press and its
; character; "" otherwise.
global _MagicKeySpacePending := ""





; ===========================
; ===========================
; ======= 1/ The rule =======
; ===========================
; ===========================

/**
 * The signs each language parts from the word before them, as its typography says.
 * @param {Map} Profiles The languages of the parsed typography.json.
 * @returns {Map} Language code -> its signs, one after the other.
 */
_MagicKeySpace_PartedSigns(Profiles) {
	Parted := Map()
	for Language, Profile in Profiles {
		Signs := Profile["quote_space"] == "" ? "" : Profile["quote_close"]
		for Sign in Profile["sign_spaces"]
			Signs .= Sign
		Parted[Language] := Signs
	}
	return Parted
}

/**
 * Validates the parsed magic_key_space.json.
 * @param {Map} Data
 * @param {Map} Profiles The languages of the parsed typography.json.
 * @param {Func} IsCodeAppFn (Exe) => Boolean: a terminal or a code editor.
 * @returns {Object} The rule's characters, by the names of the data, and IsCodeApp.
 */
MagicKeySpace_New(Data, Profiles, IsCodeAppFn) {
	if !(Data is Map) || !(Profiles is Map) || !HasMethod(IsCodeAppFn, "Call")
		throw ValueError("magic_key_space: the shared data is missing.")
	for Name in ["space", "quote", "blanks", "word_goes_on", "sticks", "no_break", "spaced_signs"] {
		if !(Data.Get(Name, 0) is String) || Data[Name] == ""
			throw ValueError("magic_key_space: " . Name . " must list characters.")
	}
	return { Space: Data["space"], Quote: Data["quote"], NoneAfter: Data["blanks"] . Data["word_goes_on"],
		Sticks: Data["sticks"], NoBreak: Data["no_break"], SpacedSigns: Data["spaced_signs"],
		Parted: _MagicKeySpace_PartedSigns(Profiles), IsCodeApp: IsCodeAppFn }
}

/**
 * Whether a space follows an expansion.
 * @param {Object} Rules MagicKeySpace_New's.
 * @param {String} Text What the expansion typed.
 * @param {String} App The executable in front, "" when unknown.
 * @returns {Boolean}
 */
MagicKeySpace_Follows(Rules, Text, App) {
	if (Text == "" || InStr(Rules.NoneAfter, _HSE_LastCharacter(Text), true))
		return false
	return App != "" && !Rules.IsCodeApp.Call(App)
}

/**
 * Whether the character typed right after the space takes it back. The space itself
 * does not: typed next, it adds none.
 * @param {Object} Rules MagicKeySpace_New's.
 * @param {String} Char What the key typed, more than one character for a sign that
 *   brings its no-break space.
 * @param {String} Before The line up to the space, as far as it is known.
 * @param {String} Language hotstrings.typography.language.
 * @returns {Boolean}
 */
MagicKeySpace_TakesBack(Rules, Char, Before, Language) {
	if (Char == "")
		return false
	if (Char == Rules.Quote) {
		StrReplace(Before, Rules.Quote, , true, &Quotes)
		return Mod(Quotes, 2) == 1
	}
	return InStr(Rules.NoBreak, SubStr(Char, 1, 1), true) || InStr(Rules.Sticks, Char, true)
		|| (InStr(Rules.SpacedSigns, Char, true) && !InStr(Rules.Parted[Language], Char, true)) ? true : false
}

; The rule on the shipped characters and the dictionary's code applications, read once.
_MagicKeySpace_Rules() {
	global _MagicKeySpaceRules, _SharedDir
	if !IsObject(_MagicKeySpaceRules)
		_MagicKeySpaceRules := MagicKeySpace_New(
			JsonParse(FileRead(_SharedDir . "\hotstrings\data\magic_key_space.json", "UTF-8")),
			JsonParse(FileRead(_SharedDir . "\hotstrings\data\typography.json", "UTF-8"))["languages"],
			Dictionary_ExcludedAppMatcher(_SharedDir . "\dictionary\data", "windows"))
	return _MagicKeySpaceRules
}

/**
 * Whether the setting is on: the published value, or the manifest default before
 * the loader ran.
 * @returns {Boolean}
 */
HSE_MagicKeySpaceEnabledCurrent() {
	global HSE_MagicKeySpaceEnabled
	Value := HSE_MagicKeySpaceEnabled == ""
		? ManifestDefaultFor(ConfigKey.HOTSTRINGS_MAGIC_KEY_SPACE_ENABLED)
		: HSE_MagicKeySpaceEnabled
	return Value ? true : false
}





; =====================================
; =====================================
; ======= 2/ After an expansion =======
; =====================================
; =====================================

/**
 * The space to type after an expansion, "" for none.
 * @param {Object} Spec The Spec that fires.
 * @param {String} EndChar The end character that completed it, "" for an immediate one.
 * @param {String} Tail The end character typed back after the text.
 * @param {String} Text The text to type.
 * @param {Boolean} OnlyText Whether Text is literal.
 * @returns {String}
 */
MagicKeySpace_After(Spec, EndChar, Tail, Text, OnlyText) {
	if !HSE_MagicKeySpaceEnabledCurrent() || QuietTyping_IsOn() || Tail != "" || !_MagicKeySpace_FiredByMagicKey(Spec, EndChar)
		return ""
	; What an action or a programmable hotstring leaves before the caret is unknown.
	if (Spec.HasOwnProp("EntryAction") && IsObject(Spec.EntryAction)) || Spec.HasOwnProp("UserCodeGeneration")
		return ""
	if !OnlyText {
		; A personal field is typed as escaped keys and says its text apart; several
		; fields are typed in several places.
		if !Spec.HasOwnProp("PreviewValues") || Spec.PreviewValues.Length != 1
			return ""
		Text := Spec.PreviewValues[1]
	}
	Rules := _MagicKeySpace_Rules()
	return MagicKeySpace_Follows(Rules, Text, _MagicKeySpace_App()) ? Rules.Space : ""
}

; The executable in front, "" when unknown.
_MagicKeySpace_App() {
	global _MagicKeySpaceAppProbe
	return HasMethod(_MagicKeySpaceAppProbe, "Call") ? _MagicKeySpaceAppProbe.Call() : _DictionaryLayer_ForegroundApp()
}

; Whether the magic key completed this hotstring, the letter it repeats apart.
_MagicKeySpace_FiredByMagicKey(Spec, EndChar) {
	global ScriptInformation
	if Spec.HasOwnProp("TransientKind") && Spec.TransientKind != "personal_combo"
		return false
	MagicKey := ScriptInformation["MagicKey"]
	; Without case: the uppercase of a letter magic key completes an uppercase trigger.
	return EndChar != "" ? EndChar = MagicKey : SubStr(Spec.Trigger, -StrLen(MagicKey)) = MagicKey
}

/**
 * Records that the driver's space is right before the caret, on the record of the
 * expansion's undo when one is kept.
 */
MagicKeySpace_Note() {
	global HSE_Undoable, HSE_Buffer, _PrefixInputContextGeneration, _PrefixFocusedControlToken
	if !IsObject(HSE_Undoable)
		HSE_Undoable := { SpaceOnly: true, BufferAfter: HSE_Buffer,
			InputGeneration: _PrefixInputContextGeneration, FocusToken: _PrefixFocusedControlToken }
	HSE_Undoable.MagicKeySpace := true
}





; ===============================
; ===============================
; ======= 3/ The next key =======
; ===============================
; ===============================

/**
 * Follows the press of the key after the space.
 * @param {Object|String} Undo The undo record just taken, "" for none.
 * @param {Boolean} IsBackspace Whether the key is a Backspace with no shortcut modifier.
 * @returns {Boolean} Whether Undo was the record of a space, which owns no Backspace.
 */
MagicKeySpace_OnKeyDown(Undo, IsBackspace) {
	global HSE_Undoable, _MagicKeySpacePending
	_MagicKeySpacePending := ""
	if !IsObject(Undo) || !Undo.HasOwnProp("MagicKeySpace")
		return false
	if !_MagicKeySpace_StillThere(Undo)
		return true
	if IsBackspace
		HSE_Undoable := _MagicKeySpace_Without(Undo)
	else
		_MagicKeySpacePending := Undo
	return true
}

; Whether nothing but the pause rule touched the input since the space was typed.
_MagicKeySpace_StillThere(Undo) {
	global _PrefixInputContextGeneration, _PrefixFocusedControlToken
	return Undo.InputGeneration == _PrefixInputContextGeneration && Undo.FocusToken == _PrefixFocusedControlToken
}

; The undo of an expansion once a Backspace removed its space: the expansion is what
; precedes the caret again. "" when no undo is kept.
_MagicKeySpace_Without(Undo) {
	if Undo.HasOwnProp("SpaceOnly")
		return ""
	Units := StrLen(_MagicKeySpace_Rules().Space)
	Undo.DeleteProp("MagicKeySpace")
	Undo.Typed := SubStr(Undo.Typed, 1, -Units)
	Undo.BufferAfter := SubStr(Undo.BufferAfter, 1, -Units)
	Undo.CommittedTick := A_TickCount
	return Undo
}

/**
 * Whether the space is right before the character about to be fed. Read once per
 * character, which ends the wait whatever it is.
 * @returns {Boolean}
 */
MagicKeySpace_Take() {
	global HSE_Undoable, _MagicKeySpacePending, _PrefixFocusedControlToken
	Pending := _MagicKeySpacePending
	_MagicKeySpacePending := ""
	if IsObject(Pending)
		return Pending.FocusToken == _PrefixFocusedControlToken
	; A character whose press the watcher did not observe.
	if !IsObject(HSE_Undoable) || !HSE_Undoable.HasOwnProp("MagicKeySpace")
		return false
	Undo := HSE_Undoable
	HSE_Undoable := ""
	return _MagicKeySpace_StillThere(Undo)
}

/**
 * The edit of the character typed right after the space, as a transient hotstring
 * Spec for HSE_DispatchMatch, or "" when the space stays.
 * @param {String} Char The character, the end of HSE_Buffer.
 * @returns {Object|String}
 */
MagicKeySpace_Spec(Char) {
	global HSE_Buffer
	Rules := _MagicKeySpace_Rules()
	Erase := Rules.Space . Char
	Insert := Rules.Space
	; A pause or a final hotstring empties the buffer while the space stays.
	Before := SubStr(HSE_Buffer, -StrLen(Erase)) == Erase
		? SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - StrLen(Erase)) : ""
	SpaceTyped := Char == Rules.Space
	if (!SpaceTyped && !MagicKeySpace_TakesBack(Rules, Char, Before,
			_TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)))
		return ""
	if !SpaceTyped {
		Typographic := TypographyLayer_EditOf(Char, Before)
		if IsObject(Typographic) {
			Erase := SubStr(Typographic.Erase, 1, StrLen(Typographic.Erase) - StrLen(Char)) . Erase
			Insert := Typographic.Insert
		} else
			Insert := Char
	}
	LoggerDebug("HSE", "The space after the magic key {1}.", SpaceTyped ? "stands for the one typed" : "is taken back")
	return _MagicKeySpace_EditSpec(Erase, Insert)
}

; The transient hotstring Spec that erases Erase, the end of the text on screen, and
; types Insert.
_MagicKeySpace_EditSpec(Erase, Insert) {
	global HSE_Buffer
	if StrLen(HSE_Buffer) < StrLen(Erase)
		HSE_Buffer := Erase
	return {
		Trigger: Erase,
		Length: StrLen(Erase),
		Star: true,
		InWord: true,
		CaseSensitive: true,
		TransientKind: MenuCommand.MAGIC_KEY_SPACE,
		Replacement: Insert,
		OnlyText: true,
		FinalResult: false,
		KeepsUndo: false,
		IsPrivate: false,
		Category: MenuCommand.MAGIC_KEY_SPACE,
		Section: ""
	}
}

/**
 * Whether a bare Enter must wait: the space after a magic-key expansion is right
 * before the caret, and the end of the line goes without it.
 * @param {String} Char The end character of the key going down.
 * @returns {Boolean}
 */
MagicKeySpace_HoldsEnter(Char) {
	global HSE_Undoable
	if (Char != "`n" || !IsObject(HSE_Undoable) || !HSE_Undoable.HasOwnProp("MagicKeySpace"))
		return false
	if !_MagicKeySpace_StillThere(HSE_Undoable) || _PrefixShortcutModifierHeld()
		return false
	; The Notepad worker verifies the end character it erases, which is not there.
	Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
	return Host["Valid"] && !OutputHostTakesTextByPaste(Host)
}

/**
 * Takes the space back, then types the Enter held.
 * @returns {Boolean} True when both went out; on false the caller types the key.
 */
MagicKeySpace_CompleteEnter() {
	Effect := 0
	Space := _MagicKeySpace_Rules().Space
	HSE_FeedChar("`n", true)
	Fired := HSE_DispatchMatch(_MagicKeySpace_EditSpec(Space, ""), "`n", &Effect, false, unset, 0, false)
	if (Fired is Map) && Fired.Has("Pending")
		return true
	if Fired
		_PrefixCommitPostFireEffect(Effect)
	return Fired ? true : false
}
