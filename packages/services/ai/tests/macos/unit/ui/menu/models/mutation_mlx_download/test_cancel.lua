--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_cancel.lua

--- ==============================================================================
--- MODULE: MLX Download Cancellation
--- DESCRIPTION:
--- Cancels a download at each stage and follows its cleanup: the notice, the
--- tasks, the detached process with its bounded escalation, the session file,
--- and the moment the single download slot becomes free again.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local exits = world_support.exits

--- Reports whether a new download is admitted, then forgets its events.
--- @param world table
--- @return boolean admitted
local function slot_is_free(world)
	world.take()
	local admitted = world.pull()
	local busy = table.concat(world.take(), "\n"):find("already running", 1, true) ~= nil
	eq(busy, not admitted)
	return admitted
end

--- Cancels a download whose launcher stopped, with the session in one state.
local function cancelled(prepare, check)
	run({}, function(world)
		world.pull()
		world.on["task terminate launcher"] = function()
			world.task("launcher").running = false
			return true
		end
		prepare(world)
		world.take()
		world.window.on_cancel()
		check(world)
	end)
end





-- ====================================
-- ====================================
-- ======= 1/ User Cancellation =======
-- ====================================
-- ====================================

helpers.describe("MLX download user cancellation", function()
	helpers.it("ends the launcher and keeps the slot until it stopped", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.window.on_cancel(), true)
			world.expect({
				"task terminate launcher",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
			})
			eq(world.slots(), "download=launcher tail=free")
			eq(world.task("launcher").finish(15, "", ""), false)
			world.expect({ events.SESSION_REMOVED })
			eq(world.slots(), "download=free tail=free")
			eq(slot_is_free(world), true)
		end)
	end)

	helpers.it("frees the slot at once when the launcher proves it stopped", function()
		run({}, function(world)
			world.pull()
			world.take()
			world.on["task terminate launcher"] = function()
				world.task("launcher").running = false
				return true
			end
			eq(world.window.on_cancel(), true)
			world.expect({
				"task terminate launcher",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
				events.SESSION_REMOVED,
			})
			eq(world.slots(), "download=free tail=free")
			eq(world.task("launcher").finish(15, "", ""), false, "a late completion changes nothing")
			world.expect({})
			eq(slot_is_free(world), true)
		end)
	end)

	helpers.it("ends the tail and the detached process", function()
		run({}, function(world)
			world.downloading()
			eq(world.window.on_cancel(), true)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
				events.PROCESS_CLEANUP,
			})
			eq(world.window.on_cancel(), false, "a second cancellation only retries the cleanup")
			world.expect({
				"timer cancel 0.25",
				"task terminate tail",
				events.PROCESS_CLEANUP,
			})
			eq(world.task("tail").finish(15, "", ""), false)
			world.on[SIGNAL] = exits(72)
			world.fire(0.25)
			world.expect({
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
			})
			eq(world.armed(), "")
			eq(slot_is_free(world), true)
		end)
	end)
end)

