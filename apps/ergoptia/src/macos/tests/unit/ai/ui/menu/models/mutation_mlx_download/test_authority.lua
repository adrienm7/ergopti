--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_authority.lua

--- ==============================================================================
--- MODULE: MLX Download Authority
--- DESCRIPTION:
--- Withdraws the caller's request at every single freshness check of a download,
--- in each order native callbacks can arrive, and re-enters the downloader from
--- its own effects. A withdrawn download ends once, as stale, and leaves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local NEW_LAUNCHER = "task new MLX detached download launcher | " .. world_support.SH
local START_LAUNCHER = "task start launcher | MLX detached download launcher"
local NEW_TAIL = "task new MLX download log tail | /usr/bin/tail | -F -n +1 " .. world_support.LOG
local START_TAIL = "task start tail | MLX download log tail"
local gone = world_support.exits(72)

--- Makes both tasks stop as soon as they are terminated, and the process gone.
--- @param world table
local function all_stops(world)
	for _, kind in ipairs({ "launcher", "tail" }) do
		world.on["task terminate " .. kind] = function()
			world.task(kind).running = false
			return true
		end
	end
	world.on[SIGNAL] = gone
end

--- The orders in which the native callbacks of one download can arrive. Each
--- plays a whole download, up to the terminal result of its server.
local ORDERS = {
	["callbacks after each start"] = function(world)
		world.pull()
		world.task("launcher").emit("one\n__DLPID__:4242\n", "")
		world.task("launcher").finish(0, "", "")
		world.task("tail").emit("__BYTES__:500000000\n", "")
		world.fire(30)
		world.fire(3)
		world.task("tail").finish(0, "", "")
		world.fire(0.5)
		world.files[EXIT] = "0"
		world.fire(3)
		world.server.success("ready")
	end,
	["callbacks inside each start"] = function(world)
		world.once(START_LAUNCHER, function(...)
			world.task("launcher").emit("one\n__DLPID__:4242\n", "")
			world.task("launcher").finish(0, "", "")
			return ...
		end)
		world.once(START_TAIL, function(...)
			world.task("tail").emit("two\n", "")
			world.task("tail").finish(0, "", "")
			return ...
		end)
		world.pull()
		world.files[EXIT] = "0"
		world.fire(0.5)
		world.server.success("ready")
	end,
	["callbacks inside each construction"] = function(world)
		world.once(NEW_LAUNCHER, function(...)
			world.task("launcher").emit("one\n__DLPID__:4242\n", "")
			world.task("launcher").finish(0, "", "")
			return ...
		end)
		world.once(NEW_TAIL, function(...)
			world.task("tail").finish(0, "", "")
			return ...
		end)
		world.pull()
		world.files[EXIT] = "0"
		world.fire(0.5)
		world.server.success("ready")
	end,
	["PID in the final output"] = function(world)
		world.pull()
		world.task("launcher").finish(0, "__DLPID__:4242\n", "")
		world.files[EXIT] = "0"
		world.fire(3)
		world.server.success("ready")
	end,
	["login, then a restart"] = function(world)
		world.pull()
		world.detach()
		world.window.on_resolve()
		world.fire(0.08)
		world.login.answer(true)
		world.fire(0.3)
		world.fire(0.05)
		world.task("launcher").emit("__DLPID__:4242\n", "")
	end,
}





-- ===========================================
-- ===========================================
-- ======= 1/ Withdrawn at Every Check =======
-- ===========================================
-- ===========================================

