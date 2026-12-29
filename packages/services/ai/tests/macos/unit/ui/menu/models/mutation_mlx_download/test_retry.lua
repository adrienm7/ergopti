--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_retry.lua

--- ==============================================================================
--- MODULE: MLX Download Retry and Presentation
--- DESCRIPTION:
--- Restarts a download from its progress window: the first attempt is retired
--- completely before the second one starts, in the same slot. Also checks that a
--- download writes only to the window session it opened itself.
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
local tail_stops = world_support.stops





-- ========================
-- ========================
-- ======= 1/ Retry =======
-- ========================
-- ========================

helpers.describe("MLX download retry", function()
	helpers.it("retires the first attempt, then starts a second one in the same slot", function()
		run({}, function(world)
			world.downloading()
			eq(world.window.on_retry_start(), true)
			eq(world.window.on_retry(), true)
			world.expect({
				"abort cleared",
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				events.PROCESS_CLEANUP,
				"timer arm 0.05",
			})
			eq(world.window.on_retry(), false, "a second click changes nothing")
			world.expect({})
			local first_tail = world.task("tail")
			world.fire(0.05)
			world.expect({ "timer arm 0.05" }, "the restart waits for the first process")
			eq(first_tail.finish(15, "", ""), true)
			world.expect({})
			world.on[SIGNAL] = gone
			world.fire(0.25)
			world.expect({
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
			})
			eq(world.fire(0.05), true)
			world.expect({ events.SECOND_LAUNCH })
			eq(world.slots(), "download=launcher tail=free")
			eq(first_tail.emit("late\n", ""), false)
			eq(first_tail.finish(0, "", ""), false)
			world.expect({})
			world.detach()
			world.files["/tmp/hs_mlx_dl_4322.log.exit"] = "0"
			world.take()
			eq(world.fire(3), true)
			eq(world.server.success("done"), true)
			local journal = world.take()
			eq(journal[#journal], "success done", "the caller learns one result for both attempts")
		end)
	end)
end)

helpers.describe("MLX download retry before its process is known", function()
	helpers.it("restarts even when the first attempt names its process only after the click", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.window.on_retry(), true)
			local launcher = world.task("launcher")
			eq(launcher.emit("__DLPID__:4242\n", ""), false)
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("\ncancelled ", 1, true), nil, "the restart asked for is not canceled")
			world.on[SIGNAL] = gone
			world.fire(0.25)
			world.expect({ events.PROCESS_SIGNALLED, events.SESSION_REMOVED },
				"the process of the first attempt is stopped")
			launcher.finish(15, "", "")
			world.take()
			eq(world.fire(0.05), true)
			world.expect({ events.SECOND_LAUNCH })
		end)
	end)

	helpers.it("restarts from a launcher that has not reported a process", function()
		run({}, function(world)
			world.pull()
			local first = world.task("launcher")
			first.emit("half", "")
			world.take()
			eq(world.window.on_retry(), true)
			world.expect({
				"task terminate launcher",
				"icon reset",
				"timer arm 0.05",
			})
			eq(first.finish(15, "", ""), false)
			world.expect({})
			eq(world.fire(0.05), true)
			world.expect({
				events.SESSION_REMOVED,
				events.SECOND_LAUNCH,
			})
			eq(first.emit("late\n", ""), false)
			eq(first.finish(0, "", ""), false)
			world.expect({})
			eq(world.task("launcher").emit("new\n", ""), true)
			world.expect({ "window update 0 | 0 | 1000000000 | new\n | nil" }, "the second attempt starts its log afresh")
		end)
	end)
end)

helpers.describe("MLX download retry, part 2", function()
	helpers.it("waits until the session of the first attempt is removed", function()
		run({}, function(world)
			world.downloading()
			tail_stops(world)
			world.on[SIGNAL] = gone
			world.on["remove " .. SESSION] = "false"
			eq(world.window.on_retry(), true)
			world.take()
			eq(world.fire(0.05), true)
			world.expect({
				events.SESSION_REMOVED,
				"timer arm 0.05",
			})
			world.on["remove " .. SESSION] = nil
			eq(world.fire(0.05), true)
			eq(world.files[SESSION]:match("hs_mlx_dl_%d+%.log"), "hs_mlx_dl_4322.log")
		end)
	end)

	helpers.it("ends the download when the restart cannot be armed", function()
		run({}, function(world)
			world.downloading()
			tail_stops(world)
			world.on[SIGNAL] = gone
			world.on["timer arm 0.05"] = TIMER_REFUSED
			eq(world.window.on_retry(), false)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
				"timer arm 0.05",
				"log error: MLX download 'retry' timer acquisition was refused.",
				"cancelled retry_timer_refused",
			})
			world.on["timer arm 0.05"] = nil
			eq(world.pull(), true, "the slot is free again")
		end)
		run({}, function(world)
			world.downloading()
			world.window.on_retry()
			world.on["timer arm 0.05"] = TIMER_REFUSED
			world.take()
			eq(world.fire(0.05), false)
			world.expect({
				"timer arm 0.05",
				"log error: MLX download 'retry' timer acquisition was refused.",
				"cancelled retry_timer_refused",
			})
			world.task("tail").finish(15, "", "")
			world.on[SIGNAL] = gone
			world.fire(0.25)
			world.on["timer arm 0.05"] = nil
			eq(world.pull(), true)
		end)
	end)
