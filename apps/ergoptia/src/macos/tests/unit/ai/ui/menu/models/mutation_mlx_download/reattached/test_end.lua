--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_end.lua

--- ==============================================================================
--- MODULE: MLX Download Reattachment
--- DESCRIPTION:
--- Takes back a detached download after a Hammerspoon reload: the window and the
--- log tail return, progress goes on, the exit file decides the end, and a
--- cancellation or a restart cleans the process and the session it left.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local LOG = world_support.LOG
local NEW_TAIL = "task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 " .. LOG
local START_TAIL = "task start tail | MLX reattached download log tail"
local TIMER_REFUSED = world_support.refuse_timer
local tail_stops = world_support.stops
local SESSION = world_support.SESSION

--- Returns the journal from the start of the tail on.
local function from_start(world)
	local journal = table.concat(world.take(), "\n")
	return journal:sub((assert(journal:find(START_TAIL, 1, true))))
end





-- ======================
-- ======================
-- ======= 1/ End =======
-- ======================
-- ======================

helpers.describe("MLX reattached completion", function()
	helpers.it("polls every three seconds, then installs on a zero exit", function()
		run({}, function(world)
			world.reattached()
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
			})
			world.files[EXIT] = "0"
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"task terminate tail",
				events.REATTACHED_CLEANED,
				"icon reset",
				events.INSTALLED_NOTICE,
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.obj.has_reattached_download(), true, "the tail is still being stopped")
			eq(world.task("tail").finish(15, "", ""), true)
			world.expect({})
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=free")
			eq(world.files[SESSION], nil)
			eq(world.pull(), true)
		end)
	end)

	helpers.it("reports a failed process", function()
		run({}, function(world)
			world.reattached()
			tail_stops(world)
			world.files[EXIT] = "3"
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"task terminate tail",
				events.REATTACHED_CLEANED,
				events.REATTACHED_FAILURE_NOTICE,
				"terminal false | process_failed",
				"log info: Reattach: download finished (exit=3).",
			})
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.reattached()
			tail_stops(world)
			world.files[EXIT] = "garbage"
			eq(world.fire(3), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "process_failed")
		end)
	end)
end)

helpers.describe("MLX reattached completion, part 2", function()
	helpers.it("checks the exit file half a second after the tail ended", function()
		run({}, function(world)
			world.reattached()
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({ "timer arm 0.5" })
			eq(world.slots(), "download=free tail=reattached", "the monitor still owns the slot")
			eq(world.fire(0.5), false)
			world.expect({ "open /tmp/hs_mlx_dl_4321.log.exit r" })
			eq(world.armed(), "3")
		end)
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.take()
			eq(world.fire(0.5), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 3",
				events.REATTACHED_CLEANED,
				"icon reset",
				events.INSTALLED_NOTICE,
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.fire(3)
			eq(world.armed(), "", "the poll ends the pending check")
		end)
	end)

	helpers.it("polls at once when the check after the tail cannot be armed", function()
		run({}, function(world)
			world.reattached()
			world.on["timer arm 0.5"] = TIMER_REFUSED
			world.files[EXIT] = "0"
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({
				"timer arm 0.5",
				"log error: MLX download 'tail_done' timer acquisition was refused.",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 3",
				events.REATTACHED_CLEANED,
				"icon reset",
				events.INSTALLED_NOTICE,
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
		end)
	end)
end)

helpers.describe("MLX reattached completion, part 3", function()
	helpers.it("cancels when the poll cannot probe the file or arm the next poll", function()
		run({}, function(world)
			world.reattached()
			world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
			eq(world.fire(3), false)
			world.expect({
				events.PROBE_REFUSED,
				"task terminate tail",
				events.PROBE_REFUSED,
				"timer arm 0.25",
				events.REATTACHED_FAILURE_NOTICE,
				"terminal false | exit_file_probe_failed",
			})
		end)
		run({}, function(world)
			world.reattached()
			world.on["timer arm 3"] = TIMER_REFUSED
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
				"log error: MLX download 'poll' timer acquisition was refused.",
				"task terminate tail",
				events.PROCESS_CLEANUP,
				events.REATTACHED_FAILURE_NOTICE,
				"terminal false | poll_timer_refused",
			})
		end)
		run({}, function(world)
			world.on["timer arm 3"] = TIMER_REFUSED
			eq(world.reattach(), false)
			local journal = table.concat(world.take(), "\n")
			world_support.assert_ended(journal, "poll_timer_refused")
			helpers.assert_contains(journal, "notify <mlx.download_failed> | ")
			eq(journal:find("window show", 1, true), nil)
		end)
	end)
end)

