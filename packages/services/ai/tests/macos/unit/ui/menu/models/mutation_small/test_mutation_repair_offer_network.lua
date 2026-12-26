--- tests/unit/ai/ui/menu/models/mutation_small/test_mutation_repair_offer_network.lua

--- ==============================================================================
--- MODULE: MLX Repair Offer Network Actions
--- DESCRIPTION:
--- The capabilities a network failure is offered with, the chooser it shows, and
--- the re-admission every chosen action passes before it touches anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.repair_offer_fixture")

local scenario, present, step, logged = Fixture.scenario, Fixture.present, Fixture.step, Fixture.logged
local VENV, LOG_PATH = Fixture.VENV, Fixture.LOG_PATH
local OPEN = "/usr/bin/open"
local URL = "x-apple.systempreferences:com.apple.Network-Settings.extension"

local function proxy_cause(revision)
	return { kind = "proxy", failure_revision = revision or 7 }
end

local function rows(...)
	local out = {}
	for _, id in ipairs({ ... }) do out[#out + 1] = { id = id, label_key = "label." .. id } end
	return out
end

local function offering(action, kind)
	return "Offering the MLX " .. action .. " action for a " .. kind .. " failure."
end

--- Presents a cause whose chooser offers one action and picks it.
local function choose(offer, world, id, cause)
	world.actions = rows(id)
	world.choice = 1
	present(offer, world, cause or proxy_cause())
end

local function capabilities(world) return world.action_calls[1].capabilities end

local function full()
	return {
		owner_alive = true, retry_available = true, proxy_settings_available = true,
		diagnostics_available = true, alternative_backend_available = false,
	}
end





-- ===============================
-- ===============================
-- ======= 1/ Capabilities =======
-- ===============================
-- ===============================

helpers.describe("MLX repair offer: network capabilities", function()
	helpers.it("reads the canonical policy once and describes what can really run", scenario(function(offer, world)
		present(offer, world, proxy_cause())
		helpers.assert_eq(world.shared, { "core/network/data/managed_network.json" })
		helpers.assert_eq(world.reads, { helpers.shared("core/network/data/managed_network.json") })
		helpers.assert_eq(capabilities(world), full())
		helpers.assert_eq(world.status_calls, { OPEN, LOG_PATH })
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.reads, 1, "the policy is cached")
		offer.reset()
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.reads, 2, "reset drops the cache")
	end))

	for name, case in pairs({
		["no shared path"] = { "no_shared_path", "the shared managed network policy path is unavailable" },
		["an unreadable policy"] = { "unreadable", "the shared managed network policy is unreadable" },
	}) do
		helpers.it("fails loudly with " .. name, scenario(function(offer, world)
			world[case[1]] = true
			offer.offer(proxy_cause())
			local ok, err = pcall(step, world)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": " .. case[2])
		end))
	end

	helpers.it("reports the registered alternative and a running installation", scenario(function(offer, world)
		offer.set_alternative(function() end)
		offer.install()
		present(offer, world, proxy_cause())
		local expected = full()
		expected.alternative_backend_available, expected.retry_available = true, false
		helpers.assert_eq(capabilities(world), expected)
	end))

	helpers.it("has no retry without the router's selection", scenario(function(offer, world)
		package.loaded["ai.ui.menu.runtime_install_offer"].select_mlx = nil
		present(offer, world, proxy_cause())
		helpers.assert_eq(capabilities(world).retry_available, false)
	end))

	for name, status in pairs({
		absent = { "absent", { mode = "file" } },
		["a directory"] = { "present", { mode = "directory" } },
		["without attributes"] = { "present" },
	}) do
		helpers.it("opens nothing when the opener is " .. name, scenario(function(offer, world)
			world.statuses[OPEN] = status
			present(offer, world, proxy_cause())
			helpers.assert_eq(capabilities(world).proxy_settings_available, false)
			helpers.assert_eq(capabilities(world).diagnostics_available, false)
			helpers.assert_eq(world.status_calls, { OPEN })
		end))
		helpers.it("has no diagnostics when the log is " .. name, scenario(function(offer, world)
			world.statuses[LOG_PATH] = status
			present(offer, world, proxy_cause())
			helpers.assert_eq(capabilities(world).proxy_settings_available, true)
			helpers.assert_eq(capabilities(world).diagnostics_available, false)
		end))
	end

	helpers.it("opens nothing without a process spawner", scenario(function(offer, world)
		package.loaded["core.process.adapters.shell_runner"].spawn = nil
		present(offer, world, proxy_cause())
		helpers.assert_eq(capabilities(world).proxy_settings_available, false)
		helpers.assert_eq(capabilities(world).diagnostics_available, false)
		helpers.assert_eq(world.status_calls, {})
	end))
