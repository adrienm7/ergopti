--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_pause_reentry.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Pause
--- DESCRIPTION:
--- Parks a reattached monitor and resumes it: the detached process keeps running,
--- due timers and an ended tail wait, and nothing reaches the user in between. A
--- resume that is refused, superseded or paused again leaves the monitor parked.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local ALIVE = "exec kill -0 4242 2>/dev/null"
local tail_stops = world_support.stops
local START_TAIL = "task start tail | MLX reattached download log tail"

--- Pauses the monitor inside one event, and records what the pause answered.
--- @param world table
--- @param event string Hook key.
--- @return table seen { settled = boolean|nil }
local function pause_inside(world, event)
	local seen = {}
	world.once(event, function(...)
		seen.settled = world.obj.pause_reattached_download()
		return ...
	end)
	return seen
end

--- Attaches with a pause inside one event, and returns the journal after it.
local function attach_paused(event, check, prepare)
	run({}, function(world)
		if prepare then prepare(world) end
		local seen = pause_inside(world, event)
		local result = world.reattach()
		eq(seen.settled, false, event .. ": the attachment is still on the stack")
		check(world, result, world.take())
		eq(world.obj.has_reattached_download(), true, event)
		eq(world.obj.pause_reattached_download(), true, event .. ": nothing is on the stack any more")
	end)
end





-- ==============================================
-- ==============================================
-- ======= 1/ Pause Inside the Attachment =======
-- ==============================================
-- ==============================================

