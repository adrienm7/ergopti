--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_delays.lua

--- ==============================================================================
--- MODULE: The Tap-Holds Submenu's Delays
--- DESCRIPTION:
--- The tap/hold, sticky-modifier, lone-tap, combination and symmetry rows: what
--- their captions say, what their dialogs ask, what a typed answer saves, and
--- what is refused without saving anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local FORMATS = {
	["menu.tapholds.tap_hold_title"] = "Hold %s", ["menu.tapholds.sticky_title"] = "Sticky %s",
	["menu.tapholds.simultaneous_title"] = "Together %s", ["menu.tapholds.lone_tap_title"] = "Lone %s",
	["menu.tapholds.lone_tap_up_to"] = "up to %s", ["menu.tapholds.tap_hold_dialog_prompt"] = 'Hold "%d" ms',
	["menu.tapholds.sticky_dialog_prompt"] = "Sticky prompt", ["menu.tapholds.tap_hold_dialog_title"] = "Hold title",
	["menu.tapholds.sticky_dialog_title"] = "Sticky title",
	["menu.tapholds.simultaneous_dialog_prompt"] = "Window %d ms",
	["menu.tapholds.simultaneous_dialog_title"] = "Window title",
	["button.ok"] = "Yes", ["button.cancel"] = "No",
}

local function run(body)
	World.run(function(world)
		for key, format in pairs(FORMATS) do world.formats[key] = format end
		body(world)
	end)
end

--- The rows of the three typed delays, built afresh.
local function typed_rows(world)
	local submenu = World.rows(world)
	return {
		hold = assert(World.find(submenu, "Hold ")),
		sticky = assert(World.find(submenu, "Sticky ")),
		together = assert(World.find(World.combos(world), "Together ")),
	}
end

--- The window title the dialog gets.
local function titled(title)
	return require("core.ui._generated.window_titles").compose(title)
end

helpers.describe("the delay captions", function()
	for _, case in ipairs({ { 999, "999 ms" }, { 1000, "1 s" }, { 1500, "1,5 s" }, { 2000, "2 s" } }) do
		helpers.it("write " .. case[1] .. " milliseconds as « " .. case[2] .. " »", function()
			run(function(world)
				world.values.tap_hold_timeout = case[1]
				world.values.sticky_timeout = case[1]
				world.values.simultaneous_threshold = case[1]
				local rows = typed_rows(world)
				helpers.assert_eq(rows.hold.title, "Hold " .. case[2])
				helpers.assert_eq(rows.sticky.title, "Sticky " .. case[2])
				helpers.assert_eq(rows.together.title, "Together " .. case[2])
			end)
		end)
	end

	helpers.it("name the sticky modifier without a limit, and mark an unknown delay", function()
		run(function(world)
			world.values.sticky_timeout = 0
			world.native.get_tap_hold_timeout = function() return nil end
			world.native.get_simultaneous_threshold = function() return nil end
			local rows = typed_rows(world)
			helpers.assert_eq(rows.sticky.title, "Sticky menu.tapholds.sticky_no_limit")
			helpers.assert_eq(rows.hold.title, "Hold ?")
			helpers.assert_eq(rows.together.title, "Together ?")
		end)
	end)
end)

--- The three typed delays and what each one asks and saves.
local CASES = {
	{ row = "hold", value = "tap_hold_timeout", setter = "set_tap_hold_timeout", prompt = 'Hold \\"200\\" ms',
		title = "Hold title", fallback = 200, typed = "5000", saved = 5000, label = "Tap/hold timeout",
		debug = "Delay input dialog: ok=true" },
	{ row = "sticky", value = "sticky_timeout", setter = "set_sticky_timeout", prompt = "Sticky prompt",
		title = "Sticky title", fallback = 1000, typed = "0", saved = 0, label = "Sticky timeout",
		debug = "Sticky delay input: ok=true" },
	{ row = "together", value = "simultaneous_threshold", setter = "set_simultaneous_threshold",
		prompt = "Window 50 ms", title = "Window title", fallback = 50, typed = "80", saved = 80,
		label = "Simultaneous threshold", debug = "Simultaneous threshold input: ok=true" },
}

