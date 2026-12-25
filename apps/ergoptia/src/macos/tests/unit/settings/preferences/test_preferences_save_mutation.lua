--- tests/unit/settings/preferences/test_preferences_save_mutation.lua

--- ==============================================================================
--- MODULE: Saving The Preferences
--- DESCRIPTION:
--- The exact bytes a save writes and what it leaves alone in the file. The file holds only what differs from
--- the defaults, in a stable order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

local PATH = Fixture.PATH
local EMPTY, decoded = Fixture.EMPTY, Fixture.decoded

--- A table whose pairs() follows a given order.
local function ordered(values, keys)
	return setmetatable(values, { __pairs = function(self)
		local index = 0
		return function()
			index = index + 1
			if keys[index] ~= nil then return keys[index], self[keys[index]] end
		end
	end })
end

helpers.describe("the file a save writes", function()
	helpers.it("creates the file with the settings that differ from their defaults, in order", function()
		Fixture.with(nil, function(preferences, run)
			local state = {
				llm_enabled = true, keystats_enabled = false, hotstrings = { rolls = true, ["ext:p:b"] = true }, delays = { star = 2 },
				llm_debounce = 0.25, llm_disabled_apps = { "a" }, typed_languages_apps = { ["com.a"] = { "fr" } },
				layout_game_keys_apps = {}, personal_shortcuts = { mine = true }, update_channel = "dev", unknown = 3,
				dynamichotstrings_user_code_enabled = true, script_control_enabled = false,
				script_control_shortcuts = { script_altgr_escape = "none", chords_enabled = "never a slot" },
			}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(run.disk[PATH], table.concat({
				"", "[hotstrings]", "modules = {  }", 'typed_languages_apps = { "com.a" = ["fr"] }', "", "[hotstrings.delays]", "star = 2", "",
				"[hotstrings.dynamic.user_code]", "enabled = true", "", "[hotstrings.groups]", '"ext:p:b" = true', "rolls = true", "",
				"[llm]", "enabled = true", "", "[llm.trigger]", "debounce_ms = 250", 'disabled_apps = ["a"]', "", "[shortcuts]", "keys = {  }", "",
				"[shortcuts.personal]", "mine = true", "", "[shortcuts.script_control]", "chords_enabled = false", 'script_altgr_escape = "none"', "",
				"[updater]", 'channel = "dev"', "",
			}, "\n"))
			helpers.assert_eq(state.script_control_shortcuts, { script_altgr_escape = "none", chords_enabled = "never a slot" },
				"the state is not written to")
		end)
	end)

	helpers.it("orders the settings of one section by name, and loses none of a batch", function()
		local leaves = { "pause_switch_enabled", "emulate_bottom_row", "on_resume", "emulate_home_row", "emulate_number_row",
			"emulate_top_row", "ergopti_alt_gr", "ergopti_base", "number_row_reorder_edges", "on_pause" }
		Fixture.with(nil, function(preferences, run)
			local manifest, expected, view = require("menu.engine.manifest_reader"), {}, {}
			for _, leaf in ipairs(leaves) do
				local value = manifest.default_for("layout." .. leaf)
				if type(value) == "boolean" then value = not value else value = "other" end
				view["layout_" .. leaf] = value
				expected[#expected + 1] = leaf .. " = " .. (value == "other" and '"other"' or tostring(value))
			end
			table.sort(expected)
			helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function() return view end), true)
			helpers.assert_eq(run.disk[PATH], "\n[layout]\n" .. table.concat(expected, "\n") .. "\n")
		end)
	end)

	helpers.it("saves the user's prompt profiles in their stored form", function()
		Fixture.with(nil, function(preferences, run)
			local profiles = { { id = "mine", label = "Mine", raw_prompt = "x" } }
			helpers.assert_eq(preferences.save(PATH, { llm_user_profiles = profiles }, {}, {}), true)
			helpers.assert_eq(decoded(run).llm.user_profiles, require("ai.engine.settings.profile_registry_codec").encode(profiles))
			helpers.assert_eq(preferences.load(PATH).llm_user_profiles, profiles)
		end)
	end)

	helpers.it("removes a setting put back to its default and keeps what it does not own", function()
		local source = "# note\n[llm]\nenabled = true\nfuture = 1\n[other]\nx = 1\n[hotstrings]\nmodules = {  }\n[shortcuts]\nkeys = {  }\n"
		Fixture.with(source, function(preferences, run)
			preferences.load(PATH)
			helpers.assert_eq(preferences.save(PATH, { llm_enabled = false }, {}, {}), true)
			helpers.assert_eq(run.disk[PATH], (source:gsub("enabled = true\n", "")))
		end)
	end)
