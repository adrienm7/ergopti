--- tests/unit/settings/publication/test_preferences_inline_save.lua

--- ==============================================================================
--- MODULE: Saving Into Hand-Written Inline Tables
--- DESCRIPTION:
--- A user may write settings as inline tables. A save or a scoped change edits
--- the owned members there and keeps every neighbour, at any depth and whatever
--- the spelling of the names.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH
local decoded = Fixture.decoded

--- Loads a source, saves a state over it and returns the decoded file.
local function saved(source, state)
	local document
	Fixture.with(source, function(preferences, run)
		preferences.load(PATH)
		helpers.assert_eq(preferences.save(PATH, state, {}, {}), true, table.concat(Fixture.texts(run, "error"), "\n"))
		document = decoded(run)
	end)
	return document
end

--- Applies prepared rows to a source and returns the decoded result.
local function written(source, prepare)
	local document
	Fixture.with(source, function(preferences, run)
		local current = { status = "ok", content = source }
		helpers.assert_eq(preferences.publish_owned(PATH, prepare(preferences, current), current), true,
			table.concat(Fixture.texts(run, "error"), "\n"))
		document = decoded(run)
	end)
	return document
end

helpers.describe("a save over inline tables", function()
	local CASES = {
		{ "llm settings", "llm = { enabled = false, future = 1 }\n", { llm_enabled = true },
			function(document) return { document.llm.enabled, document.llm.future } end, { true, 1 } },
	}
	for _, case in ipairs(CASES) do
		helpers.it("keeps the neighbours of " .. case[1], function()
			helpers.assert_eq(case[4](saved(case[2], case[3])), case[5])
		end)
	end

	-- A member two tables below an inline one: only the preparers can create it.
	local NESTED = {
		{ "a profile shortcut", "[llm]\nprofiles = { future = 1 }\n",
			{ llm_profile_shortcuts = { basic = { key = "b", mods = { "cmd" } } } },
			function(document) return document.llm.profiles end,
			{ shortcuts = { basic = { key = "b", mods = { "cmd" } } }, future = 1 } },
		{ "a CapsWord kind", "[shortcuts]\ncaps_word = { future = 1 }\n", { caps_word_pointer = { left_click = false } },
			function(document) return document.shortcuts.caps_word end, { pointer = { left_click = false }, future = 1 } },
		{ "a hotstring section choice", "[hotstrings]\nmodules = { future = 1 }\n", { section_states = { rolls = { hc = true } } },
			function(document) return document.hotstrings.modules end, { rolls = { hc = true }, future = 1 } },
	}
	for _, case in ipairs(NESTED) do
		helpers.it("creates " .. case[1] .. " inside the user's inline table", function()
			Fixture.with(case[2], function(preferences, run)
				preferences.load(PATH)
				helpers.assert_eq((preferences.save(PATH, {}, {}, {}, function() return case[3] end)), true,
					table.concat(Fixture.texts(run, "error"), "\n"))
				helpers.assert_eq(case[4](decoded(run)), case[5])
			end)
		end)
	end

	-- Inline rows whose names need quoting: the preparer edits them in place.
	local PREPARED = {
		{ "a member of a top-level inline table", 'hotstrings = { trigger_char = "x", future = 1 }\n', "prepare_hotstring_updates",
			{ section = "hotstrings", key = "trigger_char", value = "#" },
			function(document) return { document.hotstrings.trigger_char, document.hotstrings.future } end, { "#", 1 } },
		{ "a name holding a space below an inline table", "[llm]\nprofiles = { future = 1 }\n", "prepare_llm_updates",
			{ section = "llm.profiles.sub", key = "my key", value = "b" },
			function(document) return document.llm.profiles end, { sub = { ["my key"] = "b" }, future = 1 } },
		{ "a top-level inline shortcut table", "shortcuts = { enabled = false, future = 1 }\n", "prepare_shortcut_updates",
			{ section = "shortcuts", key = "enabled", value = true },
			function(document) return { document.shortcuts.enabled, document.shortcuts.future } end, { true, 1 } },
	}
	for _, case in ipairs(PREPARED) do
		helpers.it("edits " .. case[1], function()
			local document = written(case[2], function(preferences, current) return preferences[case[3]](current, { case[4] }) end)
			helpers.assert_eq(case[5](document), case[6])
		end)
	end

	helpers.it("returns the shortcut rows of an absent file as they are", function()
		Fixture.with(nil, function(preferences)
			local rows = { { section = "shortcuts", key = "enabled", value = true } }
			helpers.assert_eq(preferences.prepare_shortcut_updates({ status = "absent" }, rows, preferences.SHORTCUT_CONTAINERS), rows)
		end)
	end)
end)

