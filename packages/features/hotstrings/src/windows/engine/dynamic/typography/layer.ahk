; hotstrings/engine/dynamic/typography/layer.ahk

; ==============================================================================
; MODULE: Typography Layer
; DESCRIPTION:
; The one owner of typography while typing on Windows
; (design page typography.md): its settings, the rules with their memory of the
; text (typography.ahk), the applications where it stays silent, and its menu
; rows. The Windows twin of common/hotstrings/engine/dynamic/typography/layer.lua.
;
; FEATURES & RATIONALE:
; 1. An edit is a transient hotstring Spec, so it takes the hotstring's burst,
;    owners (Notepad, terminal), ledger and Backspace undo unchanged. The
;    watcher asks last, when no hotstring, fallback or dictionary correction
;    answered the character.
; 2. Off costs one test per key: the data is read when the switch turns on.
; 3. The application in front and the field are asked for only when a rule
;    answers. An unknown application or a secure field gets no typography.
; 4. Typed text is never logged.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\typography.ahk
#Include %A_LineFile%\..\..\..\..\..\_generated\config_keys.ahk

; The layer once TypographyLayer_Init ran, 0 before.
global _TypographyLayer := 0






; ====================================
; ====================================
; ======= 1/ Lifecycle ===============
; ====================================
; ====================================

/**
 * Creates the layer. Called once, from the timer the boot arms after ready.
 */
TypographyLayer_Init() {
	global _TypographyLayer
	if IsObject(_TypographyLayer)
		throw Error("The typography layer is already initialized.")
	_TypographyLayer := { Data: 0, Engine: 0,
		SecureFieldFn: SFD_IsSecureField, AppFn: _DictionaryLayer_ForegroundApp }
	LoggerDebug("Typography", "Typography layer initialized.")
}

/**
 * The boot's entry, from a one-shot timer armed after « Driver fully
 * initialised — ready ».
 */
TypographyLayer_BootStart() {
	try {
		TypographyLayer_Init()
		TypographyLayer_Sync()
	} catch as Err
		LoggerError("Typography", "The typography layer could not start: {1}.", Err.Message)
}

/**
 * Applies the settings: reads the rules when the switch is on, else releases
 * them. Called at the start and after every change; nothing before the start.
 */
TypographyLayer_Sync() {
	global _TypographyLayer
	if !IsObject(_TypographyLayer)
		return
	TypographyLayer_Apply({
		Active: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE),
		Apostrophe: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_APOSTROPHE),
		Quotes: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES),
		Spaces: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_SPACES),
		Ellipsis: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ELLIPSIS),
		Dashes: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_DASHES),
		Language: _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)
	})
}

/**
 * Turns the layer on or off with the given settings.
 * @param {Object} Settings Active, then Typography_New's settings.
 */
TypographyLayer_Apply(Settings) {
	global _TypographyLayer
	Layer := _TypographyLayer
	Layer.Engine := 0
	if !Settings.Active {
		LoggerDebug("Typography", "Typography is off.")
		return
	}
	if !IsObject(Layer.Data)
		_TypographyLayer_Load(Layer)
	Layer.Engine := Typography_New(Layer.Data, Settings)
	LoggerInfo("Typography", "Typography is on ({1} rules).", Settings.Language)
}

; Reads the rules and the excluded applications, once: the layer's own, and the
; terminals and code editors the dictionary layer already leaves alone.
_TypographyLayer_Load(Layer) {
	global _SharedDir
	Data := JsonParse(FileRead(_SharedDir . "\hotstrings\data\typography.json", "UTF-8"))
	Layer.IsOwnExcluded := Dictionary_AppMatcher(Data["excluded"], "windows")
	Layer.IsEditor := Dictionary_ExcludedAppMatcher(_SharedDir . "\dictionary\data", "windows")
	Layer.Data := Data
}

