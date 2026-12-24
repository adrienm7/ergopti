--- _shared/core/i18n/engine/core.lua

--- ==============================================================================
--- MODULE: Locale Core (shared)
--- DESCRIPTION:
--- Pure logic for loading UI string translations from JSON locale files,
--- resolving translations through an active→en→fr fallback chain, and
--- substituting the ★ placeholder with the configured trigger character.
---
--- This module is driver-agnostic — the caller injects a JSON decoder, a path
--- resolver closure, and optional log functions via M.init(). The macOS driver
--- (macos/core/i18n/engine/locale.lua) injects hs.json.decode + Paths.shared; the Linux
--- driver (linux/core/i18n/engine/locale.lua) injects a vendored JSON decoder + a
--- debug.getinfo-based path walker. Both wrappers re-export the same public
--- surface so callers do not change.
---
--- FEATURES & RATIONALE:
--- 1. Single source: the two Lua locale modules were fork quasi-verbatim copies
---    (~160 lines each) differing only in JSON decoder + path resolution.
---    Merged here so any behaviour fix or ★-substitution tweak applies to both
---    drivers immediately.
--- 2. Lazy load: the first successful read is cached; transient failures retry.
--- 3. ★ substitution: the trigger-character placeholder is replaced at call time
---    via an injectable provider so the correct char is used even after rebinding.
--- 4. Fail-fast: invalid init args are logged (if log funcs are provided) and
---    the module stays uninitialised; get() returns "" until init succeeds.
--- 5. Product names: each loaded catalogue's {@app}, {@layout}... placeholders
---    are filled once from the products manifest (product_names.lua).
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
local ProductNames = require("core.i18n.engine.product_names")

-- Internal state — nil until M.init() succeeds.
local _state = nil




-- ========================================
-- ========================================
-- ======= 1/ Init & Guard ================
-- ========================================
-- ========================================

--- Initialises the locale module with driver-specific dependencies.
--- Must be called once before any other method. Idempotent — warns on
--- duplicate calls.
--- @param opts table
---   .json_decode          function (raw_json_string) → table (required)
---   .resolve_locale_path  function (code) → absolute_path_string | "" (required)
---   .log_debug            function|nil (fmt, ...)
---   .log_warn             function|nil (fmt, ...)
---   .log_error            function|nil (fmt, ...)
---   .read_file            function|nil  (path) → string|nil  Injected file reader for
---                         tests — when present, io.open is bypassed entirely.
---                         Return nil to signal a missing file.
function M.init(opts)
	if type(opts) ~= "table" then
		return
	end
	if _state then
		if opts.log_warn then
			opts.log_warn("locale", "M.init() called more than once — ignoring duplicate call.")
		end
		return
	end
	if type(opts.json_decode) ~= "function" then
		if opts.log_error then opts.log_error("locale", "M.init(): json_decode must be a function.") end
		return
	end
	if type(opts.resolve_locale_path) ~= "function" then
		if opts.log_error then opts.log_error("locale", "M.init(): resolve_locale_path must be a function.") end
		return
	end

	_state = {
		strings     = nil,
		strings_en  = nil,
		strings_fr  = nil,
		locale      = "fr",
		display_text = nil,
		json_decode         = opts.json_decode,
		resolve_locale_path = opts.resolve_locale_path,
		read_file  = type(opts.read_file) == "function" and opts.read_file or nil,
		load_failure_reported = {},
		miss_warned = {},
		log_debug  = type(opts.log_debug)  == "function" and opts.log_debug  or nil,
		log_warn   = type(opts.log_warn)   == "function" and opts.log_warn   or nil,
		log_error  = type(opts.log_error)  == "function" and opts.log_error  or nil,
	}
end

--- Guards public functions against being called before M.init().
--- @param func_name string Name of the calling function for the error log.
--- @return boolean False if not yet initialised.
local function require_init(func_name)
	if not _state then
		return false
	end
	return true
end




-- =====================================
-- =====================================
-- ======= 2/ Internal loader  =========
-- =====================================
-- =====================================