helpers.describe("a delete aimed below a missing inline member", function()
	-- A default reset of a setting the inline table never held changes nothing:
	-- neither a neighbour of the same name nor an empty table the user wrote.
	-- The new member beside it makes the preparer rewrite the inline table.
	local function reset(source, section, key)
		return written(source, function(preferences, current)
			return preferences.prepare_llm_updates(current, {
				{ section = section, key = key, delete = true },
				{ section = "llm.box.added", key = "y", value = 1 },
			})
		end).llm.box
	end

	helpers.it("leaves a neighbour with the same name alone", function()
		helpers.assert_eq(reset("[llm]\nbox = { enabled = true, debounce_ms = 5 }\n", "llm.box.trigger", "debounce_ms"),
			{ enabled = true, debounce_ms = 5, added = { y = 1 } })
	end)

	helpers.it("leaves the empty table above the missing member", function()
		helpers.assert_eq(reset("[llm]\nbox = { enabled = true, trigger = {} }\n", "llm.box.trigger.sub", "x"),
			{ enabled = true, trigger = {}, added = { y = 1 } })
	end)
end)

helpers.describe("the names a save spells", function()
	helpers.it("keeps a section or category name that starts with a dot as one name", function()
		local document
		Fixture.with(nil, function(preferences, run)
			helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
				return { hotstrings = { [".dot"] = true }, section_states = { rolls = { [".hidden"] = true } } }
			end), true)
			document = decoded(run)
		end)
		helpers.assert_eq({ document.hotstrings.groups, document.hotstrings.modules.rolls },
			{ { [".dot"] = true }, { [".hidden"] = true } })
	end)

	helpers.it("writes nothing for a spaced section of a personal file that is not admitted", function()
		local id = "personal-file:612e746f6d6c"
		Fixture.with(nil, function(preferences, run)
			package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = { adoption = function() return nil end }
			helpers.assert_eq(preferences.save(PATH, {}, {}, {}, function()
				return { section_states = { [id] = { ["my section"] = false } } }
			end), true, table.concat(Fixture.texts(run, "error"), "\n"))
			helpers.assert_eq(run.disk[PATH]:find("my section", 1, true), nil)
		end)
	end)

	helpers.it("writes a magic key of the user's own", function()
		local document = saved(nil, { trigger_char = "#", llm_enabled = true, keystats_enabled = false })
		helpers.assert_eq(document.hotstrings.trigger_char, "#")
	end)

	helpers.it("creates a file holding the user's models", function()
		local model = { backend = "ollama", name = "one" }
		local document = saved(nil, { llm_user_models = { model } })
		helpers.assert_eq(document.llm.models.user_models, { model })
	end)
end)

helpers.describe("the gesture rows a save prepares", function()
	helpers.it("scans the inline tables only while a retired script parameter is kept", function()
		local source = { status = "ok", content = "[gestures]\nmodes = { tap_3 = \"x\" }\n" }
		Fixture.with(source.content, function(preferences)
			local writer = require("core.text.engine.toml_codec.writer")
			local scan, scans = writer.source_inline_scalar_parents, 0
			writer.source_inline_scalar_parents = function(...) scans = scans + 1; return scan(...) end
			local rows = preferences.prepare_gesture_updates(source, { { section = "llm", key = "enabled", value = true } })
			writer.source_inline_scalar_parents = scan
			helpers.assert_eq({ #rows, scans }, { 1, 0 })
		end)
	end)
end)
