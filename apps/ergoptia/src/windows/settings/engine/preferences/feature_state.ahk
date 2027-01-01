; settings/engine/preferences/feature_state.ahk

; ==============================================================================
; MODULE: Feature & Shortcut State Tables
; DESCRIPTION:
; The driver's runtime state tables — ScriptInformation, the script/keyboard
; shortcut slot tables (SLOTS/LABELS/DEFAULTS/FALLBACKS/SEND_CODES + assignment
; maps) and CategoryEnabled — plus the readers that populate them from config
; (ReadCategoryEnabled, IsCategoryGated, ReadScriptConfig). Extracted verbatim
; from Ergoptia.ahk (the entry-point decomposition) and #Include'd in place, so
; the global assignments still run at the same point in the boot sequence and the
; reader functions (hoisted) stay available to their boot call sites.
; ==============================================================================

; feature_state.ahk is syntax-validated on its own as well as included after
; ../../../core/lifecycle/engine/boot.ahk.  Do not dereference boot-owned path globals while constructing the
; declaration: their empty standalone values are harmless and the real driver
; has assigned both before this file executes.
; The preview-switch readers the loader publishes to. The engine includes the same
; file; an already included file is skipped.
#Include ../../../hotstrings/engine/matcher/preview_switches.ahk
#Include ../../../hotstrings/engine/expander/answer_modes.ahk
; The generated key vocabulary (a dedupe-safe include: menu_manifest.ahk names it too).
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\core\lifecycle\engine\value_check.ahk
; The magic key's layout default (a dedupe-safe include: the entry names it too).
#Include %A_LineFile%\..\..\..\..\hotstrings\engine\magic_key_rules.ahk

global _FeatureStateConfigDir := IsSet(_ConfigDir) ? _ConfigDir : ""
global _FeatureStateAhkSubDir := IsSet(_AhkSubDir) ? _AhkSubDir : ""

global ScriptInformation := Map(
		"MagicKey", _FeatureStateRequireManifestDefault(ConfigKey.HOTSTRINGS_TRIGGER_CHAR),
		; The magic key's default for the layout that types (ReadScriptConfig):
		; what an absent trigger_char means, and what the editor names as default.
		"MagicKeyDefault", _FeatureStateRequireManifestDefault(ConfigKey.HOTSTRINGS_TRIGGER_CHAR),
		; Manual override for the AltGr-as-Kana / custom-remap detection. The
		; manifest default is "auto": HotstringEngineInit() detects the family via
		; a reverse VK_RMENU→SC probe. The TOML value (under [script]) wins when
		; explicitly set to true or false; "auto" (or absent) defers to the
		; probe. Kept as an escape hatch in case the probe ever misfires on an
		; exotic layout.
		"AltGrIsKanaRemap", _FeatureStateRequireManifestDefault(ConfigKey.SCRIPT_ALT_GR_IS_KANA_REMAP),
		; Configurable file paths — all derived from _ConfigDir set above.
		; AHK-specific files (.ahk, AHK config.toml) go under ``autohotkey/`` so
		; the folder can be safely shared with the Hammerspoon driver via cloud
		; sync. Shared neutral files (hotstrings TOML, personal info) stay
		; at the root of _ConfigDir.
		"PersonalAhkPath", _FeatureStateConfigDir . _FeatureStateAhkSubDir . "personal_shortcuts.ahk",
		"PersonalTomlPath", _FeatureStateConfigDir . "hotstrings\personal_hotstrings.toml",
		"PersonalHotstringsDir", _FeatureStateConfigDir . "hotstrings\",
		"PersonalInfoTomlPath", _FeatureStateConfigDir . "personal_info.toml",
)

_FeatureStateRequireManifestDefault(Path) {
	Entry := ManifestFindEntryByPath(Path)
	if !(Entry is Map) || !Entry.Has("default")
		throw Error("Missing required feature manifest default: " . Path)
	return Entry["default"]
}

