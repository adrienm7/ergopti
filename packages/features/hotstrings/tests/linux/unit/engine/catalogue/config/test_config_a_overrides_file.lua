--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_overrides_file.lua

--- ==============================================================================
--- MODULE: Hotstring Override File Loading Tests (Linux)
--- DESCRIPTION:
--- Reads override files naming retired categories, or one the migration cannot
--- vouch for, and checks what is reported to the user and which catalogue the
--- owner then refuses to publish.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local COMMON = "[hotstrings.groups]\nautocorrection = true\n[hotstrings.modules.autocorrection]\n"

local function common_section()
	local Manifest = require("menu.engine.manifest_reader")
	local Keys = require("settings._generated.keys")
	return assert(Manifest.declared_section_entries(Keys.KEY.HOTSTRINGS_AUTOCORRECTION)[1]).id
end

local RETIRED = "[gone]\ncolor = \"#111111\"\n[rolls]\ncolor = \"#111111\"\n"
	.. "[rolls.old]\ncolor = \"#111111\"\n"

local function categories(w) w.categories = { rolls = { sections = { hc = {} } } } end

helpers.describe("override entries this build no longer loads", function()
	helpers.it("are named once each, with the file that holds them", function()
		World.run(function(w)
			categories(w)
			World.write(w.override_path, RETIRED)
			World.boot(w)
			helpers.assert_eq(World.logged(w, "warn", "'gone' in '" .. w.override_path
				.. "' ignored (no loaded hotstring category has this id)"), 1)
			helpers.assert_eq(World.logged(w, "warn", "'rolls.old' in '" .. w.override_path
				.. "' ignored (no loaded hotstring section has this name)"), 1)
		end)
	end)

	helpers.it("are not judged when a single hotstring file is selected", function()
		World.run(function(w)
			categories(w)
			w.hot = World.put(w, "single.toml", "")
			World.write(w.override_path, RETIRED)
			local _, published = World.boot(w)
			helpers.assert_true(published)
			helpers.assert_eq(World.logged(w, "warn", "Outdated entry"), 0)
		end)
	end)
end)

helpers.describe("common autocorrection needs an acknowledged override file", function()
	local function refused(w, ...)
		local _, published, reason = w.config.load_all(...)
		helpers.assert_eq(published, false)
		helpers.assert_eq(reason, "common-autocorrection-overrides-unadmitted")
	end

	helpers.it("is refused after a second read finds the file unreadable", function()
		World.run(function(w)
			World.write(w.config_path, COMMON .. common_section() .. " = true\n")
			local _, published = World.boot(w)
			helpers.assert_true(published)
			World.write(w.override_path, "[rolls\n= =\n")
			helpers.assert_true(w.config.init(w.engine, w.hot))
			refused(w)
		end)
	end)

	helpers.it("is refused when the folder could not be read at start", function()
		World.run(function(w)
			World.put(w, ".config", "a file where the folder should be")
			helpers.assert_eq(w.config.init(w.engine), false)
			local owner = {}
			helpers.assert_true(w.config.acquire(owner))
			local document = { hotstrings = { groups = { autocorrection = true },
				modules = { autocorrection = { [common_section()] = true } } } }
			helpers.assert_eq(w.config.apply_configuration(owner, document, "", { status = "absent" }), false)
			helpers.assert_eq(World.logged(w, "error", "override migration is unacknowledged"), 1)
		end)
	end)
end)

return helpers
