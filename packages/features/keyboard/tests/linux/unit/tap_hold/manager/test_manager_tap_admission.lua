--- tests/unit/keyboard/tap_hold/manager/test_manager_tap_admission.lua

--- ==============================================================================
--- MODULE: Which Taps The Manager Still Runs (Linux)
--- DESCRIPTION:
--- A tap runs its action under the configuration that asked for it. A pair's
--- tap also asks the pair source. Whatever changes before the action, or while
--- the action is announced in the log, stops it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")

local LOG = "tap_hold.engine.manager"
local PAIR = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
local PAIR_BINDING = "combination__caps_lock_then_tab"
local BINDINGS = { "tap_hold__left_shift", PAIR_BINDING }

--- Runs `body` with the function a tap goes through and what is logged.
local function running(body)
	World.session({ config = PAIR, action_names = { "copy", "paste" } }, function(s, world)
		World.listening(LOG, function(said) body(s, world, said) end)
	end)
end

--- Runs `change` when the action is announced.
local function on_announce(change, body)
	local Logger = require("core.logger.engine.shim")
	local debug = Logger.debug
	Logger.debug = function(tag, ...)
		debug(tag, ...)
		if tag == LOG then
			Logger.debug = debug
			change()
		end
	end
	local ok, answer = pcall(body)
	Logger.debug = debug
	if not ok then error(answer, 0) end
	return answer
end

local function cases()
	helpers.it("tells CapsWord of each action it runs", function()
		running(function(s, world)
			local told = {}
			World.with_modules({ ["shortcuts.engine.caps_word_auto_off"] = { tell_action = function(action)
				told[#told + 1] = action
			end } }, function()
				helpers.assert_eq(world.tap("paste", BINDINGS[1]), true)
				helpers.assert_eq(world.tap("copy", PAIR_BINDING), true)
			end)
			helpers.assert_eq(told, { "paste", "copy" })
			helpers.assert_eq(s.actions, { { "paste", BINDINGS[1] }, { "copy", PAIR_BINDING } })
		end)
	end)

	helpers.it("tells the hotstrings of the text a one-shot typed, and only of that", function()
		running(function(s, world, said)
			local told, answer = {}, { ok = true }
			assert(World.restart(s, { on_text_injected = function(text) told[#told + 1] = text end }))
			World.with_modules({ ["hotstrings.engine.injector"] = { inject = function() return answer end } }, function()
				helpers.assert_eq(world.tap({ type_text = "Æ" }), true)
				helpers.assert_eq(told, { "Æ" })
				answer = true
				helpers.assert_eq(world.tap({ type_text = "Œ" }), false, "an answer that says nothing of the device")
			end)
			helpers.assert_eq(told, { "Æ" })
			helpers.assert_eq(said[#said], "error The one-shot Shift could not type its result: true.")
		end)
	end)

	helpers.it("announces no tap once stopped or paused", function()
		for _, stop in ipairs({ "_reset_for_test", "set_paused" }) do
			running(function(s, world, said)
				s.manager[stop](true)
				for index = #said, 1, -1 do said[index] = nil end
				for _, binding in ipairs(BINDINGS) do helpers.assert_eq(world.tap("paste", binding), false, stop) end
				helpers.assert_eq({ said, s.actions }, { {}, {} }, stop)
			end)
		end
	end)

	helpers.it("announces no pair's tap the pair source does not admit", function()
		running(function(s, world, said)
			local callable = setmetatable({}, { __call = function() return true end })
			for _, guard in ipairs({ function() return nil end, function() return callable end, function() error("gone", 0) end,
				function() return function() return false end end, function() return function() error("gone", 0) end end,
				false }) do
				local restore = World.replace(s.owner, "capture_runtime", guard)
				local answer = world.tap("copy", PAIR_BINDING)
				restore()
				helpers.assert_eq({ answer, said, s.actions }, { false, {}, {} })
			end
			helpers.assert_eq(world.tap("copy", PAIR_BINDING), true)
		end)
	end)

	helpers.it("runs nothing whose configuration changed while it was announced", function()
		for _, binding in ipairs(BINDINGS) do
			running(function(s, world)
				local manager = s.manager
				for name, change in pairs({
					game = function() manager.set_game(true); manager.set_game(false) end,
					pause = function() manager.set_paused(true) end,
					reload = function() assert(manager.reload()) end,
				}) do
					local answer = on_announce(change, function() return world.tap("paste", binding) end)
					helpers.assert_eq({ answer, s.actions }, { false, {} }, binding .. " " .. name)
					manager.set_paused(false)
				end
				local answer = on_announce(function() manager._reset_for_test() end,
					function() return world.tap("paste", binding) end)
				helpers.assert_eq({ answer, s.actions }, { false, {} }, binding .. " stop")
			end)
		end
	end)
end

helpers.describe("tap-hold manager: which taps still run (manager-tap-admission)", cases)