; A leaf of the section as the user set it; a value of another shape is outdated
; configuration, read as its default.
_TypographyLayer_Setting(Path) {
	global Features
	Default := ManifestDefaultFor(Path)
	Loc := IsSet(Features) ? FeatureDesiredLocateV2(Features, Path) : false
	if !(Loc is Map) || !Loc["v2_node"].Has(Loc["key"])
		return Default
	Value := Loc["v2_node"][Loc["key"]]
	IsValid := Path == ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE
		? _Dictionary_Holds(TypographyLayer_Languages(), Value)
		: Value is Integer && (Value == 0 || Value == 1)
	if IsValid
		return Value
	LoggerWarn("Typography", "{1} has an unexpected value — read as its default.", Path)
	return Default
}

/**
 * The codes of the languages with rules, in the manifest's order.
 * @returns {Array}
 */
TypographyLayer_Languages() {
	return ManifestFindEntryByPath(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)["enum_values"]
}





; ====================================
; ====================================
; ======= 2/ Typing ==================
; ====================================
; ====================================

/**
 * The typographic edit of the character just fed to the engine, as a transient
 * hotstring Spec for HSE_DispatchMatch, or "".
 * @param {String} Char The character typed.
 * @returns {Object|String}
 */
TypographyLayer_Spec(Char) {
	global _TypographyLayer, HSE_Buffer, HSE_StartIsWordBoundary
	Layer := _TypographyLayer
	if !IsObject(Layer) || !IsObject(Layer.Engine) || A_IsSuspended
		return ""
	Before := SubStr(HSE_Buffer, 1, Max(0, StrLen(HSE_Buffer) - StrLen(Char)))
	Correction := Typography_Typed(Layer.Engine, Char, Before, HSE_StartIsWordBoundary)
	if !IsObject(Correction)
		return ""
	if !_TypographyLayer_Admits(Layer) {
		Typography_Forget(Layer.Engine)
		return ""
	}
	; After a pause the edit may reach further back than the buffer: these
	; characters precede the caret, and the undo reads them from the buffer.
	if StrLen(HSE_Buffer) < StrLen(Correction.Erase)
		HSE_Buffer := Correction.Erase
	; After « and its space a word starts: the matcher forgets them as it does a
	; final output, and the layer keeps them (_HSE_ForgetFinalOutput).
	OpensWord := InStr(Layer.Data["no_break"], SubStr(Correction.Insert, -1)) > 0
	LoggerDebug("Typography", "Edit ({1}).", Correction.Kind)
	return {
		Trigger: Correction.Erase,
		Length: StrLen(Correction.Erase),
		Star: true,
		InWord: true,
		CaseSensitive: true,
		TransientKind: "typography",
		Replacement: Correction.Insert,
		OnlyText: true,
		FinalResult: OpensWord,
		OpensWord: OpensWord,
		; A conversion taken back is no expansion: Backspace deletes a character.
		KeepsUndo: Correction.Undoable,
		IsPrivate: false,
		Category: Layer.Data["category"],
		Section: Layer.Data["section"]
	}
}

/**
 * What typography makes of a character typed after a given text, for a caller that
 * makes the edit itself (magic_key_space.ahk).
 * @param {String} Char The character typed.
 * @param {String} Before The text it follows.
 * @returns {Object|String} Typography_Typed's {Kind, Erase, Insert, Undoable}, or "".
 */
TypographyLayer_EditOf(Char, Before) {
	global _TypographyLayer, HSE_StartIsWordBoundary
	Layer := _TypographyLayer
	if !IsObject(Layer) || !IsObject(Layer.Engine) || A_IsSuspended || !_TypographyLayer_Admits(Layer)
		return ""
	return Typography_Typed(Layer.Engine, Char, Before, HSE_StartIsWordBoundary)
}

; Whether the window and the field in front take typography.
_TypographyLayer_Admits(Layer) {
	global HSE_PersonalOnly
	; hotstrings.personal_only_apps: only the user's own hotstrings run there.
	if HSE_PersonalOnly || QuietTyping_IsOn()
		return false
	App := StrLower(Layer.AppFn.Call())
	if App == "" || Layer.IsOwnExcluded.Call(App) || Layer.IsEditor.Call(App)
		return false
	return !Layer.SecureFieldFn.Call()
}

