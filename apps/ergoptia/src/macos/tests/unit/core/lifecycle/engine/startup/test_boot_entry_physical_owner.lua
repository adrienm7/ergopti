--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_physical_owner.lua

--- ==============================================================================
--- MODULE: Root Teardown Physical History Tests
--- DESCRIPTION:
--- A loaded physical history session must retire while the modules it accounts
--- into are still alive. The teardown goes on only once the session proves it
--- retired, and keeps refusing after an owner that changed or misbehaved.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local SESSION = "metrics.engine.capture.physical_history_session"
local KEYMAP_STOP = "hotstrings.engine.expander.stop"

--- A driver whose session answers `script.retired()` and `script.stop(done)`.
local function booted(script, modules)
	local session = {
		stop = function(done)
			script.done = done
			if script.stop then return script.stop(done) end
			return true
		end,
		retired = function() return script.retired() end,
	}
	local world = World.booted({ preload = { [SESSION] = session }, modules = modules })
	world.journal, world.logs, world.timers, world.ready = {}, {}, {}, {}
	return world
end

local function pass(world, ready)
	if ready == nil then
		ready = function(settled)
			world.ready[#world.ready + 1] = settled
			return true
		end
	end
	return world.coordinator.teardown("reload", ready or nil)
end

--- A session still running until `script.stopped` is set.
local function running(extra)
	local script = { retired = nil, stopped = false }
	script.retired = function() return script.stopped end
	for key, value in pairs(extra or {}) do script[key] = value end
	return script
end

helpers.describe("root teardown: physical history", function()
	helpers.it("goes on at once when the session already retired", function()
		local world = booted({ retired = function() return true end })
		local accepted, state = pass(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, nil)
		helpers.assert_eq(world:called(SESSION .. ".stop"), false)
		helpers.assert_true(world:called(KEYMAP_STOP))
	end)

	helpers.it("stops a running session and proves retirement after its callback unwinds", function()
		local script = running()
		local world = booted(script)
		local accepted, state = pass(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, "pending")
		helpers.assert_eq(world:called(KEYMAP_STOP), false)
		helpers.assert_eq(select(2, pass(world)), "pending")
		helpers.assert_eq(#world:calls(SESSION .. ".stop"), 1)

		helpers.assert_eq(script.done(true), true)
		helpers.assert_eq(#world.ready, 0, "not ready inside the owner's own callback")
		helpers.assert_eq(script.done(true), false, "a second callback is ignored")
		script.stopped = true
		world:run_timers()
		helpers.assert_eq(#world.ready, 1)
		helpers.assert_eq(world.ready[1], true)
		accepted, state = pass(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, nil)
		helpers.assert_true(world:called(KEYMAP_STOP))
		helpers.assert_eq(#world:calls(SESSION .. ".stop"), 1)
	end)

	helpers.it("waits for a callback the owner makes while it is being stopped", function()
		local script = running()
		script.stop = function(done)
			done(true)
			return false
		end
		local world = booted(script)
		local accepted, state = pass(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(state, "pending")
		script.stopped = true
		world:run_timers()
		helpers.assert_eq(world.ready[1], true)
	end)
end)

helpers.describe("root teardown: a physical session that does not retire", function()
	for _, case in ipairs({
		{ name = "the owner reports it did not stop", answer = false, stopped = true },
		{ name = "it is still running after its callback", answer = true, stopped = false },
	}) do
		helpers.it("stays refused when " .. case.name, function()
			local script = running()
			local world = booted(script)
			pass(world)
			script.done(case.answer)
			script.stopped = case.stopped
			world:run_timers()
			helpers.assert_eq(#world.ready, 1)
			helpers.assert_eq(world.ready[1], false)
			helpers.assert_eq(pass(world), false)
			helpers.assert_eq(world:called(KEYMAP_STOP), false)
		end)
	end

	helpers.it("stays refused when the readiness callback rejects the proof", function()
		local script = running()
		local world = booted(script)
		pass(world, function() return false end)
		script.done(true)
		script.stopped = true
		world:run_timers()
		helpers.assert_eq(pass(world), false)
	end)

	helpers.it("refuses a stop that answers false", function()
		local script = running()
		script.stop = function() return false end
		local world = booted(script)
		helpers.assert_eq(pass(world), false)
		helpers.assert_true(world:logged("error", "Physical teardown stop was refused") ~= nil)
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(#world:calls(SESSION .. ".stop"), 1)
		helpers.assert_eq(world:called(KEYMAP_STOP), false)
	end)

	helpers.it("refuses a stop that raises", function()
		local script = running()
		script.stop = function() error("tap gone") end
		local world = booted(script)
		helpers.assert_eq(pass(world), false)
		helpers.assert_true(world:logged("error", "Physical teardown stop was refused") ~= nil)
	end)

	helpers.it("needs a readiness callback to stop a running session", function()
		local world = booted(running())
		helpers.assert_eq(pass(world, false), false)
		helpers.assert_eq(world:called(SESSION .. ".stop"), false)
	end)

	for _, answer in ipairs({
		{ name = "raises", retired = function() error("broken") end },
		{ name = "is not a boolean", retired = function() return "yes" end },
	}) do
		helpers.it("stays refused when the retirement query " .. answer.name, function()
			local world = booted({ retired = answer.retired })
			helpers.assert_eq(pass(world), false)
			helpers.assert_eq(pass(world), false)
			helpers.assert_eq(#world:calls(SESSION .. ".retired"), 1)
			helpers.assert_eq(world:called(KEYMAP_STOP), false)
		end)
	end
end)

helpers.describe("root teardown: a physical session that changes", function()
	helpers.it("refuses when the session was replaced while it was stopping", function()
		local script = running()
		local world = booted(script)
		pass(world)
		world.loaded[SESSION] = { stop = function() end, retired = function() return true end }
		script.done(true)
		helpers.assert_eq(world.ready[1], false)
		helpers.assert_eq(pass(world), false)
	end)

	helpers.it("cancels its continuation when the stop replaced the session", function()
		local script = running()
		local world
		script.stop = function(done)
			done(true)
			world.loaded[SESSION] = { stop = function() end, retired = function() return true end }
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(world.ready[1], false)
		helpers.assert_true(world:called("core.events.timer_scheduler.cancel"))
		world.ready = {}
		world:run_timers()
		helpers.assert_eq(#world.ready, 0, "the canceled continuation never answers")
	end)

	helpers.it("refuses a session loaded after the teardown found none", function()
		local world = World.booted({ modules = { ["gestures.engine"] = {
			stop = function() return false end,
		} } })
		helpers.assert_eq(world.coordinator.teardown("reload", function() return true end), false)
		world.loaded[SESSION] = { stop = function() end, retired = function() return true end }
		world.journal = {}
		helpers.assert_eq(world.coordinator.teardown("reload", function() return true end), false)
		helpers.assert_eq(world:called("gestures.engine.stop"), false)
	end)

	for _, missing in ipairs({ "stop", "retired" }) do
		helpers.it("refuses a session without its " .. missing .. " port", function()
			local session = { stop = function() return true end, retired = function() return true end }
			session[missing] = nil
			local world = World.booted({ preload = { [SESSION] = session } })
			world.journal = {}
			helpers.assert_eq(world.coordinator.teardown("reload", function() return true end), false)
			helpers.assert_true(world:logged("error", "loaded owner ports are unavailable") ~= nil)
			helpers.assert_eq(world:called(KEYMAP_STOP), false)
		end)
	end
end)

helpers.describe("root teardown: a physical session without its ports", function()
	helpers.it("refuses a session module that is not a table", function()
		local world = World.booted()
		world.loaded[SESSION] = true
		world.journal = {}
		helpers.assert_eq(world.coordinator.teardown("reload", function() return true end), false)
		helpers.assert_eq(world:called(KEYMAP_STOP), false)
	end)

	for _, case in ipairs({
		{ name = "the continuation cannot be scheduled",
			after = function(_, fn) return { fn = fn }, false end },
		{ name = "the scheduler gives no handle", after = function() return nil, true end },
		{ name = "the scheduler raises", after = function() error("no timers") end },
	}) do
		helpers.it("stays refused when " .. case.name, function()
			local script = running()
			local after = case.after
			local world = World.booted({ preload = { [SESSION] = {
				stop = function(done)
					script.done = done
					return true
				end,
				retired = function() return script.retired() end,
			} } })
			-- The teardown captured the port at boot; only that port can refuse it
			local refusing = World.booted({ modules = { ["core.events.timer_scheduler"] = { after = after } },
				preload = { [SESSION] = world.loaded[SESSION] } })
			refusing.ready = {}
			pass(refusing)
			helpers.assert_eq(script.done(true), false)
			helpers.assert_eq(refusing.ready[1], false)
			helpers.assert_eq(pass(refusing), false)
		end)
	end

	helpers.it("stays refused when the continuation timer cannot be canceled", function()
		local script = running()
		local session = { stop = function(done)
			script.done = done
			return true
		end, retired = function() return script.retired() end }
		local world = World.booted({ preload = { [SESSION] = session }, modules = {
			["core.events.timer_scheduler"] = { cancel = function() return false end },
		} })
		world.ready = {}
		pass(world)
		script.done(true)
		script.stopped = true
		world:run_timers()
		helpers.assert_eq(world.ready[1], false)
	end)
end)
