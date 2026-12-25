--- tests/unit/core/i18n/test_selection_edges.lua

--- ==============================================================================
--- MODULE: Linux i18n Selection Edges
--- DESCRIPTION:
--- A storage or decoder that cannot be loaded, a single catalogue, what is
--- logged, and what keeps a configuration transaction from starting or applying.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.i18n_world")

local entry, with_i18n, logged = World.entry, World.run, World.logged

local STORAGE = "core.fs.adapters.storage"
local TOKEN = { pending = function() return false end }

--- Runs a case with one module replaced after the world is in place.
--- @param name string
--- @param value any The package.loaded entry.
--- @param body function
local function with_module(name, value, body)
	local previous = package.loaded[name]
	package.loaded[name] = value
	local ok, err = pcall(body)
	package.loaded[name] = previous
	if not ok then error(err, 0) end
end

helpers.describe("linux-i18n-ports", function()
	helpers.it("a storage adapter that cannot load leaves the session language", function()
		with_i18n({ saved = "en" }, function(i18n)
			local preload = package.preload[STORAGE]
			package.preload[STORAGE] = function() error("no storage") end
			local ok, err = pcall(with_module, STORAGE, nil, function()
				i18n.init()
				helpers.assert_eq(i18n.get_locale(), "de")
			end)
			package.preload[STORAGE] = preload
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("the storage adapter is loaded once", function()
		with_i18n({ saved = "de" }, function(i18n, W)
			i18n.init()
			with_module(STORAGE, { get = function() return "en" end }, function()
				helpers.assert_eq(i18n.set_locale("de"), true)
				helpers.assert_eq(#W.edits, 0, "the first adapter still answers")
			end)
		end)
	end)

	helpers.it("a decoder that is no module leaves the codes alphabetical", function()
		with_i18n({}, function(i18n)
			with_module("core.text.engine.json", true, function()
				helpers.assert_eq(i18n.list_locales(), { "de", "en", "fr" })
			end)
		end)
	end)

	helpers.it("a read that raises is never decoded, even if its message is JSON", function()
		with_i18n({}, function(i18n)
			with_module("core.fs.engine.regular_file_reader", nil, function() end)
		end)
		with_i18n({ order = "raise", raises = '{"order":["fr","en","de"]}' }, function(i18n)
			helpers.assert_eq(i18n.list_locales(), { "de", "en", "fr" })
		end)
	end)

	helpers.it("a single catalogue is enough, and it is listed once", function()
		with_i18n({ entries = { entry("de.json") }, order = false }, function(i18n, W)
			i18n.init()
			i18n.init()
			helpers.assert_eq(i18n.list_locales(), { "de" })
			helpers.assert_eq(W.listings, 1)
		end)
	end)

	helpers.it("the failure to list or inspect is raised as it was logged, under the module's tag", function()
		with_i18n({ entries = false }, function(i18n, W)
			local ok, err = pcall(i18n.init)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err:sub(1, 16), "Locale directory")
			helpers.assert_eq(W.log[1][3], "i18n")
		end)
		with_i18n({ entries = { entry("it.json", "link") },
			targets = { ["/shared/core/i18n/data/locales/it.json"] = { code = "EACCES" } } }, function(i18n)
			local _, err = pcall(i18n.init)
			helpers.assert_eq(err:sub(1, 11), "Locale path")
		end)
	end)
end)

helpers.describe("linux-i18n-start-up", function()
	helpers.it("matching the session language needs the list of catalogues", function()
		with_i18n({}, function(i18n)
			local ok, err = pcall(i18n.detect_system_locale, newproxy(true), function() return "fr" end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "catalogues")
		end)
	end)

	helpers.it("start-up logs what it found and what it chose", function()
		with_i18n({}, function(i18n, W)
			i18n.init()
			local info = logged(W, "info")
			helpers.assert_eq(#info, 2)
			helpers.assert_contains(info[1], "fr, en, de")
			helpers.assert_contains(info[2], "locale=de, 3 available")
		end)
	end)
end)

helpers.describe("linux-i18n-refusals", function()
	helpers.it("an unavailable code is warned about, a code that is no code is not", function()
		with_i18n({}, function(i18n, W)
			i18n.init()
			i18n.persist_locale("")
			i18n.persist_locale(3)
			helpers.assert_eq(#logged(W, "warn"), 0)
			i18n.persist_locale("xx")
			i18n.persist_locale("mutated")
			helpers.assert_eq(#logged(W, "warn"), 2)
		end)
	end)

	helpers.it("a blocked owner refuses even the choice already shown and saved", function()
		with_i18n({ saved = "de" }, function(i18n, W)
			i18n.init()
			W.retry = false
			helpers.assert_eq(i18n.set_locale("de"), false)
			W.retry = true
			helpers.assert_nil(i18n.set_locale_injector(function() end))
			assert(i18n.scope_acquire(TOKEN))
			helpers.assert_eq(i18n.set_locale("de"), false)
		end)
	end)
end)

helpers.describe("linux-i18n-transaction", function()
	helpers.it("cannot start before a known locale is published", function()
		with_i18n({}, function(i18n, W)
			W.set[1] = "fr"
			helpers.assert_eq(i18n.scope_acquire(TOKEN), false, "nothing discovered yet")
		end)
		with_i18n({ entries = { entry("de.json") }, order = false, env = { LANG = "fr_FR" } }, function(i18n)
			i18n.init()
			helpers.assert_eq(i18n.get_locale(), "en")
			helpers.assert_eq(i18n.scope_acquire(TOKEN), false, "the fallback has no catalogue here")
		end)
		with_i18n({ entries = { entry("de.json") }, order = false }, function(i18n)
			i18n.init()
			helpers.assert_eq(i18n.scope_acquire(TOKEN), true, "one known catalogue is enough")
		end)
	end)

	helpers.it("still undoes an earlier choice after the menu listed the languages", function()
		with_i18n({ saved = "de" }, function(i18n)
			i18n.init()
			assert(i18n.scope_acquire(TOKEN))
			local receipt = assert(i18n.scope_capture(TOKEN))
			helpers.assert_eq(i18n.scope_apply(TOKEN, receipt, "en"), true)
			helpers.assert_eq(i18n.scope_release(TOKEN), true)
			helpers.assert_eq(i18n.list_locales(), { "fr", "en", "de" })
			assert(i18n.scope_acquire(TOKEN))
			helpers.assert_eq({ i18n.scope_restore(TOKEN, receipt), i18n.get_locale() }, { true, "de" })
		end)
	end)

	helpers.it("does not apply over a replaced translation backend", function()
		for _, name in ipairs({ "core.i18n.engine.locale", "core.i18n.engine.core" }) do
			with_i18n({ saved = "de" }, function(i18n)
				i18n.init()
				with_module("core.i18n.engine.core", {}, function()
					assert(i18n.scope_acquire(TOKEN))
					local receipt = assert(i18n.scope_capture(TOKEN))
					with_module(name, {}, function()
						helpers.assert_eq(i18n.scope_apply(TOKEN, receipt, "en"), false, name)
					end)
					helpers.assert_eq(i18n.get_locale(), "de")
				end)
			end)
		end
	end)
end)
