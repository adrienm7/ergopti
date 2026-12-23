--- _shared/tests/lua/keyboard/keyboard_map_contract.lua

--- ==============================================================================
--- MODULE: Keyboard Map Snapshot Contract
--- DESCRIPTION:
--- The shared snapshot of « My keyboard » (keyboard/engine/keyboard_map.lua)
--- turns each corpus case's `state` into its `rows`
--- (_shared/tests/corpus/keyboard_map/snapshots.json), the ones the page's model
--- is tested on. Both Lua drivers register these cases; the Windows suite
--- replays the same corpus.
--- ==============================================================================

local M = {}

local CORPUS = "tests/corpus/keyboard_map/snapshots.json"

-- How each list of a case's state is handed to the builder.
local FEED = {
	{ "tap_holds", function(map, key) map:tap_hold(key.id, key.fields, key.on ~= false) end },
	{ "pairs", function(map, pair) map:pair(pair.first, pair.second, pair, pair.on ~= false) end },
	{ "script", function(map, chord) map:script(chord.slot, chord.action, true) end },
	{ "shortcuts", function(map, shortcut) map:shortcut(shortcut.slot, shortcut.action, true) end },
	{ "tap_keys", function(map, key) map:tap_key(key.id, key.code, key.action, true) end },
	{ "layer", function(map, written) map:layer(written, true) end },
	{ "sequences", function(map, found) map:sequence(found) end },
	{ "gestures", function(map, gesture) map:gesture(gesture.slot, gesture.where, gesture.action, true) end },
}

--- The tap-dance fields, from the shared file's own declaration, and a hold that
--- is the modifiers « ctrl » or an action.
local function dance()
	local handle = assert(io.open(require("core.fs.engine.paths").shared("tap_hold/data/shared_file.toml"), "rb"))
	local document = require("core.text.engine.toml_codec").decode(handle:read("*a"))
	handle:close()
	return { fields = require("tap_hold.engine.tap_dance_fields").parse(document.tap_dance),
		hold_of = function(value) return { [value == "ctrl" and "modifier" or "action"] = value } end }
end
M.dance = dance

