--- tests/unit/menu/engine/test_ui_restore_deferral_mut.lua

--- ==============================================================================
--- MODULE: Deferred Reload Gate Behaviour
--- DESCRIPTION:
--- Drives reload requests through the poller and the re-entrant one-shot, and
--- records which request runs, how many times, which timers are armed or
--- cancelled, and what the log says when the native side refuses.
--- ==============================================================================

local helpers = require("tests.helpers")

local Recorder = require("tests.support.core.ui_restore_recorder_mut")

local Shared = require("tests.support.menu.ui_restore_world_mut")
local PREFIX = Shared.PREFIX
local CLOSED = Shared.CLOSED
local reload = Shared.reload

local POLL_CLEANUP = "error " .. PREFIX .. "Deferred-reload poller cleanup failed; exact timer retained: "

local POLL_UNAVAILABLE = "error " .. PREFIX .. "Deferred-reload poller unavailable; firing the reload immediately: "

local DEFERRED = "info " .. PREFIX .. "Reload deferred — UI 'hotstring_editor' is open."

-- =====================================
-- =====================================
-- ======= 1/ Immediate Reloads ========
-- =====================================
-- =====================================

helpers.describe("ui_restore: a reload with every window closed", function()
	helpers.it("runs at once and arms nothing", function()
		Recorder.run(function(ui, world)
			local ran = {}
			helpers.assert_eq(ui.defer_reload(reload(ran, "a")), true)
			helpers.assert_eq(ran, { "a" })
			helpers.assert_eq({ #world.after, #world.every, #world.cancelled }, { 0, 0, 0 })
			helpers.assert_eq(world.log, {})
			helpers.assert_eq(ui.defer_reload(reload(ran, "b")), true)
			helpers.assert_eq(ran, { "a", "b" }, "a finished reload must not hold the next one")
		end)
	end)

	helpers.it("refuses anything but a function", function()
		Recorder.run(function(ui, world)
			helpers.assert_eq(ui.defer_reload("reload"), false)
			helpers.assert_eq(world.log, { "error " .. PREFIX .. "defer_reload(): reload_fn must be a function." })
		end)
	end)

	helpers.it("reports a reload that raises and accepts the next one", function()
		Recorder.run(function(ui, world)
			helpers.assert_eq(ui.defer_reload(function() error("reload refused", 0) end), false)
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1],
				"error " .. PREFIX .. "defer_reload fast-path error: reload refused\n")
			local ran = {}
			helpers.assert_eq(ui.defer_reload(reload(ran, "next")), true)
			helpers.assert_eq(ran, { "next" })
		end)
	end)

	helpers.it("treats a window whose probe raises as closed", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_typing"] = setmetatable({}, {
				__index = function() error("window handle lost", 0) end,
			})
			local ran = {}
			helpers.assert_eq(ui.defer_reload(reload(ran, "a")), true)
			helpers.assert_eq(ran, { "a" })
			world.editor_open = true
			helpers.assert_eq(ui.defer_reload(reload(ran, "b")), true)
			helpers.assert_eq(ran, { "a" })
			helpers.assert_eq(world.log, { DEFERRED })
		end)
	end)
end)

-- =====================================
-- =====================================
-- ======= 2/ Polled Reloads ===========
-- =====================================
-- =====================================

