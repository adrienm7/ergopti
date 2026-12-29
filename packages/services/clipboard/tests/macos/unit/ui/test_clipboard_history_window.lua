--- tests/unit/clipboard/ui/test_clipboard_history_window.lua

--- ==============================================================================
--- MODULE: Clipboard History Window (macOS)
--- DESCRIPTION:
--- The window over the real page session and history: it shows what was copied,
--- pastes into the application the user came from once it is closed, never records
--- what it pastes, and closes at a lock.
--- ==============================================================================

local helpers = require("tests.helpers")
local SessionWindow = require("tests.support.session_window_fixture")
local World = require("tests.unit.clipboard.history_world")

local RECEIVER = "receiveClipboardHistory"

--- Opens the window over a history that holds "first" then "second".
local function with_window(run)
	helpers.provide_timings()
	local typed, strokes = {}, {}
	World.with({ stubs = {
		["hotstrings.engine.expander.utils"] = { emit_text = function(text) typed[#typed + 1] = text; return #text end },
		["platform.input.synthetic_input"] = { emit_key_stroke = function(modifiers, key)
			strokes[#strokes + 1] = modifiers[1] .. "+" .. key .. " " .. next(hs.pasteboard.readAllData())
			return true
		end },
		["platform.input.keycodes"] = { character_for = function(code) return code == 18 and "&" or "é" end },
	} }, function(world)
		local Owner = require("clipboard.engine.history_owner")
		Owner.start(world.ports)
		world.see("first")
		world.see("second")
		world.tick()
		world.typed, world.strokes = typed, strokes
		local context = {}
		SessionWindow.with_window("clipboard.ui.clipboard_history",
			{ size = { width = 820, height = 600, min_width = 400, min_height = 320 } }, context, function(window)
				package.loaded["clipboard.ui.clipboard_history"] = window
				helpers.assert_eq(window.open(), true)
				local function say(payload)
					if type(payload) == "table" then payload.session = world.session end
					context.callbacks[#context.callbacks]({ body = payload })
				end
				say("ready")
				world.state = SessionWindow.last_state(context, RECEIVER)
				world.session = world.state.session
				run(world, context, say, window, Owner)
			end)
	end)
end

helpers.describe("the clipboard history window on macOS", function()
	helpers.it("shows the copies with ⌘ and the keys of the active input source", function()
		with_window(function(world, context)
			helpers.assert_eq(context.bridge, "clipboard_history_bridge")
			helpers.assert_eq(context.geometry, "clipboard_history")
			helpers.assert_eq({ world.state.clips[1].text, world.state.clips[2].text }, { "second", "first" })
			helpers.assert_eq({ world.state.keys.modifier, world.state.keys.digits[1] }, { "meta", "&" })
			helpers.assert_true(world.state.rules ~= nil, "the page is handed its rules")
		end)
	end)

	helpers.it("pastes a text once closed and the application is in front again", function()
		with_window(function(world, context, say)
			say({ action = "paste", items = { { id = world.state.clips[2].id } }, join = "" })
			helpers.assert_eq(context.views[1].deleted, 1, "the window closes first")
			helpers.assert_eq(world.activated, 1)
			helpers.assert_eq(world.typed, {}, "nothing is typed before the focus is back")
			world.tick()
			helpers.assert_eq(world.typed, { "first" })
		end)
	end)

	helpers.it("types nothing when the session locks in between", function()
		with_window(function(world, _, say)
			say({ action = "paste", items = { { id = world.state.clips[2].id } }, join = "" })
			world.event("screensDidLock")
			world.tick()
			helpers.assert_eq(world.typed, {})
		end)
	end)

	helpers.it("pastes a picture with ⌘V and records neither the paste nor a copy", function()
		with_window(function(world, _, say)
			world.see({ [world.PNG] = "png" })
			world.tick()
			local id = require("clipboard.engine.history_owner").service().history.clips[1].id
			say({ action = "paste", items = { { id = id } }, join = "" })
			world.tick()
			world.tick()
			helpers.assert_eq(world.strokes, { "cmd+v public.png" })
			world.look()
			helpers.assert_eq(world.texts(), { "[picture]", "second", "first" })
		end)
		with_window(function(world, _, say)
			say({ action = "copy", items = { { id = world.state.clips[2].id } }, join = "" })
			helpers.assert_eq(hs.pasteboard.getContents(), "first")
			world.look()
			helpers.assert_eq(world.texts(), { "second", "first" }, "a pick does not move nor add a copy")
		end)
	end)

	helpers.it("tells the page of a copy made while it is open", function()
		with_window(function(world, context)
			world.see("third")
			world.tick()
			helpers.assert_eq(SessionWindow.last_state(context, RECEIVER).clips[1].text, "third")
		end)
	end)

	helpers.it("closes at a lock, refuses to open behind it and is given nothing more", function()
		with_window(function(world, context, say, window)
			local scripts = #context.scripts
			world.event("screensDidLock")
			helpers.assert_eq(context.views[1].deleted, 1)
			helpers.assert_eq(window.open(), false)
			say({ action = "undo" })
			helpers.assert_eq(#context.scripts, scripts)
			world.event("screensDidUnlock")
			helpers.assert_eq(window.open(), true)
		end)
	end)
end)
