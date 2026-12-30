; core/i18n/engine/i18n.ahk

; ==============================================================================
; MODULE: i18n (Internationalisation — locale management)
; DESCRIPTION:
; Manages the active UI locale for the AHK driver: system-language detection,
; selection + persistence (with a debounced reload) and the language-picker menu.
; The string-LOADING + access layer (the self-healing locale cache and the
; ``t(key)`` accessor) lives in the sibling ``core/i18n/engine/locale.ahk`` — mirror of the
; ``macos/updater/engine/{i18n,locale}.lua`` split. This file owns "which locale and how to
; switch it"; locale.ahk owns "load the strings and return one".
;
; FEATURES & RATIONALE:
; 1. System detection: a freshly installed (or reset) driver starts in the
;    Windows UI language rather than always French (_I18nDetectSystemLocale).
; 2. Persistence: the active locale code is written to ``[Script] Locale`` in
;    ``ahk/config.toml`` via the shared TOML_BatchWrite helper, then the script
;    reloads so all menus are rebuilt in the new language.
; 3. Language selector: ``I18nBuildLanguageMenu`` populates any AHK ``Menu``
;    object with one item per supported locale, with a check mark on the active
;    one. Callers pass their ``Menu`` object and the submenu is ready to use.
; 4. Shared locale files: the JSON files live in ``_shared/core/i18n/data/locales/`` and
;    are the single source of truth shared with the Hammerspoon driver.
; ==============================================================================





#Include ../../../platform/system/locale.ahk
#Include ../../../_generated/identifiers.ahk





; =============================================
; =============================================
; ======= 1/ Constants and module state =======
; =============================================
; =============================================

; Ordered list of supported locales: { Code, Tag, Name }.
;
; Filled at init from _generated/locale_table.ahk, itself generated from
; _shared/core/i18n/data/locale_order.json (order) and locale_names.json (native names).
; Three hand-maintained copies is how the Linux table came to hold 16 of the 21
; shipped locales, its five missing rows rendering as bare two-letter codes.
;
; Tag = short code shown in radio buttons; flag emoji do not render in Win32
; menus, so this driver's presentation column differs from the other two by
; necessity rather than drift. It is derived from the code and carries no data.
global I18N_LOCALES := LocaleTableData()

; Debounce delay for locale-change reloads (ms).
; Rapid language switches cancel the pending reload so only the last
; selected locale triggers a script restart.
global _I18nReloadDebounceMs := 150

; Cached sorted locale list for the menu
global _I18nSortedLocalesCache := false

; Map of locale code → boolean indicating if flag.png exists.
global _I18nFlagExistsCache := Map()

; The locale config.toml holds, "" when the row is absent (the system language,
; else English). The active locale can be detected; only this one is a choice,
; and a full save writes this one, never a detected language (maintainer
; decision of 2026-11-21: a chosen locale is always written, French included).
global _I18nConfiguredLocale := ""





; ===================================
; ===================================
; ======= 2/ Internal helpers =======
; ===================================
; ===================================

; Detect the Windows UI language, independently of regional-format settings.
; Unsupported or unavailable UI languages keep the established English fallback.
; @returns {String} A supported two-letter locale code.
_I18nDetectSystemLocale(LocaleProbe := 0) {
	if HasMethod(LocaleProbe, "Ui")
		Code := LocaleProbe.Ui()
	else
		Code := NativeSystemUiLanguageCode()
	Len := (Code is String) ? StrLen(Code) + 1 : 0

	if Len > 1 {
		Code := StrLower(SubStr(Code, 1, 2))
		; The shipped Norwegian catalogue uses "no" for both written forms.
		if Code = "nb" || Code = "nn"
			Code := "no"
		for _, _loc in I18N_LOCALES {
			if _loc.Code = Code {
				try LoggerDebug("i18n", "detect_system_locale: matched '{1}'.", Code)
				return Code
			}
		}
		try LoggerDebug("i18n", "detect_system_locale: '{1}' not supported — falling back to '{2}'.", Code,
			Identifiers.Locales.SYSTEM_FALLBACK)
	} else {
		try LoggerDebug("i18n", "detect_system_locale: user UI language unavailable — falling back to '{1}'.",
			Identifiers.Locales.SYSTEM_FALLBACK)
	}
	; The shared fallback catalogue (identifiers.json locales.system_fallback),
	; as the Lua drivers read it (I18W-001).
	return Identifiers.Locales.SYSTEM_FALLBACK
}