--- Reports only the first failure in one uninterrupted locale outage.
--- @param code string Locale code that could not be loaded.
--- @param level string Logger field to use: "warn" or "error".
--- @param fmt string Privacy-safe log format.
--- @param ... any Format arguments.
local function report_load_failure(code, level, fmt, ...)
	if _state.load_failure_reported[code] then return end
	_state.load_failure_reported[code] = true
	local logger = _state["log_" .. level]
	if logger then logger("locale", fmt, ...) end
end

--- Loads a JSON locale file and returns a flat key→string table.
--- A nil result is deliberately not cacheable and will be retried.
--- @param code string Locale code to load.
--- @return table|nil
local function load_locale(code)
	local path = _state.resolve_locale_path(code)
	if type(path) ~= "string" or path == "" then
		report_load_failure(code, "error", "locale_path('%s'): cannot resolve shared path.", code)
		return nil
	end
	local raw
	if _state.read_file then
		local ok_read, result = pcall(_state.read_file, path)
		if ok_read then raw = result end
		if type(raw) ~= "string" then
			report_load_failure(code, "warn", "Locale file could not be read: %s.", path)
			return nil
		end
	else
		local fh = io.open(path, "r")
		if not fh then
			report_load_failure(code, "warn", "Locale file could not be read: %s.", path)
			return nil
		end
		raw = fh:read("*a")
		fh:close()
		if type(raw) ~= "string" then
			report_load_failure(code, "warn", "Locale file could not be read: %s.", path)
			return nil
		end
	end
	if raw:sub(1, 3) == "\239\187\191" then
		raw = raw:sub(4)
	end
	local ok, data = pcall(_state.json_decode, raw)
	if ok and type(data) == "table" then
		-- A product placeholder unknown to the manifest is a defect of the
		-- catalogue: it fails its load like an undecodable file.
		local filled, fill_err = pcall(ProductNames.fill_catalogue, data)
		if not filled then
			report_load_failure(code, "error", "Locale '%s' names an unknown product: %s.", code, tostring(fill_err))
			return nil
		end
		_state.load_failure_reported[code] = nil
		if _state.log_debug then
			_state.log_debug("locale", "Locale '%s' loaded (%d key(s)).", code, TableUtil.count(data))
		end
		return data
	end
	report_load_failure(code, "warn", "Failed to decode locale '%s'.", code)
	return nil
end

--- Ensures the active locale is loaded. The fallbacks wait for a miss: the
--- English file is decoded only when the active locale lacks a key, which a
--- complete locale never does (it cost about 20 ms of every macOS boot).
local function ensure_loaded()
	if not _state.strings then
		_state.strings = load_locale(_state.locale)
	end
	if _state.locale == "en" then _state.strings_en = _state.strings end
	if _state.locale == "fr" then _state.strings_fr = _state.strings end
end

--- Ensures both fallback locales are loaded, for a miss or the full catalogue.
local function ensure_fallbacks()
	ensure_loaded()
	if _state.locale ~= "en" then
		_state.strings_en = _state.strings_en or load_locale("en")
	else
		_state.strings_en = _state.strings
	end
	if _state.locale ~= "fr" then
		_state.strings_fr = _state.strings_fr or load_locale("fr")
	else
		_state.strings_fr = _state.strings
	end
end





-- =============================
-- =============================
-- ======= 3/ Public API =======
-- =============================
-- =============================

--- Whether a key resolves, without decoding a fallback catalogue for a miss.
--- Every shipped catalogue carries exactly en.json's key set
--- (test-locale-catalogue-complete), so a key the active catalogue lacks is
--- absent from the fallbacks too; a caller probing for optional keys therefore
--- never needs them, where get() decodes en.json for each boot's first miss.
--- Only an active catalogue that failed to load is answered by the fallbacks.
--- @param key string Dot-notation key.
--- @return boolean
function M.has(key)
	if not require_init("has") then return false end
	ensure_loaded()
	local active = _state.strings
	if active then
		local s = active[key]
		return type(s) == "string" and s ~= ""
	end
	ensure_fallbacks()
	for _, catalogue in ipairs({ _state.strings_en or {}, _state.strings_fr or {} }) do
		local s = catalogue[key]
		if type(s) == "string" and s ~= "" then return true end
	end
	return false
