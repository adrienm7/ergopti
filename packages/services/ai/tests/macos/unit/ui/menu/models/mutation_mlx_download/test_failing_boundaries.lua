--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_failing_boundaries.lua

--- ==============================================================================
--- MODULE: MLX Download Failing Boundaries
--- DESCRIPTION:
--- Makes the callers, the locale, the window and the file system raise inside a
--- download. The log line names the boundary that failed, the download still ends,
--- and one refusal is logged once.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local gone = world_support.exits(72)
local TIMER_REFUSED = world_support.refuse_timer

--- Checks that the journal names one raising callback.
--- @param world table
--- @param label string
--- @return string journal
local function assert_named(world, label)
	local journal = table.concat(world.take(), "\n")
	helpers.assert_contains(journal, "log error: Callback '" .. label .. "' raised.")
	return journal
end

helpers.describe("MLX download raising caller", function()
	helpers.it("names a cancellation callback that raises, and still ends", function()
		run({}, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			world.on["cancelled user_cancelled"] = "raise"
			world.window.on_cancel()
			assert_named(world, "MLX download cancellation")
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			local function raising() error("refused", 0) end
			eq(world.obj.pull_model("Model B", "bad", nil, raising), false)
			assert_named(world, "MLX invalid repository cancellation")
		end)
	end)

	helpers.it("names a window that raises on focus, and still refuses the request", function()
		run({}, function(world)
			world.pull()
			world.on["window focus"] = "raise"
			world.take()
			eq(world.pull(), false)
			world_support.assert_ended(assert_named(world, "MLX active download focus"), "busy")
		end)
	end)

	helpers.it("answers false for a button whose callback raises", function()
		run({}, function(world)
			world.pull()
			world.on["text mlx.download_cancelled"] = "raise"
			eq(world.window.on_cancel(), false)
			assert_named(world, "MLX download cancel UI callback")
		end)
		run({}, function(world)
			world.reattached()
			world.on["text mlx.download_cancelled"] = "raise"
			eq(world.window.on_cancel(), false)
			assert_named(world, "MLX reattached cancel UI callback")
		end)
	end)

	helpers.it("names a login prompt that raises, and cancels without a notice", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.on["login prompt"] = "raise"
			world.take()
			world.fire(0.08)
			world.expect({ "login prompt", "log error: Callback 'MLX gated-model login prompt' raised.",
				events.MONITOR_STOPPED, "task terminate tail", "icon reset", "cancelled login_prompt_refused",
				events.PROCESS_CLEANUP })
		end)
	end)

	helpers.it("names a restart that raises after a reattached download", function()
		run({}, function(world)
			world.reattached()
			world_support.stops(world)
			world.on[SIGNAL] = gone
			world.obj.pull_model = function() error("refused", 0) end
			world.window.on_retry()
			world.fire(0.25)
			assert_named(world, "MLX download post-release successor")
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)

helpers.describe("MLX download raising file system", function()
	helpers.it("names a session candidate that cannot be cleaned up", function()
		local candidate = SESSION .. ".candidate"
		for _, step in ipairs({ "write " .. candidate, "rename " .. candidate .. " -> " .. SESSION }) do
			run({}, function(world)
				world.on[step] = "nil"
				world.on["remove " .. candidate] = "raise"
				eq(world.pull(), false)
				assert_named(world, "MLX download session candidate cleanup")
			end)
		end
	end)

	helpers.it("logs one refused open once", function()
		run({}, function(world)
			world.on["open " .. SESSION .. ".candidate w"] = "false"
			world.pull()
			eq(table.concat(world.take(), "\n", 4), table.concat({
				"open " .. SESSION .. ".candidate w",
				"log error: MLX download session candidate open was refused: false.",
				"remove " .. SESSION .. ".candidate",
				"icon reset",
				"cancelled session_write_failed",
			}, "\n"))
		end)
		run({}, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			world.on["open " .. SESSION .. " r"] = "false"
			world.take()
			world.window.on_cancel()
			world.expect({ "task terminate launcher", events.CANCEL_NOTICE, "cancelled user_cancelled",
				"open " .. SESSION .. " r", "log error: MLX download session open was refused: false." })
		end)
	end)

	helpers.it("names an exit file that cannot be removed by the cleanup", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "1"
			world.on["remove " .. EXIT] = "raise"
			world.window.on_cancel()
			assert_named(world, "MLX detached-download cleanup exit-file removal")
			eq(world.files[SESSION], nil)
		end)
	end)

	helpers.it("leaves a session whose decoding reported an error", function()
		run({}, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			world.on.decode = function(value) return value, "partial" end
			world.window.on_cancel()
			helpers.assert_not_nil(world.files[SESSION])
		end)
	end)
end)

helpers.describe("MLX download slot after a partial cleanup", function()
	helpers.it("keeps the slot of a live process whose cleanup cannot be armed", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world_support.stops(world)
			world.on["timer arm 0.25"] = TIMER_REFUSED
			world.window.on_cancel()
			eq(world.armed(), "")
			eq(table.concat(world.take(), "\n"):find("requirement settle", 1, true), nil)
			world.on["timer arm 0.25"] = nil
			world.on[SIGNAL] = gone
			eq(world.pull(), true, "the next request ends it")
		end)
	end)

	helpers.it("joins a pause when only the session is left, and keeps the slot for it", function()
		run({ lifecycle = true }, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			world.on["remove " .. SESSION] = "false"
			eq(world.pause(), true)
			world.take()
			eq(world.pull(), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "busy")
		end)
	end)

	helpers.it("ends the leftover tail of an installed download for the next one", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.fire(3)
			world.server.success()
			world.take()
			eq(world.pull(), false, "the tail still runs")
			eq(world.take()[1], "task terminate tail")
			world_support.stops(world)
			eq(world.pull(), true)
		end)
	end)

	helpers.it("reports a stale request as stale, even while another download runs", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.pull({ is_current = function() return false end }), false)
			world.expect({ "cancelled stale" })
		end)
	end)

	helpers.it("cancels without the shared task table", function()
		run({ active_tasks = false }, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			eq(world.window.on_cancel(), true)
			eq(world.pull(), true)
		end)
	end)
end)

helpers.describe("MLX download second restart", function()
	helpers.it("restarts as often as the user asks", function()
		run({}, function(world)
			world.pull()
			world_support.stops(world, "launcher")
			for attempt = 1, 3 do
				eq(world.window.on_retry(), true, "restart " .. attempt)
				eq(world.fire(0.05), true)
				eq(world.files["/tmp/hs_mlx_dl_" .. (4321 + attempt) .. ".sh"] ~= nil, true)
			end
		end)
	end)

	helpers.it("does not restart for a login answered after the window was lost", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.fire(0.08)
			world.login.answer(true)
			world.session = world.session + 1
			world.take()
			eq(world.fire(0.3), false)
			eq(world.armed(), "3 30", "the download goes on")
		end)
	end)
end)
