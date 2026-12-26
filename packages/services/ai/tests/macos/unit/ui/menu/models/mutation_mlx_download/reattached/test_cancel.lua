--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_cancel.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Cancellation
--- DESCRIPTION:
--- Cancels or restarts a download taken back after a reload: the process is ended
--- by its verified identity, the session is removed only while it is still the
--- observed one, and a restart becomes a new download once nothing is left.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local REMOVE = "remove unchanged " .. SESSION
local exits = world_support.exits
local tail_stops = world_support.stops

--- Reattaches, with a tail and a process that stop when they are told to.
--- @param world table
--- @param fields table|nil Session fields.
local function reattached(world, fields)
	world.reattached(fields)
	tail_stops(world)
	world.on[SIGNAL] = exits(72)
end

--- Cancels a session and returns the script its process must run.
local function identity(fields)
	local script
	run({}, function(world)
		world.reattached(fields)
		world.window.on_cancel()
		local journal = table.concat(world.take(), "\n")
		script = journal:match("signal TERM pid=4242 script='([^']*)'")
			or journal:match("refused invalid process identity inputs") and "refused"
	end)
	return script
end

--- Reattaches over a session changed by the test, cancels, and returns the state.
local function session_after(prepare, before_cancel)
	local state = {}
	run({}, function(world)
		local session = world.session_left()
		prepare(world, session)
		eq(world.obj.reattach_download(session, world.options), true)
		tail_stops(world)
		world.on[SIGNAL] = exits(72)
		if before_cancel then before_cancel(world) end
		world.window.on_cancel()
		world.fire(0.25)
		state.file = world.files[SESSION]
		state.attached = world.obj.has_reattached_download()
		state.armed = world.armed()
		state.world = world
	end)
	return state
end





-- ====================================
-- ====================================
-- ======= 1/ User Cancellation =======
-- ====================================
-- ====================================

