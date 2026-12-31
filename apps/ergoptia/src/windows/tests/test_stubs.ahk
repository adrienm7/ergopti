; apps/ergoptia/src/windows/tests/test_stubs.ahk

; ==============================================================================
; MODULE: Test Stubs
; DESCRIPTION:
; Minimal stubs for the runtime globals and helper functions that the
; production infra/ files reference. Tests need to load those lib files to
; exercise the pure helpers, but the lib files happen to also reference
; functions / Maps initialised by Ergoptia.ahk top-level code (Features,
; ScriptInformation, SendNewResult, …). This file declares dummy versions
; so the tests can ``#Include`` the libs without registering hotkeys or
; touching the file system.
;
; FEATURES & RATIONALE:
; 1. Stubs are global to the test process and used everywhere; loading them
;    once at the top of run_all.ahk is enough.
; 2. Each stub keeps a side-effect log (e.g. ``_Stub_SentText.Push(Text)``)
;    so individual tests can assert that the lib called the stub with the
;    expected arguments — this is how we test Send semantics without an
;    actual keyboard.
; 3. Stubs can be overridden inside a test by reassigning the global; the
;    test framework runs everything in the same compilation unit so the
;    override is visible to the lib code under test.
; ==============================================================================





; ========================================
; ========================================
; ======= 1/ Side-effect recorders =======
; ========================================
; ========================================

global _Stub_SentText := []          ; Recorded SendNewResult / SendInput / SendEvent payloads
global _Stub_ReloadRefused := false  ; Makes ReloadPreservingSuspend refuse the launch
global _Stub_LastChars := []         ; Recorded UpdateLastSentCharacter calls
global _Stub_HotstringCalls := []    ; Recorded CreateHotstring / CreateCaseSensitiveHotstrings calls
global _Stub_DeadKeyCalls := []      ; Recorded DeadKey calls

; Recorders consumed by the production ``_HotstringRegistrar`` and ``_SendHook``
; test seams. Populated by InstallHotstringHooks and reset by Reset*Hotstring*.
global _Stub_HotstringRegistrations := []   ; { spec, callback }
global _Stub_RecordedSends := []            ; { fn, args }

ResetStubRecorders() {
    global _Stub_SentText, _Stub_LastChars, _Stub_HotstringCalls, _Stub_DeadKeyCalls
    _Stub_SentText := []
    _Stub_LastChars := []
    _Stub_HotstringCalls := []
    _Stub_DeadKeyCalls := []
}

ResetHotstringRecorders() {
    global _Stub_HotstringRegistrations, _Stub_RecordedSends, _Stub_LastChars, HSE_LastMatch
    _Stub_HotstringRegistrations := []
    _Stub_RecordedSends := []
    _Stub_LastChars := []
    ; HSE_LastMatch may hold a stale match from a prior test (e.g. the v2 engine
    ; test suite). Clear it here so every test starts clean.
    HSE_LastMatch := ""
}





; =====================================
; =====================================
; ======= 2/ Global state stubs =======
; =====================================
; =====================================

; Mimics the user-configurable script identity from Ergoptia.ahk.
global ScriptInformation := Map(
    "MagicKey", "★",
    "MagicKeyDefault", "★",
    "PersonalAhkPath", A_ScriptDir . "\..\personal_shortcuts.ahk",
    "PersonalTomlPath", A_Temp . "\ergopti_test_no_personal_hotstrings.toml",
    "LogLevel", "INFO",
)

; Mirrors the process identity initialized by Ergoptia.ahk before the driver
; include graph starts. Production code must never read the nonexistent A_Pid.
global DriverPid := DllCall("GetCurrentProcessId", "UInt")