helpers.describe("ui_restore: a reload held by an open window", function()
	helpers.it("polls at the shared period and fires the newest request once closed", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			helpers.assert_eq(ui.defer_reload(reload(ran, "old")), true)
			helpers.assert_eq(ui.defer_reload(reload(ran, "new")), true)
			helpers.assert_eq(#world.every, 1)
			helpers.assert_eq(world.every[1].seconds, 1.25)
			helpers.assert_eq(world.log, {
				DEFERRED,
				"debug " .. PREFIX .. "Reload re-requested while already deferred — callback updated.",
			})
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, {}, "an open window keeps the reload pending")
			helpers.assert_eq(world.cancelled, {})
			world.editor_open, world.log = false, {}
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, { "new" })
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.every[1].handle)
			helpers.assert_eq(world.log, { CLOSED })
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, { "new" })
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 1, "the released poller is no longer owned")
		end)
	end)

	helpers.it("names each open window once per held batch", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_apps"] = { _wv = {} }
			world.editor_open = true
			ui.defer_reload(function() end)
			helpers.assert_eq(world.log, {
				"info " .. PREFIX .. "Reload deferred — UI 'metrics_apps' is open.", DEFERRED,
			})
		end)
	end)

	helpers.it("names the timer path when a held reload raises", function()
		Recorder.run(function(ui, world)
			world.editor_open = true
			ui.defer_reload(function() error("reload refused", 0) end)
			world.editor_open, world.log = false, {}
			world.fire(world.every[1])
			helpers.assert_eq(#world.log, 2)
			Recorder.assert_traceback_line(world.log[2],
				"error " .. PREFIX .. "defer_reload timer-path error: reload refused\n")
		end)
	end)

	helpers.it("ignores a tick delivered before the scheduler returned", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			world.on_every = function(callback)
				world.editor_open = false
				callback()
				return { timer = {} }, true
			end
			helpers.assert_eq(ui.defer_reload(reload(ran, "a")), true)
			helpers.assert_eq(ran, {})
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "a" })
		end)
	end)
end)

helpers.describe("ui_restore: a reload held by an open window", function()
	helpers.it("fences the callback of a replaced poller even when its handle is reused", function()
		Recorder.run(function(ui, world)
			local ran, shared = {}, { timer = {} }
			world.on_every = function() return shared, true end
			world.editor_open = true
			ui.defer_reload(reload(ran, "first"))
			helpers.assert_eq(ui.stop(), true)
			ui.defer_reload(reload(ran, "second"))
			world.editor_open = false
			world.every[1].callback()
			helpers.assert_eq(ran, {}, "the stopped poller must not deliver the newer request")
			world.every[2].callback()
			helpers.assert_eq(ran, { "second" })
		end)
	end)

	helpers.it("keeps a poller armed by the cancellation of the previous one", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			ui.defer_reload(reload(ran, "first"))
			world.on_cancel = function()
				world.on_cancel = nil
				helpers.assert_eq(ui.defer_reload(reload(ran, "second")), true)
			end
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.every, 2)
			world.editor_open = false
			world.fire(world.every[2])
			helpers.assert_eq(ran, { "second" })
		end)
	end)
end)

-- ==========================================
-- ==========================================
-- ======= 3/ Poller Failures ===============
-- ==========================================
-- ==========================================

