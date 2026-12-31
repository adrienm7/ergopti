--- tests/unit/clipboard/ui/test_history_window.lua

--- ==============================================================================
--- MODULE: Clipboard History Window Tests (Linux)
--- DESCRIPTION:
--- The host of the history's page: a choice goes to the window the user came from
--- once this one closed, a text by the usual insertion and a picture by the
--- clipboard and a paste; nothing is shown or pasted in a locked session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "clipboard.ui.clipboard_history"
local DOUBLES = { "core.ui.ui.webview_manager", "shortcuts.engine.manager", "core.events.timer_scheduler",
	"clipboard.adapters.clipboard", "clipboard.engine.history_owner", "gestures.engine.combo_emitter" }

--- Runs a case with the page's collaborators replaced.
local function with_window(case)
	local saved = {}
	for _, name in ipairs(DOUBLES) do saved[name] = package.loaded[name] end
	local world = { epoch = nil, states = {}, timers = {}, inserted = {}, copied = {}, pressed = {}, closed = 0, away = false,
		publication = { origin = "editor window" } }
	local clips = { { id = 1, at = 1, text = "first" }, { id = 2, at = 2, text = "second" },
		{ id = 3, at = 3, text = "", picture = { mime = "image/png", bytes = 9 } } }
	local service = { history = { clips = clips }, undo = {} }
	function service.history:find(id)
		for _, clip in ipairs(self.clips) do if clip.id == id then return clip end end
	end
	function service:usage() return { count = #clips, letters = 11, bytes = 9 } end
	function service:unlock() end
	function service:tidy() end
	function service:settle() world.settled = true end
	function service:picture(_, done) done("PNG bytes") end
	package.loaded["core.ui.ui.webview_manager"] = {
		show = function() world.epoch = world.epoch or 7; return true end,
		current_epoch = function() return world.epoch end,
		hide = function(app)
			world.hidden = app
			local epoch = world.epoch
			world.epoch = nil
			require(MODULE).on_window_closed(epoch)
			return true
		end,
		eval_js = function(_, script)
			world.states[#world.states + 1] = Json.decode(script:match("receiveClipboardHistory%((.*)%)$"))
			return true
		end,
	}
	package.loaded["shortcuts.engine.manager"] = {
		capture_text_destination = function() return world.publication end,
		insert_text = function(text, publication)
			world.inserted[#world.inserted + 1] = { text = text, publication = publication }
			return true
		end,
	}
	package.loaded["core.events.timer_scheduler"] = { after = function(seconds, fn)
		world.timers[#world.timers + 1] = { seconds = seconds, fn = fn }
		return {}
	end }
	package.loaded["clipboard.adapters.clipboard"] = {
		write = function(text) world.copied[#world.copied + 1] = text; return true end,
		write_picture = function(bytes, mime) world.copied[#world.copied + 1] = mime .. " " .. bytes; return true end,
	}
	package.loaded["gestures.engine.combo_emitter"] = { press = function(combo, publication)
		world.pressed[#world.pressed + 1] = { combo = combo, publication = publication }
		return true
	end }
	package.loaded["clipboard.engine.history_owner"] = {
		service = function() return service, { partsUpTo = 100 }, true end,
		is_away = function() return world.away end,
		observe = function(fn) world.observer = fn end,
	}
	package.loaded[MODULE] = nil
	local Window = require(MODULE)
	world.context = { epoch = 7, close_owned_window = function() world.closed = world.closed + 1; return true end }
	function world.say(message)
		if type(message) == "table" then message.session = world.states[1].session end
		Window.on_message(message, nil, world.context)
	end
	local ok, failure = xpcall(function() case(Window, world) end, debug.traceback)
	Window._reset()
	package.loaded[MODULE] = nil
	for _, name in ipairs(DOUBLES) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

helpers.describe("clipboard history window (Linux)", function()
	helpers.it("types the chosen copies where the user was, once closed", function()
		with_window(function(Window, world)
			helpers.assert_true(Window.open())
			world.say("ready")
			helpers.assert_eq(#world.states[1].clips, 3)
			helpers.assert_eq(world.states[1].keys.modifier, "ctrl")
			world.say({ action = "paste", items = { { id = 2 }, { text = "part" } }, join = ", " })
			helpers.assert_eq(world.closed, 1)
			helpers.assert_eq(#world.inserted, 0, "nothing goes into the closing window")
			helpers.assert_true(world.timers[1].seconds > 0)
			world.timers[1].fn()
			helpers.assert_eq(world.inserted, { { text = "second, part", publication = world.publication } })
			helpers.assert_eq(#world.copied, 0)
		end)
	end)

	helpers.it("pastes a picture through the clipboard", function()
		with_window(function(Window, world)
			Window.open()
			world.say("ready")
			world.say({ action = "paste", items = { { id = 3 } }, join = "" })
			world.timers[1].fn()
			helpers.assert_eq(world.copied, { "image/png PNG bytes" })
			helpers.assert_eq(world.pressed, { { combo = "ctrl+v", publication = world.publication } })
		end)
	end)

	helpers.it("shows a picture asked for by the page", function()
		with_window(function(Window, world)
			Window.open()
			world.say("ready")
			world.say({ action = "picture", id = 3 })
			helpers.assert_eq(world.states[2].picture.url, "data:image/png;base64,UE5HIGJ5dGVz")
		end)
	end)

	helpers.it("copies without pasting", function()
		with_window(function(Window, world)
			Window.open()
			world.say("ready")
			world.say({ action = "copy", items = { { id = 1 } }, join = "" })
			helpers.assert_eq(world.copied, { "first" })
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.closed, 1)
		end)
	end)
end)

helpers.describe("clipboard history window (Linux): when it does not paste", function()
	helpers.it("stays open and says so when no window can receive the text", function()
		with_window(function(Window, world)
			world.publication = nil
			Window.open()
			world.say("ready")
			world.say({ action = "paste", items = { { id = 1 } }, join = "" })
			helpers.assert_eq(world.closed, 0)
			helpers.assert_eq(world.states[2].notice, "clipboard_history.refused")
		end)
	end)

	helpers.it("shows nothing in a locked session, and pastes nothing into it", function()
		with_window(function(Window, world)
			world.away = true
			helpers.assert_eq(Window.open(), false)
			world.away = false
			Window.open()
			world.say("ready")
			world.say({ action = "paste", items = { { id = 1 } }, join = "" })
			world.away = true
			world.timers[1].fn()
			helpers.assert_eq(#world.inserted, 0)
			world.away = false
			world.epoch = nil
			Window.open()
			world.epoch, world.away = 7, true
			local shown = #world.states
			world.say("ready")
			helpers.assert_eq(#world.states, shown)
			helpers.assert_eq(world.closed, 2)
		end)
	end)

	helpers.it("closes from the host, and follows a copy made while it is open", function()
		with_window(function(Window, world)
			Window.open()
			world.observer()
			helpers.assert_eq(#world.timers, 0, "a page that is not ready is told nothing")
			world.say("ready")
			world.observer()
			world.observer()
			helpers.assert_eq(#world.timers, 1)
			world.timers[1].fn()
			helpers.assert_eq(#world.states, 2)
			helpers.assert_true(Window.close())
			helpers.assert_eq(world.hidden, "clipboard_history")
			helpers.assert_true(world.settled)
			helpers.assert_nil(world.observer)
			helpers.assert_eq(Window.close(), false)
		end)
	end)
end)

helpers.describe("clipboard history: the ways in (Linux)", function()
	helpers.it("is the page of its tray command and has its bridge", function()
		local Pages = require("core.ui.ui.tray_command_pages")
		local COMMAND = require("settings._generated.keys").COMMAND
		helpers.assert_eq(Pages[COMMAND.CLIPBOARD_HISTORY_OPEN], "clipboard_history")
	end)
end)