; =============================
; =============================
; ======= 3/ Public API =======
; =============================
; =============================

; Initialise the i18n module from the script configuration cache.
; Must be called after ParseTomlFile and ReadScriptConfig so the Locale key
; is already available in Cache. Safe to call multiple times — subsequent calls
; are ignored if the locale has not changed.
I18nInit(Cache, LocaleProbe := 0) {
	global _I18nLocale, _I18nCacheLoaded, _I18nFallbacksWarmed, _I18nFlagExistsCache, _I18nConfiguredLocale
	_I18nConfiguredLocale := ""

	if !IsSet(_I18nFlagExistsCache) || !(_I18nFlagExistsCache is Map)
		_I18nFlagExistsCache := Map()

	try LoggerTrace("i18n", "Initialising i18n…")
	Raw := IniCacheGet(Cache, "script", "locale")
	if Raw != "_" and Raw != "" {
		NewLocale := Raw
		; Validate against known locales
		IsKnown := false
		for Loc in I18N_LOCALES {
			if Loc.Code == NewLocale {
				IsKnown := true
				break
			}
		}
		if IsKnown {
			_I18nLocale := NewLocale
			_I18nConfiguredLocale := NewLocale
		} else {
			; Unknown code in config: pick the Windows UI language rather than
			; silently defaulting to French — the user clearly wanted something
			; else, and the system locale is the closest reasonable guess.
			Detected := _I18nDetectSystemLocale(LocaleProbe)
			try LoggerWarn("i18n", "Unknown locale '{1}' in config — falling back to system locale '{2}'.", NewLocale, Detected)
			_I18nLocale := Detected
		}
	} else {
		; No locale persisted yet: detect the Windows UI language so a freshly
		; installed (or freshly reset) driver starts in the user's actual
		; language rather than always French.
		_I18nLocale := _I18nDetectSystemLocale(LocaleProbe)
	}
	; Which fallbacks a miss needs depends on the active locale: one settled for
	; the default language, before the configuration was read, proves nothing here.
	_I18nFallbacksWarmed := false
	if I18nActiveCacheCanReuse() {
		try LoggerInfo("i18n", "Active locale '{1}' cache retained after configuration initialization.", _I18nLocale)
	} else {
		_I18nCacheLoaded := false
		try LoggerDebug("i18n", "Active locale cache requires loading after configuration initialization.")
	}
	try LoggerDone("i18n", "i18n initialised (locale: '{1}').", _I18nLocale)
}

; Pre-load the ACTIVE locale cache on the boot path so the first t() call during
; menu construction never blocks on disk I/O. The EN/FR fallback caches are NOT
; loaded here — they are consulted only on a missing key, so warming them at boot
; cost the user a second JSON parse for nothing on a complete locale. They load
; lazily on the first miss inside t(), which a complete catalogue never has (see
; I18nProbe). Must be called after I18nInit().
I18nPreload() {
	global _I18nCache
	try LoggerTrace("i18n", "Preloading active locale cache…")
	_I18nEnsureActiveLoaded()
	try LoggerDone("i18n", "Active locale warm ({1} key(s)); fallbacks deferred off the boot path.",
		_I18nCache.Count)
}