helpers.describe("the delay dialogs", function()
	for _, case in ipairs(CASES) do
		helpers.it("asks for the " .. case.row .. " delay with its current value and saves the answer", function()
			run(function(world)
				world.values[case.value] = 345
				world.answer = case.typed
				typed_rows(world)[case.row].fn()
				helpers.assert_eq(world.dialogs, { 'display dialog "' .. case.prompt .. '" default answer "345" with title "'
					.. titled(case.title) .. '" buttons {"No", "Yes"} default button "Yes"' })
				helpers.assert_eq(world.focused, 1, "the dialog is brought to the front")
				helpers.assert_eq(world.writes, { { case.setter, case.saved } })
				helpers.assert_eq(world.regenerations, 1)
				helpers.assert_eq(world.refreshes, 1)
				helpers.assert_true(World.logged(world, "debug", case.debug))
			end)
		end)

		helpers.it("pre-fills the default for an unknown " .. case.row .. " delay, without a fraction", function()
			run(function(world)
				world.native["get_" .. case.value] = function() return nil end
				typed_rows(world)[case.row].fn()
				helpers.assert_true(world.dialogs[1]:find('default answer "' .. case.fallback .. '"', 1, true) ~= nil,
					world.dialogs[1])
				world.native["get_" .. case.value] = function() return 345.6 end
				typed_rows(world)[case.row].fn()
				helpers.assert_true(world.dialogs[2]:find('default answer "345"', 1, true) ~= nil, world.dialogs[2])
			end)
		end)

		helpers.it("saves nothing when the " .. case.row .. " dialog is canceled or answers no text", function()
			run(function(world)
				local row = typed_rows(world)[case.row]
				world.dialog_ok = false
				row.fn()
				world.dialog_ok, world.answer = true, 12
				row.fn()
				helpers.assert_eq(#world.dialogs, 2)
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(world.alerts, {})
			end)
		end)

		helpers.it("refuses a " .. case.row .. " answer out of range and says so", function()
			run(function(world)
				world.formats["dialog.value_check.title"] = "Refused"
				world.answer = "-7"
				typed_rows(world)[case.row].fn()
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(world.regenerations, 0)
				helpers.assert_eq(#world.alerts, 1)
				helpers.assert_eq(world.alerts[1].title, "Refused")
				helpers.assert_eq(world.alerts[1].button, "Yes")
				helpers.assert_true(type(world.alerts[1].message) == "string" and world.alerts[1].message ~= "")
				helpers.assert_true(World.logged(world, "warn", "Typed value '-7' for "), "the refusal is logged")
			end)
		end)

		helpers.it("reports which " .. case.row .. " setting could not be saved", function()
			run(function(world)
				world.receipt, world.answer = false, case.typed
				typed_rows(world)[case.row].fn()
				helpers.assert_eq(world.regenerations, 0)
				helpers.assert_true(World.logged(world, "error", case.label .. " setting mutation failed: false."))
			end)
		end)
	end

end)

helpers.describe("a blank delay answer", function()
	helpers.it("takes a blank answer as the default delay", function()
		run(function(world)
			local manifest = require("menu.engine.manifest_reader")
			local keys = require("settings._generated.keys").KEY
			world.answer = ""
			local rows = typed_rows(world)
			rows.hold.fn(); rows.sticky.fn(); rows.together.fn()
			helpers.assert_eq(world.writes, {
				{ "set_tap_hold_timeout", 200 },
				{ "set_sticky_timeout", manifest.default_for(keys.TAP_HOLDS_STICKY_TIMEOUT_MS) },
				{ "set_simultaneous_threshold", manifest.default_for(keys.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS) },
			})
		end)
	end)
end)

helpers.describe("the lone modifier tap window", function()
	local function lone(world) return assert(World.find(World.rows(world), "Lone ")) end

	for _, case in ipairs({ { 0, "menu.tapholds.lone_tap_off" }, { 750, "up to 750 ms" } }) do
		helpers.it("captions " .. case[1] .. " and ticks that choice alone", function()
			run(function(world)
				world.values.lone_modifier_tap_max_ms = case[1]
				local row = lone(world)
				helpers.assert_eq(row.title, "Lone " .. case[2])
				local ticked = {}
				for _, choice in ipairs(row.menu) do
					if choice.checked then ticked[#ticked + 1] = choice.title end
				end
				helpers.assert_eq(ticked, { case[1] == 0 and "menu.tapholds.lone_tap_off" or "750 ms" })
			end)
		end)
	end

	helpers.it("marks a window the facade does not know", function()
		run(function(world)
			world.native.get_lone_modifier_tap_max_ms = function() return nil end
			helpers.assert_eq(lone(world).title, "Lone ?")
		end)
	end)

	helpers.it("saves a picked window, or says the setting was refused", function()
		run(function(world)
			local choice = assert(World.find(lone(world).menu, "1500 ms"))
			helpers.assert_eq(choice.fn(), true)
			helpers.assert_eq(world.writes, { { "set_lone_modifier_tap_max_ms", 1500 } })
			world.receipt = false
			helpers.assert_eq(choice.fn(), false)
			helpers.assert_true(World.logged(world, "error", "Lone modifier tap window setting mutation failed"))
		end)
	end)
end)

helpers.describe("the symmetric combinations switch", function()
	for _, symmetric in ipairs({ true, false }) do
		helpers.it("asks for " .. tostring(not symmetric) .. " when it shows " .. tostring(symmetric), function()
			run(function(world)
				world.values.combo_symmetric = symmetric
				local row = assert(World.find(World.combos(world), "menu.tapholds.symmetric"))
				helpers.assert_eq(row.checked == true, symmetric)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(world.writes, { { "set_combo_symmetric", not symmetric } })
				world.receipt = false
				helpers.assert_eq(row.fn(), false)
				helpers.assert_true(World.logged(world, "error", "Combo symmetry setting mutation failed"))
			end)
		end)
	end
end)
