; hotstrings/engine/catalogue/config.ahk

; ==============================================================================
; MODULE: Hotstrings Config (shim)
; DESCRIPTION:
; Entry-point for the hotstrings configuration subsystem. Declares all
; module-level globals so both sub-modules can reference them without circular
; dependency issues, then loads the sub-modules in order:
;   io.ahk        — boot-time defaults, override file I/O.
;   catalogue.ahk — resolve API and terminator catalogue helpers.
; ==============================================================================

; Ultimate fallback when neither a user override nor a TOML default is set.
; LOADED AT BOOT from the shared cross-driver canon
; (_shared/hotstrings/data/catalogue/defaults.toml) by HotstringsConfigLoadSharedDefaults() —
; the SINGLE source shared verbatim with the Hammerspoon driver. They start
; empty so a missing file/key fails fast (rule 5.3) rather than masking driver
; drift behind a hardcoded literal (rules 5.2 / 5.4). ``GLOBAL_DEFAULT_COLOR``
; remains the single source of truth for "no color set" — every per-category
; lookup that finds nothing else lands here.
global GLOBAL_DEFAULT_DELAY := ""
global GLOBAL_DEFAULT_COLOR := ""

; Default activation delay (seconds) for the dynamic hotstrings (dates, phone /
; SSN / IBAN prefixes). Loaded from _shared/hotstrings/data/catalogue/defaults.toml
; [delays] dynamichotstrings_sec by HotstringsConfigLoadSharedDefaults() — the
; SINGLE source shared verbatim with the macOS DELAYS_DEFAULT.dynamichotstrings —
; so it can never drift behind a re-typed literal (rules 5.2 / 5.4). Starts empty
; and fails fast on a missing key. It is declared HERE, in the early-loaded config
; layer, because the tray "Delays" submenu reads it while building the menu at
; startup (initMenu); the loader runs before that (Ergoptia.ahk: the
; HotstringsConfigLoadSharedDefaults call precedes the menu build), so the value
; is populated in time. The user's "dynamichotstrings" delay override takes priority.
global DYN_HOTSTRINGS_DEFAULT_DELAY := ""

; Per-category baseline that overrides ``GLOBAL_DEFAULT_COLOR`` only when no
; TOML _meta or user override sets a color. Both baselines load at boot from the
; shared canon — "personal" from _shared/hotstrings/data/catalogue/defaults.toml via
; HotstringsConfigLoadSharedDefaults() (kept in lock-step with macOS), and
; "llm_prediction" from the canonical AI loading hex
; (_shared/core/ui/data/tooltip/constants.toml [accent_colors] ai_loading_hex, exposed as
; UI_AI_LOADING_HEX) via HotstringsConfigLoadLlmPredictionColor(). They start
; empty so a missing load fails fast (rule 5.3) rather than masking drift behind
; a re-typed literal (rules 5.2 / 5.4).
global HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map()

; Shared terminator catalogue instance — the single source of truth for the
; word-expander LIST (labels, order, separators) AND the default-enabled set,
; generated from _shared/core/text/data/domain/Terminators.spec.js and shared verbatim with
; macOS. Both the tray submenu and the config-window checkboxes render
; HSE_Terminators.all() so the catalogue can never drift between the two UIs or
; between drivers. Created once at load — before initMenu and before the default
; strings below read it — so nothing hits an unassigned global. Per-entry
; enabled state is persisted as the word-delimiter string (see
; HotstringsGetWordDelimiters); the catalogue supplies the items, the string
; supplies which are active.
global HSE_Terminators := Terminators()

; The word and consumed delimiter strings the engine matches are DERIVED from the
; catalogue's default_enabled / consume flags and the user's config.toml leaves
; (hotstrings.terminator_states, hotstrings.terminator_consume, the records of
; hotstrings.terminators): see HotstringsTerminatorStrings. Only the basic
; terminators ship on (whitespace + sentence punctuation + the magic key); every
; other slot is available but off by default. See Terminators.spec.js.

; Absolute path of the user override file (set by HotstringsConfigInit).
global _HotstringsOverridesPath := ""

; The word_delimiters / consumed_delimiters strings an earlier build left in
; [__global__] of the override file, read once so HotstringsDelimitersBoot can
; move them to config.toml. { Word, Consumed }, both "" once nothing is left.
global _HotstringsLegacyDelimiters := { Word: "", Consumed: "" }

; In-memory cache of the override file content. Shape mirrors the HS module:
;   Map(category -> { Delay: Number|"", Color: String|"", ShowTooltip: true|"", Sections: Map(name -> { Delay, Color, ShowTooltip }) })
global _HotstringsOverrides := Map()

; Memoisation for HotstringsResolve — the resolved {delay, color, show_tooltip}
; for a (category, section) pair is static between config changes, yet the prefix
; watcher resolves it per candidate on every keystroke while a tooltip is
; eligible. Results are cached and invalidated by bumping a generation counter on
; any override or group-config change; stale entries are ignored and overwritten,
; so the map stays bounded to the live keys.
global _HSResolveCache := Map()
global _HSResolveGen := 0

#Include ../../../settings/engine/publication/write_lease.ahk
#Include category_glyph.ahk
#Include io.ahk
#Include catalogue.ahk
#Include ../matcher/terminator_records.ahk

/**
 * Applies the admitted magic key before custom records or native typing starts.
 * The delimiter strings are derived, so they follow the configured magic slot.
 */
HotstringsConfigApplyMagicKey(MagicKey) {
	global HSE_Terminators
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	; The settings own the check; a headless runner loads this module without them.
	if IsSet(_FeatureStateValidateTriggerChar)
		MagicKey := _FeatureStateValidateTriggerChar(MagicKey)
	HSE_Terminators.updateMagicKey(MagicKey)
	HSE_WORD_TERMINATORS := HotstringsGetWordDelimiters()
	HSE_CONSUMED_DELIMITERS := HotstringsGetConsumedDelimiters()
}
