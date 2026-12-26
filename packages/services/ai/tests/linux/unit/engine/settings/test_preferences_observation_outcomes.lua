--- tests/unit/ai/engine/settings/test_preferences_observation_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preferences Source Observation Outcomes
--- DESCRIPTION:
--- Drives ai.engine.preferences through fake file, stat and clock ports and
--- asserts when the file is read again and that readers get detached images.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.settings.preferences_contract_world")

local PATH = World.PATH
local QUIET = World.QUIET
local STAMP_SEC = World.STAMP_SEC
local STAMP_MS = World.STAMP_MS
local stat_image = World.stat_image
local with_preferences = World.with_preferences
local owner = World.owner
local temperature = World.temperature

local path = "llm.generation.temperature"

--- A file read once while it had already been quiet for long enough.
local function quiet_world(body, options)
	options = options or { content = temperature(0.5), stat = stat_image() }
	with_preferences(options, function(preferences, world)
		preferences._set_clock_for_test(function() return world.clock or (STAMP_MS + QUIET) end)
		body(preferences, world)
	end)
end

helpers.describe("AI preference source observation", function()
	helpers.it("reuses a settled read while no token field moves", function()
		quiet_world(function(preferences, world)
			local revision = preferences.generation()
			helpers.assert_eq(preferences.get(path), 0.5)
			local _, source = preferences.get_many({})
			helpers.assert_eq(world.reads, 1)
			helpers.assert_eq(source, { status = "ok", content = temperature(0.5) })
			source.content = "edited"
			local _, again = preferences.get_many({})
			helpers.assert_eq(again.content, temperature(0.5))
			helpers.assert_eq(preferences.generation(), revision)
		end)
	end)

	for _, field in ipairs({ "type", "dev", "ino", "size", "mode", "mtime.sec", "mtime.nsec", "ctime.sec", "ctime.nsec" }) do
		helpers.it("reads again when " .. field .. " alone moves", function()
			quiet_world(function(preferences, world)
				helpers.assert_eq(preferences.get(path), 0.5)
				world.content = temperature(0.7)
				local group, key = field:match("^(%a+)%.(%a+)$")
				if group then world.stat[group][key] = world.stat[group][key] - 1
				elseif field == "type" then world.stat.type = "link"
				else world.stat[field] = world.stat[field] + 1 end
				helpers.assert_eq(preferences.get(path), 0.7)
				helpers.assert_eq(world.reads, 2)
			end)
		end)
	end

	helpers.it("trusts a read only once both stamps are quiet, to the millisecond", function()
		for _, stamp in ipairs({ "mtime", "ctime" }) do
			local image = stat_image()
			image[stamp] = { sec = STAMP_SEC + 1, nsec = 500 * 1000 * 1000 }
			local edge = (STAMP_SEC + 1) * 1000 + 500 + QUIET
			quiet_world(function(preferences, world)
				world.clock = edge - 1
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 2, stamp .. " is still recent")
				world.clock = edge
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 3, stamp .. " settled, so the last call is served")
			end, { content = temperature(0.5), stat = image })
		end
	end)

	helpers.it("measures the quiet time on the system clock in milliseconds", function()
		for _, restore in ipairs({ false, true }) do
			with_preferences({ content = temperature(0.5), stat = stat_image() }, function(preferences, world)
				if restore then
					preferences._set_clock_for_test(function() return 0 end)
					preferences._set_clock_for_test(nil)
				end
				local function at(milliseconds)
					world.now = { sec = STAMP_SEC + math.floor(milliseconds / 1000), usec = (milliseconds % 1000) * 1000 }
				end
				at(QUIET - 1)
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 2)
				at(QUIET)
				preferences.get(path)
				preferences.get(path)
				helpers.assert_eq(world.reads, 3)
			end)
		end
	end)
end)

