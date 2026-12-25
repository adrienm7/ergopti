--- _shared/tests/lua/i18n/core_cache_mutation_contract.lua

--- ==============================================================================
--- MODULE: Locale Core Cache And Page Contract
--- DESCRIPTION:
--- What is cached and when it is read again, the merged page catalogue, the
--- display provider and missed labels.
--- ==============================================================================

local Fixture = require("tests.lua.i18n.core_fixture")

local with_core = Fixture.with_core
local started = Fixture.started
local standard = Fixture.standard





-- =====================================
-- =====================================
-- ======= 1/ Caching And Switch =======
-- =====================================
-- =====================================

local function read_count_cases(helpers)
	helpers.it("reads each catalogue once however often it is asked", function()
		with_core(function(Core)
			local w = started(Core, standard())
			Core.set_locale("de")
			for _ = 1, 3 do
				Core.get("present")
				Core.get("absent")
				Core.has("present")
				Core.all()
				Core.catalogue()
			end
			helpers.assert_eq(w.reads, { "de", "en", "fr" })
		end)
	end)

	for _, code in ipairs({ "en", "fr" }) do
		helpers.it("does not read " .. code .. " a second time as its own fallback", function()
			with_core(function(Core)
				local w = started(Core, standard())
				Core.set_locale(code)
				Core.get("absent")
				Core.catalogue()
				local seen = {}
				for _, read in ipairs(w.reads) do seen[read] = (seen[read] or 0) + 1 end
				helpers.assert_eq(seen, { en = 1, fr = 1 })
			end)
		end)

		helpers.it("keeps an active " .. code .. " as the fallback after switching away", function()
			with_core(function(Core)
				local w = started(Core, standard())
				Core.set_locale(code)
				helpers.assert_eq(Core.has("present"), true)
				Core.set_locale("de")
				Core.get("absent")
				local count = 0
				for _, read in ipairs(w.reads) do if read == code then count = count + 1 end end
				helpers.assert_eq(count, 1)
			end)
		end)

		helpers.it("reads " .. code .. " again once it is chosen again", function()
			with_core(function(Core)
				local w = started(Core, standard())
				Core.set_locale("de")
				Core.get("absent")
				w.catalogues[code] = { fresh = "new " .. code }
				-- Chosen and left without a lookup in between: the fallback copy
				-- must still be dropped.
				Core.set_locale(code)
				Core.set_locale("de")
				helpers.assert_eq(Core.get("fresh"), "new " .. code)
			end)
		end)
	end

	for _, case in ipairs({ { active = "en", other = "fr" }, { active = "fr", other = "en" } }) do
		helpers.it("asks an unreadable " .. case.active .. " once when it is its own fallback", function()
			with_core(function(Core)
				local catalogues = standard()
				catalogues[case.active] = nil
				local w = started(Core, catalogues)
				Core.set_locale(case.active)
				Core.catalogue()
				helpers.assert_eq(w.reads, { case.active, case.other })
			end)
		end)
	end
end

local function switch_cases(helpers)
	helpers.it("drops the active strings on a switch, and only on a valid one", function()
		with_core(function(Core)
			local w = started(Core, standard())
			helpers.assert_eq(Core.get("present"), "présent")
			Core.set_locale("")
			Core.set_locale(nil)
			Core.set_locale(12)
			helpers.assert_eq(Core.current_locale(), "fr")
			helpers.assert_eq(Core.get("present"), "présent")
			helpers.assert_eq(w.reads, { "fr" })
			Core.set_locale("de")
			helpers.assert_eq(Core.current_locale(), "de")
			helpers.assert_eq(Core.get("present"), "vorhanden")
			w.catalogues.de.present = "neu"
			Core.set_locale("de")
			helpers.assert_eq(Core.get("present"), "neu")
		end)
	end)

	helpers.it("returns the loaded strings themselves from all()", function()
		with_core(function(Core)
			started(Core, standard())
			Core.set_locale("de")
			helpers.assert_eq(Core.all(), { present = "vorhanden", empty_in_de = "" })
			helpers.assert_true(rawequal(Core.all(), Core.all()))
		end)
	end)

	helpers.it("retries an active locale that could not be read", function()
		with_core(function(Core)
			local catalogues = standard()
			local german = catalogues.de
			catalogues.de = nil
			local w = started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.get("present"), "present")
			w.catalogues.de = german
			helpers.assert_eq(Core.get("present"), "vorhanden")
		end)
	end)