helpers.describe("MLX download user cancellation, part 2", function()
	helpers.it("says when a task refuses to stop, and keeps its slot", function()
		for _, refusal in ipairs({ "false", "nil", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.on["task terminate tail"] = refusal
				eq(world.window.on_cancel(), false)
				local journal = table.concat(world.take(), "\n")
				helpers.assert_contains(journal, "log error: MLX download log tail cancellation was refused: "
					.. (refusal == "raise" and "injected refusal at task terminate tail" or refusal) .. ".\n")
				eq(world.slots(), "download=free tail=tail")
			end)
			run({}, function(world)
				world.pull()
				world.on["task terminate launcher"] = refusal
				eq(world.window.on_cancel(), false)
				helpers.assert_contains(table.concat(world.take(), "\n"),
					"log error: MLX detached download launcher cancellation was refused: ")
				eq(world.slots(), "download=launcher tail=free")
			end)
		end
	end)

	helpers.it("accepts a refused stop of a task that no longer runs", function()
		run({}, function(world)
			world.downloading()
			world.on["task terminate tail"] = function()
				world.task("tail").running = false
				return false
			end
			eq(world.window.on_cancel(), true)
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("reports a task whose methods are missing or whose state is unreadable", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").terminate = nil
			world.task("launcher").isRunning = nil
			world.take()
			eq(world.window.on_cancel(), false)
			world.expect({
				"log error: Callback 'MLX detached download launcher cancellation' raised.",
				"log error: MLX detached download launcher cancellation was refused: task terminate method is unavailable.",
				"log error: Callback 'MLX detached download launcher running-state probe' raised.",
				"log error: MLX detached download launcher running-state probe was inconclusive: task running-state method is unavailable.",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
			})
		end)
		run({}, function(world)
			world.downloading()
			world.on["running tail"] = function() return "yes" end
			eq(world.window.on_cancel(), true)
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: MLX download log tail running-state probe was inconclusive: yes.\n")
			eq(world.slots(), "download=free tail=tail")
		end)
	end)
end)

helpers.describe("MLX download user cancellation, part 3", function()
	helpers.it("leaves the task slot of another owner alone", function()
		run({}, function(world)
			world.downloading()
			world.deps.active_tasks.download_tail = { kind = "stranger" }
			world.on["task terminate tail"] = function()
				world.task("tail").running = false
				return true
			end
			world.window.on_cancel()
			eq(world.slots(), "download=free tail=stranger")
		end)
		run({}, function(world)
			world.pull()
			world.deps.active_tasks.download = { kind = "stranger" }
			world.window.on_cancel()
			world.task("launcher").finish(15, "", "")
			eq(world.slots(), "download=stranger tail=free")
		end)
	end)

	helpers.it("ends the process whose PID arrives after the cancellation", function()
		run({}, function(world)
			world.pull()
			world.window.on_cancel()
			world.take()
			eq(world.task("launcher").emit("__DLPID__:4242\n", ""), false)
			world.expect({
				events.PID_RECORDED,
				"task terminate launcher",
				events.PROCESS_CLEANUP,
			})
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({}, "the cleanup poll is already armed")
			eq(world.armed(), "0.25")
			world.on[SIGNAL] = exits(72)
			world.fire(0.25)
			world.expect({
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
			})
			eq(slot_is_free(world), true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Detached Process =======
-- ===================================
-- ===================================

helpers.describe("MLX download process cleanup", function()
	helpers.it("sends four TERM signals, then KILL", function()
		run({}, function(world)
			world.downloading()
			world.window.on_cancel()
			local signals = {}
			for _ = 1, 5 do world.fire(0.25) end
			for _, event in ipairs(world.take()) do
				signals[#signals + 1] = event:match("^signal (%u+)")
			end
			eq(table.concat(signals, " "), "TERM TERM TERM TERM KILL KILL")
		end)
	end)

	helpers.it("spends no TERM attempt on a process it could not identify", function()
		run({}, function(world)
			world.downloading()
			world.on[SIGNAL] = exits(74)
			world.window.on_cancel()
			for _ = 1, 4 do world.fire(0.25) end
			eq(table.concat(world.take(), "\n"):find("signal KILL", 1, true), nil)
			world.on[SIGNAL] = exits(75)
			world.fire(0.25)
			helpers.assert_contains(table.concat(world.take(), "\n"), SIGNAL)
			for _ = 1, 3 do world.fire(0.25) end
			world.take()
			world.fire(0.25)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
				"timer arm 0.25",
			}, "a refused TERM counts as an attempt")
		end)
	end)

	helpers.it("names why a process is kept", function()
		for code, reason in pairs({ [74] = "identity_unknown", [75] = "signal_refused", [1] = "probe_failed" }) do
			run({}, function(world)
				world.downloading()
				world.on[SIGNAL] = exits(code)
				eq(world.window.on_cancel(), false)
				helpers.assert_contains(table.concat(world.take(), "\n"),
					"\nlog error: MLX detached-download cleanup retained PID 4242 after " .. reason .. ".\ntimer arm 0.25")
			end)
		end
		run({}, function(world)
			world.downloading()
			world.on[SIGNAL] = "raise"
			eq(world.window.on_cancel(), false)
			helpers.assert_contains(table.concat(world.take(), "\n"), "retained PID 4242 after probe_failed.")
		end)
	end)

	helpers.it("accepts every success form of the shell", function()
		for _, answer in ipairs({ { true }, { 0 }, { nil, "exit", 0 } }) do
			run({}, function(world)
				world.downloading()
				world.on[SIGNAL] = function() return answer[1], answer[2], answer[3] end
				eq(world.window.on_cancel(), true)
				eq(table.concat(world.take(), "\n"):find("retained", 1, true), nil)
			end)
		end
	end)
end)

helpers.describe("MLX download process cleanup, part 2", function()
	helpers.it("lets go of a process that is gone or belongs to someone else", function()
		for _, code in ipairs({ 72, 73 }) do
			run({}, function(world)
				world.downloading()
				world.task("tail").finish(0, "", "")
				world.take()
				world.on[SIGNAL] = exits(code)
				eq(world.window.on_cancel(), true)
				world.expect({
					"timer cancel 0.5",
					events.MONITOR_STOPPED,
					events.CANCEL_NOTICE,
					"cancelled user_cancelled",
					events.PROCESS_SIGNALLED,
					events.SESSION_REMOVED,
				})
				eq(world.files[SESSION], nil)
				eq(slot_is_free(world), true)
			end)
		end
	end)

	helpers.it("trusts the exit file over any signal", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "1"
			eq(world.window.on_cancel(), true)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
			})
			eq(world.files[EXIT], nil)
		end)
	end)
end)

helpers.describe("MLX download process cleanup, part 3", function()
	helpers.it("waits when the exit file cannot be probed", function()
		run({}, function(world)
			world.downloading()
			world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
			eq(world.window.on_cancel(), false)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				events.CANCEL_NOTICE,
				"cancelled user_cancelled",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: MLX detached-download cleanup exit-file probe was refused: Permission denied.",
				"timer arm 0.25",
			})
			world.on["open " .. EXIT .. " r"] = nil
			world.files[EXIT] = "1"
			world.on["close " .. EXIT .. " r"] = "nil"
			world.fire(0.25)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: MLX detached-download cleanup exit-file probe close was refused: nil.",
				"timer arm 0.25",
			})
			world.on["close " .. EXIT .. " r"] = "raise"
			world.fire(0.25)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: Callback 'MLX detached-download cleanup exit-file probe close' raised.",
				"log error: MLX detached-download cleanup exit-file probe close was refused: injected refusal at close /tmp/hs_mlx_dl_4321.log.exit r.",
				"timer arm 0.25",
			})
			world.on["close " .. EXIT .. " r"] = "false"
			world.fire(0.25)
			eq(world.armed(), "0.25")
			world.on["close " .. EXIT .. " r"] = nil
			world.take()
			world.fire(0.25)
			world.expect({
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
			})
			eq(world.armed(), "")
		end)
		run({}, function(world)
			world.downloading()
			world.on["open " .. EXIT .. " r"] = "false"
			eq(world.window.on_cancel(), true, "an open without an error number proves no refusal")
			helpers.assert_contains(table.concat(world.take(), "\n"), SIGNAL)
		end)
	end)
end)