helpers.describe("AI preference source observation: clock", function()
	helpers.it("forgets the settled read when the clock is replaced", function()
		quiet_world(function(preferences, world)
			preferences.get(path)
			preferences._set_clock_for_test(function() return STAMP_MS + QUIET end)
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("does not trust a read during which the file moved", function()
		quiet_world(function(preferences, world)
			world.during_read = function() world.stat.ino = 9 end
			preferences.get(path)
			world.during_read = nil
			world.stat.ino = 2
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end)
	end)

	helpers.it("never serves a read that found no file from a token", function()
		quiet_world(function(preferences, world)
			preferences.get(path)
			preferences.get(path)
			helpers.assert_eq(world.reads, 2)
		end, { stat = stat_image() })
	end)

	helpers.it("reads an absent file, and a host without luv, on every call", function()
		for _, options in ipairs({ {}, { no_luv = true } }) do
			with_preferences(options, function(preferences, world)
				local value, status = preferences.get_with_status(path)
				helpers.assert_eq(value, nil)
				helpers.assert_eq(status, "absent")
				world.content, world.status = temperature(0.7), "ok"
				helpers.assert_eq(preferences.get(path), 0.7)
				helpers.assert_eq(world.reads, 2)
				helpers.assert_eq(world.read_path, PATH)
			end)
		end
	end)

	helpers.it("advances the revision once per changed source", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			local first = preferences.generation()
			helpers.assert_eq(preferences.generation(), first)
			world.content = temperature(0.7)
			helpers.assert_eq(preferences.generation(), first + 1)
			helpers.assert_eq(preferences.get(path), 0.7)
		end)
	end)

	helpers.it("refuses an unreadable or malformed file instead of reading defaults", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			world.status, world.detail = "error", "permission denied"
			local ok, err = pcall(preferences.get, path)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "unreadable: permission denied")
			world.status, world.content = "ok", "[llm\n"
			ok, err = pcall(preferences.get, path)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "malformed TOML")
		end)
	end)
end)

helpers.describe("AI preference detached image", function()
	local path = "llm.generation.temperature"
	local function image(content) return { status = "ok", content = content } end

	helpers.it("shows the candidate to readers only while its owner's callback runs", function()
		with_preferences({ content = temperature(0.5) }, function(preferences, world)
			local first, seen, source = owner(), nil, image(temperature(0.9))
			preferences.acquire(first)
			helpers.assert_eq(preferences.with_configuration(first, source, function()
				seen = preferences.get(path)
				local _, shown = preferences.get_many({})
				helpers.assert_eq(shown == source, true)
				return true
			end), true)
			helpers.assert_eq(seen, 0.9)
			helpers.assert_eq(world.reads, 0)
			helpers.assert_eq(preferences.get(path), 0.5)
		end)
	end)

	helpers.it("applies only on a literal true from the callback", function()
		with_preferences(nil, function(preferences)
			local first = owner()
			preferences.acquire(first)
			for _, result in ipairs({ 1, "yes", false }) do
				helpers.assert_eq(preferences.with_configuration(first, image(""), function() return result end), false)
			end
			helpers.assert_eq(preferences.with_configuration(first, { status = "absent" }, function() return true end), true)
		end)
	end)

	helpers.it("refuses a stranger and a nested image without running the callback", function()
		with_preferences(nil, function(preferences)
			local first, runs = owner(), 0
			local function count() runs = runs + 1; return true end
			helpers.assert_eq(preferences.with_configuration(first, image(""), count), false)
			preferences.acquire(first)
			helpers.assert_eq(preferences.with_configuration(owner(), image(""), count), false)
			helpers.assert_eq(runs, 0)
			preferences.with_configuration(first, image(""), function()
				helpers.assert_eq(preferences.with_configuration(first, image(""), count), false)
				return true
			end)
			helpers.assert_eq(runs, 0)
		end)
	end)

	helpers.it("rethrows a reader's own error and drops the image", function()
		with_preferences({ content = temperature(0.5) }, function(preferences)
			local first, failure = owner(), { "reader failed" }
			preferences.acquire(first)
			local ok, err = pcall(preferences.with_configuration, first, image(temperature(0.9)),
				function() error(failure) end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err == failure, true)
			helpers.assert_eq(preferences.get(path), 0.5)
		end)
	end)

	helpers.it("rejects a malformed candidate and reports its outdated leaves", function()
		with_preferences(nil, function(preferences, world)
			local first, runs = owner(), 0
			preferences.acquire(first)
			local ok, err = pcall(preferences.with_configuration, first, image("[llm\n"),
				function() runs = runs + 1 end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "malformed TOML")
			helpers.assert_eq(runs, 0)
			preferences.with_configuration(first, image(temperature('"hot"')), function() return true end)
			helpers.assert_eq(world.reports[1].segments, path)
		end)
	end)
end)