; v2 Features Map — canonical state container. Hydrated at boot from the
; user's v2 config.toml by ApplyConfigToml. All runtime reads go through
; Features directly.
;
; The fixture below mirrors the manifest defaults — extend it alongside
; any new feature added to apps/ergoptia/src/common/settings/data/features/manifest.toml
; so existing tests don't break when a new HotIf reads Features["…"].
global Features := Map(
    "layout", Map(
        "ergopti_base",         true,
        "direct_access_digits", "digits",
        "ergopti_alt_gr",       true,
        "ergopti_plus",         false,
        "emulated_layout",      "",
    ),
    "gestures", Map(
        "enabled", false,
    ),
    "clipboard", Map(
        "history_enabled",    true,
        "days",               30,
        "most",               1000,
        "longest",            100000,
        "heaviest",           4000000,
        "code_minutes",       60,
        "sensitive_minutes",  60,
        "private_windows",    true,
        "pictures_enabled",   true,
        "pictures_most",      50,
        "pictures_days",      7,
        "picture_megabytes",  16,
        "pictures_megabytes", 256,
        "clean_links",        false,
    ),
    "shortcuts", Map(
        ; Plain bools (default = true|false in the manifest).
        "wrap_text_if_selected",    true,
        "chatgpt_url",              "https://chatgpt.com/",
        ; The settings of the search and note actions.
        "search", Map(
            "search_engine",           "https://www.google.com",
            "search_engine_url_query", "https://www.google.com/search?q=",
        ),
        "take_note", Map(
            "dated_notes",        false,
            "destination_folder", "",
        ),
        ; Letter pickers (phase 11) — accented base-layer keys, configurable
        ; target latin letter consumed by ErgoptiBaseMapping.
        "e_grave",  Map("letter", ""),
        "e_circ",   Map("letter", ""),
        "e_acute",  Map("letter", ""),
        "a_grave",  Map("letter", ""),
        "star",     Map("enabled", false, "letter", "s"),
        ; The number-row tap keys: an action id per key, "none" when unassigned.
        "tap_keys", Map(
            "number_row_left",    "screen_capture",
            "number_row_right_1", "none",
            "number_row_right_2", "none",
        ),
    ),
    ; hotstrings/hotstrings.ahk + layouts/engine/layout.ahk read these gates
    ; for hotstring registration and AltGr rolls. Each entry is a Map with
    ; at least an "enabled" key; the production loader pulls extra props
    ; (time_activation_seconds) from the manifest, but
    ; tests don't exercise those — the "enabled" key alone is enough to
    ; satisfy the migrated `if Features["hotstrings"][...][...]["enabled"]`
    ; gates without crashing.
    "hotstrings", Map(
        "distances_reduction", Map(
            "qu",                    Map("enabled", true),
            "suffixes_a",            Map("enabled", true),
            "comma_j",               Map("enabled", true),
            "comma_far_letters",     Map("enabled", true),
            "dead_key_e_circumflex", Map("enabled", true),
            "e_circumflex_e",        Map("enabled", true),
            "space_around_symbols",  Map("enabled", true),
        ),
        "sfbs_reduction", Map(
            "comma",     Map("enabled", true),
            "e_circ",    Map("enabled", true),
            "e_grave",   Map("enabled", true),
            "bu",        Map("enabled", true),
            "i_e_acute", Map("enabled", true),
        ),
        "rolls", Map(
            "hc",                       Map("enabled", true),
            "sx",                       Map("enabled", true),
            "cx",                       Map("enabled", true),
            "english_negation",         Map("enabled", true),
            "english_words",            Map("enabled", true),
            "ez",                       Map("enabled", true),
            "ct",                       Map("enabled", true),
            "close_chevron_tag",        Map("enabled", true),
            "chevron_equal",            Map("enabled", true),
            "comment_open",             Map("enabled", true),
            "comment_close",            Map("enabled", true),
            "assign",                   Map("enabled", true),
            "not_equal",                Map("enabled", true),
            "paren_quote",              Map("enabled", true),
            "bracket_quote",            Map("enabled", true),
            "hashtag_parenthesis",      Map("enabled", true),
            "hashtag_open_bracket",     Map("enabled", true),
            "hashtag_close_bracket",    Map("enabled", true),
            "hashtag_quote",            Map("enabled", true),
            "equal_string",             Map("enabled", true),
            "left_arrow",               Map("enabled", true),
            "assign_arrow_equal_right", Map("enabled", true),
            "assign_arrow_equal_left",  Map("enabled", true),
            "assign_arrow_minus_right", Map("enabled", true),
            "assign_arrow_minus_left",  Map("enabled", true),
        ),
        "autocorrection", Map(
            "typographic_apostrophe",     Map("enabled", true),
            "errors",                     Map("enabled", true),
            "suffixes_a_chaining",        Map("enabled", true),
            "accents",                    Map("enabled", true),
            "caps",                       Map("enabled", true),
            "names",                      Map("enabled", true),
            "minus",                      Map("enabled", true),
            "minus_apostrophe",           Map("enabled", true),
            "ou",                         Map("enabled", true),
            "multiple_punctuation_marks", Map("enabled", true),
        ),
        "magic_key", Map(
            "repeat_corrections",           Map("enabled", true),
            "text_expansion",               Map("enabled", true),
            "text_expansion_auto",          Map("enabled", true),
            "text_expansion_emojis",        Map("enabled", true),
            "text_expansion_symbols",       Map("enabled", true),
            "text_expansion_symbols_typst", Map("enabled", true),
            "text_expansion_emoji_shortcodes", Map("enabled", true),
        ),
        "dynamic", Map(
            "date",                              Map("enabled", true),
            "date_fr",                           Map("enabled", true),
            "date_long_fr",                      Map("enabled", true),
            "iban_prefixes",                     Map("enabled", true),
            "phone_prefixes",                    Map("enabled", true),
            "ssn_prefixes",                      Map("enabled", true),
            "text_expansion_personal_information", Map("enabled", true),
        ),
        ; Personal sub-Map — in production this is populated from the user's
        ; personal_hotstrings.toml [_meta.sections] block (via BootstrapPersonalFeatures
        ; + the reverse mirror); tests pre-seed a representative shape so the
        ; v2 read sites in hotstrings/hotstrings.ahk and
        ; hotstrings/ui/personal_toml_editor.ahk find a configured Map.
        "personal", Map(
            "autocorrection", Map("enabled", true, "time_activation_seconds", 0.75),
            "code",           Map("enabled", true, "time_activation_seconds", 0.75),
        ),
    ),
    ; menu/ui/tray_menu.ahk's LLM tray populator now reads from this
    ; nested map (instead of IniCacheGet) and flattens it back into the
    ; legacy _LlmSavedOpts shape that LLM_Menu_Init expects. Manifest
    ; defaults match production; tests don't fire the LLM menu but the
    ; symbols still need to exist as globals.
    "llm", Map(
        "enabled", false,
        "display", Map(
            "pred_indent",     0,
            "show_info_bar",   true,
            "streaming",       true,
            "streaming_multi", true,
        ),
        "generation", Map(
            "context_length",  500,
            "min_words",       3,
            "max_words",       15,
            "temperature",     0.10,
            "auto_raise_temp", true,
            "reset_on_nav",    true,
            "sequential_mode", false,
        ),
        "models", Map(
            "selected", "ollama",
            "ollama",   "qwen2.5:3b",
        ),
        "profiles", Map(
            "active",                 "basic",
            "num_predictions",        3,
            "auto_profile_for_model", true,
        ),
        "trigger", Map(
            "debounce_ms",          500,
            "min_request_interval_ms", 300,
            "instant_on_word_end",  true,
            "after_hotstring",      true,
            "while_hotstring_tooltip", "wait",
            "inline_autotype",      false,
            "secure_filter_enabled", true,
            "url_bar_filter_enabled", true,
        ),
        "navigation", Map(
            "val_modifiers", ["alt"],
        ),
    ),
)

; TapHold global is populated in production by LoadTapHoldToml from the
; user's tap_hold.toml. Tests don't exercise tap-hold logic but the symbol
; must exist so the per-key TapHoldIsConfigured(KeyId) lookups return
; cleanly.
global TapHold := Map("keys", Map())

; Master category gating state. Production initialises this in
; Ergoptia.ahk and reloads it from the [category_enabled] TOML
; section; tests don't toggle masters but the global must exist so
; ``IsCategoryGated`` calls return true.
global CategoryEnabled := Map(
    "Layout",     true,
    "Shortcuts",  true,
    "Hotstrings", true,
    "TapHolds",   true,
)
; Production feature_state is loaded only by the isolated boot smoke harness.
global CATEGORY_FOLLOWS_HOTSTRINGS_MASTER := Map("DynamicHotstrings", true, "Personal", true)
IsCategoryGated(Category) {
    global CategoryEnabled
    return CategoryEnabled.Has(Category) ? CategoryEnabled[Category] : true
}

global ConfigurationFile := A_ScriptDir . "\test_config.ini"
; Stable locator used by the configuration-transition WAL. Boot is intentionally
; not loaded by the unit runner, so give lifecycle tests a process-private absent
; journal instead of letting owner discovery fail because the production global
; is unset.
global _PathsFile := A_Temp . "\ergopti_test_paths_" . A_ScriptHwnd . ".toml"
global SpaceAroundSymbols := ""

