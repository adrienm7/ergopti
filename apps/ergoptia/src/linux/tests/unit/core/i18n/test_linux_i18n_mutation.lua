--- tests/unit/core/i18n/test_linux_i18n_mutation.lua

--- ==============================================================================
--- MODULE: Linux i18n Module Tests
--- DESCRIPTION:
--- Exact behaviour of the Linux locale manager: the session language,
--- catalogue discovery and its display order, init and the lookups.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.i18n_mutation_fixture")
local with_i18n, files, of_level, LOCALES_DIR = fixture.with_i18n, fixture.files, fixture.of_level, fixture.LOCALES_DIR
local ORDER_PATH, STORAGE, JSON, TABLE = fixture.ORDER_PATH, fixture.STORAGE, fixture.JSON, fixture.TABLE





-- ===================================
-- ===================================
-- ======= 1/ Session language =======
-- ===================================
-- ===================================

helpers.describe("Linux i18n: session language", function()
	local available = { "de", "en", "fr", "no" }
	local function detect(i18n, values, list)
		return i18n.detect_system_locale(list or available, function(name) return values[name] end)
	end

	helpers.it("reads LC_ALL, then LC_MESSAGES, then LANG, skipping empty and absent ones", function()
		with_i18n(nil, function(i18n)
			helpers.assert_eq(detect(i18n, { LC_ALL = "de_DE", LC_MESSAGES = "fr_FR", LANG = "no_NO" }), "de")
			helpers.assert_eq(detect(i18n, { LC_ALL = "", LC_MESSAGES = "fr_FR", LANG = "de_DE" }), "fr")
			helpers.assert_eq(detect(i18n, { LC_ALL = 3, LC_MESSAGES = "", LANG = "de_DE" }), "de")
			helpers.assert_eq(detect(i18n, { LANG = "fr" }), "fr")
			helpers.assert_eq(detect(i18n, { LC_CTYPE = "de_DE" }), "en")
		end)
	end)

	helpers.it("names the locale the session is set to, whole, or none", function()
		with_i18n(nil, function(i18n)
			local function names(values) return i18n.system_locales(function(name) return values[name] end) end
			helpers.assert_eq(names({ LC_ALL = "", LC_MESSAGES = "pt_BR.UTF-8", LANG = "de_DE" }), { "pt_BR.UTF-8" })
			helpers.assert_eq(names({ LANGUAGE = "fr:en" }), {}, "a list to fall back to is not what the user writes")
		end)
	end)

	helpers.it("keeps the leading letters in lower case, both Norwegian forms reading no", function()
		with_i18n(nil, function(i18n)
			helpers.assert_eq(detect(i18n, { LANG = "DE_de.UTF-8" }), "de")
			helpers.assert_eq(detect(i18n, { LANG = "nb_NO" }), "no")
			helpers.assert_eq(detect(i18n, { LANG = "nn_NO" }), "no")
			helpers.assert_eq(detect(i18n, { LANG = "fr@euro" }), "fr")
			helpers.assert_eq(detect(i18n, { LANG = ".de" }), "en")
			helpers.assert_eq(detect(i18n, { LANG = "xx_de" }), "en")
		end)
	end)

	helpers.it("falls back to the shared system fallback", function()
		with_i18n(nil, function(i18n)
			local locales = require("core.text._generated.identifiers").locales
			local saved = locales.system_fallback
			locales.system_fallback = "zz"
			local none, unknown = detect(i18n, {}), detect(i18n, { LANG = "ja_JP" })
			locales.system_fallback = saved
			helpers.assert_eq({ none, unknown }, { "zz", "zz" })
		end)
	end)

	helpers.it("reads the process environment by default and needs the discovered list", function()
		with_i18n({ env = { LANG = "fr_FR" } }, function(i18n)
			helpers.assert_eq(i18n.detect_system_locale(available), "fr")
			local ok, detail = pcall(i18n.detect_system_locale, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), ": the system locale is matched against the discovered catalogues")
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Discovery and order =======
-- ======================================
-- ======================================

local real_json = require("core.text.engine.json")

--- Catalogue enumeration and its refusals.
local function cases_enumeration()
	helpers.it("keeps only catalogue files, by name and by native kind", function()
		local entries = files("fr.json", "pt-BR.json", "en_GB.json", "flags2.json", "xflags.json",
			"_meta.json", "flags.json", "fr.json.bak", "notes.txt", "a b.json", "frjson", ".json")
		entries[#entries + 1] = { name = "dir.json", kind = "directory" }
		entries[#entries + 1] = { name = "pipe.json", kind = "fifo" }
		for _, name in ipairs({ "good.json", "todir.json", "dangling.json" }) do
			entries[#entries + 1] = { name = name, kind = "link" }
		end
		local targets = {
			[LOCALES_DIR .. "|good.json"] = { "file" },
			[LOCALES_DIR .. "|todir.json"] = { "directory" },
			[LOCALES_DIR .. "|dangling.json"] = { nil, "No such file", "ENOENT" },
		}
		with_i18n({ entries = entries, targets = targets, order = false }, function(i18n, w)
			helpers.assert_eq(i18n.list_locales(), { "en_GB", "flags2", "fr", "good", "pt-BR", "xflags" })
			helpers.assert_eq(w.scanned, LOCALES_DIR)
			helpers.assert_eq(w.opened, ORDER_PATH)
			helpers.assert_eq(of_level(w, "info")[1], "Available locales: en_GB, flags2, fr, good, pt-BR, xflags.")
		end)
	end)

	helpers.it("refuses a link it cannot inspect", function()
		local entries = { { name = "fr.json", kind = "file" }, { name = "de.json", kind = "link" } }
		local targets = { [LOCALES_DIR .. "|de.json"] = { nil, "Permission denied", "EACCES" } }
		with_i18n({ entries = entries, targets = targets }, function(i18n, w)
			local ok, detail = pcall(i18n.init)
			local reason = "Locale path '" .. LOCALES_DIR .. "|de.json' could not be inspected: Permission denied"
			helpers.assert_eq({ ok, detail }, { false, reason })
			helpers.assert_eq(of_level(w, "error"), { reason .. "." })
			helpers.assert_eq(w.set, {})
		end)
	end)

	helpers.it("refuses a directory it cannot enumerate", function()
		with_i18n({ entries = false, entries_error = "I/O error" }, function(i18n, w)
			w.entries = nil
			local ok, detail = pcall(i18n.init)
			local reason = "Locale directory '" .. LOCALES_DIR .. "' could not be enumerated: I/O error"
			helpers.assert_eq({ ok, detail }, { false, reason })
			helpers.assert_eq(of_level(w, "error"), { reason .. "." })
		end)
	end)

	helpers.it("refuses a missing shared directory, and one with no catalogue", function()
		with_i18n({ no_shared = true }, function(i18n)
			local ok, detail = pcall(i18n.init)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), ": i18n: shared locale directory is unavailable")
		end)
		with_i18n({ entries = files("_meta.json") }, function(i18n)
			local ok, detail = pcall(i18n.init)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), ": i18n: no locale files are available in " .. LOCALES_DIR)
		end)
	end)
end

--- The shared display order and its fallbacks.
local function cases_order()
	helpers.it("orders by the shared rank, unlisted codes last and by code", function()
		local entries = files("zz.json", "de.json", "aa.json", "en.json", "fr.json", "mm.json")
		with_i18n({ entries = entries }, function(i18n, w)
			helpers.assert_eq(i18n.list_locales(), { "fr", "en", "de", "aa", "mm", "zz" })
			helpers.assert_eq(w.closed, 1)
		end)
	end)

	local by_code = { "de", "en", "fr" }
	local ranked = '{"order":["fr","en","de"]}'
	for _, case in ipairs({
		{ name = "the order file cannot be opened", setup = { order = false } },
		{ name = "the read raises", setup = { read_raises = true } },
		{ name = "the read answers no text", setup = { order = 12 } },
		{ name = "the close raises", setup = { order = ranked, close_raises = true } },
		{ name = "the close is not acknowledged", setup = { order = ranked, close_answer = false } },
		{ name = "the close answers something else", setup = { order = ranked, close_answer = "yes" } },
		{ name = "the text is not JSON", setup = { order = "{" } },
		{ name = "the document is not a table", setup = { order = "4" } },
		{ name = "the document has no order list", setup = { order = '{"order":"fr"}' } },
	}) do
		helpers.it("orders by code when " .. case.name, function()
			with_i18n(case.setup, function(i18n)
				helpers.assert_eq(i18n.list_locales(), by_code)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "does not load", module = false },
		{ name = "is not a table", module = true },
		{ name = "cannot decode", module = { decode = false } },
	}) do
		helpers.it("orders by code when the JSON decoder " .. case.name, function()
			with_i18n(nil, function(i18n, w)
				package.loaded[JSON] = case.module or nil
				if not case.module then package.preload[JSON] = function() error("no decoder") end end
				helpers.assert_eq(i18n.list_locales(), by_code)
				helpers.assert_eq(w.opened, nil, "the order file is not opened without a decoder")
			end)
		end)
	end

	helpers.it("never decodes what was not read and closed", function()
		for _, setup in ipairs({ { read_raises = true }, { close_answer = false }, { close_raises = true },
			{ order = 12 } }) do
			with_i18n(setup, function(i18n, w)
				local decoded = 0
				package.loaded[JSON] = { decode = function(raw) decoded = decoded + 1; return real_json.decode(raw) end }
				helpers.assert_eq(i18n.list_locales(), by_code)
				helpers.assert_eq(decoded, 0)
				helpers.assert_eq(w.closed, 1, "the stream is closed even after a failed read")
			end)
		end
	end)
