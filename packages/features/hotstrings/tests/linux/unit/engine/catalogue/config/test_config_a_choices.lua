--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_choices.lua

--- ==============================================================================
--- MODULE: Hotstring Choice Reading Tests (Linux)
--- DESCRIPTION:
--- Reads hand-written, retired and unreadable config.toml choices through the
--- owner and checks which category and section choices it keeps, which entries
--- it names for cleanup and when it publishes nothing at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local function reported(w, path, detail)
	return World.logged(w, "warn", "'" .. path .. "' ignored (" .. detail .. ")")
end

--- Boots a world whose config.toml holds `source`.
local function booted(source, body, prepare)
	World.run(function(w)
		World.write(w.config_path, source)
		World.boot(w)
		body(w, w.config.configuration_snapshot().choices)
	end, prepare)
end

helpers.describe("hotstring choices: entries of the wrong shape", function()
	helpers.it("names a scalar [hotstrings] and keeps no choice", function()
		booted("hotstrings = 3\n", function(w, choices)
			helpers.assert_eq(reported(w, "hotstrings", "[hotstrings] is not a table"), 1)
			helpers.assert_eq(next(choices.groups), nil)
		end)
	end)

	helpers.it("names a scalar groups table and keeps the section choices", function()
		booted("[hotstrings]\ngroups = 3\n[hotstrings.modules.rolls]\nhc = true\n", function(w, choices)
			helpers.assert_eq(reported(w, "hotstrings.groups", "category choices are not a table"), 1)
			helpers.assert_eq(choices.modules.rolls.hc, true)
		end)
	end)

	helpers.it("names a scalar modules table and keeps the category choices", function()
		booted("[hotstrings]\nmodules = \"all\"\n[hotstrings.groups]\nrolls = true\n", function(w, choices)
			helpers.assert_eq(reported(w, "hotstrings.modules", "section choices are not a table"), 1)
			helpers.assert_eq(choices.groups.rolls, true)
			helpers.assert_eq(next(choices.modules), nil)
		end)
	end)

	helpers.it("drops a category choice that is unnamed or not a boolean", function()
		booted("[hotstrings.groups]\n\"\" = true\nrolls = \"yes\"\nsfb = true\n", function(w, choices)
			helpers.assert_nil(choices.groups[""])
			helpers.assert_nil(choices.groups.rolls)
			helpers.assert_eq(choices.groups.sfb, true)
			helpers.assert_eq(reported(w, "hotstrings.groups.rolls", "a category choice takes true or false"), 1)
			helpers.assert_eq(World.logged(w, "warn", "(a category choice takes true or false)"), 2)
		end)
	end)

	helpers.it("drops a section table that is unnamed or a scalar", function()
		booted("[hotstrings.modules]\nrolls = \"yes\"\n\"\" = { hc = true }\n", function(w, choices)
			helpers.assert_eq(next(choices.modules), nil)
			helpers.assert_eq(reported(w, "hotstrings.modules.rolls", "section choices are not a table"), 1)
			helpers.assert_eq(World.logged(w, "warn", "(section choices are not a table)"), 2)
		end)
	end)

	helpers.it("drops a section choice that is unnamed or not a boolean", function()
		booted("[hotstrings.modules.rolls]\n\"\" = true\nhc = 3\nsx = false\n", function(w, choices)
			helpers.assert_nil(choices.modules.rolls[""])
			helpers.assert_nil(choices.modules.rolls.hc)
			helpers.assert_eq(choices.modules.rolls.sx, false)
			helpers.assert_eq(reported(w, "hotstrings.modules.rolls.hc", "a section choice takes true or false"), 1)
			helpers.assert_eq(World.logged(w, "warn", "(a section choice takes true or false)"), 2)
		end)
	end)

	helpers.it("refuses a decoded configuration that is not a table", function()
		World.run(function(w)
			World.boot(w)
			local owner = {}
			helpers.assert_true(w.config.acquire(owner))
			helpers.assert_eq(w.config.apply_configuration(owner, "text", "", { status = "absent" }), false)
			helpers.assert_eq(World.logged(w, "error", "hotstring configuration must be a table"), 1)
		end)
	end)
end)

