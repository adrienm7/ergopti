--- tests/support/core/i18n_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Linux i18n Fixture
--- DESCRIPTION:
--- Fake world of the Linux locale manager: every port is a fake whose calls
--- are recorded.
--- ==============================================================================

local M = {}

local I18N, LOCALE, CORE = "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core"
local SHIM, LABELS = "core.logger.engine.shim", "menu.engine.labels"
local DIRECTORY, READER = "core.fs.engine.native_directory", "core.fs.engine.regular_file_reader"
local PATHS, STORAGE = "core.fs.engine.paths", "core.fs.adapters.storage"
local SCRIPT, JSON = "settings.engine.scope.script_scope", "core.text.engine.json"
local TABLE = "_generated.locale_table"
local NAMES = { I18N, LOCALE, CORE, SHIM, LABELS, DIRECTORY, READER, PATHS, STORAGE, SCRIPT, JSON, TABLE }

local ORDER_PATH = "/shared/core/i18n/data/locale_order.json"
local LOCALES_DIR = "/shared/core/i18n/data/locales"

local function files(...)
	local entries = {}
	for _, name in ipairs({ ... }) do entries[#entries + 1] = { name = name, kind = "file" } end
	return entries
end


--- Installs the logger, the backend, the core and the labels.
local function fake_backend(w)
	local logger = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, fmt, ...)
			w.logs[#w.logs + 1] = { level, tag, fmt:format(...) }
		end
	end
	package.loaded[SHIM] = logger
	w.locale_mod = {
		set_locale = function(code) w.set[#w.set + 1] = code; w.current = code end,
		current_locale = function() return w.current end,
		all = function() return w.strings end,
		get = function(key) return w.translations[key] end,
		has = function(key) return w.translations[key] end,
		missing = function(key) return "?" .. key end,
		set_display_provider = function(fn) w.provider = fn end,
	}
	package.loaded[LOCALE] = w.locale_mod
	package.loaded[CORE] = {}
	package.loaded[LABELS] = { decorate_section = function(text) return "<" .. tostring(text) .. ">" end }
end

--- Installs the native directory and the order file reader.
local function fake_catalogue_ports(w)
	package.loaded[DIRECTORY] = {
		entries = function(dir)
			w.scans = w.scans + 1
			w.scanned = dir
			return w.entries, w.entries_error
		end,
		join = function(dir, name) return dir .. "|" .. name end,
		target_kind = function(path)
			local answer = assert(w.targets[path], "unexpected inspection of " .. path)
			return answer[1], answer[2], answer[3]
		end,
	}
	package.loaded[READER] = {
		open_source = function(path)
			w.opened = path
			if w.order == false then return nil end
			return {
				read = function(_, mode)
					w.reads = w.reads + 1
					assert(mode == "*a", "the whole order file is read")
					if w.read_raises then error("read failed") end
					return w.order
				end,
				close = function()
					w.closed = (w.closed or 0) + 1
					if w.close_raises then error("close failed") end
					if w.close_answer ~= nil then return w.close_answer end
					return true
				end,
			}
		end,
	}
end

--- Installs the paths, the storage, the scope owner and the environment.
local function fake_store_ports(w)
	package.loaded[PATHS] = { shared = function(relative)
		if w.no_shared then return nil end
		return "/shared/" .. relative
	end }
	package.loaded[STORAGE] = {
		get = function(key) w.asked_key = key; return w.store[key] end,
		set = function(key, value) w.store[key] = value; return true end,
	}
	package.loaded[SCRIPT] = {
		retry_locale = function() return w.retry end,
		edit_locale = function(code) w.edits[#w.edits + 1] = code; return w.commit end,
	}
	os.getenv = function(name) return w.env[name] end
end

--- Builds the fake world, loads a fresh module over it and runs the case.
--- @param setup table|nil Fields overriding the defaults.
--- @param case function Receives the module and the world.
local function with_i18n(setup, case)
	local loaded, preload, getenv = {}, {}, os.getenv
	for _, name in ipairs(NAMES) do loaded[name], preload[name] = package.loaded[name], package.preload[name] end

	local w = {
		logs = {}, set = {}, store = {}, env = {}, scans = 0, reads = 0, targets = {}, edits = {},
		entries = files("de.json", "en.json", "fr.json"),
		order = '{"order":["fr","en","de"]}',
		current = "fr", strings = { k = "v" }, translations = {}, retry = true, commit = true,
	}
	for key, value in pairs(setup or {}) do w[key] = value end

	fake_backend(w)
	fake_catalogue_ports(w)
	fake_store_ports(w)
	package.loaded[I18N] = nil

	local ok, detail = xpcall(function() case(require(I18N), w) end, debug.traceback)
	os.getenv = getenv
	for _, name in ipairs(NAMES) do package.loaded[name], package.preload[name] = loaded[name], preload[name] end
	if not ok then error(detail, 0) end
end

local function of_level(w, level)
	local found = {}
	for _, entry in ipairs(w.logs) do
		if entry[1] == level then found[#found + 1] = entry[3] end
	end
	return found
end

--- A transaction token whose compensation is settled unless told otherwise.
local function token()
	local t = { is_pending = false }
	t.pending = function() return t.is_pending end
	return t
end

M.with_i18n = with_i18n
M.files = files
M.of_level = of_level
M.token = token
M.LOCALES_DIR = LOCALES_DIR
M.ORDER_PATH = ORDER_PATH
M.LOCALE = LOCALE
M.CORE = CORE
M.STORAGE = STORAGE
M.JSON = JSON
M.TABLE = TABLE

return M
