--- tests/unit/ai/ui/menu/models/mutation_small/test_mutation_repair_offer_install.lua

--- ==============================================================================
--- MODULE: MLX Repair Offer Installations
--- DESCRIPTION:
--- The install, repair and retry transactions: what reaches the router, the
--- single running installation, the server stop before a repair, and what a
--- result notifies and restarts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.repair_offer_fixture")

local scenario, step, logged = Fixture.scenario, Fixture.step, Fixture.logged

local function started(label) return "Running the MLX " .. label .. " on the user's request…" end

local ALREADY = "An MLX installation or repair is already running."

--- Runs one installation of a mode up to the router and returns its receiver.
local function receiver(offer, world, mode)
	if mode == "repair" then
		offer.repair()
		world.stops[1](true)
	else
		offer[mode]()
	end
	return world.selects[1].done
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("MLX repair offer: installation admission", function()
	helpers.it("installs through the router with no options", scenario(function(offer, world)
		helpers.assert_eq(offer.install(), true)
		helpers.assert_eq(#world.selects, 1)
		helpers.assert_nil(world.selects[1].opts)
		helpers.assert_eq(#world.stops, 0)
		helpers.assert_eq(#world.admitted_calls, 0)
		helpers.assert_eq(logged(world, "start"), { started("installation") })
		helpers.assert_eq(logged(world, "error"), {})
	end))

	helpers.it("runs one installation at a time", scenario(function(offer, world)
		offer.install()
		helpers.assert_eq(offer.install(), false)
		helpers.assert_eq(offer.repair(), false)
		helpers.assert_eq(#world.selects, 1)
		helpers.assert_eq(#world.stops, 0)
		helpers.assert_eq(logged(world, "info"), { ALREADY, ALREADY })
		helpers.assert_eq(logged(world, "start"), { started("installation") })
	end))

	for name, setup in pairs({
		["a refusal"] = { function(world) world.select_result = false end, "false" },
		["a truthy answer"] = { function(world) world.select_result = "yes" end, "yes" },
		["a throw"] = { function(world) world.select_throws = true end, "selection refused" },
	}) do
		helpers.it("releases the slot after " .. name, scenario(function(offer, world)
			setup[1](world)
			helpers.assert_eq(offer.install(), false)
			helpers.assert_eq(logged(world, "error"),
				{ "The MLX installation was not accepted: " .. setup[2] .. "." })
			world.select_result, world.select_throws = true, false
			helpers.assert_eq(offer.install(), true)
		end))
	end

	helpers.it("retries the captured intent only", scenario(function(offer, world)
		helpers.assert_eq(offer.retry_failure(9), true)
		helpers.assert_eq(world.selects[1].opts, { failure_revision = 9 })
		helpers.assert_eq(world.admitted_calls, { { 9 }, { 9 } })
		helpers.assert_eq(logged(world, "start"), { started("retry") })
	end))

	helpers.it("retries without options when no intent was captured", scenario(function(offer, world)
		helpers.assert_eq(offer.retry_failure(nil), true)
		helpers.assert_nil(world.selects[1].opts)
		helpers.assert_eq(#world.admitted_calls, 0)
		helpers.assert_eq(logged(world, "start"), { started("retry") })
	end))

	for name, admitted in pairs({ stale = false, truthy = "yes" }) do
		helpers.it("refuses a " .. name .. " retry before anything starts", scenario(function(offer, world)
			world.admitted = admitted
			helpers.assert_eq(offer.retry_failure(3), false)
			helpers.assert_eq(#world.selects, 0)
			helpers.assert_eq(world.logs, {})
			helpers.assert_eq(offer.install(), true, "the slot was never taken")
		end))
	end

	helpers.it("retires a retry staled before the native selection", scenario(function(offer, world)
		world.admitted = function(call) return call == 1 end
		helpers.assert_eq(offer.retry_failure(3), false)
		helpers.assert_eq(#world.selects, 0)
		helpers.assert_eq(logged(world, "warn"), { "MLX failure retry retired before native selection admission." })
		helpers.assert_eq(offer.install(), true, "the slot is released")
	end))
end)





-- ==============================
-- ==============================
-- ======= 2/ Repair Stop =======
-- ==============================
-- ==============================

helpers.describe("MLX repair offer: the server stop before a repair", function()
	helpers.it("selects in repair mode only once the server stopped", scenario(function(offer, world)
		helpers.assert_eq(offer.repair(), true)
		helpers.assert_eq(#world.stops, 1)
		helpers.assert_eq(#world.selects, 0)
		helpers.assert_eq(offer.install(), false, "the pending stop holds the slot")
		world.stops[1](true)
		helpers.assert_eq(world.selects[1].opts, { repair = true })
		helpers.assert_eq(logged(world, "error"), {})
		helpers.assert_eq(logged(world, "start"), { started("repair") })
	end))

	for name, settled in pairs({ refused = false, truthy = "yes" }) do
		helpers.it("abandons a repair whose stop settles " .. name, scenario(function(offer, world)
			offer.repair()
			world.stops[1](settled, "still-listening")
			helpers.assert_eq(#world.selects, 0)
			helpers.assert_eq(logged(world, "error"),
				{ "The MLX repair was refused: the MLX server did not stop (still-listening)." })
			helpers.assert_eq(offer.install(), true)
		end))
	end

	for name, result in pairs({ ["false"] = false, truthy = "yes" }) do
		helpers.it("releases the slot when the stop is not accepted (" .. name .. ")", scenario(function(offer, world)
			world.stop_result = result
			helpers.assert_eq(offer.repair(), false)
			helpers.assert_eq(logged(world, "error"),
				{ "The MLX repair was refused: the MLX server stop was not accepted (" .. tostring(result) .. ")." })
			helpers.assert_eq(offer.install(), true)
		end))
	end

	helpers.it("releases the slot when the stop throws", scenario(function(offer, world)
		world.on_stop = function() error("stop refused", 0) end
		helpers.assert_eq(offer.repair(), false)
		helpers.assert_eq(logged(world, "error"),
			{ "The MLX repair was refused: the MLX server stop was not accepted (stop refused)." })
		helpers.assert_eq(offer.install(), true)
	end))

	helpers.it("reports a synchronous stop refusal once", scenario(function(offer, world)
		world.on_stop = function(on_settled) on_settled(false, "busy") end
		world.stop_result = false
		helpers.assert_eq(offer.repair(), false)
		helpers.assert_eq(logged(world, "error"),
			{ "The MLX repair was refused: the MLX server did not stop (busy)." })
	end))
end)





-- ==========================
-- ==========================
-- ======= 3/ Results =======
-- ==========================
-- ==========================

helpers.describe("MLX repair offer: an installation's result", function()
	for _, case in ipairs({
		{ "install", "installation", "mlx.install_done" },
		{ "repair", "repair", "mlx.repair_done" },
	}) do
		helpers.it("announces the success of " .. case[1] .. " and frees the slot", scenario(function(offer, world)
			helpers.assert_eq(receiver(offer, world, case[1])(true), true)
			helpers.assert_eq(logged(world, "success"), { "MLX " .. case[2] .. " done." })
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1].n, 3)
			helpers.assert_eq(world.notices[1][1], "T:" .. case[3])
			helpers.assert_eq(world.notices[1][2], "T:mlx.deps_step_ready")
			helpers.assert_eq(world.notices[1][3], "success")
			helpers.assert_eq(#world.deferred, 0, "no restart is registered")
			helpers.assert_eq(logged(world, "error"), {})
			helpers.assert_eq(offer.install(), true)
		end))
	end

	for _, done in ipairs({ false, "yes" }) do
		helpers.it("reports a result of " .. tostring(done) .. " as a failure", scenario(function(offer, world)
			world.failure_cause = { kind = "disk_full" }
			offer.set_resume(function() error("must not restart") end)
			helpers.assert_eq(receiver(offer, world, "install")(done), false)
			helpers.assert_eq(logged(world, "error"), { "The MLX installation failed (disk_full)." })
			helpers.assert_eq(logged(world, "success"), {})
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(offer.install(), true)
		end))
	end

	helpers.it("restarts the model on a later turn, with the restart registered at success",
		scenario(function(offer, world)
			local resumed = 0
			offer.set_resume(function() resumed = resumed + 1; return true end)
			world.notify_throws = true
			receiver(offer, world, "install")(true)
			helpers.assert_eq(resumed, 0)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "mlx_repair_offer.resume")
			offer.set_resume(nil)
			step(world)
			helpers.assert_eq(resumed, 1)
			helpers.assert_eq(logged(world, "error"), {})
		end))

	helpers.it("accepts a restart answering nothing", scenario(function(offer, world)
		offer.set_resume(function() end)
		receiver(offer, world, "install")(true)
		step(world)
		helpers.assert_eq(logged(world, "error"), {})
	end))

	for name, case in pairs({
		refuses = { function() return false end, "false" },
		throws = { function() error("no server", 0) end, "no server" },
	}) do
		helpers.it("reports a restart that " .. name, scenario(function(offer, world)
			offer.set_resume(case[1])
			receiver(offer, world, "install")(true)
			step(world)
			helpers.assert_eq(logged(world, "error"),
				{ "The MLX model did not restart after the installation: " .. case[2] .. "." })
		end))
	end
end)

helpers.describe("MLX repair offer: an installation's result (continued)", function()
	for _, refused in ipairs({ false, "yes" }) do
		helpers.it("reports a restart schedule answering " .. tostring(refused), scenario(function(offer, world)
			offer.set_resume(function() return true end)
			world.commit = refused
			helpers.assert_eq(receiver(offer, world, "install")(true), true)
			helpers.assert_eq(logged(world, "error"),
				{ "The MLX model restart could not be scheduled after the installation." })
		end))
	end
end)

return true
