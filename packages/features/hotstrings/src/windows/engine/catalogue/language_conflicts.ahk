; hotstrings/engine/catalogue/language_conflicts.ahk

; ==============================================================================
; MODULE: Hotstring Language Conflicts
; DESCRIPTION:
; « Je tape aussi en » and « Ne plus jamais corriger ce mot » (maintainer
; decisions of 2026-12-04). A bundled entry carries `conflicts = ["en", …]`,
; the languages in which a word fires it (tools/build/generators/tag-hotstring-conflicts.cjs).
; The user lists the languages they also type (hotstrings.typed_languages),
; globally and per executable (hotstrings.typed_languages_apps), and an entry
; whose tag meets the list in force never fires nor previews, unless the words
; before it show another language (expander/sentence_language.ahk). Single entries
; the user turned off (hotstrings.disabled_entries) are not registered.
; The Windows twin of _shared/hotstrings/engine/language_conflicts.lua: both
; replay _shared/tests/corpus/hotstrings/language_conflicts_vectors.json.
;
; FEATURES & RATIONALE:
; 1. Match time for the languages: a tagged Spec carries ConflictMask (one bit
;    per language of the manifest's enum), and _HSE_LanguageBlocks (match.ahk)
;    tests it against the mask of the window in front, read again only when the
;    foreground window changes. No language typed and no application list
;    leaves the resolver unset, so the default costs one property test per
;    candidate.
; 2. Load time for disabled entries: both registrars (the TSV cache and the TOML
;    fallback) skip them, every case variant with them.
; 3. Application identity: the executable, case ignored, as the game keys
;    (GameKeys_AppKey) and the vectors pin.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

; Published settings: Map("languages", Array, "apps", Map, "disabled", Array,
; "disabled_set", Map); 0 until LanguageConflicts_Publish runs.
global _LC_Settings := 0

; The last bundled entry the engine fired: Map("key", "trigger"), or 0.
global _LC_LastEntry := 0

; The window a hotstring last fired in: the menu's per-application languages name
; its executable (0 before the first).
global _LC_LastHwnd := 0





; ===============================
; ===============================
; ======= 1/ Value checks =======
; ===============================
; ===============================

/**
 * The languages a tag can name, in the manifest's order: its enum is the one source.
 * @returns {Array}
 */
LanguageConflicts_Languages() {
	static Cached := 0
	if IsObject(Cached)
		return Cached
	Entry := ManifestFindEntryByPath(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES)
	if !(Entry is Map) || !Entry.Has("enum_values") || !(Entry["enum_values"] is Array) || !Entry["enum_values"].Length
		throw Error("The manifest declares no hotstrings.typed_languages languages.")
	Cached := Entry["enum_values"]
	return Cached
}

/**
 * The bit of one language in a conflict mask, 0 for an unknown code.
 * @param {Any} Code
 * @returns {Integer}
 */
LanguageConflicts_Bit(Code) {
	if !(Code is String)
		return 0
	for Index, Known in LanguageConflicts_Languages()
		if Code == Known
			return 1 << (Index - 1)
	return 0
}

/**
 * Whether a value is a list of distinct language codes.
 * @param {Any} Value
 * @returns {Boolean}
 */
LanguageConflicts_ValidLanguages(Value) {
	if !(Value is Array)
		return false
	Seen := Map()
	for Code in Value {
		if !LanguageConflicts_Bit(Code) || Seen.Has(Code)
			return false
		Seen[Code] := true
	}
	return true
}

/**
 * A sorted copy of a list of strings.
 * @param {Array} List
 * @returns {Array}
 */
LanguageConflicts_Sorted(List) {
	Copy := []
	for Value in List
		Copy.Push(Value)
	; Insertion sort: the lists hold at most a handful of codes or entries.
	loop Copy.Length {
		I := A_Index
		while I > 1 && StrCompare(Copy[I - 1], Copy[I], true) > 0 {
			Tmp := Copy[I - 1], Copy[I - 1] := Copy[I], Copy[I] := Tmp
			I -= 1
		}
	}
	return Copy
}

/**
 * Joins strings.
 * @param {Array} List
 * @param {String} Separator
 * @returns {String}
 */
LanguageConflicts_Join(List, Separator) {
	Out := ""
	for Index, Value in List
		Out .= (Index > 1 ? Separator : "") . Value
	return Out
}

/**
 * Splits an entry's tag into its known codes and the unknown ones.
 * @param {Any} Conflicts The entry's `conflicts` value.
 * @param {VarRef} Unknown Set to the refused codes.
 * @returns {Array} The known codes.
 */
LanguageConflicts_CheckTag(Conflicts, &Unknown := "") {
	Unknown := [], Known := []
	if !(Conflicts is Array) {
		if IsSet(Conflicts) && Conflicts != ""
			Unknown.Push(String(Conflicts))
		return Known
	}
	for Code in Conflicts {
		if LanguageConflicts_Bit(Code)
			Known.Push(Code)
		else
			Unknown.Push(Code is String ? Code : Type(Code))
	}
	return Known
}

/**
 * The mask of a list of codes.
 * @param {Array} Codes
 * @returns {Integer}
 */
LanguageConflicts_TagMask(Codes) {
	Mask := 0
	for Code in Codes
		Mask |= LanguageConflicts_Bit(Code)
	return Mask
}

/**
 * The key of one bundled entry in hotstrings.disabled_entries.
 * @param {String} Group
 * @param {String} Section
 * @param {String} Trigger As written in the catalogue.
 * @returns {String}
 */
LanguageConflicts_EntryKey(Group, Section, Trigger) {
	if !(Group is String) || !RegExMatch(Group, "^[a-z0-9_]+$")
		throw ValueError("A disabled entry needs a group id.")
	if !(Section is String) || !RegExMatch(Section, "^[a-z0-9_]+$")
		throw ValueError("A disabled entry needs a section id.")
	if !(Trigger is String) || Trigger == ""
		throw ValueError("A disabled entry needs a trigger.")
	return Group . "/" . Section . "/" . Trigger
}

/**
 * Reads an entry key back.
 * @param {Any} Key
 * @returns {Map|Integer} Map("group", "section", "trigger"), 0 for a malformed key.
 */
LanguageConflicts_ParseEntryKey(Key) {
	if !(Key is String) || !RegExMatch(Key, "s)^([a-z0-9_]+)/([a-z0-9_]+)/(.+)$", &M)
		return 0
	return Map("group", M[1], "section", M[2], "trigger", M[3])
}





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

/**
 * Resolves the three settings of a [hotstrings] table. A value in another shape
 * is outdated configuration: it reads as its default and is reported.
 * @param {Map} Section The [hotstrings] table.
 * @param {Func} Report Called with the outdated leaf's dotted path (optional).
 * @returns {Map} "languages", "apps", "disabled", "disabled_set".
 */
LanguageConflicts_Resolve(Section, Report := 0) {
	Section := Section is Map ? Section : Map()
	Languages := Section.Get(ConfigLeaf.TYPED_LANGUAGES, ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES))
	if !LanguageConflicts_ValidLanguages(Languages) {
		if Report
			Report.Call(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES)
		Languages := []
	}
	Apps := Section.Get(ConfigLeaf.TYPED_LANGUAGES_APPS, Map())
	Valid := Apps is Map
	if Valid
		for App, List in Apps
			if !(App is String) || App == "" || !LanguageConflicts_ValidLanguages(List)
				Valid := false
	if !Valid {
		if Report
			Report.Call(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS)
		Apps := Map()
	}
	AppsCopy := Map()
	for App, List in Apps
		AppsCopy[App] := LanguageConflicts_Sorted(List)
	Disabled := Section.Get(ConfigLeaf.DISABLED_ENTRIES, [])
	Valid := Disabled is Array
	if Valid
		for Key in Disabled
			if !LanguageConflicts_ParseEntryKey(Key)
				Valid := false
	if !Valid {
		if Report
			Report.Call(ConfigKey.HOTSTRINGS_DISABLED_ENTRIES)
		Disabled := []
	}
	DisabledSet := Map(), DisabledList := []
	for Key in Disabled
		if !DisabledSet.Has(Key)
			DisabledSet[Key] := true, DisabledList.Push(Key)
	return Map("languages", LanguageConflicts_Sorted(Languages), "apps", AppsCopy,
		"disabled", LanguageConflicts_Sorted(DisabledList), "disabled_set", DisabledSet)
}