; ``_AppDir`` and ``_StaticDir`` are normally computed by Ergoptia.ahk and read by
; core/i18n/engine/i18n.ahk to build the path to the locale JSON files. Without this stub,
; the very first t() call (e.g. from modules/gestures.ahk's top-level
; GESTURE_SLOT_LABELS builder) raised "global variable has not been assigned a
; value" inside core/i18n/engine/i18n.ahk's _I18nLocalePath helper. AHK then surfaced the
; error as a MsgBox under default settings — invisible but blocking on the
; headless CI runner, which is the root cause of the recurring "5-minute
; timeout" failures of the AHK test suite.
;
; Points at the real app folder (two levels up from the tests folder) so:
;   - i18n.ahk resolves real locale JSONs and t() returns translated strings
;   - the gesture tests resolve the production catalogue's labels and
;     headings (_generated/action_catalogue.ahk) through t().
;
; The hotstrings-config tests guard against picking up the bundled
; rolls.toml / autocorrection.toml metadata by pre-caching empty entries in
; ``HotstringGroupConfig`` from ``_HCfgTestReset`` — see test_hotstrings_config.ahk.
global _AppDir := A_ScriptDir . "\..\.."
global _StaticDir := _AppDir . "\..\.."
global _SharedDir := _AppDir . "\common"
global _DriverDir := _AppDir . "\windows"
; Mirrors the entry point's sub-root for extension packs. Any new pre-pump global
; in Ergoptia.ahk must be mirrored here or the first read from a unit test
; raises "global variable has not been assigned a value".
global _ExtensionsDir := _AppDir . "\extensions"
; The site's image folder (logos, flags, app icons), found as the entry point
; finds it in a source run.
#Include %A_LineFile%\..\..\_generated\repo_paths.ahk
global _ImgDir := RepoPaths.Abs("site_img", A_LineFile)

; Hotstring engine globals normally maintained by layouts/engine/layout.ahk.
; The LastSentCharacters ring buffer is defined in infra/hotstring_engine.ahk;
; tests seed it via _LSCResetFrom([...]) instead of touching it directly.
global LastSentCharacterKeyTime := Map()
; Mirrors the pruning thresholds of core/lifecycle/engine/boot.ahk: AppState_TouchLastSentKey
; (hotstrings/engine/matcher/send.ahk) reads them on every timestamp write.
global LAST_SENT_KEY_TIME_MAX_AGE_MS := 60000
global LAST_SENT_KEY_TIME_PRUNE_AT := 150
global RemappedList := Map()
; Stub for the INI cache — gestures.ahk reads it at load time via GesturesReadConfig()
global _IniCache := Map()
global InDeadKeySequence := false
global LayerEnabled := false
global CapsWordEnabled := false
global _HardwareCapsLockOn := false
; Mirrors the Ergoptia.ahk pre-pump block, which owns the seed for every global a
; parse-time #HotIf reads (see LayerEnabled/CapsWordEnabled/TapHold above). It lives
; there rather than in hotstring_engine.ahk because that file's include position sits
; below the first message pump; the headless harness never loads Ergoptia.ahk, so
; it must seed the same sentinel here.
global _ALTGR_KANA_FIXUP := false

; Put the driver on a Kana-style layout (Kana true: VK_RMENU unmapped, the AltGr
; key on VK_OEM_8, as on the Ergopti layout) or on a standard AltGr layout, as
; the boot probe (HotstringEngineInit) would; AltGrLevel false with Kana false
; is QWERTY (right Alt a plain Alt). Returns the state to hand to
; _TestRestoreAltGrFamily.
_TestSetAltGrFamily(Kana, AltGrLevel := !Kana) {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	Saved := { Kana: _ALTGR_KANA_FIXUP, Probe: _ALTGR_LAYOUT_PROBE }
	_ALTGR_KANA_FIXUP := Kana
	_ALTGR_LAYOUT_PROBE := Map("hkl", Kana ? 0xFC06040C : 0x040C040C,
		"rmenu_sc", Kana ? 0 : 0xE038, "altgr_vk", Kana ? 0xDF : 0xA5,
		"valid", true, "kana", Kana, "altgr_level", AltGrLevel, "source", "probe")
	return Saved
}

_TestRestoreAltGrFamily(Saved) {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	_ALTGR_KANA_FIXUP := Saved.Kana
	_ALTGR_LAYOUT_PROBE := Saved.Probe
}

; onboarding/ui/core.ahk is not loaded by the harness; the AltGr criteria read
; the wizard's pass-through switch through the same public check.
global _OB_ALTGR_PASSTHROUGH := false
IsOnboardingActive() {
	global _OB_ALTGR_PASSTHROUGH
	return IsSet(_OB_ALTGR_PASSTHROUGH) and _OB_ALTGR_PASSTHROUGH
}
; The Configuration menu binds the wizard's menu entry by name; a test that
; builds that menu records a click instead of opening the wizard.
global _Stub_OnboardingMenuOpens := 0
Onboarding_ShowFromMenu(*) {
	global _Stub_OnboardingMenuOpens
	_Stub_OnboardingMenuOpens += 1
}
global OneShotShiftEnabled := false
global NumberOfRepetitions := 1
global ActivitySimulation := false





; =================================
; =================================
; ======= 3/ Function stubs =======
; =================================
; =================================

; AHK refuses duplicate function definitions, so we can only stub functions
; that are NOT defined in any included infra/ file. The list below covers the
; functions that production infra/ files reference but live in modules/
; (which run_all.ahk deliberately does not #Include).
; Production helpers like SendNewResult / CreateHotstring / ReloadPersonalHotstrings
; are exercised through their real implementations; their downstream effects
; (notably UpdateLastSentCharacter calls and recorded LastSentCharacters
; updates) are the observable surface we assert against.

WrapTextIfSelected(Symbol, LeftSymbol, RightSymbol) {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "wrap", symbol: Symbol, left: LeftSymbol, right: RightSymbol })
}

UpdateLastSentCharacter(Character) {
    global _Stub_LastChars, LastSentCharacterKeyTime
    _Stub_LastChars.Push(Character)

    ; We use dynamic lookup to avoid load-time "unassigned variable" warnings
    ; and "conflicting global" errors. This handles cases where some tests
    ; do not include hotstring_engine.ahk or app_state.ahk.
    _LSCPush_Fn := 0
    try _LSCPush_Fn := % "_LSCPush" %
    if IsObject(_LSCPush_Fn) {
        _LSCPush_Fn(Character)
    }

    LastSentCharacterKeyTime[Character] := A_TickCount

    ; Also mirror into AppState so modules that read AppState["last_sent_key_time"]
    ; observe the same timestamp as modules that read LastSentCharacterKeyTime.
    _Touch_Fn := 0
    try _Touch_Fn := % "AppState_TouchLastSentKey" %
    if IsObject(_Touch_Fn) {
        _Touch_Fn(Character)
    }
}

DeadKey(Mapping) {
    global _Stub_DeadKeyCalls
    _Stub_DeadKeyCalls.Push(Mapping)
}

; layouts/engine/layout.ahk reads the Ergopti layout tables at boot, and the
; runner does not include it: every test that builds a layer loads them through
; here, once per run, from the registry folder the driver ships.
_TestEnsureErgoptiLayout() {
    if !ErgoptiLayout_IsLoaded()
        ErgoptiLayout_Init(LayoutRegistry_BundledDir())
}

