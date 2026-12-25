--- tests/unit/ai/ui/menu/models/mutation_small/test_mutation_repair_offer_dialogs.lua

--- ==============================================================================
--- MODULE: MLX Repair Offer Dialogs
--- DESCRIPTION:
--- The exact dialog each failure cause gets, what each button runs, and how a
--- dialog is scheduled, kept single and reset.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.repair_offer_fixture")

local scenario, present, step, logged = Fixture.scenario, Fixture.present, Fixture.step, Fixture.logged
local VENV, LOG_PATH = Fixture.VENV, Fixture.LOG_PATH

--- Asserts the arguments of the one native alert shown.
local function assert_alert(world, expected)
	helpers.assert_eq(#world.dialogs, 1)
	local args = world.dialogs[1]
	helpers.assert_eq(args.n, #expected)
	for index = 1, #expected do helpers.assert_eq(args[index], expected[index]) end
end

local function notice(title, body) return { title, body, "T:common.ok" } end

local function repair_alert(body)
	return { "T:mlx.repair_title", body or "BODY", "T:mlx.repair_button", "T:common.later", "warning" }
end

local function reveal_alert(body)
	return { "T:mlx.repair_title", body, "T:mlx.repair_reveal", "T:common.later", "warning" }
end

local function offering(action, kind)
	return "Offering the MLX " .. action .. " action for a " .. kind .. " failure."
end

--- Ends one installation on a given failure kind, then clears the journal.
local function fail_an_installation(offer, world, kind)
	helpers.assert_eq(offer.install(), true)
	world.failure_cause = { kind = kind }
	helpers.assert_eq(world.selects[1].done(false), false)
	world.logs = {}
end





-- =================================
-- =================================
-- ======= 1/ Public Surface =======
-- =================================
-- =================================

helpers.describe("MLX repair offer: public surface and scheduling", function()
	helpers.it("publishes the network settings pane and the opener", scenario(function(offer)
		helpers.assert_eq(offer.NETWORK_SETTINGS_URL,
			"x-apple.systempreferences:com.apple.Network-Settings.extension")
		helpers.assert_eq(offer.OPEN_BIN, "/usr/bin/open")
	end))

	helpers.it("accepts a function or nil as registrations and refuses anything else", scenario(function(offer)
		offer.set_alternative(function() end)
		offer.set_alternative(nil)
		offer.set_resume(function() end)
		offer.set_resume(nil)
		for _, value in ipairs({ false, "fn", {} }) do
			local ok, err = pcall(offer.set_alternative, value)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": mlx_repair_offer.set_alternative: a function or nil is required")
			ok, err = pcall(offer.set_resume, value)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": mlx_repair_offer.set_resume: a function or nil is required")
		end
	end))

	helpers.it("defers one dialog with no delay and shows the newest cause", scenario(function(offer, world)
		helpers.assert_eq(offer.offer({ kind = "first", repairable = true }), true)
		helpers.assert_eq(offer.offer({ kind = "second", repairable = true }), true)
		helpers.assert_eq(#world.deferred, 1)
		helpers.assert_eq(world.deferred[1].delay, 0)
		helpers.assert_eq(world.deferred[1].label, "mlx_repair_offer.present")
		helpers.assert_eq(#world.dialogs, 0, "nothing is shown inside the caller's stack")
		step(world)
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_eq(world.describes[1].cause.kind, "second")
		helpers.assert_eq(offer.offer({ kind = "third", repairable = true }), true)
		helpers.assert_eq(#world.deferred, 1, "the run dialog releases the schedule")
	end))

	for _, refused in ipairs({ false, "yes" }) do
		helpers.it("reports a refused schedule (" .. tostring(refused) .. ") and retries later",
			scenario(function(offer, world)
				world.commit = refused
				helpers.assert_eq(offer.offer({ kind = "exit" }), false)
				helpers.assert_eq(logged(world, "error"), { "The MLX repair dialog could not be scheduled." })
				world.commit, world.deferred = true, {}
				helpers.assert_eq(offer.offer({ kind = "exit" }), true)
				helpers.assert_eq(#world.deferred, 1)
			end))
	end

	helpers.it("shows only one modal at a time and accepts the next one afterwards", scenario(function(offer, world)
		world.during_dialog = function()
			world.during_dialog = nil
			present(offer, world, { kind = "other", repairable = true })
		end
		present(offer, world, { kind = "exit", repairable = true })
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_eq(logged(world, "info"), {
			"An MLX repair dialog is already open; this failure is only logged.",
			"MLX repair declined (exit).",
		})
		present(offer, world, { kind = "exit", repairable = true })
		helpers.assert_eq(#world.dialogs, 2)
	end))

	helpers.it("reports a refused alert and stays usable", scenario(function(offer, world)
		world.dialog_throws = true
		world.answer = "primary"
		present(offer, world, { kind = "exit", repairable = true })
		helpers.assert_eq(logged(world, "error"), { "The MLX repair dialog could not be shown: alert refused" })
		helpers.assert_eq(logged(world, "info"), {})
		helpers.assert_eq(#world.stops, 0)
		world.dialog_throws = false
		present(offer, world, { kind = "exit" })
		helpers.assert_eq(#world.dialogs, 2)
	end))
end)

helpers.describe("MLX repair offer: public surface and scheduling (continued)", function()
	helpers.it("reports a refused notice without a second button", scenario(function(offer, world)
		world.dialog_throws = true
		present(offer, world, { kind = "exit" })
		helpers.assert_eq(logged(world, "error"), { "The MLX repair dialog could not be shown: alert refused" })
	end))
end)





-- ===================================
-- ===================================
-- ======= 2/ Cause Resolution =======
-- ===================================
-- ===================================

helpers.describe("MLX repair offer: which cause is presented", function()
	helpers.it("presents the given cause, not the checker's", scenario(function(offer, world)
		world.failure_cause = { kind = "checker" }
		local cause = { kind = "given" }
		present(offer, world, cause)
		helpers.assert_true(world.describes[1].cause == cause)
	end))

	for name, given in pairs({ absent = false, ["without a kind"] = { kind = 3 }, ["not a table"] = "text" }) do
		helpers.it("asks the checker when the cause is " .. name, scenario(function(offer, world)
			world.failure_cause = { kind = "checker" }
			present(offer, world, given or nil)
			helpers.assert_true(world.describes[1].cause == world.failure_cause)
		end))
	end

	for name, setup in pairs({
		["has nothing"] = function() end,
		["has a kindless table"] = function(world) world.failure_cause = { kind = 1 } end,
		["has a non-table"] = function(world) world.failure_cause = "text" end,
		["throws"] = function(world) world.cause_throws = true end,
	}) do
		helpers.it("falls back to a repairable exit when the checker " .. name, scenario(function(offer, world)
			setup(world)
			present(offer, world, nil)
			helpers.assert_eq(world.describes[1].cause, { kind = "exit", repairable = true })
			assert_alert(world, repair_alert())
		end))
	end

	helpers.it("forgets a pending cause on reset", scenario(function(offer, world)
		offer.offer({ kind = "stale" })
		offer.reset()
		step(world)
		helpers.assert_eq(world.describes[1].cause.kind, "exit")
	end))

	helpers.it("hands a missing native Python to its own offer", scenario(function(offer, world)
		local state = { found = "intel" }
		present(offer, world, { kind = "no_native_python", state = state })
		helpers.assert_eq(#world.python, 1)
		helpers.assert_eq(world.python[1].n, 1)
		helpers.assert_true(world.python[1][1] == state)
		helpers.assert_eq(#world.dialogs, 0)
		helpers.assert_eq(#world.describes, 0)
		helpers.assert_eq(world.logs, {})
	end))
end)





-- ================================
-- ================================
-- ======= 3/ Plain Dialogs =======
-- ================================
-- ================================

helpers.describe("MLX repair offer: the dialog for each cause", function()
	helpers.it("offers the install of an absent runtime, naming the folder", scenario(function(offer, world)
		present(offer, world, { kind = "missing" })
		assert_alert(world, {
			"T:mlx.runtime_missing_title",
			"T:mlx.runtime_missing_body\n\nF:mlx.install_action(" .. VENV .. ",T:mlx.install_button)",
			"T:mlx.install_button", "T:common.later", "warning",
		})
		helpers.assert_eq(logged(world, "warn"), { offering("install", "missing") })
		helpers.assert_eq(logged(world, "info"), { "MLX install declined (missing)." })
		helpers.assert_eq(#world.describes, 0)
		helpers.assert_eq(#world.selects, 0)
	end))

	for name, setup in pairs({
		["refuses"] = function(world) world.venv_throws = true end,
		["is not a path"] = function(world) world.venv = 12 end,
	}) do
		helpers.it("names no folder when the venv lookup " .. name, scenario(function(offer, world)
			setup(world)
			present(offer, world, { kind = "missing" })
			helpers.assert_eq(world.dialogs[1][2], "T:mlx.runtime_missing_body")
		end))
	end

	helpers.it("describes the failure with the venv and today's log", scenario(function(offer, world)
		local cause = { kind = "exit", repairable = true }
		present(offer, world, cause)
		helpers.assert_true(world.describes[1].cause == cause)
		helpers.assert_eq(world.describes[1].opts, { venv = VENV, log_path = LOG_PATH })
		assert_alert(world, repair_alert())
		helpers.assert_eq(logged(world, "warn"), { offering("repair", "exit") })
		helpers.assert_eq(logged(world, "info"), { "MLX repair declined (exit)." })
		helpers.assert_eq(#world.stops, 0)
		helpers.assert_eq(#world.action_calls, 0)
		helpers.assert_eq(#world.admitted_calls, 0)
	end))

	helpers.it("passes no venv to the description when its lookup refuses", scenario(function(offer, world)
		world.venv_throws = true
		present(offer, world, { kind = "exit", repairable = true })
		helpers.assert_eq(world.describes[1].opts, { log_path = LOG_PATH })
	end))

	helpers.it("offers Ollama on an unsupported Mac and selects it on the button", scenario(function(offer, world)
		local calls = 0
		offer.set_alternative(function() calls = calls + 1; return true end)
		world.answer = "primary"
		present(offer, world, { kind = "unsupported" })
		assert_alert(world, {
			"T:mlx.unsupported_title", "BODY", "T:mlx.use_ollama", "T:common.close", "warning",
		})
		helpers.assert_eq(calls, 1)
		helpers.assert_eq(logged(world, "warn"), { offering("alternative", "unsupported") })
		helpers.assert_eq(logged(world, "error"), {})
		helpers.assert_eq(logged(world, "info"), {})
	end))

	for name, case in pairs({
		refuses = { function() return false end, "false" },
		throws = { function() error("no ollama", 0) end, "no ollama" },
	}) do
		helpers.it("reports when selecting Ollama " .. name, scenario(function(offer, world)
			offer.set_alternative(case[1])
			world.answer = "primary"
			present(offer, world, { kind = "unsupported" })
			helpers.assert_eq(logged(world, "error"),
				{ "Selecting Ollama instead of MLX failed: " .. case[2] .. "." })
		end))
	end
end)

helpers.describe("MLX repair offer: the dialog for each cause (continued 1)", function()
	helpers.it("treats a selection answering nothing as done", scenario(function(offer, world)
		offer.set_alternative(function() end)
		world.answer = "primary"
		present(offer, world, { kind = "unsupported" })
		helpers.assert_eq(logged(world, "error"), {})
	end))

	helpers.it("only acknowledges an unsupported Mac without Ollama", scenario(function(offer, world)
		world.answer = "primary"
		present(offer, world, { kind = "unsupported" })
		assert_alert(world, notice("T:mlx.unsupported_title", "BODY"))
		helpers.assert_eq(logged(world, "warn"), { offering("acknowledge", "unsupported") })
		helpers.assert_eq(logged(world, "info"), { "MLX notice declined (unsupported)." })
		helpers.assert_eq(#world.stops, 0)
	end))

	helpers.it("only acknowledges a failure nothing can repair", scenario(function(offer, world)
		present(offer, world, { kind = "exit" })
		assert_alert(world, notice("T:mlx.repair_title", "BODY"))
	end))

	helpers.it("shows the path of an unrepairable failure in the Finder", scenario(function(offer, world)
		world.answer = "primary"
		present(offer, world, { kind = "foreign_path", path = "/a b/c" })
		assert_alert(world, reveal_alert("BODY"))
		helpers.assert_eq(logged(world, "warn"), { offering("reveal", "foreign_path") })
		helpers.assert_eq(#world.spawns, 1)
		helpers.assert_eq(world.spawns[1][1], "/usr/bin/open")
		helpers.assert_eq(world.spawns[1][2], { "-R", "/a b/c" })
		helpers.assert_nil(world.spawns[1][3])
		helpers.assert_eq(world.starts, 1)
		helpers.assert_eq(logged(world, "info"), { "Showed /a b/c in the Finder." })
		helpers.assert_eq(logged(world, "error"), {})
	end))

	for name, case in pairs({
		["no handle"] = { function(world) world.spawn_handle = false end, "false" },
		["a refused start"] = { function(world) world.start_result = false end, "false" },
		["a truthy start"] = { function(world) world.start_result = "yes" end, "false" },
		["a throwing spawn"] = { function(world) world.spawn_throws = true end, "spawn refused" },
	}) do
		helpers.it("reports the Finder failing with " .. name, scenario(function(offer, world)
			case[1](world)
			world.answer = "primary"
			present(offer, world, { kind = "foreign_path", path = "/p" })
			helpers.assert_eq(logged(world, "error"), { "The Finder could not show /p: " .. case[2] .. "." })
			helpers.assert_eq(logged(world, "info"), {})
		end))
	end

	helpers.it("repairs on a permission failure's first refusal", scenario(function(offer, world)
		present(offer, world, { kind = "permission", path = "/p", repairable = true })
		assert_alert(world, repair_alert())
	end))

	helpers.it("shows the folder, with its hint, once the same path is refused again", scenario(function(offer, world)
		fail_an_installation(offer, world, "permission")
		world.answer = "primary"
		present(offer, world, { kind = "permission", path = "/p", repairable = true })
		assert_alert(world, reveal_alert("BODY\n\nT:mlx.repair_reveal_hint"))
		helpers.assert_eq(world.spawns[1][2], { "-R", "/p" })
	end))

	for name, case in pairs({
		["another cause"] = { "permission", { kind = "exit", path = "/p", repairable = true } },
		["no path"] = { "permission", { kind = "permission", repairable = true } },
		["a different previous failure"] = { "disk_full", { kind = "permission", path = "/p", repairable = true } },
	}) do
		helpers.it("keeps repairing for " .. name, scenario(function(offer, world)
			fail_an_installation(offer, world, case[1])
			present(offer, world, case[2])
			assert_alert(world, repair_alert())
		end))
	end
end)

helpers.describe("MLX repair offer: the dialog for each cause (continued 2)", function()
	helpers.it("forgets the previous failure after a success", scenario(function(offer, world)
		fail_an_installation(offer, world, "permission")
		helpers.assert_eq(offer.install(), true)
		helpers.assert_eq(world.selects[2].done(true), true)
		present(offer, world, { kind = "permission", path = "/p", repairable = true })
		assert_alert(world, repair_alert())
	end))

	helpers.it("repairs from the repair button through a server stop", scenario(function(offer, world)
		world.answer = "primary"
		present(offer, world, { kind = "exit", repairable = true })
		helpers.assert_eq(#world.stops, 1)
		helpers.assert_eq(logged(world, "start"), { "Running the MLX repair on the user's request…" })
		helpers.assert_eq(logged(world, "info"), {})
	end))

	helpers.it("installs from the install button without stopping a server", scenario(function(offer, world)
		world.answer = "primary"
		present(offer, world, { kind = "missing" })
		helpers.assert_eq(#world.stops, 0)
		helpers.assert_eq(#world.selects, 1)
		helpers.assert_nil(world.selects[1].opts)
		helpers.assert_eq(logged(world, "start"), { "Running the MLX installation on the user's request…" })
	end))

	helpers.it("runs nothing for the second button", scenario(function(offer, world)
		offer.set_alternative(function() error("must not run") end)
		world.answer = "T:common.close"
		present(offer, world, { kind = "unsupported" })
		helpers.assert_eq(logged(world, "info"), { "MLX alternative declined (unsupported)." })
		helpers.assert_eq(logged(world, "error"), {})
	end))
end)





-- ========================
-- ========================
-- ======= 4/ Reset =======
-- ========================
-- ========================

helpers.describe("MLX repair offer: reset", function()
	helpers.it("forgets the registrations", scenario(function(offer, world)
		local resumed = 0
		offer.set_alternative(function() return true end)
		offer.set_resume(function() resumed = resumed + 1 end)
		offer.reset()
		present(offer, world, { kind = "unsupported" })
		assert_alert(world, notice("T:mlx.unsupported_title", "BODY"))
		offer.install()
		world.selects[1].done(true)
		helpers.assert_eq(#world.deferred, 0)
		helpers.assert_eq(resumed, 0)
	end))

	helpers.it("forgets the schedule, the open dialog and the running install", scenario(function(offer, world)
		offer.offer({ kind = "exit" })
		offer.reset()
		helpers.assert_eq(offer.offer({ kind = "exit" }), true)
		helpers.assert_eq(#world.deferred, 2)
		world.deferred = {}
		offer.reset()
		world.during_dialog = function()
			world.during_dialog = nil
			offer.reset()
			present(offer, world, { kind = "exit" })
		end
		present(offer, world, { kind = "exit" })
		helpers.assert_eq(#world.dialogs, 2)
		helpers.assert_eq(offer.install(), true)
		offer.reset()
		helpers.assert_eq(offer.install(), true)
		helpers.assert_eq(#world.selects, 2)
	end))

	helpers.it("forgets the previous failure", scenario(function(offer, world)
		offer.install()
		world.failure_cause = { kind = "permission" }
		world.selects[1].done(false)
		offer.reset()
		present(offer, world, { kind = "permission", path = "/p", repairable = true })
		assert_alert(world, repair_alert())
	end))
end)

return true