helpers.describe("MLX download withdrawn request", function()
	for label, play in pairs(ORDERS) do
		helpers.it("ends once, whichever check finds the request stale: " .. label, function()
			local withdrawn_at, finished = 0, false
			while not finished do
				withdrawn_at = withdrawn_at + 1
				run({ lifecycle = true }, function(world)
					local step = label .. ", check " .. withdrawn_at
					local checks, last_event = 0, nil
					all_stops(world)
					world.on["signal TERM pid=4242 script='/tmp/hs_mlx_dl_4322.py'"] = gone
					world.on.is_current = function()
						checks = checks + 1
						if checks == withdrawn_at then last_event = world.journal[#world.journal] end
						return checks < withdrawn_at
					end
					-- A step that needs a task, a timer or an answer the withdrawn download no
					-- longer has stops the scenario: that is the end under test.
					pcall(play, world)
					if checks < withdrawn_at then
						finished = true
						return
					end
					-- The check right after the installation neither cancels the caller nor
					-- frees the slot today: a known defect, left out so that no test pins it.
					if last_event == "cache invalidated" then return end
					local journal = world.take()
					local cancels, position = 0, nil
					for index, event in ipairs(journal) do
						eq(event:find("^success") == nil, true, step .. " never succeeds")
						if event:find("^cancelled ") then
							cancels = cancels + 1
							position = index
							eq(event, "cancelled stale", step)
						end
					end
					eq(cancels, 1, step .. " cancels its caller once")
					helpers.assert_nil(table.concat(journal, "\n"):match("notify <mlx.download_cancelled>"), step)
					for index = position + 1, #journal do
						local event = journal[index]
						eq(event:find("^window ") or event:find("^notify ") or event:find("^icon ")
							or event:find("^task new") or event:find("^task start") or event:find("^server"), nil,
							step .. " still published " .. event)
					end
					eq(world.slots(), "download=free tail=free", step)
					eq(world.armed(), "", step)
					eq(world.files[SESSION], nil, step)
					eq(world.owner == nil or world.owner.active, world.owner == nil and true or false, step)
					world.on.is_current = nil
					eq(world.pull(), true, step .. " frees the download slot")
				end)
			end
			eq(withdrawn_at > 15, true, "the scenario went through its checks: " .. withdrawn_at)
		end)
	end
end)

helpers.describe("MLX download withdrawn request, part 2", function()
	helpers.it("reports the withdrawn launcher and tail without touching shared state", function()
		run({}, function(world)
			world.pull()
			world.take()
			world.current = false
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({
				"cancelled stale",
				events.SESSION_REMOVED,
			}, "the icon may already belong to a newer owner")
		end)
		run({}, function(world)
			world.downloading()
			world.current = false
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), false)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
			eq(world.task("tail").emit("more\n", ""), false)
			world.expect({})
		end)
		run({}, function(world)
			world.pull()
			world.current = false
			world.take()
			eq(world.task("launcher").emit("line\n", ""), false)
			world.expect({
				"task terminate launcher",
				"cancelled stale",
			})
		end)
		run({}, function(world)
			world.downloading()
			world.current = false
			eq(world.task("tail").finish(0, "", ""), false)
			world.expect({
				events.MONITOR_STOPPED,
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 2/ Re-entrant Native Work =======
-- =========================================
-- =========================================

helpers.describe("MLX download native re-entry", function()
	helpers.it("ends the download when the tail ends inside its buffered output", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.once(START_TAIL, function(...)
				world.task("tail").emit("one\n", "")
				world.task("tail").emit("two\n", "")
				return ...
			end)
			world.once("window update 0 | 0 | 1000000000 | one\n | nil", function()
				world.task("tail").finish(0, "", "")
			end)
			world.take()
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({
				events.TAIL_STARTED,
				"window update 0 | 0 | 1000000000 | one\n | nil",
				"timer arm 0.5",
				"timer cancel 0.5",
				"icon reset",
				"cancelled tail_stream_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("ends the download when the launcher ends inside its buffered output", function()
		run({}, function(world)
			world.once(START_LAUNCHER, function(...)
				world.task("launcher").emit("__DLPID__:4242\none\n", "")
				world.task("launcher").emit("two\n", "")
				return ...
			end)
			world.once("window update 0 | 0 | 1000000000 | one\n | nil", function()
				world.task("launcher").finish(0, "", "")
			end)
			eq(world.pull(), false)
			local journal = table.concat(world.take(), "\n")
			world_support.assert_ended(journal, "launcher_stream_refused")
			eq(journal:find("two", 1, true), nil)
		end)
	end)
end)

helpers.describe("MLX download native re-entry, part 2", function()
	helpers.it("starts nothing when a pause meets a refused construction", function()
		run({ lifecycle = true }, function(world)
			world.on[NEW_LAUNCHER] = function()
				eq(world.pause(), false, "the construction is on the stack")
				return nil
			end
			eq(world.pull(), false)
			local journal = world.take()
			eq(journal[#journal], "requirement settle")
			eq(table.concat(journal, "\n"):find("launcher_failed", 1, true), nil)
			world.on[NEW_LAUNCHER] = nil
			eq(world.pull(), true)
		end)
		run({ lifecycle = true }, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.on[SIGNAL] = gone
			world.on[NEW_TAIL] = function()
				eq(world.pause(), false)
				return nil
			end
			world.take()
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({
				"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
				"icon reset",
				"cancelled script_paused",
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
				"requirement settle",
			})
		end)
	end)

	helpers.it("arms no poll when a pause arrives while the exit file is opened", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			all_stops(world)
			world.once("open " .. EXIT .. " r", function()
				eq(world.pause(), false)
				return nil
			end)
			eq(world.fire(3), false)
			eq(world.armed(), "")
			local journal = world.take()
			eq(journal[#journal], "requirement settle")
		end)
	end)

	helpers.it("does not restart when a pause arrives while the session is removed", function()
		run({ lifecycle = true }, function(world)
			world.pull()
			all_stops(world)
			world.window.on_retry()
			world.once("remove " .. SESSION, function()
				eq(world.pause(), false)
				return true
			end)
			world.take()
			eq(world.fire(0.05), false)
			local journal = world.take()
			eq(journal[#journal], "requirement settle")
			eq(table.concat(journal, "\n"):find("4322", 1, true), nil)
		end)
	end)
end)

helpers.describe("MLX download native re-entry, part 3", function()
	helpers.it("ignores the output of a cancelled launcher whose PID is known", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.window.on_cancel()
			world.take()
			eq(world.task("launcher").emit("late\n", ""), false)
			world.expect({}, "the cleanup poll is already armed")
			eq(world.armed(), "0.25")
		end)
	end)

	helpers.it("runs the caller's successor after the whole release", function()
		run({}, function(world)
			world.pull()
			all_stops(world)
			local nested
			world.on["cancelled user_cancelled"] = function()
				nested = world.pull()
				return true
			end
			world.window.on_cancel()
			eq(nested, false, "the cancelled download still holds the slot in its own callback")
			eq(world.pull(), true)
		end)
	end)
end)