end

helpers.describe("Linux i18n: catalogue discovery", function()
	cases_enumeration()
	cases_order()
end)





-- =================================
-- =================================
-- ======= 3/ Initialisation =======
-- =================================
-- =================================

--- The locale chosen by init.
local function cases_initial_locale()
	helpers.it("starts on French before init", function()
		with_i18n(nil, function(i18n, w)
			helpers.assert_eq(i18n.get_locale(), "fr")
			helpers.assert_eq(w.scans, 0)
		end)
	end)

	helpers.it("applies the saved locale, over the session language", function()
		with_i18n({ store = { locale = "de" }, env = { LANG = "en_GB" } }, function(i18n, w)
			helpers.assert_eq(i18n.init(), nil)
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.set, { "de" })
			helpers.assert_eq(w.asked_key, "locale")
			helpers.assert_eq(w.logs, {
				{ "info", "i18n", "Available locales: fr, en, de." },
				{ "info", "i18n", "i18n initialised (locale=de, 3 available)." },
			})
		end)
	end)

	helpers.it("warns about a saved code with no catalogue and follows the session", function()
		with_i18n({ store = { locale = "xx" }, env = { LANG = "de_DE" } }, function(i18n, w)
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.set, { "de" })
			helpers.assert_eq(of_level(w, "warn"),
				{ "Persisted locale 'xx' is unavailable — using the system locale 'de'." })
		end)
	end)

	for _, saved in ipairs({ "nothing", "", 7 }) do
		helpers.it("follows the session silently when the store holds " .. tostring(saved), function()
			local store = {}
			if saved ~= "nothing" then store.locale = saved end
			with_i18n({ store = store, env = { LANG = "de_DE" } }, function(i18n, w)
				i18n.init()
				helpers.assert_eq(i18n.get_locale(), "de")
				helpers.assert_eq(w.set, { "de" })
				helpers.assert_eq(of_level(w, "warn"), {})
			end)
		end)
	end