; Change the active locale, persist it to config.toml, then reload the script
; so all menus are rebuilt in the new language.
; The reload is debounced: rapid successive calls cancel the pending reload
; so only the last selected locale triggers a script restart, preventing a
; stale intermediate language from landing when the user switches quickly.
I18nSetLocale(Code, WriterFn := 0, NotifyFn := 0, TimerFn := 0) {
	global _I18nLocale, _I18nCacheLoaded, _I18nFallbacksWarmed, ConfigurationFile, _I18nReloadDebounceMs
	global _I18nConfiguredLocale
	; Only a choice already written is a no-op: the system language shown while
	; the row is absent becomes an explicit, written choice.
	if _I18nConfiguredLocale == Code
		return true
	Updates := [{ Section: "script", Key: "locale", Value: Code }]
	if !ConfigCommitUpdates(ConfigurationFile, Updates,
		"the locale switch to '" . Code . "'", WriterFn, NotifyFn)
		return false
	Unchanged := _I18nLocale == Code
	PreviousCritical := Critical("On")
	try {
		_I18nConfiguredLocale := Code
		if Unchanged
			return true
		_I18nLocale           := Code
		_I18nCacheLoaded      := false
		_I18nFallbacksWarmed  := false
	} finally {
		Critical(PreviousCritical)
	}
	; Cancel any previously scheduled reload, then arm a new one.
	; Using a negative period makes SetTimer fire once after the delay.
	if HasMethod(TimerFn, "Call")
		TimerFn.Call(_I18nDoReload, -_I18nReloadDebounceMs)
	else
		SetTimer(_I18nDoReload, -_I18nReloadDebounceMs)
	return true
}

; Called by the debounce timer — performs the actual script reload. LoggerStart
; is logged HERE, not in I18nSetLocale: re-arming SetTimer with the same
; function reference coalesces rapid successive calls into a single firing, so
; logging the start at the call site emitted one unpaired START per superseded
; intermediate switch (F51). Logging it right before the SUCCESS it always
; pairs with guarantees exactly one START per reload attempt that completes.
; A launched reload ends the START from OnExit or, when refused after launch,
; from _I18nReloadRefused.
_I18nDoReload() {
	global _I18nLocale
	try LoggerStart("i18n", "Switching locale to '{1}'…", _I18nLocale)
	if !ReloadPreservingSuspend(_I18nReloadReady.Bind(_I18nLocale), 0,
			_I18nReloadRefused.Bind(_I18nLocale))
		try LoggerError("i18n", "Locale '{1}' was saved, but the reload was refused before it started.", _I18nLocale)
}

; Completes the locale lifecycle immediately before the successful Reload.
_I18nReloadReady(Locale, *) {
	try LoggerSuccess("i18n", "Locale set to '{1}' — reloading script.", Locale)
}

; Closes the locale lifecycle when the launched reload was refused. The saved
; locale shows only after the next reload, so the user is told this one failed.
_I18nReloadRefused(Locale, Reason) {
	try LoggerError("i18n", "Locale '{1}' was saved, but the reload was refused: {2}.", Locale, Reason)
	ReloadRefusedNotify()
}

; Return the locale code of the active locale.
I18nGetLocale() {
	global _I18nLocale
	return _I18nLocale
}

; Return the locale config.toml holds, "" when the row is absent: what a full
; save writes, so a detected system language is never frozen into the file.
I18nConfiguredLocale() {
	global _I18nConfiguredLocale
	return _I18nConfiguredLocale
}

; Returns a menu callback bound to a specific locale code. Calling this helper
; inside the loop captures Code by value, preventing all callbacks from sharing
; the same loop variable reference (AHK fat-arrow closures capture by reference).
_MakeLocaleSetter(Code) {
	return (*) => I18nSetLocale(Code)
}

; Returns a copy of I18N_LOCALES in canonical display order. The table above is
; already declared in that order — single-sourced from
; _shared/core/i18n/data/locale_order.json and pinned to it by the parity test — so this
; hands back a cached shallow copy without sorting. Every locale menu shares the
; one order and can never desync from the other drivers or the site.
_I18nSortedLocales() {
	global _I18nSortedLocalesCache
	if IsSet(_I18nSortedLocalesCache) and _I18nSortedLocalesCache
		return _I18nSortedLocalesCache

	_I18nSortedLocalesCache := I18N_LOCALES.Clone()
	return _I18nSortedLocalesCache
}

; Populate a Menu object with one language entry per supported locale.
; Each item calls I18nSetLocale when clicked. A check mark is placed on the
; currently active locale. The menu is cleared first so this function is safe
; to call on every menu rebuild.
;
; @param LangMenu  Menu   The AHK Menu object to populate.
; List provider for the manifest's ``language_menu`` row: one row per supported
; locale, with the flag this driver draws beside it. The rows are DATA — the
; renderer builds the items — so the menu the user sees is described in
; _shared/settings/data/features/manifest.toml like every other, which it was not until
; 2026-08-07: three drivers listed the same twenty-one locales from the same
; shared catalogue into a menu nothing declared.
I18n_LocaleRows() {
	global _I18nLocale

	Rows := []
	for Loc in _I18nSortedLocales() {
		; _MakeLocaleSetter wraps the code in a named function so the value is
		; captured at call time rather than sharing the loop variable.
		Rows.Push(Map(
			"label",   Loc.Name,
			"checked", (Loc.Code == _I18nLocale) ? true : false,
			"icon",    I18nFlagMenuIcon(Loc.Code),
			"action",  _MakeLocaleSetter(Loc.Code)))
	}
	return Rows
}