--- Builds a case's snapshot from its settings.
local function snapshot_of(KeyboardMap, case, labels)
	local map = KeyboardMap.new({
		os = case.os, layout = "Test", levels = {},
		label = function(action) return labels[action] end,
		hold_label = function(modifiers) return "held " .. modifiers end, dance = dance(),
	})
	local state = {}
	for name, settings in pairs(case.state) do state[name] = settings end
	-- The layer is one table of keys, not a list.
	state.layer = state.layer and { state.layer }
	for _, feed in ipairs(FEED) do
		for _, setting in ipairs(state[feed[1]] or {}) do feed[2](map, setting) end
	end
	return map:snapshot()
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local KeyboardMap = require("keyboard.engine.keyboard_map")
	local handle = assert(io.open(require("core.fs.engine.paths").shared(CORPUS), "rb"))
	local corpus = require("core.text.engine.json").decode(handle:read("*a"))
	handle:close()

	helpers.describe("keyboard map snapshot (keyboard-map-snapshot)", function()
		for _, case in ipairs(corpus.cases) do
			helpers.it("(keyboard-map-snapshot) " .. case.id .. " gives the corpus's rows", function()
				local snapshot = snapshot_of(KeyboardMap, case, corpus.labels)
				helpers.assert_eq(snapshot.schema, KeyboardMap.SCHEMA)
				helpers.assert_eq(#snapshot.rows, #case.rows, "as many rows")
				-- What opens a row's editor is the driver's own: the corpus leaves it out.
				for _, row in ipairs(snapshot.rows) do row.ref = nil end
				for index, row in ipairs(case.rows) do helpers.assert_eq(snapshot.rows[index], row, "row " .. index) end
				for _, row in ipairs(snapshot.rows) do
					helpers.assert_true(row.action == nil or snapshot.labels[row.action] ~= nil, "every action has its label")
				end
			end)
		end

		helpers.it("(keyboard-map-edit) a row carries the reference of an editor that opens", function()
			local Editors = require("keyboard.engine.setting_editors")
			local opened = 0
			Editors.offer({ slot = "tap", family = "tap_hold", key = "contract_key" }, function() opened = opened + 1 end)
			local map = KeyboardMap.new({ os = "linux",
				label = function(action) return action end, hold_label = function(modifiers) return modifiers end, dance = dance() })
			map:tap_hold("contract_key", { tap_action = "copy", hold_modifier = "ctrl" }, true)
			local rows = map:snapshot().rows
			helpers.assert_nil(rows[2].ref, "no menu row offers the hold")
			helpers.assert_true(Editors.open(rows[1].ref), "the window opens the menu row's picker")
			helpers.assert_eq(opened, 1)
			helpers.assert_eq(Editors.open({ family = "tap_hold", key = "contract_key", slot = "hold" }), false)
			helpers.assert_eq(Editors.open("tap_hold"), false)
			helpers.assert_eq(Editors.open({ family = {} }), false, "a malformed reference opens nothing")
		end)

		helpers.it("(keyboard-map-levels) the system's layout fills the keys the emulation leaves alone", function()
			local name, levels = KeyboardMap.over_system("French", { KeyQ = "a", KeyW = "z" }, "ergopti",
				{ base = { KeyQ = "b" }, shift = {} })
			helpers.assert_eq(name, "ergopti")
			helpers.assert_eq(levels.base.KeyQ, "b")
			helpers.assert_eq(levels.base.KeyW, "z")
			helpers.assert_eq((KeyboardMap.over_system("French", {}, nil, nil)), "French")
		end)

		helpers.it("(keyboard-map-snapshot) a session answers ready and refresh, and nothing once closed", function()
			local asked, edited = 0, 0
			local session = KeyboardMap.session({
				snapshot = function() asked = asked + 1 return { rows = {} } end,
				edit_layer = function() edited = edited + 1 end,
				edit_sequences = function() edited = edited + 10 end,
			})
			helpers.assert_true(type(session:handle("ready")) == "table")
			helpers.assert_true(type(session:handle({ action = "refresh" })) == "table")
			helpers.assert_nil(session:handle({ action = "edit", ref = { family = "layer" } }))
			helpers.assert_eq(edited, 1)
			helpers.assert_nil(session:handle({ action = "edit", ref = { family = "sequences" } }))
			helpers.assert_eq(edited, 11, "the double taps and sequences open their own window")
			helpers.assert_nil(session:handle({ action = "edit", ref = "layer" }))
			local _, close = session:handle({ action = "close" })
			helpers.assert_true(close, "the page asked to close")
			helpers.assert_nil(session:handle("ready"), "a closed session answers nothing")
			helpers.assert_eq(asked, 2)
		end)
	end)
end

--- The snapshot a driver's window builds from stubbed owners.
local function snapshot_with(driver, opts)
	local saved = {}
	for name, stub in pairs(driver.stubs(opts)) do
		saved[name], package.loaded[name] = package.loaded[name] or false, stub
	end
	local ok, result = pcall(driver.snapshot, opts)
	for name, previous in pairs(saved) do package.loaded[name] = previous or nil end
	if not ok then error(result, 0) end
	return result
end

--- The rows of a family.
local function rows_of(found, family)
	local rows = {}
	for _, row in ipairs(found.rows) do if row.family == family then rows[#rows + 1] = row end end
	return rows
end

--- Registers what each driver's window (keyboard/ui/keyboard_map.lua) owes the
--- page: its owners hold the same settings on both, stubbed by the driver.
--- @param helpers table The driver's test helpers.
--- @param driver table { os, stubs = function(opts) -> module name -> stub, with opts =
---   { levels, paused, pairs_on }, snapshot = function(opts) -> the window's snapshot, primary =
---   the modifier of a primary slot, tap_holds = how many rows its tap-hold keys give, system =
---   { code, text } typed by the system's layout named « French » }
function M.register_window(helpers, driver)
	local function snapshot(opts) return snapshot_with(driver, opts) end

	helpers.describe("my keyboard (" .. driver.os .. ")", function()
		helpers.it("(keyboard-map-window) each engine's settings become rows, unset ones none", function()
			local found = snapshot({ levels = { base = { KeyQ = "b" } } })
			helpers.assert_eq(found.os, driver.os)
			helpers.assert_eq(found.layout, "ergopti")
			helpers.assert_eq(found.levels.base.KeyQ, "b")
			local holds = rows_of(found, "tap_hold")
			helpers.assert_eq(#holds, driver.tap_holds)
			helpers.assert_eq(holds[2].opens, "nav", "the layer hold opens its layer")
			helpers.assert_eq(holds[3].taps, 2, "the taps of a dance follow")
			helpers.assert_eq(holds[3].action, "copy")
			helpers.assert_eq(holds[4].opens, "nav", "a hold after one tap may open the layer")
			local taps = rows_of(found, "taps")
			helpers.assert_eq(#taps, 1, "a double tap is shown")
			helpers.assert_eq(taps[1].ref.family, "sequences", "it opens its editor")
			local pairs_found = rows_of(found, "pair")
			helpers.assert_eq(#pairs_found, 2, "a tap and a hold")
			helpers.assert_eq(pairs_found[2].opens, "nav", "a pair's hold may open the layer")
			local chords = rows_of(found, "chord")
			helpers.assert_eq(#chords, 1, "a chord shared by both orders is one row")
			helpers.assert_eq(chords[1].keys[1], "caps_lock")
			helpers.assert_eq(rows_of(found, "layer")[1].binding, "copy")
			helpers.assert_eq(rows_of(found, "layer")[1].ref.family, "layer", "the layer opens its editor")
			helpers.assert_eq(rows_of(found, "shortcut")[1].modifiers[1], driver.primary)
			helpers.assert_eq(rows_of(found, "script")[1].keys[2], "enter")
			helpers.assert_eq(rows_of(found, "key")[1].keys[1], "Backquote")
			helpers.assert_eq(#rows_of(found, "gesture"), 1)
			helpers.assert_eq(found.labels.caps_word, "CapsWord")
		end)

		helpers.it("(keyboard-map-window) a pause and a switch turn rows off", function()
			local paused = snapshot({ paused = true })
			helpers.assert_true(paused.paused)
			helpers.assert_eq(rows_of(paused, "tap_hold")[1].on, false)
			helpers.assert_eq(rows_of(paused, "shortcut")[1].on, false)
			helpers.assert_eq(rows_of(paused, "script")[1].on, true, "the chord that resumes still runs")
			local without_pairs = snapshot({ pairs_on = false })
			helpers.assert_eq(rows_of(without_pairs, "pair")[1].on, false)
			helpers.assert_eq(rows_of(without_pairs, "tap_hold")[1].on, true)
		end)

		helpers.it("(keyboard-map-window) without emulation the system's layout names the keys", function()
			local found = snapshot({})
			helpers.assert_eq(found.layout, "French")
			helpers.assert_eq(found.levels.base[driver.system.code], driver.system.text)
			helpers.assert_nil(found.levels.shift)
			if driver.check_system then driver.check_system(found) end
		end)
	end)
end

return M
