--- tests/unit/core/fs/engine/watchers/test_file_watchers_settle_and_holds.lua

--- ==============================================================================
--- MODULE: File Watcher Settle and Holds
--- DESCRIPTION:
--- When a source change reloads the driver, and when it must wait: the boot
--- window, the settle delay of a lone edit and of a bulk write, a developer field
--- run and a Git operation.
---
--- WHY: every wrong answer here looks like the driver working. A reload too early
--- boots a half-written tree; a burst that is dropped leaves the user running old
--- hotstrings.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.file_watcher_reload_world")

local with_world, edit, poll, reloads, levels, files = World.with_world, World.edit, World.poll, World.reloads, World.levels, World.files
local FIELD_RUN, BASE, BOOT = World.FIELD_RUN, World.BASE, World.BOOT





-- =============================================
-- =============================================
-- ======= 1/ Boot Window & Settle Delay =======
-- =============================================
-- =============================================

helpers.describe("file watcher settle decisions", function()
	helpers.it("drops a replayed change before five awake seconds and admits it at five", function()
		for _, case in ipairs({ { 4.99, 0 }, { 5, 1 } }) do
			with_world(function(world)
				edit(world, BOOT + case[1])
				helpers.assert_eq(#world.timers, case[2], "armed timers after " .. case[1] .. " s")
			end)
		end
	end)

	helpers.it("reloads a lone edit on the first half-second poll", function()
		with_world(function(world)
			edit(world, 110)
			helpers.assert_eq(world.timers[1].delay, 0.5)
			helpers.assert_eq(world.trace, {}, "nothing happens before the poll")
			poll(world, 110.5)
			helpers.assert_eq(world.trace, { "snapshot", "init.reload_title|init.reload_script|info", "reload" })
			helpers.assert_eq(world.logs[#world.logs].level, "info")
			helpers.assert_contains(world.logs[#world.logs].text, "1 file(s): edited.lua")
			helpers.assert_eq(#world.timers, 1, "an accepted reload leaves no retry")
			helpers.assert_eq(world.timers[1].stops, 0, "a timer that already fired is not stopped")
		end)
	end)
end)

helpers.describe("file watcher bulk settle", function()
	for _, case in ipairs({
		{ name = "one file", batches = { files(1) }, early = 0.39, settled = 0.41 },
		{ name = "three files", batches = { files(3) }, early = 0.39, settled = 0.41 },
		{ name = "one file saved five times", early = 0.39, settled = 0.41,
			batches = { files(1), files(1), files(1), files(1), files(1) } },
		{ name = "four files", batches = { files(4) }, early = 2.89, settled = 2.91 },
		{ name = "four files over two batches", batches = { files(2), files(4) }, early = 2.89, settled = 2.91 },
	}) do
		helpers.it("holds " .. case.name .. " until " .. case.settled .. " s of quiet", function()
			with_world(function(world)
				for _, batch in ipairs(case.batches) do edit(world, 110, batch) end
				local armed = #world.timers
				levels(world)
				poll(world, 110 + case.early)
				helpers.assert_eq(reloads(world), 0)
				helpers.assert_eq(#world.timers, armed + 1, "a held burst keeps its poll")
				helpers.assert_eq(world.timers[armed].stops, 0, "the timer that fired is already released")
				helpers.assert_eq(levels(world), "debug", "a routine hold is not a warning")
				helpers.assert_eq(world.probes, {}, "Git is only asked about a settled tree")
				poll(world, 110 + case.settled)
				helpers.assert_eq(reloads(world), 1)
			end)
		end)
	end

	helpers.it("measures quiet from the last change, not the first", function()
		with_world(function(world)
			edit(world, 110)
			edit(world, 111)
			poll(world, 111.3)
			helpers.assert_eq(reloads(world), 0)
			poll(world, 111.5)
			helpers.assert_eq(reloads(world), 1)
		end)
	end)

	helpers.it("starts an empty burst after an accepted reload", function()
		with_world(function(world)
			edit(world, 110, files(3))
			poll(world, 110.5)
			edit(world, 120, { BASE .. "x.lua", BASE .. "y.lua", BASE .. "z.lua" })
			poll(world, 120.5)
			helpers.assert_eq(reloads(world), 2, "three new files are not a bulk write")
			helpers.assert_contains(world.logs[#world.logs].text, "3 file(s): x.lua, y.lua, z.lua")
			helpers.assert_eq(world.trace[5], "init.reload_title|init.reload_script|info", "each burst is told")
			edit(world, 130, files(4))
			poll(world, 130.5)
			helpers.assert_eq(reloads(world), 2, "four new files are a bulk write again")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Holds Before It =======
-- ==================================
-- ==================================

helpers.describe("file watcher holds", function()
	helpers.it("warns once per field run and reloads after it", function()
		with_world(function(world)
			local running = true
			package.loaded[FIELD_RUN] = { holds_reload = function() return running end }
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(levels(world), "warn")
			helpers.assert_contains(world.last_text, "1 file(s): edited.lua")
			poll(world, 112)
			helpers.assert_eq(levels(world), "", "the second poll of one hold stays silent")
			helpers.assert_eq(#world.timers, 3)
			helpers.assert_eq(world.probes, {})
			running = false
			world.reload = function() return false end
			poll(world, 113)
			helpers.assert_eq(reloads(world), 1)
			levels(world)
			running = true
			poll(world, 114)
			helpers.assert_eq(levels(world), "warn", "a second field run is reported again")
			helpers.assert_eq(reloads(world), 1)
		end)
	end)

	for _, case in ipairs({
		{ "a module without the probe", {} },
		{ "a module that is not a table", true },
		{ "a probe that answers a non-boolean", { holds_reload = function() return "yes" end } },
		{ "an idle run", { holds_reload = function() return false end } },
	}) do
		helpers.it("is not held by " .. case[1], function()
			with_world(function(world)
				package.loaded[FIELD_RUN] = case[2]
				edit(world, 110)
				poll(world, 111)
				helpers.assert_eq(reloads(world), 1)
			end)
		end)
	end
end)

helpers.describe("file watcher Git holds", function()
	helpers.it("asks every configured repository in order, twice per reload", function()
		with_world(function(world)
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(world.probes, { "/repo/a", "/repo/b", "/repo/a", "/repo/b" })
		end, { git_roots = { "/repo/a", "", 7, "/repo/b" } })
		with_world(function(world)
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(world.probes, { BASE, BASE }, "the driver repository is the default")
		end)
	end)

	helpers.it("reports a Git hold, names the busy tree, and restarts the quiet window", function()
		with_world(function(world)
			world.busy["/repo/b"] = true
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(levels(world), "start")
			helpers.assert_contains(world.last_text, "/repo/b")
			poll(world, 170.9)
			helpers.assert_eq(levels(world), "debug")
			poll(world, 171)
			helpers.assert_eq(levels(world), "warn", "a lock held for sixty seconds is reported")
			helpers.assert_contains(world.last_text, "60 s")
			poll(world, 172)
			helpers.assert_eq(levels(world), "debug", "and only once")
			world.busy["/repo/b"] = nil
			poll(world, 180)
			helpers.assert_eq(levels(world), "success")
			helpers.assert_contains(world.last_text, "'" .. BASE .. "'")
			poll(world, 180.3)
			helpers.assert_eq(levels(world), "debug", "the release restarts the settle delay")
			helpers.assert_eq(reloads(world), 0)
			helpers.assert_eq(#world.timers, 7, "every held poll arms its successor")
			poll(world, 180.5)
			helpers.assert_eq(reloads(world), 1)
		end, { git_roots = { "/repo/a", "/repo/b" } })
	end)

	helpers.it("re-checks the field run and Git when the open UI lets the reload go", function()
		with_world(function(world)
			world.defer = function() return true end
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(#world.timers, 1, "the UI queue owns an accepted hand-off")
			levels(world)
			package.loaded[FIELD_RUN] = { holds_reload = function() return true end }
			helpers.assert_nil(world.deliver())
			helpers.assert_eq(levels(world), "info")
			helpers.assert_eq(#world.timers, 2)
			package.loaded[FIELD_RUN] = nil

			poll(world, 112)
			levels(world)
			world.busy["/repo/b"] = true
			helpers.assert_nil(world.deliver())
			helpers.assert_eq(levels(world), "info")
			helpers.assert_contains(world.last_text, "/repo/b")
			helpers.assert_eq(#world.timers, 3)
			helpers.assert_eq(world.trace, {}, "neither attempt reached the reload")
		end, { git_roots = { "/repo/a", "/repo/b" } })
	end)
end)

return true