helpers.describe("ui_restore: a poller the native side refuses", function()
	for _, case in ipairs({
		{ name = "no handle", handle = nil, committed = false, detail = "nil." },
		{ name = "no handle but a commitment", handle = nil, committed = true, detail = "true." },
	}) do
		helpers.it("fires the reload at once on " .. case.name, function()
			Recorder.run(function(ui, world)
				local ran = {}
				world.editor_open = true
				world.on_every = function() return case.handle, case.committed end
				helpers.assert_eq(ui.defer_reload(reload(ran, "a")), false)
				helpers.assert_eq(ran, { "a" })
				helpers.assert_eq(world.cancelled, {})
				helpers.assert_eq(world.log, { DEFERRED, POLL_UNAVAILABLE .. case.detail })
			end)
		end)
	end

	helpers.it("fires the reload at once when the scheduler raises", function()
		Recorder.run(function(ui, world)
			world.editor_open = true
			world.on_every = function() error("no run loop", 0) end
			helpers.assert_eq(ui.defer_reload(function() error("reload refused", 0) end), false)
			helpers.assert_eq(#world.log, 3)
			Recorder.assert_traceback_line(world.log[2], POLL_UNAVAILABLE .. "no run loop\n")
			Recorder.assert_traceback_line(world.log[3],
				"error " .. PREFIX .. "defer_reload poller-fallback error: reload refused\n")
		end)
	end)

	helpers.it("cancels an uncommitted poller and fires the reload once", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			world.on_every = function() return { timer = {} }, "armed" end
			helpers.assert_eq(ui.defer_reload(reload(ran, "a")), false)
			helpers.assert_eq(ran, { "a" })
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.every[1].handle)
			helpers.assert_eq(world.log, { DEFERRED, POLL_UNAVAILABLE .. "armed." })
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", cancel = function() return false end, detail = "false." },
		{ name = "answers something else than true", cancel = function() return "stopped" end, detail = "stopped." },
	}) do
		helpers.it("keeps the poller when its cancellation " .. case.name .. ", and fires new requests at once", function()
			Recorder.run(function(ui, world)
				local ran = {}
				world.editor_open = true
				ui.defer_reload(reload(ran, "a"))
				world.log, world.on_cancel = {}, case.cancel
				helpers.assert_eq(ui.stop(), false)
				helpers.assert_eq(world.log, { POLL_CLEANUP .. case.detail })
				world.log = {}
				helpers.assert_eq(ui.defer_reload(reload(ran, "b")), false)
				helpers.assert_eq(ran, { "b" }, "the stopped request is gone, the new one runs at once")
				helpers.assert_eq(#world.every, 1)
				helpers.assert_eq(world.log, {
					POLL_CLEANUP .. case.detail,
					"error " .. PREFIX
						.. "Deferred-reload cleanup debt blocks a replacement poller; firing immediately.",
				})
				world.on_cancel, world.cancelled = nil, {}
				helpers.assert_eq(ui.defer_reload(reload(ran, "c")), true)
				helpers.assert_eq(#world.cancelled, 1)
				helpers.assert_true(world.cancelled[1] == world.every[1].handle)
				helpers.assert_eq(#world.every, 2, "a settled debt allows a new poller")
				helpers.assert_eq(ran, { "b" })
			end)
		end)
	end
end)

helpers.describe("ui_restore: a poller the native side refuses", function()
	helpers.it("reports a cancellation that raises, and names the debt path of a failing reload", function()
		Recorder.run(function(ui, world)
			world.editor_open = true
			ui.defer_reload(function() end)
			world.log, world.on_cancel = {}, function() error("timer gone", 0) end
			helpers.assert_eq(ui.defer_reload(function() end), true, "a live poller has no debt to settle")
			helpers.assert_eq(world.cancelled, {})
			world.log = {}
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1], POLL_CLEANUP .. "timer gone\n")
			helpers.assert_eq(ui.defer_reload(function() error("reload refused", 0) end), false)
			helpers.assert_eq(#world.log, 4)
			Recorder.assert_traceback_line(world.log[4],
				"error " .. PREFIX .. "defer_reload cleanup-debt fallback error: reload refused\n")
		end)
	end)

	helpers.it("runs a newer immediate reload but reports the older poller it could not release", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			ui.defer_reload(reload(ran, "old"))
			world.editor_open, world.log = false, {}
			world.on_cancel = function() return false end
			helpers.assert_eq(ui.defer_reload(reload(ran, "new")), false)
			helpers.assert_eq(ran, { "new" })
			helpers.assert_eq(world.log, {
				POLL_CLEANUP .. "false.",
				"error " .. PREFIX
					.. "Superseded deferred-reload timer cleanup remains pending after fast-path delivery.",
			})
			world.fire(world.every[1], true)
			helpers.assert_eq(ran, { "new" })
			helpers.assert_eq(#world.after, 0, "the older request must not be queued again")
		end)
	end)

	helpers.it("runs nothing when a window probe stopped the module meanwhile", function()
		Recorder.run(function(ui, world)
			local ran, probes = {}, 0
			package.loaded["hotstrings.ui.hotstring_editor"].is_open = function()
				probes = probes + 1
				if probes == 2 then ui.stop() end
				return true
			end
			world.on_every = function() return nil, false end
			helpers.assert_eq(ui.defer_reload(reload(ran, "a")), false)
			helpers.assert_eq(ran, {})
			helpers.assert_eq(world.log, { DEFERRED, POLL_UNAVAILABLE .. "nil." })
		end)
	end)
end)