end

--- Returns the translated string for the given dot-notation key, every ★ shown
--- as the driver's display provider shows the magic key (« ★ (ù) »).
--- Returns an empty string if the key is not found.
--- @param key string Dot-notation key.
--- @return string
function M.get(key)
	if not require_init("get") then return "" end
	ensure_loaded()
	local s = _state.strings and _state.strings[key]
	if type(s) ~= "string" or s == "" then
		ensure_fallbacks()
		s = _state.strings_en and _state.strings_en[key]
	end
	if type(s) ~= "string" or s == "" then
		s = _state.strings_fr and _state.strings_fr[key]
	end
	if type(s) ~= "string" then return "" end
	if _state.display_text then
		local ok, shown = pcall(_state.display_text, s, key)
		if ok and type(shown) == "string" then s = shown end
	end
	return s
end

--- Answers a label lookup that found nothing in the active locale, en or fr:
--- the key itself, the miss warned once per key as on Windows, since every
--- menu rebuild asks again. A caller probing an optional key uses has()
--- instead, since its miss is not a defect.
--- @param key string Dot-notation key.
--- @return string The key.
function M.missing(key)
	if _state and not _state.miss_warned[key] then
		_state.miss_warned[key] = true
		if _state.log_warn then
			_state.log_warn("i18n", "No translation for '%s' in the active locale, en or fr — the raw key is displayed.",
				tostring(key))
		end
	end
	return key
end

--- Returns the locale the translation backend currently owns.
--- @return string|nil locale Nil before native initialization.
function M.current_locale()
	return _state and _state.locale or nil
end

--- Sets the provider that shows the magic key in a translated string: the
--- shared display rule (_shared/hotstrings/engine/magic_key_rules.lua), which
--- keeps the ★ of a literal marker key.
--- @param fn function (text, key) -> string.
function M.set_display_provider(fn)
	if not require_init("set_display_provider") then return end
	if type(fn) == "function" then
		_state.display_text = fn
	end
end

--- Switches the active locale and clears the string cache.
--- @param code string A locale code, e.g. "en".
function M.set_locale(code)
	if not require_init("set_locale") then return end
	if type(code) ~= "string" or code == "" then return end
	_state.locale     = code
	_state.strings    = nil
	_state.load_failure_reported[code] = nil
	if code == "en" then _state.strings_en = nil end
	if code == "fr" then _state.strings_fr = nil end
end

--- Returns all loaded strings as a flat table (for inspection/testing).
--- @return table
function M.all()
	if not require_init("all") then return {} end
	ensure_loaded()
	return _state.strings or {}
end

--- Returns every string a webview page may display, as one flat table that
--- follows the same precedence as get(): the active locale over English over
--- French, an empty translation counting as missing. all() holds the active
--- locale alone, so a page fed from it shows the raw key for anything that
--- locale lacks; an inline macOS page cannot fetch en.json to fill the gap.
--- The ★ placeholder is left as is, like the locale files a page fetches.
--- @return table
function M.catalogue()
	if not require_init("catalogue") then return {} end
	ensure_fallbacks()
	local merged = {}
	-- A file that failed to load is nil: false keeps ipairs going past it.
	local layers = { _state.strings_fr or false, _state.strings_en or false, _state.strings or false }
	for _, layer in ipairs(layers) do
		if type(layer) == "table" then
			for key, value in pairs(layer) do
				if type(value) == "string" and (value ~= "" or merged[key] == nil) then
					merged[key] = value
				end
			end
		end
	end
	return merged
end

--- Returns true if the module has been initialised (for testing).
--- @return boolean
function M.is_initialised()
	return _state ~= nil
end

return M
