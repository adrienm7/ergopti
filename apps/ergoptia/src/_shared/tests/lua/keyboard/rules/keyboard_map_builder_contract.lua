--- _shared/tests/lua/keyboard/rules/keyboard_map_builder_contract.lua

--- ==============================================================================
--- MODULE: Keyboard Map Builder Contract
--- DESCRIPTION:
--- What « My keyboard » hands its page beyond the corpus rows
--- (keyboard/engine/keyboard_map): the page's identity, the reference each row
--- opens its editor with, the labels, and what the window accepts from the page.
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

local function options(overrides)
	local asked = {}
	local opts = { os = "linux",
		label = function(action) asked[#asked + 1] = action; return "label of " .. action end,
		hold_label = function(modifiers) return "held " .. modifiers end,
		dance = require("tests.lua.keyboard.keyboard_map_contract").dance() }
	for name, value in pairs(overrides or {}) do opts[name] = value end
	return opts, asked
end

--- Offers an editor for each reference, so the rows keep it.
local function offer(refs)
	local Editors = require("keyboard.engine.setting_editors")
	for _, ref in ipairs(refs) do Editors.offer(ref, function() end) end
end

local function register_identity(helpers, Map)
	helpers.it("is the page the hosts open and post to", function()
		helpers.assert_eq({ Map.SCHEMA, Map.APP_ID, Map.BRIDGE_NAME, Map.RECEIVE },
			{ 1, "keyboard_map", "keyboard_map_bridge", "receiveKeyboardMap" })
		local snapshot = Map.new(options()):snapshot()
		helpers.assert_eq(snapshot, { schema = 1, os = "linux", paused = false, layout = "", levels = {},
			labels = {}, rows = {} })
		helpers.assert_eq(Map.over_system(nil, {}, nil, nil), "")
	end)

	helpers.it("refuses to build without its labels or its tap-dance fields", function()
		local labels, dance = "The keyboard map needs its label functions.", "The keyboard map needs the tap-dance fields."
		refused(helpers, function() Map.new(nil) end, labels, true)
		refused(helpers, function() Map.new(options({ label = 1 })) end, labels, true)
		refused(helpers, function() Map.new(options({ hold_label = 1 })) end, labels, true)
		refused(helpers, function() Map.new(options({ dance = 1 })) end, dance, true)
		refused(helpers, function() Map.new(options({ dance = { hold_of = print } })) end, dance, true)
		refused(helpers, function() Map.new(options({ dance = { fields = {} } })) end, dance, true)
	end)
end

local function register_refs(helpers, Map)
	helpers.it("gives each row the reference its editor is offered under", function()
		local refs = {
			{ family = "tap_hold", key = "map_key", slot = "hold" },
			{ family = "pair", first = "map_a", second = "map_b", slot = "tap" },
			{ family = "pair", first = "map_a", second = "map_b", slot = "hold" },
			{ family = "pair", first = "map_a", second = "map_b", slot = "chord" },
			{ family = "script", slot = "script_altgr_enter" },
			{ family = "tap_key", id = "map_digit" },
			{ family = "shortcut", slot = "primary_g" },
			{ family = "gesture", slot = "map_swipe" },
		}
		offer(refs)
		local map = Map.new(options())
		map:tap_hold("map_key", { hold_action = "copy" }, true)
		map:pair("map_a", "map_b", { tap = "one", hold = { action = "two" }, chord = "three" }, true)
		map:script("script_altgr_enter", "four", true)
		map:tap_key("map_digit", "Digit1", "five", true)
		map:shortcut("primary_g", "six", true)
		map:gesture("map_swipe", "Swipe", "seven", true)
		local rows = map:snapshot().rows
		helpers.assert_eq(#rows, #refs)
		for index, ref in ipairs(refs) do helpers.assert_eq(rows[index].ref, ref, "row " .. index) end
		helpers.assert_eq(rows[5].keys, { "alt_gr", "enter" })
	end)

	helpers.it("asks a label once and names held modifiers", function()
		local opts, asked = options()
		local map = Map.new(opts)
		map:gesture("a", "A", "copy", true)
		map:gesture("b", "B", "copy", true)
		map:add_hold({ family = "tap_hold", keys = {} }, { modifier = "ctrl" }, true)
		helpers.assert_eq(asked, { "copy" }, "a held modifier is no action of the catalogue")
		helpers.assert_eq(map:snapshot().labels["hold:ctrl"], "held ctrl")
		helpers.assert_eq(map:snapshot().rows[3].action, "hold:ctrl")
	end)

	helpers.it("draws a tap-hold key off while it is, and no row for an unset slot", function()
		local map = Map.new(options())
		map:tap_hold("key", { tap_action = "copy" }, true)
		map:tap_hold("key", { tap_action = "copy" }, false)
		map:tap_hold("key", { tap_action = "copy", enabled = false }, true)
		map:tap_hold("key", { tap_action = "none", hold_action = "" }, true)
		map:shortcut("primary_g", "none", true, error)
		local rows = map:snapshot().rows
		helpers.assert_eq({ #rows, rows[1].on, rows[2].on, rows[3].on }, { 3, true, false, false })
	end)
end

local function register_slots(helpers, Map)
	helpers.it("asks what a repeated tap holds only where a hold is set", function()
		local dance = require("tests.lua.keyboard.keyboard_map_contract").dance()
		local asked = {}
		local map = Map.new(options({ dance = { fields = dance.fields,
			hold_of = function(value) asked[#asked + 1] = tostring(value); return { action = value } end } }))
		map:tap_hold("key", { [dance.fields.holds[2]] = "copy" }, true)
		helpers.assert_eq(asked, { "copy" })
		helpers.assert_eq(#map:snapshot().rows, 1)
	end)

	helpers.it("shows how many taps a counted trigger takes", function()
		local map = Map.new(options())
		map:sequence({ kind = "taps", scope = "all", steps = { { key = "a", modifiers = {} } }, count = 1,
			action = "copy", enabled = true })
		helpers.assert_eq(map:snapshot().rows[1].taps, 1)
	end)

	helpers.it("reads a physical slot's key and held modifiers, and a star's character", function()
		local Physical = require("shortcuts.engine.physical_slots")
		local slot
		for _, candidate in ipairs({ "physical_ctrl_KeyA", "physical_KeyA" }) do
			if Physical.is_namespace(candidate) then slot = candidate break end
		end
		slot = assert(slot, "the physical namespace")
		Map.new(options()):shortcut(slot, "none", true, function() error("an unset slot is not resolved") end)
		local names = Physical.modifiers()
		local map = Map.new(options())
		map:shortcut(slot, "copy", true, function(asked)
			helpers.assert_eq(asked, slot)
			return { code = "KeyA", mods = { [names[1]] = true, [names[#names]] = true } }
		end)
		local row = map:snapshot().rows[1]
		helpers.assert_eq(row.keys, { "KeyA" })
		helpers.assert_eq(row.modifiers, { names[1], names[#names] })
		map:sequence({ kind = "taps", scope = "all", steps = { { key = "star", modifiers = {} } }, count = 0,
			action = "copy", enabled = true })
		row = map:snapshot().rows[2]
		helpers.assert_eq(row.steps, { { key = "char:★" } })
		helpers.assert_nil(row.taps)
		helpers.assert_nil(row.scope)
	end)
end

local function register_session(helpers, Map)
	helpers.it("needs every port, and answers only what the page may ask", function()
		local ports = { snapshot = function() return { rows = {} } end, edit_layer = function() end,
			edit_sequences = function() end }
		for name in pairs(ports) do
			local partial = {}
			for other, port in pairs(ports) do if other ~= name then partial[other] = port end end
			refused(helpers, function() Map.session(partial) end, "The keyboard map window needs its " .. name .. " port.", true)
		end
		refused(helpers, function() Map.session(nil) end, "The keyboard map window needs its snapshot port.", true)
		local Editors = require("keyboard.engine.setting_editors")
		local opened = 0
		Editors.offer({ family = "map_session" }, function() opened = opened + 1 end)
		local session = Map.session(ports)
		for _, payload in ipairs({ "other", { action = "noop", ref = { family = "map_session" } },
			{ ref = { family = "map_session" } } }) do
			helpers.assert_eq({ session:handle(payload) }, { nil, false })
		end
		helpers.assert_eq(opened, 0, "only an edit opens an editor")
		helpers.assert_eq({ session:handle({ action = "edit", ref = { family = "map_session" } }) }, { nil, false })
		helpers.assert_eq(opened, 1)
		helpers.assert_eq({ session:handle({ action = "edit" }) }, { nil, false })
		helpers.assert_eq({ session:handle("ready") }, { { rows = {} }, false })
		session:close()
		helpers.assert_eq({ session:handle("ready") }, { nil, false })
		helpers.assert_eq(select("#", session:handle("close")), 2)
	end)
end

--- Registers the builder checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Map = require("keyboard.engine.keyboard_map")
	helpers.describe("keyboard map builder (keyboard-map-builder)", function()
		register_identity(helpers, Map)
		register_refs(helpers, Map)
		register_slots(helpers, Map)
		register_session(helpers, Map)
	end)
end

return M