; Builds detached assignments from the canonical platform section.
_FeatureStateDefaultsForSection(Section) {
	Values := Map()
	for Entry in ManifestFeaturesForSection(Section)
		Values[Entry["id"]] := ManifestDefaultFor(Entry["path"])
	return Values
}

; Script-management hotkey slots. Each AltGr+key combo dispatches to an action
; from GESTURE_ACTIONS (see modules/gestures.ahk) so the user can re-purpose
; them via the tray menu the same way they configure trackpad gestures.
; ``DEFAULTS`` come from the manifest; ``FALLBACKS`` is the key a chord sends
; when its AltGr turns out not to be physical (a latched prefix) or a pause
; began between the press and its thread; ``SCAN_CODES`` is the key AltGr
; modifies, which names the chord hotkeys and the GetKeyState double-check
; guarding against AltGr+Enter pause-bug-style misfires.
#Include ../../../../common/settings/engine/publication/binding_identity.ahk
; Bring the compiled data owner forward, without running its later config read.
#Include %A_LineFile%/../../../../keyboard/engine/tap_keys.ahk
global _TapKeyBindingPublication := ConfigBindingIdentityTapPublication(TAP_KEY_ORDER, TAP_KEY_SCANCODES)
global SCRIPT_SHORTCUT_SLOTS := [
		"script_altgr_enter",
		"script_altgr_backspace",
		"script_altgr_delete",
		"script_altgr_escape",
]
; Only this compiled complete declaration publishes the script binding domain.
; Readers do not infer it from active assignments or reread a catalogue.
global _ScriptShortcutBindingPublication := ConfigBindingIdentityScriptPublication(SCRIPT_SHORTCUT_SLOTS)
global SCRIPT_SHORTCUT_LABELS := Map(
		"script_altgr_enter",     "sg_labels.script_altgr_enter",
		"script_altgr_backspace", "sg_labels.script_altgr_backspace",
		"script_altgr_delete",    "sg_labels.script_altgr_delete",
		"script_altgr_escape",    "sg_labels.script_altgr_escape",
)
global SCRIPT_SHORTCUT_DEFAULTS := _FeatureStateDefaultsForSection(ConfigKey.SHORTCUTS_SCRIPT_CONTROL)
global SCRIPT_SHORTCUT_FALLBACKS := Map(
		"script_altgr_enter", "{Enter}",
		"script_altgr_backspace", "{BackSpace}",
		"script_altgr_delete", "{Delete}",
		"script_altgr_escape", "{Escape}",
)
global SCRIPT_SHORTCUT_SCAN_CODES := Map(
		"script_altgr_enter", "SC01C",
		"script_altgr_backspace", "SC00E",
		"script_altgr_delete", "SC153",
		"script_altgr_escape", "SC001",
)
; The switch at the head of « Raccourcis de gestion du script »: off leaves
; every chord to the system and keeps the slots' actions.
global ScriptShortcutChordsOn := _FeatureStateRequireManifestDefault("shortcuts.script_control.chords_enabled")
global ScriptShortcutAssignments := Map()
for _FeatureStateIndex, _FeatureStateSlot in SCRIPT_SHORTCUT_SLOTS {
		ScriptShortcutAssignments[_FeatureStateSlot] := SCRIPT_SHORTCUT_DEFAULTS[_FeatureStateSlot]
}

; Configurable keyboard shortcuts — Ctrl/Win/Alt × a-z, 0-9 and special keys.
; Each slot id is a neutral chord id (e.g. "meta_a", "primary_b").
; Defaults below mirror the legacy hard-coded shortcuts so a fresh install
; behaves identically to before while giving the user full control via the menu.
global KEYBOARD_SHORTCUT_DEFAULTS := _FeatureStateDefaultsForSection(ConfigKey.SHORTCUTS_KEYBOARD)
global KeyboardShortcutAssignments := Map()

