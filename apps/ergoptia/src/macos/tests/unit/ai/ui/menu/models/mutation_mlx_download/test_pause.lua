--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_pause.lua

--- ==============================================================================
--- MODULE: MLX Download Pause Join
--- DESCRIPTION:
--- Pauses a requirement-owned download at each stage and inside each effect it
--- publishes. The pause reports itself joined only once no native work is left,
--- the caller is cancelled once, and the lifecycle settles once.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local gone = world_support.exits(72)
local COMPLETE_FAILED = "window complete false | Model B"

--- Makes both tasks stop as soon as they are terminated.
--- @param world table
local function tasks_stop(world)
	for _, kind in ipairs({ "launcher", "tail" }) do
		world.on["task terminate " .. kind] = function()
			world.task(kind).running = false
			return true
		end
	end
end

--- Counts one event in a journal.
--- @param journal table
--- @param event string
--- @return number count
local function count(journal, event)
	local total = 0
	for _, entry in ipairs(journal) do
		if entry == event then total = total + 1 end
	end
	return total
end

--- Pauses inside one effect of one step, then returns the journal after it.
--- @param effect string Hook key.
--- @param prepare function Brings the world to the step.
--- @param act function Runs the step.
--- @param check function Receives the world, the pause result and the journal.
local function pause_inside(effect, prepare, act, check)
	run({ lifecycle = true }, function(world)
		prepare(world)
		local joined
		world.take()
		world.once(effect, function(...)
			joined = world.pause()
			world.event("paused inside")
			return ...
		end)
		act(world)
		local journal = world.take()
		local after = {}
		for index, entry in ipairs(journal) do
			if entry == "paused inside" then after = table.move(journal, index + 1, #journal, 1, {}) end
		end
		eq(count(journal, "cancelled script_paused"), 1, effect .. " cancels the caller once")
		check(world, joined, table.concat(after, "\n"))
	end)
end

local function downloading(world)
	world.downloading()
	tasks_stop(world)
	world.on[SIGNAL] = gone
end

local function pulled(world)
	world.pull()
	tasks_stop(world)
end





-- ====================================
-- ====================================
-- ======= 1/ Requirement Owner =======
-- ====================================
-- ====================================

helpers.describe("MLX requirement download owner", function()
	helpers.it("adopts the download before anything starts, and settles after its end", function()
		run({ lifecycle = true }, function(world)
			eq(world.pull(), true)
			local journal = world.take()
			eq(journal[1], "requirement adopt MLX requirement download")
			eq(count(journal, journal[1]), 1)
			world.detach()
			world.files[EXIT] = "0"
			world.fire(3)
			world.task("tail").finish(0, "", "")
			world.take()
			world.server.success("ready")
			world.expect({ "success ready", "requirement settle" })
			eq(world.owner.active, false)
		end)
	end)

	helpers.it("starts nothing when the owner is not adopted", function()
		for _, refusal in ipairs({ "false", "nil", function() return 1 end }) do
			run({ lifecycle = true }, function(world)
				world.on["requirement adopt MLX requirement download"] = refusal
				eq(world.pull(), false)
				world.expect({
					"requirement adopt MLX requirement download",
					"icon reset",
					"cancelled requirement_owner_adoption_refused",
				})
				world.on["requirement adopt MLX requirement download"] = nil
				eq(world.pull(), true)
			end)
		end
	end)

	helpers.it("ignores a lifecycle that cannot adopt, and one that cannot settle", function()
		run({ lifecycle = true }, function(world)
			world.options._requirement_lifecycle.adopt = nil
			eq(world.pull(), true)
			world.window.on_cancel()
			world.task("launcher").finish(15, "", "")
			eq(count(world.take(), "requirement settle"), 0)
		end)
		run({ lifecycle = true }, function(world)
			world.options._requirement_lifecycle.settle = nil
			eq(world.pull(), true)
			world.window.on_cancel()
			world.task("launcher").finish(15, "", "")
			eq(world.pull(), true)
		end)
		run({}, function(world)
			world.options._requirement_lifecycle = "none"
			eq(world.pull(), true)
		end)
	end)

	helpers.it("adopts once for a download that restarts", function()
		run({ lifecycle = true }, function(world)
			world.pull()
			local first = world.task("launcher")
			world.window.on_retry()
			first.finish(15, "", "")
			world.fire(0.05)
			eq(count(world.take(), "requirement adopt MLX requirement download"), 1)
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 2/ Pause Between Events =======
-- =======================================
-- =======================================

helpers.describe("MLX requirement download pause", function()
	helpers.it("joins at once when every task proves it stopped", function()
		run({ lifecycle = true }, function(world)
			world.pull()
			tasks_stop(world)
			world.take()
			eq(world.pause(), true)
			world.expect({
				"task terminate launcher",
				"icon reset",
				"cancelled script_paused",
				events.SESSION_REMOVED,
				"requirement settle",
			})
			eq(world.slots(), "download=free tail=free")
			eq(world.pause(), true, "a second pause has nothing left to join")
			world.expect({})
		end)
	end)

	helpers.it("waits for the launcher, the tail and the detached process", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			eq(world.pause(), false)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				"cancelled script_paused",
				events.PROCESS_CLEANUP,
				"timer cancel 0.25",
				"task terminate tail",
				events.PROCESS_CLEANUP,
			})
			world.task("tail").finish(15, "", "")
			eq(count(world.take(), "requirement settle"), 0)
			eq(world.pause(), false)
			world.expect({
				"timer cancel 0.25",
				events.PROCESS_CLEANUP,
				"timer cancel 0.25",
				events.PROCESS_CLEANUP,
			})
			world.on[(SIGNAL:gsub("TERM", "KILL"))] = gone
			eq(world.pause(), true)
			world.expect({
				"timer cancel 0.25",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
				events.SESSION_REMOVED,
				"requirement settle",
			})
		end)
	end)

	helpers.it("stops a pending restart", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			tasks_stop(world)
			world.window.on_retry()
			world.on[SIGNAL] = gone
			world.take()
			eq(world.pause(), true)
			world.expect({
				"timer cancel 0.05",
				"timer cancel 0.25",
				"cancelled script_paused",
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
				"requirement settle",
			})
			eq(world.armed(), "")
		end)
	end)
end)

