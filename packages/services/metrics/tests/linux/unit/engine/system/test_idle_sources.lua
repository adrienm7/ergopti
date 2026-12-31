--- tests/unit/metrics/engine/system/test_idle_sources.lua

--- ==============================================================================
--- TEST MODULE: Presence Sources (Linux)
--- DESCRIPTION:
--- Replays the shared cases over the real tick, then the questions asked of the
--- desktop and the choice of the pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.preferences_fixture")
local Input = require("core.events.input_activity")
local Json = require("core.text.engine.json")
local Shell = require("core.process.adapters.shell_runner")
local Minutes = require("metrics.engine.minutes")
local Sources = require("metrics.engine.system.idle_sources")

--- Runs a body with a collector that records, on an owner nobody used before.
local function with_sources(body)
	local seen = {}
	local last_input = Input.last_input_ms
	local input = nil
	Input.last_input_ms = function() return input end
	Sources._reset()
	local ok, err = pcall(body, { seen = seen, input = function(at) input = at end,
		collector = { on_absence = function(reason, away, at) seen[#seen + 1] = { reason, away, at } end } })
	Input.last_input_ms = last_input
	Sources._reset()
	if not ok then error(err, 0) end
end

local function vectors()
	local fh = assert(io.open(assert(require("core.fs.engine.paths").shared("tests/corpus/keystats/presence_vectors.json")), "rb"))
	local text = fh:read("*a")
	fh:close()
	return Json.decode(text).cases
end

helpers.describe("presence sources", function()
	for _, case in ipairs(vectors()) do
		Fixture.it(case.name, function()
			with_sources(function(world)
				local away = false
				Sources.daemon_tick(world.collector, case.start)
				for _, step in ipairs(case.steps) do
					local asked = false
					Minutes.apply({ idle_minutes = step.pause_minutes or case.pause_minutes, goal_minutes = 120 })
					Sources._ask_display = function(answer) asked = true; answer(step.shown) end
					world.input(step.input)
					Sources.daemon_tick(world.collector, step.now)
					local last = world.seen[#world.seen]
					if last then away = last[2]; helpers.assert_eq(last[1], "pause") end
					helpers.assert_eq({ asked, away }, { step.asked, step.away }, "at " .. step.now)
				end
				Minutes.load({ ["metrics.idle_minutes"] = 5, ["metrics.goal_minutes"] = 120 })
			end)
		end)
	end

	Fixture.it("looks once a second and waits for one answer at a time", function()
		with_sources(function(world)
			local answers = {}
			Sources._ask_display = function(answer) answers[#answers + 1] = answer end
			Sources.daemon_tick(world.collector, 0)
			Sources.daemon_tick(world.collector, 300000)
			Sources.daemon_tick(world.collector, 300999)
			Sources.daemon_tick(world.collector, 301000)
			helpers.assert_eq(#answers, 1)
			-- Somebody came back while the desktop was thinking
			world.input(301500)
			Sources.daemon_tick(world.collector, 302000)
			answers[1](false)
			helpers.assert_eq(world.seen, {})
		end)
	end)

	helpers.it("asks each desktop until one says that the screen is kept on", function()
		local run, has = Shell.run_async, Shell.has_command
		local outputs, asked = nil, nil
		Shell.has_command = function() return true end
		Shell.run_async = function(_, args, _, answer)
			asked[#asked + 1] = args[4]
			local output = outputs[#asked]
			answer({ exit_code = output and 0 or 1, stdout = output or "" })
			return true
		end
		local function heard(...)
			outputs, asked = { ... }, {}
			local result
			Sources._ask_display(function(shown) result = shown end)
			return result, #asked
		end
		local ok, err = pcall(function()
			helpers.assert_eq({ heard("(true,)") }, { true, 1 })
			helpers.assert_eq({ heard("(false,)", "(true,)") }, { true, 2 })
			helpers.assert_eq({ heard(nil, "(false,)") }, { false, 2 })
			helpers.assert_eq({ heard() }, { false, 2 })
			Shell.run_async = function() return nil, "no libuv" end
			helpers.assert_eq({ heard() }, { false, 0 })
			Shell.has_command = function() return false end
			helpers.assert_eq({ heard() }, { false, 0 })
		end)
		Shell.run_async, Shell.has_command = run, has
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("metrics choices in minutes", function()
	helpers.it("stores what the schema takes and nothing else", function()
		Fixture.with(function(fake)
			Minutes.load(fake.snapshot())
			helpers.assert_eq({ Minutes.get("idle_minutes"), Minutes.get("goal_minutes") }, { 5, 120 })
			helpers.assert_true(Minutes.set("goal_minutes", 45))
			helpers.assert_eq({ Minutes.get("goal_minutes"), fake.get("metrics.goal_minutes") }, { 45, 45 })
			for _, refused in ipairs({ 0, 1441, 2.5, "60" }) do
				helpers.assert_eq(Minutes.set("goal_minutes", refused), false, tostring(refused))
			end
			helpers.assert_eq(Minutes.get("goal_minutes"), 45)
			helpers.assert_eq(Minutes.accepts({ idle_minutes = 0, goal_minutes = 0 }), false)
			Minutes.load(require("tests.support.metrics.preferences_fixture").new().snapshot())
		end)
	end)

	helpers.it("keeps the former choice when it cannot be stored", function()
		Fixture.with(function(fake)
			Minutes.load(fake.snapshot())
			helpers.assert_eq(Minutes.set("idle_minutes", 0), false)
			helpers.assert_eq(Minutes.get("idle_minutes"), 5)
		end, { writes_fail = true })
	end)
end)
