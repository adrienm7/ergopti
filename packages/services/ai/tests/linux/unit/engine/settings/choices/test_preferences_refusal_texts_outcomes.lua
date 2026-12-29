--- tests/unit/ai/engine/settings/choices/test_preferences_refusal_texts_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preferences, Named Refusals And Narrow Observations
--- DESCRIPTION:
--- Why a value was not kept or not read is named with its path, a file that
--- appears, vanishes or loses a stamp around a read is read again, and the quiet
--- time of the change token is exact below the millisecond.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.settings.preferences_contract_world")

local with_preferences, temperature = World.with_preferences, World.temperature
local STAMP_SEC, STAMP_MS, QUIET = World.STAMP_SEC, World.STAMP_MS, World.QUIET
local TEMP, APPS = "llm.generation.temperature", "llm.trigger.disabled_apps"

local REFUSED = {
	{ "llm.agent_mode", "sometimes",
		"invalid AI preference enum: llm.agent_mode ('sometimes' is no longer one of its values)" },
	{ "llm.enabled", "true", "invalid AI preference type: llm.enabled" },
	{ APPS, "firefox", "invalid AI preference type: " .. APPS },
	{ TEMP, World.HUGE, "AI preferences require finite numbers" },
	{ APPS, { "a", name = "b" }, "AI preference arrays must be dense" },
	{ APPS, { {} }, "AI preference arrays contain only scalar values" },
	{ APPS, { "a", 2 }, "AI preference arrays require one scalar kind" },
	{ APPS, { World.HUGE }, "invalid array number" },
}

--- Removes the source position a runner may put before a raised text.
local function bare(line) return (line:gsub("persisted: %S-%.lua:%d+: ", "persisted: ")) end

helpers.describe("AI preference refusals name their cause", function()
	helpers.it("logs why a value was not kept, under the module's tag", function()
		for _, case in ipairs(REFUSED) do
			with_preferences(nil, function(preferences, world)
				local lines = {}
				require("core.logger.engine.shim").error = function(tag, format, ...)
					lines[#lines + 1] = bare(tag .. " " .. string.format(format, ...))
				end
				helpers.assert_eq(preferences.set(case[1], case[2]), false)
				helpers.assert_eq(lines, { "ai.engine.preferences AI preferences were not persisted: " .. case[3] .. "." })
				helpers.assert_eq(#world.writes, 0)
			end)
		end
	end)

	helpers.it("logs that a batch came without its exact source", function()
		with_preferences(nil, function(preferences, world)
			helpers.assert_eq(preferences.set_many({ ["llm.enabled"] = true }, "stale"), false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq(bare(world.errors[1]),
				"AI preferences were not persisted: AI preferences require an exact source snapshot.")
		end)
	end)

	helpers.it("reports what a stored entry should have been", function()
		for _, case in ipairs({
			{ temperature('"hot"'), TEMP, "the value no longer fits its number setting" },
			{ "[llm]\ngeneration = 3\n", "llm.generation", "a table of settings is expected here" },
		}) do
			with_preferences({ content = case[1] }, function(preferences, world)
				preferences.get(TEMP)
				helpers.assert_eq(world.reports, { { segments = case[2], detail = case[3] } })
			end)
		end
	end)
end)

--- Reads the temperature twice under a fixed clock and counts the file reads.
local function reads_at(clock, stat, change)
	local reads
	with_preferences({ content = temperature(0.5), stat = stat }, function(preferences, world)
		if clock then preferences._set_clock_for_test(function() return clock end) end
		if change then change(world) end
		helpers.assert_eq(preferences.get(TEMP), 0.5)
		helpers.assert_eq(preferences.get(TEMP), 0.5)
		reads = world.reads
	end)
	return reads
end

helpers.describe("AI preference change token: a file that moves around a read", function()
	local settled = STAMP_MS + QUIET

	helpers.it("does not trust a file created or removed during its read", function()
		for name, case in pairs({
			created = { nil, World.stat_image() },
			removed = { World.stat_image(), nil },
		}) do
			with_preferences({ content = temperature(0.5), stat = case[1] }, function(preferences, world)
				preferences._set_clock_for_test(function() return settled end)
				world.during_read = function() world.stat = case[2] end
				helpers.assert_eq(preferences.get(TEMP), 0.5, name)
				world.during_read, world.stat, world.content = nil, World.stat_image(), temperature(0.7)
				helpers.assert_eq(preferences.get(TEMP), 0.7, name .. ": the first read cannot stand for this one")
			end)
		end
	end)

	helpers.it("reads every time a file whose stat lacks one of its two stamps", function()
		for _, stamp in ipairs({ "mtime", "ctime" }) do
			local image = World.stat_image()
			image[stamp] = nil
			helpers.assert_eq(reads_at(settled, image), 2, stamp)
		end
		helpers.assert_eq(reads_at(settled, World.stat_image()), 1, "fixture: a complete stat settles")
	end)

	helpers.it("measures the quiet time to the microsecond", function()
		for _, stamp in ipairs({ "mtime", "ctime" }) do
			local image = World.stat_image()
			image[stamp] = { sec = STAMP_SEC + 1, nsec = 999999000 }
			local edge = (STAMP_SEC + 1) * 1000 + 999.999 + QUIET
			helpers.assert_eq(reads_at(edge - 0.0005, image), 2, stamp .. " is still recent")
			helpers.assert_eq(reads_at(edge + 0.0005, image), 1, stamp .. " is quiet")
		end
	end)

	helpers.it("counts the microseconds of the system clock", function()
		local image = World.stat_image()
		image.mtime = { sec = STAMP_SEC, nsec = 500 * 1000 * 1000 }
		local whole = STAMP_SEC + math.floor(QUIET / 1000)
		local rest = QUIET % 1000 + 500
		helpers.assert_eq(reads_at(nil, image, function(world)
			world.now = { sec = whole + math.floor(rest / 1000), usec = (rest % 1000) * 1000 }
		end), 1)
	end)
end)

helpers.describe("AI preference detached image: whose leaves, whose error", function()
	helpers.it("reports only the AI leaves of the candidate", function()
		with_preferences(nil, function(preferences, world)
			local owner = World.owner()
			preferences.acquire(owner)
			local content = "[script]\nlocale = 5\n" .. temperature('"hot"')
			helpers.assert_eq(preferences.with_configuration(owner, { status = "ok", content = content },
				function() return true end), true)
			helpers.assert_eq(#world.reports, 1)
			helpers.assert_eq(world.reports[1].segments, TEMP)
		end)
	end)

	helpers.it("rethrows a reader's text as it was raised", function()
		with_preferences(nil, function(preferences)
			local owner = World.owner()
			preferences.acquire(owner)
			local ok, reason = pcall(preferences.with_configuration, owner, { status = "absent" },
				function() error("reader failed", 0) end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "reader failed")
		end)
	end)
end)