end)

helpers.describe("MLX repair offer: network capabilities (continued)", function()
	for name, path in pairs({ relative = "logs/today.log", ["not a string"] = 4 }) do
		helpers.it("never stats a log path that is " .. name, scenario(function(offer, world)
			world.log_path = path
			present(offer, world, proxy_cause())
			helpers.assert_eq(capabilities(world).diagnostics_available, false)
			helpers.assert_eq(world.status_calls, { OPEN })
		end))
	end

	for name, case in pairs({
		["the receipt's cause"] = {
			{ kind = "exit", network_report = { cause = "timeout" }, failure_revision = 1 }, "timeout",
		},
		["unknown for an unproven network"] = { { kind = "network_unknown", failure_revision = 1 }, "unknown" },
		["the kind otherwise"] = { { kind = "certificate", failure_revision = 1 }, "certificate" },
	}) do
		helpers.it("asks the policy for " .. name, scenario(function(offer, world)
			present(offer, world, case[1])
			helpers.assert_eq(world.action_calls[1].cause, case[2])
		end))
	end
end)





-- ==========================
-- ==========================
-- ======= 2/ Chooser =======
-- ==========================
-- ==========================

helpers.describe("MLX repair offer: the network chooser", function()
	helpers.it("shows the admitted actions with Later and OK", scenario(function(offer, world)
		world.actions = rows("retry", "diagnostics")
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.chooses, 1)
		local args = world.chooses[1]
		helpers.assert_eq(args.n, 5)
		helpers.assert_eq(args[1], "T:mlx.repair_title")
		helpers.assert_eq(args[2], "BODY")
		helpers.assert_eq(args[3], { "T:label.retry", "T:label.diagnostics" })
		helpers.assert_eq(args[4], "T:common.later")
		helpers.assert_eq(args[5], "T:common.ok")
		helpers.assert_eq(world.describes[1].opts, { venv = VENV, log_path = LOG_PATH })
		helpers.assert_eq(logged(world, "warn"), { offering("retry/diagnostics", "proxy") })
		helpers.assert_eq(logged(world, "info"), { "MLX network fix declined (proxy)." })
		helpers.assert_eq(logged(world, "debug"), {})
		helpers.assert_eq(world.admitted_calls[1], { 7 })
		helpers.assert_eq(#world.dialogs, 0)
		helpers.assert_eq(#world.spawns, 0)
		helpers.assert_eq(#world.selects, 0)
	end))

	helpers.it("treats an answer outside the list as declined", scenario(function(offer, world)
		world.actions, world.choice = rows("retry"), 2
		present(offer, world, proxy_cause())
		helpers.assert_eq(logged(world, "info"), { "MLX network fix declined (proxy)." })
		helpers.assert_eq(logged(world, "debug"), {})
	end))

	helpers.it("only acknowledges when the policy admits no action", scenario(function(offer, world)
		world.actions = {}
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.chooses, 0)
		helpers.assert_eq(world.dialogs[1].n, 3)
		helpers.assert_eq(world.dialogs[1][1], "T:mlx.repair_title")
		helpers.assert_eq(world.dialogs[1][2], "BODY")
		helpers.assert_eq(world.dialogs[1][3], "T:common.ok")
		helpers.assert_eq(logged(world, "warn"), { offering("acknowledge", "proxy") })
	end))

	for name, admitted in pairs({ stale = false, truthy = "yes" }) do
		helpers.it("shows nothing for a " .. name .. " failure receipt", scenario(function(offer, world)
			world.admitted = admitted
			present(offer, world, proxy_cause())
			helpers.assert_eq(#world.chooses + #world.dialogs, 0)
			helpers.assert_eq(logged(world, "debug"),
				{ "Retained MLX network failure is stale or its native task owner is still active." })
			helpers.assert_eq(logged(world, "warn"), {})
		end))
	end

	helpers.it("shows nothing when the checker cannot admit a receipt", scenario(function(offer, world)
		package.loaded["ai.engine.local_servers.mlx_deps_checker"].failure_action_admitted = nil
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.chooses + #world.dialogs, 0)
	end))

	helpers.it("treats a reported network receipt as a network failure", scenario(function(offer, world)
		world.admitted = false
		present(offer, world, { kind = "exit", network_report = { cause = "timeout" } })
		helpers.assert_eq(#world.chooses + #world.dialogs, 0)
	end))

	helpers.it("reports a refused chooser and stays usable", scenario(function(offer, world)
		world.dialog_throws = true
		present(offer, world, proxy_cause())
		helpers.assert_eq(logged(world, "error"), { "The MLX network dialog could not be shown: chooser refused" })
		helpers.assert_eq(logged(world, "info"), {})
		world.dialog_throws = false
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.chooses, 2)
	end))
end)

helpers.describe("MLX repair offer: the network chooser (continued)", function()
	helpers.it("releases the modal after a choice was shown", scenario(function(offer, world)
		present(offer, world, proxy_cause())
		present(offer, world, proxy_cause())
		helpers.assert_eq(#world.chooses, 2)
	end))

	helpers.it("refuses a choice whose receipt went stale behind the modal", scenario(function(offer, world)
		world.during_dialog = function() world.admitted = false end
		choose(offer, world, "proxy_settings")
		helpers.assert_eq(logged(world, "debug"),
			{ "Retained MLX failure choice refused after its modal dialog: proxy_settings." })
		helpers.assert_eq(#world.spawns, 0)
		helpers.assert_eq(#world.action_calls, 1, "a stale receipt is not even re-evaluated")
	end))

	helpers.it("refuses a choice the fresh policy no longer offers", scenario(function(offer, world)
		world.actions = function(call) return call == 1 and rows("proxy_settings") or rows("diagnostics") end
		world.choice = 1
		present(offer, world, proxy_cause())
		helpers.assert_eq(logged(world, "debug"),
			{ "Retained MLX failure choice refused after its modal dialog: proxy_settings." })
		helpers.assert_eq(#world.spawns, 0)
	end))

	helpers.it("refuses a choice whose receipt goes stale while it is re-evaluated", scenario(function(offer, world)
		world.actions = function(call)
			if call == 2 then world.admitted = false end
			return rows("proxy_settings")
		end
		world.choice = 1
		present(offer, world, proxy_cause())
		helpers.assert_eq(logged(world, "debug"),
			{ "Retained MLX failure choice refused after its modal dialog: proxy_settings." })
		helpers.assert_eq(#world.spawns, 0)
	end))

	helpers.it("re-evaluates the policy for the same cause before acting", scenario(function(offer, world)
		world.actions = rows("retry", "proxy_settings")
		world.choice = 2
		present(offer, world, proxy_cause())
		helpers.assert_eq(world.action_calls[2].cause, "proxy")
		helpers.assert_eq(world.spawns[1][2], { URL })
		helpers.assert_eq(#world.selects, 0)
	end))
end)





-- =================================
-- =================================
-- ======= 3/ Chosen Actions =======
-- =================================
-- =================================

helpers.describe("MLX repair offer: each network action", function()
	helpers.it("retries the exact failed intent", scenario(function(offer, world)
		choose(offer, world, "retry", proxy_cause(41))
		helpers.assert_eq(#world.selects, 1)
		helpers.assert_eq(world.selects[1].opts, { failure_revision = 41 })
		helpers.assert_eq(#world.stops, 0)
		helpers.assert_eq(logged(world, "info"), {})
		helpers.assert_eq(logged(world, "start"), { "Running the MLX retry on the user's request…" })
	end))

	helpers.it("opens the network settings pane", scenario(function(offer, world)
		choose(offer, world, "proxy_settings")
		helpers.assert_eq(#world.spawns, 1)
		helpers.assert_eq(world.spawns[1][1], OPEN)
		helpers.assert_eq(world.spawns[1][2], { URL })
		helpers.assert_nil(world.spawns[1][3])
		helpers.assert_eq(world.starts, 1)
		helpers.assert_eq(logged(world, "error"), {})
		helpers.assert_eq(logged(world, "info"), {})
	end))

	for name, case in pairs({
		["no handle"] = { function(world) world.spawn_handle = false end, "false" },
		["a truthy start"] = { function(world) world.start_result = "yes" end, "false" },
		["a throwing spawn"] = { function(world) world.spawn_throws = true end, "spawn refused" },
	}) do
		helpers.it("reports settings not opened: " .. name, scenario(function(offer, world)
			case[1](world)
			choose(offer, world, "proxy_settings")
			helpers.assert_eq(logged(world, "error"),
				{ "The network settings could not be opened: " .. case[2] .. "." })
		end))
	end

	helpers.it("does not open settings for a receipt staled after admission", scenario(function(offer, world)
		-- Admissions: two at presentation, three after the modal, then the opener.
		world.admitted = function(call) return call < 6 end
		choose(offer, world, "proxy_settings")
		helpers.assert_eq(#world.admitted_calls, 6)
		helpers.assert_eq(logged(world, "debug"), {})
		helpers.assert_eq(#world.spawns, 0)
		helpers.assert_eq(logged(world, "error"), { "The network settings could not be opened: false." })
	end))

	helpers.it("opens today's log", scenario(function(offer, world)
		choose(offer, world, "diagnostics")
		helpers.assert_eq(#world.spawns, 1)
		helpers.assert_eq(world.spawns[1][1], OPEN)
		helpers.assert_eq(world.spawns[1][2], { LOG_PATH })
		helpers.assert_nil(world.spawns[1][3])
		helpers.assert_eq(world.starts, 1)
		helpers.assert_eq(logged(world, "error"), {})
		helpers.assert_eq(logged(world, "info"), {})
	end))

	for name, setup in pairs({
		["no handle"] = function(world) world.spawn_handle = false end,
		["a truthy start"] = function(world) world.start_result = "yes" end,
		["a throwing spawn"] = function(world) world.spawn_throws = true end,
	}) do
		helpers.it("reports the log not opened: " .. name, scenario(function(offer, world)
			setup(world)
			choose(offer, world, "diagnostics")
			helpers.assert_eq(logged(world, "error"), { "The failure log could not be opened." })
		end))
	end

	helpers.it("opens nothing when the log vanished behind the modal", scenario(function(offer, world)
		-- The fresh policy still lists the row: only the path guard can refuse.
		world.during_dialog = function() world.statuses[LOG_PATH] = { "absent" } end
		choose(offer, world, "diagnostics")
		helpers.assert_eq(#world.spawns, 0)
		helpers.assert_eq(logged(world, "error"), {})
	end))
end)

helpers.describe("MLX repair offer: each network action (continued)", function()
	helpers.it("opens no log for a receipt staled after admission", scenario(function(offer, world)
		-- Admissions: two at presentation, three after the modal, the fresh
		-- capabilities, then the opener.
		world.admitted = function(call) return call < 7 end
		choose(offer, world, "diagnostics")
		helpers.assert_eq(#world.admitted_calls, 7)
		helpers.assert_eq(logged(world, "debug"), {})
		helpers.assert_eq(#world.spawns, 0)
		helpers.assert_eq(logged(world, "error"), {})
	end))

	helpers.it("selects the alternative backend", scenario(function(offer, world)
		local calls = 0
		offer.set_alternative(function() calls = calls + 1; return true end)
		choose(offer, world, "alternative_backend")
		helpers.assert_eq(calls, 1)
		helpers.assert_eq(logged(world, "error"), {})
		helpers.assert_eq(logged(world, "info"), {})
	end))

	for name, case in pairs({
		refuses = { function() return false end, "false" },
		throws = { function() error("no ollama", 0) end, "no ollama" },
	}) do
		helpers.it("reports when the alternative " .. name, scenario(function(offer, world)
			offer.set_alternative(case[1])
			choose(offer, world, "alternative_backend")
			helpers.assert_eq(logged(world, "error"),
				{ "Selecting Ollama instead of MLX failed: " .. case[2] .. "." })
		end))
	end

	helpers.it("accepts an alternative answering nothing", scenario(function(offer, world)
		offer.set_alternative(function() end)
		choose(offer, world, "alternative_backend")
		helpers.assert_eq(logged(world, "error"), {})
	end))

	helpers.it("selects nothing for a receipt staled after admission", scenario(function(offer, world)
		local calls = 0
		offer.set_alternative(function() calls = calls + 1 end)
		world.admitted = function(call) return call < 6 end
		choose(offer, world, "alternative_backend")
		helpers.assert_eq(#world.admitted_calls, 6)
		helpers.assert_eq(logged(world, "debug"), {})
		helpers.assert_eq(calls, 0)
		helpers.assert_eq(logged(world, "error"), {})
	end))
end)

return true