; Path of a locale's flag icon for a Win32 menu row, or "" when none ships.
; Win32 menus cannot render flag emoji. Generated BMP sidecars avoid decoding
; the site's authoritative PNG per row; every language row (the selector and
; the hotstring language packs) takes its flag from here.
I18nFlagIconPath(Code) {
	global _ImgDir, _I18nFlagExistsCache

	if !IsSet(_I18nFlagExistsCache) || !(_I18nFlagExistsCache is Map)
		_I18nFlagExistsCache := Map()
	Path := _ImgDir . "\flags\" . Code . ".bmp"
	HasFlag := _I18nFlagExistsCache.Has(Code) ? _I18nFlagExistsCache[Code] : FileExist(Path)
	_I18nFlagExistsCache[Code] := HasFlag
	return HasFlag ? Path : ""
}

; The flag a language row carries in a Win32 menu: its bitmap loaded once per
; session at the menu's small-icon size, then reused as "HBITMAP:*<handle>" (the
; "*" keeps the handle ours: the menu draws a copy), as the Applications rows
; reuse their icons. A path made AutoHotkey open, decode and scale the file
; again for every row of every build: the twenty rows of the language selector
; were a slow leaf (« Slow Menu.populate_leaf … list=locales; rows=20 »,
; maintainer's log 2026-12-21), and each hotstring language pack reloaded its
; flag at every Hotstrings submenu build. A display scale change gives a new
; size, so a new entry.
; @param Code {String} Locale code.
; @param LoadFn {Func|Integer} Test seam (Path, Options) -> bitmap handle.
; @returns {String} "HBITMAP:*<handle>", or "" when the locale ships no flag or
;   it cannot be loaded (logged once; the row is still shown).
I18nFlagMenuIcon(Code, LoadFn := 0) {
	Cache := I18nFlagMenuIconCache()
	Size := SysGet(49) ; SM_CXSMICON: the width AutoHotkey gives a menu icon.
	Key := Code . "@" . Size
	if Cache.Has(Key)
		return Cache[Key]
	Path := I18nFlagIconPath(Code)
	Icon := ""
	if (Path != "") {
		try {
			; Height -1 keeps the flag's proportions, as Menu.SetIcon does with a path.
			Handle := (HasMethod(LoadFn, "Call") ? LoadFn : _I18nLoadFlagBitmap).Call(Path, "w" . Size . " h-1")
			if !Handle
				throw Error("no image could be read from " . Path)
			Icon := "HBITMAP:*" . Handle
		} catch as Err {
			LoggerError("i18n", "The flag of locale '{1}' could not be loaded; its rows are shown without one: {2}",
				Code, Err.Message)
		}
	}
	Cache[Key] := Icon
	return Icon
}

/**
 * The session cache of I18nFlagMenuIcon, by locale and icon size. Created with
 * the first lookup, so it needs no initialization.
 * @returns {Map}
 */
I18nFlagMenuIconCache() {
	static Cache := Map()
	return Cache
}

; Loads a flag file as a bitmap handle at the requested size.
_I18nLoadFlagBitmap(Path, Options) {
	Handle := LoadPicture(Path, Options, &ImageType)
	if Handle && ImageType != 0
		throw Error(Path . " was read as image type " . ImageType . ", not as a bitmap")
	return Handle
}

; Populates ``LangMenu`` from the manifest's language_menu/locales row. The menu
; object is already in the tray when this runs — the locale list is deferred off
; the boot path — so the rows are rendered INTO it rather than into a new Menu.
I18nBuildLanguageMenu(LangMenu) {
	MenuRenderer_FillFromList(LangMenu, "language_menu", "locales", I18n_LocaleRows)
}
