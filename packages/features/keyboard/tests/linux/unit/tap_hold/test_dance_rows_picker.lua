--- tests/unit/keyboard/tap_hold/test_dance_rows_picker.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rows (Linux), their captions and their picker
--- DESCRIPTION:
--- A key's submenu rows for several taps and for a hold after some taps: one
--- per count up to the maximum, what each says, what its picker offers and
--- what a pick writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

local REFERENCE = { family = "tap_hold", key = "tab", slot = "tap_action_2" }

--- Runs body over the rows module with a view that records.
--- world: rows(entry, active), view state (live, absent, result), writes, outcomes, picker, lines.
local function with_rows(body)
	local logger, lines = Fixture.logger()
	local world = { picker = Fixture.picker(), lines = lines, writes = {}, outcomes = {}, live = true,
		result = true, max = 3 }
	Fixture.replacing({ ["core.logger.engine.shim"] = logger,
		["shortcuts.ui.action_picker.bridge"] = world.picker }, function()
		local manager = Fixture.manager()
		local view = { options = manager.hold_options(), i18n = require("core.i18n.engine.i18n").get,
			action_label = function(action) return "do " .. action end,
			key_label = function(entry) return "Key " .. entry.id end,
			changed = function(committed) world.outcomes[#world.outcomes + 1] = committed end,
			edit_guard = function(name)
				if world.absent then return nil end
				return function() return world.live end, function(...)
					world.writes[#world.writes + 1] = { name, ... }
					if world.raises then error("disk full") end
					return world.result
				end
			end }
		view.manager = { tap_actions = function() return world.actions or { "paste", "copy", "undo" } end,
			tap_dance_fields = function()
				local fields = { max_count = world.max, taps = {}, holds = {} }
				for count = 2, world.max do
					fields.taps[count] = "tap_action_" .. count
					fields.holds[count] = "hold_after_taps_" .. (count - 1)
				end
				return fields
			end }
		local Rows = require("tap_hold.ui.dance_rows")
		world.rows = function(entry, active)
			return Rows.build(view, { id = "tab" }, entry or {}, active ~= false)
		end
		world.view = view
		body(world)
	end)
end

local function hold_label(id)
	return require("platform.input.keycodes.key_names").combo_label(id, "linux", require("core.i18n.engine.i18n").get)
end

--- The titles of the built rows.
local function titles(rows)
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.title or row.label end
	return out
end

local function run(row) return (row.fn or row.action)() end

helpers.describe("tap_hold (linux): the tap-dance rows", function()
	helpers.it("offers every count from two taps to the maximum, taps before holds", function()
		with_rows(function(world)
			world.max = 4
			helpers.assert_eq(titles(world.rows()), {
				T("menu.tapholds.key_dance_tap", "2", "—"), T("menu.tapholds.key_dance_tap", "3", "—"),
				T("menu.tapholds.key_dance_tap", "4", "—"), T("menu.tapholds.key_dance_hold", "1", "—"),
				T("menu.tapholds.key_dance_hold", "2", "—"), T("menu.tapholds.key_dance_hold", "3", "—") })
		end)
	end)

	helpers.it("says what each slot does, and nothing for a key that is off", function()
		with_rows(function(world)
			local entry = { tap_action_2 = "copy", tap_action_3 = 4, hold_after_taps_1 = "ctrl",
				hold_after_taps_2 = "paste" }
			helpers.assert_eq(titles(world.rows(entry)), {
				T("menu.tapholds.key_dance_tap", "2", "do copy"), T("menu.tapholds.key_dance_tap", "3", "—"),
				T("menu.tapholds.key_dance_hold", "1", hold_label("ctrl")),
				T("menu.tapholds.key_dance_hold", "2", "do paste") })
			helpers.assert_eq(titles(world.rows(entry, false))[1], T("menu.tapholds.key_dance_tap", "2", "—"))
			-- A tap slot names an action even when a hold shares its id.
			helpers.assert_eq(titles(world.rows({ tap_action_2 = "ctrl" }))[1],
				T("menu.tapholds.key_dance_tap", "2", "do ctrl"))
		end)
	end)

	helpers.it("opens a tap slot's picker on the actions, in their names' order", function()
		with_rows(function(world)
			helpers.assert_eq(run(world.rows()[1]), true)
			local spec = world.picker.opens[1].spec
			local ids = {}
			for _, item in ipairs(spec.items) do ids[#ids + 1] = item.id .. ":" .. item.label end
			helpers.assert_eq(ids, { "copy:do copy", "paste:do paste", "undo:do undo" })
			helpers.assert_eq({ spec.presentation_id, spec.presentation_suffix, spec.current, spec.allow_native,
				spec.native_label }, { "tap_hold_action", "Key tab", "__native__", true, T("tap_hold.tap.none") })
			run(world.rows({ tap_action_2 = "copy" })[1])
			helpers.assert_eq(world.picker.opens[2].spec.current, "copy")
		end)
	end)

	helpers.it("lists the holds before every action in a hold slot's picker", function()
		with_rows(function(world)
			run(world.rows()[3])
			local spec = world.picker.opens[1].spec
			local holds = require("tap_hold.engine.hold_options").picker_items(world.view.options,
				world.view.i18n, "linux")
			helpers.assert_eq(#spec.items, #holds + 3)
			helpers.assert_eq(spec.items[1].id, holds[1].id)
			helpers.assert_eq({ spec.items[#holds + 1].id, spec.items[#holds + 2].id, spec.items[#holds + 3].id },
				{ "copy", "paste", "undo" })
			helpers.assert_eq({ spec.presentation_id, spec.current, spec.allow_native },
				{ "tap_hold_hold_action", "none", false })
		end)
	end)

	helpers.it("lets another window open the same picker", function()
		with_rows(function(world)
			world.rows()
			local Editors = require("keyboard.engine.setting_editors")
			helpers.assert_eq(Editors.open(REFERENCE), true)
			helpers.assert_eq(world.picker.opens[1].spec.presentation_suffix, "Key tab")
		end)
	end)
end)

helpers.describe("tap_hold (linux): what a tap-dance pick writes", function()
	helpers.it("writes the picked action, and empties a slot on either « none »", function()
		with_rows(function(world)
			run(world.rows()[1])
			local pick = world.picker.opens[1].pick
			helpers.assert_eq(pick("copy"), true)
			pick("__native__")
			pick("none")
			local written = {}
			for _, write in ipairs(world.writes) do written[#written + 1] = { write[1], write[2], write[3], write[4] } end
			helpers.assert_eq(written, { { "set_dance_slot", "tab", "tap_action_2", "copy" },
				{ "set_dance_slot", "tab", "tap_action_2", "" }, { "set_dance_slot", "tab", "tap_action_2", "" } })
			helpers.assert_eq(type(world.writes[1][5]), "function")
			helpers.assert_eq(world.outcomes, { true, true, true })
		end)
	end)

	helpers.it("reports a refused or failed write as unchanged", function()
		for _, failing in ipairs({ { result = false }, { raises = true } }) do
			with_rows(function(world)
				world.result, world.raises = failing.result, failing.raises
				run(world.rows()[1])
				helpers.assert_eq(world.picker.opens[1].pick("copy"), false)
				helpers.assert_eq(world.outcomes, { false })
			end)
		end
	end)

	helpers.it("writes nothing once the edit is retired", function()
		with_rows(function(world)
			run(world.rows()[1])
			world.live = false
			helpers.assert_eq(world.picker.opens[1].pick("copy"), false)
			helpers.assert_eq({ #world.writes, world.outcomes }, { 0, { false } })
		end)
		with_rows(function(world)
			world.live = false
			helpers.assert_eq(run(world.rows()[1]), false)
			helpers.assert_eq({ #world.picker.opens, world.outcomes }, { 0, { false } })
		end)
		with_rows(function(world)
			world.absent = true
			helpers.assert_eq(run(world.rows()[1]), false)
			helpers.assert_eq({ #world.picker.opens, world.outcomes }, { 0, { false } })
		end)
	end)

	helpers.it("answers that no picker opened, and logs a missing one", function()
		with_rows(function(world)
			world.picker.opened = false
			helpers.assert_eq(run(world.rows()[1]), false)
			world.picker.open = nil
			helpers.assert_eq(run(world.rows()[1]), false)
			local logged = world.lines[#world.lines]
			helpers.assert_eq({ logged.level, logged.tag }, { "error", "tap_hold.ui.dance_rows" })
			helpers.assert_true(logged.text:find("tab", 1, true) ~= nil, logged.text)
		end)
	end)
end)
