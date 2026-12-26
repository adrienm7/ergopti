--- tests/unit/hotstrings/ui/personal_info_editor/test_save_lifecycle.lua

--- ==============================================================================
--- MODULE: Personal Info Editor Save Lifecycle (Linux)
--- DESCRIPTION:
--- A save runs once at a time, against the source the page was shown, and every
--- outcome says what reached the disk, what the engine reloaded and whether the
--- window closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.personal_info_world")

local UNSAVED = { saved = false, reloaded = false, closed = false }
local KEPT_OPEN = { saved = true, reloaded = false, closed = false }
local DONE = { saved = true, reloaded = true, closed = true }

local function with_page(body)
	World.with(function(w)
		helpers.assert_eq(w.open().pushed, true)
		body(w)
	end)
end

helpers.describe("personal info editor save of the shown source", function()
	helpers.it("saves against the capture, then against the returned receipt", function()
		with_page(function(w)
			helpers.assert_eq(w.save(), DONE)
			helpers.assert_eq(w.save(), DONE)
			helpers.assert_eq(w.saves[1].receipt, { capture = 1 })
			helpers.assert_eq(w.saves[1].values, { first_name = "Grace" })
			helpers.assert_eq(w.saves[2].receipt, { capture = "saved 1" })
			helpers.assert_eq({ w.reloads, w.changed, w.closes, #w.hidden }, { 2, 2, 2, 0 })
			helpers.assert_true(not w.logged("error"))
		end)
	end)

	helpers.it("gives the writer a question that follows the page", function()
		with_page(function(w)
			w.save()
			local current = w.saves[1].current
			helpers.assert_eq(current(), true)
			w.bridge.on_window_closed(7)
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("needs a new opening once no receipt came back", function()
		with_page(function(w)
			w.hooks.save = function() return true end
			helpers.assert_eq(w.save(), DONE)
			helpers.assert_eq(w.save(), UNSAVED)
			helpers.assert_eq(#w.saves, 1)
			helpers.assert_eq(w.notices, { "dialog.personal_info.save_failed" })
		end)
	end)

	helpers.it("needs a page that was shown something", function()
		World.with(function(w)
			local context = w.context_for({})
			helpers.assert_eq(w.save(context), UNSAVED)
			helpers.assert_eq({ #w.saves, #w.notices }, { 0, 0 })
		end)
	end)

	helpers.it("answers busy while a save or a cancel meets a running one", function()
		with_page(function(w)
			local again, cancelled, foreign
			w.hooks.save = function()
				w.hooks.save = nil
				again, cancelled = w.save(), w.cancel()
				foreign = w.cancel({ app_name = "other", epoch = 7,
					close_owned_window = function() return true end })
				return true, {}
			end
			helpers.assert_eq(w.save(), DONE)
			helpers.assert_eq(again, { saved = false, reloaded = false, closed = false, busy = true })
			helpers.assert_eq(cancelled, { cancelled = false, closed = false, busy = true })
			helpers.assert_eq(foreign, { cancelled = true, closed = true })
			helpers.assert_eq(#w.saves, 1)
			helpers.assert_eq(w.cancel(), { cancelled = true, closed = true }, "no longer busy")
		end)
	end)
end)

--- What a save can meet, and the answer each gives.
local REFUSALS = {
	{ "the writer refuses", function(w) w.hooks.save = function() return false end end },
	{ "the writer answers no true", function(w) w.hooks.save = function() return "yes" end end },
	{ "the writer raises", function(w) w.hooks.save = function() error(true, 0) end end,
		"Personal-info persistence raised" },
	{ "there is no writer", function(w) w.dynamic.save_info = nil end },
}

helpers.describe("personal info editor save that did not commit", function()
	for _, case in ipairs(REFUSALS) do
		helpers.it("says so, stays open and can be tried again when " .. case[1], function()
			with_page(function(w)
				local save_info = w.dynamic.save_info
				case[2](w)
				helpers.assert_eq(w.save(), UNSAVED)
				helpers.assert_eq(w.notices, { "dialog.personal_info.save_failed" })
				helpers.assert_eq({ w.reloads, w.closes, w.changed }, { 0, 0, 0 })
				helpers.assert_true(w.logged("error bridge.hsPersonalInfo Personal information was not committed"))
				if case[3] then helpers.assert_true(w.logged(case[3])) end
				w.hooks.save, w.dynamic.save_info = nil, save_info
				helpers.assert_eq(w.save(), DONE)
			end)
		end)
	end

	helpers.it("survives a missing or raising notice", function()
		for _, notify in ipairs({ false, function() error("x") end }) do
			with_page(function(w)
				w.state.notify_error = notify or nil
				w.hooks.save = function() return false end
				helpers.assert_eq(w.save(), UNSAVED)
			end)
		end
	end)

	helpers.it("sends no notice to a page closed during the refused write", function()
		with_page(function(w)
			w.hooks.save = function() w.bridge.on_window_closed(7); return false end
			helpers.assert_eq(w.save(), UNSAVED)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("refuses values that are no table", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "save", values = "x" }, w.context), UNSAVED)
			helpers.assert_eq(#w.saves, 0)
		end)
	end)
end)

helpers.describe("personal info editor after a committed save", function()
	helpers.it("stops at a page that left during the write, and takes it back later", function()
		with_page(function(w)
			local gone
			w.hooks.page = function() if gone then return false end return true end
			w.hooks.save = function() gone = true; return true, { capture = "late" } end
			helpers.assert_eq(w.save(), KEPT_OPEN)
			helpers.assert_eq({ w.reloads, w.closes }, { 0, 0 })
			gone, w.hooks.save = false, nil
			helpers.assert_eq(w.save(), DONE)
			helpers.assert_eq(w.saves[2].receipt, { capture = 1 }, "a receipt for a page that left is not kept")
		end)
	end)

	local reloads = {
		["no configuration"] = function(w) w.state.config = nil end,
		["no reload"] = function(w) w.state.config = {} end,
		["a raising reload"] = function(w) w.hooks.reload = function() error("x") end end,
		["a reload without a commit"] = function(w) w.hooks.reload = function() return 0, 1 end end,
	}
	for label, break_it in pairs(reloads) do
		helpers.it("keeps the window on " .. label .. " and can save again", function()
			with_page(function(w)
				local config = w.state.config
				break_it(w)
				helpers.assert_eq(w.save(), KEPT_OPEN)
				helpers.assert_eq({ w.changed, w.closes }, { 0, 0 })
				helpers.assert_true(w.logged("error bridge.hsPersonalInfo Personal information was saved but"))
				w.state.config, w.hooks.reload = config, nil
				helpers.assert_eq(w.save(), DONE)
			end)
		end)
	end

	helpers.it("closes even when the change listener raises or is absent", function()
		for _, listener in ipairs({ false, function() error("x") end }) do
			with_page(function(w)
				w.state.on_config_changed = listener or nil
				helpers.assert_eq(w.save(), DONE)
			end)
		end
	end)

	helpers.it("does not close a page that left during the reload", function()
		with_page(function(w)
			w.hooks.reload = function() w.bridge.on_window_closed(7); return 1, true end
			helpers.assert_eq(w.save(), { saved = true, reloaded = true, closed = false })
			helpers.assert_eq({ w.closes, #w.hidden }, { 0, 0 })
			helpers.assert_true(w.logged("error bridge.hsPersonalInfo Personal-info editor close was refused"))
		end)
	end)

	helpers.it("reports a window that would not close", function()
		with_page(function(w)
			w.context.close_owned_window = function() return 1 end
			helpers.assert_eq(w.save(), { saved = true, reloaded = true, closed = false })
			helpers.assert_true(w.logged("close was refused after save"))
			helpers.assert_eq(w.save().closed, false)
		end)
	end)
end)

helpers.describe("personal info editor close by name", function()
	helpers.it("hides the window when the page has no close of its own", function()
		World.with(function(w)
			helpers.assert_eq(w.cancel({}), { cancelled = true, closed = true })
			helpers.assert_eq(w.send({ action = "cancel" }), { cancelled = true, closed = true })
			helpers.assert_eq(w.hidden, { "personal_info_editor", "personal_info_editor" })
			package.loaded["core.ui.ui.webview_manager"] = w.host
			w.state.webview_manager = nil
			helpers.assert_eq(w.cancel({}), { cancelled = true, closed = true }, "the daemon's window manager")
			w.state.webview_manager = w.host
			w.hooks.hide = function() return 1 end
			helpers.assert_eq(w.cancel({}), { cancelled = true, closed = false })
			w.host.hide = nil
			helpers.assert_true(not w.cancel({}).closed)
			w.state.webview_manager = nil
			package.loaded["core.ui.ui.webview_manager"] = true
			helpers.assert_true(not w.cancel({}).closed)
		end)
	end)
end)
