--- tests/unit/hotstrings/engine/expander/owners/test_engine_small_owners.lua

--- ==============================================================================
--- MODULE: Small Typing Engine Owners
--- DESCRIPTION:
--- The reset after the Accessibility grant, a hotstring action, a cold category
--- load and the Karabiner control keys.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs `body` with these module doubles and a recorded logger.
local function with_doubles(name, doubles, body)
	local names = { name, "core.logger.engine.logger" }
	for module in pairs(doubles) do names[#names + 1] = module end
	helpers.with_fresh_modules(names, function()
		local logs = {}
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...) logs[#logs + 1] = level .. " " .. string.format(message, ...) end
		end })
		for module, double in pairs(doubles) do package.loaded[module] = double end
		body(require(name), logs)
	end)
end

--- Runs the Accessibility grant with every collaborator recorded.
local function with_grant(prewarmed, body)
	local steps, gate = {}, {}
	local function step(name) return function() steps[#steps + 1] = name end end
	with_doubles("hotstrings.engine.access_grant", {
		["layouts.engine.registry.emulation"] = { reset = step("layout") },
		["hotstrings.engine.expander.utils"] = { prewarm_ignored_win_watchers = function(titles, patterns)
			steps[#steps + 1] = "prewarm " .. titles .. " " .. patterns
			return prewarmed
		end },
		["keyboard.adapters.event_tap_gate"] = { on_change = function(owner, callback)
			gate.owner, gate.callback = owner, callback
		end },
	}, function(Grant, logs)
		body(Grant, { steps = steps, gate = gate, logs = logs, step = step })
	end)
end

helpers.describe("the reset after the Accessibility grant", function()
	local STATE = { ignored_window_titles = "t", ignored_window_patterns = "p" }

	helpers.it("forgets held keys and the text context, in that order", function()
		with_grant(true, function(Grant, world)
			Grant.resume(STATE, { reset = world.step("one shot") }, world.step("shift"), world.step("context"))
			helpers.assert_eq(world.steps, { "shift", "one shot", "layout", "prewarm t p", "context" })
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("leaves a paused context to its resume and says when window tracking failed", function()
		with_grant(false, function(Grant, world)
			Grant.resume({ ignored_window_titles = "t", ignored_window_patterns = "p", processing_paused = true },
				nil, world.step("shift"), world.step("context"))
			helpers.assert_eq(world.steps, { "shift", "layout", "prewarm t p" })
			helpers.assert_eq(world.logs,
				{ "warn Ignored-window tracking stays fail-closed after the Accessibility grant." })
		end)
	end)

	helpers.it("runs each time the tap gate opens on a started engine", function()
		with_grant(true, function(Grant, world)
			local started = false
			Grant.follow(function() return started end, STATE, nil, world.step("shift"), world.step("context"))
			helpers.assert_eq(world.gate.owner, "keymap")
			world.gate.callback(true)
			started = true
			world.gate.callback(false)
			helpers.assert_eq(world.steps, {})
			world.gate.callback(true)
			helpers.assert_eq(world.steps, { "shift", "layout", "prewarm t p", "context" })
		end)
	end)
end)

helpers.describe("a hotstring action", function()
	local function run(fields, answer)
		local record = { ran = {} }
		with_doubles("hotstrings.engine.action_runner", {}, function(Runner, logs)
			record.logs = logs
			Runner.run(fields, {
				timer = { after = function(delay, fn) record.delay, record.later = delay, fn end },
				workflows = { run = function(target) record.ran[#record.ran + 1] = target; return answer end },
				actions = { execute_single = function(action, source)
					record.ran[#record.ran + 1] = action .. " " .. source
					return answer
				end, get_action_parameter_spec = function() return nil end },
			})
			helpers.assert_eq(record.ran, {}, "never inside the key callback")
			record.later()
		end)
		return record
	end

	helpers.it("runs on the next turn through the gesture registry, silently when accepted", function()
		local record = run({ action = "lock_screen" }, true)
		helpers.assert_eq({ record.delay, record.ran, record.logs }, { 0, { "lock_screen hotstring" }, {} })
	end)

	helpers.it("warns when the action is refused", function()
		local record = run({ action = "lock_screen" }, false)
		helpers.assert_eq(#record.logs, 1)
		helpers.assert_contains(record.logs[1], "warn Hotstring action 'lock_screen' refused: ")
	end)
end)

helpers.describe("a cold category load", function()
	local function load(loader)
		local hotfiles, paths, record = { "before" }, {}, {}
		with_doubles("hotstrings.engine.common_hotstrings_boot", {}, function(Boot, logs)
			record.receipt = Boot.load({ load_toml = loader }, "rolls", "r.toml", { s = 1 }, hotfiles, paths)
			record.logs = logs
		end)
		record.hotfiles, record.paths = hotfiles, paths
		return record
	end

	helpers.it("records only a group the registry admitted", function()
		local seen
		local record = load(function(...) seen = { ... }; return true end)
		helpers.assert_eq(seen, { "rolls", "r.toml", { s = 1 } })
		helpers.assert_eq(record.receipt, { committed = true, complete = true, unavailable = {} })
		helpers.assert_eq({ record.hotfiles, record.paths }, { { "before", "rolls" }, { rolls = "r.toml" } })
		for _, loader in ipairs({ function() return false end, function() return "yes" end, function() error("x") end }) do
			record = load(loader)
			helpers.assert_eq(record.receipt, { committed = false, complete = false, unavailable = { "rolls" } })
			helpers.assert_eq({ record.hotfiles, record.paths }, { { "before" }, {} })
			helpers.assert_eq(record.logs,
				{ "warn Hotstring category 'rolls' is unavailable; its native source was not admitted." })
		end
	end)
end)

helpers.describe("Karabiner control keys", function()
	local function with_sentinels(scheduled, body)
		local deferred = {}
		with_doubles("hotstrings.engine.expander.control_sentinels", {
			["platform.input.synthetic_input"] = { defer_after_callback = function(_, fn)
				deferred[#deferred + 1] = fn
				return scheduled()
			end },
		}, function(Sentinels, logs) body(Sentinels, logs, deferred) end)
	end

	helpers.it("publishes a layer move that no key carried, to every listener", function()
		with_sentinels(function() return true end, function(Sentinels)
			local heard = {}
			Sentinels.set_listener("a", function(signal, flags) heard[#heard + 1] = { signal, flags } end)
			Sentinels.publish_nav_layer(true)
			Sentinels.publish_nav_layer(false)
			helpers.assert_eq(heard, { { Sentinels.NAV_LAYER_ENTERED }, { Sentinels.NAV_LAYER_EXITED } })
			Sentinels.set_listener("a", nil)
			Sentinels.publish_nav_layer(true)
			helpers.assert_eq(#heard, 2)
			helpers.assert_throws(function() Sentinels.publish_nav_layer("yes") end)
			helpers.assert_throws(function() Sentinels.set_listener("", nil) end)
			helpers.assert_throws(function() Sentinels.set_listener("a", "no") end)
		end)
	end)

	helpers.it("reports a failing listener once, again if the report could not be queued", function()
		local queued = false
		with_sentinels(function() return queued end, function(Sentinels, logs, deferred)
			Sentinels.set_listener("bad", function() error("broken", 0) end)
			Sentinels.publish_nav_layer(true)
			queued = true
			Sentinels.publish_nav_layer(true)
			Sentinels.publish_nav_layer(true)
			helpers.assert_eq(#deferred, 2)
			deferred[2]()
			helpers.assert_eq(logs, { "error Sentinel listener 'bad' failed: broken." })
			Sentinels.set_listener("bad", function() error("again", 0) end)
			Sentinels.publish_nav_layer(true)
			helpers.assert_eq(#deferred, 3)
		end)
	end)
end)