helpers.describe("MLX reattached completion, part 4", function()
	helpers.it("cancels when the exit code cannot be read", function()
		for hook, refusals in pairs({
			["content " .. EXIT .. " *l"] = { "nil", "raise" },
			["close " .. EXIT .. " r"] = { "nil", "false", "raise" },
		}) do
			for _, refusal in ipairs(refusals) do
				run({}, function(world)
					world.reattached()
					tail_stops(world)
					world.files[EXIT] = "0"
					local probed = hook:find("^content") ~= nil
					world.on[hook] = function(...)
						if not probed then
							probed = true
							return ...
						end
						world.on[hook] = nil
						if refusal == "raise" then error("refused", 0) end
						if refusal == "false" then return false end
						return nil
					end
					eq(world.fire(3), false)
					world_support.assert_ended(table.concat(world.take(), "\n"), "exit_file_read_failed", hook .. " " .. refusal)
				end)
			end
		end
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.take()
			world.once("open " .. EXIT .. " r", "raise")
			eq(world.fire(0.5), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: Callback 'MLX reattached exit-file probe' raised.",
				"timer cancel 3",
				events.PROCESS_CLEANUP,
				events.REATTACHED_FAILURE_NOTICE,
				"terminal false | exit_file_read_failed",
			})
		end)
	end)

	helpers.it("stops polling once the request is stale", function()
		run({}, function(world)
			world.reattached()
			world.current = false
			eq(world.fire(3), false)
			world.expect({})
			eq(world.task("tail").finish(0, "", ""), false)
			world.expect({})
		end)
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.current = false
			world.take()
			eq(world.fire(0.5), false)
			world.expect({})
		end)
	end)
end)

