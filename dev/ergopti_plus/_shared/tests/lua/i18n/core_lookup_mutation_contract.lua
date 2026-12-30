--- _shared/tests/lua/i18n/core_lookup_mutation_contract.lua

--- ==============================================================================
--- MODULE: Locale Core Lookup Contract
--- DESCRIPTION:
--- Initialisation refusals and the active, en, fr fallback chain of the shared
--- locale core.
--- ==============================================================================

local Fixture = require("tests.lua.i18n.core_fixture")

local with_core = Fixture.with_core
local world = Fixture.world
local started = Fixture.started
local standard = Fixture.standard





-- =================================
-- =================================
-- ======= 1/ Initialisation =======
-- =================================
-- =================================

local function init_cases(helpers)
	helpers.it("answers neutral values and runs no port before init", function()
		with_core(function(Core)
			helpers.assert_eq(Core.is_initialised(), false)
			helpers.assert_eq(Core.has("present"), false)
			helpers.assert_eq(Core.get("present"), "")
			helpers.assert_eq(Core.missing("present"), "present")
			helpers.assert_eq(Core.current_locale(), nil)
			Core.set_display_provider(function() return "shown" end)
			Core.set_locale("de")
			helpers.assert_eq(Core.all(), {})
			helpers.assert_eq(Core.catalogue(), {})
			local w = started(Core, standard())
			helpers.assert_eq(Core.current_locale(), "fr", "a choice made before init is not kept")
			helpers.assert_eq(Core.get("present"), "présent", "a provider set before init is not kept")
			helpers.assert_eq(w.reads, { "fr" })
		end)
	end)

	helpers.it("ignores options that are not a table", function()
		with_core(function(Core)
			Core.init(nil)
			Core.init("fr")
			Core.init(7)
			helpers.assert_eq(Core.is_initialised(), false)
		end)
	end)

	for _, port in ipairs({ "json_decode", "resolve_locale_path", "read_file" }) do
		helpers.it("stays uninitialised without a " .. port .. " function and says which", function()
			with_core(function(Core)
				local w = world(standard())
				w.opts[port] = "not a function"
				Core.init(w.opts)
				helpers.assert_eq(Core.is_initialised(), false)
				helpers.assert_eq(w.logs, { { "error", "locale", "M.init(): " .. port .. " must be a function." } })
				w.opts.log_error = nil
				Core.init(w.opts)
				helpers.assert_eq(Core.is_initialised(), false)
			end)
		end)
	end

	helpers.it("keeps the first ports and warns about a second init", function()
		with_core(function(Core)
			local first = started(Core, standard())
			local second = world({ fr = { present = "autre" } })
			Core.init(second.opts)
			helpers.assert_eq(second.logs, { { "warn", "locale", "M.init() called more than once — ignoring duplicate call." } })
			helpers.assert_eq(Core.get("present"), "présent")
			helpers.assert_eq(#second.reads, 0)
			helpers.assert_eq(first.reads, { "fr" })
			second.opts.log_warn = nil
			Core.init(second.opts)
			helpers.assert_eq(Core.get("present"), "présent")
		end)
	end)

	helpers.it("works without any logger, through every report", function()
		with_core(function(Core)
			local w = world({ fr = { present = "présent" } })
			w.opts.log_debug, w.opts.log_warn, w.opts.log_error = nil, "text", 3
			Core.init(w.opts)
			helpers.assert_eq(Core.get("present"), "présent")
			helpers.assert_eq(Core.get("absent"), "")
			helpers.assert_eq(Core.missing("absent"), "absent")
		end)
		with_core(function(Core)
			Core.init({
				json_decode = function() return {} end,
				resolve_locale_path = function() return "" end,
				read_file = function() return nil end,
			})
			helpers.assert_eq(Core.get("absent"), "")
			helpers.assert_eq(Core.is_initialised(), true)
		end)
	end)
end





-- =================================
-- =================================
-- ======= 2/ Fallback Chain =======
-- =================================
-- =================================

local function lookup_cases(helpers)
	helpers.it("answers the active locale, then en, then fr, else nothing", function()
		with_core(function(Core)
			local catalogues = standard()
			catalogues.de.number = 4
			catalogues.en.number = "four"
			catalogues.de.number_everywhere = 4
			catalogues.en.number_everywhere = 5
			catalogues.fr.number_everywhere = 6
			catalogues.fr.blank_then_fr = "du français"
			catalogues.en.blank_then_fr = ""
			catalogues.en.blank_everywhere = ""
			catalogues.de.blank_and_absent = ""
			catalogues.en.blank_and_absent = ""
			catalogues.de.blank_active = ""
			catalogues.en.blank_active = "from en"
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.get("present"), "vorhanden")
			helpers.assert_eq(Core.get("english_only"), "english")
			helpers.assert_eq(Core.get("french_only"), "seulement", "an empty en value falls through to fr")
			helpers.assert_eq(Core.get("empty_in_de"), "vide-fr")
			helpers.assert_eq(Core.get("blank_active"), "from en")
			helpers.assert_eq(Core.get("number"), "four", "a value that is not text is missing")
			helpers.assert_eq(Core.get("number_everywhere"), "")
			helpers.assert_eq(Core.get("blank_then_fr"), "du français")
			helpers.assert_eq(Core.get("blank_everywhere"), "")
			helpers.assert_eq(Core.get("blank_and_absent"), "")
			helpers.assert_eq(Core.get("absent"), "")
		end)
	end)

	helpers.it("still answers from en when fr cannot be read, and from fr when en cannot", function()
		with_core(function(Core)
			local catalogues = standard()
			catalogues.fr = nil
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.get("english_only"), "english")
			helpers.assert_eq(Core.get("french_only"), "")
			helpers.assert_eq(Core.get("absent"), "")
		end)
		with_core(function(Core)
			local catalogues = standard()
			catalogues.en = nil
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.get("french_only"), "seulement")
			helpers.assert_eq(Core.get("english_only"), "")
		end)
		with_core(function(Core)
			started(Core, {})
			helpers.assert_eq(Core.get("present"), "")
			helpers.assert_eq(Core.all(), {})
		end)
	end)
