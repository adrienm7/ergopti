--- tests/unit/platform/focus/atspi/watch/test_worker_publication.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Publication Tests
--- DESCRIPTION:
--- What the running worker tells the daemon for each accessibility event, at each
--- heartbeat and after an answer that something overtook, on a virtual clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")
local Timings = require("core.timing.engine.timings")

local BEAT = Process.HEARTBEAT_MS
local LEASE_MS = Timings.ms("privacy", "atspi_probe_timeout_ms")
local STARTED = 3 -- unknown, ready, snapshot.
local FOCUSED, NAMED, ROLE = "object:state-changed:focused", "object:property-change:accessible-name",
	"object:property-change:accessible-role"

--- Runs a script in a started worker and gives back a clean process.
local function during_run(script, prepare)
	local world = Process.new()
	if prepare then prepare(world) end
	helpers.assert_eq(world.run(function()
		world.advance(0)
		script(world, #world.frames)
		helpers.assert_eq(world.loop.quits, 0, "nothing here ends the worker")
	end), true)
	helpers.assert_eq(world.owed(), {})
	return world
end

--- Moves the focus to another field.
local function second_field(world, role)
	local field = { role = role or 40, path = "/field/two" }
	world.desktop.focused = field
	return field
end

helpers.describe("resident focus worker: events", function()
	helpers.it("withdraws the field at once and answers again for each event that can change it", function()
		for name, send in pairs({
			focus = function(world) world.event(FOCUSED, second_field(world)) end,
			activation = function(world) second_field(world); world.event("window:activate", {}) end,
			deactivation = function(world) second_field(world); world.event("window:deactivate", world.desktop.window) end,
			role = function(world) world.desktop.field.role = 40; world.event(ROLE, world.desktop.field) end,
		}) do
			during_run(function(world, before)
				send(world)
				helpers.assert_eq(world.kinds(before), { "unknown" }, name .. ": withdrawn before any question")
				world.advance(0)
				local kinds = world.kinds(before)
				helpers.assert_eq(kinds[#kinds], "snapshot", name .. ": answered at the next wake")
				helpers.assert_eq(world.last().role, 40, name)
			end, function(world) world.desktop.field.caret = nil end)
		end
	end)

	helpers.it("treats an event without a type as a focus change", function()
		during_run(function(world, before)
			world.event(nil, {})
			helpers.assert_eq(world.kinds(before), { "unknown" })
		end)
	end)

	helpers.it("answers a burst of events once", function()
		during_run(function(world, before)
			for _ = 1, 3 do world.event(FOCUSED, world.desktop.field) end
			local scans, checks = world.scans, world.checks
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown", "unknown", "snapshot" })
			helpers.assert_eq({ world.scans - scans, world.checks - checks }, { 0, 1 }, "one question for the three")
		end)
	end)
end)

helpers.describe("resident focus worker: titles and ignored events", function()
	helpers.it("sends the active window's new title with its field, then checks the field", function()
		during_run(function(world, before)
			world.desktop.window.name = "* Document"
			world.event(NAMED, world.desktop.window)
			helpers.assert_eq(world.kinds(before), { "title" }, "the field is kept")
			local title = world.last()
			helpers.assert_eq({ title.title, title.role, title.bus, title.path }, { "* Document", 61, ":1.7", "/field/one" })
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "title", "snapshot" })
			helpers.assert_nil(world.last().title, "only the title frame carries the title")
		end)
	end)

	helpers.it("sends a title as long as the bound, never a longer one", function()
		local longest = require("platform.focus.compositor_focus").MAX_TITLE_BYTES
		for length, kind in pairs({ [longest] = "title", [longest + 1] = "unknown" }) do
			during_run(function(world, before)
				world.desktop.window.name = ("x"):rep(length)
				world.event(NAMED, world.desktop.window)
				helpers.assert_eq(world.kinds(before), { kind }, length .. " bytes")
			end)
		end
	end)

	helpers.it("sends no title of a window that lost the focus while it was read", function()
		during_run(function(world, before)
			world.during_name = function() world.event(FOCUSED, second_field(world)) end
			world.event(NAMED, world.desktop.window)
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown" }, "the focus event, then the title withheld")
		end)
	end)

	helpers.it("ignores names and roles while it holds no field", function()
		during_run(function(world, before)
			world.event(NAMED, world.desktop.window)
			world.event(ROLE, world.desktop.field)
			world.event("object:text-caret-moved", world.desktop.field)
			world.advance(0)
			helpers.assert_eq(world.kinds(before), {})
		end, function(world) world.desktop.focused = nil end)
	end)

	helpers.it("frees each event, and ends the loop when one cannot be told", function()
		local world = Process.new()
		helpers.assert_eq(world.run(function()
			world.advance(0)
			world.write_result = 1
			world.event(FOCUSED, world.desktop.field)
			helpers.assert_eq(world.loop.quits, 1)
		end), false)
		helpers.assert_eq(world.owed(), {})
	end)
end)

helpers.describe("resident focus worker: heartbeats", function()
	helpers.it("sends one heartbeat per interval while nothing changes", function()
		during_run(function(world, before)
			world.advance(BEAT - 1)
			helpers.assert_eq(world.kinds(before), {})
			world.advance(1)
			helpers.assert_eq(world.kinds(before), { "heartbeat" })
			world.advance(BEAT)
			helpers.assert_eq(world.kinds(before), { "heartbeat", "heartbeat" })
			helpers.assert_eq({ world.scans, world.checks }, { 1, 0 }, "a heartbeat asks the application nothing")
		end)
	end)

	helpers.it("confirms the role once a lease has passed since its last answer", function()
		during_run(function(world, before)
			world.advance(LEASE_MS - 1)
			helpers.assert_eq(#world.role_reads, 1, "only the first caret read asked the role")
			world.advance(BEAT)
			local reads = #world.role_reads
			helpers.assert_eq(reads, 2)
			helpers.assert_eq(world.role_reads[2], { at = 1000 + LEASE_MS, timeout_ms = BEAT }, "bounded by one heartbeat")
			world.advance(LEASE_MS - BEAT + 1)
			helpers.assert_eq(#world.role_reads, reads + 1, "one lease later")
			for _, kind in ipairs(world.kinds(before)) do helpers.assert_eq(kind, "heartbeat") end
		end)
	end)

	helpers.it("counts the lease from the last recheck of the field", function()
		during_run(function(world)
			world.advance(BEAT * 3)
			world.request("R1\n")
			local reads = #world.role_reads
			world.advance(LEASE_MS - 1)
			helpers.assert_eq(#world.role_reads, reads)
			world.advance(1)
			helpers.assert_eq(#world.role_reads, reads + 1)
		end)
	end)

	helpers.it("withdraws and answers again when the role changed without an event", function()
		during_run(function(world, before)
			world.advance(LEASE_MS - 1)
			world.desktop.field.role = 40
			world.advance(1)
			local kinds = world.kinds(before)
			helpers.assert_eq({ kinds[4], kinds[5], kinds[6] }, { "heartbeat", "unknown", "snapshot" })
			helpers.assert_eq(world.frames[before + 6].role, 40)
			world.advance(LEASE_MS)
			for index = before + 7, #world.frames do
				helpers.assert_true(world.frames[index].kind ~= "unknown", "the new role is the held one: no second withdrawal")
			end
		end)
	end)

	helpers.it("sends heartbeats and asks no role while no field is held", function()
		during_run(function(world, before)
			world.advance(LEASE_MS * 2)
			helpers.assert_eq(#world.role_reads, 0)
			helpers.assert_eq(world.kinds(before)[1], "heartbeat")
			helpers.assert_eq(#world.kinds(before), LEASE_MS * 2 / BEAT)
		end, function(world) world.desktop.focused = nil end)
	end)
end)

helpers.describe("resident focus worker: answers", function()
	helpers.it("tells an absent window from an inconclusive walk", function()
		for _, case in ipairs({ { true, "absent" }, { false, "unknown" } }) do
			local world = during_run(function() end, function(process)
				process.desktop.focused, process.desktop.absent = nil, case[1]
			end)
			helpers.assert_eq(world.frames[STARTED].kind, case[2])
			helpers.assert_eq(#world.frames, STARTED, "one scan answers")
			helpers.assert_eq(world.scans, 1)
		end
	end)

	helpers.it("says unknown for a held field that lost the focus, then finds the new one", function()
		during_run(function(world, before)
			second_field(world)
			world.event("window:activate", {})
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown", "snapshot" })
			helpers.assert_eq(world.last().path, "/field/two")
			helpers.assert_eq(world.scans, 2)
		end)
	end)
end)

helpers.describe("resident focus worker: the field of a focus event", function()
	-- A real Chromium 159: its sign-in window has the focus while the field of the page
	-- still says it does, so a password was told as the ordinary field of the page.
	helpers.it("never asks the old field once another one took the focus (chrome-sign-in-password-2026-12-31)", function()
		during_run(function(world, before)
			world.desktop.field.lingers = true
			world.event(FOCUSED, second_field(world), 1)
			world.advance(0)
			helpers.assert_eq({ world.last().role, world.checks }, { 40, 0 })
			helpers.assert_eq(world.kinds(before)[1], "unknown", "withdrawn before any question")
		end)
	end)

	helpers.it("looks once more after two fields said they have the focus, and no more than once", function()
		during_run(function(world, before)
			world.event(FOCUSED, second_field(world), 1)
			local found = world.desktop.focused
			world.desktop.focused = nil
			world.advance(0)
			helpers.assert_eq({ world.kinds(before), world.scans }, { { "unknown", "unknown" }, 2 })
			world.advance(BEAT * 3)
			helpers.assert_eq(world.scans, 3)
			-- The same with no field held.
			world.event(FOCUSED, found, 1)
			world.advance(0)
			helpers.assert_eq(world.scans, 4)
			world.desktop.focused = found
			world.advance(BEAT)
			helpers.assert_eq({ world.last().path, world.scans }, { "/field/two", 5 })
		end)
	end)

	helpers.it("searches with the object that last took the focus, kept until the next one", function()
		during_run(function(world)
			helpers.assert_nil(world.named)
			local first = second_field(world)
			world.event(FOCUSED, first, 1)
			world.advance(0)
			helpers.assert_true(world.named == first)
			world.event(FOCUSED, {}, 0)
			world.event("window:activate", {})
			local third = { role = 40, path = "/field/three" }
			world.desktop.focused = third
			world.advance(0)
			helpers.assert_true(world.named == first, "neither a loss nor an activation names a field")
			world.event(FOCUSED, third, 1)
			world.event(FOCUSED, third, 1)
			world.advance(0)
			world.desktop.focused = first
			world.event("window:activate", {})
			world.advance(0)
			helpers.assert_true(world.named == third)
		end)
	end)

	helpers.it("still asks the held field after an event that takes no focus", function()
		during_run(function(world)
			world.event(FOCUSED, {}, 0)
			world.advance(0)
			world.event(FOCUSED, world.desktop.field, 1)
			world.advance(0)
			helpers.assert_eq({ world.checks, world.scans }, { 2, 1 })
		end)
	end)
end)

helpers.describe("resident focus worker: overtaken answers", function()
	helpers.it("drops a check a focus change overtook, and answers for the new field", function()
		during_run(function(world, before)
			world.during_check = function() world.event(FOCUSED, second_field(world)) end
			world.event("window:activate", {})
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown", "snapshot" }, "the overtaken check says nothing")
			helpers.assert_eq(world.last().path, "/field/two")
		end)
	end)

	helpers.it("drops a first scan a focus change overtook", function()
		local world = Process.new()
		world.during_scan = function() world.event(FOCUSED, second_field(world)) end
		world.run(function() world.advance(0) end)
		helpers.assert_eq(world.kinds(), { "unknown", "ready", "unknown", "snapshot" })
		helpers.assert_eq({ world.last().path, world.scans }, { "/field/two", 2 })
		helpers.assert_eq(world.owed(), {})
	end)

	helpers.it("scans again at the next wake when a heartbeat's own answer was overtaken", function()
		during_run(function(world, before)
			-- A publication from inside another only marks the field for later.
			world.during_check = function() world.event(FOCUSED, second_field(world)); world.advance(BEAT) end
			world.event("window:activate", {})
			world.advance(0)
			helpers.assert_eq(world.last().path, "/field/two")
			local kinds = world.kinds(before)
			helpers.assert_eq(kinds[#kinds], "snapshot")
			helpers.assert_eq(world.scans, 2, "the nested wakes asked nothing of their own")
		end)
	end)
end)
