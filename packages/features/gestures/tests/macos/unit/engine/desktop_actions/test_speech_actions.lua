--- tests/unit/gestures/engine/desktop_actions/test_speech_actions.lua

--- ==============================================================================
--- MODULE: Speech and File View Actions (macOS)
--- DESCRIPTION:
--- Replays the reading of a selection over a recording synthesizer, and checks
--- the key of the Finder's shortcut on two keyboard layouts, then the dictation
--- item over recorded menu bars.
---
--- ROOT CAUSES ENCODED:
--- 1. Pressed while it reads, the action must stop the voice, not read the
---    selection a second time.
--- 2. French keyboards carry the period on the semicolon key: asked for as
---    « . », the shortcut had no key to press.
--- ==============================================================================

local helpers = require("tests.helpers")

local PARENT = "gestures"
local OWNED = {
	"gestures.adapters.dictation", "gestures.adapters.speech", "gestures.adapters.hidden_files", "gestures.engine.speech_actions",
	"shortcuts.engine.actions.text", "core.ui.engine.notifications", "platform.input.synthetic_input",
}

--- Loads the module over recording ports.
--- @param options table { selection = string|nil, keys = table }
--- @param body function fn(Actions, record)
local function with_actions(options, body)
	helpers.with_fresh_modules(OWNED, function()
		local record = { spoken = {}, stops = 0, reads = {}, notices = {}, keys = {}, speaking = false }
		package.loaded["shortcuts.engine.actions.text"] = {
			read_copied_selection = function(parent, on_selection, on_empty)
				record.reads[#record.reads + 1] = parent
				if options.selection then on_selection(options.selection) else on_empty() end
				return true
			end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(text) record.notices[#record.notices + 1] = text end,
		}
		package.loaded["platform.input.synthetic_input"] = {
			emit_key_stroke = function(mods, key) record.keys[#record.keys + 1] = { mods = mods, key = key }; return true end,
		}
		local held_speech, held_map = hs.speech, hs.keycodes.map
		hs.speech = { new = function()
			record.voices = (record.voices or 0) + 1
			return {
				isSpeaking = function() return record.speaking end,
				speak = function(self, text) record.spoken[#record.spoken + 1] = text; record.speaking = true; return self end,
				stop = function(self) record.stops = record.stops + 1; record.speaking = false; return self end,
			}
		end }
		hs.keycodes.map = options.keys or held_map
		local ok, err = pcall(function() body(require("gestures.engine.speech_actions"), record) end)
		hs.speech, hs.keycodes.map = held_speech, held_map
		if not ok then error(err, 0) end
	end)
end

--- One Accessibility element that answers its attributes and records its press.
--- @param attributes table
--- @param pressed table|nil Receives the actions performed.
local function element(attributes, pressed)
	return {
		setTimeout = function(self, seconds) assert(seconds > 0 and seconds < 1, "an answer has a deadline"); return self end,
		attributeValue = function(_, name) return attributes[name] end,
		performAction = function(self, action) pressed[#pressed + 1] = action; return self end,
	}
end

--- A menu bar whose Edit menu holds the items given.
local function menu_bar(items)
	local function menu(children) return element({ AXChildren = { element({ AXChildren = children }) } }) end
	return element({ AXMenuBar = element({ AXChildren = {
		menu({ element({ AXIdentifier = "startDictation:", AXEnabled = true }) }), menu({}), element({}), menu(items) } }) })
end

--- Runs the dictation action in front of an application.
--- @param root table|nil Its Accessibility element.
--- @param body function(Actions, record)
local function in_front(root, body)
	local application, ax = hs.application, hs.axuielement
	hs.application = setmetatable({ frontmostApplication = function() return root and {} or nil end }, { __index = application })
	hs.axuielement = { applicationElement = function() return root end }
	local ok, err = pcall(with_actions, {}, body)
	hs.application, hs.axuielement = application, ax
	if not ok then error(err, 0) end
end

helpers.describe("macOS dictation action", function()
	helpers.it("(system-dictation) chooses the item of the application, never that of the Apple menu", function()
		local pressed = {}
		local items = { element({ AXIdentifier = "paste:", AXEnabled = true }),
			element({ AXIdentifier = "startDictation:", AXEnabled = true }, pressed) }
		in_front(menu_bar(items), function(Actions, record)
			helpers.assert_eq(Actions.dictation(), true)
			helpers.assert_eq(pressed, { "AXPress" })
			helpers.assert_eq(record.notices, {})
		end)
	end)

	helpers.it("(system-dictation) says so where there is no dictation", function()
		local broken = element({})
		broken.attributeValue = function() error("the application is gone") end
		local pressed = {}
		for name, root in pairs({
			none = menu_bar({ element({ AXIdentifier = "paste:", AXEnabled = true }) }),
			gray = menu_bar({ element({ AXIdentifier = "startDictation:", AXEnabled = false }, pressed) }),
			barless = element({}), broken = broken,
		}) do
			in_front(root, function(Actions, record)
				helpers.assert_eq(Actions.dictation(), false, name)
				helpers.assert_eq(#record.notices, 1, name)
			end)
		end
		in_front(nil, function(Actions) helpers.assert_eq(Actions.dictation(), false) end)
		helpers.assert_eq(pressed, {}, "a gray item is not pressed")
	end)
end)

helpers.describe("macOS speech and file view actions (desktop-state-actions)", function()
	helpers.it("the voice reads the selection, and the same action stops it (speak-selection)", function()
		with_actions({ selection = "Bonjour" }, function(Actions, record)
			helpers.assert_eq(Actions.speak_selection(PARENT), true)
			helpers.assert_eq(record.spoken, { "Bonjour" })
			helpers.assert_eq(record.reads, { PARENT }, "the copy belongs to the dispatching parent")
			helpers.assert_eq(Actions.speak_selection(PARENT), true)
			helpers.assert_eq(record.stops, 1)
			helpers.assert_eq(#record.reads, 1, "stopping copies nothing")
			Actions.speak_selection(PARENT)
			helpers.assert_eq(#record.spoken, 2)
			helpers.assert_eq(record.voices, 1, "one voice is kept")
		end)
	end)

	helpers.it("nothing selected is said, not read (speak-selection)", function()
		for _, options in ipairs({ {}, { selection = " \n" } }) do
			with_actions(options, function(Actions, record)
				Actions.speak_selection(PARENT)
				helpers.assert_eq(record.spoken, {})
				helpers.assert_eq(#record.notices, 1)
			end)
		end
	end)

	helpers.it("the Finder's shortcut uses the key that types the period (hidden-files)", function()
		for _, case in ipairs({ { { ["."] = 47, [";"] = 41 }, "." }, { { [";"] = 43 }, ";" } }) do
			with_actions({ keys = case[1] }, function(Actions, record)
				helpers.assert_eq(Actions.hidden_files_toggle(PARENT), true)
				helpers.assert_eq(record.keys, { { mods = { "cmd", "shift" }, key = case[2] } })
			end)
		end
		with_actions({ keys = {} }, function(Actions, record)
			helpers.assert_eq(Actions.hidden_files_toggle(PARENT), false)
			helpers.assert_eq(record.keys, {})
		end)
	end)
end)