; ParseTomlFile / IniCacheGet / ResolveConfigPath are defined in
; core/text/engine/toml/helpers.ahk
; (included above) so the test runner can exercise them in isolation.

; Category-level gating state (master-toggle refactor).
;
; The master toggle at the top of every category submenu ("Activer la
; disposition" / "Désactiver les raccourcis" / ...) used to flip every
; individual feature in the category to the same value, destroying the
; user's per-feature choices on every master click. The new design
; separates the master gate (this Map) from the per-feature .Enabled
; flags: toggling the master flips ``CategoryEnabled[Category]`` only,
; and ``ApplyMasterGatesToFeatures`` in core/lifecycle/engine/master_gates.ahk forces
; the corresponding Features entries to false at boot — a disabled
; category propagates as all Features entries reading false at the HotIf
; level, but the underlying per-feature choices persisted on disk are
; preserved for when the user re-enables the master.
;
; Missing gates inherit the manifest's neutral defaults. Explicit user choices
; are loaded from [category_enabled] without importing recommendations.
global CategoryEnabled := Map(
		"Layout", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("Layout")),
		"Shortcuts", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("Shortcuts")),
		"Hotstrings", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("Hotstrings")),
		"TapHolds", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("TapHolds")),
		; « Combinaisons de touches », the only gate of the AltGr / LAlt / CapsLock
		; combination families, whatever Shortcuts says (ApplyMasterGatesToFeatures).
		"KeyCombinations", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("KeyCombinations")),
		; Per-TOML-file hotstring sub-category gates. Independent of the top
		; Hotstrings master above: a category file can be switched off while the
		; rest of the hotstrings stay live. The parent menu checkmark for each
		; category follows ITS gate (not whether every section is checked), and
		; ApplyMasterGatesToFeatures zeroes only that category's features when off.
		; Absent subordinate gates remain neutral too.
		"Autocorrection", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("Autocorrection")),
		"DistancesReduction", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("DistancesReduction")),
		"SFBsReduction", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("SFBsReduction")),
		"Rolls", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("Rolls")),
		"MagicKey", _FeatureStateRequireManifestDefault("category_enabled." . _FeatureStateCategoryKey("MagicKey")),
)

; Hotstring categories that deliberately have NO dedicated gate above: they follow the
; Hotstrings master. The tray menu still queries them per category, so IsCategoryGated
; answers with the master's state rather than logging schema drift. Single source of
; truth for that pass-through — menu_engine.ahk previously open-coded the exclusion.
global CATEGORY_FOLLOWS_HOTSTRINGS_MASTER := Map(
		"DynamicHotstrings", true,
		"Personal",          true,
)


; Only the actual published bootstrap cache has authored type provenance.
; Project outdated manifest leaves into detached section copies so strict
; detached-map validators and the retained canonical snapshot stay unchanged.
_FeatureStateAdmitBootCache(Cache, Sections) {
	Snapshot := ConfigTomlBootSnapshot(Cache)
	if !IsObject(Snapshot)
		return Cache
	Effective := Cache, Copied := Map()
	for Row in Snapshot.Rows {
		if !Sections.Has(Row.Section)
			continue
		Entry := ManifestFindEntryByPath(Row.Section . "." . Row.Key)
		; Dynamic/private gates keep their existing owner contract. They do not
		; acquire an invented static manifest default through this projection.
		if !(Entry is Map) || !Entry.Has("default")
			continue
		if TomlConfigValueMatchesManifest(Row.Section, Row.Key, Row.Value,
				&ExpectedType, TOML_StripInlineComment(Row.Raw))
			continue
		if Effective == Cache
			Effective := Cache.Clone()
		if !Copied.Has(Row.Section) {
			Effective[Row.Section] := Cache[Row.Section].Clone()
			Copied[Row.Section] := true
		}
		Effective[Row.Section][Row.Key] := _ConfigTomlNativeValue(ManifestDefaultFor(Entry["path"]))
	}
	return Effective
}