; UpdateCapsLockLED lives in shortcuts/engine/capsword.ahk (not included).
; nav_layer_helpers.ahk calls it after toggling LayerEnabled.
UpdateCapsLockLED() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "update_capslock_led" })
}

; Toggle helpers consulted by tap-hold and shortcut dispatchers.
; Real implementations live in keyboard/adapters/remap.ahk (not included by tests).
ToggleCapsLock() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "toggle_capslock" })
}

ToggleCapsWord() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "toggle_capsword" })
}

ToggleSuspend() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "toggle_suspend" })
}

; The pause-preserving reload. The real one lives in core/lifecycle/engine/lifecycle.ahk, which
; this runner cannot include: it defines ToggleSuspend, colliding with the stub
; above, and loading the genuine article would let a test actually Suspend(1) the
; runner and arm its watchdog timers. Stubbed rather than IsSet-guarded at the
; call sites so production keeps ONE reload rule with no silent fallback — a
; guarded call would degrade to a bare Reload exactly where the guarantee
; matters. Records the request so a test can assert the pause was carried.
; Models an accepted reload end to end: the success callback runs as OnExit
; would run it, and the process exit releases the bundle the caller lent.
ReloadPreservingSuspend(BeforeReloadFn := 0, ExistingOwner := 0, RefusedFn := 0, StageFailureFn := 0) {
    global _Stub_SentText
    if (ExistingOwner is Object) && !HasMethod(RefusedFn, "Call")
        throw TypeError("A reload that borrows a configuration bundle needs a refusal callback to take it back.")
    if HasMethod(BeforeReloadFn, "Call")
        BeforeReloadFn.Call()
    _Stub_SentText.Push({ kind: "reload_preserving_suspend" })
    ; A refused launch returns with the bundle still the caller's.
    global _Stub_ReloadRefused
    if _Stub_ReloadRefused
        return false
    if (ExistingOwner is Object)
        _ConfigWriteTerminalRelease(ExistingOwner)
    return true
}

OneShotShift() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "one_shot_shift" })
}

OneShotShiftRestart() {
    global _Stub_SentText
    _Stub_SentText.Push({ kind: "one_shot_shift_restart" })
    return true
}

DisableCapsWord() {
    global CapsWordEnabled
    CapsWordEnabled := false
}

GetCapsLockCondition() {
    return false
}





; =========================================
; =========================================
; ======= 4/ Hotstring engine hooks =======
; =========================================
; =========================================

; Recorder consumed by ``_HotstringRegistrar`` once installed. Stores the
; trigger spec (``:flags:abbrev``) so individual tests can count and read the
; registrations. An entry that types by itself also gives its callback.
_HOOK_RecordHotstring(TriggerSpec, Callback) {
    global _Stub_HotstringRegistrations
    _Stub_HotstringRegistrations.Push({ spec: TriggerSpec, callback: Callback })
}

; Recorder consumed by ``_SendHook``. Captures every send primitive call as
; ``{ fn, args }`` where ``args`` is the variadic Array of positional
; arguments after the function name. Tests assert on the ordered sequence
; to verify backspace counts, replacement payloads and end-character emission.
_HOOK_RecordSend(FnName, Args*) {
    global _Stub_RecordedSends
    _Stub_RecordedSends.Push({ fn: FnName, args: Args })
}

; Wire both hooks into the production globals so subsequent CreateHotstring /
; Send* calls record instead of touching the OS.
InstallHotstringHooks() {
    global _HotstringRegistrar, _SendHook
    _HotstringRegistrar := _HOOK_RecordHotstring
    _SendHook := _HOOK_RecordSend
}

UninstallHotstringHooks() {
    global _HotstringRegistrar, _SendHook
    _HotstringRegistrar := 0
    _SendHook := 0
}

; ── Active-app cache simulators — bypass WinGet* calls so the
; ── Notepad / Office branches of the dispatcher can be exercised in tests.
;
; These write to the REAL KLHook class (metrics/engine/capture/hook.ahk is
; included by the runner so the typing-row privacy test can drive its callbacks).
; The old `if !IsSet(KLHook) KLHook := {}` fallback is gone and must stay gone:
; assigning to the name makes AHK treat KLHook as a global variable, and the
; class declaration then fails to load with "conflicts with an existing global
; variable" — a parse error, so the whole suite dies before test one.
global STUB_OUTPUT_HOST_EXE := "test.exe", STUB_OUTPUT_HOST_TITLE := "Test App"
global _Stub_OutputHostExe := STUB_OUTPUT_HOST_EXE
global _Stub_OutputHostTitle := STUB_OUTPUT_HOST_TITLE

_Stub_OutputHostIdentity() {
	return Map("Hwnd", 4242, "Pid", 4343)
}

_Stub_OutputHostMetadata(Hwnd, Pid) {
	global _Stub_OutputHostExe
	return Map("Exe", _Stub_OutputHostExe, "Class", "fixture")
}

_Stub_OutputHostTitleProbe(Hwnd, Pid) {
	global _Stub_OutputHostTitle
	return Map("Ok", true, "Title", _Stub_OutputHostTitle, "TimedOut", false)
}

; Runs Fn with the focused window stated, then gives the resolver back as it was:
; a test of what Copy, Cut or Paste sends states its window, never the machine's.
; @param Exe {String} Its program, "" for a window nobody can name.
_Stub_WithOutputHost(Exe, Fn, ClassName := "fixture") {
	global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE
	Saved := [_OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE]
	SavedCache := _OUTPUT_HOST_CACHE
	OutputHostResolverConfigure(() => Exe == "" ? Map("Hwnd", 0, "Pid", 0) : _Stub_OutputHostIdentity(),
		(*) => Map("Exe", Exe, "Class", ClassName), _Stub_OutputHostTitleProbe)
	try
		return Fn.Call()
	finally {
		OutputHostResolverConfigure(Saved*)
		_OUTPUT_HOST_CACHE := SavedCache
	}
}

_Stub_SetOutputHost(Exe, Title) {
	global _Stub_OutputHostExe, _Stub_OutputHostTitle
	_Stub_OutputHostExe := Exe
	_Stub_OutputHostTitle := Title
	OutputHostResolverConfigure(_Stub_OutputHostIdentity,
		_Stub_OutputHostMetadata, _Stub_OutputHostTitleProbe)
}

; The foreground application every test starts with, and gives back. Left on the
; real probes, an output took the route of whichever window the desktop had in
; front: a test sent nothing when that was Notepad, nor when it was a password
; field of another program.
_Stub_ResetOutputHost() {
	global _HSE_SecureFieldProbe
	_Stub_SetOutputHost(STUB_OUTPUT_HOST_EXE, STUB_OUTPUT_HOST_TITLE)
	_HSE_SecureFieldProbe := _Stub_OutputFieldIsSecure
}