; The executable key, case ignored except for a macOS bundle identifier: the
; rule of GameKeys_AppKey, pinned for both by the shared vectors.
_LanguageConflicts_AppKey(Platform, App) {
	if !(App is String)
		return ""
	Trimmed := Trim(App, " `t`r`n")
	return Platform == "macos" ? Trimmed : StrLower(Trimmed)
}

; The stored key of an application whatever its case on an OS that ignores it.
_LanguageConflicts_StoredKey(Settings, Platform, Key) {
	if Settings["apps"].Has(Key)
		return Key
	if Platform == "macos"
		return ""
	for App in Settings["apps"]
		if StrLower(App) == Key
			return App
	return ""
}

/**
 * The languages in force for an application.
 * @param {Map} Settings LanguageConflicts_Resolve's result.
 * @param {String} Platform
 * @param {Any} App
 * @returns {Map} "languages" and "overridden".
 */
LanguageConflicts_LanguagesFor(Settings, Platform, App) {
	Key := _LanguageConflicts_AppKey(Platform, App)
	if Key != "" {
		Stored := _LanguageConflicts_StoredKey(Settings, Platform, Key)
		if Stored != ""
			return Map("languages", Settings["apps"][Stored], "overridden", true)
	}
	return Map("languages", Settings["languages"], "overridden", false)
}