helpers.describe("MLX requirement download pause, part 2", function()
	helpers.it("waits for a server that is being started", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.fire(3)
			world.task("tail").finish(0, "", "")
			world.take()
			eq(world.pause(), false)
			world.expect({ "cancelled script_paused" })
			eq(world.server.success("late"), false)
			world.expect({ "requirement settle" })
			eq(world.pause(), true)
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ Pause Inside an Effect =======
-- =========================================
-- =========================================

helpers.describe("MLX requirement download pause re-entry", function()
	helpers.it("publishes nothing more of a user cancellation", function()
		for _, effect in ipairs({
			"after MLX download log tail cancellation", "icon reset",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning", COMPLETE_FAILED,
		}) do
			pause_inside(effect, downloading, function(world)
				eq(world.window.on_cancel(), false, effect)
			end, function(world, joined, after)
				eq(joined, false, effect .. ": the callback is still running")
				eq(after, "requirement settle", effect)
				eq(world.slots(), "download=free tail=free", effect)
			end)
		end
	end)

	helpers.it("publishes nothing more of a launcher failure", function()
		for _, effect in ipairs({
			"after MLX launcher-failure icon reset", COMPLETE_FAILED,
			"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 9> | error",
		}) do
			pause_inside(effect, pulled, function(world)
				eq(world.task("launcher").finish(9, "", ""), false)
			end, function(_, _, after)
				eq(after, "requirement settle", effect)
			end)
		end
	end)

	helpers.it("publishes nothing more of a launcher that did not start", function()
		for _, effect in ipairs({
			"after MLX launcher-refusal icon reset", COMPLETE_FAILED,
			"notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error",
		}) do
			pause_inside(effect, function(world)
				world.on["running launcher"] = function() return false end
			end, function(world) eq(world.pull(), false) end, function(world, _, after)
				eq(after, "", effect)
				eq(world.slots(), "download=free tail=free")
			end)
		end
	end)

	helpers.it("publishes nothing more of a launcher that was not constructed", function()
		for _, effect in ipairs({
			"after MLX launcher-construction icon reset", COMPLETE_FAILED,
			"notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error",
		}) do
			pause_inside(effect, function(world)
				world.on["task new MLX detached download launcher | " .. world_support.SH] = "nil"
			end, function(world) eq(world.pull(), false) end, function(_, joined, after)
				eq(joined, true, effect)
				eq(after, "", effect)
			end)
		end
	end)

	helpers.it("stops the preparation after each step", function()
		for effect, last in pairs({
			["close " .. world_support.PY .. " w"] = "python",
			["close " .. world_support.SH .. " w"] = "launcher",
			["exec chmod +x " .. world_support.SH] = "chmod",
			["after MLX download initial icon"] = "icon",
			["transport"] = "transport",
		}) do
			pause_inside(effect, function() end, function(world) eq(world.pull(), false, last) end,
				function(world, joined, after)
					eq(joined, true, last .. ": nothing native started")
					eq(after, last == "launcher" and "exec chmod +x " .. world_support.SH or "", last)
					eq(world.slots(), "download=free tail=free", last)
				end)
		end
	end)
end)

helpers.describe("MLX requirement download pause re-entry, part 2", function()
	helpers.it("ends a launcher constructed or started under a pause", function()
		for effect, last in pairs({
			["task new MLX detached download launcher | " .. world_support.SH] = "constructed",
			["task start launcher | MLX detached download launcher"] = "started",
		}) do
			pause_inside(effect, tasks_stop, function(world) eq(world.pull(), false, last) end,
				function(world, joined, after)
					eq(joined, false, last .. ": the native call is on the stack")
					eq(after, "task terminate launcher\nrequirement settle", last)
					eq(world.slots(), "download=free tail=free", last)
				end)
		end
	end)

	helpers.it("ends a tail constructed or started under a pause", function()
		for _, effect in ipairs({
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX download log tail",
		}) do
			pause_inside(effect, function(world)
				pulled(world)
				world.task("launcher").emit("__DLPID__:4242\n", "")
				world.on[SIGNAL] = gone
			end, function(world)
				eq(world.task("launcher").finish(0, "", ""), false)
			end, function(world, joined, after)
				eq(joined, false, effect)
				helpers.assert_contains(after .. "\n", "requirement settle\n", effect)
				eq(world.slots(), "download=free tail=free", effect)
				eq(world.armed(), "", effect)
			end)
		end
	end)

	helpers.it("arms nothing after a pause inside a timer acquisition", function()
		for _, delay in ipairs({ 3, 30 }) do
			pause_inside("timer arm " .. delay, function(world)
				pulled(world)
				world.task("launcher").emit("__DLPID__:4242\n", "")
				world.on[SIGNAL] = gone
			end, function(world)
				eq(world.task("launcher").finish(0, "", ""), false)
			end, function(world, joined)
				eq(joined, false, "timer " .. delay)
				eq(world.armed(), "", "timer " .. delay)
				eq(world.slots(), "download=free tail=free")
			end)
		end
	end)

	helpers.it("shows no progress after a pause inside the window update", function()
		pause_inside("window update 50 | 500000000 | 1000000000 | __BYTES__:500000000\n | nil", downloading,
			function(world)
				eq(world.task("tail").emit("__BYTES__:500000000\n", ""), false)
			end, function(_, joined, after)
				eq(joined, false)
				eq(after, "requirement settle")
			end)
	end)
end)

helpers.describe("MLX requirement download pause re-entry, part 3", function()
	helpers.it("starts no server after a pause inside the installation", function()
		for _, effect in ipairs({
			"notify <mlx.model_installed> | <mlx.model_ready Model B> | success", "cache invalidated",
		}) do
			pause_inside(effect, function(world)
				downloading(world)
				world.files[EXIT] = "0"
			end, function(world)
				eq(world.fire(3), false)
			end, function(_, joined, after)
				eq(joined, false)
				eq(after:find("server start", 1, true), nil, effect)
				helpers.assert_contains(after .. "\n", "requirement settle\n", effect)
			end)
		end
	end)

	helpers.it("does not restart after a pause inside the retry", function()
		pause_inside("icon reset", downloading, function(world)
			eq(world.window.on_retry(), false)
		end, function(world, joined, after)
			eq(joined, false)
			eq(after, "requirement settle")
			eq(world.armed(), "")
		end)
	end)

	helpers.it("settles after a pause inside the caller's own callback", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.fire(3)
			world.task("tail").finish(0, "", "")
			local joined
			world.on["success ready"] = function()
				joined = world.pause()
				return true
			end
			world.take()
			eq(world.server.success("ready"), true)
			eq(joined, false)
			world.expect({ "success ready", "requirement settle" })
		end)
	end)
end)
