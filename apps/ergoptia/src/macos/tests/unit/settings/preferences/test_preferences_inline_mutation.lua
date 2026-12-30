--- tests/unit/settings/preferences/test_preferences_inline_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Written Into Inline Tables
--- DESCRIPTION:
--- A config.toml edited by hand may hold a whole group on one line
--- (`modes = { … }`). A change to one of its settings must rewrite that line and
--- keep everything beside it, and must refuse rather than overwrite a value this
--- build cannot own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")
local RETIRED = require("settings.engine.publication.binding_identity").RETIRED_SCRIPT

--- A classified source holding bytes.
local function source(content) return { status = "ok", content = content } end

--- The rows without the writer's opaque receipt, ordered by path.
local function plain(rows)
	local out = {}
	for index, row in ipairs(rows) do
		out[index] = { section = row.section, key = row.key, value = row.value, delete = row.delete }
	end
	table.sort(out, function(left, right) return left.section .. "." .. left.key < right.section .. "." .. right.key end)
	return out
end

--- Prepares rows with one of the owner's preparers.
local function prepared(name, content, rows, ...)
	local result
	local arguments = table.pack(...)
	Fixture.with(nil, function(preferences)
		result = plain(preferences[name](source(content), rows, table.unpack(arguments, 1, arguments.n)))
	end)
	return result
end

--- Asserts that preparing raises a message holding a fragment.
local function refused(name, content, rows, fragment)
	Fixture.with(nil, function(preferences)
		Fixture.raises(function() preferences[name](source(content), rows) end, fragment)
	end)
end

helpers.describe("gesture tables on one line", function()
	local function gestures(content, rows) return prepared("prepare_gesture_updates", content, rows) end

	helpers.it("changes one entry and keeps the others", function()
		helpers.assert_eq(gestures('[gestures]\nmodes = { a = "x1", future = 1 }\nsensitivities = { a = 3 }\n', {
			{ section = "gestures.modes", key = "b", value = "incremental" }, { section = "gestures.modes", key = "a", delete = true },
			{ section = "gestures.sensitivities", key = "b", value = 4 }, { section = "gestures", key = "tap_3", value = "none" },
		}), {
			{ section = "gestures", key = "modes", value = { b = "incremental", future = 1 } },
			{ section = "gestures", key = "sensitivities", value = { a = 3, b = 4 } },
			{ section = "gestures", key = "tap_3", value = "none" },
		})
	end)

	helpers.it("finds the line below a quoted header", function()
		helpers.assert_eq(gestures('["gestures"]\nmodes = { b = 1 }\n', { { section = "gestures.modes", key = "a", value = "x1" } }),
			{ { section = "gestures", key = "modes", value = { a = "x1", b = 1 } } })
	end)

	helpers.it("deletes the line with its last entry", function()
		helpers.assert_eq(gestures('[gestures]\naction_parameters = { a = "x" }\n', {
			{ section = "gestures.action_parameters", key = "a", delete = true } }),
			{ { section = "gestures", key = "action_parameters", delete = true } })
	end)

	helpers.it("passes rows through when the group has its own header or is absent", function()
		local row = { section = "gestures.modes", key = "a", value = "x1" }
		helpers.assert_eq(gestures('[gestures.modes]\nb = "x1"\n', { row }), { row })
		helpers.assert_eq(gestures("[other]\nmodes = { b = 1 }\n", { row }), { row })
		Fixture.with(nil, function(preferences)
			local rows = preferences.prepare_gesture_updates({ status = "absent" }, { row })
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rawequal(rows[1], row), true, "the row object keeps its receipts")
		end)
	end)

	helpers.it("never replaces a whole group by an empty one", function()
		for _, key in ipairs({ "action_parameters", "modes", "sensitivities" }) do
			helpers.assert_eq(gestures("", { { section = "gestures", key = key, value = {} } }), {})
			local filled = { section = "gestures", key = key, value = { a = 1 } }
			helpers.assert_eq(gestures("", { filled }), { filled })
		end
		for _, row in ipairs({ { section = "gestures", key = "other", value = {} }, { section = "llm", key = "modes", value = {} },
			{ section = "gestures", key = "modes", delete = true } }) do
			helpers.assert_eq(gestures("", { row }), { row })
		end
	end)

	helpers.it("copies the values it writes", function()
		Fixture.with(nil, function(preferences)
			local value = { nested = { 1 } }
			local rows = preferences.prepare_gesture_updates(source("[gestures]\nmodes = { a = 1 }\n"),
				{ { section = "gestures.modes", key = "b", value = value } })
			value.nested[1] = 2
			helpers.assert_eq(rows[1].value, { a = 1, b = { nested = { 1 } } })
		end)
	end)

	helpers.it("refuses a group stored as a single value, and a source it cannot scan", function()
		refused("prepare_gesture_updates", "[gestures]\nmodes = 3\n",
			{ { section = "gestures.modes", key = "a", value = "x1" } }, "scope owned table is malformed")
		Fixture.with(nil, function(preferences)
			helpers.assert_eq({ preferences.prepare_gesture_updates(source('[gestures]\nx = """\n'), {}) },
				{ false, "unterminated TOML assignment" })
		end)
	end)
