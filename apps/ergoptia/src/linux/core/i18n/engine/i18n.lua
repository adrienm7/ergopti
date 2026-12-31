--- core/i18n/engine/i18n.lua

--- ==============================================================================
--- MODULE: i18n — Internationalisation (Linux)
--- DESCRIPTION:
--- i18n wrapper over infra/locale with XDG-persistent locale storage. The macOS
--- i18n module handles hs.settings persistence and system-locale detection;
--- the Linux equivalent uses the storage adapter for persistence and defaults
--- to "fr" (matching the macOS default) when no preference is saved.
---
--- FEATURES & RATIONALE:
--- 1. Storage-backed: the active locale is saved to ~/.config/<app folder>/
---    storage.json on every change and loaded on init.
--- 2. Locale discovery: list_locales() scans common/core/i18n/data/locales/ for
---    available .json files so the language menu is always up-to-date.
--- 3. Same surface as macOS: get(), get_locale(), set_locale().
--- 4. Display provider passthrough: delegates to locale.set_display_provider().
--- ==============================================================================

local M = {}
local _scope = require("settings.engine.scope.owner").new({ name = "core.i18n.engine.i18n", module = M })

local locale_mod = require("core.i18n.engine.locale")
local Logger     = require("core.logger.engine.shim")
-- The shared section-header decoration, the same one macOS and AutoHotkey draw.
local Labels     = require("menu.engine.labels")
local NativeDirectory = require("core.fs.engine.native_directory")
local RegularFileReader = require("core.fs.engine.regular_file_reader")
local LOG        = "i18n"

local _locale    = "fr"   -- active locale code
local _storage   = nil    -- storage adapter (lazy-loaded)
local _available = {}     -- cached list of available locale codes


-- =========================================
-- =========================================
-- ======= 1/ Storage Helpers ==============
-- =========================================
-- =========================================

--- Loads the storage adapter once.
--- @return table|nil
local function _get_storage()
	if _storage then return _storage end
	local ok, mod = pcall(require, "core.fs.adapters.storage")
	if ok then _storage = mod end
	return _storage
end

--- Loads the persisted locale preference.
--- @return string|nil saved The saved code, nil when none is saved.
local function _load_persisted_locale()
	local s = _get_storage()
	if not s then return nil end
	local saved = s.get("locale")
	if type(saved) == "string" and saved ~= "" then
		return saved
	end
	return nil
end

--- The locale names the session is set to: LC_ALL, then LC_MESSAGES, then LANG, as the
--- shell messages read them. LANGUAGE is left out: it lists what a text missing in the
--- first language falls back to, not what the user writes. The keyboards are too: their
--- names say which keys they have (« us » types every language), not a language.
--- @param getenv function|nil Environment reader (os.getenv by default).
--- @return table names One at most.
function M.system_locales(getenv)
	getenv = getenv or os.getenv
	for _, name in ipairs({ "LC_ALL", "LC_MESSAGES", "LANG" }) do
		local value = getenv(name)
		if type(value) == "string" and value ~= "" then return { value } end
	end
	return {}
end

--- Picks the catalogue of the session language, as the Windows and macOS
--- drivers do for a first run; Norwegian bokmål and nynorsk share "no".
--- @param available string[] Discovered catalogue codes.
--- @param getenv function|nil Environment reader (os.getenv by default).
--- @return string code A code from available, or the fallback.
function M.detect_system_locale(available, getenv)
	assert(type(available) == "table", "the system locale is matched against the discovered catalogues")
	local value = M.system_locales(getenv)[1]
	local language = value and value:match("^(%a+)") or nil
	language = language and language:lower() or nil
	if language == "nb" or language == "nn" then language = "no" end
	for _, code in ipairs(available) do
		if code == language then return code end
	end
	-- Declared once in common/core/text/data/identifiers.json (locales.system_fallback).
	return require("core.text._generated.identifiers").locales.system_fallback
end

-- =========================================
-- =========================================
-- ======= 2/ Locale Discovery =============
-- =========================================
-- =========================================

-- The place of a locale the shared order does not name yet: after every other.
local UNRANKED = 9999

--- Reads the canonical language order shared with the other drivers and the
--- site (common/core/i18n/data/locale_order.json) and returns a {code -> rank} map, or
--- nil if it can't be read/decoded — the caller then falls back to code order.
--- @param order_path string Absolute path of locale_order.json.
--- @return table|nil Map of locale code to 1-based rank.
local function _load_order(order_path)
	local ok_j, json_mod = pcall(require, "core.text.engine.json")
	if not ok_j or type(json_mod) ~= "table" or type(json_mod.decode) ~= "function" then
		return nil
	end
	local f = RegularFileReader.open_source(order_path)
	if not f then return nil end
	local read, raw = pcall(f.read, f, "*a")
	local _, accepted = pcall(f.close, f)
	if not read or type(raw) ~= "string" or accepted ~= true then return nil end
	local ok, doc = pcall(json_mod.decode, raw)
	if not ok or type(doc) ~= "table" or type(doc.order) ~= "table" then return nil end
	local rank = {}
	for i, code in ipairs(doc.order) do rank[code] = i end
	return rank
