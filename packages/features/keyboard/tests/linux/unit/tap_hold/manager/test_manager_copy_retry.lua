--- tests/unit/keyboard/tap_hold/manager/test_manager_copy_retry.lua

--- ==============================================================================
--- MODULE: The Second Try Of A Tap-Hold Copy (Linux)
--- DESCRIPTION:
--- A copy the clipboard did not see is sent once more, on a timer, and the user
--- is told when that was not enough. Another copy, a pause, a keystroke or a
--- new configuration takes the second try back; another action does not.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")

local LOG = "tap_hold.engine.manager"
local PAIR = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
local PAIR_BINDING = "combination__caps_lock_then_tab"

--- Runs `body` over a clipboard that never moves and timers fired by hand.
local function running(options, body)
	local run = { timers = {}, canceled = {}, notices = {}, armed = true }
	local RealCopy = require("keyboard.engine.tap_copy")
	local doubles = {
		["clipboard.adapters.clipboard"] = { change_counter = function() return 100 end },
		["core.events.timer_scheduler"] = {
			after = function(seconds, callback)
				local handle = { armed = run.armed, seconds = seconds, fire = callback }
				run.timers[#run.timers + 1] = handle
				return handle
			end,
			cancel = function(handle) run.canceled[#run.canceled + 1] = handle; return true end,
		},
		["platform.system.notifier"] = { send = function(text, how)
			run.notices[#run.notices + 1] = { text, how.level }
			if run.notify then return run.notify() end
			return true
		end },
		["keyboard.engine.tap_copy"] = { new = function(ports)
			run.ports = ports
			return RealCopy.new(ports)
		end },
	}
	local given = { action_names = { "copy", "paste" }, config = options.config, copies_once = options.copies_once,
		capture_copy_owner = options.capture_copy_owner or function() return { current = function() return true end } end,
		on_generic_action = function(_, action, binding) if run.execute then return run.execute(action, binding) end return true end }
	World.with_modules(doubles, function()
		World.session(given, function(s, world)
			World.listening(LOG, function(said) body(s, run, world, said) end)
		end)
	end)
end

--- Fires the newest timer.
local function fire(run) run.timers[#run.timers].fire() end

local function retry_cases()
	helpers.it("sends a copy the clipboard did not see once more, after the shared delay", function()
		running({}, function(s, run, world)
			helpers.assert_eq(world.tap("copy", "tap_hold__left_shift"), true)
			helpers.assert_eq(#run.timers, 1)
			helpers.assert_eq(run.timers[1].seconds, require("core.timing.engine.timings").ms("tap_hold", "copy_verify_ms") / 1000)
			fire(run)
			helpers.assert_eq(s.actions, { { "copy", "tap_hold__left_shift" }, { "copy", "tap_hold" } })
		end)
	end)

	helpers.it("sends a pair's copy once more too", function()
		running({ config = PAIR }, function(s, run, world)
			helpers.assert_eq(world.tap("copy", PAIR_BINDING), true)
			fire(run)
			helpers.assert_eq(s.actions, { { "copy", PAIR_BINDING }, { "copy", "tap_hold" } })
		end)
	end)

	helpers.it("checks no other action, and leaves a waiting copy to its second try", function()
		running({}, function(s, run, world)
			helpers.assert_eq(world.tap("copy"), true)
			helpers.assert_eq(world.tap("paste"), true)
			helpers.assert_eq({ #run.timers, #run.canceled }, { 1, 0 })
			fire(run)
			helpers.assert_eq(s.actions, { { "copy", "tap_hold" }, { "paste", "tap_hold" }, { "copy", "tap_hold" } })
		end)
	end)

	helpers.it("takes the second try back on a keystroke, a pause, or a copy in a terminal", function()
		local terminal = false
		local takes_back = {
			function(s) s.manager.observe_copy_activity() end,
			function(s) s.manager.set_paused(true) end,
			function(_, world) terminal = true; world.tap("copy") end,
		}
		for index, take_back in ipairs(takes_back) do
			running({ copies_once = function() return terminal end }, function(s, run, world)
				world.tap("copy")
				take_back(s, world)
				local sent = #s.actions
				helpers.assert_eq(#run.timers, 1)
				fire(run)
				helpers.assert_eq(#s.actions, sent, tostring(index))
			end)
		end
	end)

	helpers.it("sends no second copy without a function that names the field", function()
		local callable = setmetatable({}, { __call = function() return { current = function() return true end } end })
		running({ capture_copy_owner = callable }, function(s, run, world)
			world.tap("copy")
			fire(run)
			helpers.assert_eq(#s.actions, 1)
		end)
	end)

	helpers.it("says a copy that failed, and tries it no more", function()
		running({}, function(s, run, world, said)
			run.execute = function() error("boom", 0) end
			helpers.assert_eq(world.tap("copy"), false)
			helpers.assert_eq({ said[#said], #run.timers }, { "error Tap action 'copy' failed: boom.", 0 })
			run.execute = function() return false end
			helpers.assert_eq(world.tap("copy"), false)
			helpers.assert_eq({ #run.timers, #s.actions }, { 0, 2 })
		end)
	end)
end

local function port_cases()
	helpers.it("sends the second copy only for the start, the executor and the pause it was made in", function()
		running({}, function(s, run)
			local send = run.ports.send_copy
			helpers.assert_eq(send(), true)
			run.execute = function() return false end
			helpers.assert_eq(send(), false)
			run.execute = function() error("boom", 0) end
			helpers.assert_eq(send(), false)
			run.execute = nil
			local sent = #s.actions
			s.manager.set_paused(true)
			helpers.assert_eq(send(), false, "paused")
			s.manager.set_paused(false)
			helpers.assert_eq({ send(), #s.actions }, { true, sent + 1 })
			s.manager._reset_for_test()
			helpers.assert_eq(send(), false, "stopped")
			local other = 0
			assert(World.restart(s, { execute_action = function() other = other + 1 end }))
			helpers.assert_eq({ send(), #s.actions, other }, { false, sent + 1, 0 }, "started again")
			helpers.assert_eq({ run.ports.send_copy(), other }, { true, 1 })
		end)
	end)

	helpers.it("gives the check a timer only when it runs, and takes it back", function()
		running({}, function(_, run)
			local handle = run.ports.after(250, function() end)
			helpers.assert_eq({ handle == run.timers[1], handle.seconds }, { true, 0.25 })
			run.ports.cancel(handle)
			helpers.assert_true(run.canceled[1] == handle)
			run.armed = false
			helpers.assert_nil(run.ports.after(250, function() end))
		end)
	end)

	helpers.it("tells the user a copy failed, and logs a notice that did not go out", function()
		running({}, function(_, run, _, said)
			run.ports.warn_user()
			helpers.assert_eq(run.notices, { { require("core.i18n.engine.i18n").get("notify.tap_hold.copy_failed"), "warning" } })
			helpers.assert_eq(said, {})
			run.notify = function() return false end
			run.ports.warn_user()
			run.notify = function() error("no bus", 0) end
			run.ports.warn_user()
			local head = "error Copy failure notice was not delivered: "
			helpers.assert_eq(said, { head .. "false.", head .. "no bus." })
			run.notify = function() return nil end
			run.ports.warn_user()
			helpers.assert_eq(#said, 2)
			run.ports.log("info", "checked %d", 3)
			helpers.assert_eq(said[3], "info checked 3")
		end)
	end)

	helpers.it("hears a keystroke before it is started", function()
		running({}, function(s, run)
			s.manager._reset_for_test()
			s.manager.observe_copy_activity()
			helpers.assert_eq(#run.timers, 0)
		end)
	end)
end

helpers.describe("tap-hold manager: a copy's second try (manager-copy-retry)", retry_cases)
helpers.describe("tap-hold manager: what the copy check asks of it (manager-copy-retry)", port_cases)
