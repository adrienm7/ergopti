--- tests/unit/ai/engine/agent/test_learning_persistence.lua

--- ==============================================================================
--- MODULE: AI Agent Learning Persistence Tests (macOS)
--- DESCRIPTION:
--- Runs ai/engine/agent/learning.lua over a faked storage adapter and timer
--- scheduler, with the real shared learning store: what is read on first use,
--- what is kept of a damaged stored map, when the map is saved, and how a
--- refused read, write or timer is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local MODULES = {
	"ai.engine.agent.learning", "core.fs.adapters.storage", "core.events.timer_scheduler",
	"core.logger.engine.logger",
}

local KEY = "llm_agent_thresholds"

local CONFIG = {
	system1 = { threshold = 0.6 },
	learning = { step = 0.05, min_threshold = 0.3, max_threshold = 0.9 },
}

--- Loads the learning module over a fake storage and fake timers.
--- @param scenario function Receives (Learning, world).
--- @param setup table|nil { stored, read_ok, set_result, refuse_timer }.
local function with_learning(scenario, setup)
	setup = setup or {}
	helpers.with_fresh_modules(MODULES, function()
		local world = { reads = {}, writes = {}, timers = {}, cancelled = {}, cancel_calls = 0, setup = setup }
		local logger
		logger, world.logs = LogFixture.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.storage"] = {
			read_exact = function(key)
				world.reads[#world.reads + 1] = key
				if setup.read_ok == false then return false, setup.stored end
				return true, setup.stored
			end,
			set = function(key, value)
				world.writes[#world.writes + 1] = { key = key, value = value }
				if setup.set_result == nil then return true end
				return setup.set_result
			end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fn)
				local handle = { delay = delay, fn = fn }
				world.timers[#world.timers + 1] = handle
				return handle, not setup.refuse_timer
			end,
			cancel = function(handle)
				world.cancel_calls = world.cancel_calls + 1
				world.cancelled[#world.cancelled + 1] = handle
			end,
		}
		scenario(require("ai.engine.agent.learning"), world)
	end)
end

helpers.describe("agent learned thresholds persistence (macOS)", function()
	helpers.it("reads the stored map once, on first use", function()
		with_learning(function(Learning, world)
			helpers.assert_eq(#world.reads, 0, "nothing is read at require")
			helpers.assert_eq(Learning.threshold(CONFIG, "Mail", "reply"), 0.4)
			helpers.assert_eq(Learning.threshold(CONFIG, "Notes", "reply"), 0.6)
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(world.reads[1], KEY)
			helpers.assert_true(LogFixture.find(world.logs, "info", "loaded for 1 application(s)") ~= nil)
			helpers.assert_eq(LogFixture.count(world.logs, "error"), 0)
		end, { stored = { apps = { Mail = { used = 3, intents = { reply = 0.4 } } }, clock = 3 } })
	end)

	helpers.it("starts afresh and reports an unreadable storage, whatever came with the refusal", function()
		with_learning(function(Learning, world)
			helpers.assert_eq(Learning.threshold(CONFIG, "Mail", "reply"), 0.6)
			local line = LogFixture.find(world.logs, "error", "could not be read")
			helpers.assert_true(line ~= nil)
			helpers.assert_eq(line.tag, "llm.agent_learning")
		end, { read_ok = false, stored = { apps = { Mail = { used = 1, intents = { reply = 0.4 } } } } })
	end)

	helpers.it("treats a stored value that is no map as an empty one", function()
		for _, stored in ipairs({ "text", 7, true, {}, { apps = "Mail" } }) do
			with_learning(function(Learning, world)
				helpers.assert_eq(Learning.threshold(CONFIG, "Mail", "reply"), 0.6)
				helpers.assert_true(LogFixture.find(world.logs, "info", "for 0 application(s)") ~= nil)
			end, { stored = stored })
		end
	end)

	helpers.it("keeps only the well-formed applications and thresholds of a damaged map", function()
		local stored = { apps = {
			[1] = { used = 1, intents = { reply = 0.4 } },
			[""] = { used = 1, intents = { reply = 0.4 } },
			Broken = "not a table",
			NoIntents = { used = 2 },
			BadIntents = { used = 2, intents = 4 },
			Mail = { used = "old", intents = { reply = 0.4, [2] = 0.5, note = "high" } },
			Notes = { used = 9, intents = {} },
			Music = { used = 4, intents = {} },
		} }
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Safari", "reply", true)
			helpers.assert_true(Learning.flush())
			local map = world.writes[#world.writes].value
			local apps = {}
			for app in pairs(map.apps) do apps[#apps + 1] = tostring(app) end
			table.sort(apps)
			helpers.assert_eq(table.concat(apps, "|"), "Mail|Music|Notes|Safari")
			helpers.assert_eq(map.apps.Mail.used, 0, "an unreadable recency counts as the oldest")
			helpers.assert_eq(map.apps.Mail.intents.reply, 0.4)
			helpers.assert_nil(map.apps.Mail.intents.note)
			helpers.assert_nil(map.apps.Mail.intents[2])
			helpers.assert_eq(map.apps.Notes.used, 9)
			-- The clock resumes past the highest stored recency, whatever the order
			helpers.assert_eq(map.clock, 10)
			helpers.assert_eq(map.apps.Safari.used, 10)
		end, { stored = stored })
	end)
end)

helpers.describe("agent learned thresholds saving (macOS)", function()
	helpers.it("returns the new threshold and saves once, two seconds after the last change", function()
		with_learning(function(Learning, world)
			helpers.assert_eq(Learning.record(CONFIG, "Mail", "reply", true), 0.55)
			helpers.assert_eq(Learning.record(CONFIG, "Mail", "reply", false), 0.6)
			helpers.assert_eq(#world.writes, 0, "a burst is not written change by change")
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(world.timers[2].delay, 2)
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.timers[1], "the earlier save is put off")
			world.timers[2].fn()
			helpers.assert_eq(#world.writes, 1)
			helpers.assert_eq(world.writes[1].key, KEY)
			helpers.assert_eq(world.writes[1].value.apps.Mail.intents.reply, 0.6)
			helpers.assert_eq(world.cancel_calls, 1, "a timer that fired is not cancelled")
			helpers.assert_true(LogFixture.find(world.logs, "debug", "thresholds saved") ~= nil)
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_eq(world.cancel_calls, 1, "the fired handle is forgotten")
		end)
	end)

	helpers.it("logs each move with its direction and both values", function()
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_true(LogFixture.find(world.logs, "info",
				"Threshold of 'reply' in 'Mail' lowered (accepted): 0.600 -> 0.550.") ~= nil)
			Learning.record(CONFIG, "Mail", "reply", false)
			helpers.assert_true(LogFixture.find(world.logs, "info",
				"Threshold of 'reply' in 'Mail' raised (dismissed): 0.550 -> 0.600.") ~= nil)
			helpers.assert_nil(LogFixture.find(world.logs, "debug", "trimmed"), "nothing was dropped")
		end)
	end)

	helpers.it("says when an application is dropped to stay within the cap", function()
		with_learning(function(Learning, world)
			for index = 1, Learning.MAX_APPS do Learning.record(CONFIG, "App" .. index, "reply", true) end
			helpers.assert_nil(LogFixture.find(world.logs, "debug", "trimmed"))
			Learning.record(CONFIG, "Newest", "reply", true)
			helpers.assert_true(LogFixture.find(world.logs, "debug",
				"trimmed to " .. Learning.MAX_APPS .. " application(s)") ~= nil)
		end)
	end)

	helpers.it("refuses a change without an application and an intent", function()
		with_learning(function(Learning, world)
			for _, case in ipairs({ { nil, "reply" }, { "", "reply" }, { 4, "reply" }, { "Mail", nil }, { "Mail", 2 } }) do
				local ok, err = pcall(Learning.record, CONFIG, case[1], case[2], true)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("an application and an intent are required", 1, true) ~= nil)
			end
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("resumes its recency past the highest one, whichever application holds it", function()
		-- The stored applications have no order: each one holds it in turn.
		for _, highest in ipairs({ "Mail", "Notes", "Music" }) do
			local apps = {}
			for _, app in ipairs({ "Mail", "Notes", "Music" }) do
				apps[app] = { used = app == highest and 9 or 4, intents = {} }
			end
			with_learning(function(Learning, world)
				Learning.record(CONFIG, "Safari", "reply", true)
				Learning.flush()
				helpers.assert_eq(world.writes[1].value.apps.Safari.used, 10, highest)
			end, { stored = { apps = apps } })
		end
	end)

	helpers.it("has nothing to save before the map was ever used", function()
		with_learning(function(Learning, world)
			helpers.assert_eq(Learning.flush(), true)
			helpers.assert_eq(#world.writes, 0)
			helpers.assert_eq(world.cancel_calls, 0)
		end)
	end)
end)

helpers.describe("agent learned thresholds flush, failure and reset (macOS)", function()
	helpers.it("saves at once on flush and cancels the pending save", function()
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_eq(Learning.flush(), true)
			helpers.assert_eq(#world.writes, 1)
			helpers.assert_true(world.cancelled[1] == world.timers[1])
			Learning.flush()
			helpers.assert_eq(world.cancel_calls, 1, "a cancelled handle is forgotten")
		end)
	end)

	helpers.it("reports a write the storage did not confirm", function()
		for _, result in ipairs({ false, "yes" }) do
			with_learning(function(Learning, world)
				Learning.threshold(CONFIG, "Mail", "reply")
				helpers.assert_eq(Learning.flush(), false)
				helpers.assert_true(LogFixture.find(world.logs, "error", "could not be saved") ~= nil)
				helpers.assert_nil(LogFixture.find(world.logs, "debug", "thresholds saved"))
			end, { set_result = result })
		end
	end)

	helpers.it("saves immediately when the save timer cannot be armed", function()
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_eq(#world.writes, 1)
			helpers.assert_true(LogFixture.find(world.logs, "error", "could not be armed") ~= nil)
			helpers.assert_eq(world.cancel_calls, 0, "a refused timer is not kept to be cancelled")
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_eq(world.cancel_calls, 0)
		end, { refuse_timer = true })
	end)

	helpers.it("cancels an earlier pending save once when the next timer is refused", function()
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Mail", "reply", true)
			world.setup.refuse_timer = true
			Learning.record(CONFIG, "Mail", "reply", true)
			helpers.assert_eq(#world.writes, 1)
			helpers.assert_eq(world.cancel_calls, 1, "the handle already cancelled is not cancelled again")
		end)
	end)

	helpers.it("cancels nothing on a reset with no save pending", function()
		with_learning(function(Learning, world)
			Learning.threshold(CONFIG, "Mail", "reply")
			Learning.reset()
			helpers.assert_eq(world.cancel_calls, 0)
		end)
	end)

	helpers.it("drops the memory map and its pending save on reset, and reads again afterwards", function()
		with_learning(function(Learning, world)
			Learning.record(CONFIG, "Mail", "reply", true)
			Learning.reset()
			helpers.assert_true(world.cancelled[1] == world.timers[1])
			helpers.assert_eq(Learning.flush(), true)
			helpers.assert_eq(#world.writes, 0, "a forgotten map is not written back")
			helpers.assert_eq(world.cancel_calls, 1, "the cancelled handle is forgotten")
			helpers.assert_eq(Learning.threshold(CONFIG, "Mail", "reply"), 0.6)
			helpers.assert_eq(#world.reads, 2)
			helpers.assert_true(LogFixture.find(world.logs, "debug", "dropped from memory") ~= nil)
		end)
	end)
end)
