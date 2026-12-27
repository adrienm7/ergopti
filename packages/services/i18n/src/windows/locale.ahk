; core/i18n/engine/locale.ahk

; ==============================================================================
; MODULE: Locale (string loading)
; DESCRIPTION:
; Loads UI string translations from the shared JSON locale files in
; ``_shared/core/i18n/data/locales/<code>.json`` (through a self-healing .tsv fast-cache)
; and exposes a single ``t(key)`` accessor returning the localised string for a
; dot-notation key, with the ``★`` marker shown as the configured magic key's
; display, « ★ (ù) » (hotstrings/engine/magic_key_rules.ahk). Mirror of ``macos/core/i18n/engine/locale.lua``: this is the string-LOADING +
; access layer; locale MANAGEMENT (selection, system detection, persistence,
; language menu) lives in the sibling ``core/i18n/engine/i18n.ahk``.
;
; FEATURES & RATIONALE:
; 1. Shared source of truth: the same JSON files feed the Hammerspoon driver,
;    so ``_shared/core/i18n/data/locales/`` is the one place UI strings are defined.
; 2. Lazy load + self-healing cache: only the active locale is parsed at boot;
;    the EN/FR fallbacks are warmed off the critical path. Each locale is served
;    from a flat .tsv regenerated whenever the .json is newer (~23x faster than
;    re-parsing the JSON for the identical key/value set).
; 3. ★ display at parse time so the cache stays MagicKey-independent.
; 4. Product names: a value's {@app}, {@layout}... placeholders are filled at
;    parse time from the products manifest (Identifiers.ProductNames), so the
;    cache keeps the placeholders and a rename needs no cache rebuild. Mirror of
;    _shared/core/i18n/engine/product_names.lua.
; ==============================================================================

#Include %A_LineFile%\..\product_names.ahk





; ===============================
; ===============================
; ======= 1/ Module state =======
; ===============================
; ===============================

; Active locale code — read from config.toml at boot (by I18nInit in i18n.ahk),
; then kept in memory and consulted here to know which locale file to load.
global _I18nLocale := "fr"

; Flat map of key → translated string for the active locale. Populated lazily.
; Keys already reported as untranslated, so the warning fires once per key
; rather than on every menu rebuild.
global _I18nMissWarned := Map()

global _I18nCache := Map()
global _I18nCacheLoaded := false
global _I18nActiveCacheIdentity := false

; Fallback caches: English first, French second.
global _I18nCacheEn := Map()
global _I18nCacheEnLoaded := false
global _I18nCacheFr := Map()
global _I18nCacheFrLoaded := false

; True once the EN/FR fallback caches have been loaded, lazily on the first
; active-locale miss inside t() or by a caller that needs the whole catalogue.
; Keeps t() O(1) on misses (no re-entry into _I18nEnsureFallbacksLoaded).
global _I18nFallbacksWarmed := false

; Terminal record proving a complete, globally validated String catalogue.
; Version 3 also retires caches which serialized translation keys as delimiters.
; Version 2 already retired caches which erased invalid JSON value types.
; The count also rejects a complete-looking file whose record prefix was lost.
global _I18N_TSV_SENTINEL := "#!ergopti-i18n-cache-v3 count="





; =================================
; =================================
; ======= 2/ Locale loading =======
; =================================
; =================================

; Resolve the absolute path to a locale JSON file given a locale code.
; Uses _SharedDir (computed in Ergoptia.ahk) to reach _shared/core/i18n/data/locales/.
_I18nLocalePath(Code) {
	global _SharedDir
	return _SharedDir . "\core\i18n\data\locales\" . Code . ".json"
}

; Invert _I18nWriteTsvCache's value escaping in a single left-to-right scan so
; "\\" never collides with "\n"/"\r". Only called for keys and values that
; contain a backslash, so the common case pays nothing.
_I18nUnescapeTSV(s) {
	out := ""
	i := 1
	len := StrLen(s)
	while (i <= len) {
		c := SubStr(s, i, 1)
		if (c == "\" and i < len) {
			n := SubStr(s, i + 1, 1)
			if (n == "n") {
				out .= "`n"
				i += 2
				continue
			}
			if (n == "t") {
				out .= "`t"
				i += 2
				continue
			}
			if (n == "r") {
				out .= "`r"
				i += 2
				continue
			}
			if (n == "\") {
				out .= "\"
				i += 2
				continue
			}
		}
		out .= c
		i += 1
	}
	return out
}

