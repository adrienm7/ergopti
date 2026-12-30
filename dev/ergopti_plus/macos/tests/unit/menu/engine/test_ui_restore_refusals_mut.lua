--- tests/unit/menu/engine/test_ui_restore_refusals_mut.lua

--- ==============================================================================
--- MODULE: UI Restore Native Refusals
--- DESCRIPTION:
--- The second half of the deferred reload suite: re-entrant requests, refused
--- one-shot timers and stopping the gate.
--- ==============================================================================

local helpers = require("tests.helpers")

local Recorder = require("tests.support.core.ui_restore_recorder_mut")

local Shared = require("tests.support.menu.ui_restore_world_mut")
local PREFIX = Shared.PREFIX
local CLOSED = Shared.CLOSED
local reload = Shared.reload

local DISPATCH_CLEANUP = "error " .. PREFIX .. "Deferred-reload dispatch cleanup failed; exact timer retained: "

local DISPATCH_UNAVAILABLE = "error " .. PREFIX .. "Re-entrant reload dispatch timer unavailable: "

--- Queues `inner` from inside an outer reload that runs at once.
local function queue_reentrant(ui, ran, inner)
	return ui.defer_reload(function()
		ran[#ran + 1] = "outer"
		helpers.assert_eq(ui.defer_reload(inner), true)
	end)
end

-- =============================================
-- =============================================
-- ======= 4/ Re-entrant Requests ==============
-- =============================================
-- =============================================

helpers.describe("ui_restore: a reload requested by a running reload", function()
	helpers.it("waits for the outer one, then runs from a zero-delay one-shot", function()
		Recorder.run(function(ui, world)
			local ran = {}
			helpers.assert_eq(queue_reentrant(ui, ran, reload(ran, "inner")), true)
			helpers.assert_eq(ran, { "outer" })
			helpers.assert_eq({ #world.after, #world.every }, { 1, 0 })
			helpers.assert_eq(world.after[1].seconds, 0)
			world.fire(world.after[1])
			helpers.assert_eq(ran, { "outer", "inner" })
			world.fire(world.after[1])
			helpers.assert_eq(ran, { "outer", "inner" })
			helpers.assert_eq(world.log, {})
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(world.cancelled, {}, "a consumed one-shot is no longer owned")
		end)
	end)

	helpers.it("names the re-entrant path when the queued reload raises", function()
		Recorder.run(function(ui, world)
			queue_reentrant(ui, {}, function() error("reload refused", 0) end)
			world.fire(world.after[1])
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1],
				"error " .. PREFIX .. "defer_reload re-entrant dispatch error: reload refused\n")
		end)
	end)

	helpers.it("polls instead when the outer reload left a window open", function()
		Recorder.run(function(ui, world)
			local ran = {}
			ui.defer_reload(function()
				ui.defer_reload(reload(ran, "inner"))
				world.editor_open = true
			end)
			helpers.assert_eq({ #world.after, #world.every }, { 0, 1 })
			world.editor_open = false
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "inner" })
		end)
	end)

	helpers.it("keeps the poller already armed by a request made under an open window", function()
		Recorder.run(function(ui, world)
			ui.defer_reload(function()
				world.editor_open = true
				ui.defer_reload(function() end)
			end)
			helpers.assert_eq({ #world.after, #world.every }, { 0, 1 })
		end)
	end)

	helpers.it("hands the request to the poller when a window opened before the one-shot", function()
		Recorder.run(function(ui, world)
			local ran = {}
			queue_reentrant(ui, ran, reload(ran, "inner"))
			world.editor_open = true
			world.fire(world.after[1])
			helpers.assert_eq(ran, { "outer" })
			helpers.assert_eq(#world.every, 1)
			world.editor_open = false
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "outer", "inner" })
		end)
	end)

	helpers.it("ignores a one-shot delivered before the scheduler returned", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.on_after = function(callback)
				callback()
				return { timer = {} }, true
			end
			queue_reentrant(ui, ran, reload(ran, "inner"))
			helpers.assert_eq(ran, { "outer" })
			world.fire(world.after[1])
			helpers.assert_eq(ran, { "outer", "inner" })
		end)
	end)
end)

helpers.describe("ui_restore: a reload requested by a running reload", function()
	helpers.it("fences the callback of a replaced one-shot even when its handle is reused", function()
		Recorder.run(function(ui, world)
			local ran, shared = {}, { timer = {} }
			world.on_after = function() return shared, true end
			queue_reentrant(ui, ran, reload(ran, "first"))
			helpers.assert_eq(ui.stop(), true)
			queue_reentrant(ui, ran, reload(ran, "second"))
			world.after[1].callback()
			helpers.assert_eq(ran, { "outer", "outer" }, "the stopped one-shot must not deliver the newer request")
			world.after[2].callback()
			helpers.assert_eq(ran, { "outer", "outer", "second" })
		end)
	end)

	for _, retained in ipairs({ false, true }) do
		helpers.it("fences a delivered one-shot whose handle the next one reuses, "
			.. (retained and "still running" or "released"), function()
			Recorder.run(function(ui, world)
				local ran, shared = {}, { timer = {} }
				world.on_after = function() return shared, true end
				queue_reentrant(ui, ran, function()
					ran[#ran + 1] = "inner"
					ui.defer_reload(reload(ran, "last"))
				end)
				world.fire(world.after[1], retained)
				helpers.assert_eq(#world.after, 2)
				world.after[1].callback()
				helpers.assert_eq(ran, { "outer", "inner" }, "a repeated delivery must not run the newer request")
				world.after[2].callback()
				helpers.assert_eq(ran, { "outer", "inner", "last" })
			end)
		end)
	end

	helpers.it("fences the older of two pollers sharing one handle", function()
		Recorder.run(function(ui, world)
			local ran, shared = {}, { timer = {} }
			world.on_every = function() return shared, true end
			world.editor_open = true
			ui.defer_reload(reload(ran, "stopped"))
			helpers.assert_eq(ui.stop(), true)
			ui.defer_reload(reload(ran, "held"))
			helpers.assert_eq(#world.every, 2)
			world.editor_open = false
			world.every[1].callback()
			helpers.assert_eq(ran, {}, "the stopped poller must not deliver the newer request")
			world.every[2].callback()
			helpers.assert_eq(ran, { "held" })
		end)
	end)

	helpers.it("releases a stopped one-shot once", function()
		Recorder.run(function(ui, world)
			queue_reentrant(ui, {}, function() end)
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.after[1].handle)
		end)
	end)
end)

helpers.describe("ui_restore: a reload requested by a running reload", function()
	helpers.it("retries a refused one-shot before queueing the newer request", function()
		Recorder.run(function(ui, world)
			local ran = {}
			queue_reentrant(ui, ran, reload(ran, "first"))
			world.on_cancel = function()
				world.on_cancel = nil
				return false
			end
			helpers.assert_eq(queue_reentrant(ui, ran, reload(ran, "second")), false)
			helpers.assert_eq(#world.cancelled, 2)
			helpers.assert_eq(#world.after, 2)
			world.fire(world.after[2])
			helpers.assert_eq(ran, { "outer", "outer", "second" })
		end)
	end)

	helpers.it("keeps a one-shot armed by the cancellation of the previous one", function()
		Recorder.run(function(ui, world)
			local ran = {}
			queue_reentrant(ui, ran, reload(ran, "first"))
			world.on_cancel = function()
				world.on_cancel = nil
				queue_reentrant(ui, ran, reload(ran, "second"))
			end
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.after, 2)
			world.fire(world.after[2])
			helpers.assert_eq(ran, { "outer", "outer", "second" })
		end)
	end)

	helpers.it("shares one live one-shot between a polled reload and its own queued request", function()
		Recorder.run(function(ui, world)
			local ran = {}
			-- The outer reload opens a window, queues a request under it, then
			-- closes the window: the poller and the one-shot are both live.
			ui.defer_reload(function()
				world.editor_open = true
				ui.defer_reload(function()
					ran[#ran + 1] = "polled"
					ui.defer_reload(reload(ran, "queued"))
				end)
				world.editor_open = false
			end)
			helpers.assert_eq({ #world.after, #world.every }, { 1, 1 })
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "polled" })
			helpers.assert_eq(#world.after, 1, "the live one-shot already serves the queued request")
			world.fire(world.after[1])
			helpers.assert_eq(ran, { "polled", "queued" })
		end)
	end)

	helpers.it("runs a request once when the poller and the one-shot both hold it", function()
		for _, first in ipairs({ "every", "after" }) do
			Recorder.run(function(ui, world)
				local ran = {}
				ui.defer_reload(function()
					world.editor_open = true
					ui.defer_reload(reload(ran, "held"))
					world.editor_open = false
				end)
				world.log = {}
				local other = first == "every" and "after" or "every"
				world.fire(world[first][1])
				helpers.assert_eq(ran, { "held" })
				world.fire(world[other][1])
				helpers.assert_eq(ran, { "held" })
				helpers.assert_eq(world.log, first == "every" and { CLOSED } or {})
				helpers.assert_eq(#world.cancelled, 1, "the idle poller cancels itself")
			end)
		end
	end)
end)

-- ==============================================
-- ==============================================
-- ======= 5/ One-shot Failures =================
-- ==============================================
-- ==============================================

helpers.describe("ui_restore: a one-shot the native side refuses", function()
	for _, case in ipairs({
		{ name = "no handle", handle = nil, committed = false, detail = "nil." },
		{ name = "no handle but a commitment", handle = nil, committed = true, detail = "true." },
	}) do
		helpers.it("runs the queued reload at once on " .. case.name, function()
			Recorder.run(function(ui, world)
				local ran = {}
				world.on_after = function() return case.handle, case.committed end
				helpers.assert_eq(queue_reentrant(ui, ran, reload(ran, "inner")), true)
				helpers.assert_eq(ran, { "outer", "inner" })
				helpers.assert_eq(#world.after, 1)
				helpers.assert_eq(world.cancelled, {})
				helpers.assert_eq(world.log, { DISPATCH_UNAVAILABLE .. case.detail })
			end)
		end)
	end

	helpers.it("runs the queued reload at once when the scheduler raises", function()
		Recorder.run(function(ui, world)
			world.on_after = function() error("no run loop", 0) end
			queue_reentrant(ui, {}, function() error("reload refused", 0) end)
			helpers.assert_eq(#world.log, 2)
			Recorder.assert_traceback_line(world.log[1], DISPATCH_UNAVAILABLE .. "no run loop\n")
			Recorder.assert_traceback_line(world.log[2],
				"error " .. PREFIX .. "defer_reload dispatch fallback error: reload refused\n")
		end)
	end)

	helpers.it("cancels an uncommitted one-shot and runs the queued reload once", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.on_after = function() return { timer = {} }, "armed" end
			queue_reentrant(ui, ran, reload(ran, "inner"))
			helpers.assert_eq(ran, { "outer", "inner" })
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.after[1].handle)
			helpers.assert_eq(world.log, { DISPATCH_UNAVAILABLE .. "armed." })
		end)
	end)

	helpers.it("runs nothing when that cancellation stopped the module", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.on_after = function() return { timer = {} }, "armed" end
			world.on_cancel = function()
				world.on_cancel = nil
				helpers.assert_eq(ui.stop(), true)
			end
			queue_reentrant(ui, ran, reload(ran, "inner"))
			helpers.assert_eq(ran, { "outer" })
			helpers.assert_eq(world.log, { DISPATCH_UNAVAILABLE .. "armed." })
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", cancel = function() return false end, detail = "false." },
		{ name = "answers something else than true", cancel = function() return "stopped" end, detail = "stopped." },
	}) do
		helpers.it("keeps the one-shot owned and fenced when its cancellation " .. case.name, function()
			Recorder.run(function(ui, world)
				local ran = {}
				queue_reentrant(ui, ran, reload(ran, "inner"))
				world.on_cancel = case.cancel
				helpers.assert_eq(ui.stop(), false)
				helpers.assert_eq(world.log, { DISPATCH_CLEANUP .. case.detail })
				world.fire(world.after[1], true)
				helpers.assert_eq(ran, { "outer" })
				world.on_cancel, world.cancelled = nil, {}
				helpers.assert_eq(ui.stop(), true)
				helpers.assert_eq(#world.cancelled, 1)
				helpers.assert_true(world.cancelled[1] == world.after[1].handle)
			end)
		end)
	end
end)

helpers.describe("ui_restore: a one-shot the native side refuses", function()
	helpers.it("reports a one-shot cancellation that raises, with its traceback", function()
		Recorder.run(function(ui, world)
			queue_reentrant(ui, {}, function() end)
			world.on_cancel = function() error("timer gone", 0) end
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1], DISPATCH_CLEANUP .. "timer gone\n")
		end)
	end)

	helpers.it("replaces a delivered one-shot whose native side still runs", function()
		Recorder.run(function(ui, world)
			local ran = {}
			queue_reentrant(ui, ran, function()
				ran[#ran + 1] = "inner"
				ui.defer_reload(reload(ran, "last"))
			end)
			world.fire(world.after[1], true)
			helpers.assert_eq(ran, { "outer", "inner" })
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.after[1].handle)
			helpers.assert_eq(#world.after, 2)
			world.fire(world.after[2])
			helpers.assert_eq(ran, { "outer", "inner", "last" })
		end)
	end)

	helpers.it("arms no replacement while the delivered one-shot cannot be released", function()
		Recorder.run(function(ui, world)
			world.on_cancel = function() return false end
			queue_reentrant(ui, {}, function() ui.defer_reload(function() end) end)
			world.fire(world.after[1], true)
			helpers.assert_eq(#world.after, 1)
			helpers.assert_eq(world.log, {
				DISPATCH_CLEANUP .. "false.",
				"error " .. PREFIX .. "Re-entrant reload dispatch blocked by timer cleanup debt; firing immediately.",
			})
		end)
	end)

	helpers.it("ignores a repeated delivery while the poller holds a newer request", function()
		Recorder.run(function(ui, world)
			local ran = {}
			queue_reentrant(ui, ran, reload(ran, "inner"))
			world.fire(world.after[1], true)
			world.editor_open = true
			ui.defer_reload(reload(ran, "held"))
			helpers.assert_eq(#world.every, 1)
			world.fire(world.after[1], true)
			helpers.assert_eq(#world.every, 1, "the consumed one-shot must not arm a second poller")
			world.editor_open = false
			world.fire(world.every[1])
			helpers.assert_eq(ran, { "outer", "inner", "held" })
		end)
	end)
end)

-- ================================
-- ================================
-- ======= 6/ Stopping ============
-- ================================
-- ================================

helpers.describe("ui_restore: stopping the gate", function()
	helpers.it("drops a held reload", function()
		Recorder.run(function(ui, world)
			local ran = {}
			world.editor_open = true
			ui.defer_reload(reload(ran, "held"))
			helpers.assert_eq(ui.stop(), true)
			world.editor_open = false
			world.fire(world.every[1])
			helpers.assert_eq(ran, {})
		end)
	end)

	helpers.it("drops the request queued by the reload that stops it", function()
		Recorder.run(function(ui, world)
			ui.defer_reload(function()
				ui.defer_reload(function() end)
				helpers.assert_eq(ui.stop(), true)
			end)
			helpers.assert_eq(#world.after, 0)
		end)
	end)

	helpers.it("lets the next request run at once, even inside the stopped reload", function()
		Recorder.run(function(ui, world)
			local ran = {}
			ui.defer_reload(function()
				ui.stop()
				ui.defer_reload(reload(ran, "inner"))
				ran[#ran + 1] = "outer"
			end)
			helpers.assert_eq(ran, { "inner", "outer" })
			helpers.assert_eq(#world.after, 0)
		end)
	end)

	helpers.it("settles the one-shot and the restores even when the poller is refused", function()
		Recorder.run(function(ui, world)
			world.read = { true, { "hotstring_editor" } }
			ui.restore()
			ui.defer_reload(function()
				world.editor_open = true
				ui.defer_reload(function() end)
				world.editor_open = false
			end)
			local poller = world.every[1].handle
			world.on_cancel = function(handle) if handle == poller then return false end end
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(#world.cancelled, 3)
			helpers.assert_true(world.cancelled[1] == poller)
			helpers.assert_true(world.cancelled[2] == world.after[2].handle)
			helpers.assert_true(world.cancelled[3] == world.after[1].handle)
		end)
	end)
end)
