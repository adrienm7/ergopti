--- tests/unit/menu/ui/builder/test_menu_watchers_mut.lua

--- ==============================================================================
--- MODULE: Menu Watcher Decisions
--- DESCRIPTION:
--- Drives the source and theme watchers over hand-fired native timers and
--- states each decision whole: the timers armed and stopped, the reload asked
--- for or held, and the log lines that say why.
--- ==============================================================================

local helpers = require("tests.helpers")

local Shared = require("tests.support.menu.menu_watchers_world_mut")
local FIELD_RUN = Shared.FIELD_RUN
local LOG = Shared.LOG
local BASE = Shared.BASE
local with_watchers = Shared.with_watchers
local FIRST_CHANGE = Shared.FIRST_CHANGE
local settled_change = Shared.settled_change
local REFUSED = Shared.REFUSED
local RETAINED = Shared.RETAINED

local STARTED = { "start pathwatcher", "debug " .. LOG .. "Config pathwatcher started on '/base/'." }

-- ==============================
-- ==============================
-- ======= 1/ Admission =========
-- ==============================
-- ==============================

helpers.describe("menu watcher: which changes count", function()
	helpers.it("arms a half-second settle for one Lua or TOML file", function()
		for _, path in ipairs({ "/base/a.lua", "/base/b.toml" }) do
			with_watchers(function(_, f)
				helpers.assert_eq(type(f.start()), "table")
				helpers.assert_eq(f.path, BASE)
				helpers.assert_eq(f.take(), STARTED)
				f.changed({ path })
				helpers.assert_eq(f.take(), { FIRST_CHANGE })
				helpers.assert_eq({ #f.timers, f.timers[1].seconds }, { 1, 0.5 })
			end)
		end
	end)

	helpers.it("ignores what is no source, what it writes itself and its own folders", function()
		with_watchers(function(_, f)
			f.start({ "/base/cache//", "", 5 }, { "/base/config.toml", "", 5 })
			f.take()
			for _, path in ipairs({ "/base/a.js", "/base/a.lua.bak", "/base/toml", "/base/logs/a.lua", "/base/paths.toml",
				"/base/cache/a.lua", "/base/cache/deep/a.lua", "/base/config.toml", 5 }) do
				f.changed({ path })
				helpers.assert_eq(f.take(), {}, tostring(path))
			end
			f.changed("/base/a.lua")
			f.changed(nil)
			helpers.assert_eq(f.timers, {})
			for index, path in ipairs({ "/base/cached/a.lua", "/base/cache.toml", "/base/other_paths.toml", "/base/mylogs/a.lua" }) do
				f.changed({ path })
				helpers.assert_eq(f.take()[1], "debug " .. LOG .. "File change detected (" .. index .. " distinct in burst) — settle armed.")
			end
		end)
		with_watchers(function(_, f)
			f.start({ "/base/gen.lua/" })
			f.take()
			f.changed({ "/base/gen.lua" })
			helpers.assert_eq(f.take(), {}, "the folder itself is ignored too")
		end)
	end)

	helpers.it("takes a folder list that is no list for none", function()
		with_watchers(function(_, f)
			f.start("none")
			f.take()
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE })
		end)
	end)

	helpers.it("ignores changes until the suppression deadline, that instant excluded", function()
		with_watchers(function(_, f)
			f.start()
			f.take()
			f.suppressed_until = 1001
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), {})
			f.clock = 1001
			f.changed({ "/base/a.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE })
		end)
	end)

	helpers.it("counts distinct files and arms once per event", function()
		with_watchers(function(_, f)
			f.start()
			f.take()
			f.changed({ "/base/a.lua", "/base/a.lua", "/base/x.js" })
			f.changed({ "/base/a.lua" })
			f.changed({ "/base/x.js", "/base/b.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE, FIRST_CHANGE, "stop timer 1",
				"debug " .. LOG .. "File change detected (2 distinct in burst) — settle armed.", "stop timer 2" })
			helpers.assert_eq(#f.timers, 3)
			f.clock = 1001
			f.timers[1].fire()
			f.timers[2].fire()
			helpers.assert_eq(f.take(), {}, "a superseded timer reloads nothing")
			f.timers[3].fire()
			helpers.assert_eq(f.take(), { "defer", "reload" })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Settling =======
-- ===========================
-- ===========================

helpers.describe("menu watcher: when the burst reloads", function()
	helpers.it("polls until the tree is quiet, longer after a bulk change", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.take()
			f.clock = 1000.3
			f.poll()
			helpers.assert_eq(f.take(), { "debug " .. LOG .. "Reload held (filesystem settling) on '/base/'." })
			helpers.assert_eq(#f.timers, 2, "the fired timer is not stopped, a new one is armed")
			f.clock = 1000.5
			f.poll()
			helpers.assert_eq(f.take(), { "defer", "reload" })
			helpers.assert_eq(f.deferred_answer, true)
			f.changed({ "/base/b.lua" })
			helpers.assert_eq(f.take(), { FIRST_CHANGE }, "an accepted reload ends the burst and its timer")
		end)
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua", "/base/b.lua", "/base/c.lua", "/base/d.lua" })
			f.clock = 1001
			f.take()
			f.poll()
			helpers.assert_eq(#f.take(), 1, "four files are a bulk change")
			f.clock = 1003
			f.poll()
			helpers.assert_eq(f.take(), { "defer", "reload" })
		end)
	end)

	helpers.it("measures the quiet time from the last change", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/a.lua" })
			f.clock = 1002
			f.changed({ "/base/a.lua" })
			f.take()
			f.poll()
			helpers.assert_eq(f.take(), { "debug " .. LOG .. "Reload held (filesystem settling) on '/base/'." })
		end)
	end)

	helpers.it("waits for the end of a field run and says so once per hold", function()
		with_watchers(function(_, f)
			f.start()
			f.changed({ "/base/f.lua", "/base/e.lua", "/base/d.lua", "/base/c.lua", "/base/b.lua", "/base/a.lua" })
			f.clock, f.runs = 1010, true
			f.take()
			f.poll()
			local held = "warn " .. LOG .. "Menu source reload held while the developer field run runs (6 file(s): "
				.. "/base/a.lua, /base/b.lua, /base/c.lua, /base/d.lua, /base/e.lua)."
			helpers.assert_eq(f.take(), { held })
			f.poll()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(#f.timers, 3)
			f.runs, f.busy = false, true
			f.poll()
			f.take()
			f.runs = true
			f.poll()
			helpers.assert_eq(f.take(), { held }, "a second field run is a second hold")
		end)
		with_watchers(function(_, f)
			settled_change(f)
			f.runs = true
			f.poll()
			helpers.assert_eq(f.take(), {
				"warn " .. LOG .. "Menu source reload held while the developer field run runs (1 file(s): /base/a.lua)." })
		end)
	end)
end)

helpers.describe("menu watcher: when the burst reloads", function()
	helpers.it("reads a field run only from a loaded, answering module", function()
		for _, loaded in ipairs({ "text", {}, { holds_reload = "text" }, { holds_reload = function() return 1 end }, false }) do
			with_watchers(function(_, f)
				settled_change(f)
				package.loaded[FIELD_RUN] = loaded or nil
				f.poll()
				helpers.assert_eq(f.take(), { "defer", "reload" })
			end)
		end
	end)

	helpers.it("holds the reload during a Git operation and restarts the quiet window after it", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.busy = true
			f.poll()
			helpers.assert_eq(f.take(), { "start Holding the reload while a Git operation rewrites '/base/'…" })
			f.clock = 1005
			f.poll()
			helpers.assert_eq(f.take(), { "debug " .. LOG .. "Reload held (Git operation in progress for 4 s) on '/base/'." })
			f.clock = 1061
			f.poll()
			helpers.assert_eq(f.take(), { "warn " .. LOG
				.. "A Git operation has held the reload for 60 s in '/base/'; a stale lock blocks it until removed." })
			f.busy = false
			f.poll()
			helpers.assert_eq(f.take(), {
				"success The Git operation ended after 60 s in '/base/'; the reload waits for the tree to settle." })
			f.poll()
			helpers.assert_eq(f.take(), { "debug " .. LOG .. "Reload held (filesystem settling) on '/base/'." })
			f.clock = 1062
			f.poll()
			helpers.assert_eq(f.take(), { "defer", "reload" })
		end)
	end)

	helpers.it("does not restart the quiet window at each poll of a Git hold", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.busy = true
			f.poll()
			f.poll()
			helpers.assert_eq(#f.take(), 2, "the second poll still reaches Git")
		end)
	end)
end)

helpers.describe("menu watcher: a reload request that does not run", function()
	helpers.it("retries a refused request, warning once per burst", function()
		for answer, why in pairs({ [false] = "result false", [1] = "result 1", raises = "fence refused" }) do
			with_watchers(function(_, f)
				settled_change(f)
				f.accept = answer
				f.poll()
				helpers.assert_eq(f.take(), { "defer", "reload", (REFUSED:format(why):gsub("%(fence refused%).*", "(fence refused")) })
				helpers.assert_eq(f.deferred_answer, false)
				helpers.assert_eq(#f.timers, 2)
				f.poll()
				helpers.assert_eq(f.take(), { "defer", "reload", RETAINED })
				f.changed({ "/base/a.lua" })
				helpers.assert_eq(f.take()[1], FIRST_CHANGE, "the burst was kept")
				f.clock = f.clock + 1
				f.poll()
				helpers.assert_eq(f.take()[3]:sub(1, 5), "warn ", "a new change warns again")
				f.accept = true
				f.poll()
				f.changed({ "/base/z.lua" })
				f.clock, f.accept = f.clock + 1, answer
				f.take()
				f.poll()
				helpers.assert_eq(f.take()[3]:sub(1, 5), "warn ")
			end)
		end
	end)

	helpers.it("arms nothing when the request itself stopped the watcher", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.accept = false
			local stop = f.owner.stop
			f.native.stop = "ok"
			f.on_request = function() stop(f.owner) end
			f.poll()
			helpers.assert_eq(#f.timers, 1, "a stopped watcher owns no new timer")
		end)
	end)

	helpers.it("warns afresh after an accepted request", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.accept = false
			f.poll()
			f.accept = true
			f.poll()
			f.accept = false
			f.take()
			f.deferred()
			helpers.assert_eq(f.take(), { "reload", REFUSED:format("result false") })
		end)
	end)

	helpers.it("expects a refusal while a reload or quit is under way", function()
		with_watchers(function(_, f)
			settled_change(f)
			f.accept, f.terminating = false, true
			f.poll()
			helpers.assert_eq(f.take(), { "defer", "reload",
				"info " .. LOG .. "Menu reload request deferred: a reload or quit is in progress." })
			helpers.assert_eq(#f.timers, 2)
			f.accept = "raises"
			f.poll()
			helpers.assert_eq(f.take()[3]:sub(1, 5), "warn ", "a raised request is a fault even then")
		end)
	end)
end)
