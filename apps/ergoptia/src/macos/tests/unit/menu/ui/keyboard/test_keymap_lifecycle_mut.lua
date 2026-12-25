--- tests/unit/menu/ui/keyboard/test_keymap_lifecycle_mut.lua

--- ==============================================================================
--- MODULE: Menu Keymap Lifecycle Gate Contract
--- DESCRIPTION:
--- Pins what the user and the log see when a keymap start, stop or registry
--- mutation is refused, and the switch each outcome publishes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local notices = {}
local presenter = {}
local notifications = {}

local Lifecycle, logs = World.load("menu.ui.keyboard.keymap_lifecycle", {
	["core.i18n.engine.i18n"] = { get = function(key) return "«" .. key .. "»" end },
	["core.ui.engine.notifications"] = {
		notify = function(...) return notifications.notify(...) end,
	},
	["settings.engine.publication.save_failure"] = {
		present = function(translate, show) return presenter.present(translate, show) end,
	},
})

local PREFIX = "error|menu.keymap_lifecycle|"
local START_NOTICE = { "«dialog.fatal_error.cannot_start»", "nil", "error" }
local SAVE_NOTICE = { "«common.error_title»", "«dialog.bulk_toggle.save_failed»", "error" }

--- Clears the journals and restores the working presenters.
local function reset()
	World.take(logs)
	World.take(notices)
	notifications.notify = function(title, message, level)
		notices[#notices + 1] = { title, tostring(message), level }
	end
	presenter.present = function(translate, show)
		show(translate("dialog.bulk_toggle.save_failed"))
		return true
	end
end

helpers.describe("menu keymap lifecycle gate contract", function()
	helpers.it("publishes the switch on only after an exact start", function()
		reset()
		local ctx = { state = { keymap = false }, keymap = { start = function() return true end } }
		helpers.assert_eq(Lifecycle.ensure_started(ctx, "toggle"), true)
		helpers.assert_eq(ctx.state.keymap, true)
		helpers.assert_eq({ logs, notices }, { {}, {} })
	end)

	helpers.it("refuses a start without a menu state", function()
		for _, ctx in ipairs({ 12, {} }) do
			reset()
			helpers.assert_eq(Lifecycle.ensure_started(ctx, "toggle"), false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (toggle): menu state is unavailable." })
			helpers.assert_eq(notices, { START_NOTICE })
		end
		reset()
		Lifecycle.ensure_started(nil)
		helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (menu action): menu state is unavailable." })
	end)

	helpers.it("turns the switch off when no start is available", function()
		for _, keymap in ipairs({ 12, {} }) do
			reset()
			local ctx = { state = { keymap = true }, keymap = keymap }
			helpers.assert_eq(Lifecycle.ensure_started(ctx, "toggle"), false)
			helpers.assert_eq(ctx.state.keymap, false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (toggle): keymap.start is unavailable." })
			helpers.assert_eq(notices, { START_NOTICE })
		end
		reset()
		Lifecycle.ensure_started({ state = {} })
		helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (menu action): keymap.start is unavailable." })
	end)

	helpers.it("turns the switch off when the start is refused or raises", function()
		for _, case in ipairs({
			{ function() return 1 end, "1" },
			{ function() error("tap refused", 0) end, "tap refused <traceback>" },
			{ function() error(true) end, "true" },
		}) do
			reset()
			local ctx = { state = { keymap = true }, keymap = { start = case[1] } }
			helpers.assert_eq(Lifecycle.ensure_started(ctx, "toggle"), false)
			helpers.assert_eq(ctx.state.keymap, false)
			local tail = case[2]:find("traceback", 1, true) and "" or ")."
			helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (toggle): start did not commit (" .. case[2] .. tail })
			helpers.assert_eq(notices, { START_NOTICE })
		end
		reset()
		Lifecycle.ensure_started({ state = {}, keymap = { start = function() end } })
		helpers.assert_eq(logs, { PREFIX .. "Keymap start refused (menu action): start did not commit (nil)." })
	end)

	helpers.it("logs a notification that raises instead of propagating it", function()
		reset()
		notifications.notify = function() error("no centre", 0) end
		helpers.assert_eq(Lifecycle.ensure_started(nil, "toggle"), false)
		helpers.assert_eq(logs[2], PREFIX .. "Keymap start failure notification failed: no centre.")
		reset()
		presenter.present = function() error("no presenter", 0) end
		helpers.assert_eq(Lifecycle.ensure_stopped(nil, "toggle"), false)
		helpers.assert_eq(logs[2], PREFIX .. "Keymap mutation failure notification failed: no presenter.")
	end)
end)

helpers.describe("menu keymap stop gate", function()
	helpers.it("publishes the switch off only after an exact stop", function()
		reset()
		local ctx = { state = { keymap = true }, keymap = { stop = function() return true end } }
		helpers.assert_eq(Lifecycle.ensure_stopped(ctx, "toggle"), true)
		helpers.assert_eq(ctx.state.keymap, false)
		helpers.assert_eq({ logs, notices }, { {}, {} })
	end)

	helpers.it("keeps the switch on when the stop is unavailable, refused or raises", function()
		for _, ctx in ipairs({ 12, {}, { state = {} }, { state = {}, keymap = {} },
			{ keymap = { stop = function() return true end } } }) do
			reset()
			helpers.assert_eq(Lifecycle.ensure_stopped(ctx, "toggle"), false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap stop refused (toggle): keymap.stop is unavailable." })
			helpers.assert_eq(notices, { SAVE_NOTICE })
		end
		reset()
		Lifecycle.ensure_stopped(nil)
		helpers.assert_eq(logs, { PREFIX .. "Keymap stop refused (menu action): keymap.stop is unavailable." })
		for _, case in ipairs({
			{ function() return 1 end, "1)." },
			{ function() error("tap kept", 0) end, "tap kept <traceback>" },
			{ function() error(true) end, "true)." },
		}) do
			reset()
			local ctx = { state = { keymap = true }, keymap = { stop = case[1] } }
			helpers.assert_eq(Lifecycle.ensure_stopped(ctx, "toggle"), false)
			helpers.assert_eq(ctx.state.keymap, true)
			helpers.assert_eq(logs, { PREFIX .. "Keymap stop refused (toggle): stop did not commit (" .. case[2] })
			helpers.assert_eq(notices, { SAVE_NOTICE })
		end
		reset()
		Lifecycle.ensure_stopped({ state = {}, keymap = { stop = function() end } })
		helpers.assert_eq(logs, { PREFIX .. "Keymap stop refused (menu action): stop did not commit (nil)." })
	end)
end)

helpers.describe("menu keymap mutation gate", function()
	helpers.it("publishes a mutation once, after its exact commitment", function()
		reset()
		local order = {}
		local function mutate() order[#order + 1] = "mutate"; return true end
		helpers.assert_eq(Lifecycle.commit_mutation({}, "rename", mutate, function() order[#order + 1] = "publish" end), true)
		helpers.assert_eq(order, { "mutate", "publish" })
		helpers.assert_eq(Lifecycle.commit_mutation({}, "rename", mutate), true, "a mutation may publish nothing")
		helpers.assert_eq({ logs, notices }, { {}, {} })
	end)

	helpers.it("refuses a mutation without a context or a callback", function()
		local ran = false
		for _, call in ipairs({ { 12, function() ran = true; return true end }, { {}, 12 } }) do
			reset()
			helpers.assert_eq(Lifecycle.commit_mutation(call[1], "rename", call[2]), false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap mutation refused (rename): callback is unavailable." })
			helpers.assert_eq(notices, { SAVE_NOTICE })
		end
		helpers.assert_eq(ran, false)
		reset()
		Lifecycle.commit_mutation({})
		helpers.assert_eq(logs, { PREFIX .. "Keymap mutation refused (menu action): callback is unavailable." })
	end)

	helpers.it("never publishes a mutation that did not commit", function()
		for _, case in ipairs({
			{ function() return 1 end, "1)." },
			{ function() error("registry kept", 0) end, "registry kept <traceback>" },
			{ function() error(true) end, "true)." },
		}) do
			reset()
			local published = false
			helpers.assert_eq(Lifecycle.commit_mutation({}, "rename", case[1], function() published = true end), false)
			helpers.assert_eq(published, false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap mutation refused (rename): mutation did not commit (" .. case[2] })
			helpers.assert_eq(notices, { SAVE_NOTICE })
		end
		reset()
		Lifecycle.commit_mutation({}, nil, function() end)
		helpers.assert_eq(logs, { PREFIX .. "Keymap mutation refused (menu action): mutation did not commit (nil)." })
	end)

	helpers.it("reports a publication that refuses or raises", function()
		local function commit() return true end
		for _, case in ipairs({
			{ function() return false end, "false." },
			{ function() error("disk kept", 0) end, "disk kept <traceback>" },
		}) do
			reset()
			helpers.assert_eq(Lifecycle.commit_mutation({}, "rename", commit, case[1]), false)
			helpers.assert_eq(logs, { PREFIX .. "Keymap mutation publication failed (rename): " .. case[2] })
			helpers.assert_eq(notices, { SAVE_NOTICE })
		end
		reset()
		Lifecycle.commit_mutation({}, nil, commit, function() return false end)
		helpers.assert_eq(logs, { PREFIX .. "Keymap mutation publication failed (menu action): false." })
	end)
end)

return true
