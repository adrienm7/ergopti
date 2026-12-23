--- tests/unit/menu/ui/tap_holds/test_tap_dance_rows.lua

--- ==============================================================================
--- MODULE: The Tap-Dance Rows Of A Key's Submenu
--- DESCRIPTION:
--- Renders the real macOS Tap-Holds submenu with the shipped English captions
--- and checks the rows of a key's tap dance: one per number of taps and one per
--- hold after some taps, each opening the shared picker of its own slot, and the
--- warning on the keys often pressed several times in a row.
--- ==============================================================================

local helpers = require("tests.helpers")

local TAP_HOLD_KEYS = require("core.text.engine.json").decode((function()
	local fh = assert(io.open(helpers.driver_root() .. "keyboard/data/tap_hold_keys.json", "r"))
	local text = fh:read("*a")
	fh:close()
	return text
end)())

local ENGLISH = require("core.text.engine.json").decode((function()
	local fh = assert(io.open(helpers.driver_root() .. "../_shared/core/i18n/data/locales/en.json", "r"))
	local text = fh:read("*a")
	fh:close()
	return text
end)())

--- Renders the menu over one set of bindings.
--- @param slots table Key id → { field → action id }.
--- @param body function Receives the rows of a key by id, and what was observed.
local function with_menu(slots, body)
	helpers.with_stub_scope({ "tap_hold.ui.menu_tap_holds", "menu.engine.manifest_menu", "core.i18n.engine.i18n",
		"core.logger.engine.logger", "menu.ui.builder.utils", "shortcuts.ui.action_picker" }, function()
		local menu = helpers.load_with_stubs("tap_hold.ui.menu_tap_holds", {})
		local i18n = require("core.i18n.engine.i18n")
		local original = i18n.get
		i18n.get = function(key) return ENGLISH[key] or original(key) end
		local observed = { opened = {}, set = {}, regenerations = 0 }
		package.loaded["shortcuts.ui.action_picker"] = {
			open = function(opts, on_confirm)
				observed.opened[#observed.opened + 1] = { opts = opts, confirm = on_confirm }
				return true
			end,
		}
		local none = function() return "none" end
		local native = {
			DEFAULT_TAP_HOLD_TIMEOUT_MS = 200, DEFAULT_STICKY_TIMEOUT_MS = 1000, DEFAULT_SIMULTANEOUS_THRESHOLD_MS = 50,
			AVAILABLE_ACTIONS = {
				{ id = "none", label = "None", holdable = true, tappable = true },
				{ id = "cut", label = "Cut", short_label = "Cut", tappable = true },
				{ id = "shift", label = "Shift", short_label = "Shift", holdable = true, tappable = false },
			},
			TAP_HOLD_KEYS = TAP_HOLD_KEYS, MOD_COMBOS = {}, NON_CANONICAL_COMBOS = {},
			get_enabled = function() return true end, get_tap_holds_enabled = function() return true end,
			get_combo_symmetric = function() return false end,
			get_tap_action = none, get_hold_action = none, get_tap_timeout = function() return nil end,
			get_combo_combo_action = none, get_combo_tap_action = none, get_combo_hold_action = none,
			get_tap_hold_timeout = function() return 200 end, get_sticky_timeout = function() return 1000 end,
			get_lone_modifier_tap_max_ms = function() return 1000 end, get_simultaneous_threshold = function() return 50 end,
			get_dance_slot = function(key_id, field) return (slots[key_id] or {})[field] or "none" end,
			set_dance_slot = function(key_id, field, action_id)
				observed.set[#observed.set + 1] = { key_id, field, action_id }
				return true
			end,
			regenerate = function() observed.regenerations = observed.regenerations + 1; return true end,
		}
		local ok, err = pcall(function()
			local built = menu.build({ karabiner = native, updateMenu = function() end }).submenu
			body(function(label_key)
				local prefix = ENGLISH[label_key] .. "  :"
				for _, row in ipairs(built) do
					if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row.menu, row end
				end
				error("no row for " .. label_key)
			end, observed)
		end)
		i18n.get = original
		if not ok then error(err, 0) end
	end)
end

--- The caption of a slot, as the English catalogue spells it.
local function caption(key, taps, value)
	return (string.format(ENGLISH[key], tostring(taps), value))
end

helpers.describe("the macOS tap-dance rows", function()
	local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields

	helpers.it("draws one row per count up to the maximum, with what each does (tap-dance-max)", function()
		with_menu({ left_shift = { [fields.taps[2]] = "cut", [fields.holds[2]] = "shift" } }, function(rows_of)
			local rows, key = rows_of("key_name.left_shift")
			local wanted = {}
			for count = 2, fields.max_count do
				wanted[#wanted + 1] = caption("menu.tapholds.key_dance_tap", count, count == 2 and "Cut" or "—")
			end
			for count = 2, fields.max_count do
				wanted[#wanted + 1] = caption("menu.tapholds.key_dance_hold", count - 1, count == 2 and "Shift" or "—")
			end
			local drawn = {}
			for index = #rows - #wanted + 1, #rows do drawn[#drawn + 1] = rows[index].title end
			helpers.assert_eq(drawn, wanted)
			helpers.assert_true(key.checked, "a key with only a tap dance is configured")
		end)
	end)

	helpers.it("a slot opens its picker and writes that slot alone (tap-dance-max)", function()
		with_menu({ left_shift = { [fields.taps[2]] = "cut" } }, function(rows_of, observed)
			local rows = rows_of("key_name.left_shift")
			local tap, hold = rows[#rows - 2 * (fields.max_count - 1) + 1], rows[#rows]
			helpers.assert_true(tap.fn())
			helpers.assert_true(hold.fn())
			helpers.assert_eq(observed.opened[1].opts.current, "cut")
			helpers.assert_eq(observed.opened[1].confirm("shift"), false, "a hold is no tap")
			helpers.assert_true(observed.opened[1].confirm("none"))
			helpers.assert_true(observed.opened[2].confirm("shift"))
			helpers.assert_eq(observed.set, { { "left_shift", fields.taps[2], "none" },
				{ "left_shift", fields.holds[fields.max_count], "shift" } })
			helpers.assert_eq(observed.regenerations, 2)
		end)
	end)

	helpers.it("warns above the choice on a key often pressed several times in a row (tap-dance-risky)", function()
		with_menu({}, function(rows_of)
			local function warned(label_key)
				for _, row in ipairs((rows_of(label_key))) do
					if row.title == ENGLISH["menu.tapholds.key_dance_risk"] then return row end
				end
			end
			local row = warned("key_name.space")
			helpers.assert_not_nil(row)
			helpers.assert_nil(row.fn, "the warning is no command")
			helpers.assert_nil(warned("key_name.left_shift"))
		end)
	end)
end)