end)

helpers.describe("MLX download retry, part 3", function()
	helpers.it("lets the user cancel while the restart waits", function()
		run({}, function(world)
			world.downloading()
			world.window.on_retry()
			world.take()
			eq(world.window.on_cancel(), false)
			world.expect({
				"timer cancel 0.05",
				"timer cancel 0.25",
				"cancelled user_cancelled",
				"task terminate tail",
				events.PROCESS_CLEANUP,
			})
			eq(world.armed(), "0.25", "no restart is left")
			world.task("tail").finish(15, "", "")
			world.on[SIGNAL] = gone
			world.fire(0.25)
			eq(world.pull(), true)
		end)
	end)

	helpers.it("does not restart a stale request", function()
		run({}, function(world)
			world.downloading()
			tail_stops(world)
			world.on[SIGNAL] = gone
			world.window.on_retry()
			world.current = false
			world.take()
			eq(world.fire(0.05), false)
			world.expect({ "cancelled stale" })
			world.current = true
			eq(world.pull(), true)
		end)
		run({}, function(world)
			world.downloading()
			world.current = false
			eq(world.window.on_retry(), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "stale")
		end)
	end)

	helpers.it("does not restart into the window of another download", function()
		run({}, function(world)
			world.downloading()
			tail_stops(world)
			world.on[SIGNAL] = gone
			world.window.on_retry()
			world.session = world.session + 1
			world.take()
			eq(world.fire(0.05), false)
			world.expect({
				"log debug: MLX progress presentation superseded; stale UI effects suppressed (session=1).",
				"cancelled presentation_superseded",
			})
			eq(world.pull(), true)
		end)
		run({}, function(world)
			world.downloading()
			world.session = world.session + 1
			eq(world.window.on_retry(), false)
			world.expect({
				"log debug: MLX progress presentation superseded; stale UI effects suppressed (session=1).",
			})
			eq(world.armed(), "3 30", "the download goes on")
		end)
	end)
end)

