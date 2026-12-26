--- tests/unit/settings/publication/test_preferences_publication_guards.lua

--- ==============================================================================
--- MODULE: What A Save Refuses Or Survives
--- DESCRIPTION:
--- A file that changed under the driver, a cleanup that removed whole tables,
--- shortcut slots withdrawn during a write and a host without a clock each leave
--- the user's data intact.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH
local decoded = Fixture.decoded
local NAMESPACE = "keyboard.engine.layers.script_chord_catalogue"

--- The error lines of a run as one text.
local function errors(run)
	return table.concat(Fixture.texts(run, "error"), "\n")
end

helpers.describe("a file deleted behind the driver", function()
	helpers.it("refuses the stale save once, then writes a new file", function()
		Fixture.with("[llm]\nenabled = true\n", function(preferences, run)
			preferences.load(PATH)
			run.disk[PATH] = nil
			helpers.assert_eq((preferences.save(PATH, { llm_enabled = true }, {}, {})), false)
			helpers.assert_contains(table.concat(Fixture.texts(run, "warn"), "\n"), "Preferences changed externally")
			helpers.assert_eq((preferences.save(PATH, { llm_enabled = true }, {}, {})), true, errors(run))
			helpers.assert_eq(decoded(run).llm.enabled, true)
		end)
	end)
end)

helpers.describe("a save after a cleanup", function()
	local LOADED = '[hotstrings.delays]\nretired_delay = 1\nstar = 2\n'
	-- What the file may hold once the cleanup, or a later one, has been through.
	local CASES = {
		{ "the whole section gone", "[llm]\nenabled = true\n" },
		{ "a scalar where the table was", "[hotstrings]\ndelays = 3\n" },
		{ "a list where the table was", "[hotstrings]\ndelays = [1]\n" },
	}
	for _, case in ipairs(CASES) do
		helpers.it("still resets the table, with " .. case[1], function()
			Fixture.with(LOADED, function(preferences, run)
				package.loaded["hotstrings.engine.expander"] = { DELAYS_DEFAULT = { star = 1 } }
				preferences.load(PATH)
				helpers.assert_eq(Fixture.outdated(run)["hotstrings.delays.retired_delay"] ~= nil, true)
				run.disk[PATH] = case[2]
				helpers.assert_eq(preferences.adopt_cleanup(PATH, LOADED, case[2]), true)
				helpers.assert_eq((preferences.save(PATH, { delays = {} }, {}, {})), true, errors(run))
			end)
		end)
	end
end)

helpers.describe("the shortcut slots judged again at the write", function()
	local PARAMETERS = { gestures = { get_all_action_parameters = function() return { script__reload__open_url = "x" } end } }

	--- Saves while the published catalogue changes just before the write.
	local function refused(later)
		local text
		Fixture.with(nil, function(preferences, run)
			local slot = { value = { prefix = "script__", slots = { reload = true } } }
			local owner = { published_binding_catalogue = function() return slot.value end }
			package.loaded[NAMESPACE] = owner
			require("settings.engine.publication.binding_publication").register("script", NAMESPACE, owner,
				owner.published_binding_catalogue)
			run.before_admission = function() slot.value = later end
			local called, committed = pcall(preferences.save, PATH, {}, {}, PARAMETERS)
			helpers.assert_eq({ called, committed, run.admissions, #run.writes }, { true, false, 1, 0 })
			text = errors(run)
		end)
		return text
	end

	helpers.it("refuses a withdrawn catalogue as a refused admission, not as a crash", function()
		helpers.assert_contains(refused(nil), "publication admission refused")
	end)

	helpers.it("refuses a catalogue of another domain that names the same slots", function()
		helpers.assert_contains(refused({ prefix = "other__", slots = { reload = true } }), "invalid published script catalogue")
	end)
end)

helpers.describe("a host without a monotonic clock", function()
	helpers.it("saves all the same", function()
		for _, timer in ipairs({ false, {}, { absoluteTime = true }, { absoluteTime = function() error("no clock") end } }) do
			Fixture.with(nil, function(preferences, run)
				helpers.assert_eq((preferences.save(PATH, { llm_enabled = true }, {}, {})), true, errors(run))
			end, function(run) run.hs = { timer = timer } end)
		end
	end)
end)
