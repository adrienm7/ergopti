--- tests/unit/gestures/test_menu_gesture_dependencies.lua

--- ==============================================================================
--- MODULE: The Gesture Submenu and What It Is Handed
--- DESCRIPTION:
--- What the Linux Gestures submenu does when a module it builds on loads as
--- something else than expected (a renderer file that returns nothing loads as
--- `true`, a finder without its reachability question), and what it hands on
--- from the tray's context to the shared renderer.
--- ==============================================================================

local helpers = require("tests.helpers")

local MENU = "gestures.ui.menu.gestures"
local RENDERER = "menu.engine.manifest_menu"
local FINDER = "gestures.adapters.touchpad_finder"
local CONFLICTS = "gestures.ui.conflicts"

--- A gesture manager whose touchpad stops at three fingers, every action unbound.
--- @return table
local function fake_gestures()
	local function answers(value) return function() return value end end
	local manager = { DEFAULT_GESTURES = { tap_3 = "none", swipe_5_up = "none" }, DEFAULT_MODES = {} }
	manager.is_enabled, manager.is_reading = answers(true), answers(false)
	manager.touchpad = answers({ max_fingers = 3 })
	manager.get_action, manager.get_action_label = answers("none"), answers("none")
	manager.slot_label = function(slot) return "slot " .. slot end
	return manager
end

--- Runs a case on a freshly loaded submenu with some modules replaced.
--- @param replaced table Module name -> the value `require` must answer.
--- @param body function Receives the submenu module.
local function with_modules(replaced, body)
	-- Loaded first: its dialogs are not what these cases replace.
	require("menu.ui.builder.dialogs")
	local stubs = { [CONFLICTS] = { rows = function() return {} end, show = function() end,
		open_settings = function() return true end } }
	for name, value in pairs(replaced) do stubs[name] = value end
	local saved, names = {}, { MENU }
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[MENU] = nil
	for name, value in pairs(stubs) do package.loaded[name] = value end
	local original_translator = rawget(_G, "i18n_safe")
	_G.i18n_safe = require("core.i18n.engine.i18n").get
	local ok, err = xpcall(function() body(require(MENU)) end, debug.traceback)
	_G.i18n_safe = original_translator
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- The first rendered row whose title starts with a text, depth first.
--- @param rows table|nil
--- @param start string
--- @return table|nil
local function find(rows, start)
	for _, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:find(start, 1, true) == 1 then return row end
		local nested = find(row.menu, start)
		if nested then return nested end
	end
end

helpers.describe("gesture submenu dependencies", function()
	helpers.it("shows no submenu when the renderer loads as something that renders nothing", function()
		with_modules({ [RENDERER] = true }, function(menu)
			helpers.assert_eq(menu.build({ gestures = fake_gestures(), state_getters = {} }), nil)
		end)
	end)

	helpers.it("offers every slot when the finder cannot say which are reachable", function()
		with_modules({ [FINDER] = {} }, function(menu)
			local built = menu.build({ gestures = fake_gestures(), state_getters = {} })
			local row = find(built.submenu, "slot swipe_5_up")
			helpers.assert_type(row, "table", "the five-finger row is drawn")
			helpers.assert_true(row.disabled ~= true, "a question nobody answers takes no gesture away")
			helpers.assert_type(row.menu, "table", "it keeps its actions")
		end)
	end)

	helpers.it("lets the tray context word a section header", function()
		with_modules({}, function(menu)
			local built = menu.build({ gestures = fake_gestures(), state_getters = {},
				section_label = function(key) return "worded " .. key end })
			local header = find(built.submenu, "worded menu.gestures.header_system")
			helpers.assert_type(header, "table", "the header carries the context's words")
			helpers.assert_true(header.disabled == true)
		end)
	end)
end)