ReadCategoryEnabled(Cache) {
		global CategoryEnabled
		Cache := _FeatureStateAdmitBootCache(Cache, Map(ConfigLeaf.CATEGORY_ENABLED, true))
		for Category, _Default in CategoryEnabled {
				Raw := _FeatureStateIniGet(Cache, ConfigLeaf.CATEGORY_ENABLED, _FeatureStateCategoryKey(Category))
				if (Raw == "_") {
						continue
				}
				CategoryEnabled[Category] := _FeatureStateValidateBoolean(
					Raw, "category_enabled." . _FeatureStateCategoryKey(Category))
		}
}

; Returns true when the master gate for ``Category`` is on. Used by
; the mirrors (to apply gating when populating Features) and by the
; tray-menu rendering (to label the master toggle and parent menu).
IsCategoryGated(Category) {
		global CategoryEnabled, CATEGORY_FOLLOWS_HOTSTRINGS_MASTER
		; Categories that deliberately own NO gate and follow the Hotstrings master.
		; The tray menu legitimately asks about them per category, so answer with the
		; master's state instead of crying schema drift — that warning fired on every
		; menu build and every boot, drowning the must-investigate WARNING log.
		if CATEGORY_FOLLOWS_HOTSTRINGS_MASTER.Has(Category)
				Category := "Hotstrings"
		if !CategoryEnabled.Has(Category)
				return ManifestDefaultFor("category_enabled." . _FeatureStateCategoryKey(Category))
		return CategoryEnabled[Category]
}

