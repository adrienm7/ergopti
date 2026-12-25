--- tests/unit/menu/engine/test_ui_restore_snapshot_mut.lua

--- ==============================================================================
--- MODULE: UI Restore Snapshot And Reopen Behaviour
--- DESCRIPTION:
--- Records which windows a snapshot keeps, what a restore reads, clears and
--- schedules, how each window is reopened, and which delayed timer stays owned
--- when the native side refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.core.ui_restore_recorder_mut")

local KEY = "ui_restore_state"
local PREFIX = "ui_restore: "

--- Restores one window and returns its recorded one-shot.
local function restore_one(ui, world, key)
	world.read = { true, { key } }
	helpers.assert_eq(ui.restore(), true)
	helpers.assert_eq(#world.after, 1)
	return world.after[1]
end





-- ===============================
-- ===============================
-- ======= 1/ Snapshot ===========
-- ===============================
-- ===============================

helpers.describe("ui_restore: snapshot of the open windows", function()
	helpers.it("reads its poll period from the shared ui timing", function()
		Recorder.run(function(_, world)
			helpers.assert_eq(world.timings, { { "ui", "ui_restore_poll_ms" } })
		end)
	end)

	helpers.it("records the three open windows in registry order", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_typing"] = { _wv = {} }
			package.loaded["metrics.ui.metrics_apps"] = { _wv = {} }
			world.editor_open = true
			ui.snapshot()
			helpers.assert_eq(world.storage, {
				{ "set", KEY, { "metrics_typing", "metrics_apps", "hotstring_editor" } },
			})
			helpers.assert_eq(world.log, {
				"debug " .. PREFIX .. "UI 'metrics_typing' flagged for post-reload restore.",
				"debug " .. PREFIX .. "UI 'metrics_apps' flagged for post-reload restore.",
				"debug " .. PREFIX .. "UI 'hotstring_editor' flagged for post-reload restore.",
			})
		end)
	end)

	helpers.it("clears the stored list when no window is loaded", function()
		Recorder.run(function(ui, world)
			package.loaded["hotstrings.ui.hotstring_editor"] = nil
			ui.snapshot()
			helpers.assert_eq(world.storage, { { "delete", KEY } })
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("ignores loaded windows that show nothing", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_typing"] = {}
			package.loaded["metrics.ui.metrics_apps"] = {}
			ui.snapshot()
			helpers.assert_eq(world.storage, { { "delete", KEY } })
		end)
	end)

	helpers.it("ignores an editor that cannot tell whether it is open", function()
		Recorder.run(function(ui, world)
			package.loaded["hotstrings.ui.hotstring_editor"] = { is_open = true }
			ui.snapshot()
			helpers.assert_eq(world.storage, { { "delete", KEY } })
		end)
	end)

	helpers.it("prefers the init spelling of the application window", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_apps.init"] = { _wv = {} }
			package.loaded["metrics.ui.metrics_apps"] = {}
			ui.snapshot()
			package.loaded["metrics.ui.metrics_apps.init"] = {}
			package.loaded["metrics.ui.metrics_apps"] = { _wv = {} }
			ui.snapshot()
			helpers.assert_eq(world.storage, { { "set", KEY, { "metrics_apps" } }, { "delete", KEY } })
		end)
	end)

	helpers.it("skips a window whose probe raises and keeps the others", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_typing"] = setmetatable({}, {
				__index = function() error("window handle lost", 0) end,
			})
			world.editor_open = true
			ui.snapshot()
			helpers.assert_eq(world.storage, { { "set", KEY, { "hotstring_editor" } } })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Restore ============
-- ===============================
-- ===============================