_Stub_OutputFieldIsSecure() => false

SimulateNotepadActive() {
    KLHook.prev_app := "notepad.exe"
    KLHook.prev_title := "Untitled - Notepad"
	_Stub_SetOutputHost("notepad.exe", "Untitled - Notepad")
}

SimulateRegularApp() {
    KLHook.prev_app := "test.exe"
    KLHook.prev_title := "Test App"
	_Stub_SetOutputHost("test.exe", "Test App")
}

SimulateMicrosoftOffice() {
    KLHook.prev_app := "WINWORD.EXE"
    KLHook.prev_title := "Document - Word"
	_Stub_SetOutputHost("WINWORD.EXE", "Document - Word")
}




; =============================================
; =============================================
; ======= 5/ Dry-run OS guard ================
; =============================================
; =============================================

; Replaces the injectable send primitives from platform/input/text_sender.ahk with
; no-ops so no real keystroke ever reaches the OS while tests are running.
; This mirrors the _SendHook pattern used for hotstring engine tests.
; _AHK_SendText and _AHK_SendBatch are declared as globals in text_sender.ahk
; and re-assigned here (test_stubs.ahk is loaded before the adapter in run_all.ahk,
; so these globals are declared here first and overwritten when text_sender.ahk
; loads — we therefore install the no-op AFTER the adapter is included, via a
; dedicated function called from run_all.ahk's body).
global _AHK_SendText  := (Text) => 0   ; no-op — never reaches SendText()
global _AHK_SendBatch := (Keys) => 0   ; no-op — never reaches SendInput()
global _AHK_SendEvent := (Keys) => 0   ; no-op — never reaches SendEvent()
global _AHK_InputHookFactory := (Options) => _NoOpInputHook()

; Stands in for the InputHook an expansion burst holds the user's keys with: a
; real one would take the keys typed on the desktop while a test dispatches.
class _NoOpInputHook {
    Input := ""
    InProgress := false
    EndReason := ""
    EndKey := ""
    EndMods := ""
    KeyOpt(Keys, KeyOptions) => 0
    Start() => 0
    Stop() => 0
}

; InstallSendNoOps must be called AFTER #Include text_sender.ahk in run_all.ahk
; to win the last-assignment race and lock every primitive to a no-op.
InstallSendNoOps() {
    global _AHK_SendText, _AHK_SendBatch, _AHK_SendEvent, _AHK_InputHookFactory
    _AHK_SendText  := (Text) => 0
    _AHK_SendBatch := (Keys) => 0
    _AHK_SendEvent := (Keys) => 0
    _AHK_InputHookFactory := (Options) => _NoOpInputHook()
}




; =====================================================================
; ====================================================================
; ======= 6/ LLM prediction engine stubs =============================
; ====================================================================
; =====================================================================

; These functions are called by ai/engine/prediction/engine.ahk at
; runtime. In production they live in core/ui/ui/tooltip/tooltip_llm.ahk and
; metrics/engine/keystats.ahk (which register hotkeys or OS hooks
; and therefore cannot be #Included by the test runner). The stubs
; below record calls so individual tests can assert on them.

global _Stub_LlmTooltipCalls   := []   ; recorded LLM_Tooltip_Show calls
global _Stub_LlmLogCalls       := []   ; recorded KL_LogLlm calls
global _Stub_LlmLogFailedCalls := []   ; recorded KL_LogLlmFailed calls
global _Stub_LlmSuggestedCalls := []   ; recorded KL_LogLlmSuggested calls
global _Stub_LlmTooltipVisible := false
global _Stub_LlmTooltipLoading := false
global _Stub_LlmTooltipText := ""
global _Stub_LlmPresentedRecord := 0

global LLM_TOOLTIP_PLACEHOLDER := "★"

LLM_Tooltip_Show(slots, active := 1, is_final := false,
        PresentationMeta := 0) {
    global _Stub_LlmTooltipCalls, _Stub_LlmTooltipVisible
    global _Stub_LlmTooltipLoading, _Stub_LlmTooltipText
    global _Stub_LlmPresentedRecord
    Meta := (PresentationMeta is Map) ? PresentationMeta : Map()
    Source := Meta.Get("accept_source", Map())
    SlotSnapshot := (slots is Array) ? slots.Clone() : [slots]
    ActiveIdx := Max(1, Min(active, SlotSnapshot.Length))
    Lifecycle := {
        OfferId: Meta.Get("offer_id", 0), AcceptSource: Source,
        AppName: Meta.Get("app_name", ""), Slots: SlotSnapshot.Clone(),
        Suggested: is_final ? true : false, Outcome: ""
    }
    _Stub_LlmPresentedRecord := {
        Kind: "prediction", Slots: SlotSnapshot, ActiveIdx: ActiveIdx,
        Lifecycle: Lifecycle, IsFinal: is_final ? true : false,
        Generation: 1, ShownAt: A_TickCount
    }
    _Stub_LlmTooltipVisible := true
    _Stub_LlmTooltipLoading := false
    _Stub_LlmTooltipText := SlotSnapshot.Length > 0
        ? _LLM_SlotGetTextStub(SlotSnapshot[ActiveIdx]) : ""
    _Stub_LlmTooltipCalls.Push({ slots: slots, active: active,
        is_final: is_final, meta: Meta })
    return 1
}

_LLM_SlotGetTextStub(Slot) {
    if IsObject(Slot) and Slot.HasOwnProp("Text")
        return Slot.Text
    return (Slot is String) ? Slot : ""
}

LLM_Tooltip_IsRenderGenerationCurrent(RenderGeneration) {
    return RenderGeneration == 1
}

LLM_Tooltip_SetDisplayOpts(Opts) {
    ; no-op for tests
}

LLM_Tooltip_ShowLoading(PresentationMeta := 0) {
    global _Stub_LlmTooltipCalls, _Stub_LlmTooltipVisible
    global _Stub_LlmTooltipLoading, _Stub_LlmTooltipText
    global _Stub_LlmPresentedRecord
    Meta := (PresentationMeta is Map) ? PresentationMeta : Map()
    Lifecycle := {
        OfferId: Meta.Get("offer_id", 0),
        AcceptSource: Meta.Get("accept_source", Map()),
        AppName: Meta.Get("app_name", ""), Slots: [],
        Suggested: false, Outcome: ""
    }
    _Stub_LlmPresentedRecord := {
        Kind: "loading", Slots: [], ActiveIdx: 0,
        Lifecycle: Lifecycle, IsFinal: false,
        Generation: 1, ShownAt: 0
    }
    _Stub_LlmTooltipVisible := true
    _Stub_LlmTooltipLoading := true
    _Stub_LlmTooltipText := ""
    _Stub_LlmTooltipCalls.Push({ loading: true, meta: Meta })
}

LLM_Tooltip_Hide(accepted := false) {
    global _Stub_LlmTooltipCalls, _Stub_LlmTooltipVisible
    global _Stub_LlmTooltipLoading, _Stub_LlmTooltipText
    global _Stub_LlmPresentedRecord
    _Stub_LlmTooltipCalls.Push({ hide: true, accepted: accepted })
    _Stub_LlmTooltipVisible := false
    _Stub_LlmTooltipLoading := false
    _Stub_LlmTooltipText := ""
    _Stub_LlmPresentedRecord := 0
}

LLM_Tooltip_WithdrawExact(ExpectedRecord, accepted := false) {
    global _Stub_LlmPresentedRecord
    Record := _Stub_LlmPresentedRecord
    if !IsObject(Record) || Record != ExpectedRecord
        return 0
    if accepted
        LLM_Tooltip_FinalizeAcceptance(Record.Lifecycle, true)
    if Record.Lifecycle.Outcome == ""
        Record.Lifecycle.Outcome := "dismissed"
    Record.WithdrawalPending := true
    return Record
}

LLM_Tooltip_HideExact(ExpectedRecord, accepted := false) {
    global _Stub_LlmPresentedRecord
    if (IsObject(_Stub_LlmPresentedRecord)
        and ObjPtr(_Stub_LlmPresentedRecord) != ObjPtr(ExpectedRecord))
        return false
    LLM_Tooltip_Hide(accepted)
    return true
}

; Visibility probes used by the engine to decide whether to paint the violet
; loading spinner (macOS parity: keep an existing prediction instead of
; replacing it with a spinner). Default false so the spinner path runs exactly as
; before; a test may flip these globals to simulate a prediction already on screen.

LLM_Tooltip_IsVisible() {
    global _Stub_LlmTooltipVisible
    return _Stub_LlmTooltipVisible
}

LLM_Tooltip_IsLoading() {
    global _Stub_LlmTooltipLoading
    return _Stub_LlmTooltipLoading
}

LLM_Tooltip_GetText() {
    global _Stub_LlmTooltipText, _Stub_LlmPresentedRecord
    if IsObject(_Stub_LlmPresentedRecord)
            && _Stub_LlmPresentedRecord.HasOwnProp("WithdrawalPending") && _Stub_LlmPresentedRecord.WithdrawalPending
        return ""
    return _Stub_LlmTooltipText
}

LLM_Tooltip_GetPresentedToken() {
    global _Stub_LlmPresentedRecord
    return _Stub_LlmPresentedRecord
}

LLM_Tooltip_GetAcceptSnapshot() {
    global _Stub_LlmPresentedRecord
    Record := _Stub_LlmPresentedRecord
    if !IsObject(Record) or Record.Kind != "prediction"
            or Record.Lifecycle.Outcome != ""
        return 0
    Text := _LLM_SlotGetTextStub(Record.Slots[Record.ActiveIdx])
	return {
		Record: Record, Surface: Record, Lifecycle: Record.Lifecycle,
		Text: Text, Slots: Record.Slots.Clone(),
        ActiveIdx: Record.ActiveIdx,
        AcceptSource: Record.Lifecycle.AcceptSource,
        AppName: Record.Lifecycle.AppName
    }
}

LLM_Tooltip_ClaimAcceptance(ExpectedRecord, ExpectedSurface := 0,
		ExpectedActiveIdx := 0) {
	global _Stub_LlmPresentedRecord
	if !IsObject(_Stub_LlmPresentedRecord)
			or ObjPtr(_Stub_LlmPresentedRecord) != ObjPtr(ExpectedRecord)
			or !IsObject(ExpectedSurface)
			or ObjPtr(ExpectedSurface) != ObjPtr(ExpectedRecord)
			or !(ExpectedActiveIdx is Integer)
			or ExpectedActiveIdx != ExpectedRecord.ActiveIdx
			or _Stub_LlmPresentedRecord.Lifecycle.Outcome != ""
        return 0
    _Stub_LlmPresentedRecord.Lifecycle.Outcome := "claimed"
    return _Stub_LlmPresentedRecord.Lifecycle
}

LLM_Tooltip_FinalizeAcceptance(Lifecycle, Accepted) {
    if !IsObject(Lifecycle) or Lifecycle.Outcome != "claimed"
        return false
    Lifecycle.Outcome := Accepted ? "accepted" : "dismissed"
    return true
}

KL_LogLlm(event_type, evt) {
    global _Stub_LlmLogCalls
    _Stub_LlmLogCalls.Push({ event_type: event_type, evt: evt })
}

KL_LogLlmFailed(evt) {
    global _Stub_LlmLogFailedCalls
    _Stub_LlmLogFailedCalls.Push({ evt: evt })
}

KL_LogLlmSuggested(app_name, count) {
    global _Stub_LlmSuggestedCalls
    _Stub_LlmSuggestedCalls.Push({ app_name: app_name, count: count })
}

; The hotstring preview's own telemetry pair, from metrics/engine/keystats.ahk.
; The prefix watcher calls both inside a ``try``, so before these existed the
; calls simply failed and no test could observe whether the sink was reached —
; which is exactly what a privacy guard on that sink has to assert.
global _Stub_HotstringSuggestedCalls := []   ; recorded KL_LogHotstringSuggested calls
global _Stub_HotstringDismissedCalls := []   ; recorded KL_LogHotstringDismissed calls

KL_LogHotstringSuggested(trigger, replacement, h_type := "unknown", app_name := "") {
    global _Stub_HotstringSuggestedCalls
    _Stub_HotstringSuggestedCalls.Push({ trigger: trigger, replacement: replacement,
        h_type: h_type, app_name: app_name })
}

; The journal's guarded row, as the driver has it: written while Guard holds,
; then marked in the same step. The journal itself installs keyboard hooks when it
; loads, so the suite only has its recorders.
KL_LogHotstringSuggestedGuarded(trigger, replacement, h_type, PublishGuard, PublishCommit, app_name := "") {
    if !PublishGuard.Call()
        return false
    KL_LogHotstringSuggested(trigger, replacement, h_type, app_name)
    PublishCommit.Call()
    return true
}

KL_LogHotstringDismissed(trigger, replacement, h_type := "unknown", app_name := "") {
    global _Stub_HotstringDismissedCalls
    _Stub_HotstringDismissedCalls.Push({ trigger: trigger, replacement: replacement,
        h_type: h_type, app_name: app_name })
}

; ── The persisted-row sink and the counters KL_LogHotstring drives ────────────
; metrics/engine/journal/hotstring_log.ahk is included by the runner (the
; rest of keystats.ahk installs OS hooks at load and cannot be), so these four
; are what stands between it and the disk. Recording rather than no-op: the
; privacy contract is about the CONTENT of the row that reaches KL_AppendLog, so
; a test has to be able to read that row back — asserting on a copy of the row
; built by the test itself would pass against the leaking code.
global _Stub_AppendLogRows := []      ; recorded KL_AppendLog entries (Map each)
global _Stub_RoiHotstringCalls := []  ; recorded KL_Roi_OnHotstring calls
global _Stub_WpmPushCalls := []       ; recorded WPMWidget_Push calls
global _Stub_WpmRetractCalls := []    ; recorded WPMWidget_Retract calls
global _Stub_FlushBufferCalls := 0    ; how many times the typing buffer was flushed
global _Stub_AppendLogAccept := true
global _Stub_AppendLogRejectSuspend := false
global _Stub_AppendLogHook := 0
global _Stub_FlushBufferMutates := false
global _Stub_FlushBufferDeferred := false

KL_AppendLog(entry, &RejectedBySuspend := false, PublishGuard := unset, PublishCommit := unset, FrozenClose := unset) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept
	global _Stub_AppendLogRejectSuspend, _Stub_AppendLogHook
	RejectedBySuspend := _Stub_AppendLogRejectSuspend
	if RejectedBySuspend {
		if IsObject(_Stub_AppendLogHook)
			_Stub_AppendLogHook.Call(entry)
		return false
	}
	if IsSet(PublishGuard) && !PublishGuard.Call()
		return false
	if _Stub_AppendLogAccept {
		_Stub_AppendLogRows.Push(entry)
		if IsSet(PublishCommit)
			PublishCommit.Call()
	}
	if IsObject(_Stub_AppendLogHook)
		_Stub_AppendLogHook.Call(entry)
	return _Stub_AppendLogAccept
}

KL_FlushBuffer(PublishGuard := unset, &DeferredByActiveFlush := false, ClosedOnly := false,
		&Dropped := false) {
	global _Stub_FlushBufferCalls, _Stub_FlushBufferMutates
	global _Stub_FlushBufferDeferred
	DeferredByActiveFlush := _Stub_FlushBufferDeferred
	if DeferredByActiveFlush
		return false
	if IsSet(PublishGuard) && !PublishGuard.Call()
		return false
	_Stub_FlushBufferCalls += 1
	if _Stub_FlushBufferMutates {
		Keystats.buffer_events := []
		Keystats.buffer_text := ""
		Keystats.rich_chunks := []
		Keystats.session_clicks := 0
		Keystats.session_scrolls := 0
		Keystats.mouse_distance := 0
	}
	return true
}

; Records is_private too: the production accumulator keys its half-life map on
; the trigger, so a stub narrower than the real signature would hide whether the
; caller ever told it which triggers must not be keyed.
global _Stub_RoiForgotten := 0
KL_Roi_Forget() {
	global _Stub_RoiForgotten += 1
}
KL_Roi_OnHotstring(trigger, net_saved, is_private := false) {
    global _Stub_RoiHotstringCalls
    _Stub_RoiHotstringCalls.Push({ trigger: trigger, net_saved: net_saved,
        is_private: is_private ? true : false })
}

WPMWidget_Push(is_hs := false, is_ai := false, is_ac := false, category := "", section := "", NowTick := unset) {
    global _Stub_WpmPushCalls
    _Stub_WpmPushCalls.Push({ is_hs: is_hs, is_ai: is_ai, is_ac: is_ac,
        category: category, section: section })
}

; Records the count and how many samples preceded it, so a test can read that a
; producer took back what it erased before its output (MET-17).
WPMWidget_Retract(Count, NowTick := unset) {
    global _Stub_WpmPushCalls, _Stub_WpmRetractCalls
    _Stub_WpmRetractCalls.Push({ count: Count, pushes_before: _Stub_WpmPushCalls.Length })
}

; The pointer counters keystats.ahk owns, which the mouse handlers feed.
KL_BumpMouseClick() {
	Keystats.session_clicks += 1
}
KL_BumpMouseScroll() {
	Keystats.session_scrolls += 1
}
KL_BumpMouseDistance(px) {
	Keystats.mouse_distance += px
}

class Keystats {
    static rollover_pending := 0
    static state_json_path := ""
    static data_sql_receipt := 0
    static ledger_purge := ""
    static today_log_date := ""
    static synth_active := 0
    static synth_type   := "none"
    static synth_owners := []
    ; The privacy latch KL_Hook_RecordedChar reads before it lets an auto-typed
    ; character into the typing buffer.
    static synth_private := false
    ; The typing buffer itself. These two fields ARE the persisted typing row's
    ; "text" and "events" — KL_FlushBuffer snapshots them into the entry without
    ; transforming either — so a test that drives the real KL_Hook_OnChar can
    ; read back exactly what would reach today.log.
	static scalar_fragment := false
	static scalar_history := false
	static scalar_epoch := 1
    static buffer_events  := []
    static buffer_text    := ""
    static rich_chunks    := []
    static last_time      := 0
    static session_clicks := 0
    static session_scrolls := 0
    static mouse_distance := 0
    static session_title  := ""
    static session_url    := ""
    static session_layout := ""
    static session_field_role := ""
    ; Needed by KL_BuildInserts / KL_AllocEventId (metrics/engine/journal/sql.ahk)
    ; when that pure builder module is exercised directly from unit tests.
    static _device_id_lit := "'test-device'"
    ; Raw (unquoted) id, used by KL_BuildInsertTyping to derive the at-rest
    ; encryption IV per row.
    static device_id      := "test-device"
    static next_event_id  := 1
	static lifecycle_generation := 0
    static _pending_entries := []
	static _ingest_drained_mark := ""
	static _journal_handoff_tick := 0
	static health_events_session := 0
	static health_privacy_hits := 0
	static _retry_snapshots := []
	static _flush_in_progress := false
	; The open row's last activity tick, read by the flush tick (journal/row_format.ahk).
	static row_activity_tick := 0
	; Timestamp of the open row's first keystroke (journal/row_format.ahk).
	static row_opened_at := ""
    ; Ledger location + lifecycle flag, read by metrics/engine/
    ; keystats_text_migration.ahk. AHK v2 THROWS on an undeclared static, so a
    ; missing field here is a crash in the migration test rather than a skip.
    static initialized    := false
    ; Mirrors the production terminal lease read by KL_LogHotstring. Tests leave
    ; it false unless they explicitly exercise shutdown-owned publication.
    static _shutting_down := false
    ; Production declares the resident store too (KL_ResolvePaths writes it);
    ; KLPF_CaptureForegroundProjection reads it. A test that sets it and then
    ; deletes the property it believes it created must leave the declared
    ; field, not a class without one, for every later build.
    static metrics_dir    := ""
    static by_device_dir  := ""
    static data_sql_path  := ""
	static today_log_path   := ""
    ; Production's journal bookmark: KLPF_CaptureForegroundProjection and
    ; KLPF_ForegroundProjectionCurrent read it once the resident store matches.
    static today_log_offset := 0
    ; Read by KL_LogHotstring (metrics/engine/journal/hotstring_log.ahk):
    ; the app the row is attributed to, and the flush bookkeeping it updates.
    static session_app    := "test.exe"
    static last_flush_time := 0
}

; Synthetic keystroke tagging. In production this lives in keystats.ahk.
; The test stub mirrors the depth-counter logic so test_suppress_refcount.ahk
; can verify the refcounting behaviour.
KL_MarkSynthetic(source, is_private := false) {
    Owner := Map("source", source, "private", is_private ? true : false)
    Keystats.scalar_fragment := false
    Keystats.scalar_epoch += 1
    Keystats.synth_owners.Push(Owner)
    Keystats.synth_active := Keystats.synth_owners.Length
    Keystats.synth_type := source
    if is_private
        Keystats.synth_private := true
    return Owner
}

; Clears the synthetic-keystroke flag after a hotstring burst. In production
; this lives in keystats.ahk (not included by the test runner). The variadic
; signature matches the real function so SetTimer can pass it directly.
KL_ClearSynthetic(Owner, *) {
    OwnerIndex := 0
    if Owner is Map {
        for Index, Candidate in Keystats.synth_owners {
            if ObjPtr(Candidate) == ObjPtr(Owner) {
                OwnerIndex := Index
                break
            }
        }
    }
    if !OwnerIndex
        return false
    Keystats.scalar_fragment := false
    Keystats.scalar_epoch += 1
    Keystats.synth_owners.RemoveAt(OwnerIndex)
    Keystats.synth_active := Keystats.synth_owners.Length
    if Keystats.synth_active {
        Keystats.synth_type := Keystats.synth_owners[-1]["source"]
    } else {
        Keystats.synth_type := "none"
        Keystats.synth_private := false
    }
    return true
}

; Atomic file write — in production lives in keystats.ahk (not included by
; the test runner). The test stub does a direct write without the rename dance;
; atomicity is not required in a single-process test environment.
KL_WriteAtomic(path, content) {
    try FileDelete(path)
    FileAppend(content, path, "UTF-8")
}

; Launch and cleanup fixtures still cross the real proxy continuation. Record
; explicit direct admission so they never borrow the host's asynchronous PAC.
_Stub_CurlResolveProxyDirect(State, Url, Callback) {
	State["proxy_resolutions"] := State.Get("proxy_resolutions", 0) + 1
	Callback.Call(Map("ok", true, "inherit", false, "proxy", ""))
	return true
}


; Private RAM verdict for pure bridge fixtures. No focus hook or native probe is installed.
_LLM_TestPrivacyEnter(Focus) {
 global SFD_FIELD_CACHE, SFD_FIELD_CACHE_TTL_MS, _LLM_Bridge_ReadLiveFocus
 global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentBufferSource, _LLM_Bridge_BufferAgentSafe
 global _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_PrivacyAppCache
 global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding
 AssertEqual(0, SFD_FIELD_CACHE["focus_hook"], "A pure privacy fixture cannot borrow a native WinEvent hook")
 AssertEqual(0, SFD_FIELD_CACHE["focus_callback"], "A pure privacy fixture cannot borrow a native callback")
 AssertEqual(0, SFD_FIELD_CACHE["pending_hwnd"], "A pure privacy fixture cannot borrow a pending UIA owner")
 Saved := {Buffer: _LLM_Bridge_Buffer, Content: _LLM_Bridge_ContentGeneration,
  AgentBuffer: _LLM_Bridge_AgentBuffer, Feeding: _LLM_Bridge_AgentFeeding, Cache: SFD_FIELD_CACHE, Ttl: SFD_FIELD_CACHE_TTL_MS, Focus: _LLM_Bridge_ReadLiveFocus,
  BufferSource: _LLM_Bridge_BufferSource, AgentSource: _LLM_Bridge_AgentBufferSource,
  AgentSafe: _LLM_Bridge_BufferAgentSafe, AgentGeneration: _LLM_Bridge_AgentContentGeneration,
  AppCache: _LLM_Bridge_PrivacyAppCache}
 SFD_FIELD_CACHE := SFD_FIELD_CACHE.Clone()
 SFD_FIELD_CACHE["hwnd"] := Focus["control"], SFD_FIELD_CACHE["secure"] := false
 SFD_FIELD_CACHE["focus_generation"] := 47, SFD_FIELD_CACHE["verdict_generation"] := 47
 SFD_FIELD_CACHE["current_element_id"] := "fixture:bridge-field", SFD_FIELD_CACHE["element_id"] := "fixture:bridge-field"
 SFD_FIELD_CACHE["focus_tracking_active"] := true, SFD_FIELD_CACHE["at"] := A_TickCount
 SFD_FIELD_CACHE["focus_hook"] := 0, SFD_FIELD_CACHE["focus_callback"] := 0
 SFD_FIELD_CACHE_TTL_MS := 600000
 _LLM_Bridge_ReadLiveFocus := () => Focus.Clone()
 _LLM_Bridge_BufferSource := 0, _LLM_Bridge_AgentBufferSource := 0
 _LLM_Bridge_BufferAgentSafe := true
 _LLM_Bridge_PrivacyAppCache := Map("hwnd", Focus["hwnd"], "control", Focus["control"],
  "focus_generation", 47, "at", A_TickCount, "app", "fixture-typing.exe")
 return Saved
}
_LLM_TestPrivacyExit(Saved) {
 global SFD_FIELD_CACHE, SFD_FIELD_CACHE_TTL_MS, _LLM_Bridge_ReadLiveFocus
 global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentBufferSource, _LLM_Bridge_BufferAgentSafe
 global _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_PrivacyAppCache
 global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding
 SFD_FIELD_CACHE := Saved.Cache, SFD_FIELD_CACHE_TTL_MS := Saved.Ttl, _LLM_Bridge_ReadLiveFocus := Saved.Focus
 _LLM_Bridge_BufferSource := Saved.BufferSource, _LLM_Bridge_AgentBufferSource := Saved.AgentSource
 _LLM_Bridge_BufferAgentSafe := Saved.AgentSafe, _LLM_Bridge_AgentContentGeneration := Saved.AgentGeneration
 _LLM_Bridge_PrivacyAppCache := Saved.AppCache
 _LLM_Bridge_Buffer := Saved.Buffer, _LLM_Bridge_ContentGeneration := Saved.Content
 _LLM_Bridge_AgentBuffer := Saved.AgentBuffer, _LLM_Bridge_AgentFeeding := Saved.Feeding
}

; The text selected in the focused field: none in the suite. Its owner installs the
; layout's hotkeys when it loads, so the suite does not hold it.
GetUIASelection() => ""
