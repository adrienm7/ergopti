--- tests/unit/gestures/engine/config/test_manager_switch_refusals.lua

--- ==============================================================================
--- MODULE: What the Master Switch Answers and Refuses
--- DESCRIPTION:
--- While a program binding transaction owns the configuration nothing changes;
--- otherwise the switch answers, logs and, when the touchpad is gone, ends up
--- off. Also the small answers beside it: parameter keys, prompts, listings.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local TRANSACTION = "settings.engine.preferences.program_binding_transaction"

--- The doubles of a reader over one touchpad, found while `pad.present`.
local function reader_world(pad)
	return {
		["gestures.adapters.touchpad_finder"] = {
			find = function()
				if not pad.present then return nil, "none listed" end
				return { path = "/dev/input/event9", name = "pad", max_fingers = 5 }
			end,
			read_resolution = function() return 40, 40 end,
			read_axes = function() return nil end,
		},
		["platform.input.evdev_reader"] = {
			TOUCHPAD = "touchpad",
			open = function() return true end,
			close = function() return true end,
			read_multitouch = function() return nil, "unsupported" end,
		},
	}
end

--- Runs a case with a reader whose touchpad is present.
local function with_reader(body)
	local pad = { present = true }
	World.run({ late = reader_world(pad) }, function(world) body(world, pad) end)
end

helpers.describe("master switch: its own answers", function()
	helpers.it("says it enabled and disabled, and answers true", function()
		with_reader(function(world)
			helpers.assert_eq(world.M.enable(), true)
			helpers.assert_eq(World.count(world, "info", "Gestures enabled."), 1)
			helpers.assert_eq(world.M.disable(), true)
			helpers.assert_eq(World.count(world, "info", "Gestures disabled."), 1)
			helpers.assert_eq(world.M.is_enabled(), false)
		end)
	end)

	helpers.it("ends up off when it is asked again and the touchpad is gone", function()
		with_reader(function(world, pad)
			helpers.assert_eq(world.M.enable(), true)
			helpers.assert_eq(world.M.stop_reading(), true)
			pad.present = false
			helpers.assert_eq(world.M.enable(), false)
			helpers.assert_eq(world.M.is_enabled(), false)
		end)
	end)

	helpers.it("changes nothing while a program binding transaction is pending", function()
		with_reader(function(world)
			local transaction = { pending = function() return true end, owns = function() return false end }
			package.loaded[TRANSACTION] = transaction
			helpers.assert_eq(world.M.set_action("tap_3", "enter"), false)
			helpers.assert_eq(world.M.enable(), false)
			helpers.assert_eq(world.M.is_reading(), false)
			helpers.assert_eq(world.M.is_enabled(), false)
			package.loaded[TRANSACTION] = nil
			helpers.assert_eq(world.M.enable(), true)
			package.loaded[TRANSACTION] = transaction
			helpers.assert_eq(world.M.disable(), false)
			helpers.assert_eq(world.M.is_enabled(), true)
			helpers.assert_eq(world.M.is_reading(), true)
		end)
	end)
end)

--- Runs a case whose reader calls `during(manager)` while the switch moves it.
local function reentering(during, body)
	local pad, hooks, answers = { present = true }, {}, {}
	local world_of
	local ports = reader_world(pad)
	for module, port in pairs({ ["gestures.adapters.touchpad_finder"] = "find",
		["platform.input.evdev_reader"] = "close" }) do
		local real = ports[module][port]
		ports[module][port] = function(...)
			if hooks[port] then answers[#answers + 1] = during[port](world_of.M) end
			return real(...)
		end
	end
	World.run({ late = ports }, function(world)
		world_of = world
		body(world.M, hooks, answers)
	end)
end

helpers.describe("master switch: asked again from inside its own move", function()
	helpers.it("is not switched off while it is being switched on", function()
		reentering({ find = function(manager) return manager.disable() end }, function(manager, hooks, answers)
			hooks.find = true
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(manager.is_enabled(), true)
		end)
	end)

	helpers.it("is not switched on while it is being switched off", function()
		reentering({ close = function(manager) return manager.enable() end }, function(manager, hooks, answers)
			helpers.assert_eq(manager.set_enabled(true), true)
			hooks.close = true
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)

	helpers.it("stays on when asked again while a transaction owns the configuration", function()
		with_reader(function(world)
			helpers.assert_eq(world.M.enable(), true)
			package.loaded[TRANSACTION] = { pending = function() return true end,
				owns = function() return false end }
			helpers.assert_eq(world.M.enable(), false)
			helpers.assert_eq(world.M.is_enabled(), true)
		end)
	end)

	helpers.it("takes no assignment while a scope rollback is pending", function()
		local path = os.tmpname()
		local scope = { new = function()
			return { apply = function() return false, "refused" end, pending = function() return true end,
				retry_restore = function() return false end }
		end }
		local ok, failure = pcall(World.run, { late = { ["gestures.engine.scope"] = scope },
			init = { persist = true, config_path = path } }, function(world)
			helpers.assert_eq(world.M.apply_scope("clear"), false)
			helpers.assert_eq(world.M.set_action("tap_3", "enter"), false)
			helpers.assert_eq(world.M.get_action("tap_3"), "none")
		end)
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("master switch: the answers beside it", function()
	helpers.it("answers two nils for a key that names no parameter", function()
		World.run({}, function(world)
			for _, key in ipairs({ 12, "tap_3__enter" }) do
				helpers.assert_eq(select("#", world.M.split_action_parameter_key(key)), 2)
			end
		end)
	end)

	helpers.it("gives an action run without a binding no other binding's value", function()
		World.run({}, function(world)
			local snapshot = world.M.capture_scope_state()
			snapshot.parameters.mutated__open_url = "https://ergopti.fr"
			helpers.assert_eq(world.M.apply_scope_state(snapshot), true)
			helpers.assert_eq(world.M.get_action_parameter(nil, "open_url"), "")
		end)
	end)

	helpers.it("lists the vision backends one per line in the prompt", function()
		World.run({}, function(world)
			local choices = require("ai.engine.prediction.vision_request").backend_choices()
			helpers.assert_true(#choices > 1)
			local lines = {}
			for _, choice in ipairs(choices) do lines[#lines + 1] = choice.value .. " — " .. choice.label end
			local action
			for id, kind in pairs(world.M.ACTION_PARAMETER_SPECS) do
				if kind == "llm_vision" then action = id end
			end
			local prompt = world.M.get_action_parameter_prompt(action)
			helpers.assert_true(prompt:find(table.concat(lines, "\n"), 1, true) ~= nil, prompt)
		end)
	end)

	helpers.it("lists the no-op once, even when the daemon injects a handler for it", function()
		World.run({ init = { action_handlers = { none = function() end } } }, function(world)
			local count = 0
			for _, id in ipairs(world.M.runnable_action_ids()) do
				if id == "none" then count = count + 1 end
			end
			helpers.assert_eq(count, 1)
		end)
	end)
end)
