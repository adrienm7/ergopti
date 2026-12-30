--- tests/unit/platform/focus/atspi/watch/test_worker_requests.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Request Tests
--- DESCRIPTION:
--- The daemon's requests on the private pipe: each one is answered by a fresh
--- question that carries its number, a selection request adds the selected
--- length to its own answer only, and a malformed request ends the worker.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")

local FOCUSED = "object:state-changed:focused"
local PIPE_BOUND = 4096
local EAGAIN, EIO = 11, 5

--- Runs a script in a started worker whose field has no caret to read.
local function during_run(script)
	local world = Process.new()
	world.desktop.field.caret = nil
	helpers.assert_eq(world.run(function()
		world.advance(0)
		script(world, #world.frames)
		helpers.assert_eq(world.loop.quits, 0, "a well-formed request keeps the worker")
	end), true)
	helpers.assert_eq(world.owed(), {})
end

--- Moves the focus to another field and sends its event.
local function refocus(world)
	world.desktop.focused = { role = 40, path = "/field/two", selected = 9 }
	world.event(FOCUSED, world.desktop.focused)
end

helpers.describe("resident focus worker: requests", function()
	helpers.it("answers each request with its number, from a fresh question", function()
		during_run(function(world, before)
			world.request("R1\n")
			helpers.assert_eq(world.kinds(before), { "snapshot" })
			helpers.assert_eq({ world.last().request, world.checks }, { 1, 1 })
			world.desktop.field.role = 40
			world.request("R7\n")
			helpers.assert_eq({ world.last().request, world.last().role, world.checks }, { 7, 40, 2 })
			helpers.assert_eq(world.selection_reads, 0, "the selection is read only when asked for")
		end)
	end)

	helpers.it("answers only the last of several requests, and one cut in two", function()
		during_run(function(world, before)
			world.request("R1\nR2\nR")
			helpers.assert_eq({ world.last().request, world.checks }, { 2, 1 })
			world.request("3\n")
			helpers.assert_eq({ world.last().request, world.checks }, { 3, 2 })
			helpers.assert_eq(world.kinds(before), { "snapshot", "snapshot" })
		end)
	end)

	helpers.it("adds the selected length to a selection request's own answer", function()
		during_run(function(world)
			world.desktop.field.selected = 4
			world.request("S1\n")
			helpers.assert_eq({ world.last().request, world.last().selected }, { 1, 4 })
			world.event("window:activate", world.desktop.window)
			world.advance(0)
			helpers.assert_eq({ world.last().kind, world.last().request }, { "snapshot", 1 })
			world.request("R2\n")
			helpers.assert_nil(world.last().selected, "the next request did not ask for it")
			local reads = world.selection_reads
			world.request("S3\nR4\n")
			helpers.assert_nil(world.last().selected, "the last request is the one answered")
			helpers.assert_eq(world.selection_reads, reads)
		end)
	end)

	helpers.it("counts the selection of a field found by a scan", function()
		during_run(function(world)
			world.desktop.focused = { role = 61, path = "/field/two", selected = 6 }
			world.request("S1\n")
			helpers.assert_eq({ world.last().path, world.last().selected }, { "/field/two", 6 })
		end)
	end)

	helpers.it("reads no selection when no field answers", function()
		during_run(function(world, before)
			world.desktop.focused = nil
			world.request("S1\n")
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown" }, "the held field, then the scan")
			helpers.assert_eq(world.selection_reads, 0)
		end)
	end)
end)

helpers.describe("resident focus worker: requests that overtake or break", function()
	helpers.it("never answers a request with a question asked before it", function()
		during_run(function(world, before)
			world.during_check = function() world.request("R2\n") end
			world.request("R1\n")
			helpers.assert_eq(world.kinds(before), { "snapshot" })
			helpers.assert_eq({ world.last().request, world.scans }, { 2, 2 }, "the field is found again for the new request")
			world.desktop.focused = nil
			world.request("R3\n")
			world.desktop.focused = world.desktop.field
			before = #world.frames
			world.during_scan = function() world.request("R5\n") end
			world.request("R4\n")
			helpers.assert_eq(world.kinds(before), { "snapshot" })
			helpers.assert_eq(world.last().request, 5)
		end)
	end)

	helpers.it("drops a selection whose field lost the focus while it was counted", function()
		during_run(function(world, before)
			world.desktop.field.selected = 4
			world.during_selection = function() refocus(world) end
			world.request("S1\n")
			helpers.assert_eq(world.kinds(before), { "unknown", "snapshot" })
			helpers.assert_eq({ world.last().path, world.last().selected }, { "/field/two", 9 })
		end)
	end)

	helpers.it("asks nothing for a wake without a request", function()
		during_run(function(world, before)
			world.read_errno = EAGAIN
			world.loop.dispatch()
			world.request("")
			world.advance(0)
			helpers.assert_eq(world.kinds(before), {})
			helpers.assert_eq(world.checks, 0)
			world.request("R1\n")
			helpers.assert_eq(world.last().request, 1, "the pipe is still watched")
		end)
	end)

	helpers.it("keeps a request as long as its bound", function()
		during_run(function(world)
			world.request("R" .. ("0"):rep(PIPE_BOUND - 3) .. "1\n")
			helpers.assert_eq(world.last().request, 1)
		end)
	end)

	helpers.it("ends without authority on a request that breaks the protocol", function()
		for name, send in pairs({
			repeated = function(world) world.request("R1\n"); world.request("R1\n") end,
			older = function(world) world.request("R3\n"); world.request("R2\n") end,
			unknown = function(world) world.request("X1\n") end,
			numberless = function(world) world.request("R\n") end,
			trailing = function(world) world.request("R1 \n") end,
			leading = function(world) world.request(" R1\n") end,
			endless = function(world) world.request(("0"):rep(PIPE_BOUND)); world.request("0") end,
			unreadable = function(world) world.read_errno = EIO; world.loop.dispatch() end,
		}) do
			local world = Process.new()
			helpers.assert_eq(world.run(function()
				world.advance(0)
				send(world)
				helpers.assert_eq(world.loop.quits, 1, name)
			end), false, name)
			helpers.assert_eq(world.owed(), {}, name)
		end
	end)
end)