end





-- =================================
-- =================================
-- ======= 2/ Page Catalogue =======
-- =================================
-- =================================

local function page_cases(helpers)
	helpers.it("merges active over en over fr, an empty value counting as missing", function()
		with_core(function(Core)
			started(Core, {
				fr = { a = "a-fr", b = "b-fr", c = "c-fr", d = "d-fr", e = "", f = 1, g = "g-fr", star = "★" },
				en = { a = "a-en", b = "b-en", c = "", e = "", g = false, h = "" },
				de = { a = "a-de", b = "", d = 2, i = "" },
			})
			Core.set_locale("de")
			Core.set_display_provider(function() return "shown" end)
			helpers.assert_eq(Core.catalogue(), {
				a = "a-de", b = "b-en", c = "c-fr", d = "d-fr", e = "", g = "g-fr", h = "", i = "", star = "★",
			})
		end)
	end)

	helpers.it("keeps en and fr when the active catalogue cannot be read", function()
		with_core(function(Core)
			started(Core, { fr = { a = "a-fr", b = "b-fr" }, en = { a = "a-en" } })
			Core.set_locale("de")
			helpers.assert_eq(Core.catalogue(), { a = "a-en", b = "b-fr" })
		end)
	end)

	helpers.it("is a detached copy of the loaded strings", function()
		with_core(function(Core)
			started(Core, standard())
			local merged = Core.catalogue()
			merged.present = "changed"
			helpers.assert_eq(Core.get("present"), "présent")
		end)
	end)
end





-- ===================================
-- ===================================
-- ======= 3/ Display Provider =======
-- ===================================
-- ===================================

local function provider_cases(helpers)
	helpers.it("shows each found value through the provider, with its key", function()
		with_core(function(Core)
			started(Core, standard())
			Core.set_locale("de")
			local calls = {}
			Core.set_display_provider(function(text, key)
				calls[#calls + 1] = { text, key }
				return "[" .. text .. "]"
			end)
			helpers.assert_eq(Core.get("present"), "[vorhanden]")
			helpers.assert_eq(Core.get("english_only"), "[english]")
			helpers.assert_eq(Core.get("absent"), "")
			helpers.assert_eq(calls, { { "vorhanden", "present" }, { "english", "english_only" } })
		end)
	end)

	helpers.it("keeps the catalogue text when the provider raises or answers no text", function()
		with_core(function(Core)
			started(Core, standard())
			Core.set_display_provider(function() error("broken provider") end)
			helpers.assert_eq(Core.get("present"), "présent")
			Core.set_display_provider(function() return 42 end)
			helpers.assert_eq(Core.get("present"), "présent")
			Core.set_display_provider(function() return "" end)
			helpers.assert_eq(Core.get("present"), "")
		end)
	end)

	helpers.it("ignores a provider that is not a function", function()
		with_core(function(Core)
			started(Core, standard())
			Core.set_display_provider(function() return "shown" end)
			Core.set_display_provider(nil)
			Core.set_display_provider("text")
			helpers.assert_eq(Core.get("present"), "shown")
		end)
	end)
end





-- ================================
-- ================================
-- ======= 4/ Missed Labels =======
-- ================================
-- ================================

local function missed_cases(helpers)
	helpers.it("warns once per key and always answers the key", function()
		with_core(function(Core)
			local w = started(Core, standard())
			helpers.assert_eq(Core.missing("menu.a"), "menu.a")
			helpers.assert_eq(Core.missing("menu.a"), "menu.a")
			helpers.assert_eq(Core.missing("menu.b"), "menu.b")
			helpers.assert_eq(Core.missing(12), 12)
			local message = "No translation for '%s' in the active locale, en or fr — the raw key is displayed."
			helpers.assert_eq(w.logs, {
				{ "warn", "i18n", message, "menu.a" },
				{ "warn", "i18n", message, "menu.b" },
				{ "warn", "i18n", message, "12" },
			})
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("locale core: what is read, and when again", function()
		read_count_cases(helpers)
		switch_cases(helpers)
	end)

	helpers.describe("locale core: merged page catalogue", function()
		page_cases(helpers)
	end)

	helpers.describe("locale core: display provider", function()
		provider_cases(helpers)
	end)

	helpers.describe("locale core: missed labels", function()
		missed_cases(helpers)
	end)
end