end

local function has_cases(helpers)
	helpers.it("has() answers from the active catalogue alone while it is loaded", function()
		with_core(function(Core)
			local catalogues = standard()
			catalogues.de.number = 4
			catalogues.en.number = "four"
			local w = started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.has("present"), true)
			helpers.assert_eq(Core.has("empty_in_de"), false)
			helpers.assert_eq(Core.has("number"), false)
			helpers.assert_eq(Core.has("english_only"), false)
			helpers.assert_eq(w.reads, { "de" })
		end)
	end)

	helpers.it("has() answers from en or fr when the active catalogue failed to load", function()
		with_core(function(Core)
			local catalogues = standard()
			catalogues.de = nil
			catalogues.en.number = 4
			catalogues.en.both_blank = ""
			catalogues.fr.both_blank = ""
			catalogues.fr.blank_in_en = "oui"
			catalogues.en.blank_in_en = ""
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.has("english_only"), true)
			helpers.assert_eq(Core.has("empty_in_de"), true, "a key only fr holds")
			helpers.assert_eq(Core.has("blank_in_en"), true)
			helpers.assert_eq(Core.has("number"), false)
			helpers.assert_eq(Core.has("both_blank"), false)
			helpers.assert_eq(Core.has("absent"), false)
		end)
	end)

	helpers.it("has() reads fr when en is unreadable too, and nothing when neither reads", function()
		with_core(function(Core)
			local catalogues = standard()
			catalogues.de, catalogues.en = nil, nil
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.has("french_only"), true)
			helpers.assert_eq(Core.has("english_only"), false)
		end)
		with_core(function(Core)
			local catalogues = standard()
			catalogues.de, catalogues.fr = nil, nil
			started(Core, catalogues)
			Core.set_locale("de")
			helpers.assert_eq(Core.has("english_only"), true)
			helpers.assert_eq(Core.has("french_only"), false)
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("locale core: before and during init", function()
		init_cases(helpers)
	end)

	helpers.describe("locale core: lookups", function()
		lookup_cases(helpers)
		has_cases(helpers)
	end)
end