end)

helpers.describe("settings that share a table in the file", function()
	helpers.it("merges gesture actions, and settings that share one table, whatever the order", function()
		local personal = { "personal_info", "section_states", "gesture_actions", "script_control_enabled", "script_control_shortcuts" }
		local reversed = {}
		for index = #personal, 1, -1 do reversed[#reversed + 1] = personal[index] end
		for _, keys in ipairs({ personal, reversed }) do
			Fixture.with(nil, function(preferences, run)
				local function view()
					return ordered({ personal_info = true, section_states = { rolls = { hc = true } }, gesture_actions = { tap_3 = "script_quit" },
						script_control_enabled = false, script_control_shortcuts = { script_altgr_escape = "none" } }, keys)
				end
				helpers.assert_eq(preferences.save(PATH, {}, {}, {}, view), true)
				helpers.assert_eq(decoded(run), {
					gestures = { tap_3 = "script_quit" }, hotstrings = { modules = { personal_info = true, rolls = { hc = true } } },
					shortcuts = { script_control = { chords_enabled = false, script_altgr_escape = "none" } },
				})
			end)
		end
	end)

	helpers.it("merges the settings of one sub-table, tables and single values, whatever the order", function()
		local keys = { "caps_word_pointer", "caps_word_idle_timeout_seconds", "caps_word_keys", "llm_profile_shortcuts", "llm_num_predictions",
			"llm_nav_modifiers", "llm_arrow_nav_enabled" }
		local reversed = {}
		for index = #keys, 1, -1 do reversed[#reversed + 1] = keys[index] end
		for _, order in ipairs({ keys, reversed }) do
			Fixture.with(nil, function(preferences, run)
				helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
					return ordered({ caps_word_pointer = { gesture = false }, caps_word_keys = { deletion = true }, caps_word_idle_timeout_seconds = 4,
						llm_profile_shortcuts = { basic = { key = "b" } }, llm_num_predictions = 5, llm_nav_modifiers = { "ctrl", "shift" },
						llm_arrow_nav_enabled = true }, order)
				end), true)
				helpers.assert_eq(preferences.load(PATH), { caps_word_pointer = { gesture = false }, caps_word_keys = { deletion = true },
					caps_word_idle_timeout_seconds = 4, llm_profile_shortcuts = { basic = { key = "b" } }, llm_num_predictions = 5,
					llm_nav_modifiers = { "ctrl", "shift" }, llm_arrow_nav_enabled = run.disk[PATH]:find("arrow_nav_enabled", 1, true) and true or nil })
			end)
		end
	end)

	helpers.it("never writes the script-control switch from its slots", function()
		Fixture.with(nil, function(preferences, run)
			helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
				return { script_control_shortcuts = { script_altgr_escape = "none", chords_enabled = false } }
			end), true)
			helpers.assert_eq(decoded(run), { shortcuts = { script_control = { script_altgr_escape = "none" } } })
		end)
	end)

	helpers.it("replaces a model beside other settings without losing one of them", function()
		Fixture.with('[[llm.models.user_models]]\nbackend = "ollama"\nname = "one"\n' .. EMPTY, function(preferences, run)
			preferences.load(PATH)
			helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
				return { llm_user_models = { { backend = "mlx", name = "zero" } }, layout_on_pause = "a", update_channel = "dev" }
			end), true)
			local file = decoded(run)
			helpers.assert_eq({ file.llm, file.layout, file.updater }, { { models = { user_models = { { backend = "mlx", name = "zero" } } } },
				{ on_pause = "a" }, { channel = "dev" } })
		end)
	end)

	helpers.it("ignores tables stored as another shape in the state", function()
		Fixture.with(nil, function(preferences, run)
			helpers.assert_eq(preferences.save(PATH, { hotstrings = 3, delays = "x" }, {}, {}, function(view)
				view.gesture_actions = "none"
				return view
			end), true)
			helpers.assert_eq(run.disk[PATH], EMPTY)
		end)
	end)
