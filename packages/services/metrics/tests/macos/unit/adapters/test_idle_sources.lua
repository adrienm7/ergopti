--- tests/unit/metrics/adapters/test_idle_sources.lua

--- ==============================================================================
--- TEST MODULE: Presence Sources (macOS)
--- DESCRIPTION:
--- Replays the shared cases over the real look at the last input, then the
--- assertions that keep the screen on.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the module over a Mac whose clock, silence and assertions are scripted.
local function with_sources(body)
	local mac = { now = 0, input = 0, assertions = {} }
	-- Read again over this Mac, and over the usual one afterwards.
	package.loaded["platform.system.info"] = nil
	local sources = helpers.load_with_stubs("metrics.adapters.idle_sources", {
		timer = { absoluteTime = function() return mac.now * 1000000 end },
		host = { idleTime = function() return (mac.now - mac.input) / 1000 end },
		caffeinate = { currentAssertions = function()
			mac.asked = true
			if mac.refuses then error("no answer") end
			return mac.assertions
		end },
	})
	local ok, problem = pcall(body, sources, mac)
	package.loaded["platform.system.info"] = nil
	if not ok then error(problem, 0) end
end

local function vectors()
	local fh = assert(io.open(helpers.shared("tests/corpus/keystats/presence_vectors.json"), "rb"))
	local text = fh:read("*a")
	fh:close()
	return require("core.text.engine.json").decode(text).cases
end

local SCREEN = { [812] = { { AssertType = "PreventUserIdleDisplaySleep", AssertLevel = 255 } } }

helpers.describe("presence sources", function()
	for _, case in ipairs(vectors()) do
		helpers.it(case.name, function()
			with_sources(function(sources, mac)
				local away = false
				mac.now, mac.input = case.start, case.start
				sources.start()
				for _, step in ipairs(case.steps) do
					mac.now, mac.input, mac.asked = step.now, step.input, false
					mac.assertions = step.shown and SCREEN or {}
					sources.look(step.pause_minutes or case.pause_minutes, function(absent) away = absent end)
					helpers.assert_eq({ mac.asked, away }, { step.asked, step.away }, "at " .. step.now)
				end
			end)
		end)
	end

	helpers.it("knows a video by the screen it keeps on, and nothing else", function()
		with_sources(function(sources, mac)
			local function held(...)
				mac.assertions = { [1] = { ... } }
				return sources.display_held()
			end
			helpers.assert_eq(held(), false)
			helpers.assert_eq(held({ AssertType = "PreventUserIdleSystemSleep", AssertLevel = 255 }), false, "a download")
			helpers.assert_eq(held({ AssertType = "PreventUserIdleDisplaySleep", AssertLevel = 0 }), false, "released")
			helpers.assert_eq(held({ AssertType = "NoDisplaySleepAssertion", AssertLevel = 255 }), true)
			helpers.assert_eq(held({ AssertType = "PreventUserIdleSystemSleep" }, { AssertType = "PreventUserIdleDisplaySleep" }), true)
			mac.refuses = true
			helpers.assert_eq(sources.display_held(), false)
		end)
	end)
end)
