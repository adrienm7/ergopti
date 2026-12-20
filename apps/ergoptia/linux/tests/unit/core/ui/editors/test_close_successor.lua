--- tests/unit/core/ui/editors/test_close_successor.lua

--- ==============================================================================
--- MODULE: Action Picker Close Successor Ownership (Linux)
--- DESCRIPTION:
--- Native close acknowledgement can run another opener before returning. Only
--- the retired session may be forgotten; a fresh binding must remain usable.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Keeps only the native window port and provider factory inert.
--- @param body function Real bridge scenario.
local function with_picker(body)
	local names = { "shortcuts.ui.action_picker.bridge", "core.ui.ui.webview_manager", "core.process.adapters.program_providers" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local seen = { visible = false, shows = 0, closes = 0, pushes = {}, picks = {} }
	local host = {
		show = function() seen.visible = true; seen.shows = seen.shows + 1; return true end,
		hide = function()
			seen.visible = false; seen.closes = seen.closes + 1
			if seen.on_close then local callback = seen.on_close; seen.on_close = nil; callback() end
			return true
		end,
		is_visible = function() return seen.visible end,
		eval_js = function(app, script) seen.pushes[#seen.pushes + 1] = { app, script }; return true end,
		current_epoch = function() return seen.visible and seen.shows or nil end,
	}
	package.loaded["core.ui.ui.webview_manager"] = host
	package.loaded["core.process.adapters.program_providers"] = {}
	local bridge = helpers.load_module("shortcuts.ui.action_picker.bridge")
	local fixture = { bridge = bridge, seen = seen, host = host }
	fixture.open = function(title)
		local options = { title = title, current = "none", items = {} }
		assert(bridge.open(options, function(id)
			seen.picks[#seen.picks + 1] = { title, id }
			return true
		end))
		return options
	end
	fixture.message = function(action, id)
		return bridge.on_message({ action = action, id = id }, {}, { close_owned_window = host.hide })
	end
	local okay, detail = xpcall(function() body(fixture) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not okay then error(detail, 0) end
end

helpers.describe("Action picker title-bar close (pck-06)", function()
	helpers.it("pck-06: a window closed by the window manager retires its session as a cancel", function()
		with_picker(function(f)
			local Picker = require("apps.engine.program_provider_picker")
			local closed_providers, cancelled = {}, 0
			local close = Picker.close
			Picker.close = function(providers) closed_providers[#closed_providers + 1] = providers; return close(providers) end
			local ok, err = pcall(function()
				helpers.assert_true(f.bridge.open({ title = "Picker", items = {} }, function() return true end,
					function() cancelled = cancelled + 1 end))
				helpers.assert_true(f.bridge.is_open())
				f.seen.visible = false
				f.bridge.on_window_closed(f.seen.shows)
				helpers.assert_eq(f.bridge.is_open(), false, "the session ends with its window")
				helpers.assert_nil(f.bridge.pending_opts, "the next ready cannot push the old binding")
				helpers.assert_eq(cancelled, 1, "a title-bar close is a cancel")
				helpers.assert_eq(#closed_providers, 1, "the program discovery of the session is closed")
				f.message("confirm", "tab_new")
				helpers.assert_eq(#f.seen.picks, 0, "a late confirm of the closed page reaches no binding")
			end)
			Picker.close = close
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("pck-06: a close notice of an older page leaves the open session alone", function()
		with_picker(function(f)
			f.open("First")
			f.open("Second")
			f.bridge.on_window_closed(1)
			helpers.assert_true(f.bridge.is_open(), "the replacement keeps its session")
			f.message("confirm", "tab_close")
			helpers.assert_eq(f.seen.picks, { { "Second", "tab_close" } })
		end)
	end)

	helpers.it("pck-06: the close notice its own hide raises is not a second cancel", function()
		with_picker(function(f)
			local cancelled = 0
			helpers.assert_true(f.bridge.open({ title = "Picker", items = {} }, function() return true end,
				function() cancelled = cancelled + 1 end))
			local epoch = f.seen.shows
			f.seen.on_close = function() f.bridge.on_window_closed(epoch) end
			f.message("cancel")
			helpers.assert_eq(cancelled, 1)
			helpers.assert_eq(f.bridge.is_open(), false)
		end)
	end)
end)

helpers.describe("Action picker confirmation without an action (pck-07)", function()
	helpers.it("pck-07: a confirmation that names no action is refused and the picker stays open", function()
		with_picker(function(f)
			f.open("Binding")
			for _, id in ipairs({ false, "", 7 }) do
				f.message("confirm", id ~= false and id or nil)
				helpers.assert_eq(#f.seen.picks, 0, "it never means none: " .. tostring(id))
				helpers.assert_true(f.bridge.is_open())
			end
			f.message("confirm", "none")
			helpers.assert_eq(f.seen.picks, { { "Binding", "none" } }, "the page's own specials pass unchanged")
		end)
	end)
end)

helpers.describe("Action picker exact close successor", function()
	helpers.it("(picker-private-exception) withholds callback data from the log", function()
		local logger, lines = require("core.logger.engine.shim"), {}
		local original = logger.error
		logger.error = function(_, fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
		local ok, err = pcall(function()
			with_picker(function(f)
				helpers.assert_true(f.bridge.open({ title = "Picker", current = "none", items = {} },
					function() error("failed secret-canary") end))
				f.message("confirm", "tab_new")
				helpers.assert_true(#lines > 0)
				helpers.assert_true(not table.concat(lines, "\n"):find("secret-canary", 1, true))
			end)
		end)
		logger.error = original
		if not ok then error(err, 0) end
	end)
	helpers.it("(picker-close-refusal) retries closing without replaying an accepted selection", function()
		with_picker(function(f)
			f.open("Original binding")
			local hide = f.host.hide
			f.host.hide = function() return false end
			f.message("confirm", "tab_new")
			helpers.assert_eq(#f.seen.picks, 1)
			helpers.assert_true(f.bridge.is_open())
			f.host.hide = hide
			f.message("confirm", "tab_new")
			helpers.assert_eq(#f.seen.picks, 1, "the accepted callback must not run twice")
			helpers.assert_eq(f.bridge.is_open(), false)
		end)
	end)

	helpers.it("(picker-close-refusal) retries closing without replaying cancellation", function()
		with_picker(function(f)
			local cancelled = 0
			helpers.assert_true(f.bridge.open({ title = "Picker", items = {} }, function() end,
				function() cancelled = cancelled + 1; f.message("cancel") end))
			local hide = f.host.hide
			f.host.hide = function() return false end
			f.message("cancel")
			helpers.assert_eq(cancelled, 1)
			f.host.hide = hide
			f.message("cancel")
			helpers.assert_eq(cancelled, 1)
			helpers.assert_eq(f.bridge.is_open(), false)
		end)
	end)

	for _, action in ipairs({ "confirm", "cancel" }) do
		helpers.it("(picker-close-successor) keeps the replacement opened during " .. action, function()
			with_picker(function(f)
				f.open("Original binding")
				local successor
				f.seen.on_close = function() successor = f.open("Successor binding") end
				f.message(action, "tab_new")
				helpers.assert_eq(f.bridge.is_open(), true, "old native completion cannot erase a new picker")
				helpers.assert_eq(f.bridge.pending_opts, successor, "the new binding keeps its own pending options")
				helpers.assert_eq({ f.seen.shows, f.seen.closes }, { 2, 1 })
				helpers.assert_eq(f.seen.visible, true)
				f.message("ready")
				helpers.assert_eq(#f.seen.pushes, 1)
				helpers.assert_eq(f.seen.pushes[1][1], "action_picker")
				helpers.assert_true(f.seen.pushes[1][2]:find("Successor binding", 1, true) ~= nil)
				f.message("confirm", "tab_close")
				local expected = action == "confirm"
					and { { "Original binding", "tab_new" }, { "Successor binding", "tab_close" } }
					or { { "Successor binding", "tab_close" } }
				helpers.assert_eq(f.seen.picks, expected)
				helpers.assert_eq(f.seen.closes, 2)
				helpers.assert_eq(f.bridge.is_open(), false)
				helpers.assert_nil(f.bridge.pending_opts)
			end)
		end)
	end

	helpers.it("(picker-close-successor) an older replacement opener yields to native close reentry", function()
		with_picker(function(f)
			f.open("Original binding")
			local successor
			f.seen.on_close = function() successor = f.open("Later native binding") end
			local accepted = f.bridge.open({ title = "Earlier request", items = {} }, function()
				error("superseded assignment must not run")
			end)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(f.bridge.pending_opts, successor)
			helpers.assert_eq({ f.seen.shows, f.seen.closes }, { 2, 1 })
			f.message("confirm", "tab_close")
			helpers.assert_eq(f.seen.picks, { { "Later native binding", "tab_close" } })
		end)
	end)

	helpers.it("(picker-close-successor) an older native show cannot claim a later picker", function()
		with_picker(function(f)
			local successor
			local show = f.host.show
			f.host.show = function(...)
				local shown = show(...)
				f.host.show = show
				successor = f.open("Later shown binding")
				return shown
			end
			local accepted = f.bridge.open({ title = "Earlier request", items = {} }, function()
				error("superseded assignment must not run")
			end)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(f.bridge.pending_opts, successor)
			helpers.assert_eq(f.bridge.is_open(), true)
			f.message("confirm", "tab_close")
			helpers.assert_eq(f.seen.picks, { { "Later shown binding", "tab_close" } })
		end)
	end)
end)
