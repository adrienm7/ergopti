--- tests/unit/core/i18n/test_selection.lua

--- ==============================================================================
--- MODULE: Linux i18n Selection
--- DESCRIPTION:
--- Which language the driver shows: the session's on a first run, the saved one
--- afterwards, among the catalogues the shared folder really holds, in the
--- shared display order, and what a choice writes.
---
--- FEATURES & RATIONALE:
--- 1. Folder, order file, storage, scope owner and backend are doubles, so a
---    case can refuse any of them.
--- 2. The environment is passed in, never read from the session.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.i18n.engine.i18n"

--- A catalogue entry of the locale folder.
--- @param name string
--- @param kind string|nil
--- @return table
local function entry(name, kind) return { name = name, kind = kind or "file" } end

--- Runs one case against a freshly loaded i18n module.
--- @param setup table Fields overriding the default world.
--- @param body function Receives (i18n, world).
local function with_i18n(setup, body)
	local W = {
		entries = { entry("en.json"), entry("fr.json"), entry("de.json") },
		order = '{"order":["fr","en","de"]}', saved = nil, env = { LANG = "de_DE.UTF-8" },
		log = {}, set = {}, edits = {}, retry = true, commit = true, listings = 0,
		strings = { ["menu.title"] = "Titre", empty = "" }, missed = {}, providers = {},
	}
	for key, value in pairs(setup) do W[key] = value end
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "debug" }) do
		logger[level] = function(_, format, ...) W.log[#W.log + 1] = { level, format:format(...) } end
	end
	local backend = {
		set_locale = function(code) W.set[#W.set + 1] = code end,
		current_locale = function() return W.set[#W.set] end,
		all = function() return W.strings end,
		get = function(key) return W.strings[key] end,
		has = function(key) return W.has_answers[key] end,
		missing = function(key) W.missed[#W.missed + 1] = key; return "<" .. key .. ">" end,
		set_display_provider = function(fn) W.providers[#W.providers + 1] = fn end,
	}
	W.has_answers = W.has_answers or {}
	local doubles = {
		["core.i18n.engine.locale"] = backend,
		["core.logger.engine.shim"] = logger,
		["core.fs.engine.paths"] = { shared = function(relative)
			if W.no_locales_dir and relative == "core/i18n/data/locales" then return nil end
			return "/shared/" .. relative
		end },
		["core.fs.engine.native_directory"] = {
			entries = function(path)
				W.listings, W.listed = W.listings + 1, path
				if not W.entries then return nil, "listing refused" end
				return W.entries
			end,
			join = function(base, name) return base .. "/" .. name end,
			target_kind = function(path)
				local target = W.targets[path]
				return target.kind, target.detail, target.code
			end,
		},
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			W.order_path = path
			if not W.order then return nil end
			return {
				read = function(_, format)
					assert(format == "*a", "the order file is read whole")
					if W.order == "raise" then error("read raised") end
					return W.order
				end,
				close = function()
					W.order_closed = true
					if W.close == "raise" then error("close raised") end
					return W.close ~= false
				end,
			}
		end },
		["core.fs.adapters.storage"] = { get = function(key) W.asked = key; return W.saved end },
		["settings.engine.scope.script_scope"] = {
			retry_locale = function() return W.retry end,
			edit_locale = function(code)
				W.edits[#W.edits + 1] = code
				if W.commit then W.saved = code end
				return W.commit
			end,
		},
	}
	local saved, previous = {}, package.loaded[MODULE]
	for name, double in pairs(doubles) do saved[name] = package.loaded[name]; package.loaded[name] = double end
	package.loaded[MODULE] = nil
	local getenv = os.getenv
	os.getenv = function(name) return W.env[name] end
	local ok, err = xpcall(function() body(require(MODULE), W) end, debug.traceback)
	os.getenv = getenv
	package.loaded[MODULE] = previous
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- The messages logged at one level.
--- @param W table
--- @param level string
--- @return table messages
local function logged(W, level)
	local found = {}
	for _, line in ipairs(W.log) do if line[1] == level then found[#found + 1] = line[2] end end
	return found
end





-- =======================================
-- =======================================
-- ======= 1/ The session language =======
-- =======================================
-- =======================================

helpers.describe("linux-i18n-session-language", function()
	helpers.it("LC_ALL wins over LC_MESSAGES over LANG, empty ones skipped, else English", function()
		local available = { "fr", "de", "es", "no", "en" }
		for _, case in ipairs({
			{ { LC_ALL = "fr_FR", LC_MESSAGES = "de_DE", LANG = "es_ES" }, "fr" },
			{ { LC_ALL = "", LC_MESSAGES = "de_DE", LANG = "es_ES" }, "de" },
			{ { LC_MESSAGES = "", LANG = "es_ES.UTF-8" }, "es" },
			{ { LANG = "DE" }, "de" }, { { LANG = "nb_NO" }, "no" }, { { LANG = "nn_NO" }, "no" },
			{ { LANG = "it_IT" }, "en" }, { { LANG = "C.UTF-8" }, "en" }, { {}, "en" }, { { LANG = "_fr" }, "en" },
			{ { LC_ALL = "it_IT", LANG = "fr_FR" }, "en" },
		}) do
			with_i18n({}, function(i18n)
				local code = i18n.detect_system_locale(available, function(name) return case[1][name] end)
				helpers.assert_eq(code, case[2])
			end)
		end
	end)

	helpers.it("without a reader the process environment is asked", function()
		with_i18n({ env = { LANG = "de_DE" } }, function(i18n)
			helpers.assert_eq(i18n.detect_system_locale({ "de" }), "de")
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 2/ Catalogues ===============
-- =====================================
-- =====================================

helpers.describe("linux-i18n-catalogues", function()
	helpers.it("lists only catalogue files of the shared locale folder, in the shared order", function()
		with_i18n({
			entries = { entry("de.json"), entry("zz.json"), entry("aa.json"), entry("en.json"), entry("pt-BR.json"),
				entry("_draft.json"), entry("flags.json"), entry("fr.json.bak"), entry("notes.txt"), entry("es.yaml"),
				entry("sub.json", "directory"), entry("a b.json"), entry("fr.json") },
			order = '{"order":["fr","en","de"]}',
		}, function(i18n, W)
			helpers.assert_eq(i18n.list_locales(), { "fr", "en", "de", "aa", "pt-BR", "zz" })
			helpers.assert_eq(W.listed, "/shared/core/i18n/data/locales")
			helpers.assert_eq(W.order_path, "/shared/core/i18n/data/locale_order.json")
			helpers.assert_eq(W.order_closed, true)
			i18n.list_locales()
			i18n.init()
			helpers.assert_eq(W.listings, 1, "the folder is read once")
		end)
	end)

	helpers.it("an unusable order file leaves the codes alphabetical", function()
		for label, setup in pairs({
			["absent"] = { order = false }, ["read raises"] = { order = "raise" }, ["not text"] = { order = 5 },
			["not JSON"] = { order = "{" }, ["not an object"] = { order = "3" }, ["no order list"] = { order = '{"a":1}' },
			["order is not a list"] = { order = '{"order":"fr"}' }, ["close refused"] = { close = false },
			["close raises"] = { close = "raise" },
		}) do
			with_i18n(setup, function(i18n)
				helpers.assert_eq(i18n.list_locales(), { "de", "en", "fr" }, label)
			end)
		end
	end)

	helpers.it("a link counts when it leads to a file, a dangling one is skipped", function()
		with_i18n({
			entries = { entry("en.json"), entry("it.json", "link"), entry("nl.json", "link"), entry("pl.json", "link") },
			order = false,
			targets = {
				["/shared/core/i18n/data/locales/it.json"] = { kind = "file" },
				["/shared/core/i18n/data/locales/nl.json"] = { code = "ENOENT" },
				["/shared/core/i18n/data/locales/pl.json"] = { kind = "directory" },
			},
		}, function(i18n)
			helpers.assert_eq(i18n.list_locales(), { "en", "it" })
		end)
	end)

	helpers.it("a link that cannot be inspected, a folder that cannot be listed or is empty, all fail loudly", function()
		for label, case in pairs({
			["link"] = { setup = { entries = { entry("en.json"), entry("it.json", "link") },
				targets = { ["/shared/core/i18n/data/locales/it.json"] = { detail = "denied", code = "EACCES" } } },
				says = "denied", logs = 1 },
			["listing"] = { setup = { entries = false }, says = "listing refused", logs = 1 },
			["empty"] = { setup = { entries = { entry("readme.md") } }, says = "no locale files", logs = 0 },
			["no folder"] = { setup = { no_locales_dir = true }, says = "unavailable", logs = 0 },
		}) do
			with_i18n(case.setup, function(i18n, W)
				local ok, err = pcall(i18n.init)
				helpers.assert_eq(ok, false, label)
				helpers.assert_contains(tostring(err), case.says, label)
				helpers.assert_eq(#logged(W, "error"), case.logs, label)
				helpers.assert_eq(#W.set, 0, label)
			end)
		end
	end)
end)




-- =====================================
-- =====================================
-- ======= 3/ Startup choice ===========
-- =====================================
-- =====================================

helpers.describe("linux-i18n-startup", function()
	helpers.it("a saved available locale wins over the session language", function()
		with_i18n({ saved = "en" }, function(i18n, W)
			i18n.init()
			helpers.assert_eq(W.asked, "locale")
			helpers.assert_eq(i18n.get_locale(), "en")
			helpers.assert_eq(W.set, { "en" })
			helpers.assert_eq(#logged(W, "warn"), 0)
		end)
	end)

	helpers.it("nothing usable saved follows the session, silently", function()
		for _, saved in ipairs({ false, "", 7 }) do
			with_i18n({ saved = saved or nil }, function(i18n, W)
				i18n.init()
				helpers.assert_eq(i18n.get_locale(), "de")
				helpers.assert_eq(W.set, { "de" })
				helpers.assert_eq(#logged(W, "warn"), 0, tostring(saved))
			end)
		end
	end)

	helpers.it("an unavailable saved locale is warned about and replaced by the session's", function()
		with_i18n({ saved = "xx" }, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "de")
			helpers.assert_eq(#logged(W, "warn"), 1)
			helpers.assert_contains(logged(W, "warn")[1], "xx")
		end)
	end)

	helpers.it("before init the locale is French", function()
		with_i18n({}, function(i18n) helpers.assert_eq(i18n.get_locale(), "fr") end)
	end)

	helpers.it("a held scope refuses init and every change", function()
		with_i18n({}, function(i18n, W)
			i18n.init()
			local token = { pending = function() return false end }
			assert(i18n.scope_acquire(token))
			helpers.assert_eq(i18n.init(), false)
			helpers.assert_eq(i18n.set_locale_injector(function() end), false)
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(W.listings, 1)
			helpers.assert_eq(#W.edits, 0)
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 4/ Choosing a locale ========
-- =====================================
-- =====================================

helpers.describe("linux-i18n-choice", function()
	helpers.it("an available choice is committed and reported", function()
		with_i18n({}, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.persist_locale("en"), true)
			helpers.assert_eq(W.edits, { "en" })
			helpers.assert_contains(table.concat(logged(W, "info"), "\n"), "Locale set to 'en'")
		end)
	end)

	helpers.it("a refused commit is an error, not a success", function()
		with_i18n({ commit = false }, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(#logged(W, "error"), 1)
			helpers.assert_eq(table.concat(logged(W, "info"), "\n"):find("persisted", 1, true), nil)
		end)
	end)

	helpers.it("an unknown, empty or non-text code writes nothing", function()
		with_i18n({}, function(i18n, W)
			i18n.init()
			for _, code in ipairs({ "xx", "", 3, false }) do
				helpers.assert_eq(i18n.persist_locale(code), false, tostring(code))
				helpers.assert_eq(i18n.set_locale(code), false, tostring(code))
			end
			helpers.assert_eq(#W.edits, 0)
		end)
	end)

	helpers.it("a pending retry that fails blocks the change", function()
		with_i18n({ retry = false }, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.persist_locale("en"), false)
			helpers.assert_eq(i18n.set_locale("en"), false)
			helpers.assert_eq(#W.edits, 0)
		end)
	end)

	helpers.it("the menu setter skips only a locale that is both shown and saved", function()
		with_i18n({ saved = "de" }, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(#W.edits, 0, "shown and saved")
			helpers.assert_eq(i18n.set_locale("en"), true)
			helpers.assert_eq(W.edits, { "en" })
		end)
		with_i18n({}, function(i18n, W)
			i18n.init()
			helpers.assert_eq(i18n.set_locale("de"), true)
			helpers.assert_eq(W.edits, { "de" }, "the shown session language becomes a written choice")
		end)
		-- Saved but not the one shown: a second process wrote it.
		with_i18n({ saved = "de" }, function(i18n, W)
			i18n.init()
			W.saved = "en"
			helpers.assert_eq(i18n.set_locale("en"), true)
			helpers.assert_eq(W.edits, { "en" })
		end)
	end)

	helpers.it("the configuration scope accepts a known code or the neutral empty one", function()
		with_i18n({ saved = "fr" }, function(i18n, W)
			i18n.init()
			local token = { pending = function() return false end }
			assert(i18n.scope_acquire(token))
			local receipt = assert(i18n.scope_capture(token))
			helpers.assert_eq(i18n.scope_apply(token, receipt, "xx"), false)
			helpers.assert_eq(i18n.scope_apply(token, receipt, 4), false)
			helpers.assert_eq(i18n.get_locale(), "fr")
			helpers.assert_eq(i18n.scope_apply(token, receipt, ""), true)
			helpers.assert_eq(i18n.get_locale(), "de", "the neutral value is the session language")
			helpers.assert_eq(W.set[#W.set], "de")
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 5/ Reading labels ===========
-- =====================================
-- =====================================

helpers.describe("linux-i18n-labels", function()
	helpers.it("a missing or empty translation shows the backend's miss answer", function()
		with_i18n({}, function(i18n, W)
			helpers.assert_eq(i18n.get("menu.title"), "Titre")
			helpers.assert_eq(i18n.get("empty"), "<empty>")
			helpers.assert_eq(i18n.get("nope"), "<nope>")
			helpers.assert_eq(W.missed, { "empty", "nope" })
		end)
	end)

	helpers.it("has answers a strict boolean and never reports a miss", function()
		with_i18n({ has_answers = { yes = true, loose = "yes" } }, function(i18n, W)
			helpers.assert_eq(i18n.has("yes"), true)
			helpers.assert_eq(i18n.has("loose"), false)
			helpers.assert_eq(i18n.has("no"), false)
			helpers.assert_eq(#W.missed, 0)
		end)
	end)

	helpers.it("a section header is the shared decoration around the translation", function()
		with_i18n({}, function(i18n)
			local Labels = require("menu.engine.labels")
			helpers.assert_eq(i18n.decorate_section("X"), Labels.decorate_section("X"))
			helpers.assert_contains(i18n.decorate_section("X"), "X")
			helpers.assert_true(i18n.decorate_section("X") ~= "X")
			helpers.assert_eq(i18n.section("menu.title"), Labels.decorate_section("Titre"))
		end)
	end)

	helpers.it("a display provider goes to the backend", function()
		with_i18n({}, function(i18n, W)
			local provider = function() end
			i18n.set_display_provider(provider)
			helpers.assert_true(W.providers[1] == provider)
		end)
	end)

	helpers.it("names each language natively and falls back to the code, reporting a missing table", function()
		with_i18n({}, function(i18n, W)
			local previous = package.loaded["_generated.locale_table"]
			local ok, err = pcall(function()
				package.loaded["_generated.locale_table"] = { { code = "da", name = "Dansk" }, { code = "cs", name = "Čeština" } }
				helpers.assert_eq(i18n.display_name("cs"), "Čeština")
				helpers.assert_eq(i18n.display_name("da"), "Dansk")
				helpers.assert_eq(i18n.display_name("zz"), "zz")
				helpers.assert_eq(#logged(W, "error"), 0)
				package.loaded["_generated.locale_table"] = "not a table"
				helpers.assert_eq(i18n.display_name("da"), "da")
				helpers.assert_eq(#logged(W, "error"), 1)
			end)
			package.loaded["_generated.locale_table"] = previous
			if not ok then error(err, 0) end
		end)
	end)
end)