end

--- Init runs its scan and its adapter once.
local function cases_single_scan()
	helpers.it("follows the session when the storage adapter does not load", function()
		with_i18n({ env = { LANG = "de_DE" } }, function(i18n)
			package.loaded[STORAGE] = nil
			package.preload[STORAGE] = function() error("no storage") end
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "de")
		end)
	end)

	helpers.it("loads the storage adapter once", function()
		with_i18n({ store = { locale = "de" } }, function(i18n)
			i18n.init()
			package.loaded[STORAGE] = { get = function() error("a second adapter") end }
			helpers.assert_eq(i18n.set_locale("de"), true)
		end)
	end)

	helpers.it("scans and applies only once", function()
		with_i18n({ store = { locale = "de" } }, function(i18n, w)
			i18n.init()
			w.store.locale = "en"
			helpers.assert_eq(i18n.init(), nil)
			helpers.assert_eq(i18n.list_locales(), { "fr", "en", "de" })
			helpers.assert_eq(w.scans, 1)
			helpers.assert_eq(w.set, { "de" })
		end)
	end)

	helpers.it("scans once with a single catalogue too", function()
		with_i18n({ entries = files("fr.json"), store = { locale = "fr" } }, function(i18n, w)
			i18n.init()
			i18n.init()
			helpers.assert_eq(w.scans, 1)
			helpers.assert_eq(w.set, { "fr" })
		end)
	end)

	helpers.it("initialises on the first request for the list", function()
		with_i18n({ store = { locale = "de" } }, function(i18n, w)
			helpers.assert_eq(i18n.list_locales(), { "fr", "en", "de" })
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(w.scans, 1)
		end)
	end)
