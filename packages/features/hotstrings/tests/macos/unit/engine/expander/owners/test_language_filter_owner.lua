--- tests/unit/hotstrings/engine/expander/owners/test_language_filter_owner.lua

--- ==============================================================================
--- MODULE: Hotstring Language Filter, Its Owner (macOS)
--- DESCRIPTION:
--- When the application watcher runs, which settings are in force, what a
--- damaged list leaves, and which fired entry the menu can offer to turn off.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.expander.language_filter"
local EDITOR, NOTES = "com.example.editor", "com.example.notes"

--- Runs `body(Filter, world)` over a fresh filter with a recorded watcher.
local function with_filter(setup, body)
	local world = { front = EDITOR, read = true, watched = 0, stopped = 0, outdated = {}, logs = {}, log_names = {} }
	for key, value in pairs(setup or {}) do world[key] = value end
	helpers.with_fresh_modules({ NAME, "hotstrings.adapters.front_application", "core.logger.engine.logger",
		"settings.engine.migration.outdated" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(name, message, ...)
				world.log_names[#world.logs + 1] = name
				world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
			end
		end })
		package.loaded["settings.engine.migration.outdated"] = { report = function(segments, detail)
			world.outdated[#world.outdated + 1] = table.concat(segments, ".") .. ": " .. tostring(detail)
		end }
		package.loaded["hotstrings.adapters.front_application"] = {
			frontmost_bundle_id = function() return world.read, world.front end,
			watch = function(callback)
				world.watched = world.watched + 1
				world.activate = callback
				return { stop = function() world.stopped = world.stopped + 1 end }
			end,
		}
		body(require(NAME), world)
	end)
end

helpers.describe("language filter: the application watcher", function()
	helpers.it("runs only while a list names an application", function()
		with_filter({}, function(Filter, world)
			Filter.publish(nil)
			Filter.publish({ disabled_apps = {}, personal_only_apps = {} })
			helpers.assert_eq(world.watched, 0)
			Filter.publish({ disabled_apps = { EDITOR } })
			helpers.assert_eq(world.watched, 1)
			helpers.assert_eq(Filter.runs(true), false, "the application already in front is read at once")
			Filter.publish({ personal_only_apps = { EDITOR } })
			helpers.assert_eq(world.watched, 1, "one watcher")
			helpers.assert_eq(Filter.runs(true), true)
			helpers.assert_eq(Filter.runs(false), false)
			world.activate(NOTES)
			helpers.assert_eq(Filter.runs(false), true)
			Filter.publish({})
			helpers.assert_eq(world.stopped, 1)
			Filter.publish({})
			helpers.assert_eq(world.stopped, 1)
			Filter.publish({ typed_languages_apps = { [EDITOR] = { "en" } } })
			helpers.assert_eq(world.watched, 2, "an application with its own languages is watched too")
		end)
	end)

	helpers.it("runs for one application with personal hotstrings only", function()
		with_filter({}, function(Filter, world)
			Filter.publish({ personal_only_apps = { EDITOR } })
			helpers.assert_eq(world.watched, 1)
			helpers.assert_eq(Filter.runs(false), false)
			helpers.assert_eq(Filter.runs(true), true)
		end)
	end)

	helpers.it("keeps the last application when macOS cannot name the front one", function()
		with_filter({ read = false }, function(Filter)
			Filter.set_front(NOTES)
			Filter.publish({ disabled_apps = { EDITOR } })
			helpers.assert_eq(Filter.runs(false), true)
			Filter.set_front(EDITOR)
			helpers.assert_eq(Filter.runs(false), false)
		end)
	end)
end)

helpers.describe("language filter: the published lists", function()
	helpers.it("drops what is no application name and hands out copies", function()
		with_filter({}, function(Filter, world)
			Filter.publish({ disabled_apps = { "", 4, EDITOR }, personal_only_apps = { NOTES } })
			helpers.assert_eq(Filter.disabled_apps(), { EDITOR })
			helpers.assert_eq(Filter.personal_only_apps(), { NOTES })
			Filter.disabled_apps()[1] = "changed"
			Filter.personal_only_apps()[1] = "changed"
			helpers.assert_eq(Filter.disabled_apps(), { EDITOR })
			helpers.assert_eq(Filter.personal_only_apps(), { NOTES })
			helpers.assert_eq(world.outdated, {})
			helpers.assert_eq(world.logs[#world.logs], "debug Typed languages: 0, applications with their own: no, "
				.. "disabled entries: 0, applications without hotstrings: 1, with personal ones only: 1.")
		end)
	end)

	helpers.it("reports a damaged list and runs as if it were empty", function()
		with_filter({}, function(Filter, world)
			Filter.publish({ disabled_apps = EDITOR, typed_languages = "en" })
			helpers.assert_eq(Filter.disabled_apps(), {})
			helpers.assert_eq(Filter.runs(false), true)
			helpers.assert_eq(#world.outdated, 2)
			helpers.assert_contains(table.concat(world.outdated, "\n"),
				"hotstrings.disabled_apps: the value is not a list of applications")
			helpers.assert_contains(table.concat(world.outdated, "\n"), "hotstrings.typed_languages")
		end)
		with_filter({}, function(Filter, world)
			Filter.publish({ disabled_apps = 4, personal_only_apps = true })
			helpers.assert_eq({ Filter.disabled_apps(), Filter.personal_only_apps() }, { {}, {} })
			helpers.assert_eq(#world.outdated, 2)
		end)
	end)

	helpers.it("has the manifest's settings until the menu publishes its own", function()
		with_filter({}, function(Filter)
			local settings = Filter.settings()
			helpers.assert_eq(settings.disabled, {})
			helpers.assert_eq(Filter.blocks({ "en" }), false)
			helpers.assert_eq(Filter.blocks(nil), false)
			helpers.assert_eq(Filter.is_disabled("g", "s", "t"), false)
			Filter.publish({ disabled_entries = { "g/s/t" }, typed_languages = { "en" } })
			helpers.assert_eq(Filter.is_disabled("g", "s", "t"), true)
			helpers.assert_eq(Filter.is_disabled("g", "s", "u"), false)
			helpers.assert_eq(Filter.blocks({ "en" }), true)
			helpers.assert_eq(Filter.blocks({ "fr" }), false)
			helpers.assert_eq(Filter.blocks(nil), false)
		end)
	end)

	helpers.it("silences by the scope of the application in front", function()
		with_filter({}, function(Filter)
			local own, shipped = { group = "personal" }, { group = "french_autocorrection" }
			helpers.assert_eq(Filter.silences(shipped), false)
			Filter.publish({ disabled_apps = { EDITOR }, personal_only_apps = { NOTES } })
			helpers.assert_eq({ Filter.silences(own), Filter.silences(shipped) }, { true, true })
			Filter.set_front(NOTES)
			helpers.assert_eq({ Filter.silences(own), Filter.silences(shipped) }, { false, true })
		end)
	end)
end)

helpers.describe("language filter: the entry the menu can turn off", function()
	helpers.it("remembers the last bundled entry, never one of the user's", function()
		with_filter({}, function(Filter)
			Filter.note_fired({ group = "rolls", section = "s", source_trigger = "ab" })
			helpers.assert_eq(Filter.last_entry(), { key = "rolls/s/ab", trigger = "ab" })
			Filter.note_fired({ group = "rolls", section = "s" })
			Filter.note_fired({ group = "personal", section = "s", source_trigger = "mine" })
			Filter.note_fired({ group = "Bad Group", section = "s", source_trigger = "x" })
			helpers.assert_eq(Filter.last_entry(), { key = "rolls/s/ab", trigger = "ab" })
			Filter._reset_last_for_tests()
			helpers.assert_nil(Filter.last_entry())
		end)
	end)

	helpers.it("logs a language no build ships and keeps the known ones", function()
		with_filter({}, function(Filter, world)
			helpers.assert_eq(Filter.checked_tag({ "en", "xx", "yy" }, "personal_secret", "s"), { "en" })
			local line = world.logs[#world.logs]
			helpers.assert_contains(line, "names unknown conflict languages: xx, yy.")
			helpers.assert_contains(line, "/s' ")
			helpers.assert_eq(world.log_names[#world.logs], "hotstrings.language_filter")
			helpers.assert_eq(Filter.checked_tag({ "en", "zz" }, "rolls", "s"), { "en" })
			helpers.assert_contains(world.logs[#world.logs], "names unknown conflict languages: zz.")
			local count = #world.logs
			helpers.assert_eq(Filter.checked_tag({ "fr" }, "rolls", "s"), { "fr" })
			helpers.assert_nil(Filter.checked_tag(nil, "rolls", "s"))
			helpers.assert_eq(#world.logs, count)
		end)
	end)
end)