/**
 * Keeps the text a pause, Enter or a final hotstring is about to forget.
 * @param {String} Buffer The buffer before its reset.
 */
TypographyLayer_Hold(Buffer) {
	global _TypographyLayer
	if IsObject(_TypographyLayer) && IsObject(_TypographyLayer.Engine)
		Typography_Hold(_TypographyLayer.Engine, Buffer)
}

/**
 * Follows a Backspace.
 * @param {String} Char The character it took from the buffer, "" when that was empty.
 * @param {Boolean} LeftEmpty Whether the buffer is empty now.
 */
TypographyLayer_Backspaced(Char, LeftEmpty := false) {
	global _TypographyLayer
	if IsObject(_TypographyLayer) && IsObject(_TypographyLayer.Engine)
		Typography_Backspaced(_TypographyLayer.Engine, Char, LeftEmpty)
}

/**
 * Follows the return to the buffer of a text that was kept.
 * @param {Integer} Count How many characters of the kept text are gone from it.
 */
TypographyLayer_Erased(Count) {
	global _TypographyLayer
	if IsObject(_TypographyLayer) && IsObject(_TypographyLayer.Engine)
		Typography_Erased(_TypographyLayer.Engine, Count)
}

/**
 * Records that Backspace gave a text back: its place is left alone.
 * @param {String} Text The text given back.
 */
TypographyLayer_Undone(Text) {
	global _TypographyLayer
	if IsObject(_TypographyLayer) && IsObject(_TypographyLayer.Engine)
		Typography_Undone(_TypographyLayer.Engine, Text)
}

/**
 * Forgets the text: the caret moved elsewhere, or another field has the focus.
 */
TypographyLayer_Forget() {
	global _TypographyLayer
	if IsObject(_TypographyLayer) && IsObject(_TypographyLayer.Engine)
		Typography_Forget(_TypographyLayer.Engine)
}





; ====================================
; ====================================
; ======= 3/ Settings and menu =======
; ====================================
; ====================================

/**
 * Toggles one switch of the section from its menu row and applies it live.
 * @param {String} Path A switch under ConfigKey.HOTSTRINGS_TYPOGRAPHY.
 * @returns {Object} {handled, ok} for ToggleFeatureV2 (paused when refused for the pause).
 */
TypographyLayer_ToggleFeature(Path) {
	if A_IsSuspended {
		NotifyPausedRefusal("The typography switch")
		return { handled: true, ok: false, paused: true }
	}
	return { handled: true, ok: TypographyLayer_Write(Path, !_TypographyLayer_Setting(Path)) }
}

/**
 * Persists one setting of the section, then applies the section.
 * @param {String} Path A leaf under ConfigKey.HOTSTRINGS_TYPOGRAPHY.
 * @param {Boolean|String} Value
 * @returns {Boolean} True once written and applied.
 */
TypographyLayer_Write(Path, Value) {
	global Features
	Written := WriteFeatureV2(Features, Path, Value)
	if !(Written is Integer) || Written != true
		return false
	LoggerInfo("Typography", "{1} updated.", Path)
	TypographyLayer_Sync()
	RebuildTrayMenu()
	return true
}

/**
 * « Règles typographiques »: one row per language, the one in force checked.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists the choice.
 * @returns {Array} The rows for the menu renderer.
 */
TypographyMenuRows(WriteFn := TypographyLayer_Write) {
	Path := ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE
	Current := _TypographyLayer_Setting(Path)
	Write(Code) => (*) => WriteFn.Call(Path, Code)
	Items := []
	for Code in TypographyLayer_Languages()
		Items.Push(Map("label", HotstringsLanguageName(Code), "checked", Code == Current, "action", Write(Code)))
	return [Map("label", LabelValue(t("menu.hotstrings.typography.language"), HotstringsLanguageName(Current)),
		"items", Items)]
}
