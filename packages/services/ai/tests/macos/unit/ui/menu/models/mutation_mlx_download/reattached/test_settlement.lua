--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_settlement.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Settlement
--- DESCRIPTION:
--- Settles a download taken back after a reload while a port refuses, answers
--- late or calls back: the session file, the shared slot and a restart end in one
--- definite state, and the cleanup goes on until they do.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local exits = world_support.exits
local tail_stops = world_support.stops
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local REMOVE = "remove unchanged " .. SESSION
local TAIL_NEW = "task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 " .. world_support.LOG
local TAIL_START = "task start tail | MLX reattached download log tail"
local INTERRUPTED = "notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error"

--- Returns the journal since the last call as one text.
--- @param world table
--- @return string journal
local function story(world) return table.concat(world.take(), "\n") end

--- Reattaches, with a tail and a process that stop when they are told to.
--- @param world table
--- @param fields table|nil Session fields.
local function reattached(world, fields)
	world.reattached(fields)
	tail_stops(world)
	world.on[SIGNAL] = exits(72)
end





-- ==================================
-- ==================================
-- ======= 1/ Session Removal =======
-- ==================================
-- ==================================

helpers.describe("MLX reattached session settlement", function()
	helpers.it("frees the slot once the session was seen gone or removed, whatever a later read says", function()
		for _, left in ipairs({ true, false }) do
			run({}, function(world)
				reattached(world)
				if not left then world.files[SESSION] = nil end
				world.window.on_cancel()
				eq(world.files[SESSION], nil)
				world.on["read " .. SESSION] = function() return nil, "error" end
				world.fire(0.25)
				eq(world.obj.has_reattached_download(), false)
				eq(world.slots(), "download=free tail=free")
			end)
		end
	end)

	helpers.it("tries a refused removal again before it leaves an interrupted download", function()
		run({}, function(world)
			world.on["exec kill -0 4242 2>/dev/null"] = exits(1)
			world.once(REMOVE, "false")
			eq(world.reattach(), false)
			helpers.assert_contains(story(world), "terminal false | process_missing\n" .. REMOVE .. "\n" .. REMOVE)
			eq(world.files[SESSION], nil)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("arms nothing for a monitor that ended while it was paused", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "0 3")
			world.on[REMOVE] = "false"
			world.files[EXIT] = "0"
			world.once("icon reset", function() world.obj.pause_reattached_download() end)
			world.fire(3)
			world.fire(0)
			world.take()
			eq(world.obj.resume_reattached_download(), false)
			local journal = story(world)
			eq(journal:find("timer arm", 1, true), nil)
			eq(journal:find("log error", 1, true), nil)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Restart =======
-- ==========================
-- ==========================

helpers.describe("MLX reattached restart settlement", function()
	helpers.it("drops a restart whose monitor could not be armed again", function()
		run({}, function(world)
			reattached(world)
			world.once("timer arm 3", function(handle)
				eq(world.window.on_retry(), true)
				return handle, true
			end)
			world.fire(3)
			helpers.assert_contains(story(world), "terminal false | poll_timer_refused")
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=free", "nothing restarts after the failure was told")
		end)
	end)

	helpers.it("waits for a timer that would not stop, then restarts", function()
		run({}, function(world)
			reattached(world)
			world.on["timer cancel 3"] = "false"
			eq(world.window.on_retry(), true)
			eq(world.fire(0.25), true)
			eq(world.armed(), "0.25 3", "the cleanup looks again")
			world.on["timer cancel 3"] = nil
			world.settle(3)
			world.fire(0.25)
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)

	helpers.it("reports a restart without a repository as unavailable", function()
		run({}, function(world)
			world.reattached({ repo = false })
			world.window.on_retry()
			world.task("tail").finish(15, "", "")
			world.on[SIGNAL] = exits(72)
			world.take()
			eq(world.fire(0.25), false)
			helpers.assert_contains(story(world), "terminal false | retry_unavailable")
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("cleans up once when a restart without a repository is asked as the poll is armed", function()
		run({}, function(world)
			reattached(world, { repo = false })
			world.once("timer arm 3", function(handle)
				world.window.on_retry()
				return handle, true
			end)
			world.fire(3)
			local journal = story(world)
			world_support.assert_ended(journal, "retry_unavailable")
			local _, probes = journal:gsub("open " .. EXIT:gsub("%p", "%%%0") .. " r", "")
			eq(probes, 2, "one probe for the poll, one for the cleanup")
			world.fire(0.25)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("keeps one cleanup when the tail ends inside its own signal", function()
		run({}, function(world)
			world.reattached()
			world.window.on_cancel()
			world.take()
			world.on["task terminate tail"] = function()
				world.task("tail").finish(15, "", "")
				return true
			end
			eq(world.fire(0.25), true)
			eq(world.armed(), "0.25")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Log Tail =======
-- ===========================
-- ===========================

helpers.describe("MLX reattached tail settlement", function()
	helpers.it("refuses a chunk from a tail it was never given", function()
		run({}, function(world)
			world.on[TAIL_NEW] = "nil"
			eq(world.reattach(), true)
			eq(world.armed(), "3", "the exit file still decides the end")
			eq(world.task("tail").emit("late\n", ""), false)
		end)
	end)

	helpers.it("takes the shared slot back when a refused tail left it empty", function()
		run({}, function(world)
			world.on[TAIL_START] = function()
				world.task("tail").running = false
				world.deps.active_tasks.download_tail = nil
				return false
			end
			eq(world.reattach(), true)
			eq(world.slots(), "download=free tail=reattached")
		end)
	end)

	helpers.it("answers false for a tail whose end could not be handled", function()
		run({}, function(world)
			world.reattached()
			world.on[SIGNAL] = exits(72)
			world.window.on_cancel()
			world.once("read " .. SESSION, "raise")
			eq(world.task("tail").finish(15, "", ""), false)
			helpers.assert_contains(story(world), "'MLX reattached tail completion callback' raised.")
		end)
	end)

	helpers.it("logs why a tail without a terminate method was not stopped", function()
		run({}, function(world)
			world.reattached()
			local logger = require("core.logger.engine.logger")
			local callback, raised = logger.callback, {}
			logger.callback = function(tag, label, ...)
				local results = table.pack(callback(tag, label, ...))
				if not results[1] then raised[label] = results[2] end
				return table.unpack(results, 1, results.n)
			end
			world.task("tail").terminate = nil
			world.window.on_cancel()
			eq(raised["MLX reattached tail cancellation"], "task terminate method is unavailable")
		end)
	end)

	helpers.it("polls again after a pause that arrived with the poll", function()
		run({}, function(world)
			world.reattached()
			world.once("before MLX download poll timer callback",
				function() world.obj.pause_reattached_download() end)
			world.fire(3)
			eq(world.armed(), "")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "3")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ What The User Sees =======
-- =====================================
-- =====================================

helpers.describe("MLX reattached download news", function()
	helpers.it("ends the window of a download given as interrupted", function()
		run({}, function(world)
			reattached(world)
			world.window.on_cancel(false, "process_missing")
			helpers.assert_contains(story(world), INTERRUPTED .. "\nwindow complete false | Model B\n")
		end)
	end)

	helpers.it("leaves the window alone when a pause arrives with the interruption notice", function()
		run({}, function(world)
			reattached(world)
			world.once(INTERRUPTED, function() world.obj.pause_reattached_download() end)
			world.window.on_cancel(false, "process_missing")
			local journal = story(world)
			helpers.assert_contains(journal, INTERRUPTED)
			eq(journal:find("window complete", 1, true), nil)
			eq(journal:find("terminal ", 1, true), nil)
		end)
	end)

	helpers.it("shows the first byte of a model of one byte", function()
		local presets = { { families = { { models = { { name = "Model B",
			hardware_requirements = { mlx = { download_gb = 1e-9 } } } } } } } }
		run({ presets = presets }, function(world)
			world.reattached()
			world.task("tail").emit("__BYTES__:1\n", "")
			world.expect({ "icon 📥 99%", "window update 99 | 1 | 1 | __BYTES__:1\n | nil" })
		end)
	end)
end)