helpers.describe("MLX reattached download pause re-entry", function()
	helpers.it("attaches nothing further once it is paused", function()
		for event, last in pairs({
			["open " .. EXIT .. " r"] = "open " .. EXIT .. " r",
			[ALIVE] = ALIVE,
		}) do
			attach_paused(event, function(world, result, journal)
				eq(result, false, event)
				eq(journal[#journal], last, event)
				eq(world.armed(), "", event)
			end)
		end
		attach_paused("is_current", function(world, result, journal)
			eq(result, false)
			eq(#journal, 0)
			eq(world.slots(), "download=free tail=reattached")
		end)
		attach_paused("timer arm 3", function(world, result, journal)
			eq(result, false)
			eq(table.concat(journal, "\n"):find("window show", 1, true), nil)
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "3")
			world.obj.pause_reattached_download()
		end)
	end)

	helpers.it("shows the window but starts no tail once it is paused there", function()
		attach_paused("before MLX progress presentation show", function(world, result, journal)
			eq(result, false)
			eq(#world.tasks, 0)
			eq(world.armed(), "3")
			eq(table.concat(journal, "\n"):find("task", 1, true), nil)
		end)
	end)

	helpers.it("reports nothing when the process died under a pause", function()
		attach_paused(ALIVE, function(_, result, journal)
			eq(result, false)
			eq(journal[#journal], "log error: Callback 'MLX reattached PID liveness probe' raised.")
		end, function(world)
			local once = world.once
			world.once = function(event, hook)
				once(event, function(...)
					hook(...)
					error("probe refused", 0)
				end)
			end
		end)
	end)

	helpers.it("keeps the output of a tail started under a pause out of the window", function()
		run({}, function(world)
			local settled
			world.once(START_TAIL, function(...)
				world.task("tail").emit("early\n", "")
				world.task("tail").finish(0, "", "")
				settled = world.obj.pause_reattached_download()
				return ...
			end)
			eq(world.reattach(), false)
			eq(settled, false)
			local journal = world.take()
			eq(journal[#journal], START_TAIL)
			world.files[EXIT] = "0"
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0" }, "the ended tail is remembered")
		end)
	end)
end)

helpers.describe("MLX reattached download pause re-entry, part 2", function()
	helpers.it("parks the poll that a pause interrupts", function()
		for _, found in ipairs({ true, false }) do
			run({}, function(world)
				world.reattached()
				if found then world.files[EXIT] = "0" end
				local seen = pause_inside(world, "open " .. EXIT .. " r")
				eq(world.fire(3), true)
				eq(seen.settled, false)
				world.expect({ "open " .. EXIT .. " r" })
				eq(world.armed(), "")
				eq(world.obj.resume_reattached_download(), true)
				world.expect(found and { "timer arm 0" } or { "timer arm 3" })
			end)
			run({}, function(world)
				world.reattached()
				if found then world.files[EXIT] = "0" end
				pause_inside(world, "is_current")
				eq(world.fire(3), true)
				world.expect({})
				eq(world.obj.resume_reattached_download(), true)
				world.expect({ "timer arm 3" })
			end)
		end
	end)

	helpers.it("keeps the end that a pause interrupts", function()
		for _, event in ipairs({ "is_current", "open " .. EXIT .. " r" }) do
			run({}, function(world)
				world.reattached()
				world.task("tail").finish(0, "", "")
				world.files[EXIT] = "0"
				world.take()
				pause_inside(world, event)
				eq(world.fire(0.5), true, event)
				world.expect(event == "is_current" and {} or { event })
				eq(world.obj.resume_reattached_download(), true)
				world.expect({ "timer arm 0" })
				eq(world.fire(0), true)
				eq(world.obj.has_reattached_download(), false)
			end)
		end
		run({}, function(world)
			world.reattached()
			pause_inside(world, "is_current")
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({})
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0" })
		end)
		run({}, function(world)
			world.reattached()
			pause_inside(world, "timer arm 0.5")
			eq(world.task("tail").finish(0, "", ""), true)
			eq(world.armed(), "3")
			world.take()
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0.5" })
		end)
	end)

	helpers.it("publishes no progress after a pause inside the icon update", function()
		run({}, function(world)
			world.reattached()
			local seen = pause_inside(world, "icon 📥 50%")
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), true)
			eq(seen.settled, false)
			world.expect({ "icon 📥 50%" })
		end)
	end)
end)

helpers.describe("MLX reattached download pause re-entry, part 3", function()
	helpers.it("publishes nothing more of an end that a pause interrupts", function()
		local installed = "notify <mlx.model_installed> | <mlx.model_ready Model B> | success"
		local cancelled = "notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning"
		local cases = {
			{ "0", "icon reset" }, { "0", installed }, { "0", "window complete true | Model B" },
			{ "1", "window complete false | Model B" },
			{ "1", "notify <mlx.download_failed> | <mlx.download_failed_body %s> | error" },
			{ "cancel", cancelled }, { "cancel", "window complete false | Model B" }, { "cancel", "icon reset" },
		}
		for _, case in ipairs(cases) do
			run({}, function(world)
				world.reattached()
				tail_stops(world)
				if case[1] ~= "cancel" then world.files[EXIT] = case[1] end
				world.take()
				local seen = pause_inside(world, case[2])
				local result
				if case[1] == "cancel" then result = world.window.on_cancel() else result = world.fire(3) end
				eq(result, case[1] == "0", case[2])
				eq(seen.settled, false, case[2])
				local journal = table.concat(world.take(), "\n")
				local after = journal:sub(select(2, journal:find(case[2], 1, true)) + 1)
				eq(after:find("notify", 1, true) or after:find("window", 1, true) or after:find("terminal", 1, true), nil,
					case[2])
			end)
		end
	end)

	helpers.it("reports no missing process after a pause inside its notice", function()
		for _, event in ipairs({ "icon reset",
			"notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error" }) do
			run({}, function(world)
				world.on[ALIVE] = "nil"
				local seen = pause_inside(world, event)
				eq(world.reattach(), false)
				eq(seen.settled, false)
				local journal = table.concat(world.take(), "\n")
				eq(journal:sub(select(2, journal:find(event, 1, true)) + 1),
					"\nremove unchanged " .. world_support.SESSION)
				eq(world.obj.has_reattached_download(), false)
			end)
		end
	end)

	helpers.it("keeps a restart waiting while it is parked", function()
		run({}, function(world)
			world.reattached()
			tail_stops(world)
			world.window.on_retry()
			world.obj.pause_reattached_download()
			world.on["signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"] = function() return nil, "exit", 72 end
			world.take()
			eq(world.fire(0.25), true)
			world.expect({
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				"timer arm 0.25",
			})
			eq(world.slots(), "download=free tail=reattached")
		end)
	end)

	helpers.it("refuses a button while it is parked", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			eq(world.window.on_cancel(), false)
			eq(world.window.on_retry(), false)
			world.expect({})
		end)
	end)
end)
