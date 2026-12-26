--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_cancel_session.lua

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
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local exits = world_support.exits
local SESSION = world_support.SESSION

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





-- ===============================
-- ===============================
-- ======= 1/ Session File =======
-- ===============================
-- ===============================

helpers.describe("MLX download session cleanup", function()
	helpers.it("leaves a session another download published", function()
		cancelled(function(world)
			world.files[SESSION] = '{"log_path":"/tmp/hs_mlx_dl_9999.log"}'
		end, function(world)
			eq(world.files[SESSION], '{"log_path":"/tmp/hs_mlx_dl_9999.log"}')
			eq(slot_is_free(world), true)
		end)
	end)

	helpers.it("leaves a session it cannot decode", function()
		for _, content in ipairs({ "{broken", "7" }) do
			cancelled(function(world) world.files[SESSION] = content end, function(world)
				eq(world.files[SESSION], content)
				eq(slot_is_free(world), true)
			end)
		end
	end)

	helpers.it("keeps the slot until its own session is removed", function()
		local refusals = {
			{ "open " .. SESSION .. " r", { "raise", "nil", "false" } },
			{ "content " .. SESSION .. " *a", { "raise", "nil" } },
			{ "close " .. SESSION .. " r", { "raise", "nil", "false" } },
			{ "remove " .. SESSION, { "raise", "nil", "false" } },
		}
		for _, case in ipairs(refusals) do
			for _, refusal in ipairs(case[2]) do
				cancelled(function(world) world.on[case[1]] = refusal end, function(world)
					local label = case[1] .. " " .. refusal
					eq(world.files[SESSION] ~= nil, true, label)
					eq(slot_is_free(world), false, label)
					world.on[case[1]] = nil
					eq(slot_is_free(world), true, label)
				end)
			end
		end
	end)
end)

helpers.describe("MLX download session cleanup, part 2", function()
	helpers.it("retries the whole cleanup of the previous download on a new request", function()
		run({}, function(world)
			world.downloading()
			world.on[SIGNAL] = exits(74)
			world.on["task terminate tail"] = "false"
			world.window.on_cancel()
			world.take()
			eq(world.pull(), false)
			world.expect({
				"timer cancel 0.25",
				"task terminate tail",
				"log error: MLX download log tail cancellation was refused: false.",
				events.PROCESS_SIGNALLED,
				"log error: MLX detached-download cleanup retained PID 4242 after identity_unknown.",
				"timer arm 0.25",
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"window focus",
				"cancelled busy",
			})
			world.on[SIGNAL] = exits(72)
			world.on["task terminate tail"] = function()
				world.task("tail").running = false
				return true
			end
			eq(world.pull(), true)
			world.expect({
				"timer cancel 0.25",
				"task terminate tail",
				events.PROCESS_SIGNALLED,
				events.SESSION_REMOVED,
				events.SECOND_LAUNCH,
			})
		end)
		run({}, function(world)
			world.pull()
			world.on["task terminate launcher"] = "false"
			world.window.on_cancel()
			world.take()
			eq(world.pull(), false)
			world.expect({
				"task terminate launcher",
				"log error: MLX detached download launcher cancellation was refused: false.",
				events.SESSION_REMOVED,
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"window focus",
				"cancelled busy",
			})
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Single Slot =======
-- ==============================
-- ==============================

helpers.describe("MLX download slot", function()
	helpers.it("refuses a second request while one runs", function()
		run({}, function(world)
			world.downloading()
			eq(world.pull(), false)
			world.expect({
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"window focus",
				"cancelled busy",
			})
			eq(world.armed(), "3 30", "the running download is untouched")
		end)
	end)

	helpers.it("refuses a request while a foreign task holds a shared slot", function()
		for _, slot in ipairs({ "download", "download_tail" }) do
			run({}, function(world)
				world.deps.active_tasks[slot] = {}
				eq(world.pull(), false)
				world.expect({
					"log warn: A model download is already running — ignoring the request for 'Model B'.",
					"window focus",
					"cancelled busy",
				})
				world.deps.active_tasks[slot] = nil
				eq(world.pull(), true)
			end)
		end
	end)

	helpers.it("refuses without a window, or with one that cannot be focused", function()
		run({ window = false }, function(world)
			world.pull()
			world.take()
			eq(world.pull(), false)
			world.expect({
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"cancelled busy",
			})
		end)
		run({}, function(world)
			world.pull()
			package.loaded["updater.ui.download_window"].focus = nil
			world.take()
			eq(world.pull(), false)
			world.expect({
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"cancelled busy",
			})
		end)
	end)

	helpers.it("refuses an invalid repository before anything else", function()
		run({}, function(world)
			local function cancelled(...) return world.event("cancelled " .. tostring(...)) end
			eq(world.obj.pull_model("Model B", "org/model;rm", nil, cancelled), false)
			world.expect({
				"log error: Model download refused an invalid HuggingFace repository identifier.",
				"cancelled invalid_repo",
			})
			eq(world.obj.pull_model("Model B", nil, nil, nil), false)
			world.expect({ "log error: Model download refused an invalid HuggingFace repository identifier." })
			eq(world.pull(), true)
		end)
	end)
end)

helpers.describe("MLX download slot, part 2", function()
	helpers.it("refuses a request that is already stale", function()
		run({}, function(world)
			world.current = false
			eq(world.pull(), false)
			world.expect({ "cancelled stale" })
			world.on.is_current = "raise"
			eq(world.pull(), false)
			world.expect({
				"log error: Callback 'MLX download freshness check' raised.",
				"cancelled stale",
			})
			world.on.is_current = function() return "yes" end
			eq(world.pull(), false, "only an exact true is current")
			world.take()
			world.on.is_current = nil
			world.current = true
			eq(world.pull(), true)
		end)
	end)

	helpers.it("treats a caller without a freshness check as current", function()
		run({}, function(world)
			eq(world.pull({}), true)
			world.detach()
			world.files[EXIT] = "0"
			eq(world.fire(3), true)
		end)
	end)
end)