; Parse a flat locale .tsv (one "key<TAB>value" record per line) into a Map,
; unescaping values and substituting ★ with the configured MagicKey — the same
; post-processing the JSON path applies. A tight Loop Parse keeps this ~23x faster
; than the recursive-descent JsonParse for the identical key/value set.
_I18nParseTSV(Content, MagicKey, Status := unset) {
	Marker := MagicKeyMarker()
	global _I18N_TSV_SENTINEL
	if IsSet(Status) && IsObject(Status)
		Status.Templates := Map()
	m := Map()
	ExpectedCount := -1
	Loop Parse Content, "`n", "`r" {
		line := A_LoopField
		if (line == "")
			continue
		p := InStr(line, "`t")
		if (!p && InStr(line, _I18N_TSV_SENTINEL, true) == 1) {
			RawCount := SubStr(line, StrLen(_I18N_TSV_SENTINEL) + 1)
			if RegExMatch(RawCount, "^\d+$")
				ExpectedCount := RawCount + 0
			continue
		}
		if (!p)
			continue
		; Keys take the values' shortcut too: the per-character unescape of every
		; key was most of the boot's i18n stage (perf-i18n-tsv-keys-2026-11-17).
		k := SubStr(line, 1, p - 1)
		if InStr(k, "\")
			k := _I18nUnescapeTSV(k)
		v := SubStr(line, p + 1)
		if InStr(v, "\")
			v := _I18nUnescapeTSV(v)
		v := I18nFillProductNames(v)
		if InStr(v, Marker) {
			if IsSet(Status) && IsObject(Status)
				Status.Templates[k] := v
			v := MagicKeyShownText(v, MagicKey, k)
		}
		m[k] := v
	}
	if IsSet(Status) and IsObject(Status)
		Status.Complete := ExpectedCount >= 0 and ExpectedCount == m.Count
	return m
}

; FileGetTime exposes seconds only. Equality cannot prove that a cache follows
; its source: an edit later in the same second must regenerate on a cold boot.
; Any stat failure also returns false so JSON remains authoritative.
_I18nTsvIsFresh(TsvPath, JsonPath) {
	try {
		return FileGetTime(TsvPath, "M") > FileGetTime(JsonPath, "M")
	} catch {
		return false
	}
}

; Encode either field without lending record delimiters to its contents.
_I18nEscapeTSV(Text) {
	Text := StrReplace(Text, "\", "\\")
	Text := StrReplace(Text, "`t", "\t")
	Text := StrReplace(Text, "`r", "\r")
	return StrReplace(Text, "`n", "\n")
}

; (Re)write the flat key<TAB>value .tsv cache from a parsed locale map. The .tsv
; is a gitignored, self-healing cache the driver owns end-to-end — the .json is
; the single tracked source of truth, never duplicated in git. Both keys and values
; escape backslash FIRST, then record/field delimiters. ★ placeholders are
; PRESERVED (the reader substitutes the MagicKey at parse time, keeping the cache
; MagicKey-independent), LF line endings, UTF-8 without BOM. Best-effort: a
; read-only install directory simply means every boot keeps parsing the JSON.
_I18nWriteTsvCache(TsvPath, Parsed) {
	global _I18N_TSV_SENTINEL
	try {
		Content := ""
		for Key, Val in Parsed
			Content .= _I18nEscapeTSV(Key) . "`t" . _I18nEscapeTSV(Val) . "`n"
		Content .= _I18N_TSV_SENTINEL . Parsed.Count . "`n"
		; Stage then rename. FileDelete + FileAppend is a two-step publication that
		; leaves the LIVE cache absent or half-written between the two calls, and a
		; Reload lands in that window routinely (the layout-change watcher reloads
		; on any Windows layout switch, and #SingleInstance replacement can kill the
		; process mid-write). The terminal sentinel now rejects a torn file, but an
		; atomic publication still avoids needless JSON reparsing after interruption.
		; FileMove over an existing target
		; is an atomic NTFS rename, so the cache is always either the old one or the
		; new one, never a prefix of the new one (locale-tsv-non-atomic-write).
		; Mirrors _HotstringsCacheWriteTsv, which was fixed first.
		if !FSWriteReplaceOwned(TsvPath, Content, ".tmp", &Detail)
			throw Error("The locale cache could not be published: " . Detail)
	} catch as err {
		try LoggerWarn("i18n", "Could not write fast-cache '{1}' ({2}); JSON path stays active.", TsvPath, err.Message)
	}
}

; Load one locale's flat key→value Map using the self-healing .tsv cache: parse
; the fast .tsv when it exists AND is strictly newer than the .json; otherwise
; parse the .json (the single source of truth), build the Map, and regenerate the
; .tsv beside it so the NEXT boot is fast. ★ is substituted with MagicKey on both
; paths. This is the ONLY site that reads or writes a locale .tsv, so the cache
; format lives in exactly one place.
;
; Returns ``{ Cache, Ok, Fast }``: Cache is the (possibly empty) map; Ok is true
; whenever a source was parsed successfully — INCLUDING a valid but empty ``{}``,
; which is distinct from a missing/unparseable file (Ok false → caller shows raw
; key names); Fast records whether the .tsv cache was hit, for log clarity only.
_I18nLoadLocaleMap(JsonPath, MagicKey, AllowFast := true) {
	TsvPath := RegExReplace(JsonPath, "\.json$", ".tsv")
	; A whole catalogue costs a menu build that loads it about 100 million
	; cycles: counted so the deferred build probe names that load.
	PerfCount("i18n.locale_map_loads")

	; ── Fast path: a fresh .tsv cache ──
	if AllowFast && FileExist(TsvPath) and _I18nTsvIsFresh(TsvPath, JsonPath) {
		try {
			ParseStatus := { Complete: false }
			Fast := _I18nParseTSV(FileRead(TsvPath, "UTF-8"), MagicKey,
				ParseStatus)
			; Only a terminal sentinel with the exact parsed cardinality proves that
			; the cache is complete. Old-format and truncated caches rebuild once.
			if ParseStatus.Complete
				return { Cache: Fast, Ok: true, Fast: true, Templates: ParseStatus.Templates }
			try LoggerWarn("i18n", "Fast cache '{1}' is incomplete; rebuilding from JSON.", TsvPath)
		} catch as err {
			try LoggerWarn("i18n", "Fast cache '{1}' unreadable ({2}); rebuilding from JSON.", TsvPath, err.Message)
		}
	}

	; ── Slow path: parse JSON, then regenerate the cache for next boot ──
	PerfCount("i18n.locale_json_parses")
	if !FileExist(JsonPath) {
		try LoggerWarn("i18n", "Locale file not found: '{1}' — falling back to key names.", JsonPath)
		return { Cache: Map(), Ok: false, Fast: false }
	}
	try {
		; FileRead keeps a UTF-8 BOM in some AHK builds.  Locale sources are
		; allowed to carry one, so remove it before handing the document to the
		; JSON parser.  Otherwise a cache miss after an update makes every key
		; disappear until a manually regenerated .tsv cache exists.
		RawJson := FileRead(JsonPath, "UTF-8")
		if (StrLen(RawJson) && Ord(SubStr(RawJson, 1, 1)) = 0xFEFF)
			RawJson := SubStr(RawJson, 2)
		Parsed := JsonParse(RawJson)
		; Validate the whole catalogue before substitution or TSV publication.
		; Valid JSON can still be a scalar, array or nested translation value.
		if !(Parsed is Map)
			throw TypeError("A locale catalogue must be a flat String-to-String object.")
		for Key, Val in Parsed
			if !(Key is String) || !(Val is String)
				throw TypeError("A locale catalogue must contain only String keys and values.")
		Named := Map()
		for Key, Val in Parsed
			Named[Key] := I18nFillProductNames(Val)
	} catch as err {
		try LoggerWarn("i18n", "JSON parse error in '{1}': {2}", JsonPath, err.Message)
		return { Cache: Map(), Ok: false, Fast: false }
	}
	Out := Map()
	Templates := Map()
	Marker := MagicKeyMarker()
	for Key, Val in Named {
		if InStr(Val, Marker) {
			Templates[Key] := Val
			Out[Key] := MagicKeyShownText(Val, MagicKey, Key)
		} else
			Out[Key] := Val
	}
	; Regenerate from the RAW parsed values (★ preserved) so the cache mirrors the
	; source exactly and stays MagicKey-independent.
	_I18nWriteTsvCache(TsvPath, Parsed)
	return { Cache: Out, Ok: true, Fast: false, Templates: Templates }
}

; Populate _I18nCache for the active locale from FilePath's .json, via the
; self-healing .tsv cache (see _I18nLoadLocaleMap). Substitutes ★ with the
; configured MagicKey. Leaves the cache empty (caller shows raw key names) on a
; missing/unparseable source.
_I18nLoadFile(FilePath) {
	global _I18nCache, _I18nCacheLoaded, _I18nLocale, ScriptInformation
	global _I18nActiveCacheIdentity
	MagicKey := IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey")
		? ScriptInformation["MagicKey"]
		: MagicKeyMarker()
	BeforeHash := _I18nSourceHash(FilePath)
	; A source edit already proved by exact bytes also invalidates a TSV whose
	; timestamp happens to survive that edit. Reload must not bless the old model
	; with the new source hash.
	AllowFast := !IsObject(_I18nActiveCacheIdentity)
		|| _I18nActiveCacheIdentity.Path != FilePath
		|| _I18nActiveCacheIdentity.Hash == BeforeHash
	R := _I18nLoadLocaleMap(FilePath, MagicKey, AllowFast)
	_I18nCache := R.Cache
	_I18nCacheLoaded := R.Ok
	AfterHash := R.Ok ? _I18nSourceHash(FilePath) : ""
	_I18nActiveCacheIdentity := R.Ok && BeforeHash != "" && BeforeHash == AfterHash
		? {Locale: _I18nLocale, MagicKey: MagicKey, Path: FilePath, Hash: AfterHash,
			Cache: R.Cache, Templates: R.Templates} : false
	if R.Ok
		try LoggerDone("i18n", "Locale '{1}' loaded ({2} key(s), {3}).", _I18nLocale, _I18nCache.Count,
			R.Fast ? "fast" : "regenerated")
}

; Exact source bytes fence reuse across initialization, including same-size edits.
_I18nSourceHash(Path) {
	try return CryptoSha256Bytes(FSReadBytesStrict(Path))
	catch as Err {
		try LoggerWarn("i18n", "Locale cache reuse cannot verify its source: {1}.", Err.Message)
		return ""
	}
}

; Startup may have translated native lifecycle rows before reading user settings.
I18nActiveCacheCanReuse() {
	global _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nLocale, ScriptInformation
	Identity := _I18nActiveCacheIdentity
	MagicKey := IsSet(ScriptInformation) && ScriptInformation.Has("MagicKey")
		? ScriptInformation["MagicKey"] : MagicKeyMarker()
	if !_I18nCacheLoaded || !IsObject(Identity) || Identity.Cache != _I18nCache
			|| Identity.Locale != _I18nLocale
			|| Identity.Path != _I18nLocalePath(_I18nLocale)
		return false
	Hash := _I18nSourceHash(Identity.Path)
	if StrLen(Hash) != 64 || Hash != Identity.Hash
		return false
	; By its exact case: « ★ (j) » and « ★ (J) » are two displays.
	if Identity.MagicKey !== MagicKey {
		for Key, Template in Identity.Templates
			_I18nCache[Key] := MagicKeyShownText(Template, MagicKey, Key)
		Identity.MagicKey := MagicKey
		try LoggerDebug("i18n", "Retained locale cache refreshed {1} magic-key template(s).", Identity.Templates.Count)
	}
	return true
}

; Load a fallback locale into a provided Map reference via the same self-healing
; .tsv cache as the active locale. Sets Loaded true once the map is populated.
_I18nLoadInto(Code, &Cache, &Loaded) {
	if Loaded
		return
	global ScriptInformation
	MagicKey := IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey")
		? ScriptInformation["MagicKey"] : MagicKeyMarker()
	PerfCount("i18n.fallback_loads." . Code)
	R := _I18nLoadLocaleMap(_I18nLocalePath(Code), MagicKey)
	Cache := R.Cache
	Loaded := R.Ok
}

; Ensure ONLY the active locale is loaded — the minimum the tray menu needs at
; boot. Kept separate from the fallback load so boot pays one JSON parse, not two.
_I18nEnsureActiveLoaded() {
	global _I18nCacheLoaded, _I18nLocale
	if !_I18nCacheLoaded
		_I18nLoadFile(_I18nLocalePath(_I18nLocale))
}

; Ensure the EN (then FR) fallback caches are loaded. Consulted by t() only when
; a key is missing from the active locale. Idempotent: the per-cache Loaded flags
; make repeat calls cheap, and _I18nFallbacksWarmed short-circuits t() afterwards.
_I18nEnsureFallbacksLoaded() {
	global _I18nLocale, _I18nFallbacksWarmed
	global _I18nCacheEn, _I18nCacheEnLoaded
	global _I18nCacheFr, _I18nCacheFrLoaded
	if _I18nLocale != "en" and !_I18nCacheEnLoaded
		_I18nLoadInto("en", &_I18nCacheEn, &_I18nCacheEnLoaded)
	if _I18nLocale != "fr" and !_I18nCacheFrLoaded
		_I18nLoadInto("fr", &_I18nCacheFr, &_I18nCacheFrLoaded)
	_I18nFallbacksWarmed := (_I18nLocale == "en" or _I18nCacheEnLoaded)
		and (_I18nLocale == "fr" or _I18nCacheFrLoaded)
}

; Ensure the active locale and both fallback locales are loaded.
_I18nEnsureLoaded() {
	_I18nEnsureActiveLoaded()
	_I18nEnsureFallbacksLoaded()
}




; =============================
; =============================
; ======= 3/ Accessor =========
; =============================
; =============================

; Resolve a dot-notation key through the locale cascade WITHOUT reporting a miss.
;
; This is the accessor for SPECULATIVE lookups — a caller walking a chain of
; candidate keys, where a miss is the normal control flow rather than a defect.
; It exists because t() below both resolves and DIAGNOSES, and those two
; contracts collided: menu/engine/manifest_descriptions.ahk probes up to nine candidates
; per menu label and expects all but one to miss, so every label emitted several
; warnings claiming "the raw key is being displayed to the user" when it was not.
; Measured 2026-07-29: 282 unique keys warned per boot, of which 281 were probes
; and exactly one was a real, user-visible miss — which is how that one defect
; survived a full day inside its own alarm.
;
; @param Key string Dot-notation locale key.
; @returns {String} The translation, or "" when the key resolves nowhere.
I18nLookup(Key) {
	global _I18nCache, _I18nCacheLoaded, _I18nFallbacksWarmed
	global _I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded
	; Translation is optional while parse-time #HotIf criteria are evaluated
	; during Bundle_Init's first message pump. None of these caches exists yet.
	if (!IsSet(_I18nCache) || !IsSet(_I18nCacheLoaded)
			|| !IsSet(_I18nFallbacksWarmed) || !IsSet(_I18nCacheEn)
			|| !IsSet(_I18nCacheEnLoaded) || !IsSet(_I18nCacheFr)
			|| !IsSet(_I18nCacheFrLoaded))
		return ""
	if !_I18nCacheLoaded
		_I18nEnsureActiveLoaded()
	; An empty-string value is treated as MISSING at every cascade level, so it
	; falls through to the next locale instead of shadowing a real fallback. This
	; matches the shared golden corpus (locale/resolution_vectors.json) and the
	; macOS locale.core cascade — cross-driver parity (an untranslated "" entry
	; must resolve to the fallback, not to an empty string).
	if _I18nCache.Has(Key) and _I18nCache[Key] != ""
		return _I18nCache[Key]
	; Miss in the active locale → consult the fallbacks, loaded once at the first
	; such miss: a complete catalogue never has one, so no timer warms them.
	if !_I18nFallbacksWarmed
		_I18nEnsureFallbacksLoaded()
	if _I18nCacheEnLoaded and _I18nCacheEn.Has(Key) and _I18nCacheEn[Key] != ""
		return _I18nCacheEn[Key]
	if _I18nCacheFrLoaded and _I18nCacheFr.Has(Key) and _I18nCacheFr[Key] != ""
		return _I18nCacheFr[Key]
	return ""
}

; Resolve a candidate key from the active catalogue alone, silently: the Windows
; form of the shared locale core's has() (_shared/core/i18n/engine/core.lua).
; Every shipped catalogue carries exactly en.json's key set and no blank value
; (tools/test/test-locale-catalogue-complete.cjs), so a key the loaded active
; catalogue lacks is absent from the fallbacks too. Probing through I18nLookup
; made the first candidate miss of a boot load a whole fallback catalogue: the
; manifest label resolver tries menu.layout.ergopti_base before the folded
; layout.ergoptibase, and that one miss cost the Layout submenu's first open
; 150 million cycles and 2000 page faults on CI (run 44983580030). Only an
; active catalogue that failed to load is answered by the fallbacks.
; @param Key string Dot-notation locale key.
; @returns {String} The active translation, or "" when the key is not there.
I18nProbe(Key) {
	global _I18nCache, _I18nCacheLoaded
	; Parse-time #HotIf criteria may ask before the caches exist (see I18nLookup).
	if !IsSet(_I18nCache) || !IsSet(_I18nCacheLoaded)
		return ""
	if !_I18nCacheLoaded
		_I18nEnsureActiveLoaded()
	if !_I18nCacheLoaded
		return I18nLookup(Key)
	return _I18nCache.Get(Key, "")
}

; Joins a translated label to its value the way the active locale spells it
; (French spaces the colon, Chinese and Japanese use a full-width one). The Lua
; drivers have the same rule in _shared/core/i18n/engine/label_value.lua.
; A lookup answering with the key itself has no catalogue behind it: the row
; keeps its value, and t() already reported the raw key. All 21 locales hold the
; key (tools/test/test-french-punctuation.cjs).
; @param Label {String} The translated label.
; @param Value {String|Number} The displayed value.
; @param Translate {Func} The lookup, when a caller injects one; t by default.
; @returns {String}
LabelValue(Label, Value, Translate := "") {
	static Key := "common.label_value", NoCatalogue := "{1}: {2}"
	Template := Translate == "" ? t(Key) : Translate.Call(Key)
	return Format(Template == Key ? NoCatalogue : Template, Label, Value)
}

; Returns the localised string for the given dot-notation key.
; Falls back to the raw key name if the locale file is missing or the key is absent.
;
; This is the accessor for the DISPLAY path, where a total miss really is a
; defect worth a WARNING. A caller probing a chain of candidates must use
; I18nLookup instead — see its comment.
t(Key) {
	Value := I18nLookup(Key)
	if (Value != "")
		return Value
	; TOTAL miss: absent from the active locale AND from both fallbacks. The
	; raw dotted key is still returned — rendering "menu.hotstrings.delay_prompt"
	; in the UI is ugly but survivable, and throwing here would take the tray menu
	; down over a typo. But it was returned in COMPLETE silence, so a stale or
	; mistyped key showed up as garbage in the interface with nothing in the log
	; to connect it to, and the locale-parity gate only covers keys that exist in
	; en.json — precisely not this case.
	;
	; Warned once per key: t() is called for every menu label on every rebuild,
	; so an unthrottled line would flood the log and bury the first occurrence.
	global _I18nMissWarned
	if !IsSet(_I18nMissWarned)
		return Key
	if !_I18nMissWarned.Has(Key) {
		_I18nMissWarned[Key] := true
		try LoggerWarn("Locale", "No translation for '{1}' in the active locale, en or fr — the raw key is being displayed to the user.", Key)
	}
	return Key
}