end

helpers.describe("Linux i18n: init", function()
	cases_initial_locale()
	cases_single_scan()
end)





-- ==========================
-- ==========================
-- ======= 4/ Lookups =======
-- ==========================
-- ==========================

helpers.describe("Linux i18n: lookups", function()
	helpers.it("answers the translation, or the backend's miss answer", function()
		with_i18n({ translations = { a = "A", empty = "" } }, function(i18n)
			helpers.assert_eq(i18n.get("a"), "A")
			helpers.assert_eq(i18n.get("empty"), "?empty")
			helpers.assert_eq(i18n.get("none"), "?none")
		end)
	end)

	helpers.it("answers has() with true or false only", function()
		with_i18n({ translations = { yes = true, text = "text" } }, function(i18n)
			helpers.assert_eq(i18n.has("yes"), true)
			helpers.assert_eq(i18n.has("text"), false)
			helpers.assert_eq(i18n.has("none"), false)
		end)
	end)

	helpers.it("decorates section headers from text or from a key", function()
		with_i18n({ translations = { a = "A" } }, function(i18n)
			helpers.assert_eq(i18n.decorate_section("Title"), "<Title>")
			helpers.assert_eq(i18n.section("a"), "<A>")
			helpers.assert_eq(i18n.section("none"), "<?none>")
		end)
	end)

	helpers.it("hands the display provider to the backend", function()
		with_i18n(nil, function(i18n, w)
			local provider = function() end
			i18n.set_display_provider(provider)
			helpers.assert_true(rawequal(w.provider, provider))
		end)
	end)

	helpers.it("names a language from the generated table, else by its code", function()
		with_i18n(nil, function(i18n, w)
			package.loaded[TABLE] = { { code = "aa", name = "Alpha" }, { code = "bb", name = "Beta" } }
			helpers.assert_eq(i18n.display_name("bb"), "Beta")
			helpers.assert_eq(i18n.display_name("aa"), "Alpha")
			helpers.assert_eq(i18n.display_name("cc"), "cc")
			helpers.assert_eq(of_level(w, "error"), {})
		end)
	end)

	for _, case in ipairs({ { name = "does not load", module = false }, { name = "is not a table", module = true } }) do
		helpers.it("reports a generated table that " .. case.name .. " and answers the code", function()
			with_i18n(nil, function(i18n, w)
				package.loaded[TABLE] = case.module or nil
				if not case.module then package.preload[TABLE] = function() error("missing") end end
				helpers.assert_eq(i18n.display_name("fr"), "fr")
				helpers.assert_eq(of_level(w, "error"), {
					"display_name(): _generated/locale_table.lua is missing — language names fall back to raw codes. "
						.. "Run `npm run codegen:locale-tables`.",
				})
			end)
		end)
	end
end)