helpers.describe("MLX reattached completion, part 5", function()
	helpers.it("ends once for a tail that stops while it is being signalled", function()
		run({}, function(world)
			world.reattached()
			world.files[EXIT] = "0"
			world.once("task terminate tail", function()
				world.task("tail").finish(15, "", "")
				return true
			end)
			eq(world.fire(3), true)
			local terminals = 0
			for _, event in ipairs(world.take()) do
				if event:find("^terminal ") then terminals = terminals + 1 end
			end
			eq(terminals, 1)
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Tail Task =======
-- ============================
-- ============================

helpers.describe("MLX reattached log tail", function()
	helpers.it("monitors by the exit file alone when the tail cannot run", function()
		for hook, refusal in pairs({ [NEW_TAIL] = "nil", ["running tail"] = function() return false end }) do
			run({}, function(world)
				world.on[hook] = refusal
				eq(world.reattach(), true)
				eq(world.slots(), "download=free tail=reattached", hook)
				eq(world.armed(), "3")
				local journal = table.concat(world.take(), "\n")
				eq(journal:find("terminate", 1, true), nil)
				world.files[EXIT] = "0"
				eq(world.fire(3), true)
				eq(world.slots(), "download=free tail=free")
			end)
		end
	end)

	helpers.it("stops a tail that did not start", function()
		run({}, function(world)
			world.on[START_TAIL] = "false"
			tail_stops(world)
			eq(world.reattach(), true)
			eq(from_start(world), START_TAIL .. "\ntask terminate tail\n"
				.. "log success: Reattached download tail for 'Model B'.")
			eq(world.slots(), "download=free tail=reattached")
			eq(world.task("tail").emit("late\n", ""), false)
			world.expect({})
		end)
		run({}, function(world)
			world.on["running tail"] = "raise"
			eq(world.reattach(), true)
			eq(from_start(world), table.concat({
				START_TAIL,
				"log error: Callback 'MLX reattached tail running-state probe' raised.",
				"log error: MLX reattached tail running-state probe was inconclusive: injected refusal at running tail.",
				"task terminate tail",
				"log error: Callback 'MLX reattached tail running-state probe' raised.",
				"log error: MLX reattached tail running-state probe was inconclusive: injected refusal at running tail.",
				"log success: Reattached download tail for 'Model B'.",
			}, "\n"))
			eq(world.slots(), "download=free tail=tail", "an unproven stop keeps the task")
		end)
	end)

	helpers.it("reports a tail whose methods are missing", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").terminate = nil
			world.task("tail").isRunning = nil
			world.window.on_cancel()
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "log error: Callback 'MLX reattached tail cancellation' raised.\n"
				.. "log error: Callback 'MLX reattached tail running-state probe' raised.\n"
				.. "log error: MLX reattached tail running-state probe was inconclusive: "
				.. "task running-state method is unavailable.\n")
		end)
	end)

	helpers.it("keeps what the tail sends while it is being started", function()
		run({}, function(world)
			world.on[START_TAIL] = function()
				eq(world.task("tail").emit("one\n", ""), true)
				eq(world.task("tail").emit(nil, "two\n"), true)
				return true
			end
			eq(world.reattach(), true)
			eq(from_start(world), START_TAIL .. "\n"
				.. "window update 0 | 0 | 1000000000 | one\n | nil\n"
				.. "window update 0 | 0 | 1000000000 | two\n | nil\n"
				.. "log success: Reattached download tail for 'Model B'.")
		end)
	end)
end)

helpers.describe("MLX reattached log tail, part 2", function()
	helpers.it("checks the exit file when the tail ends while it is being started", function()
		run({}, function(world)
			world.on[START_TAIL] = function()
				eq(world.task("tail").emit("one\n", ""), true)
				eq(world.task("tail").finish(1, "", ""), true)
				eq(world.task("tail").emit("two\n", ""), false)
				return true
			end
			eq(world.reattach(), true)
			eq(from_start(world), START_TAIL .. "\n"
				.. "window update 0 | 0 | 1000000000 | one\n | nil\n"
				.. "timer arm 0.5\n"
				.. "log success: Reattached download tail for 'Model B'.")
			eq(world.slots(), "download=free tail=reattached")
		end)
		run({}, function(world)
			world.on[START_TAIL] = function()
				world.task("tail").finish(1, "", "")
				return false
			end
			eq(world.reattach(), true)
			eq(from_start(world), START_TAIL .. "\n"
				.. "log success: Reattached download tail for 'Model B'.")
			eq(world.slots(), "download=free tail=reattached")
		end)
	end)

	helpers.it("stops the tail when its first output finds a stale request", function()
		run({}, function(world)
			world.on[START_TAIL] = function()
				world.task("tail").emit("one\n", "")
				world.task("tail").emit("two\n", "")
				world.current = false
				return true
			end
			eq(world.reattach(), false)
			eq(from_start(world), START_TAIL .. "\ntask terminate tail")
		end)
	end)

	helpers.it("ignores a tail that ended", function()
		run({}, function(world)
			world.reattached()
			local tail = world.task("tail")
			tail.finish(0, "", "")
			world.take()
			eq(tail.emit("__BYTES__:500000000\n", ""), false)
			eq(tail.finish(0, "", ""), false)
			world.expect({})
		end)
	end)
end)