/**
 * Whether a bundled entry is turned off by the published settings.
 * @param {String} Group
 * @param {String} Section
 * @param {String} Trigger As written in the catalogue.
 * @returns {Boolean}
 */
LanguageConflicts_IsDisabled(Group, Section, Trigger) {
	global _LC_Settings
	if !(_LC_Settings is Map) || !_LC_Settings["disabled_set"].Count
		return false
	return _LC_Settings["disabled_set"].Has(StrLower(Group) . "/" . StrLower(Section) . "/" . Trigger)
}

/**
 * The language list with one code switched.
 * @param {Array} List
 * @param {String} Code
 * @returns {Array}
 */
LanguageConflicts_Toggled(List, Code) {
	if !LanguageConflicts_Bit(Code)
		throw ValueError("Not a typed language: " . Code)
	Result := [], Found := false
	for Value in List
		if Value == Code
			Found := true
		else
			Result.Push(Value)
	if !Found
		Result.Push(Code)
	return LanguageConflicts_Sorted(Result)
}

/**
 * The application table after an application's list changes.
 * @param {Map} Settings
 * @param {String} Platform
 * @param {String} App
 * @param {Array|String} List Its own list; "" to follow the global list again.
 * @returns {Map}
 */
LanguageConflicts_AppsWith(Settings, Platform, App, List) {
	Key := _LanguageConflicts_AppKey(Platform, App)
	if Key == ""
		throw ValueError("An application identity is required to set its typed languages.")
	if List != "" && !LanguageConflicts_ValidLanguages(List)
		throw ValueError("Not a list of typed languages.")
	Stored := _LanguageConflicts_StoredKey(Settings, Platform, Key)
	Apps := Map()
	for Name, Value in Settings["apps"]
		if Name !== Stored
			Apps[Name] := Value
	if List != ""
		Apps[Key] := LanguageConflicts_Sorted(List)
	return Apps
}

/**
 * The disabled list after one entry is turned off or back on.
 * @param {Map} Settings
 * @param {String} Key
 * @param {Boolean} Disabled
 * @returns {Array}
 */
LanguageConflicts_DisabledWith(Settings, Key, Disabled) {
	if !LanguageConflicts_ParseEntryKey(Key)
		throw ValueError("Not a disabled-entry key: " . Key)
	Result := []
	for Value in Settings["disabled"]
		if Value !== Key
			Result.Push(Value)
	if Disabled
		Result.Push(Key)
	return LanguageConflicts_Sorted(Result)
}





; ==================================
; ==================================
; ======= 3/ Runtime publish =======
; ==================================
; ==================================

/**
 * The settings in force (published), or the neutral settings before boot.
 * @returns {Map}
 */
LanguageConflicts_Settings() {
	global _LC_Settings
	return _LC_Settings is Map ? _LC_Settings : LanguageConflicts_Resolve(Map())
}

/**
 * Publishes the settings of a [hotstrings] table: the matcher reads the mask
 * of the window in front through LanguageConflicts_MatchState, and the registrars the
 * disabled entries. Called at boot (ReadScriptConfig) and after a menu change;
 * a disabled-entry change also needs the registry rebuilt
 * (RebuildHotstringsLive), the languages do not.
 * @param {Map} Section The [hotstrings] leaves.
 */
LanguageConflicts_Publish(Section) {
	global _LC_Settings
	static Reported := Map()
	ReportOnce(Path) {
		if Reported.Has(Path)
			return
		Reported[Path] := true
		try LoggerWarn("Hotstrings", "{1} is not in its expected shape — read as its default.", Path)
	}
	_LC_Settings := LanguageConflicts_Resolve(Section, ReportOnce)
	State := LanguageConflicts_MatchState()
	State.hwnd := -1, State.mask := 0
	State.resolve := (_LC_Settings["languages"].Length || _LC_Settings["apps"].Count)
		? LanguageConflicts_MaskForWindow : 0
	if IsSet(HSE_AdvanceRuntimeDecisionGeneration)
		HSE_AdvanceRuntimeDecisionGeneration()
}

/**
 * The matcher's view of « Je tape aussi en »: the mask of the languages in
 * force for the window in front, read again through `resolve` only when the
 * foreground window changes (_HSE_LanguageBlocks, match.ahk). It lives with its
 * publisher so a process that loads the configuration without the matcher
 * (a settings window, a startup fixture) can still publish. `resolve` stays 0
 * while no language is typed and no application has its own list, so the
 * default costs one property test per candidate.
 * @returns {Object} {hwnd, mask, resolve}
 */
