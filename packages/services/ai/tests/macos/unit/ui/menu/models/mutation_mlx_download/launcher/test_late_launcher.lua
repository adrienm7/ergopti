--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_late_launcher.lua

--- ==============================================================================
--- MODULE: MLX Download Launcher Out Of Step
--- DESCRIPTION:
--- A launcher that answers while the download is being canceled, restarted or
--- left by its caller: the user keeps the outcome they asked for, the log names
--- the real exit, and an answer nobody waits for is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local START = "task start launcher | MLX detached download launcher"
local CONSTRUCT = "task new MLX detached download launcher | "
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local SECOND_SCRIPT = "/tmp/hs_mlx_dl_4322.sh"

--- Returns the journal since the last call as one text.
--- @param world table
--- @return string journal
local function story(world) return table.concat(world.take(), "\n") end

--- Counts one exact journal line.
--- @param journal string
--- @param line string
--- @return number count
local function count(journal, line)
	local found = 0
	for text in journal:gmatch("[^\n]+") do
		if text == line then found = found + 1 end
	end
	return found
end

--- Withdraws the caller at its n-th freshness check from now on, for that check only.
--- @param world table
--- @param position number
local function stale_at(world, position)
	local checks = 0
	world.on.is_current = function()
		checks = checks + 1
		return checks ~= position
	end
end





-- ==================================
-- ==================================
-- ======= 1/ Launcher Output =======
-- ==================================
-- ==================================

helpers.describe("MLX launcher output", function()
	helpers.it("shows exactly the lines of the stream that spoke", function()
		run({}, function(world)
			world.pull()
			world.take()
			local launcher = world.task("launcher")
			launcher.emit(nil, "from stderr\n")
			world.expect({ "window update 0 | 0 | 1000000000 | from stderr\n | nil" })
			launcher.emit("from stdout\n", nil)
			launcher.emit("next\n", "")
			world.expect({
				"window update 0 | 0 | 1000000000 | from stdout\n | nil",
				"window update 0 | 0 | 1000000000 | next\n | nil",
			})
		end)
	end)

	helpers.it("decodes no session it could not read", function()
		run({}, function(world)
			world.pull()
			world.on["content " .. world_support.SESSION .. " *a"] = "raise"
			world.take()
			eq(world.task("launcher").emit("__DLPID__:4242\n", ""), false)
			helpers.assert_contains(story(world), "cancelled session_pid_write_failed")
			local labels = table.concat(world.labels, "\n")
			helpers.assert_contains(labels, "MLX download session PID read")
			helpers.assert_nil(labels:find("MLX download session PID decode", 1, true),
				"the failure text of a read is no session")
		end)
	end)

	helpers.it("names the launcher whose start and stop were both refused", function()
		run({}, function(world)
			world.on[START] = "false"
			world.on["task terminate launcher"] = "false"
			eq(world.pull(), false)
			eq(count(story(world),
				"log error: MLX detached download launcher cancellation was refused: false."), 2,
				"the refused start, then the cancellation, each name their task")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Late Answers =======
-- ===============================
-- ===============================

helpers.describe("MLX launcher answering out of step", function()
	helpers.it("keeps a cancellation made while the launcher was refused", function()
		run({}, function(world)
			world.on[CONSTRUCT .. world_support.SH] = function()
				world.window.on_cancel()
				return nil
			end
			eq(world.pull(), false)
			local journal = story(world)
			world_support.assert_ended(journal, "user_cancelled")
			eq(count(journal, "icon reset"), 1, "only the cancellation resets the icon")
			eq(world.task("launcher").emit("late\n", ""), false, "a refused launcher has no reader")
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("keeps a cancellation from the window of the first attempt while the second is refused", function()
		run({}, function(world)
			world.pull()
			local first_window = world.window
			first_window.on_retry()
			world.task("launcher").finish(15, "", "")
			world.on[CONSTRUCT .. SECOND_SCRIPT] = function()
				first_window.on_cancel()
				return nil
			end
			world.take()
			world.fire(0.05)
			local journal = story(world)
			helpers.assert_contains(journal, CONSTRUCT .. SECOND_SCRIPT)
			world_support.assert_ended(journal, "user_cancelled")
			eq(count(journal, "icon reset"), 0)
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("signals the second launcher once when it still speaks after the first window canceled", function()
		run({}, function(world)
			world.pull()
			local first_window = world.window
			first_window.on_retry()
			world.task("launcher").finish(15, "", "")
			world.fire(0.05)
			world.take()
			first_window.on_cancel()
			local journal = story(world)
			world_support.assert_ended(journal, "user_cancelled")
			eq(count(journal, "task terminate launcher"), 1)
			eq(world.task("launcher").emit("still here\n", ""), false)
			world.expect({}, "a line of a canceled launcher does nothing")
			world.task("launcher").finish(15, "", "")
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)

helpers.describe("MLX launcher answering out of step, part 2", function()
	helpers.it("logs the real exit of a launcher that ended while its caller was away", function()
		run({}, function(world)
			world.on[START] = function()
				world.task("launcher").finish(9, "out", "err")
				stale_at(world, 1)
				return true
			end
			eq(world.pull(), false)
			helpers.assert_contains(story(world),
				"log error: MLX download launcher failed (exit=9, step=unknown, cause=exit, ")
		end)
	end)

	helpers.it("cancels a download its caller left right after the launcher started", function()
		run({}, function(world)
			world.on[START] = function()
				stale_at(world, 2)
				return true
			end
			eq(world.pull(), false)
			local journal = story(world)
			world_support.assert_ended(journal, "stale")
			eq(count(journal, "task terminate launcher"), 1)
		end)
	end)
end)

helpers.describe("MLX launcher naming its process only when it ends", function()
	for _, stream in ipairs({ "stdout", "stderr" }) do
		helpers.it("stops the process of a canceled download named on " .. stream, function()
			run({}, function(world)
				world.pull()
				eq(world.window.on_cancel(), true)
				world.take()
				local named = "__DLPID__:4242\n"
				world.task("launcher").finish(0, stream == "stdout" and named or nil,
					stream == "stderr" and named or nil)
				helpers.assert_contains(story(world), SIGNAL)
				world.on[SIGNAL] = world_support.exits(72)
				world.fire(0.25)
				eq(world.files[world_support.SESSION], nil, "nothing is left to take back after a reload")
				eq(world.armed(), "")
			end)
		end)
	end

	helpers.it("stops it before the restart asked for meanwhile", function()
		run({}, function(world)
			world.pull()
			eq(world.window.on_retry(), true)
			world.task("launcher").finish(0, "__DLPID__:4242\n", "")
			world.take()
			world.fire(0.05)
			world.expect({ "timer arm 0.05" }, "the restart waits for the first process")
			world.on[SIGNAL] = world_support.exits(72)
			world.fire(0.25)
			helpers.assert_contains(story(world), SIGNAL)
			world.fire(0.05)
			world.expect({ events.SECOND_LAUNCH })
		end)
	end)

	helpers.it("reads nothing more from a launcher restarted while it starts", function()
		run({}, function(world)
			local answer
			world.once(START, function()
				world.window.on_retry()
				answer = world.task("launcher").emit("__DLPID__:4242\n", "")
				return true
			end)
			world.pull()
			eq(answer, false)
		end)
	end)
end)