end)

helpers.describe("maps, wrap symbols and models in the file", function()
	helpers.it("removes an application map once it is emptied", function()
		Fixture.with('[hotstrings.typed_languages_apps]\n"com.a.b" = ["fr"]\n', function(preferences, run)
			local state = preferences.load(PATH)
			state.typed_languages_apps = {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).hotstrings, { modules = {} })
		end)
	end)

	helpers.it("saves wrap symbols beside the other settings", function()
		Fixture.with(nil, function(preferences, run)
			helpers.assert_eq(preferences.save(PATH, { wrap_symbol_states = { star = false }, custom_wrap_symbols = { { left = "<", right = ">" } } },
				{}, {}), true)
			helpers.assert_eq(decoded(run).shortcuts, { keys = {},
				wrap_symbols = { states = { star = false }, custom = { { left = "<", right = ">" } } } })
			helpers.assert_eq(preferences.load(PATH).custom_wrap_symbols, { { left = "<", right = ">" } })
		end)
	end)

	helpers.it("saves the user's models as records", function()
		Fixture.with('[[llm.models.user_models]]\nbackend = "ollama"\nname = "one"\nfuture = 1\n' .. EMPTY, function(preferences, run)
			local state = preferences.load(PATH)
			helpers.assert_eq(#state.llm_user_models, 1)
			state.llm_user_models[2] = { backend = "mlx", name = "two" }
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).llm.models.user_models,
				{ { backend = "ollama", name = "one", future = 1 }, { backend = "mlx", name = "two" } })
			state = preferences.load(PATH)
			table.remove(state.llm_user_models, 1)
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			state.llm_user_models = { { backend = "mlx", name = "three" } }
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).llm.models.user_models, { { backend = "mlx", name = "three" } })
		end)
	end)

	helpers.it("changes a model in its own lines, save after save, beside other settings", function()
		local record = '[[llm.models.user_models]] # mine\nbackend = "ollama" # local\nname = "%s"\nfuture = 1\n'
		local rest = "[updater]\nchannel = \"%s\"\n[hotstrings]\nmodules = {  }\n[shortcuts]\nkeys = {  }\n"
		Fixture.with(record:format("one") .. rest:format("dev"), function(preferences, run)
			local state = preferences.load(PATH)
			for index, name in ipairs({ "two", "three", "four" }) do
				state.llm_user_models[1].name, state.update_channel = name, "channel" .. index
				helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
				helpers.assert_eq(run.disk[PATH], record:format(name) .. rest:format("channel" .. index))
			end
		end)
	end)

	helpers.it("adds the first model beside other settings", function()
		Fixture.with(EMPTY, function(preferences, run)
			helpers.assert_eq(preferences.save(PATH, { llm_user_models = { { backend = "mlx", name = "one" } }, llm_enabled = true }, {}, {}), true)
			helpers.assert_eq(decoded(run).llm, { enabled = true, models = { user_models = { { backend = "mlx", name = "one" } } } })
		end)
	end)

	helpers.it("restores a removed model with the fields only the file knew", function()
		Fixture.with('[[llm.models.user_models]]\nbackend = "ollama"\nname = "one"\nfuture = 1\n' .. EMPTY, function(preferences, run)
			local state = preferences.load(PATH)
			local models = state.llm_user_models
			state.llm_user_models = {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			state.llm_user_models = models
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).llm.models.user_models, { { backend = "ollama", name = "one", future = 1 } })
		end)
	end)
end)