end

--- Scans common/core/i18n/data/locales/ for available .json files and returns the
--- basename (without extension) as locale codes, in the canonical shared
--- display order (falling back to code order if the order file is unreadable).
--- @return table Array of locale code strings (e.g. {"en", "fr"}).
local function _scan_locales()
	local codes = {}

	local Paths = require("core.fs.engine.paths")
	local locales_dir = Paths.shared("core/i18n/data/locales")
	assert(locales_dir, "i18n: shared locale directory is unavailable")
	-- Availability is established only by a complete native enumeration. Shell
	-- lines can invent names from legal LF bytes or publish failed partial output.
	local entries, err = NativeDirectory.entries(locales_dir)
	if not entries then
		local reason = string.format("Locale directory '%s' could not be enumerated: %s", locales_dir, tostring(err))
		Logger.error(LOG, "%s.", reason)
		error(reason, 0)
	end
	for _, entry in ipairs(entries) do
		local code = entry.name:match("^([%w_%-]+)%.json$")
		if code and not code:match("^_") and not code:match("^flags$") then
			local kind = entry.kind
			if kind == "link" then
				local path = NativeDirectory.join(locales_dir, entry.name)
				local detail, refusal
				kind, detail, refusal = NativeDirectory.target_kind(path)
				if kind == nil and refusal ~= "ENOENT" then
					local reason = string.format("Locale path '%s' could not be inspected: %s", path, tostring(detail))
					Logger.error(LOG, "%s.", reason)
					error(reason, 0)
				end
			end
			if kind == "file" then codes[#codes + 1] = code end
		end
	end
	assert(#codes > 0, "i18n: no locale files are available in " .. locales_dir)

	-- Order by the canonical shared list; codes absent from it fall to the end
	-- alphabetically, so a newly added locale still appears before it is listed.
	-- Same resolver: this line carried the same wrong depth, so the canonical
	-- display order never loaded either and the two surviving locales sorted
	-- alphabetically instead.
	local rank = _load_order(Paths.shared("core/i18n/data/locale_order.json")) or {}
	local places = {}
	for index, code in ipairs(codes) do places[index] = string.format("%04d %s", rank[code] or UNRANKED, code) end
	table.sort(places)
	for index, place in ipairs(places) do codes[index] = place:match("%S+$") end
	return codes
end


-- =========================================
-- =========================================
-- ======= 3/ Initialisation ===============
-- =========================================
-- =========================================

--- Initialises the i18n module: loads the persisted locale and applies it.
--- Must be called once at daemon startup. Idempotent.
function M.init()
	if not _scope.admit_change() then return false end
	if #_available > 0 then
		-- Already initialised — skip.
		return
	end

	-- Discover available locales.
	_available = _scan_locales()
	Logger.info(LOG, "Available locales: %s.", table.concat(_available, ", "))

	-- Load and apply the persisted preference.
	local saved = _load_persisted_locale()
	local found = false
	for _, code in ipairs(_available) do
		if code == saved then found = true; break end
	end
	if found then
		_locale = saved
		locale_mod.set_locale(saved)
	else
		-- A first run or an unknown saved code follows the session language,
		-- as on Windows and macOS (LCY-002).
		local detected = M.detect_system_locale(_available)
		if saved ~= nil then
			Logger.warn(LOG, "Persisted locale '%s' is unavailable — using the system locale '%s'.",
				tostring(saved), detected)
		end
		_locale = detected
		locale_mod.set_locale(detected)
	end

	Logger.info(LOG, "i18n initialised (locale=%s, %d available).", _locale, #_available)
end


-- =========================================
-- =========================================
-- ======= 4/ Public API ===================
-- =========================================
-- =========================================

--- Returns the translated string for the given key.
--- @param key string Dot-notation key (e.g. "menu.global.reload").
--- @return string Translated string, or the raw key on miss.
function M.get(key)
	local s = locale_mod.get(key)
	if s == nil or s == "" then return locale_mod.missing(key) end
	return s
end

--- Whether a key has a translation, for a caller probing optional keys: unlike
--- get(), a miss is not a defect and is never logged.
--- @param key string Dot-notation key.
--- @return boolean
function M.has(key)
	return locale_mod.has(key) == true
end

--- Returns the active locale code (e.g. "fr").
--- @return string
function M.get_locale()
	return _locale
end

--- Persists an explicit wizard selection before adopting its locale.
--- Unlike the ordinary menu setter, a same-locale choice needs a storage ACK.
--- @param code string Locale code (must be in _available).
--- @return boolean True only after storage confirms the explicit selection.
function M.persist_locale(code)
	if not require("settings.engine.scope.script_scope").retry_locale() or not _scope.admit_change() then return false end
	if type(code) ~= "string" or code == "" then return false end

	-- Verify the locale is available.
	local found = false
	for _, c in ipairs(_available) do
		if c == code then found = true; break end
	end
	if not found then
		Logger.warn(LOG, "set_locale('%s'): locale not available — ignored.", code)
		return false
	end

	-- The alias, runtime and an existing config row commit under one owner.
	if not require("settings.engine.scope.script_scope").edit_locale(code) then
		Logger.error(LOG, "Locale '%s' was not committed.", code)
		return false
	end
	Logger.info(LOG, "Locale set to '%s' (persisted).", code)
	return true
end

--- Switches to the given locale and persists a changed choice.
--- An unchanged menu selection preserves the legitimate absent-default no-op.
--- @param code string Locale code (must be in _available).
--- @return boolean True when the active locale needs no change or was persisted.
function M.set_locale(code)
	if not require("settings.engine.scope.script_scope").retry_locale() or not _scope.admit_change() then return false end
	-- Only a choice already saved is a no-op: the system language shown while
	-- nothing is saved becomes an explicit, written choice (2026-11-21).
	if code == _locale and _load_persisted_locale() == code then return true end
	return M.persist_locale(code)
end

--- Returns the list of available locale codes for the language menu.
--- Lazily calls init() on first access so callers don't need to remember.
--- @return table Array of code strings (e.g. {"de", "en", "fr", "es"}).
function M.list_locales()
	if #_available == 0 then M.init() end
	return _available
end

--- Sets the provider that shows the magic key in locale strings (« ★ (ù) »).
--- Delegates to core/i18n/engine/locale.set_display_provider.
--- @param fn function (text, key) -> string.
function M.set_display_provider(fn)
	locale_mod.set_display_provider(fn)
end

--- Returns a human-readable display name for a locale code.
--- @param code string Locale code (e.g. "en", "fr").
--- @return string Display name (e.g. "English", "Français").
function M.display_name(code)
	-- From the generated table rather than a map written out here. The
	-- hand-written one carried 16 of the 21 shipped locales, and the lookup ends
	-- in `or code` — so da, no, cs, he and hi rendered in the language menu as
	-- those bare two-letter codes, sitting between "Nederlands" and "Русский",
	-- while the other sixteen showed their native names. Nothing failed; five
	-- rows just looked like a bug nobody had filed.
	local ok, table_mod = pcall(require, "_generated.locale_table")
	if not ok or type(table_mod) ~= "table" then
		Logger.error(LOG, "display_name(): _generated/locale_table.lua is missing — "
			.. "language names fall back to raw codes. Run `npm run codegen:locale-tables`.")
		return code
	end
	for _, entry in ipairs(table_mod) do
		if entry.code == code then return entry.name end
	end
	return code
end

--- Passthrough for macOS API parity.
--- @param fn function|nil
function M.set_locale_injector(fn)
	if not _scope.admit_change() then return false end
	-- On Linux, persistence is handled by storage.lua (see _save_locale).
	-- Kept for API parity with macOS.
end




-- ===================================
-- ===== 9) Section Header Labels ====
-- ===================================

--- Wraps a section-header label in its "— … —" decoration.
---
--- The decoration itself is shared with macOS and AutoHotkey (menu/engine/labels.lua),
--- for the reason that module's own header gives: three drivers drew the same
--- header three ways. This driver simply had no caller for it until the shared
--- menu renderer arrived, which resolves every `section_header` row through it.
--- @param text string
--- @return string
function M.decorate_section(text)
	return Labels.decorate_section(text)
end

--- Resolves a key and decorates it as a section header. The renderer's
--- `section_header` rows call exactly this, on every Lua driver.
--- @param key string
--- @return string
function M.section(key)
	return M.decorate_section(M.get(key))
end

local LocaleScope = require("core.i18n.engine.scope")

local function scope_known(value)
	for _, code in ipairs(_available) do if code == value then return true end end
	return false
end

local function scope_ready()
	return LocaleScope.ready(locale_mod, _locale, scope_known(_locale))
end

--- Reads only the declared locale state this module owns; no persistence occurs here.
local function scope_state()
	return { locale = _locale, backend = locale_mod.current_locale(),
		setter = locale_mod.set_locale, getter = locale_mod.current_locale, loader = locale_mod.all, backend_parent = package.loaded["core.i18n.engine.locale"],
		core_parent = package.loaded["core.i18n.engine.core"] }
end

--- Publishes one locale through the translation backend, raising on refusal.
--- @param target table Declared locale fields to publish.
local function scope_publish(target)
	LocaleScope.publish(locale_mod.set_locale, locale_mod, target.locale, "native translation backend refused")
	_locale = target.locale
end

_scope.install({
	state = scope_state,
	identity = { "backend_parent", "core_parent" },
	stable = { "setter", "getter", "loader" },
	published = { "locale", "backend" },
	ready = scope_ready,
	accept = function(value)
		-- "" is the locale's neutral value: the system language, else English.
		if value == "" then value = M.detect_system_locale(M.list_locales()) end
		if not scope_known(value) then return nil end
		return { locale = value, backend = value }
	end,
	publish = scope_publish,
})

return M