end)

helpers.describe("script shortcut parameters", function()
	local SECTION = "gestures.action_parameters"
	local ONE_LINE = '[gestures]\naction_parameters = { script__old__open = "ok", tap__open = "ok", other = 1 }\n'
	local HEADER = '[gestures.action_parameters]\nscript__old__open = "ok"\n'

	--- Runs a body while the catalogue answers `reason` for every binding.
	local function with_reason(reason, body)
		Fixture.with(nil, function(preferences)
			package.loaded["gestures.engine.actions"] = {
				split_action_parameter_key = function(key) return key:match("^(.*)__(.-)$") end,
				validate_action_parameter = function() return true end,
				action_parameter_binding_fits = function() return reason == nil, reason end,
			}
			body(function(content, rows) return plain(preferences.prepare_gesture_updates(source(content), rows)) end)
		end)
	end

	helpers.it("leaves an unchanged parameter as it is written", function()
		with_reason(nil, function(prepare)
			local tap = { section = SECTION, key = "tap__open", value = "new" }
			helpers.assert_eq(prepare(ONE_LINE, { { section = SECTION, key = "script__old__open", value = "ok" }, tap }), { tap })
			helpers.assert_eq(prepare(HEADER, { { section = SECTION, key = "script__old__open", value = "ok" } }), {})
		end)
	end)

	helpers.it("writes a changed, new or deleted parameter of a known slot", function()
		with_reason(nil, function(prepare)
			local changed = { section = SECTION, key = "script__old__open", value = "new" }
			helpers.assert_eq(prepare(HEADER, { changed }), { changed })
			local deleted = { section = SECTION, key = "script__old__open", delete = true }
			helpers.assert_eq(prepare(HEADER, { deleted }), { deleted })
			local new = { section = SECTION, key = "script__new__open", value = "ok" }
			helpers.assert_eq(prepare("", { new }), { new })
			helpers.assert_eq(prepare(ONE_LINE, { changed }),
				{ { section = "gestures", key = "action_parameters", value = { script__old__open = "new", tap__open = "ok", other = 1 } } })
		end)
	end)

	helpers.it("keeps a retired slot's parameter through a delete and refuses to replace it", function()
		with_reason(RETIRED, function(prepare)
			local tap = { section = SECTION, key = "tap__open", value = "new" }
			local deleted = { section = SECTION, key = "script__old__open", delete = true }
			helpers.assert_eq(prepare(HEADER, { deleted }), {})
			helpers.assert_eq(prepare(ONE_LINE, { deleted, tap, { section = "gestures", key = "tap_3", value = "none" } }),
				{ tap, { section = "gestures", key = "tap_3", value = "none" } })
			local ok, detail = pcall(prepare, HEADER, { { section = SECTION, key = "script__old__open", value = "new" } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "Obsolete script parameter requires explicit source cleanup before replacement")
		end)
	end)

	helpers.it("applies the rule to the script slots of that group only", function()
		with_reason(RETIRED, function(prepare)
			for _, row in ipairs({ { section = SECTION, key = "script_x__open", value = "new" }, { section = "gestures.modes", key = "script__a", value = "new" },
				{ section = SECTION, key = "tap__open", value = "new" } }) do
				helpers.assert_eq(prepare(HEADER, { row }), { row })
			end
		end)
		with_reason("another reason", function(prepare)
			local row = { section = SECTION, key = "script__old__open", value = "new" }
			helpers.assert_eq(prepare(HEADER, { row }), { row })
		end)
	end)

	helpers.it("refuses to rewrite the line when a retained parameter shares it", function()
		with_reason(RETIRED, function(prepare)
			local ok, detail = pcall(prepare, ONE_LINE, { { section = SECTION, key = "script__old__open", delete = true },
				{ section = SECTION, key = "tap__open", value = { "a", "list" } } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "Retained script parameters require exact inline leaf ownership")
			ok, detail = pcall(prepare, ONE_LINE, { { section = SECTION, key = "script__old__open", delete = true },
				{ section = SECTION, key = "tap__open", value = "a" }, { section = SECTION, key = "tap__open", value = "b" } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "duplicate inline row identity")
		end)
	end)
end)

local function llm(content, rows) return prepared("prepare_llm_updates", content, rows) end

helpers.describe("AI settings on one line", function()
	helpers.it("sets, deletes and creates entries inside the line", function()
		helpers.assert_eq(llm('[llm]\nprofiles = { active = "a", shortcuts = { x = 1 }, future = 2 }\n', {
			{ section = "llm.profiles", key = "active", delete = true }, { section = "llm.profiles.shortcuts", key = "y", value = { key = "k" } },
			{ section = "llm.profiles.shortcuts", key = "x", delete = true }, { section = "llm", key = "enabled", value = true },
			{ section = "llm.profiles.new.deep", key = "z", value = { 1 } }, { section = "llm.profiles.none.deep", key = "z", delete = true },
		}), {
			{ section = "llm", key = "enabled", value = true },
			{ section = "llm", key = "profiles", value = { future = 2, shortcuts = { y = { key = "k" } }, new = { deep = { z = { 1 } } } } },
		})
	end)

	helpers.it("removes the tables a delete leaves empty, and only those", function()
		local rows = { { section = "llm.profiles.a.b", key = "c", delete = true }, { section = "llm.profiles", key = "list", value = { 1 } } }
		helpers.assert_eq(llm('[llm]\nprofiles = { a = { b = { c = 1 }, k = 2 } }\n', rows),
			{ { section = "llm", key = "profiles", value = { a = { k = 2 }, list = { 1 } } } })
		helpers.assert_eq(llm('[llm]\nprofiles = { a = { b = { c = 1 } } }\n', rows),
			{ { section = "llm", key = "profiles", value = { list = { 1 } } } })
		helpers.assert_eq(llm('[llm]\nprofiles = { a = { b = { c = [1] } } }\n', { rows[1] }),
			{ { section = "llm", key = "profiles", delete = true } })
	end)

	helpers.it("forwards a plain change the writer can make inside the line itself", function()
		local row = { section = "llm.profiles", key = "active", value = "b" }
		helpers.assert_eq(llm('[llm]\nprofiles = { active = "a", future = 2 }\n', { row }), { row })
	end)

	helpers.it("rewrites a line below a header", function()
		helpers.assert_eq(llm('[llm.profiles]\nshortcuts = { a = { key = "x" } }\nactive = "q"\n', {
			{ section = "llm.profiles.shortcuts", key = "b", value = { key = "y" } }, { section = "llm.profiles", key = "active", value = "z" } }), {
			{ section = "llm.profiles", key = "active", value = "z" },
			{ section = "llm.profiles", key = "shortcuts", value = { a = { key = "x" }, b = { key = "y" } } },
		})
	end)

	helpers.it("finds the line below a quoted header", function()
		helpers.assert_eq(llm('["llm"]\nprofiles = { b = 1 }\n', { { section = "llm.profiles", key = "a", value = { 1 } } }),
			{ { section = "llm", key = "profiles", value = { a = { 1 }, b = 1 } } })
	end)

	helpers.it("leaves lists and other sections to the writer", function()
		local row = { section = "llm.models", key = "mlx", value = { "b" } }
		helpers.assert_eq(llm("[llm]\nmodels = [1]\n", { row }), { row })
		local other = { section = "llmx.profiles", key = "b", value = { 1 } }
		helpers.assert_eq(llm("[llmx]\nprofiles = { a = 1 }\n", { other }), { other })
		helpers.assert_eq(llm("[shortcuts]\nkeys = { a = 1 }\n", { { section = "shortcuts.keys", key = "b", value = { 1 } } }),
			{ { section = "shortcuts.keys", key = "b", value = { 1 } } })
		Fixture.with(nil, function(preferences)
			helpers.assert_eq(preferences.prepare_llm_updates({ status = "absent" }, { row }), { row })
		end)
	end)

	helpers.it("ignores an empty list of profile shortcuts, whatever the file holds", function()
		local row = { section = "llm.profiles", key = "shortcuts", value = {} }
		helpers.assert_eq(llm("", { row }), {})
		helpers.assert_eq(llm("[llm]\nprofiles = { shortcuts = { x = 1 } }\n", { row }), {})
		row.value = { basic = { key = "b" } }
		helpers.assert_eq(llm("", { row }), { row })
		helpers.assert_eq(llm("", { { section = "llm.profiles", key = "shortcuts", delete = true } }),
			{ { section = "llm.profiles", key = "shortcuts", delete = true } })
		helpers.assert_eq(llm("", { { section = "llm.models", key = "shortcuts", value = {} } }),
			{ { section = "llm.models", key = "shortcuts", value = {} } })
	end)

	helpers.it("copies the values it writes", function()
		Fixture.with(nil, function(preferences)
			local value = { 1 }
			local rows = preferences.prepare_llm_updates(source("[llm]\nprofiles = { a = 1 }\n"),
				{ { section = "llm.profiles", key = "b", value = value } })
			value[1] = 2
			helpers.assert_eq(rows[1].value, { a = 1, b = { 1 } })
		end)
	end)
end)

helpers.describe("AI settings that a line cannot take", function()
	helpers.it("refuses to cross a single value, a repeated row or an unreadable source", function()
		refused("prepare_llm_updates", '[llm]\nprofiles = { active = "a" }\n',
			{ { section = "llm.profiles.active", key = "b", value = { 1 } } }, "inline preference ownership crosses a scalar")
		refused("prepare_llm_updates", "[llm]\nprofiles = { a = 1 }\n",
			{ { section = "llm.profiles", key = "a", value = 2 }, { section = "llm.profiles", key = "a", value = 3 } }, "duplicate inline row identity")
		refused("prepare_llm_updates", '[llm]\nx = """\n', {}, "unterminated TOML assignment")
	end)

	helpers.it("keeps an obsolete model list until it is cleaned", function()
		local obsolete = "[llm.models]\nuser_models = 3\n"
		local mlx = { section = "llm.models", key = "mlx", value = "x" }
		helpers.assert_eq(llm(obsolete, { { section = "llm.models", key = "user_models", value = {} }, mlx,
			{ section = "llm.models", key = "user_models", delete = true } }), { mlx })
		refused("prepare_llm_updates", obsolete, { { section = "llm.models", key = "user_models", value = { { backend = "a", name = "b" } } } },
			"Obsolete user model list 'llm.models.user_models' requires manual source cleanup before replacement")
		for _, row in ipairs({ { section = "llm", key = "user_models", value = { 1 } }, { section = "llm.models.user_models", key = "a", value = { 1 } },
			{ section = "llm.other", key = "user_models", value = { 1 } }, { section = "x.models", key = "user_models", value = { 1 } } }) do
			helpers.assert_eq(llm(obsolete, { row }), { row })
		end
		helpers.assert_eq(llm(obsolete, { { section = 'llm."models"', key = "user_models", delete = true } }), {}, "a quoted path is the same path")
		local unreadable = { section = 'llm."open', key = "user_models", value = 1 }
		refused("prepare_llm_updates", obsolete, { unreadable }, "invalid semantic preference path")
		local list = { section = "llm.models", key = "user_models", value = { { backend = "a", name = "b" } } }
		for _, content in ipairs({ "[llm.models]\nuser_models = []\n", "[llm.models]\nmlx = \"a\"\n", "[llm]\nmodels = 3\n", "llm = 3\n", "" }) do
			helpers.assert_eq(llm(content, { list }), { list }, content)
		end
	end)
end)

helpers.describe("shortcuts on one line", function()
	helpers.it("rewrites the line for a value the writer cannot place inside it", function()
		helpers.assert_eq(prepared("prepare_shortcut_updates", "[shortcuts]\nkeys = { a = true, f = {} }\n",
			{ { section = "shortcuts.keys", key = "a", value = { mods = { "cmd" } } } }),
			{ { section = "shortcuts", key = "keys", value = { a = { mods = { "cmd" } }, f = {} } } })
	end)

	helpers.it("keeps the shortcuts of an obsolete container when the caller owns containers", function()
		local content = "[shortcuts]\nkeyboard = 3\n"
		local rows = { { section = "shortcuts.keyboard", key = "a", delete = true }, { section = "shortcuts", key = "enabled", value = true } }
		helpers.assert_eq(prepared("prepare_shortcut_updates", content, rows, { "keyboard" }), { rows[2] })
		helpers.assert_eq(prepared("prepare_shortcut_updates", "", rows, { "keyboard" }), { rows[2], rows[1] })
		helpers.assert_eq(prepared("prepare_shortcut_updates", content, rows), { rows[2], rows[1] })
		Fixture.with(nil, function(preferences)
			helpers.assert_eq(preferences.SHORTCUT_CONTAINERS, { "keyboard", "tap_keys" })
			helpers.assert_eq(#preferences.prepare_shortcut_updates({ status = "absent" }, rows, { "keyboard" }), 2)
		end)
	end)
end)

helpers.describe("hotstring settings on one line", function()
	local PERSONAL = require("hotstrings.engine.catalogue.personal_files").describe({ "mine.toml" }).id

	helpers.it("addresses a category or section whose name holds a dot", function()
		helpers.assert_eq(prepared("prepare_hotstring_updates",
			'[hotstrings]\nmodules = { "a.b" = { x = true, "s.t" = true }, c = { d = false } }\n', {
				{ section = 'hotstrings.modules."a.b"', key = "s.t", delete = true }, { section = "hotstrings.modules.c", key = "d", value = { 1 } },
				{ section = "hotstrings.modules.n", key = "w", value = true },
			}), { { section = "hotstrings", key = "modules", value = { ["a.b"] = { x = true }, c = { d = { 1 } }, n = { w = true } } } })
	end)

	helpers.it("addresses an extension pack by its bare identity", function()
		helpers.assert_eq(prepared("prepare_hotstring_updates", '[hotstrings]\nmodules = { "ext:p:x" = { a = [1] } }\n',
			{ { section = "hotstrings.modules.ext:p:x", key = "b", value = { 2 } } }),
			{ { section = "hotstrings", key = "modules", value = { ["ext:p:x"] = { a = { 1 }, b = { 2 } } } } })
	end)

	helpers.it("rewrites a line below a header whose name holds a dot", function()
		helpers.assert_eq(prepared("prepare_hotstring_updates", '[hotstrings.modules."a.b"]\nx = { y = [1], z = true }\n',
			{ { section = 'hotstrings.modules."a.b".x', key = "y", value = { 2 } } }),
			{ { section = 'hotstrings.modules."a.b"', key = "x", value = { y = { 2 }, z = true } } })
	end)

	helpers.it("passes other rows through and refuses a path it cannot read", function()
		local rows = { { section = "hotstrings.groups", key = "d", value = true }, { section = "hotstrings", key = "z", value = 1 } }
		helpers.assert_eq(prepared("prepare_hotstring_updates", "", rows), rows)
		Fixture.with(nil, function(preferences)
			helpers.assert_eq(preferences.prepare_hotstring_updates({ status = "absent" }, rows), rows)
		end)
		refused("prepare_hotstring_updates", "", { { section = 'hotstrings."open', key = "a", value = 1 } }, "invalid semantic preference path")
	end)

	helpers.it("refuses a personal file choice whose table is also spelled another way", function()
		local row = { section = "hotstrings.groups", key = PERSONAL, value = true }
		refused("prepare_hotstring_updates", '[hotstrings.Groups]\n"' .. PERSONAL .. '" = true\n', { row },
			"canonical personal preferences have an ambiguous case alias")
		refused("prepare_hotstring_updates", '[hotstrings.modules."' .. PERSONAL .. '"]\nNames = true\n',
			{ { section = 'hotstrings.modules."' .. PERSONAL .. '"', key = "names", value = true } }, "canonical personal preferences have an ambiguous case alias")
		refused("prepare_hotstring_updates", '[hotstrings.modules."' .. PERSONAL .. '"]\nNames = true\n',
			{ { section = "hotstrings.modules." .. PERSONAL, key = "names", value = true } }, "canonical personal preferences have an ambiguous case alias")
		helpers.assert_eq(prepared("prepare_hotstring_updates", '[hotstrings.Groups]\nrolls = true\n',
			{ { section = "hotstrings.groups", key = "rolls", value = true } }), { { section = "hotstrings.groups", key = "rolls", value = true } })
		helpers.assert_eq(prepared("prepare_hotstring_updates", '[hotstrings.groups]\n"' .. PERSONAL .. '" = false\n', { row }), { row })
	end)
end)
