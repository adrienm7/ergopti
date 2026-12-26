--- tests/unit/core/i18n/test_engine_locale_core.lua

--- ==============================================================================
--- MODULE: Shared Locale Core (Linux)
--- DESCRIPTION:
--- Pins the shared locale core with an in-memory reader and decoder: init
--- refusals, the active then en then fr chain, lazy fallbacks, load failures
--- reported once per outage, the merged catalogue and the locale switch.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE_PATH = helpers.driver_root() .. "/../_shared/core/i18n/engine/core.lua"

--- A fixture: `files[code]` is the decoded table, or a string the decoder
--- receives verbatim; absent codes read as missing files.
local function fixture(files, overrides)
	local core = dofile(CORE_PATH)
	local f = { core = core, files = files, reads = {}, logs = {}, decoded = {} }
	local function logger(level)
		return function(tag, fmt, ...)
			f.logs[#f.logs + 1] = { level, tag, string.format(fmt, ...) }
		end
	end
	local opts = {
		json_decode = function(raw)
			f.decoded[#f.decoded + 1] = raw
			local code = raw:match("^file:(%a+)$")
			if code then
				local data = {}
				for key, value in pairs(f.files[code]) do data[key] = value end
				return data
			end
			if raw == "boom" then error("bad json") end
			return raw
		end,
		resolve_locale_path = function(code) return "/loc/" .. code end,
		read_file = function(path)
			local code = path:match("^/loc/(.+)$")
			f.reads[#f.reads + 1] = code
			local content = f.files[code]
			if type(content) == "table" then return "file:" .. code end
			return content
		end,
		log_debug = logger("debug"),
		log_warn = logger("warn"),
		log_error = logger("error"),
	}
	for key, value in pairs(overrides or {}) do opts[key] = value end
	core.init(opts)
	return f
end

--- The logs of one level.
local function logged(f, level)
	local found = {}
	for _, row in ipairs(f.logs) do
		if row[1] == level then found[#found + 1] = row[3] end
	end
	return found
end





-- =======================
-- =======================
-- ======= 1/ Init =======
-- =======================
-- =======================

helpers.describe("locale core: init", function()
	helpers.it("answers nothing before init", function()
		local core = dofile(CORE_PATH)
		core.init("nope")
		core.init(nil)
		core.init(5)
		core.init(false)
		helpers.assert_eq(core.is_initialised(), false)
		helpers.assert_eq(core.get("k"), "")
		helpers.assert_eq(core.has("k"), false)
		helpers.assert_eq(core.all(), {})
		helpers.assert_eq(core.catalogue(), {})
		helpers.assert_eq(core.current_locale(), nil)
		helpers.assert_eq(core.missing("k"), "k")
		core.set_locale("en")
		core.set_display_provider(function() return "x" end)
		helpers.assert_eq(core.current_locale(), nil)
	end)

	helpers.it("stays uninitialised and says which dependency is missing", function()
		local core = dofile(CORE_PATH)
		local seen = {}
		local function log_error(tag, message) seen[#seen + 1] = { tag, message } end
		core.init({ resolve_locale_path = print, log_error = log_error })
		core.init({ json_decode = print, resolve_locale_path = "x", log_error = log_error })
		core.init({ resolve_locale_path = print })
		core.init({ json_decode = print })
		helpers.assert_eq(core.is_initialised(), false)
		helpers.assert_eq(seen, {
			{ "locale", "M.init(): json_decode must be a function." },
			{ "locale", "M.init(): resolve_locale_path must be a function." },
		})
	end)

	helpers.it("ignores a second init, warning when it can", function()
		local f = fixture({ fr = { k = "bonjour" } })
		helpers.assert_eq(f.core.is_initialised(), true)
		helpers.assert_eq(f.core.current_locale(), "fr")
		local warned = {}
		f.core.init({ json_decode = print, resolve_locale_path = print,
			log_warn = function(tag, message) warned[#warned + 1] = { tag, message } end })
		f.core.init({})
		helpers.assert_eq(warned, { { "locale", "M.init() called more than once — ignoring duplicate call." } })
		helpers.assert_eq(f.core.get("k"), "bonjour", "the first dependencies stay")
	end)

end)

helpers.describe("locale core: optional dependencies", function()
	helpers.it("ignores optional dependencies that are no functions", function()
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write("\239\187\191from-disk")
		handle:close()
		local core = dofile(CORE_PATH)
		local received
		core.init({
			json_decode = function(raw) received = raw return { k = "v" } end,
			resolve_locale_path = function(code) return code == "fr" and path or path .. ".absent" end,
			read_file = "no", log_debug = "no", log_warn = "no", log_error = "no",
		})
		local value = core.get("k")
		core.set_locale("de")
		local missing = core.all()
		core.missing("zz")
		os.remove(path)
		helpers.assert_eq(value, "v")
		helpers.assert_eq(received, "from-disk", "the BOM is stripped from a file read from disk")
		helpers.assert_eq(missing, {})
	end)

	helpers.it("ignores an error logger that is no function", function()
		local f = fixture({}, { resolve_locale_path = function() return "" end, log_error = "no" })
		helpers.assert_eq(f.core.all(), {})
	end)

	helpers.it("closes the file it read from disk", function()
		local real_open, closed, opened = io.open, 0, {}
		local core = dofile(CORE_PATH)
		core.init({
			json_decode = function() return { k = "v" } end,
			resolve_locale_path = function() return "/virtual/fr.json" end,
		})
		io.open = function(path)
			opened[#opened + 1] = path
			return { read = function() return "{}" end, close = function() closed = closed + 1 return true end }
		end
		local ok, value = pcall(core.get, "k")
		io.open = real_open
		helpers.assert_true(ok, tostring(value))
		helpers.assert_eq(value, "v")
		helpers.assert_eq(opened, { "/virtual/fr.json" })
		helpers.assert_eq(closed, 1)
	end)

	helpers.it("warns about an unreadable path on disk", function()
		local f = fixture({}, { read_file = false,
			resolve_locale_path = function(code) return "/nonexistent-dir/" .. code end })
		f.core.all()
		helpers.assert_eq(logged(f, "warn"), { "Locale file could not be read: /nonexistent-dir/fr." })
	end)

	-- A folder opens like a file and then gives no content
	helpers.it("warns about a path that opens on disk and cannot be read", function()
		local f = fixture({}, { read_file = false, resolve_locale_path = function() return "/" end })
		helpers.assert_eq(f.core.get("k"), "")
		-- The active locale, then the English fallback of the miss
		helpers.assert_eq(logged(f, "warn"), { "Locale file could not be read: /.", "Locale file could not be read: /." })
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Lookup Chain =======
-- ===============================
-- ===============================

--- A small de / en / fr trio with every kind of hole.
local function files()
	return {
		de = { a = "de-a", empty = "", num = 3 },
		en = { a = "en-a", b = "en-b", empty = "en-empty", num = "en-num", e = "", n2 = 4, n4 = 4, onlyen = "x",
			blank = "" },
		fr = { a = "fr-a", b = "fr-b", c = "fr-c", e = "fr-e", n2 = 5, n3 = 6, n4 = "fr-n4" },
	}
end

--- The trio with German active.
local function german()
	local f = fixture(files())
	f.core.set_locale("de")
	return f
end

helpers.describe("locale core: lookup", function()
	helpers.it("takes the active locale, then en, then fr; an empty or non-text value is missing", function()
		local f = german()
		for key, expected in pairs({ a = "de-a", b = "en-b", c = "fr-c", e = "fr-e", empty = "en-empty",
			num = "en-num", n2 = "", n3 = "", n4 = "fr-n4", gone = "" }) do
			helpers.assert_eq(f.core.get(key), expected, key)
		end
	end)

	helpers.it("decodes the fallbacks only for a miss, and once", function()
		local f = german()
		f.core.get("a")
		helpers.assert_eq(f.reads, { "de" })
		f.core.get("c")
		f.core.get("c")
		f.core.get("a")
		helpers.assert_eq(f.reads, { "de", "en", "fr" })
		helpers.assert_eq(f.core.current_locale(), "de")
	end)

	helpers.it("reads en or fr once when it is the active locale", function()
		for _, code in ipairs({ "en", "fr" }) do
			local f = fixture(files())
			f.core.set_locale(code)
			f.core.get("gone")
			f.core.get("gone")
			table.sort(f.reads)
			helpers.assert_eq(f.reads, { "en", "fr" }, code)
			helpers.assert_eq(f.core.get("a"), code .. "-a")
		end
	end)

end)

helpers.describe("locale core: fallback decoding", function()
	helpers.it("keeps the active en or fr catalogue as its own fallback after a switch", function()
		for _, code in ipairs({ "en", "fr" }) do
			local f = fixture(files())
			f.core.set_locale(code)
			f.core.get("a")
			f.core.set_locale("de")
			helpers.assert_eq(f.core.get("b"), "en-b", code)
			local count = 0
			for _, read in ipairs(f.reads) do
				if read == code then count = count + 1 end
			end
			helpers.assert_eq(count, 1, code .. " is decoded once")
		end
	end)

	helpers.it("does not retry an unreadable en or fr as its own fallback", function()
		for code, expected in pairs({ en = { "en", "en", "fr" }, fr = { "fr", "fr", "en" } }) do
			local f = fixture({})
			f.core.set_locale(code)
			f.core.get("a")
			helpers.assert_eq(f.reads, expected, code)
		end
	end)

	helpers.it("probes a key without decoding the fallbacks", function()
		local f = german()
		helpers.assert_eq(f.core.has("a"), true)
		helpers.assert_eq(f.core.has("b"), false)
		helpers.assert_eq(f.core.has("empty"), false)
		helpers.assert_eq(f.core.has("num"), false)
		helpers.assert_eq(f.reads, { "de" })
	end)

	helpers.it("probes the fallbacks only when the active catalogue failed to load", function()
		local f = fixture(files())
		f.core.set_locale("zz")
		helpers.assert_eq(f.core.has("b"), true)
		helpers.assert_eq(f.core.has("c"), true)
		helpers.assert_eq(f.core.has("e"), true)
		helpers.assert_eq(f.core.has("onlyen"), true)
		helpers.assert_eq(f.core.has("blank"), false)
		helpers.assert_eq(f.core.has("n2"), false)
		helpers.assert_eq(f.core.has("n3"), false)
		helpers.assert_eq(f.core.has("gone"), false)
		local none = fixture({})
		helpers.assert_eq(none.core.has("a"), false)
	end)

end)

helpers.describe("locale core: display, misses and pages", function()
	helpers.it("shows the display provider's text, and the raw one when it fails", function()
		local f = german()
		local calls = {}
		f.core.set_display_provider(function(text, key)
			calls[#calls + 1] = { text, key }
			return "<" .. text .. ">"
		end)
		helpers.assert_eq(f.core.get("a"), "<de-a>")
		helpers.assert_eq(f.core.get("gone"), "")
		helpers.assert_eq(calls, { { "de-a", "a" } })
		f.core.set_display_provider("not a function")
		helpers.assert_eq(f.core.get("a"), "<de-a>")
		f.core.set_display_provider(function() return 7 end)
		helpers.assert_eq(f.core.get("a"), "de-a")
		f.core.set_display_provider(function() error("broken") end)
		helpers.assert_eq(f.core.get("a"), "de-a")
	end)

	helpers.it("warns once per missing key and answers the key", function()
		local f = german()
		helpers.assert_eq(f.core.missing("x.y"), "x.y")
		helpers.assert_eq(f.core.missing("x.y"), "x.y")
		helpers.assert_eq(f.core.missing("x.z"), "x.z")
		helpers.assert_eq(f.logs, {
			{ "warn", "i18n", "No translation for 'x.y' in the active locale, en or fr — the raw key is displayed." },
			{ "warn", "i18n", "No translation for 'x.z' in the active locale, en or fr — the raw key is displayed." },
		})
	end)

	helpers.it("merges fr, then en, then the active locale for a page", function()
		local f = fixture({
			de = { a = "de", empty = "", blank = "", num = 1 },
			en = { a = "en", b = "en", empty = "en", num = "en-num" },
			fr = { a = "fr", b = "fr", c = "fr" },
		})
		f.core.set_locale("de")
		helpers.assert_eq(f.core.catalogue(),
			{ a = "de", b = "en", c = "fr", empty = "en", blank = "", num = "en-num" })
		helpers.assert_eq(f.core.all().empty, "", "all() holds the active locale alone")
		helpers.assert_eq(f.core.all().b, nil)
	end)
end)





-- ========================================
-- ========================================
-- ======= 3/ Loading and Switching =======
-- ========================================
-- ========================================

helpers.describe("locale core: load failures", function()
	helpers.it("reports each failure once per outage, at its severity, and retries", function()
		local cases = {
			{ name = "unreadable", content = nil, level = "warn",
				message = "Locale file could not be read: /loc/fr." },
			{ name = "undecodable", content = "boom", level = "warn", message = "Failed to decode locale 'fr'." },
			{ name = "not a table", content = "plain", level = "warn", message = "Failed to decode locale 'fr'." },
		}
		for _, case in ipairs(cases) do
			local f = fixture({ fr = case.content })
			helpers.assert_eq(f.core.all(), {}, case.name)
			f.core.all()
			helpers.assert_eq(logged(f, case.level), { case.message }, case.name)
			helpers.assert_eq(f.logs[1][2], "locale", case.name)
			helpers.assert_eq(f.reads, { "fr", "fr" }, "a failed load is retried")
			f.core.set_locale("fr")
			f.core.all()
			helpers.assert_eq(logged(f, case.level), { case.message, case.message }, "a new outage after a switch")
			f.files.fr = { k = "back" }
			helpers.assert_eq(f.core.all().k, "back")
		end
	end)

	helpers.it("treats a non-text read and a decoder that raises a table as failures", function()
		for _, answer in ipairs({ 5, false }) do
			local f = fixture({}, { read_file = function() return answer end })
			helpers.assert_eq(f.core.all(), {})
			helpers.assert_eq(logged(f, "warn"), { "Locale file could not be read: /loc/fr." })
			helpers.assert_eq(f.decoded, {})
		end
		local f = fixture({ fr = "x" }, { json_decode = function() error({ k = "not a catalogue" }) end })
		helpers.assert_eq(f.core.all(), {})
		helpers.assert_eq(logged(f, "warn"), { "Failed to decode locale 'fr'." })
	end)

	helpers.it("treats a raising reader as unreadable", function()
		local f = fixture({}, { read_file = function() error("io") end })
		f.core.all()
		helpers.assert_eq(logged(f, "warn"), { "Locale file could not be read: /loc/fr." })
	end)

	helpers.it("reports a path that cannot be resolved as an error", function()
		for _, answer in ipairs({ "", false }) do
			local f = fixture({ fr = { k = "v" } }, { resolve_locale_path = function() return answer end })
			helpers.assert_eq(f.core.all(), {})
			helpers.assert_eq(logged(f, "error"), { "locale_path('fr'): cannot resolve shared path." })
			helpers.assert_eq(f.reads, {})
		end
	end)

	helpers.it("fails a catalogue that names an unknown product", function()
		local f = fixture({ fr = { k = "{@nothing}" } })
		helpers.assert_eq(f.core.all(), {})
		local errors = logged(f, "error")
		helpers.assert_eq(#errors, 1)
		helpers.assert_true(errors[1]:find("Locale 'fr' names an unknown product: ", 1, true) == 1, errors[1])
		helpers.assert_true(errors[1]:find("{@nothing}", 1, true) ~= nil, errors[1])
	end)

	helpers.it("fills the product names of a loaded catalogue and logs its size", function()
		local f = fixture({ fr = { k = "Ouvrir {@app}", n = "x" } })
		helpers.assert_eq(f.core.get("k"), "Ouvrir " .. require("core.text.engine.identifiers").product_names.app)
		helpers.assert_eq(logged(f, "debug"), { "Locale 'fr' loaded (2 key(s))." })
	end)

	helpers.it("strips only a leading BOM from an injected read", function()
		local f = fixture({ fr = "\239\187\191boom" })
		f.core.all()
		helpers.assert_eq(f.decoded[1], "boom")
	end)
end)

helpers.describe("locale core: switching", function()
	helpers.it("reloads the new locale and ignores an invalid code", function()
		local f = fixture({ fr = { k = "fr" }, de = { k = "de" } })
		helpers.assert_eq(f.core.get("k"), "fr")
		f.core.set_locale("")
		f.core.set_locale(3)
		f.core.set_locale(nil)
		helpers.assert_eq(f.core.current_locale(), "fr")
		f.core.set_locale("de")
		helpers.assert_eq(f.core.get("k"), "de")
		f.files.de = { k = "de2" }
		helpers.assert_eq(f.core.get("k"), "de", "cached")
		f.core.set_locale("de")
		helpers.assert_eq(f.core.get("k"), "de2")
	end)

	helpers.it("drops the cached fallback of a locale that was selected", function()
		for _, code in ipairs({ "en", "fr" }) do
			local f = fixture({ de = {}, en = {}, fr = {} })
			f.core.set_locale("de")
			f.files[code] = { k = "old" }
			helpers.assert_eq(f.core.get("k"), "old", code)
			f.core.set_locale(code)
			f.core.set_locale("de")
			f.files[code] = { k = "new" }
			helpers.assert_eq(f.core.get("k"), "new", code)
		end
	end)
end)
