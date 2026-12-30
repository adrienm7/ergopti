--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_lease.lua

--- ==============================================================================
--- MODULE: Root Lease Revocation Tests
--- DESCRIPTION:
--- The remap lease this state holds is revoked before anything else stops. The
--- coordinator must hear one exact answer: fenced, refused, or nothing to fence.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CONTROLLER = "keyboard.adapters.karabiner.lease_controller"
local ENGINE = "keyboard.engine"

--- A driver holding an active lease, with the given engine and controller.
local function booted(engine, controller, options)
	local fields = {
		is_initialized = function() return true end,
		status = function() return "active" end,
		stop = function(_, finish) finish(true, "controller-stopped"); return true end,
	}
	for key, value in pairs(controller or {}) do fields[key] = value end
	local modules = { [CONTROLLER] = fields, [ENGINE] = engine }
	local world = World.booted({ modules = modules, refuse = options and options.refuse })
	world.journal, world.logs = {}, {}
	return world
end

--- Asks for the lease as the coordinator does.
local function request(world, on_done)
	local answers = {}
	local accepted = world.coordinator.request_lease("probe", on_done == nil and function(ok, detail)
		answers[#answers + 1] = { ok = ok, detail = detail }
	end or on_done or nil)
	return accepted, answers
end

local function assert_answer(accepted, answers, expected_accepted, ok, detail)
	helpers.assert_eq(accepted, expected_accepted)
	helpers.assert_eq(#answers, 1)
	helpers.assert_eq(answers[1].ok, ok)
	if detail then helpers.assert_eq(answers[1].detail, detail) end
end

helpers.describe("root lease revocation: nothing to fence", function()
	helpers.it("answers for a controller that did not load", function()
		local world = booted(nil, nil, { refuse = { [CONTROLLER] = true } })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "controller-unavailable-no-generation")
	end)

	helpers.it("answers for a controller that was never initialized", function()
		local world = booted(nil, { is_initialized = function() return false end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "controller-uninitialized-no-generation")
		helpers.assert_eq(world:called(CONTROLLER .. ".stop"), false)
		helpers.assert_eq(world:called(CONTROLLER .. ".status"), false)
	end)

	helpers.it("answers for a controller whose phase is uninitialized", function()
		local world = booted(nil, { is_initialized = World.ABSENT, status = function() return "uninitialized" end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "controller-uninitialized-no-generation")
		helpers.assert_eq(world:called(ENGINE .. ".revoke"), false)
	end)

	for _, case in ipairs({
		{ port = "is_initialized", detail = "lease-init-status-failed" },
		{ port = "status", detail = "lease-status-failed" },
	}) do
		helpers.it("refuses when " .. case.port .. " raises", function()
			local world = booted(nil, { [case.port] = function() error("broken") end })
			local accepted, answers = request(world)
			assert_answer(accepted, answers, false, false, case.detail)
		end)
	end
end)

helpers.describe("root lease revocation through the engine", function()
	helpers.it("passes the reason and reports the engine's answer", function()
		local world = booted({ revoke = function(_, finish) finish(true, "revoked"); return true end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "revoked")
		helpers.assert_eq(world:calls(ENGINE .. ".revoke")[1][1], "probe")
		helpers.assert_eq(world:called(CONTROLLER .. ".stop"), false)
	end)

	helpers.it("reports a fence that failed at once", function()
		local world = booted({ revoke = function(_, finish) finish(false, "nack"); return true end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, false, false, "nack")
	end)

	helpers.it("answers once even when the engine answers twice", function()
		local world = booted({ revoke = function(_, finish)
			finish(true, "first")
			finish(false, "second")
			return true
		end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "first")
		helpers.assert_true(world:logged("warn", "Duplicate root lease-revocation") ~= nil)
	end)

	helpers.it("answers a rejection the engine did not report", function()
		local world = booted({ revoke = function() return false end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, false, false, "module-rejected")
	end)

	helpers.it("waits for an accepted revocation", function()
		local later
		local world = booted({ revoke = function(_, finish) later = finish; return true end })
		local accepted, answers = request(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(#answers, 0)
		later(true, "late")
		helpers.assert_eq(answers[1].detail, "late")
	end)

	helpers.it("accepts a request that gave no callback", function()
		local world = booted({ revoke = function(_, finish) finish(true); return true end })
		helpers.assert_eq(request(world, false), true)
		helpers.assert_eq(world:logged("error", "callback failed"), nil)
	end)

	helpers.it("logs a completion callback that raises", function()
		local world = booted({ revoke = function(_, finish) finish(true); return true end })
		helpers.assert_eq(request(world, function() error("lost") end), true)
		helpers.assert_true(world:logged("error", "Root lease revocation callback failed") ~= nil)
	end)
end)

helpers.describe("root lease revocation falls back to the controller", function()
	local raising = { revoke = function() error("engine broken") end }

	helpers.it("stops the controller when the engine raises", function()
		local world = booted(raising)
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "controller-stopped")
		helpers.assert_eq(world:calls(CONTROLLER .. ".stop")[1][1], "probe_fallback")
		helpers.assert_true(world:logged("error", "using the controller fallback") ~= nil)
	end)

	helpers.it("stops the controller of an engine without revoke", function()
		local world = booted({ revoke = World.ABSENT })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, true, true, "controller-stopped")
	end)

	for _, case in ipairs({
		{ name = "the controller has no stop", stop = World.ABSENT, detail = "controller-stop-unavailable" },
		{ name = "the stop raises", stop = function() error("broken") end, detail = "controller-stop-raised" },
		{ name = "the stop is rejected", stop = function() return false end, detail = "controller-stop-rejected" },
	}) do
		helpers.it("refuses when " .. case.name, function()
			local world = booted(raising, { stop = case.stop })
			local accepted, answers = request(world)
			assert_answer(accepted, answers, false, false, case.detail)
		end)
	end

	helpers.it("waits for an accepted stop", function()
		local world = booted(raising, { stop = function() return true end })
		local accepted, answers = request(world)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(#answers, 0)
	end)

	helpers.it("keeps the answer a stop gave before it returned", function()
		for _, after in ipairs({ function() return false end, function() error("late") end }) do
			local world = booted(raising, { stop = function(_, finish)
				finish(true, "done first")
				return after()
			end })
			local accepted, answers = request(world)
			helpers.assert_eq(answers[1].ok, true)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(world:logged("warn", "Duplicate"), nil)
			helpers.assert_true(accepted ~= nil)
		end
	end)

	helpers.it("reports a fallback fence that failed at once", function()
		local world = booted(raising, { stop = function(_, finish) finish(false, "held"); return true end })
		local accepted, answers = request(world)
		assert_answer(accepted, answers, false, false, "held")
	end)
end)