ReadScriptConfig(Cache) {
		Cache := _FeatureStateAdmitBootCache(Cache, Map("hotstrings", true, "script", true, "layout", true))
		; The magic key is a configured character, [hotstrings] trigger_char. Its
		; default follows the OS layout (MagicKeyLayoutDefaultFor): ù on AZERTY,
		; ; on QWERTY, the manifest's elsewhere and under an emulated layout.
		ScriptInformation["MagicKeyDefault"] := MagicKeyLayoutDefaultFor(_FeatureStateEmulates(Cache),
			KS_ResolveKeyboardLayout())
		Raw := _FeatureStateIniGet(Cache, "hotstrings", ConfigLeaf.TRIGGER_CHAR)
		ScriptInformation["MagicKey"] := Raw != "_" ? _FeatureStateValidateTriggerChar(Raw)
				: ScriptInformation["MagicKeyDefault"]
		; AltGr-as-Kana manual override. Default "auto" defers to the reverse
		; VK_RMENU→SC probe in HotstringEngineInit(); "true" / "false" force the
		; respective mode. Lives in [script] so the user can lock it once per
		; machine if auto-detection misfires on an exotic layout.
		RawKana := _FeatureStateIniGet(Cache, "script", ConfigLeaf.ALT_GR_IS_KANA_REMAP)
		if RawKana != "_"
				ScriptInformation["AltGrIsKanaRemap"] :=
					_FeatureStateReadKanaOverride(Cache, RawKana)
		; Missing repeat-key intent restores the same neutral baseline as first boot.
		global HSE_RepeatEnabled
		RawRepeat := _FeatureStateIniGet(Cache, "hotstrings", ConfigLeaf.REPEAT_KEY_ENABLED)
		if RawRepeat != "_"
				HSE_RepeatEnabled := _FeatureStateValidateBoolean(
					RawRepeat, ConfigKey.HOTSTRINGS_REPEAT_KEY_ENABLED)
		else
				HSE_RepeatEnabled := ManifestDefaultFor(ConfigKey.HOTSTRINGS_REPEAT_KEY_ENABLED)
		; When the engine forgets the current word: after a pause, after a click.
		global HSE_IdleResetSeconds, HSE_ClickResetsWord
		HSE_IdleResetSeconds := _FeatureStateIdleResetSeconds(
			_FeatureStateIniGet(Cache, "hotstrings", ConfigLeaf.IDLE_RESET_SECONDS))
		global HSE_CascadeMaxArrows
		HSE_CascadeMaxArrows := _FeatureStateCascadeMaxArrows(
			_FeatureStateIniGet(Cache, ConfigKey.HOTSTRINGS, ConfigLeaf.CASCADE_MAX_ARROWS))
		global HSE_ReminderMode
		HSE_ReminderMode := _FeatureStateReminderMode(
			_FeatureStateIniGet(Cache, ConfigKey.HOTSTRINGS, ConfigLeaf.REMINDER_MODE))
		RawClick := _FeatureStateIniGet(Cache, "hotstrings", ConfigLeaf.CLICK_RESETS_WORD)
		if RawClick != "_"
				HSE_ClickResetsWord := _FeatureStateValidateBoolean(
					RawClick, ConfigKey.HOTSTRINGS_CLICK_RESETS_WORD)
		else
				HSE_ClickResetsWord := ManifestDefaultFor(ConfigKey.HOTSTRINGS_CLICK_RESETS_WORD)
		; ...and after an arrow key, a shortcut, a tap-hold key's own output.
		global HSE_ArrowResetsWord, HSE_ShortcutResetsWord, HSE_TapHoldResetsWord
		HSE_ArrowResetsWord := _FeatureStateWordResetFlag(Cache, ConfigLeaf.ARROW_RESETS_WORD)
		HSE_ShortcutResetsWord := _FeatureStateWordResetFlag(Cache, ConfigLeaf.SHORTCUT_RESETS_WORD)
		HSE_TapHoldResetsWord := _FeatureStateWordResetFlag(Cache, ConfigLeaf.TAP_HOLD_RESETS_WORD)
		; Whether a Backspace right after an expansion undoes it, and for how long.
		global HSE_BackspaceRestoreEnabled, HSE_BackspaceRestoreWindowMs
		HSE_BackspaceRestoreEnabled := _FeatureStateWordResetFlag(Cache, ConfigLeaf.BACKSPACE_RESTORE_ENABLED)
		HSE_BackspaceRestoreWindowMs := _FeatureStateBackspaceRestoreWindowMs(
			_FeatureStateIniGet(Cache, "hotstrings", ConfigLeaf.BACKSPACE_RESTORE_WINDOW_MS))
		; Whether a space follows a hotstring the magic key expanded.
		global HSE_MagicKeySpaceEnabled
		HSE_MagicKeySpaceEnabled := _FeatureStateWordResetFlag(Cache, ConfigLeaf.MAGIC_KEY_SPACE_ENABLED)
		; Whether the exchange rates are asked each day.
		global HSE_QuickRatesDaily
		HSE_QuickRatesDaily := _FeatureStateWordResetFlag(Cache, ConfigLeaf.QUICK_RATES_DAILY)
		; What « = » does after a sum or a question.
		for AnswerKey in HSE_AnswerModeKeys()
			HSE_AnswerModePublish(AnswerKey, _FeatureStateAnswer(_FeatureStateIniGet(Cache, ConfigKey.HOTSTRINGS, AnswerKey),
				ConfigKey.HOTSTRINGS . "." . AnswerKey, ["offer", "write", "off"]))
		; The preview-bubble switches: the stored value, or the manifest default.
		global HSE_PreviewSwitches
		HSE_PreviewSwitches := Map()
		for PreviewKey in HSE_PreviewSwitchKeys()
				HSE_PreviewSwitches[PreviewKey] := _FeatureStateWordResetFlag(Cache, PreviewKey)
		; « Je tape aussi en » and the disabled entries, before any section registers.
		if IsSet(LanguageConflicts_Publish)
				LanguageConflicts_Publish(LanguageConflicts_SectionOfCache(Cache))
		if IsSet(HSE_AdvanceRuntimeDecisionGeneration)
				HSE_AdvanceRuntimeDecisionGeneration()
		; Paths are always derived from _ConfigDir at startup and are never persisted.
}

