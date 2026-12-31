--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_edges.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Edges
--- DESCRIPTION:
--- Covers what the nominal reattachment never meets: a manager without a window or
--- a task table, a shared slot another task took, a pause counted after each
--- callback, and the retries of a monitor whose state is not committed yet.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local LOG = world_support.LOG
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local NEW_TAIL = "task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 " .. LOG
local START_TAIL = "task start tail | MLX reattached download log tail"
local gone = world_support.exits(72)
local TIMER_REFUSED = world_support.refuse_timer

helpers.describe("MLX reattached download without collaborators", function()
	helpers.it("follows the log without a window", function()
		run({ window = false }, function(world)
			world.reattached()
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), true)
			world.expect({ "icon 📥 50%" })
		end)
	end)

	helpers.it("ends without a window when the exit file cannot be read at first", function()
		run({ window = false }, function(world)
			world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
			eq(world.reattach(), false)
		end)
	end)

	helpers.it("monitors without a task table when the tail does not start", function()
		run({ active_tasks = false }, function(world)
			world.on[START_TAIL] = "false"
			world_support.stops(world)
			eq(world.reattach(), true)
			eq(world.armed(), "3")
		end)
		run({ active_tasks = false }, function(world)
			world.reattached()
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({ "timer arm 0.5" })
		end)
	end)

	helpers.it("follows a session that records no log path", function()
		run({}, function(world)
			eq(world.reattach({ log_path = false }), true)
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "terminal_cmd=tail -f ''}")
			helpers.assert_contains(journal, "| -F -n +1 \n")
		end)
	end)
end)

helpers.describe("MLX reattached download shared slot", function()
	helpers.it("leaves the slot another task took", function()
		run({}, function(world)
			world.reattached()
			world.deps.active_tasks.download_tail = { kind = "stranger" }
			world.task("tail").finish(0, "", "")
			eq(world.slots(), "download=free tail=stranger", "after the end of the tail")
			world.files[EXIT] = "0"
			world.fire(3)
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=stranger", "after the release")
		end)
		run({}, function(world)
			world.reattached()
			world.deps.active_tasks.download_tail = { kind = "stranger" }
			world_support.stops(world)
			world.window.on_cancel()
			eq(world.slots(), "download=free tail=stranger", "after a stopped tail")
		end)
	end)

	helpers.it("names an exit file the cleanup cannot remove", function()
		run({}, function(world)
			world.reattached()
			world_support.stops(world)
			world.files[EXIT] = "1"
			world.on["remove " .. EXIT] = "raise"
			world.window.on_cancel()
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: Callback 'MLX reattached exit-file removal' raised.\n")
		end)
	end)

	helpers.it("retries a held removal once, then removes the session itself", function()
		run({}, function(world)
			world.reattached()
			world_support.stops(world)
			world.on[SIGNAL] = gone
			local retries = 0
			local remove = "remove unchanged " .. SESSION
			world.on[remove] = function()
				return false, "locked", { removed = false }, function()
					retries = retries + 1
					return true
				end
			end
			world.window.on_cancel()
			world.on[remove] = "false"
			world.fire(0.25)
			world.fire(0.25)
			eq(retries, 1)
			world.on[remove] = nil
			world.fire(0.25)
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=free", "a slot nobody else took is given back")
		end)
	end)

	helpers.it("counts one finished file", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").emit("__FILECOUNT__:1\n", "")
			world.expect({ "window update 0 | 0 | 1000000000 | __FILECOUNT__:1\n | 1" })
		end)
	end)

	helpers.it("guards its buttons and its tail under their own labels", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.window.on_retry()
			local seen = {}
			for _, label in ipairs(world.labels) do seen[label] = true end
			eq(seen["MLX reattached tail completion callback"], true)
			eq(seen["MLX reattached retry UI callback"], true)
		end)
	end)
end)