helpers.describe("hotstring choices: an unreadable configuration publishes nothing", function()
	local function refused(prepare_file, fragment)
		World.run(function(w)
			prepare_file(w)
			helpers.assert_eq(w.config.init(w.engine, w.hot), false)
			helpers.assert_nil(w.config.configuration_snapshot())
			helpers.assert_eq(World.logged(w, "error", fragment), 1)
		end)
	end

	helpers.it("names a configuration that cannot be read", function()
		refused(function(w) World.put(w, "config.toml/inside", "x") end, "hotstring configuration is unreadable: ")
	end)

	helpers.it("names a configuration that is not TOML", function()
		refused(function(w) World.write(w.config_path, "[hotstrings\n= =\n") end,
			"hotstring configuration is malformed")
	end)

	helpers.it("reads an absent configuration as no choice", function()
		World.run(function(w)
			helpers.assert_true(w.config.init(w.engine, w.hot))
			helpers.assert_eq(next(w.config.configuration_snapshot().choices.groups), nil)
		end)
	end)
end)

helpers.describe("hotstring choices: retired entries", function()
	local SOURCE = "[hotstrings.groups]\nrolls = true\ngone = true\n"
		.. "[hotstrings.modules.rolls]\nhc = true\nold = true\n"

	local function category(path)
		return function(w)
			w.categories = { rolls = { path = path and path(w), sections = { hc = {} } } }
		end
	end

	helpers.it("names a category and a section this build no longer ships", function()
		booted(SOURCE, function(w)
			helpers.assert_eq(reported(w, "hotstrings.groups.gone", "no loaded hotstring category has this id"), 1)
			helpers.assert_eq(reported(w, "hotstrings.modules.rolls.old", "no loaded hotstring section has this name"), 1)
			helpers.assert_eq(World.logged(w, "warn", "hotstrings.groups.rolls"), 0)
		end, category())
	end)

	helpers.it("keeps a section the user's own copy of a category lacks", function()
		booted(SOURCE, function(w)
			helpers.assert_eq(World.logged(w, "warn", "hotstrings.modules.rolls.old"), 0)
		end, category(function(w) return w.hot .. "/rolls.toml" end))
	end)

	helpers.it("judges a category read from a folder beside the user's", function()
		booted(SOURCE, function(w)
			helpers.assert_eq(World.logged(w, "warn", "hotstrings.modules.rolls.old"), 1)
		end, category(function(w) return w.hot .. "-other/rolls.toml" end))
	end)

	helpers.it("judges the shipped sections when no personal folder exists", function()
		World.run(function(w)
			World.write(w.config_path, SOURCE)
			w.categories = { rolls = { path = "/shipped/rolls.toml", sections = { hc = {} } } }
			helpers.assert_true(w.config.init(w.engine))
			local _, published = w.config.load_all()
			helpers.assert_true(published)
			helpers.assert_eq(World.logged(w, "warn", "hotstrings.modules.rolls.old"), 1)
		end)
	end)
end)

helpers.describe("hotstring choices: identities a key path cannot name", function()
	helpers.it("refuses a dotted or empty category whatever the file says", function()
		booted("[hotstrings.groups]\n\"a.b\" = true\n\".c\" = true\nmutated = true\n", function(w)
			helpers.assert_eq(w.config.is_group_enabled("a.b"), false)
			helpers.assert_eq(w.config.is_group_enabled(".c"), false)
			helpers.assert_eq(w.config.is_group_enabled(""), false)
			helpers.assert_eq(w.config.is_group_enabled("mutated"), true)
		end)
	end)

	helpers.it("refuses a dotted section whatever the file says", function()
		booted("[hotstrings.modules.rolls]\n\"a.b\" = true\nhc = true\n", function(w)
			helpers.assert_eq(w.config.is_section_checked("rolls", "hc"), true)
			helpers.assert_eq(w.config.is_section_checked("rolls", "a.b"), false)
			helpers.assert_eq(w.config.is_section_checked("rolls", ""), false)
		end)
	end)
end)

return helpers