; One event word-reset setting under [hotstrings], validated like
; click_resets_word, or its manifest default when absent.
; @param Cache {Map} The parsed configuration cache.
; @param Key {String} The leaf under [hotstrings].
; @returns {Boolean}
_FeatureStateWordResetFlag(Cache, Key) {
	Raw := _FeatureStateIniGet(Cache, "hotstrings", Key)
	if (Raw == "_")
		return ManifestDefaultFor("hotstrings." . Key)
	return _FeatureStateValidateBoolean(Raw, "hotstrings." . Key)
}

_FeatureStateValidateBoolean(Value, Path) {
	if !(Value is Integer) || (Value != 0 && Value != 1)
		throw ValueError(Path . " must be a TOML boolean")
	return Value == 1
}

; The configured idle delay, or the manifest default for an absent value. A
; value that is no finite non-negative number is outdated configuration: one
; WARNING, read as absent, never a boot failure.
; @param Raw {Any} The raw TOML value, "_" when absent.
; @returns {Number} Seconds; 0 disables the idle reset.
_FeatureStateIdleResetSeconds(Raw) {
	Default := ManifestDefaultFor(ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS)
	if Raw == "_"
		return Default
	; The shared value schema's declaration (a number of seconds within its
	; range); the value check needs no hotstring engine, so this reader still
	; boots without it (tests/support/feature_state_boot_smoke.ahk).
	Checked := ValueCheckValue(ValueCheckEntryFor(ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS), Raw)
	if Checked["ok"]
		return Raw
	try LoggerWarn("Config", "hotstrings.idle_reset_seconds '{1}' is refused ({2}, {3} to {4} s) — using {5} s.",
		Raw is Object ? Type(Raw) : String(Raw), Checked["reason"], Checked["min"], Checked["max"], Default)
	return Default
}

; The configured Backspace undo window, or the manifest default for an absent
; value. A value outside the value schema's whole-millisecond range is outdated
; configuration: one WARNING, read as absent, never a boot failure.
; @param Raw {Any} The raw TOML value, "_" when absent.
; @returns {Integer} Milliseconds after an expansion during which Backspace undoes it.
_FeatureStateBackspaceRestoreWindowMs(Raw) {
	Default := ManifestDefaultFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS)
	if Raw == "_"
		return Default
	Checked := ValueCheckValue(ValueCheckEntryFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS), Raw)
	if Checked["ok"]
		return Raw
	try LoggerWarn("Config", "hotstrings.backspace_restore_window_ms '{1}' is refused ({2}, {3} to {4} ms) — using {5} ms.",
		Raw is Object ? Type(Raw) : String(Raw), Checked["reason"], Checked["min"], Checked["max"], Default)
	return Default
}

; The configured cascade arrow count, or the manifest default for an absent value. A
; value that is no whole number from 1 to 10 is outdated configuration: one
; WARNING, read as absent, never a boot failure.
; @param Raw {Any} The raw TOML value, "_" when absent.
; @returns {Integer} 1 is a single expansion (no cascade).
_FeatureStateCascadeMaxArrows(Raw) {
	Default := ManifestDefaultFor(ConfigKey.HOTSTRINGS_CASCADE_MAX_ARROWS)
	if Raw == "_"
		return Default
	; HSE_ValidCascadeMaxArrows's rule, restated because this reader also boots
	; without the hotstring engine (tests/support/feature_state_boot_smoke.ahk).
	if (Raw is Integer) and Raw >= 1 and Raw <= 10
		return Raw
	try LoggerWarn("Config", "hotstrings.cascade_max_arrows '{1}' is not a whole number from 1 to 10 — using {2}.",
		Raw is Object ? Type(Raw) : String(Raw), Default)
	return Default
}