LanguageConflicts_MatchState() {
	static State := {hwnd: -1, mask: 0, resolve: 0}
	return State
}

/**
 * The [hotstrings] leaves of the parsed configuration cache, whose flat model
 * keeps the application table as its own section.
 * @param {Map} Cache The parsed config.toml.
 * @returns {Map}
 */
LanguageConflicts_SectionOfCache(Cache) {
	Section := Map()
	if !(Cache is Map)
		return Section
	Leaves := Cache.Has("hotstrings") && Cache["hotstrings"] is Map ? Cache["hotstrings"] : Map()
	for Leaf in [ConfigLeaf.TYPED_LANGUAGES, ConfigLeaf.DISABLED_ENTRIES]
		if Leaves.Has(Leaf)
			Section[Leaf] := Leaves[Leaf]
	if Leaves.Has(ConfigLeaf.TYPED_LANGUAGES_APPS)
		Section[ConfigLeaf.TYPED_LANGUAGES_APPS] := Leaves[ConfigLeaf.TYPED_LANGUAGES_APPS]
	else if Cache.Has(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS) && Cache[ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS] is Map
		Section[ConfigLeaf.TYPED_LANGUAGES_APPS] := Cache[ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS]
	return Section
}

/**
 * The executable of a window, lower case; "" when unreadable.
 * @param {Integer} Hwnd
 * @returns {String}
 */
LanguageConflicts_WindowApp(Hwnd) {
	if !Hwnd
		return ""
	try return StrLower(WinGetProcessName("ahk_id " . Hwnd))
	return ""
}

/**
 * The mask of the languages in force for a window (the matcher's resolver).
 * @param {Integer} Hwnd The foreground window.
 * @returns {Integer}
 */
LanguageConflicts_MaskForWindow(Hwnd) {
	InForce := LanguageConflicts_LanguagesFor(LanguageConflicts_Settings(), "windows", LanguageConflicts_WindowApp(Hwnd))
	return LanguageConflicts_TagMask(InForce["languages"])
}

/**
 * The last correction the menu offers to turn off: a fired bundled entry, by
 * the ids its key is made of. A personal or extension-pack group, whose id the
 * key cannot hold, is never offered (the Lua twin's fired_entry).
 * @param {Any} Group
 * @param {Any} Section
 * @param {Any} Trigger As written in the catalogue.
 * @returns {Map|Integer} Map("key", "trigger"), or 0.
 */
LanguageConflicts_FiredEntry(Group, Section, Trigger) {
	if !(Group is String) || !RegExMatch(Group, "^[a-z0-9_]+$")
		return 0
	if !(Section is String) || !RegExMatch(Section, "^[a-z0-9_]+$")
		return 0
	if !(Trigger is String) || Trigger == ""
		return 0
	return Map("key", Group . "/" . Section . "/" . Trigger, "trigger", Trigger)
}

/**
 * Notes a fired hotstring: the application it fired in, which the menu's
 * per-application languages name, and the bundled entry, which « Ne plus
 * jamais corriger « … » » turns off. A personal or dynamic entry has no
 * SourceTrigger and is never offered. Only the window handle is read here: the
 * executable's name is a process query, kept off the dispatch, and the menu
 * reads it (LanguageConflicts_LastApp).
 * @param {Object} Spec The fired Spec.
 * @param {Integer} Hwnd The window in front; read here when omitted.
 */
LanguageConflicts_NoteFired(Spec, Hwnd := unset) {
	global _LC_LastEntry, _LC_LastHwnd
	_LC_LastHwnd := IsSet(Hwnd) ? Hwnd : DllCall("GetForegroundWindow", "Ptr")
	if !Spec.HasOwnProp("SourceTrigger") || !Spec.HasOwnProp("Category") || !Spec.HasOwnProp("Section")
		return
	Entry := LanguageConflicts_FiredEntry(StrLower(Spec.Category), StrLower(Spec.Section), Spec.SourceTrigger)
	if Entry is Map
		_LC_LastEntry := Entry
}

/**
 * The last bundled entry fired, or 0.
 * @returns {Map|Integer} Map("key", "trigger"), or 0.
 */
LanguageConflicts_LastEntry() {
	global _LC_LastEntry
	return _LC_LastEntry
}

/**
 * The executable of the window a hotstring last fired in, lower case; "" before
 * the first, or once that window is gone.
 * @returns {String}
 */
LanguageConflicts_LastApp() {
	global _LC_LastHwnd
	; Nothing has fired yet: no window to name.
	if !_LC_LastHwnd
		return ""
	return LanguageConflicts_WindowApp(_LC_LastHwnd)
}