helpers.describe("MLX reattached download pause accounting", function()
	helpers.it("joins a pause after each finished callback", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").emit("x\n", "")
			eq(world.obj.pause_reattached_download(), true, "after a log chunk")
			world.obj.resume_reattached_download()
			world.task("tail").finish(0, "", "")
			eq(world.obj.pause_reattached_download(), true, "after the end of the tail")
			world.obj.resume_reattached_download()
			world.fire(3)
			eq(world.obj.pause_reattached_download(), true, "after a poll")
		end)
	end)

	helpers.it("refuses a second resume while the first one arms its timers", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.fire(3)
			local nested
			world.once("timer arm 3", function(...)
				nested = world.obj.resume_reattached_download()
				return ...
			end)
			eq(world.obj.resume_reattached_download(), true)
			eq(nested, false)
		end)
	end)

	helpers.it("counts a timer armed while another one is armed by the resume", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.fire(3)
			local settled
			world.once("timer arm 3", function(...)
				world.task("tail").finish(0, "", "")
				settled = world.obj.pause_reattached_download()
				return ...
			end)
			eq(world.obj.resume_reattached_download(), false)
			eq(settled, false, "the resumed poll is still being armed")
		end)
	end)

	helpers.it("keeps every parked timer when a pause interrupts the resume", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.obj.pause_reattached_download()
			world.fire(3)
			world.fire(0.5)
			local paused = false
			for _, delay in ipairs({ 3, 0.5 }) do
				world.on["timer arm " .. delay] = function(...)
					if not paused then
						paused = true
						world.obj.pause_reattached_download()
					end
					return ...
				end
			end
			eq(world.obj.resume_reattached_download(), false)
			eq(world.armed(), "")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "0.5 3")
		end)
	end)
end)

helpers.describe("MLX reattached download interrupted poll", function()
	helpers.it("parks a poll that a pause interrupts while it is armed again", function()
		run({}, function(world)
			world.reattached()
			world.once("timer arm 3", function(...)
				world.obj.pause_reattached_download()
				return ...
			end)
			eq(world.fire(3), true)
			eq(table.concat(world.take(), "\n"):find("terminal", 1, true), nil, "a parked poll cancels nothing")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "3")
		end)
	end)

	helpers.it("reports no attachment when a pause meets a refused tail", function()
		run({}, function(world)
			world.on[NEW_TAIL] = function()
				world.obj.pause_reattached_download()
				return nil
			end
			eq(world.reattach(), false)
			eq(table.concat(world.take(), "\n"):find("log success", 1, true), nil)
		end)
	end)
end)

helpers.describe("MLX reattached download uncommitted resume", function()
	--- Parks a monitor whose tail ended, and resumes it before the state is committed.
	--- @param world table
	--- @return table state Set state.committed to commit the resume.
	local function resumed_early(world)
		local state = { committed = false }
		world.reattached()
		world.obj.pause_reattached_download()
		world.task("tail").finish(0, "", "")
		world.obj.resume_reattached_download({
			is_current = function() return state.committed end,
			resume_is_current = function() return true end,
		})
		world.take()
		return state
	end

	helpers.it("asks again until the resume is committed, then ends the download", function()
		run({}, function(world)
			local state = resumed_early(world)
			world.files[EXIT] = "0"
			world.fire(0)
			world.fire(0.05)
			world.expect({ "timer arm 0.05", "timer arm 0.05" })
			state.committed = true
			eq(world.fire(0.05), true)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("names the check it cannot arm again", function()
		run({}, function(world)
			resumed_early(world)
			world.on["timer arm 0.05"] = TIMER_REFUSED
			eq(world.fire(0), false)
			world.expect({ "timer arm 0.05",
				"log error: MLX download 'resume_commit' timer acquisition was refused." })
		end)
	end)

	helpers.it("asks again for the exit file when no poll is left, then ends the download", function()
		run({}, function(world)
			local state = resumed_early(world)
			world.fire(3)
			state.committed = true
			eq(world.fire(0), true)
			world.on["timer arm 0.25"] = nil
			world.expect({ "open " .. EXIT .. " r", "timer arm 0.25" }, "the uncommitted poll was dropped")
			world.files[EXIT] = "0"
			eq(world.fire(0.25), true)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)