helpers.describe("saved models, magic key and personal files", function()
	helpers.it("keeps an obsolete model list, and refuses to replace it", function()
		Fixture.with("[llm.models]\nuser_models = 3\n", function(preferences, run)
			local state = preferences.load(PATH)
			helpers.assert_eq(state.llm_user_models, nil)
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(preferences.save(PATH, { llm_user_models = {} }, {}, {}), true, "an empty list claims nothing")
			helpers.assert_eq(decoded(run).llm, { models = { user_models = 3 } })
			local before = run.disk[PATH]
			for _, models in ipairs({ { { backend = "a", name = "b" } }, "text" }) do
				run.lines[1] = nil
				helpers.assert_eq(preferences.save(PATH, { llm_user_models = models }, {}, {}), false)
				helpers.assert_contains(run.lines[#run.lines].text,
					"Obsolete user model list 'llm.models.user_models' requires manual source cleanup before replacement")
			end
			helpers.assert_eq(run.disk[PATH], before)
		end)
	end)

	helpers.it("writes the magic key only when it is not the layout's own", function()
		Fixture.with('[hotstrings]\ntrigger_char = "x"\n', function(preferences, run)
			package.loaded["hotstrings.engine.magic_key_display"] = { layout_default = function() return "ù" end }
			local function save(char)
				helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
					return { trigger_char = char, llm_enabled = true, update_channel = char }
				end), true)
				return { decoded(run).hotstrings.trigger_char, decoded(run).llm, decoded(run).updater }
			end
			helpers.assert_eq(save("★"), { "★", { enabled = true }, { channel = "★" } }, "the manifest default is a choice on this layout")
			helpers.assert_eq(save("ù"), { nil, { enabled = true }, { channel = "ù" } })
		end)
	end)

	helpers.it("saves a personal file's choices only while its source is admitted", function()
		local id = PersonalFiles.describe({ "mine.toml" }).id
		local source = PersonalFiles.describe({ "mine.toml" })
		local owner = "hotstrings.engine.catalogue.personal_hotstrings"
		--- Saves the choices while the file's record is `record`.
		local function saved(record, choice, current)
			local answer
			Fixture.with('[hotstrings.groups]\n"' .. id .. '" = false\n[hotstrings.modules."' .. id .. '"]\n"a.b" = false\nold = false\n', function(preferences, run)
				package.loaded[owner] = { adoption = function(name) return name == id and record or nil end,
					adoption_current = function(selected) return selected == record and current end }
				local committed = preferences.save(PATH, { hotstrings = { [id] = choice, rolls = true } }, {}, {}, function(view)
					-- Only rows the file shows: a row the batch loses is then missed below.
					return { hotstrings = view.hotstrings, section_states = { [id] = { ["a.b"] = choice } }, llm_enabled = true }
				end)
				local hotstrings = decoded(run).hotstrings
				answer = { committed, hotstrings.groups[id], hotstrings.modules[id], hotstrings.groups.rolls, decoded(run).llm, run.lines[1] and run.lines[1].text }
			end)
			return answer
		end
		local kept = { true, false, { ["a.b"] = false, old = false }, true, { enabled = true } }
		helpers.assert_eq(saved(nil, true, true), kept, "an unknown source owns nothing")
		helpers.assert_eq(saved({ admitted = false }, true, true), kept, "a refused source owns nothing")
		local admitted = { admitted = true, owner = id, source = source }
		helpers.assert_eq(saved(admitted, true, false), { true, nil, { old = false }, true, { enabled = true } }, "on is the default of a personal file")
		helpers.assert_eq(saved(admitted, false, false), { true, false, { ["a.b"] = false, old = false }, true, { enabled = true } })
		local legacy = { admitted = true, owner = id, source = source, legacy_name = "personal_ext_mine" }
		helpers.assert_eq(saved(legacy, true, true), { true, true, { ["a.b"] = true, old = false }, true, { enabled = true } },
			"on is written over an older choice of the same file")
		helpers.assert_eq(saved(legacy, false, false), { true, false, { ["a.b"] = false, old = false }, true, { enabled = true } })
		local stale = saved(legacy, true, false)
		helpers.assert_eq({ stale[1], stale[2] }, { false, false })
		helpers.assert_contains(stale[6], "personal legacy source changed before preferences publication")
	end)
end)