helpers.describe("MLX reattached download cancellation", function()
	helpers.it("ends the tail, the process and the session", function()
		run({}, function(world)
			reattached(world)
			world.window.on_cancel()
			world.expect({
				"timer cancel 3",
				"task terminate tail",
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				events.CANCEL_NOTICE,
				"terminal false | user_cancelled",
				"timer arm 0.25",
			})
			eq(world.fire(0.25), true, "the owner leaves after the callback of its window")
			world.expect({ "open /tmp/hs_mlx_dl_4321.log.exit r" })
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=free")
			eq(world.files[SESSION], nil)
			eq(world.window.on_cancel(), false, "a second click finds no owner")
			eq(world.pull(), true)
		end)
	end)

	helpers.it("keeps the slot until the process is gone", function()
		run({}, function(world)
			world.reattached()
			eq(world.window.on_cancel(), true)
			world.expect({
				"timer cancel 3",
				"task terminate tail",
				events.PROCESS_CLEANUP,
				events.CANCEL_NOTICE,
				"terminal false | user_cancelled",
			})
			eq(world.slots(), "download=free tail=tail")
			eq(world.window.on_cancel(), false)
			world.expect({})
			eq(world.fire(0.25), true)
			world.expect({
				"task terminate tail",
				events.PROCESS_CLEANUP,
			})
			eq(world.task("tail").finish(15, "", ""), false)
			world.expect({ events.PROCESS_SIGNALLED })
			world.on[SIGNAL] = exits(73)
			eq(world.fire(0.25), true)
			world.expect({
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("sends four TERM signals, then KILL", function()
		run({}, function(world)
			world.reattached()
			world.window.on_cancel()
			for _ = 1, 4 do world.fire(0.25) end
			local signals = {}
			for _, event in ipairs(world.take()) do signals[#signals + 1] = event:match("^signal (%u+)") end
			eq(table.concat(signals, " "), "TERM TERM TERM TERM KILL")
		end)
	end)
end)

helpers.describe("MLX reattached download cancellation, part 2", function()
	helpers.it("names why a process is kept", function()
		for code, reason in pairs({ [74] = "identity_unknown", [75] = "signal_refused", [1] = "probe_failed" }) do
			run({}, function(world)
				world.reattached()
				world.on[SIGNAL] = exits(code)
				world.window.on_cancel()
				helpers.assert_contains(table.concat(world.take(), "\n"),
					"\nlog error: MLX reattached cleanup retained PID 4242 after " .. reason .. ".\ntimer arm 0.25\n")
			end)
		end
	end)

	helpers.it("trusts the exit file over any signal", function()
		run({}, function(world)
			world.reattached()
			tail_stops(world)
			world.files[EXIT] = "1"
			world.window.on_cancel()
			world.expect({
				"timer cancel 3",
				"task terminate tail",
				events.EXIT_CODE_READ,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				events.CANCEL_NOTICE,
				"terminal false | user_cancelled",
				"timer arm 0.25",
			})
			world.fire(0.25)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("waits while the exit file cannot be probed", function()
		run({}, function(world)
			reattached(world)
			world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
			world.window.on_cancel()
			world.take()
			world.fire(0.25)
			world.expect({
				events.PROBE_REFUSED,
				"timer arm 0.25",
			})
			world.on["open " .. EXIT .. " r"] = nil
			world.fire(0.25)
			world.expect({
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("waits for an exit file when no PID was recorded", function()
		run({}, function(world)
			reattached(world, { pid = false })
			world.window.on_cancel()
			world.expect({
				"timer cancel 3",
				"task terminate tail",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 0.25",
				events.CANCEL_NOTICE,
				"terminal false | user_cancelled",
			})
			eq(world.armed(), "0.25")
			world.files[EXIT] = "1"
			world.fire(0.25)
			world.expect({
				events.EXIT_CODE_READ,
				"remove unchanged /tmp/hs_mlx_active_download.json",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)

helpers.describe("MLX reattached download cancellation, part 3", function()
	helpers.it("refuses a PID that is no process number", function()
		for _, pid in ipairs({ -3, 0 }) do
			run({}, function(world)
				world.reattached({ pid = pid })
				world.window.on_cancel()
				local journal = table.concat(world.take(), "\n")
				helpers.assert_contains(journal,
					"log error: MLX reattached PID cleanup identity probe refused invalid process identity inputs.\n"
						.. "log error: MLX reattached cleanup retained PID " .. pid .. " after identity_unknown.\n")
				eq(journal:find("signal ", 1, true), nil, "zero and a negative number name process groups")
			end)
		end
		run({}, function(world)
			world.reattached({ pid = 1 })
			tail_stops(world)
			world.window.on_cancel()
			helpers.assert_contains(table.concat(world.take(), "\n"), "signal TERM pid=1 script=")
		end)
	end)

	helpers.it("ignores the buttons of a stale request", function()
		run({}, function(world)
			reattached(world)
			world.current = false
			eq(world.window.on_cancel(), false)
			eq(world.window.on_retry(), false)
			world.expect({})
		end)
	end)

	helpers.it("passes the reason and the silence the window gives", function()
		run({}, function(world)
			reattached(world)
			world.window.on_cancel(true, "closed")
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "icon reset\nterminal false | closed")
			eq(journal:find("notify", 1, true), nil)
		end)
	end)

	helpers.it("cleans up again when a new download is requested", function()
		run({}, function(world)
			world.reattached()
			world.on[SIGNAL] = exits(74)
			world.window.on_cancel()
			world.take()
			eq(world.pull(), false)
			world.expect({
				"task terminate tail",
				events.PROCESS_SIGNALLED,
				"log error: MLX reattached cleanup retained PID 4242 after identity_unknown.",
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"window focus",
				"cancelled busy",
			})
			tail_stops(world)
			world.on[SIGNAL] = exits(72)
			eq(world.pull(), true)
			eq(table.concat(world.take(), "\n"):match("^(.-)\nopen /tmp/hs_mlx_dl_4321.py w"), table.concat({
				"task terminate tail", "open " .. EXIT .. " r", SIGNAL, "timer cancel 0.25", REMOVE,
			}, "\n"))
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Script Identity =======
-- ==================================
-- ==================================

helpers.describe("MLX reattached process identity", function()
	helpers.it("derives the script from the log, never from another recorded path", function()
		eq(identity(), "/tmp/hs_mlx_dl_4321.py")
		eq(identity({ script_path = "/bin/zsh" }), "/tmp/hs_mlx_dl_4321.py")
		eq(identity({ script_path = false }), "/tmp/hs_mlx_dl_4321.py")
		eq(identity({ log_path = "/tmp/hs_mlx_dl_a-B_9.log" }), "/tmp/hs_mlx_dl_a-B_9.py")
	end)

	helpers.it("signals nothing for a log it did not name itself", function()
		for _, path in ipairs({ "/tmp/hs_mlx_dl_4321.txt", "/tmp/hs_mlx_dl_.log", "/var/tmp/hs_mlx_dl_1.log",
			"/tmp/hs_mlx_dl_a/b.log", "/tmp/hs_mlx_dl_1xlog" }) do
			eq(identity({ log_path = path }), "refused", path)
		end
		run({}, function(world)
			local session = world.session_left({ log_path = 7 })
			world.obj.reattach_download(session, world.options)
			world.window.on_cancel()
			helpers.assert_contains(table.concat(world.take(), "\n"), "refused invalid process identity inputs")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Observed Session =======
-- ===================================
-- ===================================

helpers.describe("MLX reattached session removal", function()
	helpers.it("removes only a session whose record is the one it was given", function()
		for _, field in ipairs({ "model", "log_path", "exit_path", "script_path", "repo", "pid" }) do
			local state = session_after(function(_, session)
				if field == "pid" then session.pid = 77 else session[field] = "/tmp/hs_mlx_dl_77.log" end
			end, function(world)
				world.on["signal TERM pid=77 script='/tmp/hs_mlx_dl_4321.py'"] = exits(72)
				world.on["signal TERM pid=4242 script='/tmp/hs_mlx_dl_77.py'"] = exits(72)
			end)
			helpers.assert_not_nil(state.file, field)
			eq(state.attached, true, field .. ": the unproven session keeps the slot")
			eq(state.armed, "0.25", field)
		end
	end)

	helpers.it("removes only a regular file it could read and decode", function()
		for label, prepare in pairs({
			link = function(world) world.on["classify " .. SESSION] = function() return { mode = "link" }, "ok" end end,
			unclassified = function(world) world.on["classify " .. SESSION] = function() return { mode = "file" }, "error" end end,
			no_entry = function(world) world.on["classify " .. SESSION] = function() return nil, "ok" end end,
			unread = function(world) world.once("read " .. SESSION, function(content) return content, "error" end) end,
			undecoded = function(world) world.on.decode = "nil" end,
			no_content = function(world) world.once("read " .. SESSION, function() return nil, "ok" end) end,
		}) do
			local state = session_after(prepare)
			helpers.assert_not_nil(state.file, label)
			eq(state.attached, true, label)
		end
	end)

	helpers.it("accepts a PID recorded as text", function()
		local state = session_after(function(_, session) session.pid = "4242" end)
		eq(state.file, nil)
		eq(state.attached, false)
	end)

	helpers.it("lets go of a session that vanished or was replaced", function()
		eq(session_after(function() end, function(world) world.files[SESSION] = nil end).attached, false)
		local replaced = session_after(function() end, function(world) world.files[SESSION] = "{}" end)
		eq(replaced.file, "{}")
		eq(replaced.attached, false)
	end)

	helpers.it("keeps the slot while the session cannot be read again", function()
		run({}, function(world)
			reattached(world)
			world.on["read " .. SESSION] = function() return nil, "error" end
			world.window.on_cancel()
			world.fire(0.25)
			eq(world.obj.has_reattached_download(), true)
			world.on["read " .. SESSION] = nil
			world.take()
			world.fire(0.25)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"remove unchanged /tmp/hs_mlx_active_download.json",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("retries a refused removal, by its own receipt when there is one", function()
		run({}, function(world)
			reattached(world)
			world.on[REMOVE] = "false"
			world.window.on_cancel()
			eq(world.obj.has_reattached_download(), true)
			world.on[REMOVE] = function() return false, "busy", "no receipt", function() error("never called") end end
			world.fire(0.25)
			world.on[REMOVE] = function() return false, "busy", { removed = true }, "no retry" end
			world.fire(0.25)
			world.on[REMOVE] = nil
			world.fire(0.25)
			eq(world.files[SESSION], nil)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)

helpers.describe("MLX reattached session removal, part 2", function()
	helpers.it("settles a held removal before anything else", function()
		for _, removed in ipairs({ true, false }) do
			run({}, function(world)
				reattached(world)
				local settled = false
				world.on[REMOVE] = function()
					return false, "still locked", { removed = removed }, function()
						world.event("cleanup retried")
						return settled
					end
				end
				world.window.on_cancel()
				world.take()
				world.fire(0.25)
				world.expect({ "open " .. EXIT .. " r", "cleanup retried", "timer arm 0.25" })
				settled = true
				world.on[REMOVE] = nil
				world.fire(0.25)
				world.expect(removed and { "open " .. EXIT .. " r", "cleanup retried" }
					or { "open " .. EXIT .. " r", "cleanup retried", REMOVE },
					"a removal that already happened is not repeated")
				eq(world.obj.has_reattached_download(), false)
			end)
		end
	end)

	helpers.it("removes the session once", function()
		run({}, function(world)
			reattached(world)
			world.files[EXIT] = "0"
			world.fire(3)
			local removals = 0
			for _, event in ipairs(world.take()) do
				if event == REMOVE then removals = removals + 1 end
			end
			eq(removals, 1)
		end)
	end)
end)