helpers.describe("MLX download retry, part 4", function()
	helpers.it("does not restart an installed download", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.fire(3)
			world.server.success()
			world.take()
			eq(world.window.on_retry(), false)
			world.expect({})
		end)
	end)

	helpers.it("guards every boundary of a retry under its own label", function()
		run({}, function(world)
			world.downloading()
			tail_stops(world)
			world.labels = {}
			world.window.on_retry()
			world.on[SIGNAL] = gone
			world.fire(0.25)
			world.fire(0.05)
			local kept = {}
			for _, label in ipairs(world.labels) do
				if label ~= "MLX download freshness check" and not label:find("^MLX Python") then
					kept[#kept + 1] = label
				end
			end
			table.sort(kept)
			local unique = {}
			for _, label in ipairs(kept) do
				if unique[#unique] ~= label then unique[#unique + 1] = label end
			end
			world.journal = unique
			world.expect({
				"MLX detached download launcher post-start running-state probe",
				"MLX detached launcher construction transaction",
				"MLX detached launcher start transaction",
				"MLX detached-download cleanup exit-file probe open",
				"MLX detached-download cleanup identity probe",
				"MLX download cancellation icon reset",
				"MLX download cleanup timer acquisition",
				"MLX download cleanup timer callback",
				"MLX download initial icon",
				"MLX download log tail cancellation",
				"MLX download log tail running-state probe",
				"MLX download poll timer cancellation",
				"MLX download retry UI callback",
				"MLX download retry timer acquisition",
				"MLX download retry timer callback",
				"MLX download session candidate close",
				"MLX download session candidate open",
				"MLX download session candidate write",
				"MLX download session close",
				"MLX download session open",
				"MLX download session publication",
				"MLX download session read",
				"MLX download session removal",
				"MLX download timeout timer cancellation",
				"MLX launcher chmod",
				"MLX launcher script close",
				"MLX launcher script open",
				"MLX launcher script write",
				"MLX progress presentation show",
			})
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Window Session =======
-- =================================
-- =================================

helpers.describe("MLX download window session", function()
	helpers.it("writes nothing to a window another download took over, and says so once", function()
		for _, takeover in ipairs({
			function(world) world.session = world.session + 1 end,
			function(world) world.window_active = false end,
			function(world) world.on.session_id = "raise" end,
			function(world) world.on.is_active = "raise" end,
			function(world) world.on.is_active = function() return "yes" end end,
		}) do
			run({}, function(world)
				world.downloading()
				takeover(world)
				world.task("tail").emit("__BYTES__:500000000\n", "")
				world.task("tail").emit("again\n", "")
				world.expect({
					"log debug: MLX progress presentation superseded; stale UI effects suppressed (session=1).",
					"icon 📥 50%",
					"icon 📥 50%",
				})
				eq(world.window.on_resolve(), false)
				eq(world.window.on_retry_start(), false)
				world.expect({}, "the buttons of the lost window do nothing")
			end)
		end
	end)

	helpers.it("still cancels from the closing window", function()
		run({}, function(world)
			world.downloading()
			world.window_active = false
			eq(world.window.on_abort(), true)
			eq(world.window.on_cancel(), true)
			local journal = table.concat(world.take(), "\n")
			eq(journal:sub(1, 13), "abort marked\n")
			world_support.assert_ended(journal, "user_cancelled")
			eq(journal:find("window complete", 1, true), nil)
		end)
	end)

	helpers.it("downloads without progress when the window did not open", function()
		local function hidden(prepare, detail)
			run({}, function(world)
				prepare(world)
				eq(world.pull(), true)
				local journal = table.concat(world.take(), "\n")
				if detail then helpers.assert_contains(journal, "\n" .. detail .. "\nicon 📥 0%") end
				eq(world.detach(), true)
				world.take()
				world.task("tail").emit("line\n", "")
				world.expect({}, "an unowned window receives nothing")
			end)
		end
		local shown = "window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,"
			.. "on_resolve=function,on_retry=function,on_retry_start=function,"
			.. "terminal_cmd=tail -f '/tmp/hs_mlx_dl_4321.log'}"
		for _, refusal in ipairs({ "false", "nil", "raise", function() return 1 end }) do
			hidden(function(world) world.on[shown] = refusal end)
		end
		for _, session in ipairs({ -1, 0.5, "1" }) do
			hidden(function(world) world.session = session end,
				"log error: MLX progress window session acquisition failed.")
		end
		hidden(function(world) world.on.session_id = "raise" end,
			"log error: MLX progress window session acquisition failed.")
		for _, answer in ipairs({ function() return 0 end, function() return 2 end, "raise" }) do
			hidden(function(world)
				world.on[shown] = function() world.on.session_id = answer end
			end, "log error: MLX progress window did not publish a valid session.")
		end
	end)
end)

helpers.describe("MLX download window session, part 2", function()
	helpers.it("downloads without a window that has no session contract", function()
		for _, missing in ipairs({ "session_id", "is_active" }) do
			run({}, function(world)
				package.loaded["updater.ui.download_window"][missing] = nil
				eq(world.pull(), true)
				local journal = world.take()
				eq(journal[1], "log error: MLX progress window session contract is unavailable.")
				eq(table.concat(journal, "\n"):find("window show", 1, true), nil)
			end)
		end
	end)

	helpers.it("passes the arguments and the results of an owned button", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.window.on_retry_start(), true)
			eq(world.window.on_abort(), true)
			world.expect({ "abort cleared", "abort marked" })
			eq(world.window.kind, "mlx_model")
		end)
	end)

	helpers.it("ignores a button pressed while the window opens", function()
		run({}, function(world)
			local pressed
			local module = package.loaded["updater.ui.download_window"]
			local show = module.show
			module.show = function(options)
				show(options)
				pressed = options.on_retry_start()
				return true
			end
			eq(world.pull(), true)
			eq(pressed, false, "the window has no owner before show returned")
			eq(world.window.on_retry_start(), true)
		end)
	end)

	helpers.it("does not reopen a window that another download replaced", function()
		run({}, function(world)
			world.pull()
			local first = world.task("launcher")
			world.window.on_retry()
			first.finish(15, "", "")
			world.on["exec chmod +x /tmp/hs_mlx_dl_4322.sh"] = function()
				world.session = world.session + 1
				return true
			end
			world.take()
			eq(world.fire(0.05), true)
			eq(table.concat(world.take(), "\n"):find("window show", 1, true), nil)
		end)
	end)
end)