helpers.describe("ui_restore: restore consumes the stored list", function()
	helpers.it("clears the list first, then schedules each known window after half a second", function()
		Recorder.run(function(ui, world)
			world.read = { true, { "hotstring_editor", "retired_window", "metrics_typing" } }
			world.on_after = function()
				helpers.assert_eq(world.storage[2], { "delete_exact", KEY })
				return { timer = {} }, true
			end
			helpers.assert_eq(ui.restore(), true)
			helpers.assert_eq(world.storage, { { "read_exact", KEY }, { "delete_exact", KEY } })
			helpers.assert_eq(#world.after, 2)
			helpers.assert_eq(world.after[1].seconds, 0.5)
			helpers.assert_eq(world.after[2].seconds, 0.5)
			helpers.assert_eq(world.log, {
				"info " .. PREFIX .. "Restoring UI 'metrics_typing' after reload.",
				"info " .. PREFIX .. "Restoring UI 'hotstring_editor' after reload.",
			})
			helpers.assert_eq(world.editor_calls, {}, "nothing reopens before its delay")
		end)
	end)

	for _, case in ipairs({
		{ name = "an absent list", value = nil },
		{ name = "an empty list", value = {} },
		{ name = "a value that is not a list", value = "hotstring_editor" },
	}) do
		helpers.it("succeeds without touching storage on " .. case.name, function()
			Recorder.run(function(ui, world)
				world.read = { true, case.value }
				helpers.assert_eq(ui.restore(), true)
				helpers.assert_eq(world.storage, { { "read_exact", KEY } })
				helpers.assert_eq(#world.after, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "the read is refused", read = false, delete = true, deletes = 0 },
		{ name = "the read is not a plain true", read = "ok", delete = true, deletes = 0 },
		{ name = "the clear is refused", read = true, delete = false, deletes = 1 },
		{ name = "the clear is not a plain true", read = true, delete = "ok", deletes = 1 },
	}) do
		helpers.it("schedules nothing when " .. case.name, function()
			Recorder.run(function(ui, world)
				world.read = { case.read, { "hotstring_editor" } }
				world.delete_result = case.delete
				helpers.assert_eq(ui.restore(), false)
				helpers.assert_eq(world.storage_count("delete_exact"), case.deletes)
				helpers.assert_eq(#world.after, 0)
				helpers.assert_eq(world.log, {})
			end)
		end)
	end

	helpers.it("answers false when only the first of two windows could be scheduled", function()
		Recorder.run(function(ui, world)
			package.loaded["metrics.ui.metrics_typing"] = { show = function() return true end }
			world.read = { true, { "metrics_typing", "hotstring_editor" } }
			world.on_after = function()
				if #world.after == 1 then return nil, false end
				return { timer = {} }, true
			end
			helpers.assert_eq(ui.restore(), false)
			helpers.assert_eq(#world.after, 2, "a failed window must not stop the next one")
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Reopening A Window =========
-- =======================================
-- =======================================

local opened = { open = function() end, is_open = function() return true end }

helpers.describe("ui_restore: reopening each window", function()
	helpers.it("opens the editor from the menu origin, once", function()
		Recorder.run(function(ui, world)
			local entry = restore_one(ui, world, "hotstring_editor")
			world.log = {}
			world.fire(entry)
			helpers.assert_eq(world.editor_calls, { "menu" })
			world.fire(entry)
			helpers.assert_eq(world.editor_calls, { "menu" }, "a second delivery must do nothing")
			helpers.assert_eq(world.log, {})
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(world.cancelled, {}, "a consumed one-shot is no longer owned")
		end)
	end)

	for _, case in ipairs({
		{ name = "is not loaded", module = nil },
		{ name = "has no open function", module = { open = true, is_open = opened.is_open } },
		{ name = "has no is_open function", module = { open = opened.open, is_open = true } },
		{ name = "did not open", module = { open = opened.open, is_open = function() return false end } },
		{ name = "answers something else than true", module = { open = opened.open, is_open = function() return 1 end } },
	}) do
		helpers.it("reports an editor that " .. case.name, function()
			Recorder.run(function(ui, world)
				local entry = restore_one(ui, world, "hotstring_editor")
				package.loaded["hotstrings.ui.hotstring_editor"] = case.module
				world.log = {}
				world.fire(entry)
				helpers.assert_eq(world.log,
					{ "error " .. PREFIX .. "Failed to restore UI 'hotstring_editor': false." })
			end)
		end)
	end

	for key, module_name in pairs({
		metrics_typing = "metrics.ui.metrics_typing", metrics_apps = "metrics.ui.metrics_apps",
	}) do
		local failure = { "error " .. PREFIX .. "Failed to restore UI '" .. key .. "': false." }

		helpers.it("shows " .. key .. " through its own module", function()
			Recorder.run(function(ui, world)
				local shown, loads = 0, 0
				package.preload[module_name] = function()
					loads = loads + 1
					return { show = function() shown = shown + 1; return true end }
				end
				local entry = restore_one(ui, world, key)
				world.log = {}
				helpers.assert_eq(loads, 0, "the window module loads only when it reopens")
				world.fire(entry)
				helpers.assert_eq({ loads, shown }, { 1, 1 })
				helpers.assert_eq(world.log, {})
			end)
		end)

		for _, case in ipairs({
			{ name = "fails to load", loader = function()
				error({ show = function() return true end })
			end },
			{ name = "loads as false", loader = function() return false end },
			{ name = "has no show function", loader = function() return { show = 1 } end },
			{ name = "was not shown", loader = function() return { show = function() return false end } end },
			{ name = "answers something else than true", loader = function() return { show = function() return 1 end } end },
		}) do
			helpers.it("reports " .. key .. " when it " .. case.name, function()
				Recorder.run(function(ui, world)
					package.preload[module_name] = case.loader
					local entry = restore_one(ui, world, key)
					world.log = {}
					world.fire(entry)
					helpers.assert_eq(world.log, failure)
				end)
			end)
		end
	end
end)

helpers.describe("ui_restore: reopening each window", function()
	helpers.it("reports a window that raises, with its traceback", function()
		Recorder.run(function(ui, world)
			local entry = restore_one(ui, world, "hotstring_editor")
			package.loaded["hotstrings.ui.hotstring_editor"].open = function() error("no screen", 0) end
			world.log = {}
			world.fire(entry)
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1],
				"error " .. PREFIX .. "Failed to restore UI 'hotstring_editor': no screen\n")
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 4/ Owned Restore Timers ===========
-- ===========================================
-- ===========================================

local UNAVAILABLE = "error " .. PREFIX
	.. "UI 'hotstring_editor' restore timer unavailable; reopening immediately: "

helpers.describe("ui_restore: ownership of the delayed restores", function()
	helpers.it("cancels every scheduled window on stop and fences its late delivery", function()
		Recorder.run(function(ui, world)
			world.read = { true, { "metrics_typing", "hotstring_editor" } }
			ui.restore()
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 2)
			world.fire(world.after[2])
			helpers.assert_eq(world.editor_calls, {})
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 2, "a released timer is not cancelled again")
		end)
	end)

	helpers.it("keeps a refused timer owned, fenced, and retries only that one", function()
		Recorder.run(function(ui, world)
			world.read = { true, { "metrics_typing", "hotstring_editor" } }
			ui.restore()
			local refused = world.after[2].handle
			world.log = {}
			world.on_cancel = function(handle) if handle == refused then return false end end
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(world.log,
				{ "error " .. PREFIX .. "UI restore timer cleanup failed; exact timer retained: false." })
			world.fire(world.after[2], true)
			helpers.assert_eq(world.editor_calls, {}, "a stopped restore must not reopen its window")
			world.cancelled, world.on_cancel = {}, nil
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == refused)
		end)
	end)

	helpers.it("reports a cancellation that raises or answers something else than true", function()
		Recorder.run(function(ui, world)
			restore_one(ui, world, "hotstring_editor")
			world.log = {}
			world.on_cancel = function() error("timer gone", 0) end
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(#world.log, 1)
			Recorder.assert_traceback_line(world.log[1],
				"error " .. PREFIX .. "UI restore timer cleanup failed; exact timer retained: timer gone\n")
			world.on_cancel = function() return "stopped" end
			helpers.assert_eq(ui.stop(), false)
			helpers.assert_eq(world.log[2],
				"error " .. PREFIX .. "UI restore timer cleanup failed; exact timer retained: stopped.")
		end)
	end)

	helpers.it("keeps a delivered timer whose native side is still running", function()
		Recorder.run(function(ui, world)
			local entry = restore_one(ui, world, "hotstring_editor")
			world.fire(entry, true)
			helpers.assert_eq(world.editor_calls, { "menu" })
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == entry.handle)
		end)
	end)

	helpers.it("ignores a delivery made before the scheduler returned", function()
		Recorder.run(function(ui, world)
			world.on_after = function(callback)
				callback()
				helpers.assert_eq(world.editor_calls, {})
				return { timer = {} }, true
			end
			local entry = restore_one(ui, world, "hotstring_editor")
			helpers.assert_eq(world.editor_calls, {})
			world.fire(entry)
			helpers.assert_eq(world.editor_calls, { "menu" })
		end)
	end)
end)

helpers.describe("ui_restore: ownership of the delayed restores", function()
	for _, case in ipairs({
		{ name = "no handle", handle = nil, committed = false, detail = "nil." },
		{ name = "no handle but a commitment", handle = nil, committed = true, detail = "true." },
	}) do
		helpers.it("reopens at once when the scheduler gives " .. case.name, function()
			Recorder.run(function(ui, world)
				world.on_after = function() return case.handle, case.committed end
				world.read = { true, { "hotstring_editor" } }
				helpers.assert_eq(ui.restore(), false)
				helpers.assert_eq(world.editor_calls, { "menu" })
				helpers.assert_eq(world.cancelled, {})
				helpers.assert_eq(world.log, {
					"info " .. PREFIX .. "Restoring UI 'hotstring_editor' after reload.",
					UNAVAILABLE .. case.detail,
				})
			end)
		end)
	end

	helpers.it("reopens at once when the scheduler raises", function()
		Recorder.run(function(ui, world)
			world.on_after = function() error("no run loop", 0) end
			world.read = { true, { "hotstring_editor" } }
			helpers.assert_eq(ui.restore(), false)
			helpers.assert_eq(world.editor_calls, { "menu" })
			helpers.assert_eq(#world.log, 2)
			Recorder.assert_traceback_line(world.log[2], UNAVAILABLE .. "no run loop\n")
		end)
	end)

	helpers.it("cancels an uncommitted timer once and reopens the window once", function()
		Recorder.run(function(ui, world)
			world.on_after = function() return { timer = {} }, "armed" end
			world.read = { true, { "hotstring_editor" } }
			helpers.assert_eq(ui.restore(), false)
			local entry = world.after[1]
			helpers.assert_eq(world.log[2], UNAVAILABLE .. "armed.")
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == entry.handle)
			helpers.assert_eq(world.editor_calls, { "menu" })
			helpers.assert_eq(ui.stop(), true)
			helpers.assert_eq(#world.cancelled, 1, "the released timer is no longer owned")
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", cancel = function() return false end },
		{ name = "raises", cancel = function() error("timer gone", 0) end },
		{ name = "answers something else than true", cancel = function() return "stopped" end },
	}) do
		helpers.it("keeps an uncommitted timer inert and owned when its cancellation " .. case.name, function()
			Recorder.run(function(ui, world)
				world.on_after = function() return { timer = {} }, false end
				world.on_cancel = case.cancel
				world.read = { true, { "hotstring_editor" } }
				helpers.assert_eq(ui.restore(), false)
				local entry = world.after[1]
				helpers.assert_eq(world.editor_calls, { "menu" })
				world.fire(entry, true)
				helpers.assert_eq(world.editor_calls, { "menu" }, "the uncommitted timer must stay inert")
				world.on_cancel, world.cancelled = nil, {}
				helpers.assert_eq(ui.stop(), true)
				helpers.assert_eq(#world.cancelled, 1)
				helpers.assert_true(world.cancelled[1] == entry.handle)
			end)
		end)
	end
end)

helpers.describe("ui_restore: ownership of the delayed restores", function()
	for _, case in ipairs({
		{ name = "stays closed", is_open = function() return false end, detail = "false." },
		{ name = "answers something else than true", is_open = function() return 1 end, detail = "false." },
	}) do
		helpers.it("reports an immediate reopening that " .. case.name, function()
			Recorder.run(function(ui, world)
				world.on_after = function() return nil, false end
				package.loaded["hotstrings.ui.hotstring_editor"].is_open = case.is_open
				world.read = { true, { "hotstring_editor" } }
				helpers.assert_eq(ui.restore(), false)
				helpers.assert_eq(#world.log, 3)
				helpers.assert_eq(world.log[3],
					"error " .. PREFIX .. "Immediate UI restore failed for 'hotstring_editor': " .. case.detail)
			end)
		end)
	end

	helpers.it("reports an immediate reopening that raises, with its traceback", function()
		Recorder.run(function(ui, world)
			world.on_after = function() return nil, false end
			package.loaded["hotstrings.ui.hotstring_editor"].open = function() error("no screen", 0) end
			world.read = { true, { "hotstring_editor" } }
			helpers.assert_eq(ui.restore(), false)
			helpers.assert_eq(#world.log, 3)
			Recorder.assert_traceback_line(world.log[3],
				"error " .. PREFIX .. "Immediate UI restore failed for 'hotstring_editor': no screen\n")
		end)
	end)
end)