; The configured reminder mode, or the manifest default for an absent value.
; @param Raw {Any} The raw TOML value, "_" when absent.
; @returns {String} "off", "reminder" or "strict".
_FeatureStateReminderMode(Raw) {
	return _FeatureStateAnswer(Raw, ConfigKey.HOTSTRINGS_REMINDER_MODE, ["off", "reminder", "strict"])
}

; The configured answer of a setting that has several, or the manifest default for
; an absent value. Another value is outdated configuration: one WARNING, read as
; absent, never a boot failure. The answers are restated because this reader also
; boots without the engines (tests/support/feature_state_boot_smoke.ahk).
; @param Raw {Any} The raw TOML value, "_" when absent.
; @param Path {String} The setting.
; @param Answers {Array} What it accepts.
; @returns {String}
_FeatureStateAnswer(Raw, Path, Answers) {
	Default := ManifestDefaultFor(Path)
	if Raw == "_"
		return Default
	Known := ""
	for Index, Answer in Answers {
		if Raw is String && Raw == Answer
			return Raw
		Known .= (Index == 1 ? "" : Index == Answers.Length ? " or " : ", ") . Answer
	}
	try LoggerWarn("Config", "{1} '{2}' is not {3} — using {4}.", Path, Raw is Object ? Type(Raw) : String(Raw), Known, Default)
	return Default
}

_FeatureStateReadKanaOverride(Cache, Value) {
	if ConfigTomlTryReadBootValue(Cache, ConfigKey.SCRIPT, ConfigLeaf.ALT_GR_IS_KANA_REMAP, &Admitted)
		Value := Admitted
	return _FeatureStateValidateKanaOverride(Value)
}

_FeatureStateValidateKanaOverride(Value) {
	if Value is String {
		; Manifest enum admission is case-insensitive; runtime owns one sentinel.
		if Value = "auto"
			return "auto"
		throw ValueError("script.alt_gr_is_kana_remap must be 'auto' or a TOML boolean")
	}
	return _FeatureStateValidateBoolean(Value,
		ConfigKey.SCRIPT_ALT_GR_IS_KANA_REMAP)
}

; Whether config.toml makes an emulated layout type: the built-in Ergopti
; emulation's base layer or a selected registry layout.
_FeatureStateEmulates(Cache) {
	Base := _FeatureStateIniGet(Cache, "layout", ConfigLeaf.ERGOPTI_BASE)
	Selected := _FeatureStateIniGet(Cache, "layout", ConfigLeaf.EMULATED_LAYOUT)
	return (Base == true) || ((Selected is String) && Selected != "" && Selected != "_")
}

_FeatureStateValidateCodePoint(Value, Path) {
	; AHK's Unicode PCRE dot counts code points, so astral characters are not
	; double-counted as their UTF-16 surrogate pair.
	if !(Value is String) || !RegExMatch(Value, "s)^.$")
		throw ValueError(Path . " must contain exactly one Unicode code point")
	return Value
}

_FeatureStateValidateTriggerChar(Value) {
	; Keep the runtime boundary aligned with config.schema.json.
	return _FeatureStateValidateCodePoint(Value, ConfigKey.HOTSTRINGS_TRIGGER_CHAR)
}

; IniCacheGet belongs to the configuration-loader boundary.  It is included
; before this module in Ergoptia.ahk, so call it directly.  The former
; function-object indirection can itself throw "Invalid base" at boot,
; which hid a valid config behind a fatal startup error.
_FeatureStateIniGet(Cache, Section, Key) {
		return IniCacheGet(Cache, Section, Key)
}

; Category-key normalization is owned by ../io.ahk.  AHK resolves function
; declarations across the complete #Include graph before executing auto-run
; code, so the direct call remains valid although ../io.ahk appears later
; in the source.  Keep one canonical mapping rather than duplicating it here.
_FeatureStateCategoryKey(Category) {
		return _CategoryEnabledKey(Category)
}
